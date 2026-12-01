/// @function embellishment_voice_canonical(voice)
/// @description Resolve a runtime voice label to its embellishment family ("pipes", "drums", "none", ...)
///              via the voice registry. Unregistered labels pass through unchanged for forward compatibility.
/// @param {string} voice  Runtime or library voice label
/// @returns {string}  Embellishment family for registered voices; otherwise the trimmed lower-case label
function embellishment_voice_canonical(voice) {
    var canonical = string_lower(string_trim(string(voice)));
    var _entry = voice_registry_entry_for_voice(canonical);
    if (!is_undefined(_entry)) return _entry.embellishment_family;
    return canonical;
}

/// @function embellishment_csv_parse_line(line)
/// @description Parses one CSV line, including quoted commas and escaped quotes.
/// @param {string} line  CSV line
/// @returns {array}  Parsed field values
function embellishment_csv_parse_line(line) {
    var fields = [];
    var field = "";
    var quoted = false;
    var length = string_length(line);
    for (var i = 1; i <= length; i++) {
        var character = string_char_at(line, i);
        if (character == chr(34)) {
            if (quoted && i < length && string_char_at(line, i + 1) == chr(34)) {
                field += chr(34);
                i += 1;
            } else {
                quoted = !quoted;
            }
        } else if (character == "," && !quoted) {
            array_push(fields, string_trim(field));
            field = "";
        } else {
            field += character;
        }
    }
    array_push(fields, string_trim(field));
    return fields;
}

/// @function embellishment_csv_value(fields, header, name)
/// @description Reads a named field from a parsed CSV row.
/// @param {array} fields  Parsed row fields
/// @param {struct} header  Field-name to column-index map
/// @param {string} name  Field name
/// @returns {string}  Field value or an empty string
function embellishment_csv_value(fields, header, name) {
    if (!variable_struct_exists(header, name)) return "";
    var index = variable_struct_get(header, name);
    return (index >= 0 && index < array_length(fields)) ? string(fields[index]) : "";
}

/// @function load_embellishment_library(filepath)
/// @description Loads and validates the canonical embellishment CSV into normalized runtime structs.
/// @param {string} filepath  Path to the canonical embellishment CSV
/// @returns {array}  Validated array of embellishment structs; empty array if unavailable
/// @reads   none (file system only)
/// @writes  none (caller stores result into global.emb_library)
/// @objects none
/// @callers obj_game_controller Create_0

function load_embellishment_library(filepath) {
    show_debug_message("load_embellishment_library: Attempting to load from: " + filepath);
    show_debug_message("  working_directory: " + working_directory);
    show_debug_message("  file_exists: " + string(file_exists(filepath)));
    if (!file_exists(filepath)) {
        show_debug_message("  ✗ File not found! Embellishment library will be empty.");
        show_debug_message("  Tried path: " + filepath);
        return array_create(0);
    }

    var file = file_text_open_read(filepath);
    var library = [];
    var header = {};
    var line_number = 0;
    var rejected = 0;
    var seen_ids = {};
    while (!file_text_eof(file)) {
        var line = file_text_read_string(file);
        file_text_readln(file);
        line_number += 1;
        if (string_trim(line) == "") continue;
        var fields = embellishment_csv_parse_line(line);
        if (line_number == 1) {
            for (var h = 0; h < array_length(fields); h++) variable_struct_set(header, fields[h], h);
            continue;
        }
        var emb_id = embellishment_csv_value(fields, header, "emb_id");
        if (emb_id == "" || emb_id == "Stable unique ID") continue;
        var category = embellishment_csv_value(fields, header, "category");
        var variant_id = embellishment_csv_value(fields, header, "variant_id");
        var name = embellishment_csv_value(fields, header, "name");
        var pattern = embellishment_csv_value(fields, header, "pattern");
        var components = embellishment_csv_value(fields, header, "components");
        var timing_ratio = embellishment_csv_value(fields, header, "timing_ratio");
        var anchor_text = embellishment_csv_value(fields, header, "anchor");
        var prior_note = embellishment_csv_value(fields, header, "prior_note");
        var target_note = embellishment_csv_value(fields, header, "target_note");
        var voice = embellishment_voice_canonical(embellishment_csv_value(fields, header, "voice"));
        var component_count = array_length(string_split(components, ","));
        var timing_count = array_length(string_split(timing_ratio, ","));
        var valid = category != "" && name != "" && pattern != "" && components != ""
            && timing_ratio != "" && prior_note != "" && target_note != "" && voice != ""
            && component_count == timing_count;
        var anchor_value = string_lower(anchor_text);
        var anchor_index = 0;
        if (anchor_value == "lead" || anchor_value == "trail") {
            anchor_index = (anchor_value == "lead") ? component_count + 1 : component_count;
        } else if (anchor_text != "" && real(anchor_text) >= 1 && real(anchor_text) <= component_count) {
            anchor_index = floor(real(anchor_text));
        } else if (anchor_text == "0") {
            anchor_index = 1;
            show_debug_message("[EMB] WARNING legacy anchor 0 normalized to 1: " + emb_id);
        } else if (anchor_text == "") {
            anchor_index = component_count + 1;
            anchor_value = "lead";
        } else {
            valid = false;
        }
        var is_default_text = string_trim(embellishment_csv_value(fields, header, "is_default"));
        var is_default = (is_default_text != "") && real(is_default_text) > 0;
        if (valid && variable_struct_exists(seen_ids, emb_id)) {
            rejected += 1;
            show_debug_message("[EMB] ERROR duplicate embellishment ID: " + emb_id);
            continue;
        }
        if (!valid) {
            rejected += 1;
            show_debug_message("[EMB] ERROR invalid row " + emb_id + " at CSV line " + string(line_number));
            continue;
        }
        variable_struct_set(seen_ids, emb_id, true);
        array_push(library, {
            emb_id: emb_id, emb_name: name, name: name, alias: embellishment_csv_value(fields, header, "alias"),
            category: category, variant_id: variant_id, is_default: is_default, pattern: pattern,
            components: components, notes: components, timing_ratio: timing_ratio, timing: timing_ratio,
            anchor: anchor_value, anchor_index: anchor_index, prior_note: prior_note, target_note: target_note,
            voice: voice, canntaireachd: embellishment_csv_value(fields, header, "canntaireachd"),
            cannt_short: embellishment_csv_value(fields, header, "cannt_short"),
            source_ms: embellishment_csv_value(fields, header, "source_ms"), notes_text: embellishment_csv_value(fields, header, "notes")
        });
    }
    file_text_close(file);
    show_debug_message("  → Parsed " + string(array_length(library)) + " embellishments; rejected=" + string(rejected));
    return library;
}

/// @function find_embellishment(library, pattern, target_note, alt_anchor, alt_timing, prior_note, voice, variant_id)
/// @description Resolves a canonical embellishment by pattern, target, preceding note, voice, and variant.
/// @param {array} library  Array of embellishment structs (typically global.emb_library)
/// @param {string} pattern  Pattern to match (e.g., "gBd")
/// @param {string} target_note  Target note (e.g., "B")
/// @param {real} alt_anchor  Optional anchor override; 0 = use library default
/// @param {string} alt_timing  Optional timing replacement string (e.g., "1,4,1"); "" = use library default
/// @returns {struct}  Embellishment struct with overrides applied, or undefined if not found
/// @reads   none
/// @writes  none
/// @objects none
/// @param {string} prior_note  Preceding melody note; "" uses wildcard fallback
/// @param {string} voice  Instrument voice; defaults to pipes
/// @param {string} variant_id  Requested variant; "" selects the default variant
/// @callers scr_preprocess_tune, tune_compile, tune_author_validate_dependencies

function find_embellishment(library, pattern, target_note, alt_anchor = 0, alt_timing = "", prior_note = "", voice = "pipes", variant_id = "") {
    pattern = string_trim(string(pattern));
    target_note = string_trim(string(target_note));
    prior_note = string_trim(string(prior_note));
    var canonical_voice = embellishment_voice_canonical(voice);
    var target_prior = [];
    var target_any_prior = [];
    var any_target_prior = [];
    var any_target_any_prior = [];
    for (var i = 0; i < array_length(library); i++) {
        var emb = library[i];
        if (string(emb.pattern) != pattern || embellishment_voice_canonical(emb.voice) != canonical_voice) continue;
        if (variant_id != "" && string(emb.variant_id) != variant_id) continue;
        var target_matches = string(emb.target_note) == target_note;
        var target_wildcard = string(emb.target_note) == "*";
        var prior_matches = string(emb.prior_note) == prior_note;
        var prior_wildcard = string(emb.prior_note) == "*";
        if (target_matches && prior_matches) array_push(target_prior, emb);
        else if (target_matches && prior_wildcard) array_push(target_any_prior, emb);
        else if (target_wildcard && prior_matches) array_push(any_target_prior, emb);
        else if (target_wildcard && prior_wildcard) array_push(any_target_any_prior, emb);
    }
    var candidates = [];
    if (array_length(target_prior) > 0) candidates = target_prior;
    else if (array_length(target_any_prior) > 0) candidates = target_any_prior;
    else if (array_length(any_target_prior) > 0) candidates = any_target_prior;
    else candidates = any_target_any_prior;
    if (array_length(candidates) == 0) return undefined;
    var result = undefined;
    for (var c = 0; c < array_length(candidates); c++) {
        if (bool(candidates[c].is_default)) {
            if (!is_undefined(result)) return undefined;
            result = candidates[c];
        }
    }
    if (is_undefined(result) && array_length(candidates) == 1) result = candidates[0];
    if (is_undefined(result)) return undefined;
    return apply_embellishment_overrides(result, alt_anchor, alt_timing);
}

/// @function apply_embellishment_overrides(emb, alt_anchor, alt_timing)
/// @description Creates a copy of an embellishment struct with per-instance anchor/timing overrides applied.
/// @param {struct} emb  Base embellishment struct from the library
/// @param {real} alt_anchor  Anchor override; 0 = no override, use emb.anchor_index
/// @param {string} alt_timing  Timing string override; "" = no override; element count must match library
/// @returns {struct}  New embellishment struct (library original is not modified)
/// @reads   none
/// @writes  none
/// @objects none
/// @callers find_embellishment

function apply_embellishment_overrides(emb, alt_anchor, alt_timing) {
    // Create a copy so we don't modify the library
    var result = {};
    if (is_struct(emb)) {
        variable_struct_set(result, "emb_id", variable_struct_get(emb, "emb_id"));
        variable_struct_set(result, "emb_name", variable_struct_get(emb, "emb_name"));
        variable_struct_set(result, "pattern", variable_struct_get(emb, "pattern"));
        variable_struct_set(result, "target_note", variable_struct_get(emb, "target_note"));
        variable_struct_set(result, "notes", variable_struct_get(emb, "notes"));
        variable_struct_set(result, "timing", variable_struct_get(emb, "timing"));
        variable_struct_set(result, "anchor_index", variable_struct_get(emb, "anchor_index"));
        variable_struct_set(result, "category", variable_struct_get(emb, "category"));
    }
    
    // Apply anchor override if present
    if (alt_anchor > 0) {
        variable_struct_set(result, "anchor_index", alt_anchor);
    }
    
    // Apply timing override if present and valid
    if (alt_timing != "" && alt_timing != undefined) {
        var lib_timing_array = is_struct(emb) ? string_split(string(variable_struct_get(emb, "timing")), ",") : [];
        var alt_timing_array = string_split(alt_timing, ",");
        
        // Only use override if element count matches
        if (array_length(alt_timing_array) == array_length(lib_timing_array)) {
            variable_struct_set(result, "timing", alt_timing);
        }
        // Otherwise keep library default (silent fallback)
    }
    
    return result;
}

/// @function embellishment_to_notes(emb_def, target_duration_ms, preceding_duration_ms, bpm, grace_override_ms)
/// @description Expands an embellishment definition into per-note timings with BPM scaling and duration constraints.
/// @param {struct} emb_def  Embellishment struct (from find_embellishment)
/// @param {real} target_duration_ms  Duration of the target note in milliseconds
/// @param {real} preceding_duration_ms  Duration of the preceding note in milliseconds
/// @param {real} bpm  Tempo in beats per minute (used for gracenote unit scaling)
/// @param {real} grace_override_ms  Override for gracenote unit duration; 0/undefined = compute from BPM
/// @returns {array}  Array of note structs: [{note: string, duration_ms: real}, ...]
/// @reads   global.EMBELLISHMENT_CONFIG
/// @writes  none
/// @objects none
/// @callers scr_preprocess_tune

function embellishment_to_notes(emb_def, target_duration_ms, preceding_duration_ms, bpm, grace_override_ms) {
    
    var notes_text = "";
    var timing_text = "";
    var anchor_value = 0;
    if (is_struct(emb_def)) {
        if (variable_struct_exists(emb_def, "notes")) {
            notes_text = string(variable_struct_get(emb_def, "notes"));
        }
        if (variable_struct_exists(emb_def, "timing")) {
            timing_text = string(variable_struct_get(emb_def, "timing"));
        }
        if (variable_struct_exists(emb_def, "anchor_index")) {
            anchor_value = real(variable_struct_get(emb_def, "anchor_index"));
        }
    }
    var notes_array = string_split(notes_text, ",");
    var timing_array = string_split(timing_text, ",");
    var anchor_index = floor(anchor_value) - 1;  // Convert to 0-based
    
    // Semantics:
    // - anchor_index < 0  → all notes steal from target
    // - 0 ≤ anchor_index < count → notes before anchor steal from preceding; anchor and after steal from target
    // - anchor_index ≥ count → all notes steal from preceding
    
    var result = array_create(array_length(notes_array));
    
    // ============ CONSTRAINT CASCADE: BPM-SCALED UNIT + FIT TO PRECEDING/TARGET ============
    
    var cfg = global.EMBELLISHMENT_CONFIG;
    var gracenote_unit_ms;
    if (!is_undefined(grace_override_ms) && real(grace_override_ms) > 0) {
        gracenote_unit_ms = real(grace_override_ms);
    } else {
        var bpm_delta = bpm - cfg.reference_bpm;
        gracenote_unit_ms = cfg.gracenote_unit_ms_base + (bpm_delta * cfg.bpm_scaling_factor);
        gracenote_unit_ms = clamp(gracenote_unit_ms, cfg.min_gracenote_ms, cfg.max_gracenote_ms);
    }
    
    // Sum timing units before and at/after anchor
    var before_timing_sum = 0;
    var after_timing_sum = 0;
    var count_notes = array_length(timing_array);
    for (var i = 0; i < count_notes; i++) {
        var tval = real(timing_array[i]);
        if (anchor_index < 0) {
            // All notes steal from target
            after_timing_sum += tval;
        } else if (anchor_index >= count_notes) {
            // All notes steal from preceding
            before_timing_sum += tval;
        } else if (i < anchor_index) {
            before_timing_sum += tval;
        } else {
            after_timing_sum += tval;
        }
    }
    
    // Fit unit to available preceding duration
    if (before_timing_sum > 0 && preceding_duration_ms > 0) {
        var required_before_ms = before_timing_sum * gracenote_unit_ms;
        if (required_before_ms > preceding_duration_ms) {
            gracenote_unit_ms = preceding_duration_ms / before_timing_sum;
        }
    }
    
    // Fit unit to available target duration (with optional max percent cap)
    if (after_timing_sum > 0 && target_duration_ms > 0) {
        var required_after_ms = after_timing_sum * gracenote_unit_ms;
        var max_after_ms = cfg.max_emb_percent * target_duration_ms;
        if (required_after_ms > target_duration_ms) {
            gracenote_unit_ms = target_duration_ms / after_timing_sum;
        }
        if (required_after_ms > max_after_ms) {
            gracenote_unit_ms = min(gracenote_unit_ms, max_after_ms / after_timing_sum);
        }
    }
    
    // Build result durations: each note gets timing_val * unit
    for (var i = 0; i < array_length(notes_array); i++) {
        var note = string_trim(notes_array[i]);
        var timing_val = real(timing_array[i]);
        var duration = timing_val * gracenote_unit_ms;
        result[i] = { note: note, duration_ms: duration };
    }
    
    return result;
}