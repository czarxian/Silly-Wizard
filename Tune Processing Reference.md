# 📘 Tune Processing Reference Document
### Backend architecture, current implementation status, and the Prepared ABC prototype boundary

---

## 1. Purpose and scope

This document defines the intended backend architecture for the project and the conceptual model that the team is building toward.

This is a development project. Backward compatibility is not required. The conceptual model is the intended future architecture, and the current runtime contract may evolve as the pipeline matures.

The current runtime may still reflect an earlier or transitional implementation, but the authoritative design target is the conceptual model described here.

The project may currently follow a manifest + compiled-cache model, but that is not treated as a permanent compatibility boundary. The architecture is allowed to evolve as the tune pipeline becomes more formal and complete.

This reference therefore acts as the design target while still acknowledging the current implementation reality.

---

## 2. Canonical architecture in the current codebase

The current implementation is centered on these artifacts:

- tune.meta.json — the manifest that marks the folder as a tune and stores authored metadata
- source .abc file — the ABC source for that tune, identified from the manifest
- .compiled.json — the compiled tune cache produced by the compile pipeline

The working model is:

- ABC source is the authored input
- compile stages produce a structured compiled tune envelope
- the manifest preserves identity and authored settings
- runtime playback resolves the tune from the compiled cache and runtime config
- the app rebuilds stale or missing compiled data from source ABC when needed

This is the real architecture currently implemented in the backend.

---

## 3. Current artifact model

### 3.1 Manifest

The manifest is the identity layer for a tune.

It is stored in:

- tune.meta.json

It contains:

- tune identity
- descriptive metadata
- authored player settings
- annotation data
- artifact names such as the source ABC and compiled cache

The project treats the manifest as the source of truth for whether a folder is a valid tune.

### 3.2 Source ABC

The source ABC file is a sibling file inside the tune folder, identified by the manifest.

The source is not rewritten by runtime logic.

### 3.3 Compiled cache

The compiled cache is a .compiled.json artifact generated from the ABC source.

It contains the structural representation of the tune in compiled form, including:

- structure data
- beat grid data
- event arrays
- annotations
- provenance metadata

The cache is validated and rebuilt as needed when source or config changes invalidate it.

### 3.4 Runtime projection

Runtime playback and scoring do not consume a separate exported “Prepared ABC” file or a set of separate layer JSON exports.

Instead, they consume:

- the compiled tune envelope
- runtime playback config
- tune authored settings
- global rule catalogs

This is the active backend contract.

---

## 4. Conceptual layers vs. persisted architecture

The following layer names are useful as conceptual tools, but they are not currently separate exported files in the live backend architecture.

| Conceptual layer | Meaning | Current status |
|---|---|---|
| L0 / Raw ABC | The authored ABC source | Active |
| L1 / Prepared ABC | Repeat- and ending-expanded linear ABC text; renders in abc2svg and feeds the parser | Planned |
| L2 / Structure | Measures, parts, pickup state, canonical boundaries | Active within compiled data |
| L3 / Beat grid | Unit-space beat timing grid | Active within compiled data |
| L4 / Events | Flattened event timeline in unit space | Active within compiled data |
| L5 / Annotations | User-authored metadata and notes | Active in manifest |
| L6 / Tune settings | Player-selected rhythm, pulse, grouping, embellishment choices | Active in manifest authored data |
| L7 / Model performance | Ideal target performance | Planned |
| L8 / Captured performance | Player’s actual played data | Planned |

Important rule:

- Conceptual layers are valid design labels.
- They are not equivalent to separate persisted files in the current implementation.
- The current codebase persists the manifest and compiled cache, not a full multi-file extracted layer stack.

---

## 5. Current workflow

### 5.1 Authoring workflow

The current workflow is:

1. ABC is authored or imported.
2. The backend validates the input.
3. The compiled tune is generated.
4. The compiled cache is written as .compiled.json.
5. The manifest is written or refreshed as tune.meta.json.
6. The runtime loads the tune from the manifest-backed compiled cache.

### 5.2 Runtime workflow

The runtime workflow is:

1. scan the tune folder
2. detect a valid tune by the manifest
3. read manifest metadata
4. read the source ABC and compiled cache as needed
5. rebuild stale compiled data if validation fails
6. project the compiled structure into runtime playable events and playback timing

### 5.3 Player-authored settings

Player setting choices are stored in the manifest under authored data, for example:

- pointing profile
- pulse profile
- grouping profile
- embellishment variant set
- tempo defaults

These are runtime choices affecting playback behavior, not the musical source itself.

---

## 6. Future concepts that are intentionally planned, not implemented

The following items are project direction, not current runtime behavior:

- Prepared ABC export artifact
- separate exported layer files for structure / beat grid / event layers
- model-performance target capture
- captured-performance recording for actual player output
- full multi-layer authoring/export pipeline

These items should remain explicitly marked as planned until implemented and validated.

---

## 7. Current status summary

The current backend is already beyond a simple “ABC in, JSON out” workflow. It has:

- manifest-based tune detection
- compile validation and provenance checks
- compiled-cache rebuild logic
- canonical loader logic
- runtime preprocessing and playback build flow

What it does not yet have is a finalized Prepared ABC artifact pipeline or a full multi-layer serialized export contract.

That distinction is important: the project is in a manifest + compiled-cache phase, not a full standalone layer-export phase.

---

## 8. Prepared ABC spec (prototype-only definition)

### 8.1 What Prepared ABC is

Prepared ABC is the normalized, deterministic intermediate representation of the tune source that the conceptual model defines as the next step in the pipeline.

It is intended to represent ABC in a form that is easier to reason about before the compiled structure is constructed.

Its purpose is to standardize:

- repeat expansion behavior
- voice/body normalization
- token canonicalization
- structural flattening
- deterministic parsing assumptions

This is the intended future architecture, not merely a compatibility layer for the current runtime.

### 8.2 What Prepared ABC is not

Prepared ABC is not:

- a replacement for the source ABC
- a replacement for the manifest
- a replacement for the compiled cache
- a required compatibility artifact for current gameplay
- a file that must remain stable across all old runtime builds

It is also not a new production layer contract that must be preserved forever merely because it exists in an earlier version of the runtime. The architecture may evolve without backward-compatibility constraints.

### 8.3 Prototype constraints

Prepared ABC remains a prototype-only addition under these rules:

- no runtime behavior changes are required to define it
- no loader swap-over is required to prototype it
- no gameplay or scheduler contract is frozen by the prototype
- no compiled-cache semantics are required to remain stable for legacy support
- no production export path is required before design approval
- the prototype must remain review-only and comparison-based
- all outputs are evaluated against the intended future model and may be changed freely as the design evolves

This prototype exists to clarify the future architecture, not to preserve the current runtime as a stable contract.

---

## 9. Implementation boundary

Prepared ABC is part of the intended future architecture and should be treated as a design step that may evolve without preserving legacy behavior.

The working sequence is:

1. align the conceptual model with the current codebase enough to understand the current state
2. define the Prepared ABC prototype boundary
3. prototype the normalized representation in review-only form
4. compare it against the intended compiled output model
5. decide whether Prepared ABC becomes a formal layer, a compile-stage refinement, or a transitional design artifact

This does not require preserving the current runtime contract. The project is explicitly allowed to evolve the runtime as the architecture matures.

---

## 10. Short design note for future work

The current project may still be in a transitional implementation phase, but the conceptual model is the intended future architecture and is not constrained by backward compatibility.

Prepared ABC should therefore be treated as a design prototype for the target pipeline, not as a compatibility layer for any existing runtime contract.

---

## 11. Target artifact set

The compiled cache is replaced by separately addressable artifacts, each with a single producer.
Prepared ABC is **ABC text**, not JSON, because abc2svg must render it directly.

| Artifact | Format | Produced by | Contents |
|---|---|---|---|
| `<Tune>.abc` | ABC text | Author | L0 raw source; never rewritten by the pipeline |
| `<Tune>.prepared.abc` | ABC text | L0 -> L1 | Normalized and fully expanded; linear; the only render and parse input |
| `<Tune>.structure.json` | JSON | compile | L2 parts, measures, pickup pairing, measure UIDs, repeat-pass origin |
| `<Tune>.beatgrid.json` | JSON | compile | L3 unit-space beats and per-measure beat counts |
| `<Tune>.events.json` | JSON | compile | L4 per-voice unit-space events with ornament attachments |
| `<Tune>.provenance.json` | JSON | all producers | Hash chain binding every artifact above to its inputs |
| `tune.meta.json` | JSON | authoring | Identity, authored settings, annotations; not regenerable |
| `score/` | SVG/PNG + manifest | abc2svg | Rendered from `<Tune>.prepared.abc` only |

**Exactly two ABC files exist per tune: raw and prepared.** Normalization and expansion are stages
within one transform; their intermediate results are not persisted.

The controlling rule: **score images and events are derived from the same file.** Any bar visible
in the rendered score is the same bar the scheduler plays, by construction rather than by
reconciliation.

---

## 12. Prepared ABC canonical form

### 12.1 Document shape

```
<header block>
V:<canonical_voice_name>
P:1
<music lines>
P:2
<music lines>
V:<next_canonical_voice_name>
P:1
<music lines>
```

Rules:

- Headers appear once, at the top.
- Each voice is introduced by a single `V:` line carrying a canonical voice name.
- Parts within a voice are delimited by explicit `P:1`, `P:2`, … renumbered sequentially.
- A repeat block is always contained within one part and never straddles a part boundary.
- Line breaks from the raw source are preserved, because they drive staff layout in abc2svg and
  are later used to structure the display of measures and parts.
- Comments in the raw source are dropped and are never emitted into Prepared ABC.

### 12.2 Header block

The transform emits a normalize step so the recognised set can be extended without changing the
rest of the pipeline. The initial set is:

| Field | Meaning |
|---|---|
| `X:` | Reference number |
| `T:` | Title |
| `M:` | Meter |
| `L:` | Unit (default note length) |
| `R:` | Rhythm |
| `C:` | Composer |
| `Q:` | Tempo (default) |
| `K:` | Key |

Fields outside this set are preserved but not interpreted. A missing `T:` is a warning, not a
failure.

### 12.3 Part detection

Applied per voice:

1. **Explicit `P:` markers are controlling.** Existing numbers are discarded and reassigned
   sequentially, so later stages may assume `P:1, P:2, …` with no gaps.
2. **Otherwise the voice is a single part**, and the transform warns.

Barline-based part inference is deliberately excluded. Its failure mode is silent and wrong:
`The Simon Fraser University Pipe Band` is musically three parts but resolves to two under
`||` / internal `|]` scanning, with nothing to signal the error. Requiring explicit markers turns
that into a warning at import, and the remedy — adding `P:` lines to the raw ABC — is the same
either way.

`|:`, `:|`, `||`, `|]` and `[|` are never part boundaries. A repeat block is always contained
within one part.

### 12.4 Construct handling

| Construct | Treatment in Prepared ABC |
|---|---|
| `\|:` … `:\|` with no endings | Body emitted twice, separated by an ordinary barline |
| `\|:` BODY `\|1` E1 `\|2` E2 `:\|` | `BODY \| E1 \|` then `BODY \| E2 \|` |
| Numbered endings beyond `\|2` | Same rule, one body copy per ending; three or more endings must be supported |
| `:\|\|` | Recognised as a repeat end by longest-match-first, ahead of `:\|` |
| `[\|` | Ordinary barline; never a repeat or part boundary |
| `\|]` | Terminator; appended to the final music line if absent |
| Final `\|\|` | Converted to `\|]` |
| `V:` / `P:` / header fields | Preserved verbatim through expansion |
| Notes, ties, tuplets, `{...}` ornaments, `>` `<` broken rhythm | Copied byte-for-byte; never rewritten |
| Line breaks | Preserved |

### 12.5 Line breaks under expansion

Each pass reproduces the line structure of the source region it copies, and a numbered ending is
appended to the line on which its marker appeared. A repeat whose body spans two source lines and
whose endings sit at the end of the second therefore emits four lines, each carrying the same bar
count as its source line — which is how the tune would be written out by hand.

A repeat start or an ending marker appearing mid-line is where this rule becomes ambiguous, so
both are reported. The usual intent is that each pass contributes the same number of measures to
the line; where it does not, the raw ABC needs rework.

### 12.6 Scope: report, do not repair

The transform's job is to emit solid, standard-conforming ABC. It is not required to accept every
malformed input. When the source cannot be read cleanly — doubled brackets, stray `]`, an unclosed
repeat, an unrecognised voice — the correct outcome is a clear warning identifying the file for
rework, not a heroic recovery. Surfacing bad input is a feature.

### 12.7 Determinism

The same raw ABC must always yield byte-identical Prepared ABC, because the hash of that text is
what binds the rendered score to the compiled layers. Emitted lines are trimmed at both ends;
interior spacing is preserved verbatim and line breaks are never altered.

### 12.8 Host-independent

The transform is defined over text, not over a spreadsheet. In particular there is **no** length
limit on the output; the 32,767-character ceiling in the originating Excel workflow is a property
of the host cell, not of the format.

### 12.9 Diagnostics

Structural problems are collected as non-blocking warnings and expansion continues, matching the
existing `tune_diagnostics_*` model. Warn on: an unclosed `|:`, a `:|` with no start, a numbered
ending outside an active repeat, an unrecognised voice name, and a missing `T:` title. Preserve
unknown but non-fatal content rather than discarding it.

---

## 13. Repeat provenance

Expansion destroys the information that a bar came from a repeat or from a numbered ending.
That information is **not** recorded in the ABC text — Prepared ABC carries no comments.

Instead, the transform returns it as a side output, consumed by the structure builder and stored
in `<Tune>.structure.json`.

Granularity is the **emitted segment**, not the individual measure: for each part, an ordered list
of `{pass, ending, bar_count}`. The structure builder walks bars and assigns origin from that list.
Recording it per measure would instead require a parallel array kept aligned with an independent
measure count — two counters that can silently disagree. Segment granularity carries the same
information without that coupling.

This is what allows a bar to be identified as "measure 4, repeat 2" rather than an opaque
"measure 8", without polluting the file that abc2svg renders. If it ever proves burdensome it can
be dropped, since nothing in the render path depends on it.

---

## 14. Global rule catalogs

Rule data stays in shared catalogs; `tune.meta.json` stores only **IDs** referencing them.

- `datafiles/config/rhythm_rules.json` — pointing, pulse and grouping profiles, plus defaults
- `datafiles/embellishments.json` — embellishment patterns, variant sets, per-note ornament definitions

---

## 15. Known gaps between this spec and the current parser

These must be closed before Prepared ABC can be produced and consumed inside GML.

| Gap | Detail |
|---|---|
| `P:` lines are discarded | `abc_line_is_header` treats `P:` as a header, so the body extractor drops it; `tune_compile_stage_build_structure` then hardcodes `part_id: "1"`. Parts are invisible to the `m:<part_id>:<index>` UID scheme. |
| Voice naming | A `V:` line whose id *is* the canonical name resolves by declaration index instead, so a lone `V:drums_snare` is misnamed `pipes_melody`. |
| Voice vocabulary | The canonical list includes `pipes_harmony4`, `drums_snare2`, `drums_tenor`, `drums_bass` and `backing1..4`; the current index fallback stops at `pipes_harmony3`. |
| `:\|\|` | Matched as `:\|` plus a stray `\|`, producing a spurious bar event. Longest-match-first is required. |
| Endings beyond `\|2` | The tokeniser knows only `\|1`, `\|2`, `[1`, `[2`; `\|3` degrades to a bar plus an unknown-character warning. |
| `+:` continuation fields | Not recognised as a header, so a surviving `+:` line is tokenised as music. |
| Expansion operates on tokens | `abc_expand_repeats` runs after line breaks, comments and `P:` lines have been discarded, so it cannot emit ABC text. A line-oriented text transformer is required instead. |

Once Prepared ABC is the parser's input, `tune_compile_stage_expand_repeats` remains a permanent
no-op, because expansion has already happened upstream.

---

## 16. Open decisions

- Whether `.compiled.json` is retained briefly as a regenerable convenience bundle or removed at
  cutover.
- Whether a second, repeat-signs-intact render is ever needed for a print view.
- Whether beat anchors continue to be computed from the beat grid, or are extracted from abc2svg
  output once both derive from the same file.
