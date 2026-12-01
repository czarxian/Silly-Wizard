// PHASE 6 PENDING REMOVAL: legacy tune-event JSON loaders remain only for runtime validation.
// Do not add callers. Remove this legacy loader surface after the Phase 6 manual gate passes.
//
// scr_tune_load — Tune JSON loader with validation and remediation
// Purpose: Read, validate, and remediate tune JSON files, then populate `obj_tune`.
// 
// Expected JSON structure:
// {
//   "tune": { title, tempo_default, default_unit_ms, ... },
//   "performance": { channel, instrument_midi_note_base, ... },
//   "metronome": { enabled, beats_per_bar, ... },
//   "events": [ { type, letter, total_units, ... }, ... ]
// }

/// @function scr_tune_load_json(_filename)
/// @description Main entry point: parse, validate, remediate, and load a tune JSON file into global.tune.
/// @param {string} _filename  Path to tune JSON file
/// @returns {bool}  true if load successful, false otherwise
/// @reads   none
/// @writes  global.tune.tune_data (via scr_tune_load_into_global), global.score_lane_sprites, global.score_playback_map, global.score_measure_map
/// @objects global.tune (write)
/// @callers scr_button_scripts scr_tune_OK (single-tune path)
function scr_tune_load_json(_filename) {
    show_debug_message("=== Loading tune: " + string(_filename) + " ===");
    
    // Step 1: Parse JSON file
    var raw_data = scr_tune_parse_json_file(_filename);
    if (raw_data == undefined) {
        return false;
    }
    
    // Step 2: Validate and remediate structure
    var validation = scr_tune_validate_and_remediate(raw_data, _filename);
    if (!validation.valid) {
        show_debug_message("ERROR: Tune validation failed");
        for (var i = 0; i < array_length(validation.errors); i++) {
            show_debug_message("  - " + validation.errors[i]);
        }
        return false;
    }
    
    // Step 3: Load into global.tune
    scr_tune_load_into_global(validation.data, _filename);
    show_debug_message("Tune loaded successfully");
    return true;
}

/// @function scr_tune_load_manifest_struct(_filename)
/// @description Load a manifest-backed tune, rebuilding a missing/stale compiled cache from ABC before returning canonical tune data.
/// @param {string} _filename  Any artifact path inside the tune folder
/// @returns {struct} {ok, tune_data, manifest, diagnostics, cache_rebuilt}
/// @reads tune.meta.json, manifest source ABC and compiled artifact
/// @writes compiled cache and refreshed manifest only when cache identity is stale
/// @objects none
/// @callers scr_tune_load_compiled_json, set loading, scr_tune_workbench_preview_play (accepted tunes only)
function scr_tune_load_manifest_dir_from_artifact(_filename) {
    var _dir = scr_tune_library_get_parent_dir(_filename);
    if (tune_manifest_exists(_dir)) return _dir;

    var _compiled_dir = string_replace_all(_dir, "\\", "/");
    if (string_copy(_compiled_dir, string_length(_compiled_dir) - 8, 9) == "compiled/") {
        var _tune_dir = string_copy(_compiled_dir, 1, string_length(_compiled_dir) - 9);
        if (tune_manifest_exists(_tune_dir)) return _tune_dir;
    }
    return _dir;
}

/// @function scr_tune_load_manifest_struct(_filename)
/// @description Load a manifest-backed tune, rebuilding a workspace cache when required and logging warnings from successful recompiles.
/// @param {string} _filename Any artifact path inside the tune folder.
/// @returns {struct} {ok, tune_data, manifest, diagnostics, cache_rebuilt}
/// @reads tune.meta.json, source ABC, compiled artifact
/// @writes workspace compiled cache and manifest when stale; compile warnings to debug output
/// @objects none
/// @callers scr_tune_load_compiled_json, set loading
function scr_tune_load_manifest_struct(_filename) {
    var _dir = scr_tune_load_manifest_dir_from_artifact(_filename);
    var _manifest = tune_manifest_read(_dir);
    var _diag = tune_diagnostics_create();
    var _result = { ok: false, tune_data: undefined, manifest: _manifest,
        diagnostics: _diag, cache_rebuilt: false };
    if (!is_struct(_manifest)) {
        tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "manifest_missing",
            "No tune.meta.json found in " + _dir + ".");
        return _result;
    }

    var _source = _manifest[$ "source"];
    var _artifacts = _manifest[$ "artifacts"];
    var _abc_name = is_struct(_source) ? string(_source[$ "abc"] ?? "") : "";
    var _compiled_name = is_struct(_artifacts) ? string(_artifacts[$ "compiled"] ?? "") : "";
    if (_abc_name == "") {
        tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "manifest_abc_missing",
            "Manifest does not name an ABC source.");
        return _result;
    }

    var _builtin_root = string_lower(scr_path("tunes_builtin"));
    var _tune_dir_lower = string_lower(string_replace_all(_dir, "\\", "/"));
    var _builtin_root_lower = string_replace_all(_builtin_root, "\\", "/");
    var _is_builtin = string_pos(_builtin_root_lower, _tune_dir_lower) == 1;
    var _source_repaired = false;
    var _abc_name_lower = string_lower(_abc_name);
    var _source_names_prepared = (_abc_name_lower == "prepared.abc")
        || (string_pos(".prepared.abc", _abc_name_lower) > 0);
    if (_source_names_prepared) {
        var _abc_candidates = [];
        var _abc_candidate = file_find_first(_dir + "*.abc", 0);
        while (_abc_candidate != "") {
            array_push(_abc_candidates, _abc_candidate);
            _abc_candidate = file_find_next();
        }
        file_find_close();
        var _raw_source_name = tune_manifest_select_abc_source(_abc_candidates);
        if (_raw_source_name != "") {
            _abc_name = _raw_source_name;
            variable_struct_set(_source, "abc", _abc_name);
            variable_struct_set(_manifest, "source", _source);
            _source_repaired = true;
            show_debug_message("[MANIFEST] Corrected derived ABC source reference in " + _dir
                + " to " + _raw_source_name + (_is_builtin ? " (read-only in memory)" : ""));
        }
    }

    var _abc_path = _dir + _abc_name;
    var _abc = tune_shadow_read_text(_abc_path);
    if (_abc == "") {
        tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "abc_read_failed",
            "Could not read manifest ABC source " + _abc_path + ".");
        return _result;
    }

    var _annotations = _manifest[$ "annotations"];
    var _compile_config = { annotations: is_array(_annotations) ? _annotations : [] };
    var _compiled = (_compiled_name != "") ? scr_tune_parse_json_file(_dir + _compiled_name) : undefined;
    var _cache_valid = is_struct(_compiled)
        && tune_provenance_matches(_compiled[$ "provenance"], _abc, _compile_config);
    if (_cache_valid) {
        var _cache_diag = tune_compiled_validate(_compiled);
        tune_diagnostics_merge(_diag, _cache_diag);
        _cache_valid = !tune_diagnostics_has_errors(_cache_diag);
    }

    if (!_cache_valid) {
        if (_is_builtin) {
            tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "builtin_cache_unavailable",
                "Built-in tune cache is missing or stale and cannot be rewritten: " + _dir + ".");
            return _result;
        }
        var _uid = string(_manifest[$ "tune_uid"] ?? "");
        var _compile = tune_compile(_abc, _compile_config, _uid, _dir + "compiled/" + _uid);
        tune_diagnostics_merge(_diag, _compile[$ "diagnostics"]);
        if (!_compile[$ "ok"]) return _result;
        if (_compile[$ "diagnostics"].counts.warning > 0) {
            tune_diagnostics_log(_compile[$ "diagnostics"], "[COMPILED] " + _uid);
        }

        _compiled = _compile[$ "compiled"];
        if (_compiled_name == "") _compiled_name = "compiled/" + tune_author_slug(string(_compiled[$ "title"] ?? _uid)) + ".compiled.json";
        if (!scr_path_ensure_parent_dir(_dir + _compiled_name)) {
            tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "compiled_cache_directory_failed",
                "Could not create compiled cache directory for " + _dir + ".");
            return _result;
        }
        if (!tune_author_write_text(_dir + _compiled_name, json_stringify(_compiled))) {
            tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "compiled_cache_write_failed",
                "Could not write compiled cache " + _dir + _compiled_name + ".");
            return _result;
        }
        _manifest = tune_manifest_build(_dir, tune_author_slug(string(_manifest[$ "title"] ?? _uid)), _compiled);
        _manifest[$ "artifacts"][$ "compiled"] = _compiled_name;
        if (!tune_manifest_write(_dir, _manifest)) {
            tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "manifest_write_failed",
                "Could not refresh manifest after compiling " + _compiled_name + ".");
            return _result;
        }
        _result[$ "manifest"] = _manifest;
        _result[$ "cache_rebuilt"] = true;
    } else if (_source_repaired && !_is_builtin) {
		_result[$ "manifest"] = _manifest;
        if (!tune_manifest_write(_dir, _manifest)) {
			tune_diagnostics_add(_diag, TUNE_DIAG_WARNING, "manifest_source_repair_failed",
                "Could not repair the raw ABC source path in " + tune_manifest_path(_dir) + ".");
        }
    }

    var _authored = _manifest[$ "authored"];
    if (!is_struct(_authored)) _authored = {};
    var _structure = _compiled[$ "structure"];
    var _beat_grid = _compiled[$ "beat_grid"];
    var _measures = is_struct(_structure) ? _structure[$ "measures"] : [];
    var _has_pickup = false;
    var _pickup_units = 0;
    if (is_array(_measures) && array_length(_measures) > 0) {
        var _first_measure = _measures[0];
        _has_pickup = string(_first_measure[$ "pickup_role"] ?? "") == "pickup_head";
        if (_has_pickup) {
            _pickup_units = max(0, real(_first_measure[$ "end_units"] ?? 0)
                - real(_first_measure[$ "start_units"] ?? 0));
        }
    }
    _result[$ "tune_data"] = {
        compiled: _compiled,
        authored: _authored,
        tune_metadata: {
            title: string(_compiled[$ "title"] ?? ""),
            composer: string(_compiled[$ "composer"] ?? ""),
            rhythm: string(_compiled[$ "rhythm_type"] ?? ""),
            meter: string(_compiled[$ "meter"] ?? ""),
            tempo_default: real(_compiled[$ "tempo_default"] ?? 120),
            tempo_beat_unit_fraction: real(_compiled[$ "tempo_beat_unit_fraction"] ?? 0),
            units_per_measure: is_struct(_beat_grid) ? real(_beat_grid[$ "units_per_measure"] ?? 0) : 0,
            pickup_offset_units: _pickup_units,
            has_pickup: _has_pickup,
            head_cut_beats: _authored[$ "head_cut_beats"] ?? "",
            tail_cut_beats: _authored[$ "tail_cut_beats"] ?? "",
            head_cut_measures: _authored[$ "head_cut_measures"] ?? "",
            tail_cut_measures: _authored[$ "tail_cut_measures"] ?? "",
            bridge_measures: _authored[$ "bridge_measures"] ?? 0
        },
        performance: {}, metronome: {}, events: [], event_count: 0,
        filename: _dir + _compiled_name, is_loaded: true
    };
    _result[$ "ok"] = !tune_diagnostics_has_errors(_diag);
    return _result;
}

/// @function scr_tune_load_compiled_json(_filename)
/// @description Load a canonical manifest-backed tune into obj_tune, rebuilding stale cache data and loading score images before playback.
/// @param {string} _filename  Path to a compiled tune artifact
/// @returns {bool}  true when the compiled tune is loaded, false on read or validation failure
/// @reads   tune manifest, ABC source, compiled tune artifact, sibling score manifest and PNG files
/// @writes  global.tune.tune_data, global.score_lane_sprites, global.score_playback_map, global.score_measure_map, global.score_lane_meta
/// @objects global.tune (write)
/// @callers scr_button_try_load_tune_candidate
function scr_tune_load_compiled_json(_filename) {
    show_debug_message("=== Loading compiled tune: " + string(_filename) + " ===");

    var _loaded = scr_tune_load_manifest_struct(_filename);
    if (!_loaded[$ "ok"]) {
        tune_diagnostics_log(_loaded[$ "diagnostics"], "[COMPILED]");
        return false;
    }

    if (!instance_exists(global.tune)) {
        show_debug_message("ERROR: obj_tune instance does not exist!");
        return false;
    }

    var _tune_data = variable_instance_get(global.tune, "tune_data");
    var _canonical = _loaded[$ "tune_data"];
    var _names = variable_struct_get_names(_canonical);
    for (var _i = 0; _i < array_length(_names); _i++) {
        variable_struct_set(_tune_data, _names[_i], variable_struct_get(_canonical, _names[_i]));
    }

    _tune_data[$ "score_manifest"] = scr_score_manifest_read(_canonical[$ "filename"]) ?? {};
    global.score_structure_bars = _canonical[$ "compiled"][$ "structure"][$ "bars"] ?? [];
    global.score_units_per_measure = real(_canonical[$ "compiled"][$ "beat_grid"][$ "units_per_measure"] ?? 0);
    scr_score_sprites_load(_canonical[$ "filename"], _tune_data[$ "score_manifest"]);

    show_debug_message("Compiled tune loaded: " + string(_canonical[$ "tune_metadata"][$ "title"])
        + (_loaded[$ "cache_rebuilt"] ? " (cache rebuilt)" : ""));
    return true;
}

/// @function scr_tune_parse_json_file(_filename)
/// @description Read a JSON file from disk and return the parsed struct.
/// @param {string} _filename  Path to JSON file
/// @returns {struct|undefined}  Parsed struct, or undefined on read/parse failure
function scr_tune_parse_json_file(_filename) {
    var f = file_text_open_read(_filename);
    if (f < 0) {
        show_debug_message("ERROR: Failed to open file: " + string(_filename));
        return undefined;
    }
    
    var raw = "";
    while (!file_text_eof(f)) {
        raw += file_text_read_string(f);
        file_text_readln(f);
    }
    file_text_close(f);
    
    var data = json_parse(raw);
    if (data == undefined) {
        show_debug_message("ERROR: JSON parse failed for: " + string(_filename));
        return undefined;
    }
    
    return data;
}

/// @function scr_tune_validate_and_remediate(_data, _filename)
/// @description Validate raw parsed tune struct for required fields; remediate trivial issues (e.g. missing title).
/// @param {struct} _data  Raw parsed JSON root struct
/// @param {string} _filename  Source path (used to derive title if missing)
/// @returns {struct}  {valid: bool, errors: array, data: normalized tune struct}
function scr_tune_validate_and_remediate(_data, _filename) {
    var result = {
        valid: false,
/// @writes  global.tune.tune_data (via scr_tune_load_into_global), global.score_lane_sprites, global.score_structure_bars
        data: undefined
    };
    
    // Check if data is a struct
    if (!is_struct(_data)) {
        array_push(result.errors, "Root JSON must be a struct, not an array");
        return result;
    }
    
    // Extract top-level fields
    var tune_meta = _data[$ "tune"] ?? undefined;
    var events = _data[$ "events"] ?? undefined;
    var perf = _data[$ "performance"] ?? undefined;
    var metronome = _data[$ "metronome"] ?? undefined;
    
    // Validate required fields
    if (tune_meta == undefined || !is_struct(tune_meta)) {
        array_push(result.errors, "Missing or invalid 'tune' struct");
    }
    if (events == undefined || !is_array(events)) {
        array_push(result.errors, "Missing or invalid 'events' array");
    }
    if (perf == undefined || !is_struct(perf)) {
        array_push(result.errors, "Missing or invalid 'performance' struct");
    }
    
    if (array_length(result.errors) > 0) {
        return result;
    }
    
    // Remediate trivial issues
    // If title is missing, derive from filename
    if (!variable_struct_exists(tune_meta, "title") || tune_meta.title == "") {
        var title = scr_tune_extract_filename_base(_filename);
        tune_meta.title = title;
/// @writes  global.score_lane_sprites, global.score_lane_meta, global.score_transition_images, global.score_override_groups
    }
    
    // Return validated and remediated data
    result.valid = true;
    result.data = {
        tune_metadata: tune_meta,
        performance: perf,
        metronome: metronome ?? {},  // Optional, default to empty struct
        events: events
    };
    
    show_debug_message("  Validation passed: " + string(array_length(events)) + " events, title '" + tune_meta.title + "'");
    return result;
}

/// @function scr_tune_load_into_global(_tune_data, _filename)
/// @description Store validated tune data into the global.tune (obj_tune) instance.
/// @param {struct} _tune_data  Normalized tune struct from scr_tune_validate_and_remediate
/// @param {string} _filename  Source path (stored on tune_data.filename)
/// @reads   none
/// @writes  global.tune.tune_data fields, global.score_lane_sprites (via scr_score_sprites_load)
/// @objects global.tune (write)
/// @callers scr_tune_load_json
function scr_tune_load_into_global(_tune_data, _filename) {
    if (!instance_exists(global.tune)) {
        show_debug_message("ERROR: obj_tune instance does not exist!");
        return;
    }
    
    global.tune.tune_data.tune_metadata = _tune_data.tune_metadata;
    global.tune.tune_data.performance = _tune_data.performance;
    global.tune.tune_data.metronome = _tune_data.metronome;
    global.tune.tune_data.events = _tune_data.events;
    global.tune.tune_data.event_count = array_length(_tune_data.events);
    global.tune.tune_data.is_loaded = true;
    global.tune.tune_data.filename = _filename;
    global.tune.tune_data.score_manifest = scr_score_manifest_read(_filename) ?? {};
    var _compiled = global.tune.tune_data[$ "compiled"] ?? undefined;
    global.score_structure_bars = is_struct(_compiled)
        ? (_compiled[$ "structure"][$ "bars"] ?? []) : [];
    global.score_units_per_measure = is_struct(_compiled)
        ? real(_compiled[$ "beat_grid"][$ "units_per_measure"] ?? 0) : 0;
    
    show_debug_message("  Stored into obj_tune:");
    show_debug_message("    Events: " + string(array_length(global.tune.tune_data.events)));
    show_debug_message("    Title: " + string(global.tune.tune_data.tune_metadata.title));

    // Load per-measure score sprites (silently skipped if no score folder exists)
    scr_score_sprites_load(_filename, global.tune.tune_data.score_manifest);
}

/// @function scr_tune_extract_filename_base(_filepath)
/// @description Extract the filename without path prefix or .json extension.
/// @param {string} _filepath  Full file path
/// @returns {string}  Bare filename (e.g. "Scotland_The_Brave")
function scr_tune_extract_filename_base(_filepath) {
    var lastSlash = 1;
    for (var i = 1; i <= string_length(_filepath); i++) {
        if (string_copy(_filepath, i, 1) == "/" || string_copy(_filepath, i, 1) == "\\") {
            lastSlash = i + 1;
        }
    }
    var base = string_copy(_filepath, lastSlash, string_length(_filepath) - lastSlash + 1);
    return string_replace(base, ".json", "");
}

/// @function scr_tune_load_to_struct(_filename)
/// @description Load and validate a tune JSON file, returning a lightweight struct. Does NOT write to global.tune — safe to call for multiple tunes in a set.
/// @param {string} _filename  Path to tune JSON (e.g. "tunes/Scotland_The_Brave/Scotland_The_Brave.json")
/// @returns {struct|undefined}  {tune_data: {tune_metadata, performance, metronome, events, event_count, is_loaded, filename}}, or undefined on failure
/// @reads   none
/// @writes  none
/// @objects none
/// @callers scr_set_scripts scr_set_load_json
function scr_tune_load_to_struct(_filename) {
    show_debug_message("=== scr_tune_load_to_struct: " + string(_filename) + " ===");

    var raw_data = scr_tune_parse_json_file(_filename);
    if (is_undefined(raw_data)) {
        show_debug_message("  ERROR: Could not parse file");
        return undefined;
    }

    var validation = scr_tune_validate_and_remediate(raw_data, _filename);
    if (!validation.valid) {
        show_debug_message("  ERROR: Validation failed");
        for (var i = 0; i < array_length(validation.errors); i++) {
            show_debug_message("    - " + validation.errors[i]);
        }
        return undefined;
    }

    var d = validation.data;
    var score_manifest = scr_score_manifest_read(_filename) ?? {};
    return {
        tune_data: {
            tune_metadata: d.tune_metadata,
            performance:   d.performance,
            metronome:     d.metronome,
            score_manifest: score_manifest,
            events:        d.events,
            event_count:   array_length(d.events),
            is_loaded:     true,
            filename:      _filename
        }
    };
}

/// @function scr_score_manifest_read(_filename, _part_channel)
/// @description Read the selected Phase-6 voice score bundle, with legacy root/group layout fallback.
/// @param {string} _filename  Any artifact path inside the tune folder
/// @param {real|undefined} [_part_channel] Explicit preview channel, or undefined for the selected player part
/// @returns {struct|undefined} Parsed score manifest, or undefined if absent/invalid
/// @reads   selected player part when no channel is supplied, score/<voice>/score_images.json and colocated score snippets; legacy root score files
/// @writes  none
/// @objects none
/// @callers scr_tune_load_into_global, scr_tune_load_to_struct, scr_score_sprites_load, set loading, scr_tune_workbench_detail_prepare
function scr_score_manifest_read(_filename, _part_channel = undefined) {
    var tune_dir = scr_tune_load_manifest_dir_from_artifact(_filename);
    if (tune_dir == "") return undefined;

    var _artifact_name = string_replace_all(string_replace(_filename, tune_dir, ""), "\\", "/");
    if (string_pos("compiled/", _artifact_name) == 1) {
        _artifact_name = string_delete(_artifact_name, 1, string_length("compiled/"));
    }
    var _tune_base = string_replace(_artifact_name, ".compiled.json", "");

    var _selected_channel = is_undefined(_part_channel) ? scr_tune_picker_get_selected_part_channel() : _part_channel;
    var _voice_entry = voice_registry_entry_for_channel(_selected_channel);
    var _selected_voice = !is_undefined(_voice_entry)
        ? voice_registry_canonicalize_voice_name(string(variable_struct_get(_voice_entry, "voice")))
        : "pipes_melody";
    if (_selected_voice == "") _selected_voice = "pipes_melody";

    var _score_root = tune_dir + "score/";
    var _bundle_dir = _score_root + _selected_voice + "/";
    var manifest_path = _bundle_dir + "score_images.json";
    var manifest = undefined;

    var f = file_exists(manifest_path) ? file_text_open_read(manifest_path) : -1;
    if (f < 0 && _selected_voice != "pipes_melody") {
        _selected_voice = "pipes_melody";
        _bundle_dir = _score_root + _selected_voice + "/";
        manifest_path = _bundle_dir + "score_images.json";
        f = file_exists(manifest_path) ? file_text_open_read(manifest_path) : -1;
    }
    if (f < 0) {
        _bundle_dir = tune_dir;
        manifest_path = _score_root + "score_images.json";
        f = file_exists(manifest_path) ? file_text_open_read(manifest_path) : -1;
    }
    if (f >= 0) {
        var raw = "";
        while (!file_text_eof(f)) {
            raw += file_text_read_string(f);
            file_text_readln(f);
        }
        file_text_close(f);
        manifest = json_parse(raw);
    }

    if (!is_struct(manifest)) manifest = { groups: [] };
    if (_bundle_dir != tune_dir) {
        variable_struct_set(manifest, "score_subdir", _selected_voice + "/");
        if (!variable_struct_exists(manifest, "part_voice")) {
            variable_struct_set(manifest, "part_voice", _selected_voice);
        }
    }

    // Phase 6 colocates snippets with the voice manifest. The wildcard also avoids
    // assuming the compiled artifact stem and authored tune stem are identical.
    var _snippets_path = _bundle_dir + _tune_base + ".score_snippets.json";
    if (!file_exists(_snippets_path)) {
        var _snippets_name = file_find_first(_bundle_dir + "*.score_snippets.json", fa_none);
        file_find_close();
        _snippets_path = (_snippets_name == "") ? "" : _bundle_dir + _snippets_name;
    }
    if (_snippets_path != "") {
        var _sf = file_text_open_read(_snippets_path);
        if (_sf >= 0) {
            var _sraw = "";
            while (!file_text_eof(_sf)) {
                _sraw += file_text_read_string(_sf);
                file_text_readln(_sf);
            }
            file_text_close(_sf);
            var _snippets_manifest = json_parse(_sraw);
            if (is_struct(_snippets_manifest)) {
                if (variable_struct_exists(_snippets_manifest, "has_pickup"))
                    manifest.has_pickup = _snippets_manifest.has_pickup;
                if (variable_struct_exists(_snippets_manifest, "snippets"))
                    manifest.snippets = _snippets_manifest.snippets;
                if (variable_struct_exists(_snippets_manifest, "snippet_durations"))
                    manifest.snippet_durations = _snippets_manifest.snippet_durations;
                if (variable_struct_exists(_snippets_manifest, "units_per_measure")
                    && !variable_struct_exists(manifest, "units_per_measure"))
                    manifest.units_per_measure = _snippets_manifest.units_per_measure;
                if (variable_struct_exists(_snippets_manifest, "beats_per_measure")
                    && !variable_struct_exists(manifest, "beats_per_measure"))
                    manifest.beats_per_measure = _snippets_manifest.beats_per_measure;
            }
        }
    }

    // Legacy layouts may describe voice subdirectories in a tune-root groups sidecar.
    if (_bundle_dir == tune_dir) {
        var _groups_path = tune_dir + _tune_base + ".score_groups.json";
        if (!file_exists(_groups_path)) {
            var _groups_name = file_find_first(tune_dir + "*.score_groups.json", fa_none);
            file_find_close();
            _groups_path = (_groups_name == "") ? "" : tune_dir + _groups_name;
        }
        var _gf = (_groups_path != "" && file_exists(_groups_path))
            ? file_text_open_read(_groups_path) : -1;
        if (_gf >= 0) {
            var _graw = "";
            while (!file_text_eof(_gf)) {
                _graw += file_text_read_string(_gf);
                file_text_readln(_gf);
            }
            file_text_close(_gf);
            var _groups_manifest = json_parse(_graw);
            if (is_struct(_groups_manifest)) {
                if (variable_struct_exists(_groups_manifest, "groups") && is_array(_groups_manifest.groups)) {
                    manifest.groups = _groups_manifest.groups;
                }
                if (variable_struct_exists(_groups_manifest, "part_groups") && is_array(_groups_manifest.part_groups)) {
                    manifest.part_groups = _groups_manifest.part_groups;
                }
                if (variable_struct_exists(_groups_manifest, "default_group")) {
                    manifest.default_group = _groups_manifest.default_group;
                }
                if (variable_struct_exists(_groups_manifest, "default_part_channel")) {
                    manifest.default_part_channel = _groups_manifest.default_part_channel;
                } else if (variable_struct_exists(_groups_manifest, "default_channel")) {
                    manifest.default_part_channel = _groups_manifest.default_channel;
                }
            }
        }
    }

    var _manifest_valid = variable_struct_exists(manifest, "images")
        || array_length(scr_score_manifest_get_group_list(manifest)) > 0;
    if (_manifest_valid) {
        var _images = variable_struct_exists(manifest, "images") ? variable_struct_get(manifest, "images") : [];
        var _meta = variable_struct_exists(manifest, "image_meta") ? variable_struct_get(manifest, "image_meta") : [];
        var _measure_map = variable_struct_exists(manifest, "measure_map") ? variable_struct_get(manifest, "measure_map") : [];
        var _durations = variable_struct_exists(manifest, "snippet_durations") ? variable_struct_get(manifest, "snippet_durations") : [];
        var _playback_map = variable_struct_exists(manifest, "playback_to_image") ? variable_struct_get(manifest, "playback_to_image") : [];
        show_debug_message("[SCORE-MANIFEST] loaded " + manifest_path
            + " images=" + string(is_array(_images) ? array_length(_images) : 0)
            + " meta=" + string(is_array(_meta) ? array_length(_meta) : 0)
            + " measure_map=" + string(is_array(_measure_map) ? array_length(_measure_map) : 0)
            + " durations=" + string(is_array(_durations) ? array_length(_durations) : 0)
            + " playback_map=" + string(is_array(_playback_map) ? array_length(_playback_map) : 0));
    }
    return _manifest_valid ? manifest : undefined;
}

/// @function scr_score_manifest_get_group_list(_manifest)
/// @description Return the first available group array from a score manifest, supporting both `groups` and `part_groups`.
/// @param {struct|undefined} _manifest Score manifest struct
/// @returns {array} Group array or [] when none are present
function scr_score_manifest_get_group_list(_manifest) {
    if (!is_struct(_manifest)) return [];
    if (variable_struct_exists(_manifest, "groups") && is_array(variable_struct_get(_manifest, "groups"))) return variable_struct_get(_manifest, "groups");
    if (variable_struct_exists(_manifest, "part_groups") && is_array(variable_struct_get(_manifest, "part_groups"))) return variable_struct_get(_manifest, "part_groups");
    return [];
}

/// @function scr_score_manifest_group_supports_channel(_group, _channel)
/// @description Return true when a group explicitly supports a given player part channel.
/// @param {struct} _group Group struct from score groups list
/// @param {real} _channel Target player part channel
/// @returns {bool} True when supported
function scr_score_manifest_group_supports_channel(_group, _channel) {
    if (!is_struct(_group)) return false;
    var target_channel = floor(real(_channel));
    if (target_channel < 0) return false;

    if (variable_struct_exists(_group, "part_channels") && is_array(_group.part_channels)) {
        var group_channels = _group.part_channels;
        for (var i = 0; i < array_length(group_channels); i++) {
            if (floor(real(group_channels[i])) == target_channel) return true;
        }
    }

    if (variable_struct_exists(_group, "part_channel")) {
        if (floor(real(_group.part_channel)) == target_channel) return true;
    }
    if (variable_struct_exists(_group, "channel")) {
        if (floor(real(_group.channel)) == target_channel) return true;
    }

    return false;
}

/// @function scr_score_manifest_group_supports_voice(_group, _voice)
/// @description Return true when a group explicitly supports a canonical pipe voice name.
/// @param {struct} _group Group struct from score groups list
/// @param {string} _voice Target canonical voice name
/// @returns {bool} True when supported
function scr_score_manifest_group_supports_voice(_group, _voice) {
    if (!is_struct(_group)) return false;
    var _target_voice = voice_registry_canonicalize_voice_name(_voice);
    if (_target_voice == "") return false;

    if (variable_struct_exists(_group, "part_voice")) {
        return voice_registry_canonicalize_voice_name(string(variable_struct_get(_group, "part_voice"))) == _target_voice;
    }
    if (variable_struct_exists(_group, "part_voices")) {
        var _part_voices = variable_struct_get(_group, "part_voices");
        if (!is_array(_part_voices)) return false;
        for (var _i = 0; _i < array_length(_part_voices); _i++) {
            if (voice_registry_canonicalize_voice_name(string(_part_voices[_i])) == _target_voice) return true;
        }
    }
    return false;
}

/// @function scr_score_manifest_merge_group(_manifest, _group)
/// @description Merge selected group fields over a cloned root manifest.
/// @param {struct} _manifest Root manifest
/// @param {struct} _group Selected group struct
/// @returns {struct} Merged manifest
function scr_score_manifest_merge_group(_manifest, _group) {
    var merged = variable_clone(_manifest);
    if (!is_struct(_group)) return merged;

    var copy_fields = ["group", "part_voice", "part_voices", "part_channel", "part_channels", "part_label", "subdir", "images", "playback_to_image", "image_meta", "measure_map", "snippet_durations", "snippets", "has_pickup", "beats_per_measure", "units_per_measure", "bar_count", "pickup_image_index", "transition_images"];
    for (var fi = 0; fi < array_length(copy_fields); fi++) {
        var key = copy_fields[fi];
        if (variable_struct_exists(_group, key)) {
            variable_struct_set(merged, key, variable_struct_get(_group, key));
        }
    }
    merged.selected_group = _group;
    return merged;
}

/// @function scr_score_manifest_resolve_source(_manifest, _part_channel)
/// @description Resolve score source for a selected pipe voice using voice-first matching, legacy channel fallback, and explicit group/default rules.
/// @param {struct|undefined} _manifest Score manifest struct
/// @param {real} _part_channel Selected player MIDI channel
/// @returns {struct} {manifest, selected_group, target_channel, target_voice, resolved_channel, source, matched}
function scr_score_manifest_resolve_source(_manifest, _part_channel) {
    var out = {
        manifest: _manifest,
        selected_group: undefined,
        target_channel: -1,
        target_voice: "",
        resolved_channel: -1,
        source: "none",
        matched: false
    };

    if (!is_struct(_manifest)) return out;

    var groups = scr_score_manifest_get_group_list(_manifest);
    var target_channel = floor(real(_part_channel));
    if (target_channel < 0) {
        target_channel = floor(real(scr_tune_picker_get_selected_part_channel()));
    }
    out.target_channel = target_channel;

    var target_entry = voice_registry_entry_for_channel(target_channel);
    var target_is_pipe = !is_undefined(target_entry)
        && (string(variable_struct_get(target_entry, "role")) == "melody"
            || string(variable_struct_get(target_entry, "role")) == "harmony");
    if (!is_undefined(target_entry)) {
        out.target_voice = string(variable_struct_get(target_entry, "voice"));
        if (!target_is_pipe) {
            out.source = "no_score_for_non_pipe";
            return out;
        }
    }

    if (array_length(groups) <= 0) {
        out.manifest = _manifest;
        out.source = "base_no_groups";
        out.matched = true;
        return out;
    }

    // 1) Exact pipe voice match.
    if (target_is_pipe) {
        var has_voice_metadata = false;
        for (var vi = 0; vi < array_length(groups); vi++) {
            var group_voice = groups[vi];
            if (!is_struct(group_voice)) continue;
            if (variable_struct_exists(group_voice, "part_voice")
                || variable_struct_exists(group_voice, "part_voices")) has_voice_metadata = true;
            if (scr_score_manifest_group_supports_voice(group_voice, out.target_voice)) {
                out.selected_group = group_voice;
                out.manifest = scr_score_manifest_merge_group(_manifest, group_voice);
                out.resolved_channel = target_channel;
                out.source = "group_exact_voice";
                out.matched = true;
                return out;
            }
        }
        if (has_voice_metadata) {
            out.source = "no_score_for_voice";
            return out;
        }
    }

    // 2) Legacy exact channel match.
    for (var i = 0; i < array_length(groups); i++) {
        var group_exact = groups[i];
        if (!is_struct(group_exact)) continue;
        if (scr_score_manifest_group_supports_channel(group_exact, target_channel)) {
            out.selected_group = group_exact;
            out.manifest = scr_score_manifest_merge_group(_manifest, group_exact);
            out.resolved_channel = target_channel;
            out.source = "group_exact_channel_legacy";
            out.matched = true;
            return out;
        }
    }

    // 3) Explicit manifest default group name.
    if (variable_struct_exists(_manifest, "default_group")) {
        var default_group_name = string(_manifest.default_group);
        if (default_group_name != "") {
            for (var gi = 0; gi < array_length(groups); gi++) {
                var named_group = groups[gi];
                if (!is_struct(named_group)) continue;
                var group_name = variable_struct_exists(named_group, "group") ? string(named_group.group) : "";
                if (group_name == default_group_name) {
                    out.selected_group = named_group;
                    out.manifest = scr_score_manifest_merge_group(_manifest, named_group);
                    out.resolved_channel = variable_struct_exists(named_group, "part_channel") ? floor(real(named_group.part_channel)) : -1;
                    out.source = "group_default_name";
                    out.matched = true;
                    return out;
                }
            }
        }
    }

    // 4) Explicit manifest default channel.
    var default_channel = -1;
    if (variable_struct_exists(_manifest, "default_part_channel")) {
        default_channel = floor(real(_manifest.default_part_channel));
    } else if (variable_struct_exists(_manifest, "default_channel")) {
        default_channel = floor(real(_manifest.default_channel));
    }
    if (default_channel >= 0) {
        for (var di = 0; di < array_length(groups); di++) {
            var group_default_channel = groups[di];
            if (!is_struct(group_default_channel)) continue;
            if (scr_score_manifest_group_supports_channel(group_default_channel, default_channel)) {
                out.selected_group = group_default_channel;
                out.manifest = scr_score_manifest_merge_group(_manifest, group_default_channel);
                out.resolved_channel = default_channel;
                out.source = "group_default_channel";
                out.matched = true;
                return out;
            }
        }
    }

    // 5) Group-level explicit default marker.
    for (var mi = 0; mi < array_length(groups); mi++) {
        var marked_group = groups[mi];
        if (!is_struct(marked_group)) continue;
        var is_default = (variable_struct_exists(marked_group, "is_default") && bool(marked_group.is_default))
            || (variable_struct_exists(marked_group, "default") && bool(variable_struct_get(marked_group, "default")));
        if (!is_default) continue;

        out.selected_group = marked_group;
        out.manifest = scr_score_manifest_merge_group(_manifest, marked_group);
        out.resolved_channel = variable_struct_exists(marked_group, "part_channel") ? floor(real(marked_group.part_channel)) : -1;
        out.source = "group_marked_default";
        out.matched = true;
        return out;
    }

    // 6) No match/defaults: keep base manifest (important for main-part correctness).
    out.manifest = _manifest;
    out.source = "base_fallback_no_match";
    out.matched = false;
    return out;
}

/// @function scr_score_manifest_select_group(_manifest, _part_channel)
/// @description Resolve a selected-part score group from a manifest, or return the legacy manifest when no groups are available.
/// @param {struct|undefined} _manifest Score manifest struct
/// @param {real} _part_channel Selected player MIDI channel
/// @returns {struct|undefined} Selected group struct or original manifest when no groups exist
function scr_score_manifest_select_group(_manifest, _part_channel) {
    var resolved = scr_score_manifest_resolve_source(_manifest, _part_channel);
    return resolved.manifest;
}

/// @function scr_score_manifest_normalize_image_meta(_image_meta, _beats_per_measure)
/// @description Normalize score image metadata so beat_anchors are always a fixed-length array (or missing) per entry.
/// @param {array} _image_meta Raw image_meta array from score_images.json
/// @param {real} _beats_per_measure Expected beats per measure from manifest metadata
/// @returns {array} Normalized image_meta array
/// @reads none
/// @writes none
/// @objects none
/// @callers scr_score_sprites_load, scr_score_group_bundle_load
function scr_score_manifest_normalize_image_meta(_image_meta, _beats_per_measure) {
    if (!is_array(_image_meta)) return [];

    var _beat_count = max(0, floor(real(_beats_per_measure)));
    var _out = array_create(array_length(_image_meta), undefined);
    for (var _mi = 0; _mi < array_length(_image_meta); _mi++) {
        var _meta_entry = _image_meta[_mi];
        if (!is_struct(_meta_entry)) {
            _out[_mi] = _meta_entry;
            continue;
        }

        var _normalized = variable_clone(_meta_entry);
        if (_beat_count > 0 && variable_struct_exists(_meta_entry, "beat_anchors") && is_array(_meta_entry.beat_anchors)) {
            var _raw = _meta_entry.beat_anchors;
            var _anchors = array_create(_beat_count, undefined);
            var _raw_n = array_length(_raw);
            var _copy_n = min(_beat_count, _raw_n);
            for (var _ai = 0; _ai < _copy_n; _ai++) {
                _anchors[_ai] = _raw[_ai];
            }
            _normalized.beat_anchors = _anchors;
        }

        _out[_mi] = _normalized;
    }

    return _out;
}

/// @function scr_score_sprites_load(_filename, _manifest)
/// @description Load per-measure score PNG sprites from the selected Phase-6 voice bundle or a legacy score layout.
/// @param {string} _filename  Any artifact path inside the tune folder
/// @param {struct|undefined} _manifest Optional pre-parsed score manifest
/// @reads   selected score manifest, snippet sidecar and score PNG files
/// @writes  global.score_lane_sprites, global.score_playback_map, global.score_measure_map, global.score_transition_images, global.score_override_groups
/// @objects none
/// @callers tune loading, set preload, part-switch reload
function scr_score_sprites_load(_filename, _manifest) {
    // Free any previously loaded score sprites
    if (!variable_global_exists("score_lane_sprites")) {
        global.score_lane_sprites = [];
    } else {
        for (var i = 0; i < array_length(global.score_lane_sprites); i++) {
            var old_spr = global.score_lane_sprites[i];
            if (sprite_exists(old_spr)) sprite_delete(old_spr);
        }
        global.score_lane_sprites = [];
    }
    scr_score_override_groups_clear();

    var tune_dir = scr_tune_load_manifest_dir_from_artifact(_filename);
    if (tune_dir == "") {
        show_debug_message("scr_score_sprites_load: no tune folder for " + string(_filename));
        return;
    }
    var score_dir     = tune_dir + "score/";
    var manifest_path = score_dir + "score_images.json";

    var manifest = is_struct(_manifest) ? _manifest : scr_score_manifest_read(_filename);
    if (!is_struct(manifest)
        || (!variable_struct_exists(manifest, "images")
            && !variable_struct_exists(manifest, "groups"))) {
        show_debug_message("scr_score_sprites_load: no manifest at " + manifest_path);
        return;
    }

        var root_manifest = manifest;
        var selected_part_channel = scr_tune_picker_get_selected_part_channel();
        var resolved_source = scr_score_manifest_resolve_source(manifest, selected_part_channel);
        var selected_group = resolved_source.selected_group;
        manifest = resolved_source.manifest;

        if (!is_struct(selected_group) && is_struct(manifest)
            && variable_struct_exists(manifest, "score_subdir")) {
            var _score_subdir = string(variable_struct_get(manifest, "score_subdir"));
            if (_score_subdir != "") {
                if (string_copy(_score_subdir, string_length(_score_subdir), 1) != "/") _score_subdir += "/";
                score_dir += _score_subdir;
                manifest_path = score_dir + "score_images.json";
            }
        }

        if (is_struct(manifest)) {
            manifest.score_source = resolved_source.source;
            manifest.score_target_channel = resolved_source.target_channel;
            manifest.score_target_voice = resolved_source.target_voice;
        }

        if (resolved_source.source == "base_fallback_no_match") {
            show_debug_message("scr_score_sprites_load: no exact/default group for channel " + string(selected_part_channel) + ", using base score manifest");
        }

        if (is_struct(selected_group) && variable_struct_exists(selected_group, "subdir")) {
            var group_subdir = string(variable_struct_get(selected_group, "subdir"));
            if (string_length(group_subdir) > 0) {
                if (string_copy(group_subdir, string_length(group_subdir), 1) != "/") group_subdir += "/";
                var group_manifest_path = score_dir + group_subdir + "score_images.json";
                var _group_f = file_text_open_read(group_manifest_path);
                if (_group_f >= 0) {
                    var _group_raw = "";
                    while (!file_text_eof(_group_f)) {
                        _group_raw += file_text_read_string(_group_f);
                        file_text_readln(_group_f);
                    }
                    file_text_close(_group_f);
                    var _group_manifest = json_parse(_group_raw);
                    if (is_struct(_group_manifest)) {
                        manifest = _group_manifest;
                        var _merge_fields = ["has_pickup", "snippets", "snippet_durations", "units_per_measure", "beats_per_measure"];
                        for (var _mfi = 0; _mfi < array_length(_merge_fields); _mfi++) {
                            var _mkey = _merge_fields[_mfi];
                            if (variable_struct_exists(root_manifest, _mkey) && !variable_struct_exists(manifest, _mkey)) {
                                variable_struct_set(manifest, _mkey, variable_struct_get(root_manifest, _mkey));
                            }
                        }
                        score_dir += group_subdir;
                    }
                }
            }
        }

        // Re-apply selected group metadata over the loaded manifest so the loader keeps
        // selected channel/subdir even when the group score_images.json is sparse.
        if (is_struct(selected_group)) {
            var _group_fields = ["group", "part_voice", "part_channel", "part_label", "subdir"];
            for (var _gfi = 0; _gfi < array_length(_group_fields); _gfi++) {
                var _gkey = _group_fields[_gfi];
                if (variable_struct_exists(selected_group, _gkey)) {
                    variable_struct_set(manifest, _gkey, variable_struct_get(selected_group, _gkey));
                }
            }
        }

    if (!variable_struct_exists(manifest, "images")) {
        show_debug_message("scr_score_sprites_load: selected score group has no images.");
        return;
    }

    var images = manifest.images;
    for (var i = 0; i < array_length(images); i++) {
        var png_path = score_dir + images[i];
        var spr      = sprite_add(png_path, 1, false, false, 0, 0);
        array_push(global.score_lane_sprites, spr);
    }

    // Load image_meta if present (geometry sidecar: staff positions, content bounds, beat anchors)
    if (!variable_global_exists("score_lane_meta")) {
        global.score_lane_meta = [];
    } else {
        global.score_lane_meta = [];
    }
    if (variable_struct_exists(manifest, "image_meta")) {
        var _meta_beats = variable_struct_exists(manifest, "beats_per_measure")
            ? real(manifest.beats_per_measure)
            : 0;
        global.score_lane_meta = scr_score_manifest_normalize_image_meta(manifest.image_meta, _meta_beats);
    }

    if (!variable_global_exists("score_transition_images")) {
        global.score_transition_images = {};
    } else {
        global.score_transition_images = {};
    }
    if (variable_struct_exists(manifest, "transition_images")) {
        global.score_transition_images = manifest.transition_images;
    }

    scr_score_override_groups_load_for_current_segment(_filename);

    // Load beats_per_measure / units_per_measure if present (snippets-style manifest)
    global.score_beats_per_measure = variable_struct_exists(manifest, "beats_per_measure")
        ? real(manifest.beats_per_measure) : 0;
    var _manifest_units_per_measure = variable_struct_exists(manifest, "units_per_measure")
        ? real(manifest.units_per_measure) : 0;
    if (_manifest_units_per_measure > 0) {
        global.score_units_per_measure = _manifest_units_per_measure;
    }

    if (!variable_global_exists("score_measure_map")) global.score_measure_map = [];
    else global.score_measure_map = [];
    if (variable_struct_exists(manifest, "measure_map")) {
        global.score_measure_map = manifest.measure_map;
    }

    if (!variable_global_exists("score_playback_map")) global.score_playback_map = [];
    else global.score_playback_map = [];
    if (variable_struct_exists(manifest, "playback_to_image")) {
        global.score_playback_map = manifest.playback_to_image;
    }

    if (!variable_global_exists("score_snippet_durations")) global.score_snippet_durations = [];
    else global.score_snippet_durations = [];
    if (variable_struct_exists(manifest, "snippet_durations")) {
        global.score_snippet_durations = manifest.snippet_durations;
    } else if (variable_struct_exists(manifest, "snippets") && is_array(manifest.snippets)) {
        var _snip_arr = manifest.snippets;
        var _flat_dur = array_create(array_length(_snip_arr), 0);
        for (var _si = 0; _si < array_length(_snip_arr); _si++) {
            var _snip = _snip_arr[_si];
            _flat_dur[_si] = is_struct(_snip) ? real(_snip[$ "duration_units"] ?? 0) : 0;
        }
        global.score_snippet_durations = _flat_dur;
    }

    if (!variable_global_exists("score_has_pickup")) global.score_has_pickup = false;
    global.score_has_pickup = variable_struct_exists(manifest, "has_pickup")
        ? bool(manifest.has_pickup)
        : (variable_struct_exists(manifest, "pickup_image_index") && real(manifest.pickup_image_index) == 0);

    show_debug_message("scr_score_sprites_load: loaded " + string(array_length(global.score_lane_sprites)) + " sprites, "
        + string(array_length(global.score_lane_meta)) + " meta, "
        + string(array_length(global.score_playback_map)) + " playback_map entries from " + score_dir);
}

/// @function scr_score_override_groups_clear()
/// @description Free any currently loaded tail/head override sprite bundles.
/// @writes global.score_override_groups
function scr_score_override_groups_clear() {
    if (!variable_global_exists("score_override_groups") || !is_struct(global.score_override_groups)) {
        global.score_override_groups = {};
        return;
    }

    var group_names = ["tail", "head"];
    for (var gi = 0; gi < array_length(group_names); gi++) {
        var group_name = group_names[gi];
        if (!variable_struct_exists(global.score_override_groups, group_name)) continue;
        var bundle = global.score_override_groups[$ group_name];
        if (!is_struct(bundle)) continue;
        var sprites = bundle[$ "sprites"] ?? [];
        for (var si = 0; si < array_length(sprites); si++) {
            var spr = sprites[si];
            if (sprite_exists(spr)) sprite_delete(spr);
        }
    }

    global.score_override_groups = {};
}

/// @function scr_score_segment_runtime_cache_clear()
/// @description Delete dynamic score and override sprites retained by every preloaded set-segment cache entry.
/// @returns none
/// @reads global.score_segments_sprites
/// @writes global.score_segments_sprites, global.score_override_groups
/// @callers scr_goto_playroom
function scr_score_segment_runtime_cache_clear() {
    var caches = variable_global_exists("score_segments_sprites") ? global.score_segments_sprites : [];
    if (is_array(caches)) {
        for (var cache_index = 0; cache_index < array_length(caches); cache_index++) {
            var cache_entry = caches[cache_index];
            if (!is_struct(cache_entry)) continue;
            var sprites = cache_entry[$ "sprites"] ?? [];
            for (var cache_sprite_index = 0; cache_sprite_index < array_length(sprites); cache_sprite_index++) {
                var sprite_id = sprites[cache_sprite_index];
                if (sprite_exists(sprite_id)) sprite_delete(sprite_id);
            }
            var override_groups = cache_entry[$ "override_groups"] ?? {};
            if (!is_struct(override_groups)) continue;
            var group_names = ["tail", "head"];
            for (var group_index = 0; group_index < array_length(group_names); group_index++) {
                var group_name = group_names[group_index];
                if (!variable_struct_exists(override_groups, group_name)) continue;
                var bundle = override_groups[$ group_name];
                if (!is_struct(bundle)) continue;
                var bundle_sprites = bundle[$ "sprites"] ?? [];
                for (var bundle_index = 0; bundle_index < array_length(bundle_sprites); bundle_index++) {
                    var bundle_sprite = bundle_sprites[bundle_index];
                    if (sprite_exists(bundle_sprite)) sprite_delete(bundle_sprite);
                }
            }
        }
    }
    global.score_segments_sprites = [];
    global.score_override_groups = {};
}

/// @function scr_score_override_groups_load_for_current_segment(_filename)
/// @description Load tail/head override sprite bundles for the currently active set segment, if any.
/// @param {string} _filename Base segment filename currently being loaded
/// @writes global.score_override_groups
function scr_score_override_groups_load_for_current_segment(_filename) {
    global.score_override_groups = {};

    if (!variable_global_exists("playback_context") || !is_struct(global.playback_context)) return;
    if (string(global.playback_context[$ "mode"] ?? "") != "set") return;

    var seg_idx = floor(real(global.playback_context[$ "active_segment"] ?? 0));
    var segs = global.playback_context[$ "segments"];
    var plans = global.playback_context[$ "score_override_plan"] ?? [];
    if (!is_array(segs) || !is_array(plans)) return;

    var seg_count = array_length(segs);
    var plan_count = array_length(plans);
    if (seg_idx < 0 || seg_idx >= seg_count || seg_idx >= plan_count) return;

    var active_seg = segs[seg_idx];
    var active_filename = string(active_seg[$ "filename"] ?? "");
    if (active_filename != "" && _filename != "" && active_filename != _filename) {
        for (var i = 0; i < seg_count; i++) {
            if (string(segs[i][$ "filename"] ?? "") == _filename) {
                seg_idx = i;
                break;
            }
        }
        if (seg_idx >= plan_count) return;
    }

    var plan = plans[seg_idx];
    if (!is_struct(plan)) return;

    var tail_plan = plan[$ "tail_override"] ?? undefined;
    if (is_struct(tail_plan)) {
        var tail_transition_idx = floor(real(tail_plan[$ "transition_segment_index"] ?? -1));
        if (tail_transition_idx >= 0 && tail_transition_idx < seg_count) {
            var tail_filename = string(segs[tail_transition_idx][$ "filename"] ?? "");
            var tail_bundle = scr_score_group_bundle_load(tail_filename, tail_plan[$ "manifest_group"] ?? undefined, real(tail_plan[$ "count_measures"] ?? 0));
            if (is_struct(tail_bundle)) global.score_override_groups[$ "tail"] = tail_bundle;
        }
    }

    var head_plan = plan[$ "head_override"] ?? undefined;
    if (is_struct(head_plan)) {
        var head_transition_idx = floor(real(head_plan[$ "transition_segment_index"] ?? -1));
        if (head_transition_idx >= 0 && head_transition_idx < seg_count) {
            var head_filename = string(segs[head_transition_idx][$ "filename"] ?? "");
            var head_bundle = scr_score_group_bundle_load(head_filename, head_plan[$ "manifest_group"] ?? undefined, real(head_plan[$ "count_measures"] ?? 0));
            if (is_struct(head_bundle)) global.score_override_groups[$ "head"] = head_bundle;
        }
    }
}

/// @function scr_score_group_bundle_load(_transition_filename, _group_manifest, _count_measures)
/// @description Load one transition score-image group bundle from a transition tune score directory.
/// @param {string} _transition_filename Transition tune JSON path
/// @param {struct|undefined} _group_manifest Group manifest from transition_images
/// @param {real} _count_measures Number of measures this override should affect
/// @returns {struct|undefined} Bundle with sprites/meta/playback map, or undefined on failure
function scr_score_group_bundle_load(_transition_filename, _group_manifest, _count_measures) {
    if (!is_struct(_group_manifest)) return undefined;

    var images = _group_manifest[$ "images"] ?? undefined;
    if (!is_array(images) || array_length(images) <= 0) return undefined;

    var tune_dir = scr_tune_load_manifest_dir_from_artifact(_transition_filename);
    if (tune_dir == "") return undefined;
    var score_dir = tune_dir + "score/";

    var sprites = [];
    for (var i = 0; i < array_length(images); i++) {
        var png_path = score_dir + string(images[i]);
        var spr = sprite_add(png_path, 1, false, false, 0, 0);
        array_push(sprites, spr);
    }

    var _group_beats = variable_struct_exists(_group_manifest, "beats_per_measure")
        ? real(_group_manifest[$ "beats_per_measure"])
        : 0;

    return {
        sprites: sprites,
        meta: scr_score_manifest_normalize_image_meta(_group_manifest[$ "image_meta"] ?? [], _group_beats),
        playback_map: _group_manifest[$ "playback_to_image"] ?? [],
        count_measures: max(0, real(_count_measures)),
        pickup_image_index: real(_group_manifest[$ "pickup_image_index"] ?? -1)
    };
}

/// @function scr_score_sprites_reload_current_tune()
/// @description Reload score sprites for the currently loaded tune using the active selected player part channel.
/// @returns {bool} True if a current tune was found and reloaded.
/// @reads global.tune, global.tune.tune_data.filename, selected player part channel, Phase-6 score bundle
/// @writes global.tune.tune_data.score_manifest, global.score_lane_sprites, global.score_playback_map, global.score_measure_map, global.score_lane_meta, global.score_transition_images, global.score_snippet_durations, global.score_has_pickup
/// @objects global.tune
/// @callers player part selection
function scr_score_sprites_reload_current_tune() {
    if (!variable_global_exists("tune") || !instance_exists(global.tune)) return false;
    var _tune_data = variable_instance_get(global.tune, "tune_data");
    if (!is_struct(_tune_data)) return false;

    var _filename = string(_tune_data[$ "filename"] ?? "");
    if (_filename == "") return false;

    global.score_structure_bars = _tune_data[$ "compiled"][$ "structure"][$ "bars"] ?? [];
    var _score_manifest = scr_score_manifest_read(_filename);
    _tune_data[$ "score_manifest"] = _score_manifest ?? {};
    scr_score_sprites_load(_filename, _score_manifest);
    return true;
}
