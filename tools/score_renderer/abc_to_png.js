#!/usr/bin/env node
// abc_to_png.js
// Usage: node abc_to_png.js <input.abc> <output_dir> [width] [settings.json]
// Splits ABC into individual measures and renders each as a PNG.
// Requires: abcjs, jsdom (npm install abcjs jsdom)
// Requires: resvg.exe alongside this script

'use strict';

const fs   = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { JSDOM }    = require('jsdom');
const resvgPath = path.join(__dirname, 'resvg.exe');
let renderFailed = false;

function pngSize(file) {
    const header = Buffer.alloc(24);
    const fd = fs.openSync(file, 'r');
    let bytesRead;
    try {
        bytesRead = fs.readSync(fd, header, 0, header.length, 0);
    } finally {
        fs.closeSync(fd);
    }
    if (bytesRead !== header.length || !header.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex'))
        || header.readUInt32BE(8) !== 13
        || header.toString('ascii', 12, 16) !== 'IHDR') {
        throw new Error(`Invalid PNG header: ${file}`);
    }
    const width = header.readUInt32BE(16);
    const height = header.readUInt32BE(20);
    if (!width || !height) throw new Error(`Invalid PNG dimensions: ${file}`);
    return { width, height };
}

function asBool(value, fallback) {
    if (typeof value === 'boolean') return value;
    if (typeof value === 'number') return value !== 0;
    if (typeof value === 'string') {
        const v = value.trim().toLowerCase();
        if (['true', '1', 'yes', 'y', 'on'].includes(v)) return true;
        if (['false', '0', 'no', 'n', 'off'].includes(v)) return false;
    }
    return fallback;
}

function asInt(value, fallback, minValue = null) {
    const n = parseInt(value, 10);
    if (!Number.isFinite(n)) return fallback;
    if (minValue !== null && n < minValue) return fallback;
    return n;
}

function asNumber(value, fallback, minValue = null) {
    const n = parseFloat(value);
    if (!Number.isFinite(n)) return fallback;
    if (minValue !== null && n < minValue) return fallback;
    return n;
}

function readRenderSettings(settingsPath) {
    if (!settingsPath) return {};
    try {
        if (!fs.existsSync(settingsPath)) throw new Error('file not found');
        const raw = fs.readFileSync(settingsPath, 'utf8');
        const parsed = JSON.parse(raw);
        if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
            throw new Error('expected an object');
        }
        return parsed;
    } catch (err) {
        throw new Error(`Could not read settings file ${settingsPath}: ${err.message}`);
    }
}

// ---- args ----
const [,, abcFile, outDir = '.', widthArg = '900', settingsPath = ''] = process.argv;
if (!abcFile) { console.error('Usage: node abc_to_png.js <input.abc> [output_dir] [width] [settings.json]'); process.exit(1); }

// No fallback to raw ABC: engraving must follow Prepared ABC or not run at all.
if (!fs.existsSync(abcFile)) {
    console.error(`Error: ABC input not found: ${abcFile}`);
    console.error('Score images are built from Prepared ABC. Generate it for this tune and retry.');
    process.exit(1);
}

const renderSettings = readRenderSettings(settingsPath);
const selectedPartVoice = typeof renderSettings.part_voice === 'string'
    ? renderSettings.part_voice.trim().toLowerCase()
    : '';
const staffWidth = asInt(widthArg, asInt(renderSettings.image_width, 900, 1), 1);
// ---- Geometry normalisation constants (Milestone B) ----
const STAFF_TOP_TARGET = asInt(renderSettings.staff_top_target_px, 24, 0);   // minimum px above top staff line in final image
const STAFF_BOT_PAD = asInt(renderSettings.staff_bottom_pad_px, 24, 0);      // minimum px below bottom staff line in final image
const CONTENT_EXTRA_PAD = asInt(renderSettings.content_extra_pad_px, 4, 0);   // extra safety around detected symbol bounds
// If false, keep all measure PNGs at staff-driven height regardless of tuplet numbers,
// ornaments, or other symbols above/below the staff.
const INCLUDE_SYMBOL_VERTICAL_EXTENTS = asBool(renderSettings.include_symbol_vertical_extents, false);
// Keep a single exported height across all measure PNGs to avoid scroll jitter from
// per-image rescaling in the game renderer.
const LOCK_UNIFORM_IMAGE_HEIGHT = asBool(renderSettings.lock_uniform_image_height, true);

// ---- Meter-aware engraving width ----
// abcjs lays a bar's notes out inside `staffwidth`. A fixed value crowds dense bars: a 7/4 bar of
// fourteen eighth-note slots got exactly the same room as a 4/4 bar of eight. Width is therefore
// scaled by the bar's actual note content, so a reference 4/4 bar keeps the historical 300 and
// denser meters (7/4, 9/8, 12/8) get proportionally more room. Pickup bars get correspondingly less.
const STAFF_WIDTH_BASE = asInt(renderSettings.staff_width, 300, 1);
const STAFF_WIDTH_REFERENCE_UNITS = asNumber(renderSettings.staff_width_reference_units, 8, 0.001);
const STAFF_WIDTH_MIN = asInt(renderSettings.staff_width_min, 120, 1);
const STAFF_WIDTH_MAX = asInt(renderSettings.staff_width_max, 1200, 1);
const STAFF_WIDTH_PER_MEASURE = asBool(renderSettings.staff_width_per_measure, true);

// ---- Canvas sizing ----
// `image_width` is honoured only when the caller sets it deliberately. Its absence is the signal
// to derive the canvas from engraved content width, which keeps the raster near 1:1 with the
// material instead of padding it out and forcing the viewer to rescale.
const explicitImageWidthRaw = parseInt(renderSettings.image_width, 10);
const EXPLICIT_IMAGE_WIDTH = (Number.isFinite(explicitImageWidthRaw) && explicitImageWidthRaw > 0)
    ? explicitImageWidthRaw
    : null;
const CANVAS_CONTENT_PADDING_PX = 24;

function resolveStaffWidth(measureUnits, nominalUnits) {
    if (!STAFF_WIDTH_PER_MEASURE) return STAFF_WIDTH_BASE;
    const nominal = (Number.isFinite(nominalUnits) && nominalUnits > 0)
        ? nominalUnits
        : STAFF_WIDTH_REFERENCE_UNITS;
    // Duration estimation does not scale tuplets, so it over-counts bars containing (3 etc.
    // Trust it only when it reports a short bar (a pickup); full bars snap to the meter so that
    // every bar of the same meter engraves identically.
    let units = nominal;
    if (Number.isFinite(measureUnits) && measureUnits > 0 && measureUnits < nominal * 0.92) {
        units = measureUnits;
    }
    const scaled = STAFF_WIDTH_BASE * (units / STAFF_WIDTH_REFERENCE_UNITS);
    return Math.max(STAFF_WIDTH_MIN, Math.min(STAFF_WIDTH_MAX, Math.round(scaled)));
}

fs.mkdirSync(outDir, { recursive: true });

// ---- Set up jsdom so abcjs can render SVG ----
const dom = new JSDOM('<!DOCTYPE html><html><body></body></html>');
const { window } = dom;
global.document     = window.document;
global.window       = window;
Object.defineProperty(global, 'navigator', { value: window.navigator, writable: true });

// Hide signature glyph groups at render time (visual-only; does not always change spacing).
const styleEl = window.document.createElement('style');
styleEl.textContent = '.abcjs-clef, .abcjs-time-signature, .abcjs-timesig, .abcjs-key-signature, .abcjs-keysig { display: none !important; }';
window.document.head.appendChild(styleEl);

const abcjs = require('abcjs');

// Extract approximate bounds from an SVG path "d" string by reading numeric pairs.
function pathBounds(pathD) {
    if (!pathD || typeof pathD !== 'string') return null;
    const nums = pathD.match(/-?\d*\.?\d+(?:e[-+]?\d+)?/ig);
    if (!nums || nums.length < 2) return null;

    let minX = Infinity;
    let maxX = -Infinity;
    let minY = Infinity;
    let maxY = -Infinity;
    for (let i = 0; i + 1 < nums.length; i += 2) {
        const x = parseFloat(nums[i]);
        const yy = parseFloat(nums[i + 1]);
        if (Number.isFinite(x)) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
        }
        if (!Number.isFinite(yy)) continue;
        if (yy < minY) minY = yy;
        if (yy > maxY) maxY = yy;
    }
    if (!Number.isFinite(minX) || !Number.isFinite(maxX) || !Number.isFinite(minY) || !Number.isFinite(maxY)) return null;
    return { minX, maxX, minY, maxY };
}

function updateMinMax(v, minRef, maxRef) {
    if (!Number.isFinite(v)) return;
    if (v < minRef.v) minRef.v = v;
    if (v > maxRef.v) maxRef.v = v;
}

function parseTranslate(transformText) {
    if (!transformText) return { x: 0, y: 0 };
    const m = String(transformText).match(/translate\(\s*([-.\d]+)(?:[\s,]+([-.\d]+))?/i);
    if (!m) return { x: 0, y: 0 };
    const x = parseFloat(m[1]);
    const y = parseFloat(m[2] || '0');
    return {
        x: Number.isFinite(x) ? x : 0,
        y: Number.isFinite(y) ? y : 0
    };
}

function accumulatedTranslate(el) {
    let x = 0;
    let y = 0;
    let cur = el;
    while (cur && cur.getAttribute) {
        const t = parseTranslate(cur.getAttribute('transform') || '');
        x += t.x;
        y += t.y;
        cur = cur.parentNode;
    }
    return { x, y };
}

function expandBoundsFromElement(el, minXRef, maxXRef, minYRef, maxYRef) {
    if (!el || typeof el.getAttribute !== 'function') return;

    const tag = (el.tagName || '').toLowerCase();
    const t = accumulatedTranslate(el);

    if (tag === 'path') {
        const b = pathBounds(el.getAttribute('d') || '');
        if (b) {
            updateMinMax(b.minX + t.x, minXRef, maxXRef);
            updateMinMax(b.maxX + t.x, minXRef, maxXRef);
            updateMinMax(b.minY + t.y, minYRef, maxYRef);
            updateMinMax(b.maxY + t.y, minYRef, maxYRef);
        }
        return;
    }

    const x = parseFloat(el.getAttribute('x'));
    const y = parseFloat(el.getAttribute('y'));
    const x1 = parseFloat(el.getAttribute('x1'));
    const y1 = parseFloat(el.getAttribute('y1'));
    const x2 = parseFloat(el.getAttribute('x2'));
    const y2 = parseFloat(el.getAttribute('y2'));
    const cx = parseFloat(el.getAttribute('cx'));
    const cy = parseFloat(el.getAttribute('cy'));
    const r = parseFloat(el.getAttribute('r'));
    const rx = parseFloat(el.getAttribute('rx'));
    const ry = parseFloat(el.getAttribute('ry'));
    const w = parseFloat(el.getAttribute('width'));
    const h = parseFloat(el.getAttribute('height'));

    updateMinMax(Number.isFinite(x) ? x + t.x : x, minXRef, maxXRef);
    updateMinMax(Number.isFinite(x1) ? x1 + t.x : x1, minXRef, maxXRef);
    updateMinMax(Number.isFinite(x2) ? x2 + t.x : x2, minXRef, maxXRef);
    updateMinMax(Number.isFinite(y) ? y + t.y : y, minYRef, maxYRef);
    updateMinMax(Number.isFinite(y1) ? y1 + t.y : y1, minYRef, maxYRef);
    updateMinMax(Number.isFinite(y2) ? y2 + t.y : y2, minYRef, maxYRef);

    if (Number.isFinite(x) && Number.isFinite(w)) {
        updateMinMax(x + w + t.x, minXRef, maxXRef);
    }
    if (Number.isFinite(y) && Number.isFinite(h)) {
        updateMinMax(y + h + t.y, minYRef, maxYRef);
    }

    if (Number.isFinite(cx)) {
        updateMinMax(cx + t.x, minXRef, maxXRef);
        if (Number.isFinite(r)) {
            updateMinMax(cx - r + t.x, minXRef, maxXRef);
            updateMinMax(cx + r + t.x, minXRef, maxXRef);
        }
        if (Number.isFinite(rx)) {
            updateMinMax(cx - rx + t.x, minXRef, maxXRef);
            updateMinMax(cx + rx + t.x, minXRef, maxXRef);
        }
    }
    if (Number.isFinite(cy)) {
        updateMinMax(cy + t.y, minYRef, maxYRef);
        if (Number.isFinite(r)) {
            updateMinMax(cy - r + t.y, minYRef, maxYRef);
            updateMinMax(cy + r + t.y, minYRef, maxYRef);
        }
        if (Number.isFinite(ry)) {
            updateMinMax(cy - ry + t.y, minYRef, maxYRef);
            updateMinMax(cy + ry + t.y, minYRef, maxYRef);
        }
    }
}

function computeSymbolBounds(root) {
    const minXRef = { v: Infinity };
    const maxXRef = { v: -Infinity };
    const minYRef = { v: Infinity };
    const maxYRef = { v: -Infinity };

    const els = root.querySelectorAll('path,ellipse,circle,line,rect,text,polygon,polyline');
    els.forEach(el => expandBoundsFromElement(el, minXRef, maxXRef, minYRef, maxYRef));

    if (!Number.isFinite(minXRef.v) || !Number.isFinite(maxXRef.v) || !Number.isFinite(minYRef.v) || !Number.isFinite(maxYRef.v)) {
        return null;
    }
    return {
        minX: minXRef.v,
        maxX: maxXRef.v,
        minY: minYRef.v,
        maxY: maxYRef.v
    };
}

function computeMusicBounds(root) {
    const minXRef = { v: Infinity };
    const maxXRef = { v: -Infinity };
    const minYRef = { v: Infinity };
    const maxYRef = { v: -Infinity };

    const groups = root.querySelectorAll('.abcjs-note, .abcjs-rest, .abcjs-bar, .abcjs-ledger, .abcjs-stem, .abcjs-slur');
    groups.forEach(group => {
        expandBoundsFromElement(group, minXRef, maxXRef, minYRef, maxYRef);
        const inner = group.querySelectorAll('path,ellipse,circle,line,rect,text,polygon,polyline');
        inner.forEach(el => expandBoundsFromElement(el, minXRef, maxXRef, minYRef, maxYRef));
    });

    if (!Number.isFinite(minXRef.v) || !Number.isFinite(maxXRef.v) || maxXRef.v <= minXRef.v) {
        return null;
    }
    return {
        minX: minXRef.v,
        maxX: maxXRef.v,
        minY: minYRef.v,
        maxY: maxYRef.v
    };
}

function computePlayableBounds(root) {
    const minXRef = { v: Infinity };
    const maxXRef = { v: -Infinity };
    const minYRef = { v: Infinity };
    const maxYRef = { v: -Infinity };

    const groups = root.querySelectorAll('.abcjs-note, .abcjs-rest');
    groups.forEach(group => {
        expandBoundsFromElement(group, minXRef, maxXRef, minYRef, maxYRef);
        const inner = group.querySelectorAll('path,ellipse,circle,line,rect,text,polygon,polyline');
        inner.forEach(el => expandBoundsFromElement(el, minXRef, maxXRef, minYRef, maxYRef));
    });

    if (!Number.isFinite(minXRef.v) || !Number.isFinite(maxXRef.v) || maxXRef.v <= minXRef.v) {
        return null;
    }
    return {
        minX: minXRef.v,
        maxX: maxXRef.v,
        minY: minYRef.v,
        maxY: maxYRef.v
    };
}

function computeLeftAnchorBounds(root) {
    const minXRef = { v: Infinity };
    const maxXRef = { v: -Infinity };
    const minYRef = { v: Infinity };
    const maxYRef = { v: -Infinity };

    const els = root.querySelectorAll('.abcjs-notehead, .abcjs-rest');
    els.forEach(el => {
        expandBoundsFromElement(el, minXRef, maxXRef, minYRef, maxYRef);
        const inner = el.querySelectorAll('path,ellipse,circle,line,rect,text,polygon,polyline');
        inner.forEach(node => expandBoundsFromElement(node, minXRef, maxXRef, minYRef, maxYRef));
    });

    if (!Number.isFinite(minXRef.v) || !Number.isFinite(maxXRef.v) || maxXRef.v <= minXRef.v) {
        return null;
    }
    return {
        minX: minXRef.v,
        maxX: maxXRef.v,
        minY: minYRef.v,
        maxY: maxYRef.v
    };
}

function getFirstNoteTranslateX(root) {
    const first = root.querySelector('.abcjs-note, .abcjs-rest');
    if (!first) return null;
    const t = accumulatedTranslate(first);
    return Number.isFinite(t.x) ? t.x : null;
}

// ---- Parse note/rest durations from a raw ABC measure string ----
// Returns [{units: number}] in source order, skipping embellishments and barlines.
function parseMeasureNoteTokens(measureText) {
    const tokens = [];
    let i = 0;
    while (i < measureText.length) {
        const ch = measureText[i];
        // Skip embellishments {grace notes}
        if (ch === '{') {
            const end = measureText.indexOf('}', i);
            i = (end >= 0) ? end + 1 : i + 1;
            continue;
        }
        // Skip whitespace and barline/structural characters
        if (' \t\n\r|[]!()'.includes(ch)) { i++; continue; }
        // Note or rest letter
        if (/[A-Ga-gzZ]/.test(ch)) {
            let j = i + 1;
            // Octave markers , '
            while (j < measureText.length && /[,']/.test(measureText[j])) j++;
            // Duration numerator
            let numStr = '';
            while (j < measureText.length && /\d/.test(measureText[j])) numStr += measureText[j++];
            // Denominator (optional)
            let denStr = '';
            if (j < measureText.length && measureText[j] === '/') {
                j++;
                while (j < measureText.length && /\d/.test(measureText[j])) denStr += measureText[j++];
                if (!denStr) denStr = '2'; // bare / means /2
            }
            // Broken rhythm markers > or < (don't affect unit count here; handled in pairs)
            while (j < measureText.length && /[><]/.test(measureText[j])) j++;
            // Accidental prefix characters (^, _, =) appear before the letter; already passed
            let units = 1.0;
            if (numStr && !denStr) units = parseFloat(numStr);
            else if (!numStr && denStr) units = 1.0 / parseFloat(denStr);
            else if (numStr && denStr) units = parseFloat(numStr) / parseFloat(denStr);
            tokens.push({ units });
            i = j;
            continue;
        }
        // Accidental prefix — skip, the letter will be handled next iteration
        if ('^_='.includes(ch)) { i++; continue; }
        i++;
    }
    return tokens;
}

// ---- Compute beat-1 anchor: x of the first main note in source pixel coords ----
// Returns the x position (relative to contentLeft, i.e. image-space pixel) of each
// beat's first main note. Array index = beat index (0 = beat 1).
// Grace notes inside {…} are excluded by checking for abcjs-ornament ancestor groups.
function computeBeatAnchors(svgEl, measureText, beatsPerMeasure, unitsPerBeat, contentLeft) {
    // For each .abcjs-note/.abcjs-rest group, find the main-note x position.
    // Grace notes are rendered to the LEFT of their target within the same group,
    // so we take the MAXIMUM notehead x in each group (that's the main note).
    // We use the first `M` coordinate of each notehead path (absolute move-to),
    // not pathBounds, because notehead paths use relative bezier `c` commands
    // whose offset values would otherwise be misread as absolute coordinates.
    function noteheadMaxX(group) {
        const noteheads = [...group.querySelectorAll('.abcjs-notehead')];
        const els = noteheads.length > 0 ? noteheads : [...group.querySelectorAll('path,ellipse,circle')];
        let maxX = -Infinity;
        for (const el of els) {
            const t = accumulatedTranslate(el);
            const d = el.getAttribute('d') || '';
            const m = d.match(/M\s*([-\d.]+)/);
            if (m) {
                const x = parseFloat(m[1]);
                if (Number.isFinite(x)) maxX = Math.max(maxX, x + t.x);
            } else {
                const cx = parseFloat(el.getAttribute('cx'));
                if (Number.isFinite(cx)) maxX = Math.max(maxX, cx + t.x);
            }
        }
        return Number.isFinite(maxX) ? maxX : null;
    }

    const noteGroups = [...svgEl.querySelectorAll('.abcjs-note, .abcjs-rest')];
    const mainNoteXs = noteGroups
        .map(g => noteheadMaxX(g))
        .filter(x => x !== null)
        .sort((a, b) => a - b);

    const noteTokens = parseMeasureNoteTokens(measureText);
    if (mainNoteXs.length === 0 || noteTokens.length === 0) return null;

    const beatAnchors = new Array(beatsPerMeasure).fill(null);
    let cumUnits = 0;
    const len = Math.min(mainNoteXs.length, noteTokens.length);

    for (let ni = 0; ni < len; ni++) {
        const beatIdx = Math.floor(cumUnits / unitsPerBeat + 0.001);
        if (beatIdx < beatsPerMeasure && beatAnchors[beatIdx] === null) {
            beatAnchors[beatIdx] = Math.round((mainNoteXs[ni] - contentLeft) * 100) / 100;
        }
        cumUnits += noteTokens[ni].units;
    }

    return beatAnchors;
}

function noteGroupMainX(group) {
    if (!group) return null;

    const noteheads = [...group.querySelectorAll('.abcjs-notehead')];
    const els = noteheads.length > 0
        ? noteheads
        : [group, ...group.querySelectorAll('path,ellipse,circle,line,rect,text')];

    let maxX = -Infinity;
    for (const el of els) {
        const t = accumulatedTranslate(el);
        const d = el.getAttribute ? (el.getAttribute('d') || '') : '';
        const move = d.match(/M\s*([-\d.]+)/);
        if (move) {
            const x = parseFloat(move[1]);
            if (Number.isFinite(x)) maxX = Math.max(maxX, x + t.x);
            continue;
        }

        const cx = parseFloat(el.getAttribute ? el.getAttribute('cx') : NaN);
        const x = parseFloat(el.getAttribute ? el.getAttribute('x') : NaN);
        const x1 = parseFloat(el.getAttribute ? el.getAttribute('x1') : NaN);
        const x2 = parseFloat(el.getAttribute ? el.getAttribute('x2') : NaN);
        if (Number.isFinite(cx)) maxX = Math.max(maxX, cx + t.x);
        if (Number.isFinite(x))  maxX = Math.max(maxX, x + t.x);
        if (Number.isFinite(x1)) maxX = Math.max(maxX, x1 + t.x);
        if (Number.isFinite(x2)) maxX = Math.max(maxX, x2 + t.x);
    }

    return Number.isFinite(maxX) ? maxX : null;
}

function collectMeasureNoteXs(svgEl, leftX, rightX) {
    const xs = [];
    const groups = svgEl.querySelectorAll('.abcjs-note, .abcjs-rest');
    groups.forEach(group => {
        const x = noteGroupMainX(group);
        if (x === null) return;
        if (x >= leftX - 0.5 && x < rightX + 0.5) xs.push(x);
    });
    xs.sort((a, b) => a - b);
    return xs;
}

function computeBeatAnchorsFromXs(noteXs, measureText, beatsPerMeasure, unitsPerBeat, contentLeft) {
    const noteTokens = parseMeasureNoteTokens(measureText);
    if (!noteXs || noteXs.length === 0 || noteTokens.length === 0) return null;

    const beatAnchors = new Array(beatsPerMeasure).fill(null);
    let cumUnits = 0;
    const len = Math.min(noteXs.length, noteTokens.length);

    for (let ni = 0; ni < len; ni++) {
        const beatIdx = Math.floor(cumUnits / unitsPerBeat + 0.001);
        if (beatIdx < beatsPerMeasure && beatAnchors[beatIdx] === null) {
            beatAnchors[beatIdx] = Math.round((noteXs[ni] - contentLeft) * 100) / 100;
        }
        cumUnits += noteTokens[ni].units;
    }

    return beatAnchors;
}

function getBarlineGroupMinX(barGroup) {
    if (!barGroup) return null;

    let minBarX = Infinity;
    const candidates = [barGroup, ...barGroup.querySelectorAll('line,path,rect')];
    candidates.forEach(el => {
        const tx = accumulatedTranslate(el).x;
        const d = el.getAttribute ? el.getAttribute('d') : '';
        if (d) {
            const b = pathBounds(d);
            if (b && Number.isFinite(b.minX)) minBarX = Math.min(minBarX, b.minX + tx);
        }
        const x1 = parseFloat(el.getAttribute ? el.getAttribute('x1') : NaN);
        const x2 = parseFloat(el.getAttribute ? el.getAttribute('x2') : NaN);
        const x  = parseFloat(el.getAttribute ? el.getAttribute('x') : NaN);
        if (Number.isFinite(x1)) minBarX = Math.min(minBarX, x1 + tx);
        if (Number.isFinite(x2)) minBarX = Math.min(minBarX, x2 + tx);
        if (Number.isFinite(x))  minBarX = Math.min(minBarX, x  + tx);
    });
    return Number.isFinite(minBarX) ? minBarX : null;
}

function collectBarlinePositions(svgEl) {
    const out = [];
    const groups = svgEl.querySelectorAll('.abcjs-bar');
    groups.forEach(group => {
        const x = getBarlineGroupMinX(group);
        if (Number.isFinite(x)) out.push(x);
    });
    return out;
}

function hasWrappedBarSequence(barXs) {
    for (let i = 1; i < barXs.length; i++) {
        if (barXs[i] + 1 < barXs[i - 1]) return true;
    }
    return false;
}

function getFirstBarlineX(root) {
    const barXs = collectBarlinePositions(root);
    return barXs.length > 0 ? barXs[0] : null;
}

function parseFraction(text, fallback) {
    if (!text) return fallback;
    const t = String(text).trim();
    if (!t) return fallback;
    const m = t.match(/^(\d+)\/(\d+)$/);
    if (m) {
        const num = parseFloat(m[1]);
        const den = parseFloat(m[2]);
        if (den !== 0) return num / den;
        return fallback;
    }
    const n = parseFloat(t);
    return Number.isFinite(n) ? n : fallback;
}

function getHeaderValue(headerText, key) {
    const re = new RegExp(`^${key}:(.*)$`, 'im');
    const m = String(headerText || '').match(re);
    return m ? m[1].trim() : '';
}

function estimateMeasureUnits(measureText) {
    const cleaned = String(measureText || '')
        .replace(/\{[^}]*\}/g, '')
        .replace(/[<>]/g, ' ');
    const tokens = cleaned.match(/[A-Ga-gzZ][,']*(?:\d+(?:\/\d+)?|\/\d+)?/g) || [];
    let units = 0;
    for (const tok of tokens) {
        const durText = tok.replace(/^[A-Ga-gzZ][,']*/, '');
        if (!durText) {
            units += 1;
            continue;
        }
        if (/^\d+$/.test(durText)) {
            units += parseFloat(durText);
            continue;
        }
        if (/^\/\d+$/.test(durText)) {
            units += 1 / parseFloat(durText.slice(1));
            continue;
        }
        if (/^\d+\/\d+$/.test(durText)) {
            const [n, d] = durText.split('/').map(parseFloat);
            if (d !== 0) units += n / d;
            continue;
        }
        units += 1;
    }
    return units;
}

// ============================================================
// SNIPPETS MODE — activated when input file ends in .json
// Reads a score_snippets.json produced by the VBA exporter.
// Each entry has a pre-split ABC body for one game measure.
// No barline-splitting logic needed — VBA already did it.
// ============================================================
function renderSnippetBundle(bundleData, outDirArg, width, filePrefix = '') {
    const header = bundleData.header || '';
    const snippets = bundleData.snippets || [];
    const beatsPerMeasure = bundleData.beats_per_measure || 4;
    const unitsPerMeasure = bundleData.units_per_measure || 8;
    const unitsPerBeat = unitsPerMeasure / beatsPerMeasure;

    if (snippets.length === 0) {
        throw new Error('No snippets found in snippet bundle');
    }

    const STRUCTURAL_FIELDS = new Set(['x', 'm', 'l', 'k']);
    const headerClean = header.split('\n')
        .filter(l => {
            const m = l.trim().match(/^([a-zA-Z]):/);
            return m ? STRUCTURAL_FIELDS.has(m[1].toLowerCase()) : true;
        })
        .map(l => {
            if (/^M:/i.test(l.trim())) return 'M:none';
            if (/^K:/i.test(l.trim())) return 'K:none';
            return l;
        })
        .join('\n');

    fs.mkdirSync(outDirArg, { recursive: true });

    const fullBody = snippets
        .map(snip => String(snip.body || '').trim())
        .filter(Boolean)
        .join('|');
    const fullScoreABC = `${headerClean}\n%%graceslurs 0\n${fullBody}|\n`;

    let svgEl = null;
    let barXs = null;
    let renderDiv = null;
    let renderWidth = Math.max(1600, Math.round(snippets.reduce((sum, snip) => {
        const units = Number.isFinite(Number(snip.duration_units)) ? Number(snip.duration_units) : unitsPerMeasure;
        return sum + units;
    }, 0) * 28));

    for (let attempt = 0; attempt < 4; attempt++) {
        const div = window.document.createElement('div');
        window.document.body.appendChild(div);

        abcjs.renderAbc(div, fullScoreABC, {
            staffwidth: renderWidth,
            paddingtop: 2,
            paddingbottom: 2,
            paddingleft: 0,
            paddingright: 0,
            add_classes: true,
            proportional: true,
        });

        const svgCandidate = div.querySelector('svg');
        if (!svgCandidate) {
            window.document.body.removeChild(div);
            throw new Error('abcjs did not produce an SVG for the full-score snippets render');
        }

        div.querySelectorAll('.abcjs-clef').forEach(el => el.remove());
        div.querySelectorAll('.abcjs-time-signature').forEach(el => el.remove());
        div.querySelectorAll('.abcjs-ending').forEach(el => el.remove());

        const candidateBarXs = collectBarlinePositions(svgCandidate);
        if (candidateBarXs.length >= snippets.length && !hasWrappedBarSequence(candidateBarXs)) {
            svgEl = svgCandidate;
            barXs = candidateBarXs.slice(0, snippets.length);
            renderDiv = div;
            break;
        }

        window.document.body.removeChild(div);
        renderWidth = Math.round(renderWidth * 1.8);
    }

    if (!svgEl || !barXs || !renderDiv) {
        throw new Error(`Could not render ${path.basename(snippetsFile)} on a single score line for slicing`);
    }

    const manifest = [];
    const imageMeta = [];
    let lockedH = null;

    const topLine = renderDiv.querySelector('.abcjs-top-line');
    let staffTopPx = 0;
    let staffBottomPx = staffTopPx + 40;
    if (topLine) {
        const b = pathBounds(topLine.getAttribute('d') || '');
        if (b) staffTopPx = b.minY;
    }

    const staffPaths = [...renderDiv.querySelectorAll('.abcjs-staff path')];
    if (staffPaths.length > 0) {
        let maxY = -Infinity;
        for (const p of staffPaths) {
            const b = pathBounds(p.getAttribute('d') || '');
            if (b && b.maxY > maxY) maxY = b.maxY;
        }
        if (Number.isFinite(maxY)) staffBottomPx = maxY;
    }

    const staffHeightPx = staffBottomPx - staffTopPx;
    const playableBounds = computePlayableBounds(svgEl);
    const firstPlayableLeft = playableBounds
        ? playableBounds.minX - 4
        : Math.max(0, barXs[0] - 24);

    for (let measureIndex = 0; measureIndex < snippets.length; measureIndex++) {
        const snip = snippets[measureIndex];
        const idx = snip.measure_index;
        const paddedNum = String(idx).padStart(3, '0');
        const fileStem = `${filePrefix}m${paddedNum}`;
        const svgFile = path.join(outDirArg, `${fileStem}.svg`);
        const pngFile = path.join(outDirArg, `${fileStem}.png`);

        const sliceLeftAbs = measureIndex === 0
            ? firstPlayableLeft
            : Math.max(0, barXs[measureIndex - 1] - 1);
        const sliceRightAbs = Math.max(sliceLeftAbs + 1, barXs[measureIndex] + 2);
        const sliceWidth = Math.max(1, sliceRightAbs - sliceLeftAbs);
        const measureNoteXs = collectMeasureNoteXs(svgEl, sliceLeftAbs, sliceRightAbs);
        const beatAnchors = computeBeatAnchorsFromXs(measureNoteXs, snip.body, beatsPerMeasure, unitsPerBeat, sliceLeftAbs);

        const vbTop = staffTopPx - STAFF_TOP_TARGET;
        let vbHeight = Math.max(1, staffBottomPx + STAFF_BOT_PAD - vbTop);
        if (LOCK_UNIFORM_IMAGE_HEIGHT) {
            if (lockedH === null) lockedH = Math.round(vbHeight);
            vbHeight = lockedH;
        }

        const svgClone = svgEl.cloneNode(true);

        try {
            svgClone.setAttribute('viewBox', `${sliceLeftAbs} ${vbTop} ${sliceWidth} ${vbHeight}`);
            svgClone.setAttribute('width', String(sliceWidth));
            svgClone.setAttribute('height', String(vbHeight));

            const bgRect = window.document.createElementNS('http://www.w3.org/2000/svg', 'rect');
            bgRect.setAttribute('x', String(sliceLeftAbs));
            bgRect.setAttribute('y', String(vbTop));
            bgRect.setAttribute('width', String(sliceWidth));
            bgRect.setAttribute('height', String(vbHeight));
            bgRect.setAttribute('fill', '#d6d6d6');
            svgClone.insertBefore(bgRect, svgClone.firstChild);

            svgClone.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
            const svgContent = '<?xml version="1.0" encoding="UTF-8"?>\n' + svgClone.outerHTML;
            fs.writeFileSync(svgFile, svgContent, 'utf8');

            const finalHeight = LOCK_UNIFORM_IMAGE_HEIGHT ? lockedH : Math.round(vbHeight);
            execFileSync(resvgPath, ['--width', String(width), '--height', String(finalHeight), svgFile, pngFile], { stdio: 'inherit' });
            const dimensions = pngSize(pngFile);
            fs.unlinkSync(svgFile);

            const metaEntry = {
                file: `${fileStem}.png`,
                width_px: dimensions.width,
                height_px: dimensions.height,
                staff_top_px: STAFF_TOP_TARGET,
                staff_bottom_px: STAFF_TOP_TARGET + staffHeightPx,
                content_left_px: 0,
                content_right_px: Math.max(0, sliceWidth - 1),
                duration_units: snip.duration_units,
                is_pickup: snip.is_pickup || false,
            };
            if (beatAnchors) metaEntry.beat_anchors = beatAnchors;
            imageMeta.push(metaEntry);

            console.log(`  ${fileStem} → ${path.basename(pngFile)}`);
            manifest.push(`${fileStem}.png`);
        } catch (err) {
            console.error(`  ${fileStem}: error — ${err.message}`);
            renderFailed = true;
        }
    }

    window.document.body.removeChild(renderDiv);

    const bundleHasPickup = snippets.length > 0 && Boolean(snippets[0].is_pickup);
    const bundleImageStart = bundleHasPickup ? 1 : 0;
    const bundleStructuralCount = Math.max(0, manifest.length - bundleImageStart);
    const bundleManifest = {
        tune: bundleData.tune || '',
        beats_per_measure: beatsPerMeasure,
        units_per_measure: unitsPerMeasure,
        images: manifest,
        image_meta: imageMeta,
        bar_count: bundleStructuralCount,
        playback_to_image: Array.from({ length: bundleStructuralCount }, (_, index) => index + bundleImageStart),
        measure_map: Array.from({ length: bundleStructuralCount }, (_, index) => index + bundleImageStart),
        snippet_durations: snippets.map(s =>
            Number.isFinite(Number(s.duration_units)) ? Number(s.duration_units) : unitsPerMeasure),
        pickup_image_index: bundleHasPickup ? 0 : -1,
        has_pickup: bundleHasPickup,
    };
    if (selectedPartVoice) bundleManifest.part_voice = selectedPartVoice;
    if (bundleData.group) {
        bundleManifest.group = bundleData.group;
    }
    if (Array.isArray(bundleData.playback_to_image) && bundleData.playback_to_image.length > 0) {
        bundleManifest.playback_to_image = bundleData.playback_to_image;
    }
    // snippet_durations: per-image duration in abstract note units.
    // The GML score lane uses this as the authoritative timing source,
    // building measure start times directly from structure (no event-marker reconciliation).
    bundleManifest.snippet_durations = snippets.map(s =>
        Number.isFinite(Number(s.duration_units)) ? Number(s.duration_units) : unitsPerMeasure
    );
    return bundleManifest;
}

function renderSnippets(snippetsFile, outDirArg, width) {
    const snippetsData = JSON.parse(fs.readFileSync(snippetsFile, 'utf8'));
    fs.mkdirSync(outDirArg, { recursive: true });

    if (snippetsData.transition_score && typeof snippetsData.transition_score === 'object') {
        const groups = snippetsData.transition_score;
        const manifestObj = {
            tune: snippetsData.tune || '',
            score_manifest_version: snippetsData.score_manifest_version || 3,
            is_transition: true,
            transition_refs: snippetsData.transition_refs || {},
            transition_images: {}
        };

        let bridgeManifest = null;

        if (groups.prior_replace && Array.isArray(groups.prior_replace.snippets) && groups.prior_replace.snippets.length > 0) {
            manifestObj.transition_images.prior_replace = renderSnippetBundle(groups.prior_replace, outDirArg, width, 'pr_');
        }
        if (groups.bridge && Array.isArray(groups.bridge.snippets) && groups.bridge.snippets.length > 0) {
            bridgeManifest = renderSnippetBundle(groups.bridge, outDirArg, width, 'br_');
            manifestObj.transition_images.bridge = bridgeManifest;
        }
        if (groups.follow_replace && Array.isArray(groups.follow_replace.snippets) && groups.follow_replace.snippets.length > 0) {
            manifestObj.transition_images.follow_replace = renderSnippetBundle(groups.follow_replace, outDirArg, width, 'fr_');
        }

        // Backward compatibility: expose bridge images at top level so the current
        // GameMaker score loader still has a usable flat manifest for transition tunes.
        manifestObj.images = bridgeManifest ? bridgeManifest.images : [];
        manifestObj.image_meta = bridgeManifest ? bridgeManifest.image_meta : [];
        manifestObj.pickup_image_index = bridgeManifest ? bridgeManifest.pickup_image_index : -1;
        if (bridgeManifest && Array.isArray(bridgeManifest.playback_to_image)) {
            manifestObj.playback_to_image = bridgeManifest.playback_to_image;
        }
        if (bridgeManifest) {
            manifestObj.beats_per_measure = bridgeManifest.beats_per_measure;
            manifestObj.units_per_measure = bridgeManifest.units_per_measure;
        }

        const manifestFile = path.join(outDirArg, 'score_images.json');
        fs.writeFileSync(manifestFile, JSON.stringify(manifestObj, null, 2), 'utf8');
        console.log(`\nManifest written: ${manifestFile} (transition groups rendered)`);
        return;
    }

    const manifestObj = renderSnippetBundle(snippetsData, outDirArg, width, '');

    const manifestFile = path.join(outDirArg, 'score_images.json');
    fs.writeFileSync(manifestFile, JSON.stringify(manifestObj, null, 2), 'utf8');
    console.log(`\nManifest written: ${manifestFile} (${manifestObj.images.length} images)`);
}

// Dispatch to snippets mode if the input is a .json file
if (abcFile.toLowerCase().endsWith('.json')) {
    renderSnippets(abcFile, outDir, staffWidth);
    process.exit(renderFailed ? 1 : 0);
}

// ---- Parse header and body ----
// Header: all lines before the first body line (X:, T:, M:, L:, K:, etc.)
const abcText = fs.readFileSync(abcFile, 'utf8');
const lines = abcText.split(/\r?\n/);
let headerLines = [];
let bodyLines   = [];
let inBody = false;
for (const line of lines) {
    if (!inBody && /^K:/i.test(line.trim())) {
        headerLines.push(line);
        inBody = true;
    } else if (!inBody) {
        headerLines.push(line);
    } else {
        bodyLines.push(line);
    }
}
const header = headerLines.join('\n');

// ---- Split body into measures at barlines ----
// Join body, then split on | keeping structural markers
// Prepared ABC keeps V:/P: declarations in the body. They are structure, not music;
// leaving V:pipes_melody in measure text engraves its e, e, d letters as phantom notes.
let activeVoice = '';
const musicLines = bodyLines.filter(line => {
    const trimmed = line.trim();
    const voiceMatch = trimmed.match(/^V:\s*([^\s]+)/i);
    if (voiceMatch) {
        activeVoice = voiceMatch[1].trim().toLowerCase();
        return false;
    }
    if (/^P:/i.test(trimmed)) return false;
    if (!selectedPartVoice) return true;
    return activeVoice === selectedPartVoice;
});
const body = musicLines.join(' ').replace(/\s+/g, ' ').trim();

// Tokenise: split on | or |] or || or [| or :| or |: etc., preserving the bar symbol
const tokens = body.split(/(\|\]|\[\||\|\||\|:|:\||\|)/).map(t => t.trim()).filter(Boolean);

// Rebuild measures: collect note tokens between barlines
const measures = [];
let current = '';
for (const tok of tokens) {
    if (/^\|/.test(tok) || /\|$/.test(tok) || tok === '||' || tok === '|]' || tok === '[|') {
        if (current.trim()) measures.push(current.trim());
        current = '';
    } else {
        current += ' ' + tok;
    }
}
if (current.trim()) measures.push(current.trim());

if (measures.length === 0) {
    console.error('No measures found — check ABC body format.');
    process.exit(1);
}

console.log(`Found ${measures.length} measures in ${path.basename(abcFile)}`);

// ---- Render each measure ----
const tuneName  = path.basename(abcFile, '.abc').replace(/\.prepared$/i, '');
const manifest  = [];
const imageMeta = [];   // per-image geometry sidecar (Milestone B-1)
const pendingMeasures = [];   // pass-1 output, rasterised in pass 2 at one shared width
let lockedImageHeightPx = null;

// Keep only structural header fields needed for correct rendering.
// Strip all display fields (title, composer, rhythm, tempo, etc.)
const STRUCTURAL_FIELDS = new Set(['x', 'm', 'l', 'k']);
const headerClean = header.split('\n')
    .filter(l => {
        const m = l.trim().match(/^([a-zA-Z]):/);
        return m ? STRUCTURAL_FIELDS.has(m[1].toLowerCase()) : true;
    })
    .map(l => {
        if (/^M:/i.test(l.trim())) return 'M:none';
        if (/^K:/i.test(l.trim())) return 'K:none';
        return l;
    })
    .join('\n');

// Use the ORIGINAL meter for timing math. headerClean rewrites M: to M:none
// for rendering, which would otherwise collapse anchors to 4/4 defaults.
const meterText = getHeaderValue(header, 'M');
const unitText = getHeaderValue(headerClean, 'L');
const unitFrac = parseFraction(unitText, 1 / 8);
let beatsPerMeasure = 4;
let beatDen = 4;
if (/^\d+\s*\/\s*\d+$/.test(meterText)) {
    const m = meterText.match(/(\d+)\s*\/\s*(\d+)/);
    beatsPerMeasure = parseInt(m[1], 10);
    beatDen = parseInt(m[2], 10);
}
const unitsPerMeasure = (1 / beatDen) / unitFrac * beatsPerMeasure;
const unitsPerBeat    = (1 / beatDen) / unitFrac;
const firstUnits = measures.length > 0 ? estimateMeasureUnits(measures[0]) : 0;
const secondUnits = measures.length > 1 ? estimateMeasureUnits(measures[1]) : 0;
const hasPickup = measures.length > 1
    && firstUnits > 0
    && secondUnits > 0
    && firstUnits < (unitsPerMeasure * 0.92)
    && secondUnits > (firstUnits * 1.2);

// Expanded measure index (measure 1 in tune data) -> physical image index in this manifest.
const measureMap = [];
const measureStartImage = hasPickup ? 1 : 0;
for (let mi = 0; mi < Math.max(0, measures.length - measureStartImage); mi++) {
    measureMap.push(mi + measureStartImage);
}

for (let i = 0; i < measures.length; i++) {
    const measureNum = hasPickup ? i : (i + 1);
    const paddedNum  = String(measureNum).padStart(3, '0');
    const svgFile    = path.join(outDir, `m${paddedNum}.svg`);
    const pngFile    = path.join(outDir, `m${paddedNum}.png`);

    // Build a standalone ABC snippet for this one measure
    // Disable auto grace-note slurs; keep only explicit slurs/ties from ABC.
    const snippet = `${headerClean}\n%%graceslurs 0\n|${measures[i]}|\n`;

    const measureUnits = estimateMeasureUnits(measures[i]);
    const measureStaffWidth = resolveStaffWidth(measureUnits, unitsPerMeasure);

    // Render into a fresh div
    const div = window.document.createElement('div');
    window.document.body.appendChild(div);

    try {
        abcjs.renderAbc(div, snippet, {
            staffwidth:    measureStaffWidth,
            paddingtop:    2,
            paddingbottom: 2,
            paddingleft:   0,
            paddingright:  0,
            add_classes:   true,
            proportional:  true,
        });

        const svgEl = div.querySelector('svg');
        if (!svgEl) {
            console.warn(`  m${paddedNum}: no SVG produced — skipping`);
            renderFailed = true;
            window.document.body.removeChild(div);
            continue;
        }

        // Remove clef (repeated in every measure — not needed for continuous strip)
        div.querySelectorAll('.abcjs-clef').forEach(el => el.remove());
        // Remove time signature (repeated in every measure — not needed)
        div.querySelectorAll('.abcjs-time-signature').forEach(el => el.remove());
        // Remove volta/ending brackets (cause inconsistent measure heights)
        div.querySelectorAll('.abcjs-ending').forEach(el => el.remove());

        // ---- Milestone B-2: Extract staff geometry from SVG ----
        const topLine = div.querySelector('.abcjs-top-line');
        let staffTopPx = 0;
        let staffLeftPx = 0;
        let staffRightPx = measureStaffWidth;
        if (topLine) {
            const b = pathBounds(topLine.getAttribute('d') || '');
            if (b) {
                staffTopPx = b.minY;
                staffLeftPx = b.minX;
                staffRightPx = b.maxX;
            }
        }

        let staffBottomPx = staffTopPx + 40;
        const staffPaths = [...div.querySelectorAll('.abcjs-staff path')];        if (staffPaths.length > 0) {
            let maxStaffY = -Infinity;
            for (const p of staffPaths) {
                const b = pathBounds(p.getAttribute('d') || '');
                if (b && b.maxY > maxStaffY) maxStaffY = b.maxY;
            }
            if (Number.isFinite(maxStaffY)) {
                staffBottomPx = maxStaffY;
            }
        }

        let contentLeft = Infinity, contentRight = -Infinity;

        const firstBarlineX = getFirstBarlineX(svgEl);
        const leftAnchorX = getFirstNoteTranslateX(svgEl);
        const leftAnchorBounds = computeLeftAnchorBounds(svgEl);
        const playableBounds = computePlayableBounds(svgEl);
        const musicBounds = computeMusicBounds(svgEl);
        // Option 3: use the first barline X as the hard-crop anchor so the PNG left
        // edge aligns to the measure barline and the first beat is at x≈0 in the image.
        // Fall back to playable-note bounds if no barline is detected.
        if (Number.isFinite(firstBarlineX)) {
            contentLeft = firstBarlineX - 1;   // 1px safety so barline stroke is not clipped
        } else if (leftAnchorBounds) {
            contentLeft = leftAnchorBounds.minX - 1;
        } else if (playableBounds) {
            contentLeft = playableBounds.minX - 1;
        } else if (Number.isFinite(leftAnchorX)) {
            contentLeft = leftAnchorX - 1;
        }
        if (musicBounds) {
            if (!Number.isFinite(contentLeft)) contentLeft = musicBounds.minX;
            contentRight = musicBounds.maxX;
        }

        if (!isFinite(contentLeft) || !isFinite(contentRight) || contentRight <= contentLeft) {
            const vbAttr = svgEl.getAttribute('viewBox');
            const vbWidth = vbAttr ? parseFloat(vbAttr.split(' ')[2]) : measureStaffWidth;
            contentLeft = 0;
            contentRight = vbWidth;
        }

        if (contentLeft > contentRight - 4) {
            contentLeft = contentRight - 4;
        }

        // Beat anchors: x-position of each beat's first main note, image-relative.
        // Called here so contentLeft is finalised and anchors are in image-space.
        const beatAnchors = computeBeatAnchors(svgEl, measures[i], beatsPerMeasure, unitsPerBeat, contentLeft);

        // ---- Milestone B-3: Normalise via viewBox rewrite ----
        const symbolBounds = INCLUDE_SYMBOL_VERTICAL_EXTENTS ? computeSymbolBounds(svgEl) : null;
        const staffHeightPx = staffBottomPx - staffTopPx;
        const vbX = contentLeft;
        const vbWidth = Math.max(1, contentRight - contentLeft);

        let vbTop = staffTopPx - STAFF_TOP_TARGET;
        let vbBottom = staffBottomPx + STAFF_BOT_PAD;
        if (symbolBounds) {
            vbTop = Math.min(vbTop, symbolBounds.minY - CONTENT_EXTRA_PAD);
            vbBottom = Math.max(vbBottom, symbolBounds.maxY + CONTENT_EXTRA_PAD);
        }
        let vbHeight = Math.max(1, vbBottom - vbTop);
        if (LOCK_UNIFORM_IMAGE_HEIGHT) {
            if (lockedImageHeightPx === null) {
                lockedImageHeightPx = Math.round(vbHeight);
            }
            vbHeight = lockedImageHeightPx;
            vbBottom = vbTop + vbHeight;
        }

        svgEl.setAttribute('viewBox', `${vbX} ${vbTop} ${vbWidth} ${vbHeight}`);
        svgEl.setAttribute('width', String(vbWidth));
        svgEl.setAttribute('height', String(vbHeight));

        // Add grey background rect
        // when vbX/vbTop are negative.
        const bgRect = window.document.createElementNS('http://www.w3.org/2000/svg', 'rect');
        bgRect.setAttribute('x', String(vbX));
        bgRect.setAttribute('y', String(vbTop));
        bgRect.setAttribute('width', String(vbWidth));
        bgRect.setAttribute('height', String(vbHeight));
        bgRect.setAttribute('fill', '#d6d6d6');
        svgEl.insertBefore(bgRect, svgEl.firstChild);

        // Add XML namespace so resvg accepts it
        svgEl.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
        const svgContent = '<?xml version="1.0" encoding="UTF-8"?>\n' + svgEl.outerHTML;
        fs.writeFileSync(svgFile, svgContent, 'utf8');

        // Rasterisation is deferred: the canvas width is tune-wide and cannot be known until
        // every measure's engraved content width has been measured.
        const finalHeight = LOCK_UNIFORM_IMAGE_HEIGHT
            ? lockedImageHeightPx
            : Math.round(vbHeight);

        pendingMeasures.push({
            paddedNum,
            svgFile,
            pngFile,
            contentLeft,
            contentRight,
            contentWidth: vbWidth,
            finalHeight,
            staffHeightPx,
            staffTopPx,
            staffBottomPx,
            beatAnchors,
            measureUnits,
            measureStaffWidth
        });
    } catch (err) {
        renderFailed = true;
        console.error(`  m${paddedNum}: error — ${err.message}`);
    }

    window.document.body.removeChild(div);
}

// ---- Pass 2: rasterise every measure at one tune-wide canvas width ----
let maxContentWidth = 0;
for (const p of pendingMeasures) {
    if (p.contentWidth > maxContentWidth) maxContentWidth = p.contentWidth;
}

let canvasWidth;
let canvasWidthSource;
if (EXPLICIT_IMAGE_WIDTH !== null) {
    canvasWidth = EXPLICIT_IMAGE_WIDTH;
    canvasWidthSource = 'settings.image_width';
} else if (maxContentWidth > 0) {
    canvasWidth = Math.round(maxContentWidth + CANVAS_CONTENT_PADDING_PX);
    canvasWidthSource = 'content';
} else {
    canvasWidth = staffWidth;
    canvasWidthSource = 'argv fallback';
}

console.log(`Canvas width: ${canvasWidth}px (source: ${canvasWidthSource}, max content: ${maxContentWidth.toFixed(1)}px, padding: ${CANVAS_CONTENT_PADDING_PX}px)`);

for (const p of pendingMeasures) {
    let dimensions;
    try {
        execFileSync(resvgPath, ['--width', String(canvasWidth), '--height', String(p.finalHeight), p.svgFile, p.pngFile], { stdio: 'inherit' });
        dimensions = pngSize(p.pngFile);
    } catch (err) {
        renderFailed = true;
        console.error(`  m${p.paddedNum}: rasterise error — ${err.message}`);
        if (fs.existsSync(p.svgFile)) fs.unlinkSync(p.svgFile);
        continue;
    }
    if (fs.existsSync(p.svgFile)) fs.unlinkSync(p.svgFile);

    // ---- Milestone B-1: Emit image_meta entry ----
    const metaEntry = {
        file: `m${p.paddedNum}.png`,
        width_px: dimensions.width,
        height_px: dimensions.height,
        staff_top_px: STAFF_TOP_TARGET,
        staff_bottom_px: STAFF_TOP_TARGET + p.staffHeightPx,
        content_left_px: p.contentLeft,
        content_right_px: p.contentRight
    };
    if (p.beatAnchors) metaEntry.beat_anchors = p.beatAnchors;
    imageMeta.push(metaEntry);

    console.log(`  m${p.paddedNum} → ${path.basename(p.pngFile)} (staff: ${p.staffTopPx.toFixed(1)}-${p.staffBottomPx.toFixed(1)}, height: ${p.finalHeight}, units: ${p.measureUnits}, staffwidth: ${p.measureStaffWidth}, content: ${p.contentWidth.toFixed(1)})`);
    manifest.push(`m${p.paddedNum}.png`);
}

// Write manifest JSON
const manifestFile = path.join(outDir, 'score_images.json');
const outputManifest = {
    tune: tuneName,
    images: manifest,
    image_meta: imageMeta,
    bar_count: hasPickup ? Math.max(0, manifest.length - 1) : manifest.length,
    playback_to_image: Array.from({ length: hasPickup ? Math.max(0, manifest.length - 1) : manifest.length }, (_, index) => index + (hasPickup ? 1 : 0)),
    snippet_durations: pendingMeasures.slice(hasPickup ? 1 : 0).map(p => p.measureUnits),
    measure_map: measureMap,
    pickup_image_index: hasPickup ? 0 : -1,
    has_pickup: hasPickup,
    units_per_measure: unitsPerMeasure,
    beats_per_measure: beatsPerMeasure
};
if (selectedPartVoice) outputManifest.part_voice = selectedPartVoice;
fs.writeFileSync(manifestFile, JSON.stringify(outputManifest, null, 2), 'utf8');
console.log(`\nManifest written: ${manifestFile} (${manifest.length} images, ${imageMeta.length} metadata entries)`);
if (renderFailed) process.exitCode = 1;
