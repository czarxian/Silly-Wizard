// scr_scoring - objective scoring utilities
// Phase 1 judge: millisecond overlap between planned tune spans and player spans.

if (!variable_global_exists("current_player_id")) {
    global.current_player_id = "player_1";
}
if (!variable_global_exists("scoring_last_run")) {
    global.scoring_last_run = undefined;
}

/// @function scoring_get_player_id()
/// @description Return the active player ID, reading global.current_player_id and sanitizing to a non-empty string.
/// @returns {string}  Player key (e.g. "player_1")
/// @reads   global.current_player_id
function scoring_get_player_id() {
    var player_key = "player_1";
    if (variable_global_exists("current_player_id")) {
        player_key = string_trim(string(global.current_player_id));
    }
    if (player_key == "") player_key = "player_1";
    return player_key;
}

/// @function scoring_get_selected_tune_channel()
/// @description Return the currently selected tune MIDI channel, or -1 when no part-specific selection is active.
/// @returns {real} Selected tune channel, or -1 when unavailable.
/// @reads   global.timeline_cfg.tune_channel, global.selected_player_tune_channel, scr_voice_registry.gml static voice table
function scoring_get_selected_tune_channel() {
    var channel = -1;

    if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)
        && variable_struct_exists(global.timeline_cfg, "tune_channel")) {
        channel = floor(real(global.timeline_cfg.tune_channel));
    } else if (variable_global_exists("selected_player_tune_channel")) {
        channel = floor(real(global.selected_player_tune_channel));
    }

    if (channel < 0) return -1;
    var _entry = voice_registry_entry_for_channel(channel);
    if (is_undefined(_entry)
        || !bool(variable_struct_get(_entry, "selectable"))
        || !bool(variable_struct_get(_entry, "scorable"))) return -1;
    return real(variable_struct_get(_entry, "channel"));
}

/// @function scoring_get_selected_part_key()
/// @description Return the scoring part key for the currently selected tune channel.
/// @returns {string} Part key string, or "all" when no part-specific selection is active.
function scoring_get_selected_part_key() {
    var channel = scoring_get_selected_tune_channel();
    if (channel < 0) return "all";
    return "channel_" + string(channel);
}

/// @function scoring_calibration_debug_log(_line)
/// @description Write calibration diagnostic to calibration_debug.log file in primary data root debug folder.
/// @param {string} _line Text line to log
/// @reads none
/// @writes file at <primary_data_root>/debug/calibration_debug.log (append)
/// @callers scoring_* calibration helpers and tune calibration profile routines
function scoring_calibration_debug_log(_line) {
    var _msg = string(_line);
    diag_log_append_line(_msg, "calibration_debug.log", true, "[CALIB_LOG] ");
}

/// @function scoring_get_context_key(_tune_id, _player_id, _bpm, _swing, _part_key)
/// @description Build a canonical context key string for keying scoring history records.
/// @param {string} _tune_id    Tune identifier
/// @param {string} _player_id  Player identifier
/// @param {real}   _bpm        Tempo in BPM
/// @param {string} _swing      Swing multiplier string
/// @param {string} [_part_key] Part filter (default "all")
/// @returns {string}  Pipe-delimited lowercase context key
function scoring_get_context_key(_tune_id, _player_id, _bpm, _swing, _part_key = "all") {
    return string_lower(string(_tune_id))
        + "|" + string_lower(string(_player_id))
        + "|" + string(real(_bpm))
        + "|" + string(_swing)
        + "|" + string(_part_key);
}

/// @function scoring_measure_entries_from_timeline()
/// @description Return the measure_nav_entries array from global.timeline_state, or [] if unavailable.
/// @returns {array}  Array of measure entry structs {measure, start_ms, end_ms, part}
/// @reads   global.timeline_state
function scoring_measure_entries_from_timeline() {
    var entries = [];
    if (!variable_global_exists("timeline_state") || !is_struct(global.timeline_state)) return entries;

    var _starts = global.timeline_state[$ "structural_measure_starts"] ?? [];
    if (is_array(_starts) && array_length(_starts) > 0) {
        for (var _start_index = 0; _start_index < array_length(_starts); _start_index++) {
            var _start = _starts[_start_index];
            if (!is_struct(_start)) continue;
            var _start_ms = real(_start[$ "t"] ?? 0);
            var _end_ms = (_start_index + 1 < array_length(_starts))
                ? real(_starts[_start_index + 1][$ "t"] ?? _start_ms)
                : _start_ms + max(1, real(global.timeline_state[$ "measure_ms"] ?? 1000));
            array_push(entries, {
                measure: floor(real(_start[$ "m"] ?? -1)),
                part: max(1, floor(real(_start[$ "p"] ?? 1))),
                start_ms: _start_ms,
                end_ms: max(_start_ms + 0.001, _end_ms),
                nav_idx: floor(real(_start[$ "seq"] ?? _start_index)),
                struct_idx: floor(real(_start[$ "seq"] ?? _start_index))
            });
        }
        return entries;
    }
    if (!gv_structural_diagnostics_fallback_enabled()) return entries;

    if (variable_struct_exists(global.timeline_state, "measure_nav_entries")
        && is_array(variable_struct_get(global.timeline_state, "measure_nav_entries"))
        && array_length(variable_struct_get(global.timeline_state, "measure_nav_entries")) > 0) {
        var src = variable_struct_get(global.timeline_state, "measure_nav_entries");
        var out = [];
        for (var i = 0; i < array_length(src); i++) {
            var e = src[i];
            if (!is_struct(e)) continue;
            var copy = e;
            if (!variable_struct_exists(copy, "nav_idx")) copy.nav_idx = i;
            array_push(out, copy);
        }
        return out;
    }

    return entries;
}

/// @function scoring_filter_spans_in_window(_spans, _start_ms, _end_ms)
/// @description Return only the spans from _spans that overlap the time window [_start_ms, _end_ms).
/// @param {array} _spans     Array of span structs {start_ms, end_ms, lane_idx}
/// @param {real}  _start_ms  Window start in ms
/// @param {real}  _end_ms    Window end in ms
/// @returns {array}  Filtered span array
function scoring_filter_spans_in_window(_spans, _start_ms, _end_ms) {
    var filtered = [];
    if (!is_array(_spans)) return filtered;

    var n = array_length(_spans);
    for (var i = 0; i < n; i++) {
        var s = _spans[i];
        if (!is_struct(s)) continue;

        var a1 = min(real(s.start_ms ?? 0), real(s.end_ms ?? 0));
        var a2 = max(real(s.start_ms ?? 0), real(s.end_ms ?? 0));
        if (a2 <= _start_ms || a1 >= _end_ms) continue;

        // Clip span to window boundary so partial-overlap spans don't inflate expected_active_ms
        var clipped_start = max(a1, _start_ms);
        var clipped_end   = min(a2, _end_ms);
        if (clipped_start == a1 && clipped_end == a2) {
            array_push(filtered, s);
        } else {
            var keys = struct_get_names(s);
            var copy = {};
            for (var _ki = 0; _ki < array_length(keys); _ki++) {
                copy[$ keys[_ki]] = s[$ keys[_ki]];
            }
            copy.start_ms = clipped_start;
            copy.end_ms   = clipped_end;
            array_push(filtered, copy);
        }
    }

    return filtered;
}

/// @function scoring_boundaries_add_unique(_arr, _value)
/// @description Append _value to _arr only if not already present within 0.0001 tolerance. Returns modified array.
/// @param {array} _arr    Sorted boundary array (modified in-place)
/// @param {real}  _value  Millisecond boundary to insert
/// @returns {array}  The array (same reference)
function scoring_boundaries_add_unique(_arr, _value) {
    var v = real(_value);
    for (var i = 0; i < array_length(_arr); i++) {
        if (abs(real(_arr[i]) - v) <= 0.0001) return _arr;
    }
    array_push(_arr, v);
    return _arr;
}

/// @function scoring_lane_key_at_time(_spans, _t_ms)
/// @description Return a comma-separated sorted lane index key for all spans active at time _t_ms.
/// @param {array} _spans  Span array {start_ms, end_ms, lane_idx}
/// @param {real}  _t_ms   Sample time in ms
/// @returns {string}  Key like "2" or "0,2" or "" (for silence)
function scoring_lane_key_at_time(_spans, _t_ms) {
    if (!is_array(_spans) || array_length(_spans) <= 0) return "";

    var lanes = [];
    var n = array_length(_spans);
    for (var i = 0; i < n; i++) {
        var s = _spans[i];
        if (!is_struct(s)) continue;

        var a1 = min(real(s.start_ms ?? 0), real(s.end_ms ?? 0));
        var a2 = max(real(s.start_ms ?? 0), real(s.end_ms ?? 0));
        if (_t_ms < a1 || _t_ms >= a2) continue;

        var lane = floor(real(s.lane_idx ?? -1));
        if (lane < 0) continue;

        var already = false;
        for (var li = 0; li < array_length(lanes); li++) {
            if (real(lanes[li]) == lane) {
                already = true;
                break;
            }
        }
        if (!already) array_push(lanes, lane);
    }

    if (array_length(lanes) <= 0) return "";

    if (array_length(lanes) > 1) {
        array_sort(lanes, function(_a, _b) {
            return real(_a) - real(_b);
        });
    }

    var key = "";
    for (var k = 0; k < array_length(lanes); k++) {
        if (k > 0) key += ",";
        key += string(floor(real(lanes[k])));
    }
    return key;
}

/// @function scoring_judge_display_name(_judge_id)
/// @description Return the display name for a scoring judge id.
/// @param {string} _judge_id Judge id
/// @returns {string} Human-readable judge name
function scoring_judge_display_name(_judge_id) {
    var jid = string(_judge_id);
    switch (jid) {
        case "ms_overlap_uncal": return "Matching ms uncal";
    }
    return "Matching ms calibrated";
}

/// @function scoring_judge_normalize_id(_judge_id)
/// @description Normalize deprecated judge ids to active equivalents.
/// @param {string} _judge_id Judge id
/// @returns {string} Normalized judge id
function scoring_judge_normalize_id(_judge_id) {
    var jid = string(_judge_id);
    switch (jid) {
        // Blank-slate reset: legacy non-overlap judges currently normalize to calibrated overlap.
        case "ms_overlap_emb_window":
        case "event_match_core":
        case "note_match":
        case "on_beat":
        case "on_beat_note":
        case "on_beat_note_early":
        case "on_beat_note_late":
        case "on_beat_grace":
        case "on_beat_grace_early":
        case "on_beat_grace_late":
            return "ms_overlap";
    }
    return jid;
}

/// @function scoring_judge_settings_get_bucket_id(_judge_id)
/// @description Resolve the shared settings bucket id for a judge id.
/// @param {string} _judge_id Judge id
/// @returns {string} Settings bucket id
function scoring_judge_settings_get_bucket_id(_judge_id) {
    var jid = scoring_judge_normalize_id(_judge_id);
    if (jid == "ms_overlap_uncal") return "ms_overlap";
    return "ms_overlap";
}

/// @function scoring_settings_merge(_defaults, _overrides)
/// @description Return a shallow merge of two settings structs, with _overrides taking precedence.
/// @param {struct} _defaults Base struct
/// @param {struct} _overrides Override struct
/// @returns {struct} Merged settings struct
function scoring_settings_merge(_defaults, _overrides) {
    var out = {};
    if (is_struct(_defaults)) {
        var dkeys = struct_get_names(_defaults);
        for (var di = 0; di < array_length(dkeys); di++) {
            var dk = dkeys[di];
            out[$ dk] = _defaults[$ dk];
        }
    }
    if (is_struct(_overrides)) {
        var okeys = struct_get_names(_overrides);
        for (var oi = 0; oi < array_length(okeys); oi++) {
            var ok = okeys[oi];
            out[$ ok] = _overrides[$ ok];
        }
    }
    return out;
}

/// @function scoring_struct_get_or_default(_s, _key, _default)
/// @description Return struct field value when present, otherwise fallback default.
/// @param {struct|undefined} _s Source struct
/// @param {string} _key Field name
/// @param {*} _default Fallback value
/// @returns {*} Existing field value or default
function scoring_struct_get_or_default(_s, _key, _default) {
    if (!is_struct(_s)) return _default;
    if (!variable_struct_exists(_s, _key)) return _default;
    return variable_struct_get(_s, _key);
}

/// @function scoring_struct_get_real_default(_s, _key, _default)
/// @description Return real(field) when present, otherwise real(default).
/// @param {struct|undefined} _s Source struct
/// @param {string} _key Field name
/// @param {real} _default Fallback value
/// @returns {real} Real value
function scoring_struct_get_real_default(_s, _key, _default) {
    return real(scoring_struct_get_or_default(_s, _key, _default));
}

/// @function scoring_struct_get_int_default(_s, _key, _default)
/// @description Return floor(real(field)) when present, otherwise floor(real(default)).
/// @param {struct|undefined} _s Source struct
/// @param {string} _key Field name
/// @param {real} _default Fallback value
/// @returns {real} Integer-like value
function scoring_struct_get_int_default(_s, _key, _default) {
    return floor(scoring_struct_get_real_default(_s, _key, _default));
}

/// @function scoring_struct_get_bool_default(_s, _key, _default)
/// @description Return bool(field) when present, otherwise bool(default).
/// @param {struct|undefined} _s Source struct
/// @param {string} _key Field name
/// @param {bool} _default Fallback value
/// @returns {bool} Boolean value
function scoring_struct_get_bool_default(_s, _key, _default) {
    return bool(scoring_struct_get_or_default(_s, _key, _default));
}

/// @function scoring_struct_get_string_default(_s, _key, _default)
/// @description Return string(field) when present, otherwise string(default).
/// @param {struct|undefined} _s Source struct
/// @param {string} _key Field name
/// @param {string} _default Fallback value
/// @returns {string} String value
function scoring_struct_get_string_default(_s, _key, _default) {
    return string(scoring_struct_get_or_default(_s, _key, _default));
}

/// @function scoring_struct_require_real(_s, _key, _context)
/// @description Fail fast when a required numeric field is missing; otherwise return real(field).
/// @param {struct|undefined} _s Source struct
/// @param {string} _key Required field name
/// @param {string} _context Error context prefix
/// @returns {real} Required numeric value
function scoring_struct_require_real(_s, _key, _context) {
    if (!is_struct(_s) || !variable_struct_exists(_s, _key)) {
        show_error(_context + ": missing required field " + _key, true);
    }
    return real(variable_struct_get(_s, _key));
}

/// @function scoring_event_match_normalize_settings(_settings)
/// @description Build a complete event-match settings struct with all expected keys populated.
/// @param {struct|undefined} _settings Raw settings
/// @returns {struct} Normalized event-match settings
function scoring_event_match_normalize_settings(_settings) {
    var max_delta_ms = scoring_struct_get_real_default(_settings, "event_match_max_delta_ms", -1);
    if (max_delta_ms <= 0) {
        max_delta_ms = scoring_struct_get_real_default(_settings, "onbeat_match_window_ms", 140);
    }

    var lead_in_ms = max(0, scoring_struct_get_real_default(_settings, "event_match_lead_in_ms", 80));
    var tail_out_ms = max(0, scoring_struct_get_real_default(_settings, "event_match_tail_out_ms", 120));
    var grace_anchor_lead_ms = scoring_struct_get_real_default(_settings, "grace_anchor_lead_ms", 250);

    return {
        event_match_max_delta_ms: max(1, max_delta_ms),
        event_match_skip_target_penalty: max(1, scoring_struct_get_real_default(_settings, "event_match_skip_target_penalty", 120)),
        event_match_skip_player_penalty: max(1, scoring_struct_get_real_default(_settings, "event_match_skip_player_penalty", 80)),
        event_match_lane_mismatch_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_lane_mismatch_penalty", 20)),
        event_match_interval_prior_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_interval_prior_penalty", 20)),
        event_match_lead_in_ms: lead_in_ms,
        event_match_tail_out_ms: tail_out_ms,
        event_match_include_notes: scoring_struct_get_bool_default(_settings, "event_match_include_notes", true),
        event_match_include_emb_clusters: scoring_struct_get_bool_default(_settings, "event_match_include_emb_clusters", true),
        event_match_note_requires_beat_start: scoring_struct_get_bool_default(_settings, "event_match_note_requires_beat_start", false),
        event_match_skip_grace_led_notes: scoring_struct_get_bool_default(_settings, "event_match_skip_grace_led_notes", false),
        grace_anchor_lead_ms: grace_anchor_lead_ms,
        event_match_noise_floor_ms: max(1, scoring_struct_get_real_default(_settings, "event_match_noise_floor_ms", 25)),
        event_match_grace_order_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_grace_order_penalty", 0)),
        event_match_pitch_implausible_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_pitch_implausible_penalty", 25)),
        event_match_duration_implausible_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_duration_implausible_penalty", 15)),
        event_match_noise_pair_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_noise_pair_penalty", 20)),
        event_match_neighborhood_beats: max(0.05, scoring_struct_get_real_default(_settings, "event_match_neighborhood_beats", 0.35)),
        event_match_min_neighborhood_ms: max(10, scoring_struct_get_real_default(_settings, "event_match_min_neighborhood_ms", 45)),
        event_match_role_mismatch_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_role_mismatch_penalty", 250)),
        event_match_melody_protection_multiplier: max(1.0, scoring_struct_get_real_default(_settings, "event_match_melody_protection_multiplier", 3.0)),
        event_match_grace_neighborhood_multiplier: max(1.0, scoring_struct_get_real_default(_settings, "event_match_grace_neighborhood_multiplier", 2.0)),
        event_match_grace_timing_cost_multiplier: max(0.1, scoring_struct_get_real_default(_settings, "event_match_grace_timing_cost_multiplier", 0.5)),
        event_match_use_measure_windows: scoring_struct_get_bool_default(_settings, "event_match_use_measure_windows", false),
        event_match_measure_prev_tail_ms: max(0, scoring_struct_get_real_default(_settings, "event_match_measure_prev_tail_ms", max(lead_in_ms, grace_anchor_lead_ms * 0.75))),
        event_match_measure_next_head_ms: max(0, scoring_struct_get_real_default(_settings, "event_match_measure_next_head_ms", max(tail_out_ms, grace_anchor_lead_ms * 0.75))),
        event_match_anchor_lane_bonus: max(0, scoring_struct_get_real_default(_settings, "event_match_anchor_lane_bonus", 10)),
        event_match_anchor_mismatch_penalty: max(0, scoring_struct_get_real_default(_settings, "event_match_anchor_mismatch_penalty", 40))
    };
}

/// @function scoring_judge_get_setting_defs(_judge_id)
/// @description Return UI/edit metadata for active overlap judge settings.
/// @param {string} _judge_id Judge id
/// @returns {array} Array of setting definitions
function scoring_judge_get_setting_defs(_judge_id) {
    return [
        { key: "count_rests", label: "Count rests", type: "bool", step: 1, min: 0, max: 1 },
        { key: "grade_a", label: "Grade A >=", type: "int", step: 5, min: 51, max: 100 },
        { key: "grade_b", label: "Grade B >=", type: "int", step: 5, min: 41, max: 99 },
        { key: "grade_c", label: "Grade C >=", type: "int", step: 5, min: 31, max: 99 },
        { key: "grade_d", label: "Grade D >=", type: "int", step: 5, min: 21, max: 99 }
    ];
}

/// @function scoring_judge_get_effective_settings(_judge_id)
/// @description Return effective settings for a judge by reading from the current registry.
/// @param {string} _judge_id Judge id
/// @returns {struct} Effective settings struct
function scoring_judge_get_effective_settings(_judge_id) {
    var jid = string(_judge_id);
    var reg = scoring_judge_settings_get_registry();
    for (var i = 0; i < array_length(reg); i++) {
        var row = reg[i];
        if (!is_struct(row)) continue;
        if (string(row.id ?? "") != jid) continue;
        if (is_struct(row.settings)) return row.settings;
    }
    return {};
}

/// @function scoring_judge_profile_get(_judge_id)
/// @description Return judge profile metadata used by detail popups (name, description, variable list, and compact row-order settings).
/// @param {string} _judge_id Judge id
/// @returns {struct} Judge profile struct
function scoring_judge_profile_get(_judge_id) {
    var jid = string(_judge_id);
    if (jid == "") jid = "ms_overlap";

    var base_vars = [{
        key: "score",
        label: "Score",
        format: "percent"
    }, {
        key: "matching_ms",
        label: "Matching ms",
        format: "ms"
    }, {
        key: "mismatch_ms",
        label: "Mismatch ms",
        format: "ms"
    }, {
        key: "expected_active_ms",
        label: "Expected active",
        format: "ms"
    }, {
        key: "player_active_ms",
        label: "Player active",
        format: "ms"
    }, {
        key: "total_ms",
        label: "Total ms",
        format: "ms"
    }, {
        key: "match_ratio",
        label: "Match ratio",
        format: "ratio"
    }, {
        key: "denominator_mode",
        label: "Denominator",
        format: "text"
    }];

    var profile = {
        id: jid,
        name: scoring_judge_display_name(jid),
        description: "Baseline score. Measures matching milliseconds using calibrated runtime timing.",
        variables: base_vars,
        compact_limit: 7,
        compact_order: ["score", "matching_ms", "mismatch_ms", "expected_active_ms", "player_active_ms", "total_ms", "denominator_mode"]
    };

    if (jid == "ms_overlap_uncal") {
        profile.description = "Diagnostic score. Uses the same overlap logic with calibration influence removed from target timing.";
        profile.compact_order = ["score", "matching_ms", "mismatch_ms", "target_shift_ms", "audio_output_offset_ms", "input_capture_offset_ms", "expected_active_ms"];
        array_push(profile.variables, {
            key: "target_shift_ms",
            label: "Target shift",
            format: "ms"
        });
        array_push(profile.variables, {
            key: "audio_output_offset_ms",
            label: "Audio offset",
            format: "ms"
        });
        array_push(profile.variables, {
            key: "input_capture_offset_ms",
            label: "Input offset",
            format: "ms"
        });
        array_push(profile.variables, {
            key: "visual_alignment_offset_ms",
            label: "Visual offset",
            format: "ms"
        });
    }

    return profile;
}

/// @function scoring_detail_metric_format(_label, _value, _format)
/// @description Format a detail metric value into a printable popup row.
/// @param {string} _label Label text
/// @param {*} _value Metric value
/// @param {string} _format Formatting hint: percent, ms, ratio, int, text
/// @returns {string} Formatted row text
function scoring_detail_metric_format(_label, _value, _format = "text") {
    var fmt = string(_format);
    var out = "";
    switch (fmt) {
        case "percent":
            out = string(round(clamp(real(_value), 0, 100))) + "%";
            break;
        case "ms":
            out = string(round(real(_value))) + " ms";
            break;
        case "ratio":
            out = string_format(clamp(real(_value), 0, 1), 0, 3);
            break;
        case "int":
            out = string(max(0, floor(real(_value))));
            break;
        default:
            out = string(_value);
            break;
    }
    return string(_label) + ": " + out;
}

/// @function scoring_note_canonical_from_span(_span)
/// @description Resolve canonical note name from a span, deriving from MIDI when needed.
/// @param {struct} _span Span struct
/// @returns {string} Canonical note or ""
function scoring_note_canonical_from_span(_span) {
    if (!is_struct(_span)) return "";
    var canon = variable_struct_exists(_span, "note_canonical") ? string(variable_struct_get(_span, "note_canonical")) : "";
    if (canon != "" && canon != "?") return canon;
    var midi_note = variable_struct_exists(_span, "note_midi") ? real(variable_struct_get(_span, "note_midi")) : -1;
    var midi_chan = variable_struct_exists(_span, "channel") ? real(variable_struct_get(_span, "channel")) : 0;
    canon = chanter_midi_to_canonical(midi_note, global.MIDI_chanter ?? "default", midi_chan);
    if (canon == "?") canon = "";
    return canon;
}

/// @function scoring_build_emb_groups_for_scoring(_planned_spans)
/// @description Build embellishment groups from planned spans, reusing gv_build_emb_groups when available.
/// @param {array} _planned_spans Planned span array
/// @returns {array} Embellishment group structs
function scoring_build_emb_groups_for_scoring(_planned_spans) {
    if (!is_array(_planned_spans) || array_length(_planned_spans) <= 0) return [];
    var gv_idx = asset_get_index("gv_build_emb_groups");
    if (script_exists(gv_idx)) {
        return gv_build_emb_groups(_planned_spans);
    }
    return [];
}

/// @function scoring_build_emb_valid_intervals(_emb_groups, _player_spans)
/// @description Build matched player intervals inside embellishment windows using ordered expected-note matching with recovery.
/// @param {array} _emb_groups Embellishment groups from scoring_build_emb_groups_for_scoring
/// @param {array} _player_spans Player spans
/// @returns {array} Array of matched interval structs {start_ms, end_ms, group_index, expected_index, canonical}
function scoring_build_emb_valid_intervals(_emb_groups, _player_spans) {
    var out = [];
    if (!is_array(_emb_groups) || !is_array(_player_spans)) return out;

    for (var gi = 0; gi < array_length(_emb_groups); gi++) {
        var grp = _emb_groups[gi];
        if (!is_struct(grp)) continue;
        var wstart = real(grp.window_start_ms ?? 0);
        var wend = real(grp.window_end_ms ?? wstart);
        if (wend <= wstart) continue;
        var expected = variable_struct_exists(grp, "expected_notes") && is_array(variable_struct_get(grp, "expected_notes"))
            ? variable_struct_get(grp, "expected_notes")
            : [];
        if (array_length(expected) <= 0) continue;

        var candidates = [];
        for (var p_i = 0; p_i < array_length(_player_spans); p_i++) {
            var ps = _player_spans[p_i];
            if (!is_struct(ps)) continue;

            var ps1 = min(real(ps.start_ms ?? 0), real(ps.end_ms ?? 0));
            var ps2 = max(real(ps.start_ms ?? 0), real(ps.end_ms ?? 0));
            if (ps2 <= wstart || ps1 >= wend) continue;

            var canon = scoring_note_canonical_from_span(ps);
            if (canon == "") continue;

            var ov1 = max(ps1, wstart);
            var ov2 = min(ps2, wend);
            if (ov2 <= ov1) continue;

            array_push(candidates, {
                start_ms: ps1,
                end_ms: ps2,
                overlap_start_ms: ov1,
                overlap_end_ms: ov2,
                canonical: canon,
                contained: (ps1 >= wstart && ps2 <= wend)
            });
        }

        if (array_length(candidates) > 1) {
            array_sort(candidates, function(_a, _b) {
                var da = real(_a.start_ms ?? 0) - real(_b.start_ms ?? 0);
                if (abs(da) > 0.0001) return da;
                return real(_a.end_ms ?? 0) - real(_b.end_ms ?? 0);
            });
        }

        var exp_idx = 0;
        var n_exp = array_length(expected);
        for (var ci = 0; ci < array_length(candidates); ci++) {
            if (exp_idx >= n_exp) break;
            var cand = candidates[ci];

            var want = string(expected[exp_idx]);
            var got = string(cand.canonical ?? "");
            if (got == want) {
                array_push(out, {
                    start_ms: real(cand.overlap_start_ms ?? cand.start_ms ?? 0),
                    end_ms: real(cand.overlap_end_ms ?? cand.end_ms ?? 0),
                    group_index: gi,
                    expected_index: exp_idx,
                    canonical: got
                });
                exp_idx += 1;
            }
        }
    }

    return out;
}

/// @function scoring_interval_active_at_time(_intervals, _t_ms)
/// @description Return true when any interval contains _t_ms.
/// @param {array} _intervals Array of {start_ms,end_ms}
/// @param {real} _t_ms Time sample
/// @returns {bool}
function scoring_interval_active_at_time(_intervals, _t_ms) {
    if (!is_array(_intervals)) return false;
    for (var i = 0; i < array_length(_intervals); i++) {
        var it = _intervals[i];
        if (!is_struct(it)) continue;
        var a1 = min(real(it.start_ms ?? 0), real(it.end_ms ?? 0));
        var a2 = max(real(it.start_ms ?? 0), real(it.end_ms ?? 0));
        if (_t_ms >= a1 && _t_ms < a2) return true;
    }
    return false;
}

/// @function scoring_emb_group_active_at_time(_emb_groups, _t_ms)
/// @description Return true when _t_ms lies in any embellishment window.
/// @param {array} _emb_groups Embellishment group array
/// @param {real} _t_ms Time sample
/// @returns {bool}
function scoring_emb_group_active_at_time(_emb_groups, _t_ms) {
    if (!is_array(_emb_groups)) return false;
    for (var i = 0; i < array_length(_emb_groups); i++) {
        var grp = _emb_groups[i];
        if (!is_struct(grp)) continue;
        var g1 = real(grp.window_start_ms ?? 0);
        var g2 = real(grp.window_end_ms ?? g1);
        if (_t_ms >= g1 && _t_ms < g2) return true;
    }
    return false;
}

/// @function scoring_score_measure_ms_overlap_emb_window(_measure_entry, _planned_spans, _player_spans, _emb_groups, _emb_valid_intervals, _settings)
/// @description Score a measure using strict ms-overlap outside embellishment windows and ordered-window matching inside windows.
/// @param {struct} _measure_entry Measure entry {measure,start_ms,end_ms,part}
/// @param {array} _planned_spans Planned spans
/// @param {array} _player_spans Player spans
/// @param {array} _emb_groups Embellishment groups built from planned spans
/// @param {array} _emb_valid_intervals Matched in-window player intervals from scoring_build_emb_valid_intervals
/// @param {struct} [_settings] Scoring settings
/// @returns {struct} Scoring result {measure,start_ms,end_ms,total_ms,matching_ms,mismatch_ms,expected_active_ms,player_active_ms,score}
function scoring_score_measure_ms_overlap_emb_window(_measure_entry, _planned_spans, _player_spans, _emb_groups, _emb_valid_intervals, _settings = undefined) {
    var measure_entry = is_struct(_measure_entry) ? _measure_entry : {};
    var measure_num = floor(real(variable_struct_exists(measure_entry, "measure") ? variable_struct_get(measure_entry, "measure") : -1));
    var part_num = floor(real(variable_struct_exists(measure_entry, "part") ? variable_struct_get(measure_entry, "part") : 1));
    if (part_num < 1) part_num = 1;
    var nav_idx = floor(real(variable_struct_exists(measure_entry, "nav_idx") ? variable_struct_get(measure_entry, "nav_idx") : -1));
    var start_ms = real(variable_struct_exists(measure_entry, "start_ms") ? variable_struct_get(measure_entry, "start_ms") : 0);
    var end_ms = max(start_ms, real(variable_struct_exists(measure_entry, "end_ms") ? variable_struct_get(measure_entry, "end_ms") : start_ms));
    var total_ms = max(0, end_ms - start_ms);
    var measure_ref_key = scoring_measure_ref_key(part_num, measure_num, nav_idx);

    var result = {
        measure: measure_num,
        part: part_num,
        nav_idx: nav_idx,
        measure_ref_key: measure_ref_key,
        start_ms: start_ms,
        end_ms: end_ms,
        total_ms: total_ms,
        matching_ms: 0,
        mismatch_ms: total_ms,
        expected_active_ms: 0,
        player_active_ms: 0,
        score: 0
    };
    if (total_ms <= 0.001) return result;

    var planned = scoring_filter_spans_in_window(_planned_spans, start_ms, end_ms);
    var player = scoring_filter_spans_in_window(_player_spans, start_ms, end_ms);
    var boundaries = [start_ms, end_ms];

    for (var i = 0; i < array_length(planned); i++) {
        var ps = planned[i];
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(ps.start_ms ?? start_ms), start_ms, end_ms));
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(ps.end_ms ?? end_ms), start_ms, end_ms));
    }
    for (var j = 0; j < array_length(player); j++) {
        var us = player[j];
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(us.start_ms ?? start_ms), start_ms, end_ms));
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(us.end_ms ?? end_ms), start_ms, end_ms));
    }
    if (is_array(_emb_groups)) {
        for (var gi = 0; gi < array_length(_emb_groups); gi++) {
            var grp = _emb_groups[gi];
            if (!is_struct(grp)) continue;
            var w1 = clamp(real(grp.window_start_ms ?? start_ms), start_ms, end_ms);
            var w2 = clamp(real(grp.window_end_ms ?? w1), start_ms, end_ms);
            boundaries = scoring_boundaries_add_unique(boundaries, w1);
            boundaries = scoring_boundaries_add_unique(boundaries, w2);
        }
    }

    if (array_length(boundaries) > 1) {
        array_sort(boundaries, function(_a, _b) { return real(_a) - real(_b); });
    }

    var matching_ms = 0;
    var expected_active_ms = 0;
    var player_active_ms = 0;
    var _count_rests  = is_struct(_settings) && variable_struct_exists(_settings, "count_rests")
        ? bool(_settings[$ "count_rests"]) : false;

    for (var bi = 0; bi < array_length(boundaries) - 1; bi++) {
        var seg_a = real(boundaries[bi]);
        var seg_b = real(boundaries[bi + 1]);
        var seg_ms = max(0, seg_b - seg_a);
        if (seg_ms <= 0.0001) continue;

        var sample_t = seg_a + (seg_ms * 0.5);
        var planned_key = scoring_lane_key_at_time(planned, sample_t);
        var player_key  = scoring_lane_key_at_time(player, sample_t);
        var in_emb = scoring_emb_group_active_at_time(_emb_groups, sample_t);
        var valid_emb_player = scoring_interval_active_at_time(_emb_valid_intervals, sample_t);

        if (_count_rests) {
            if (planned_key == "") {
                if (player_key == "") matching_ms += seg_ms;
            } else {
                if (in_emb) {
                    if (valid_emb_player) matching_ms += seg_ms;
                } else {
                    if (planned_key == player_key) matching_ms += seg_ms;
                }
                expected_active_ms += seg_ms;
            }
        } else {
            if (planned_key != "") {
                if (in_emb) {
                    if (valid_emb_player) matching_ms += seg_ms;
                } else {
                    if (planned_key == player_key) matching_ms += seg_ms;
                }
                expected_active_ms += seg_ms;
            }
        }
        if (player_key != "") player_active_ms += seg_ms;
    }

    var _denom = _count_rests ? total_ms : max(1, expected_active_ms);
    result.matching_ms = matching_ms;
    result.mismatch_ms = max(0, _denom - matching_ms);
    result.expected_active_ms = expected_active_ms;
    result.player_active_ms = player_active_ms;
    result.score = clamp((matching_ms / _denom) * 100, 0, 100);
    return result;
}

/// @function scoring_score_measure_ms_overlap(_measure_entry, _planned_spans, _player_spans, _settings)
/// @description Score a single measure by comparing planned and player lane activity in the measure's time window. Returns a struct with matching_ms, mismatch_ms, expected_active_ms, player_active_ms, and score (0–100).
/// @param {struct} _measure_entry  {measure, start_ms, end_ms, part}
/// @param {array}  _planned_spans  Planned note spans for the measure window
/// @param {array}  _player_spans   Player MIDI spans for the measure window
/// @param {struct} [_settings]     Optional scoring settings from scoring_ms_overlap_get_effective_settings
/// @returns {struct}  Scoring result {measure, start_ms, end_ms, total_ms, matching_ms, mismatch_ms, expected_active_ms, player_active_ms, score}
function scoring_score_measure_ms_overlap(_measure_entry, _planned_spans, _player_spans, _settings = undefined) {
    var measure_entry = is_struct(_measure_entry) ? _measure_entry : {};
    var measure_num = floor(real(variable_struct_exists(measure_entry, "measure") ? variable_struct_get(measure_entry, "measure") : -1));
    var part_num = floor(real(variable_struct_exists(measure_entry, "part") ? variable_struct_get(measure_entry, "part") : 1));
    if (part_num < 1) part_num = 1;
    var nav_idx = floor(real(variable_struct_exists(measure_entry, "nav_idx") ? variable_struct_get(measure_entry, "nav_idx") : -1));
    var start_ms = real(variable_struct_exists(measure_entry, "start_ms") ? variable_struct_get(measure_entry, "start_ms") : 0);
    var end_ms = max(start_ms, real(variable_struct_exists(measure_entry, "end_ms") ? variable_struct_get(measure_entry, "end_ms") : start_ms));
    var total_ms = max(0, end_ms - start_ms);
    var measure_ref_key = scoring_measure_ref_key(part_num, measure_num, nav_idx);

    var result = {
        measure: measure_num,
        part: part_num,
        nav_idx: nav_idx,
        measure_ref_key: measure_ref_key,
        start_ms: start_ms,
        end_ms: end_ms,
        total_ms: total_ms,
        matching_ms: 0,
        mismatch_ms: total_ms,
        expected_active_ms: 0,
        player_active_ms: 0,
        score: 0
    };

    if (total_ms <= 0.001) {
        return result;
    }

    var planned = scoring_filter_spans_in_window(_planned_spans, start_ms, end_ms);
    var player = scoring_filter_spans_in_window(_player_spans, start_ms, end_ms);

    var boundaries = [start_ms, end_ms];

    for (var i = 0; i < array_length(planned); i++) {
        var ps = planned[i];
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(ps.start_ms ?? start_ms), start_ms, end_ms));
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(ps.end_ms ?? end_ms), start_ms, end_ms));
    }
    for (var j = 0; j < array_length(player); j++) {
        var us = player[j];
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(us.start_ms ?? start_ms), start_ms, end_ms));
        boundaries = scoring_boundaries_add_unique(boundaries, clamp(real(us.end_ms ?? end_ms), start_ms, end_ms));
    }

    if (array_length(boundaries) > 1) {
        array_sort(boundaries, function(_a, _b) {
            return real(_a) - real(_b);
        });
    }

    var matching_ms = 0;
    var expected_active_ms = 0;
    var player_active_ms = 0;

    var _count_rests  = is_struct(_settings) && variable_struct_exists(_settings, "count_rests")
        ? bool(_settings[$ "count_rests"]) : false;

    for (var bi = 0; bi < array_length(boundaries) - 1; bi++) {
        var seg_a = real(boundaries[bi]);
        var seg_b = real(boundaries[bi + 1]);
        var seg_ms = max(0, seg_b - seg_a);
        if (seg_ms <= 0.0001) continue;

        var sample_t = seg_a + (seg_ms * 0.5);
        var planned_key = scoring_lane_key_at_time(planned, sample_t);
        var player_key  = scoring_lane_key_at_time(player,  sample_t);

        if (_count_rests) {
            // Count rests: rest-vs-rest matches count; use full window as denominator.
            if (planned_key == player_key) matching_ms += seg_ms;
            if (planned_key != "") expected_active_ms += seg_ms;
        } else {
            // Exclude rests: only score time where the tune expects a note.
            if (planned_key != "") {
                if (planned_key == player_key) matching_ms += seg_ms;
                expected_active_ms += seg_ms;
            }
        }
        if (player_key != "") player_active_ms += seg_ms;
    }

    var _denom = _count_rests ? total_ms : max(1, expected_active_ms);
    result.matching_ms = matching_ms;
    result.mismatch_ms = max(0, _denom - matching_ms);
    result.expected_active_ms = expected_active_ms;
    result.player_active_ms = player_active_ms;
    result.score = clamp((matching_ms / _denom) * 100, 0, 100);

    return result;
}

/// @function scoring_measure_ref_key(_part_num, _measure_num, _nav_idx)
/// @description Build canonical structural score key as `part:measure[:nav_idx]`.
/// @param {real} _part_num  Part number (1-based)
/// @param {real} _measure_num  Measure number (1-based)
/// @param {real} _nav_idx  Optional nav index; omit from key when < 0
/// @returns {string} Canonical key or "" when part/measure are invalid.
function scoring_measure_ref_key(_part_num, _measure_num, _nav_idx = -1) {
    var part_num = floor(real(_part_num));
    var measure_num = floor(real(_measure_num));
    var nav_idx = floor(real(_nav_idx));
    if (part_num < 1 || measure_num < 1) return "";
    if (nav_idx >= 0) return string(part_num) + ":" + string(measure_num) + ":" + string(nav_idx);
    return string(part_num) + ":" + string(measure_num);
}

function scoring_measure_result_get_key(_m) {
    if (!is_struct(_m)) return "";
    if (variable_struct_exists(_m, "measure_ref_key")) {
        var explicit_key = string(variable_struct_get(_m, "measure_ref_key"));
        if (explicit_key != "") return explicit_key;
    }

    var part_num = floor(real(_m.part ?? -1));
    var measure_num = floor(real(_m.measure ?? -1));
    var nav_idx = floor(real(_m.nav_idx ?? -1));
    return scoring_measure_ref_key(part_num, measure_num, nav_idx);
}

function scoring_measure_results_to_key_map(_measure_results) {
    var out = {};
    if (!is_array(_measure_results)) return out;

    for (var i = 0; i < array_length(_measure_results); i++) {
        var measure_result = _measure_results[i];
        if (!is_struct(measure_result)) continue;

        var score_value = real(measure_result.score ?? 0);
        var measure_num = floor(real(measure_result.measure ?? -1));
        if (measure_num < 1) continue;

        var key = scoring_measure_result_get_key(measure_result);
        if (key != "") {
            out[$ key] = score_value;
        }

        var part_num = floor(real(measure_result.part ?? -1));
        if (part_num >= 1) {
            var seed_key = scoring_measure_ref_key(part_num, measure_num, -1);
            if (seed_key != "" && !variable_struct_exists(out, seed_key)) {
                out[$ seed_key] = score_value;
            }
        }
    }

    return out;
}

function scoring_measure_result_matches(_m, _measure_num, _part_num = -1, _nav_idx = -1, _measure_key = "") {
    if (!is_struct(_m)) return false;

    var target_measure = floor(real(_measure_num));
    var target_part = floor(real(_part_num));
    var target_nav = floor(real(_nav_idx));
    var target_key = string(_measure_key);

    var m_measure = floor(real(_m.measure ?? -1));
    if (m_measure != target_measure) return false;

    var m_part = floor(real(_m.part ?? -1));
    var m_nav = floor(real(_m.nav_idx ?? -1));
    var m_key = scoring_measure_result_get_key(_m);

    if (target_key != "") {
        if (m_key == target_key) return true;

        if (target_part >= 1) {
            var target_seed = scoring_measure_ref_key(target_part, target_measure, -1);
            var m_seed = (m_part >= 1) ? scoring_measure_ref_key(m_part, m_measure, -1) : "";
            if (target_seed != "" && target_seed == m_seed) return true;
        }
    }

    if (target_part >= 1 && m_part >= 1 && m_part != target_part) return false;
    if (target_nav >= 0 && m_nav >= 0 && m_nav != target_nav) return false;
    return true;
}

/// @function scoring_apply_run_to_runtime(_run_summary)
/// @description Store a scoring run summary into all runtime globals and update timeline_state maps. Called at the end of scoring_build_ms_overlap_summary.
/// @param {struct} _run_summary  Scoring summary struct from scoring_build_ms_overlap_summary
/// @param {bool} [_promote_selected]  When true, also promote this run to global top-level score fields and selected judge
/// @reads   global.timeline_state
/// @writes  global.scoring_last_run, global.performance_score, global.last_score, global.run_score, global.final_score, global.overall_score, global.timeline_state.score_selected_judge, global.timeline_state.score_measure_maps_by_key, global.timeline_state.score_overall_by_judge, global.timeline_state.score_raw_by_judge, global.timeline_state.score_measure_results_by_judge, global.timeline_state.score_by_segment
/// @objects none
/// @callers scoring_build_ms_overlap_summary
function scoring_apply_run_to_runtime(_run_summary, _promote_selected = true) {
    if (!is_struct(_run_summary)) return;

    var promote_selected = bool(_promote_selected);
    var overall = real(variable_struct_exists(_run_summary, "overall_score") ? variable_struct_get(_run_summary, "overall_score") : 0);

    if (!variable_global_exists("timeline_state") || !is_struct(global.timeline_state)) {
        if (promote_selected) {
            global.scoring_last_run = _run_summary;
            global.performance_score = overall;
            global.last_score = overall;
            global.run_score = overall;
            global.final_score = overall;
            global.overall_score = overall;
        }
        return;
    }

    var judge_id = string(variable_struct_exists(_run_summary, "judge_id") ? variable_struct_get(_run_summary, "judge_id") : (variable_struct_exists(_run_summary, "selected_judge_id") ? variable_struct_get(_run_summary, "selected_judge_id") : "ms_overlap"));
    var measure_results = variable_struct_exists(_run_summary, "measure_scores")
        ? variable_struct_get(_run_summary, "measure_scores")
        : [];
    var map_by_key = scoring_measure_results_to_key_map(measure_results);

    if (!variable_struct_exists(global.timeline_state, "score_measure_maps_by_key") || !is_struct(global.timeline_state.score_measure_maps_by_key)) {
        variable_struct_set(global.timeline_state, "score_measure_maps_by_key", {});
    }
    var maps_by_key = variable_struct_get(global.timeline_state, "score_measure_maps_by_key");
    maps_by_key[$ judge_id] = map_by_key;
    variable_struct_set(global.timeline_state, "score_measure_maps_by_key", maps_by_key);

    if (!variable_struct_exists(global.timeline_state, "score_overall_by_judge") || !is_struct(variable_struct_get(global.timeline_state, "score_overall_by_judge"))) {
        variable_struct_set(global.timeline_state, "score_overall_by_judge", {});
    }
    var overall_map = variable_struct_get(global.timeline_state, "score_overall_by_judge");
    overall_map[$ judge_id] = overall;
    variable_struct_set(global.timeline_state, "score_overall_by_judge", overall_map);

    if (!variable_struct_exists(global.timeline_state, "score_raw_by_judge") || !is_struct(variable_struct_get(global.timeline_state, "score_raw_by_judge"))) {
        variable_struct_set(global.timeline_state, "score_raw_by_judge", {});
    }
    var raw_map = variable_struct_get(global.timeline_state, "score_raw_by_judge");
    raw_map[$ judge_id] = variable_struct_exists(_run_summary, "raw") ? variable_struct_get(_run_summary, "raw") : {};
    variable_struct_set(global.timeline_state, "score_raw_by_judge", raw_map);

    if (!variable_struct_exists(global.timeline_state, "score_measure_results_by_judge") || !is_struct(variable_struct_get(global.timeline_state, "score_measure_results_by_judge"))) {
        variable_struct_set(global.timeline_state, "score_measure_results_by_judge", {});
    }
    var results_map = variable_struct_get(global.timeline_state, "score_measure_results_by_judge");
    results_map[$ judge_id] = measure_results;
    variable_struct_set(global.timeline_state, "score_measure_results_by_judge", results_map);

    if (variable_struct_exists(_run_summary, "score_by_segment") && is_array(variable_struct_get(_run_summary, "score_by_segment"))) {
        var incoming = variable_struct_get(_run_summary, "score_by_segment");
        var merged = (variable_struct_exists(global.timeline_state, "score_by_segment") && is_array(global.timeline_state.score_by_segment))
            ? global.timeline_state.score_by_segment
            : [];

        var n_in = array_length(incoming);
        if (!is_array(merged) || array_length(merged) < n_in) {
            var resized = array_create(n_in, undefined);
            for (var ri = 0; ri < array_length(merged); ri++) resized[ri] = merged[ri];
            merged = resized;
        }

        for (var si = 0; si < n_in; si++) {
            var src_seg = incoming[si];
            if (!is_struct(src_seg)) continue;

            var dst_seg = merged[si];
            if (!is_struct(dst_seg)) dst_seg = {};

            var src_maps_by_key = variable_struct_exists(src_seg, "score_measure_maps_by_key") && is_struct(src_seg.score_measure_maps_by_key)
                ? src_seg.score_measure_maps_by_key
                : {};
            var dst_maps_by_key = variable_struct_exists(dst_seg, "score_measure_maps_by_key") && is_struct(dst_seg.score_measure_maps_by_key)
                ? dst_seg.score_measure_maps_by_key
                : {};
            dst_maps_by_key[$ judge_id] = variable_struct_exists(src_maps_by_key, judge_id)
                ? src_maps_by_key[$ judge_id]
                : scoring_measure_results_to_key_map(src_seg.measure_scores ?? []);
            dst_seg.score_measure_maps_by_key = dst_maps_by_key;

            var dst_results_by_judge = variable_struct_exists(dst_seg, "measure_results_by_judge") && is_struct(dst_seg.measure_results_by_judge)
                ? dst_seg.measure_results_by_judge
                : {};
            dst_results_by_judge[$ judge_id] = variable_struct_exists(src_seg, "measure_scores") ? src_seg.measure_scores : [];
            dst_seg.measure_results_by_judge = dst_results_by_judge;

            var dst_overall_by_judge = variable_struct_exists(dst_seg, "overall_by_judge") && is_struct(dst_seg.overall_by_judge)
                ? dst_seg.overall_by_judge
                : {};
            dst_overall_by_judge[$ judge_id] = real(src_seg.overall_score ?? 0);
            dst_seg.overall_by_judge = dst_overall_by_judge;

            var dst_raw_by_judge = variable_struct_exists(dst_seg, "raw_by_judge") && is_struct(dst_seg.raw_by_judge)
                ? dst_seg.raw_by_judge
                : {};
            dst_raw_by_judge[$ judge_id] = variable_struct_exists(src_seg, "raw") ? src_seg.raw : {};
            dst_seg.raw_by_judge = dst_raw_by_judge;

            if (promote_selected) {
                dst_seg.measure_scores = variable_struct_exists(src_seg, "measure_scores") ? src_seg.measure_scores : [];
                dst_seg.overall_score = real(src_seg.overall_score ?? 0);
                dst_seg.raw = variable_struct_exists(src_seg, "raw") ? src_seg.raw : {};
                dst_seg.score_selected_judge = judge_id;
            } else if (!variable_struct_exists(dst_seg, "score_selected_judge")) {
                var seg_default_judge = variable_struct_exists(global.timeline_state, "score_selected_judge")
                    ? string(global.timeline_state.score_selected_judge)
                    : "ms_overlap";
                if (seg_default_judge == "") seg_default_judge = "ms_overlap";
                dst_seg.score_selected_judge = seg_default_judge;
            }

            merged[si] = dst_seg;
        }

        variable_struct_set(global.timeline_state, "score_by_segment", merged);
    }

    if (promote_selected) {
        global.scoring_last_run = _run_summary;
        global.performance_score = overall;
        global.last_score = overall;
        global.run_score = overall;
        global.final_score = overall;
        global.overall_score = overall;
        variable_struct_set(global.timeline_state, "score_selected_judge", judge_id);
    }
}

/// @function scoring_shift_spans(_spans, _offset_ms)
/// @description Return a copy of a span array with all timestamps shifted by _offset_ms.
/// @param {array} _spans      Source span array {start_ms, end_ms, lane_idx, ...}
/// @param {real}  _offset_ms  Millisecond shift (positive = shift later, negative = shift earlier)
/// @returns {array}  New shifted span array (shallow field copy + adjusted timestamps)
function scoring_shift_spans(_spans, _offset_ms) {
    var out = [];
    if (!is_array(_spans)) return out;
    var n = array_length(_spans);
    for (var i = 0; i < n; i++) {
        var s = _spans[i];
        if (!is_struct(s)) continue;
        var keys = struct_get_names(s);
        var copy = {};
        for (var ki = 0; ki < array_length(keys); ki++) {
            copy[$ keys[ki]] = s[$ keys[ki]];
        }
        copy.start_ms = real(s.start_ms ?? 0) + _offset_ms;
        copy.end_ms   = real(s.end_ms   ?? 0) + _offset_ms;
        array_push(out, copy);
    }
    return out;
}

/// @function scoring_shift_player_spans(_spans, _offset_ms)
/// @description Backward-compatible alias for scoring_shift_spans for player traces.
/// @param {array} _spans      Source span array {start_ms, end_ms, lane_idx, ...}
/// @param {real}  _offset_ms  Millisecond shift (positive = shift later, negative = shift earlier)
/// @returns {array}  New shifted span array
function scoring_shift_player_spans(_spans, _offset_ms) {
    return scoring_shift_spans(_spans, _offset_ms);
}

/// @function scoring_build_ms_overlap_summary(_export_info, _judge_id, _score_compare_offset_override_ms, _apply_to_runtime)
/// @description Run full ms_overlap scoring across all measures (tune or set mode), accumulate per-segment and overall scores, call scoring_apply_run_to_runtime, and return the summary struct.
/// @param {struct|undefined} [_export_info]  Optional {tune_id, bpm, swing} for context key generation
/// @param {string} [_judge_id]  Judge id to stamp on the summary (default "ms_overlap")
/// @param {real|undefined} [_score_compare_offset_override_ms]  Optional override for scoring compare offset; undefined uses timeline_cfg
/// @param {bool} [_apply_to_runtime]  True to promote this summary as active runtime score, false to cache only
/// @returns {struct}  Full scoring summary: {schema_version, judge_id, overall_score, measure_scores, raw, ...}
/// @reads   global.timeline_state (planned_spans, review_full_trace, player_in, measure_nav_entries, score_by_segment), global.playback_context, global.current_bpm, global.swing_mult, global.score_segments_sprites, global.score_snippet_durations, global.score_units_per_measure, global.score_has_pickup
/// @writes  global.scoring_last_run, global.performance_score, global.last_score, global.run_score, global.final_score, global.overall_score, global.timeline_state (via scoring_apply_run_to_runtime + score_by_segment), global.score_snippet_durations, global.score_units_per_measure, global.score_has_pickup
/// @objects none
/// @callers scr_button_scripts (end-of-tune path), obj_game_controller
function scoring_build_ms_overlap_summary(_export_info = undefined, _judge_id = "ms_overlap", _score_compare_offset_override_ms = undefined, _apply_to_runtime = true) {
    var tune_id = "";
    var bpm = variable_global_exists("current_bpm") ? real(global.current_bpm) : 0;
    var swing = variable_global_exists("swing_mult") ? string(global.swing_mult) : "";
    if (is_struct(_export_info)) {
        if (variable_struct_exists(_export_info, "tune_id")) tune_id = string(variable_struct_get(_export_info, "tune_id"));
        if (variable_struct_exists(_export_info, "bpm")) bpm = real(variable_struct_get(_export_info, "bpm"));
        if (variable_struct_exists(_export_info, "swing")) swing = string(variable_struct_get(_export_info, "swing"));
    }
    var player_key = scoring_get_player_id();

    var planned_spans = [];
    var player_spans = [];

    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
        if (variable_struct_exists(global.timeline_state, "planned_spans") && is_array(variable_struct_get(global.timeline_state, "planned_spans"))) {
            planned_spans = variable_struct_get(global.timeline_state, "planned_spans");
        }
        if (variable_struct_exists(global.timeline_state, "review_full_trace")
            && is_array(variable_struct_get(global.timeline_state, "review_full_trace"))
            && array_length(variable_struct_get(global.timeline_state, "review_full_trace")) > 0) {
            player_spans = variable_struct_get(global.timeline_state, "review_full_trace");
        } else if (variable_struct_exists(global.timeline_state, "player_in") && is_array(variable_struct_get(global.timeline_state, "player_in"))) {
            player_spans = variable_struct_get(global.timeline_state, "player_in");
        }
    }

    // Scoring compare offset removed from calibration model (must keep feedback honest)
    if (!is_undefined(_score_compare_offset_override_ms)) {
        scoring_calibration_debug_log("[JUDGE_BUILD] " + string(_judge_id) + " | override=" + string(_score_compare_offset_override_ms) + " [IGNORED]");
    }

    var _settings = scoring_ms_overlap_get_effective_settings();
    var _count_rests = bool(variable_struct_exists(_settings, "count_rests") ? variable_struct_get(_settings, "count_rests") : false);
    var judge_id = string(_judge_id);
    if (judge_id == "") judge_id = "ms_overlap";
    var judge_name = scoring_judge_display_name(judge_id);
    var part_key = scoring_get_selected_part_key();
    var selected_tune_channel = scoring_get_selected_tune_channel();

    var _uncal_target_shift_ms = 0;
    var _uncal_audio_ms = 0;
    var _uncal_visual_ms = 0;
    var _uncal_input_ms = 0;

    var planned_spans_for_score = planned_spans;
    if (judge_id == "ms_overlap_uncal") {
        if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)) {
            if (variable_struct_exists(global.timeline_cfg, "audio_output_offset_ms")) {
                _uncal_audio_ms = real(global.timeline_cfg.audio_output_offset_ms);
            }
            if (variable_struct_exists(global.timeline_cfg, "visual_alignment_offset_ms")) {
                _uncal_visual_ms = real(global.timeline_cfg.visual_alignment_offset_ms);
            }
            if (variable_struct_exists(global.timeline_cfg, "input_capture_offset_ms")) {
                _uncal_input_ms = real(global.timeline_cfg.input_capture_offset_ms);
            }
        }

        // Uncalibrated view: compare against where targets would be if active offsets were zero.
        // We keep player spans raw and move the target timeline instead.
        _uncal_target_shift_ms = -(_uncal_audio_ms + _uncal_input_ms);
        planned_spans_for_score = scoring_shift_spans(planned_spans, _uncal_target_shift_ms);
        scoring_calibration_debug_log("[JUDGE_BUILD] " + judge_id
            + " | target_shift_ms=" + string(_uncal_target_shift_ms)
            + " | audio_ms=" + string(_uncal_audio_ms)
            + " | input_ms=" + string(_uncal_input_ms)
            + " | visual_ms=" + string(_uncal_visual_ms));
    }

    if (selected_tune_channel >= 0 && is_array(planned_spans_for_score)) {
        var filtered_planned_spans = [];
        var planned_n = array_length(planned_spans_for_score);
        for (var spi = 0; spi < planned_n; spi++) {
            var span = planned_spans_for_score[spi];
            if (!is_struct(span)) continue;
            var span_channel = floor(real(span.channel ?? -1));
            if (span_channel != selected_tune_channel) continue;
            array_push(filtered_planned_spans, span);
        }
        planned_spans_for_score = filtered_planned_spans;
    }

    var _emb_groups_for_score = [];
    var _emb_valid_intervals_for_score = [];

    // Overall accumulators (aggregated across all scored measures)
    var measures_out = [];
    var total_ms = 0;
    var matching_ms = 0;
    var expected_active_ms = 0;
    var player_active_ms = 0;

    // --- Set mode: score each segment independently using its own nav entries ---
    var _is_set = variable_global_exists("playback_context")
        && is_struct(global.playback_context)
        && string(global.playback_context[$ "mode"] ?? "") == "set";
    var _score_by_seg = [];

    if (_is_set) {
        var _segs = global.playback_context[$ "segments"];
        if (!is_array(_segs)) _segs = [];
        var _seg_count = array_length(_segs);
        _score_by_seg = array_create(_seg_count, undefined);
        var _seg_score_cache = variable_global_exists("score_segments_sprites")
            ? global.score_segments_sprites
            : [];

        // Preserve active segment score metadata so this scoring pass does not
        // leave global score state pointing at an arbitrary segment.
        var _saved_durations = variable_global_exists("score_snippet_durations")
            ? global.score_snippet_durations
            : [];
        var _saved_units_per_measure = variable_global_exists("score_units_per_measure")
            ? real(global.score_units_per_measure)
            : 0;
        var _saved_has_pickup = variable_global_exists("score_has_pickup")
            ? bool(global.score_has_pickup)
            : false;

        for (var _si = 0; _si < _seg_count; _si++) {
            var _seg = _segs[_si];
            if (!is_struct(_seg)) { _score_by_seg[_si] = undefined; continue; }

            // Ensure nav-building uses this segment's exported snippet metadata.
            // Without this, all segments inherit whichever tune bundle is
            // currently loaded globally (often the final segment in the set).
            var _seg_cache_ok = is_array(_seg_score_cache)
                && _si >= 0
                && _si < array_length(_seg_score_cache)
                && is_struct(_seg_score_cache[_si]);
            if (_seg_cache_ok) {
                var _seg_cache = _seg_score_cache[_si];
                if (variable_global_exists("score_snippet_durations")) {
                    global.score_snippet_durations = _seg_cache[$ "durations"] ?? [];
                }
                if (variable_global_exists("score_units_per_measure")) {
                    global.score_units_per_measure = real(_seg_cache[$ "units_per_measure"] ?? 0);
                }
                if (variable_global_exists("score_has_pickup")) {
                    global.score_has_pickup = bool(_seg_cache[$ "has_pickup"] ?? false);
                }
            }

            // Use the prebuilt canonical segment nav. Runtime timestamps are used only
            // to clip scoring windows, never to create measure identity.
            var _nav = (is_array(_seg_score_cache)
                && _si >= 0 && _si < array_length(_seg_score_cache)
                && is_struct(_seg_score_cache[_si]))
                ? (_seg_score_cache[_si][$ "measure_nav"] ?? {}) : {};
            if (!is_struct(_nav) || !is_array(_nav[$ "entries"] ?? []) || array_length(_nav[$ "entries"]) == 0) {
                var _bar_evts = _seg[$ "bar_events"] ?? [];
                if (!is_array(_bar_evts)) _bar_evts = [];
                _nav = gv_build_measure_nav_map(_bar_evts);
            }
            if (!is_struct(_nav) || !is_array(_nav[$ "entries"] ?? []) || array_length(_nav[$ "entries"]) == 0) continue;
            var _seg_start_ms = real(_seg[$ "start_ms"] ?? 0);
            var _seg_end_ms   = real(_seg[$ "end_ms"]   ?? 0);
            // Clamp the last entry's end_ms to the segment boundary (gv_build_measure_nav_map
            // may set it to gv_get_planned_end_ms() — the total set duration, not segment end).
            if (_seg_end_ms > 0 && is_array(variable_struct_exists(_nav, "entries") ? variable_struct_get(_nav, "entries") : []) && array_length(variable_struct_get(_nav, "entries")) > 0) {
                var nav_entries = variable_struct_get(_nav, "entries");
                nav_entries[array_length(nav_entries) - 1].end_ms = _seg_end_ms;
                variable_struct_set(_nav, "entries", nav_entries);
            }

            // Clip spans to this segment's time window.
            var _seg_planned = scoring_filter_spans_in_window(planned_spans_for_score, _seg_start_ms, _seg_end_ms);
            var _seg_player  = scoring_filter_spans_in_window(player_spans,  _seg_start_ms, _seg_end_ms);

            var _seg_measures = [];
            var nav_entries = variable_struct_exists(_nav, "entries") && is_array(variable_struct_get(_nav, "entries")) ? variable_struct_get(_nav, "entries") : [];
            var _seg_n = array_length(nav_entries);
            for (var _mi = 0; _mi < _seg_n; _mi++) {
                var e = nav_entries[_mi];
                if (!is_struct(e)) continue;
                if (!variable_struct_exists(e, "nav_idx")) e.nav_idx = _mi;
                if (floor(real(e.measure ?? -1)) < 1) continue;
                var scored = scoring_score_measure_ms_overlap(e, _seg_planned, _seg_player, _settings);
                if (real(variable_struct_exists(scored, "expected_active_ms") ? variable_struct_get(scored, "expected_active_ms") : 0) < 1) continue;
                array_push(_seg_measures, scored);
                array_push(measures_out, scored);
                total_ms           += real(variable_struct_exists(scored, "total_ms") ? variable_struct_get(scored, "total_ms") : 0);
                matching_ms        += real(variable_struct_exists(scored, "matching_ms") ? variable_struct_get(scored, "matching_ms") : 0);
                expected_active_ms += real(variable_struct_exists(scored, "expected_active_ms") ? variable_struct_get(scored, "expected_active_ms") : 0);
                player_active_ms   += real(variable_struct_exists(scored, "player_active_ms") ? variable_struct_get(scored, "player_active_ms") : 0);
            }

            // Compute per-segment overall score.
            var _seg_match_ms = 0; var _seg_exp_ms = 0; var _seg_tot_ms = 0; var _seg_play_ms = 0;
            for (var _smi = 0; _smi < array_length(_seg_measures); _smi++) {
                var _sm = _seg_measures[_smi];
                _seg_match_ms += real(_sm.matching_ms        ?? 0);
                _seg_exp_ms   += real(_sm.expected_active_ms ?? 0);
                _seg_tot_ms   += real(_sm.total_ms           ?? 0);
                _seg_play_ms  += real(_sm.player_active_ms   ?? 0);
            }
            var _seg_denom   = _count_rests ? _seg_tot_ms : max(1, _seg_exp_ms);
            var _seg_overall = (_seg_denom > 0) ? clamp((_seg_match_ms / _seg_denom) * 100, 0, 100) : 0;
            var _seg_raw = {
                total_ms: _seg_tot_ms, matching_ms: _seg_match_ms,
                mismatch_ms: max(0, _seg_denom - _seg_match_ms),
                expected_active_ms: _seg_exp_ms, player_active_ms: _seg_play_ms,
                match_ratio: (_seg_denom > 0) ? (_seg_match_ms / _seg_denom) : 0,
                target_shift_ms: _uncal_target_shift_ms,
                audio_output_offset_ms: _uncal_audio_ms,
                visual_alignment_offset_ms: _uncal_visual_ms,
                input_capture_offset_ms: _uncal_input_ms,
                emb_group_count: array_length(_emb_groups_for_score),
                emb_valid_interval_count: array_length(_emb_valid_intervals_for_score)
            };
            // Store per-segment score map keyed by judge_id.
            var _seg_map_by_key = scoring_measure_results_to_key_map(_seg_measures);
            var _seg_maps_by_key = {};
            _seg_maps_by_key[$ judge_id] = _seg_map_by_key;
            var _seg_results_by_judge = {};
            _seg_results_by_judge[$ judge_id] = _seg_measures;
            var _seg_overall_by_judge = {};
            _seg_overall_by_judge[$ judge_id] = _seg_overall;
            var _seg_raw_by_judge = {};
            _seg_raw_by_judge[$ judge_id] = _seg_raw;
            _score_by_seg[_si] = {
                score_measure_maps_by_key: _seg_maps_by_key,
                score_selected_judge: judge_id,
                measure_scores:       _seg_measures,
                measure_results_by_judge: _seg_results_by_judge,
                overall_by_judge: _seg_overall_by_judge,
                raw_by_judge: _seg_raw_by_judge,
                overall_score:        _seg_overall,
                raw:                  _seg_raw
            };
        }

        if (variable_global_exists("score_snippet_durations")) {
            global.score_snippet_durations = _saved_durations;
        }
        if (variable_global_exists("score_units_per_measure")) {
            global.score_units_per_measure = _saved_units_per_measure;
        }
        if (variable_global_exists("score_has_pickup")) {
            global.score_has_pickup = _saved_has_pickup;
        }

    } else {
        // --- Tune mode: score using current timeline measure entries ---
        var measure_entries = scoring_measure_entries_from_timeline();
        var scored_entry_count = array_length(measure_entries);
        for (var i = 0; i < scored_entry_count; i++) {
            var e = measure_entries[i];
            if (!is_struct(e)) continue;
            if (floor(real(e.measure ?? -1)) < 1) continue;
            var scored = scoring_score_measure_ms_overlap(e, planned_spans_for_score, player_spans, _settings);
            if (real(variable_struct_exists(scored, "expected_active_ms") ? variable_struct_get(scored, "expected_active_ms") : 0) < 1) continue;
            array_push(measures_out, scored);
            total_ms           += real(variable_struct_exists(scored, "total_ms") ? variable_struct_get(scored, "total_ms") : 0);
            matching_ms        += real(variable_struct_exists(scored, "matching_ms") ? variable_struct_get(scored, "matching_ms") : 0);
            expected_active_ms += real(variable_struct_exists(scored, "expected_active_ms") ? variable_struct_get(scored, "expected_active_ms") : 0);
            player_active_ms   += real(variable_struct_exists(scored, "player_active_ms") ? variable_struct_get(scored, "player_active_ms") : 0);
        }
    }

    var _overall_denom = _count_rests ? total_ms : max(1, expected_active_ms);
    var overall_score = (_overall_denom > 0) ? clamp((matching_ms / _overall_denom) * 100, 0, 100) : 0;
    var raw = {
        total_ms: total_ms,
        matching_ms: matching_ms,
        mismatch_ms: max(0, _overall_denom - matching_ms),
        expected_active_ms: expected_active_ms,
        player_active_ms: player_active_ms,
        match_ratio: (_overall_denom > 0) ? (matching_ms / _overall_denom) : 0,
        target_shift_ms: _uncal_target_shift_ms,
        audio_output_offset_ms: _uncal_audio_ms,
        visual_alignment_offset_ms: _uncal_visual_ms,
        input_capture_offset_ms: _uncal_input_ms,
        emb_group_count: array_length(_emb_groups_for_score),
        emb_valid_interval_count: array_length(_emb_valid_intervals_for_score)
    };

    var summary = {
        schema_version: 1,
        judge_id: judge_id,
        judge_name: judge_name,
        score_version: "v1",
        player_id: player_key,
        tune_id: tune_id,
        bpm: bpm,
        swing: swing,
        part_key: part_key,
        context_key: scoring_get_context_key(tune_id, player_key, bpm, swing, part_key),
        selected_judge_id: judge_id,
        overall_score: overall_score,
        measure_scores: measures_out,
        raw: raw,
        score_by_segment: _is_set ? _score_by_seg : []
    };

    scoring_apply_run_to_runtime(summary, bool(_apply_to_runtime));
    return summary;
}

/// @function scoring_on_beat_target_is_beat_start(_span)
/// @description Return true when a planned span starts on an intended beat boundary.
/// @param {struct} _span Planned span
/// @returns {bool}
function scoring_on_beat_target_is_beat_start(_span) {
    if (!is_struct(_span)) return false;
    if (!variable_struct_exists(_span, "beat_fraction")) return false;
    var bf = real(variable_struct_exists(_span, "beat_fraction") ? variable_struct_get(_span, "beat_fraction") : 0);
    return abs(bf) <= 0.0001;
}

/// @function scoring_on_beat_note_has_preceding_embellishment(_planned_spans, _note_index, _lookback_ms)
/// @description Return true when a non-emb note is immediately preceded by one or more embellishment spans.
/// @param {array} _planned_spans Planned spans sorted by start time
/// @param {real} _note_index Index of candidate note span
/// @param {real} _lookback_ms Max ms lookback for preceding embellishment scan
/// @returns {bool}
function scoring_on_beat_note_has_preceding_embellishment(_planned_spans, _note_index, _lookback_ms) {
    if (!is_array(_planned_spans)) return false;
    var n = array_length(_planned_spans);
    var idx = floor(real(_note_index));
    if (idx < 0 || idx >= n) return false;

    var note = _planned_spans[idx];
    if (!is_struct(note)) return false;
    if (bool(note.is_embellishment ?? false)) return false;

    var anchor_ms = real(note.start_ms ?? 0);
    var anchor_measure = floor(real(note.measure ?? -1));
    var lookback_ms = max(0, real(_lookback_ms));
    var found_emb = false;

    for (var j = idx - 1; j >= 0; j--) {
        var prev = _planned_spans[j];
        if (!is_struct(prev)) continue;

        var prev_start = real(prev.start_ms ?? 0);
        if ((anchor_ms - prev_start) > lookback_ms) break;

        var prev_measure = floor(real(prev.measure ?? -1));
        if (anchor_measure >= 1 && prev_measure >= 1 && prev_measure != anchor_measure) break;

        var prev_is_emb = bool(prev.is_embellishment ?? false);
        if (!prev_is_emb) break;
        found_emb = true;
    }

    return found_emb;
}

/// @function scoring_on_beat_collect_targets(_planned_spans, _kind, _settings)
/// @description Build expected beat targets from planned spans for note or gracenote judges.
/// @param {array} _planned_spans Planned spans
/// @param {string} _kind "note" or "grace"
/// @param {struct} _settings On-beat settings
/// @returns {array} Array of target structs
function scoring_on_beat_collect_targets(_planned_spans, _kind, _settings) {
    var targets = [];
    if (!is_array(_planned_spans)) return targets;

    var kind = string(_kind);
    var grace_anchor_lead_ms = real(variable_struct_exists(_settings, "grace_anchor_lead_ms") ? variable_struct_get(_settings, "grace_anchor_lead_ms") : 250);

    for (var i = 0; i < array_length(_planned_spans); i++) {
        var span = _planned_spans[i];
        if (!is_struct(span)) continue;
        if (!scoring_on_beat_target_is_beat_start(span)) continue;

        var is_emb = bool(span.is_embellishment ?? false);
        var anchor_ms = real(span.start_ms ?? 0);

        if (kind == "note") {
            if (is_emb) continue;
            if (scoring_on_beat_note_has_preceding_embellishment(_planned_spans, i, grace_anchor_lead_ms)) continue;
            array_push(targets, {
                measure: floor(real(span.measure ?? -1)),
                expected_ms: anchor_ms,
                lane_idx: floor(real(span.lane_idx ?? -1)),
                source_event_id: string(span.event_id ?? ""),
                source_kind: "note"
            });
            continue;
        }

        if (kind == "grace") {
            if (is_emb) continue;
            var best_idx = -1;
            var best_dist = 999999;
            var anchor_measure = floor(real(span.measure ?? -1));
            for (var gi = 0; gi < array_length(_planned_spans); gi++) {
                var g = _planned_spans[gi];
                if (!is_struct(g)) continue;
                if (!bool(g.is_embellishment ?? false)) continue;
                var g_measure = floor(real(g.measure ?? -1));
                if (anchor_measure >= 1 && g_measure >= 1 && g_measure != anchor_measure) continue;
                var g_start = real(g.start_ms ?? 0);
                if (g_start > anchor_ms) continue;
                var g_dist = anchor_ms - g_start;
                if (g_dist > grace_anchor_lead_ms) continue;
                if (g_dist < best_dist) {
                    best_dist = g_dist;
                    best_idx = gi;
                }
            }
            if (best_idx >= 0) {
                var grace_span = _planned_spans[best_idx];
                array_push(targets, {
                    measure: floor(real(span.measure ?? -1)),
                    expected_ms: anchor_ms,
                    lane_idx: floor(real(grace_span.lane_idx ?? -1)),
                    source_event_id: string(grace_span.event_id ?? ""),
                    source_kind: "grace"
                });
            }
        }
    }

    if (array_length(targets) > 1) {
        array_sort(targets, function(_a, _b) {
            return real(_a.expected_ms ?? 0) - real(_b.expected_ms ?? 0);
        });
    }
    return targets;
}

/// @function scoring_event_match_collect_player_onsets(_player_spans)
/// @description Build sorted player-onset rows consumed by the core event matcher.
/// @param {array} _player_spans Player span array
/// @returns {array} Sorted onset structs {player_index,start_ms,lane_idx,measure,source_event_id}
function scoring_event_match_collect_player_onsets(_player_spans) {
    var out = [];
    if (!is_array(_player_spans)) return out;

    for (var i = 0; i < array_length(_player_spans); i++) {
        var p = _player_spans[i];
        if (!is_struct(p)) continue;
        var start_ms = scoring_struct_require_real(p, "start_ms", "scoring_event_match_collect_player_onsets index " + string(i));
        var lane_idx = scoring_struct_get_int_default(p, "lane_idx", -1);
        var measure_num = scoring_struct_get_int_default(p, "measure", -1);
        var end_ms_p = scoring_struct_get_real_default(p, "end_ms", start_ms);
        var dur_ms_p = max(0, end_ms_p - start_ms);
        var grace_override = variable_global_exists("gracenote_override_ms") ? real(global.gracenote_override_ms) : 30;
        var inferred_role = (dur_ms_p > 0 && dur_ms_p <= grace_override * 2.25) ? "embellishment_unit" : "note";
        array_push(out, {
            player_index: i,
            start_ms: start_ms,
            end_ms: end_ms_p,
            dur_ms: dur_ms_p,
            lane_idx: lane_idx,
            measure: measure_num,
            inferred_role: inferred_role,
            source_event_id: "player_" + string(i)
        });
    }

    if (array_length(out) > 1) {
        array_sort(out, function(_a, _b) {
            return real(_a.start_ms ?? 0) - real(_b.start_ms ?? 0);
        });
    }
    return out;
}

/// @function scoring_event_match_target_neighborhood_ms(_target, _settings)
/// @description Compute a tempo-scaled candidate neighborhood around a target onset.
/// @param {struct} _target Target slot
/// @param {struct} _settings Normalized settings
/// @returns {real} Neighborhood radius in ms
function scoring_event_match_target_neighborhood_ms(_target, _settings) {
    var settings = scoring_event_match_normalize_settings(_settings);
    var bpm = scoring_struct_get_real_default(_target, "tempo_bpm", 0);
    if (bpm <= 0 && variable_global_exists("current_bpm")) bpm = real(global.current_bpm);
    if (bpm <= 0) bpm = 84;

    var beat_ms = 60000 / max(1, bpm);
    var beats = scoring_struct_get_real_default(settings, "event_match_neighborhood_beats", 0.35);
    var neighborhood_ms = beat_ms * beats;
    neighborhood_ms = max(neighborhood_ms, scoring_struct_get_real_default(settings, "event_match_min_neighborhood_ms", 45));
    neighborhood_ms = max(neighborhood_ms, scoring_struct_get_real_default(settings, "event_match_max_delta_ms", 140) * 0.5);
    return neighborhood_ms;
}

/// @function scoring_event_match_build_phrase_cluster_index(_planned_spans)
/// @description Build phrase-cluster metadata by grouping consecutive embellishment spans and the following target melody note.
/// @param {array} _planned_spans Planned span array
/// @returns {struct} {clusters, by_span_index}
function scoring_event_match_build_phrase_cluster_index(_planned_spans) {
    var out = {
        clusters: [],
        by_span_index: {}
    };
    if (!is_array(_planned_spans)) return out;

    var n = array_length(_planned_spans);
    var i = 0;
    var cluster_counter = 0;

    while (i < n) {
        var s = _planned_spans[i];
        if (!is_struct(s)) { i++; continue; }
        if (!scoring_struct_get_bool_default(s, "is_embellishment", false)) { i++; continue; }

        var emb_indices = [];
        var first_start_ms = scoring_struct_get_real_default(s, "start_ms", 0);
        var last_end_ms = scoring_struct_get_real_default(s, "end_ms", first_start_ms);

        var j = i;
        while (j < n) {
            var sj = _planned_spans[j];
            if (!is_struct(sj)) { j++; continue; }
            if (!scoring_struct_get_bool_default(sj, "is_embellishment", false)) break;
            array_push(emb_indices, j);
            var sj_end_ms = scoring_struct_get_real_default(sj, "end_ms", scoring_struct_get_real_default(sj, "start_ms", first_start_ms));
            if (sj_end_ms > last_end_ms) last_end_ms = sj_end_ms;
            j++;
        }

        var anchor_idx = -1;
        while (j < n) {
            var sn = _planned_spans[j];
            if (!is_struct(sn)) { j++; continue; }
            if (!scoring_struct_get_bool_default(sn, "is_embellishment", false)) {
                anchor_idx = j;
                break;
            }
            j++;
        }

        var cluster_idx = array_length(out.clusters);
        var cluster_id = "pc" + string(cluster_counter);
        cluster_counter += 1;

        var anchor_start_ms = last_end_ms;
        var anchor_end_ms = last_end_ms;
        var anchor_measure = -1;
        if (anchor_idx >= 0) {
            var anchor_span = _planned_spans[anchor_idx];
            anchor_start_ms = scoring_struct_get_real_default(anchor_span, "start_ms", last_end_ms);
            anchor_end_ms = scoring_struct_get_real_default(anchor_span, "end_ms", anchor_start_ms);
            anchor_measure = scoring_struct_get_int_default(anchor_span, "measure", -1);
        }

        array_push(out.clusters, {
            cluster_id: cluster_id,
            cluster_index: cluster_idx,
            emb_span_indices: emb_indices,
            anchor_span_index: anchor_idx,
            window_start_ms: first_start_ms,
            window_end_ms: max(last_end_ms, anchor_end_ms),
            anchor_ms: anchor_start_ms,
            target_measure: anchor_measure
        });

        for (var ei = 0; ei < array_length(emb_indices); ei++) {
            var emb_idx = emb_indices[ei];
            var emb_key = string(emb_idx);
            out.by_span_index[$ emb_key] = {
                cluster_id: cluster_id,
                cluster_index: cluster_idx,
                slot_role: "embellishment_unit",
                anchor_span_index: anchor_idx
            };
        }

        if (anchor_idx >= 0) {
            var anchor_key = string(anchor_idx);
            out.by_span_index[$ anchor_key] = {
                cluster_id: cluster_id,
                cluster_index: cluster_idx,
                slot_role: "target_melody_note",
                anchor_span_index: anchor_idx
            };
            i = anchor_idx + 1;
        } else {
            i = max(i + 1, j);
        }
    }

    return out;
}

/// @function scoring_event_match_compile_slots(_planned_spans, _settings)
/// @description Compile canonical matcher slots (notes + phrase-cluster embellishment units) from planned spans.
/// @param {array} _planned_spans Planned span array
/// @param {struct} _settings Event matcher settings
/// @returns {struct} {targets, phrase_clusters}
function scoring_event_match_compile_slots(_planned_spans, _settings) {
    var out = {
        targets: [],
        phrase_clusters: []
    };
    if (!is_array(_planned_spans)) return out;

    var settings = scoring_event_match_normalize_settings(_settings);
    var include_notes = scoring_struct_get_bool_default(settings, "event_match_include_notes", true);
    var include_emb_clusters = scoring_struct_get_bool_default(settings, "event_match_include_emb_clusters", true);
    var requires_beat_start = scoring_struct_get_bool_default(settings, "event_match_note_requires_beat_start", false);
    var skip_grace_led = scoring_struct_get_bool_default(settings, "event_match_skip_grace_led_notes", false);
    var grace_anchor_lead_ms = scoring_struct_get_real_default(settings, "grace_anchor_lead_ms", 250);

    var cluster_index = scoring_event_match_build_phrase_cluster_index(_planned_spans);
    if (is_struct(cluster_index) && variable_struct_exists(cluster_index, "clusters") && is_array(variable_struct_get(cluster_index, "clusters"))) {
        out.phrase_clusters = variable_struct_get(cluster_index, "clusters");
    }

    for (var i = 0; i < array_length(_planned_spans); i++) {
        var span = _planned_spans[i];
        if (!is_struct(span)) continue;

        var is_emb = scoring_struct_get_bool_default(span, "is_embellishment", false);
        if (is_emb && !include_emb_clusters) continue;
        if (!is_emb && !include_notes) continue;

        if (!is_emb && requires_beat_start && !scoring_on_beat_target_is_beat_start(span)) continue;
        if (!is_emb && skip_grace_led && scoring_on_beat_note_has_preceding_embellishment(_planned_spans, i, grace_anchor_lead_ms)) continue;

        var i_key = string(i);
        var cluster_map = (is_struct(cluster_index) && variable_struct_exists(cluster_index, "by_span_index") && is_struct(variable_struct_get(cluster_index, "by_span_index")))
            ? variable_struct_get(cluster_index, "by_span_index")
            : {};
        var cluster_meta = variable_struct_exists(cluster_map, i_key) ? cluster_map[$ i_key] : undefined;
        var phrase_cluster_id = "";
        var phrase_cluster_index = -1;
        var slot_role = is_emb ? "embellishment_unit" : "standalone_note";
        if (is_struct(cluster_meta)) {
            phrase_cluster_id = scoring_struct_get_string_default(cluster_meta, "cluster_id", "");
            phrase_cluster_index = scoring_struct_get_int_default(cluster_meta, "cluster_index", -1);
            slot_role = scoring_struct_get_string_default(cluster_meta, "slot_role", slot_role);
        }

        var source_kind = is_emb ? "embellishment_unit" : "note";
        var source_global_span_index = scoring_struct_get_int_default(span, "global_span_index", i);
        array_push(out.targets, {
            measure: scoring_struct_get_int_default(span, "measure", -1),
            expected_ms: scoring_struct_require_real(span, "start_ms", "scoring_event_match_compile_slots slot index " + string(i)),
            tempo_bpm: scoring_struct_get_real_default(span, "tempo", 0),
            lane_idx: scoring_struct_get_int_default(span, "lane_idx", -1),
            source_event_id: scoring_struct_get_string_default(span, "event_id", ""),
            source_kind: source_kind,
            cluster_index: phrase_cluster_index,
            phrase_cluster_id: phrase_cluster_id,
            gesture_id: phrase_cluster_id,
            gesture_role: slot_role,
            slot_role: slot_role,
            source_span_index: i,
            source_global_span_index: source_global_span_index
        });
    }

    if (array_length(out.targets) > 1) {
        array_sort(out.targets, function(_a, _b) {
            var dt = real(_a.expected_ms ?? 0) - real(_b.expected_ms ?? 0);
            if (abs(dt) > 0.0001) return dt;
            return floor(real(_a.source_global_span_index ?? floor(real(_a.source_span_index ?? -1))))
                - floor(real(_b.source_global_span_index ?? floor(real(_b.source_span_index ?? -1))));
        });
    }

    return out;
}

/// @function scoring_event_match_collect_targets(_planned_spans, _settings)
/// @description Compatibility wrapper returning canonical matcher slots compiled by scoring_event_match_compile_slots.
/// @param {array} _planned_spans Planned span array
/// @param {struct} _settings Event matcher settings
/// @returns {array} Sorted target structs {measure,expected_ms,lane_idx,source_event_id,source_kind,cluster_index}
function scoring_event_match_collect_targets(_planned_spans, _settings) {
    var compiled = scoring_event_match_compile_slots(_planned_spans, _settings);
    if (!is_struct(compiled) || !variable_struct_exists(compiled, "targets") || !is_array(variable_struct_get(compiled, "targets"))) return [];
    return variable_struct_get(compiled, "targets");
}

/// @function scoring_event_match_classify_pair(_target, _player, _settings)
/// @description Classify a target-player candidate pair for plausibility and envelope tagging.
/// @param {struct} _target Target struct
/// @param {struct} _player Player onset struct
/// @param {struct} _settings Matcher settings
/// @returns {struct} Pair classification {pitch_plausible,duration_plausible,is_noise,pitch_delta,envelope_class}
function scoring_event_match_classify_pair(_target, _player, _settings) {
    var settings = scoring_event_match_normalize_settings(_settings);
    var t_lane_val = floor(real(variable_struct_exists(_target, "lane_idx") ? variable_struct_get(_target, "lane_idx") : -1));
    var p_lane_val = floor(real(variable_struct_exists(_player, "lane_idx") ? variable_struct_get(_player, "lane_idx") : -1));
    var p_dur_ms_val = max(0, real(variable_struct_exists(_player, "dur_ms") ? variable_struct_get(_player, "dur_ms") : 0));
    var noise_floor = max(1, real(variable_struct_exists(settings, "event_match_noise_floor_ms") ? variable_struct_get(settings, "event_match_noise_floor_ms") : 25));
    var grace_override = variable_global_exists("gracenote_override_ms") ? real(global.gracenote_override_ms) : 30;
    var source_kind = string(variable_struct_exists(_target, "source_kind") ? variable_struct_get(_target, "source_kind") : "note");
    var is_embellishment_unit = (source_kind == "embellishment_unit" || source_kind == "emb_cluster");

    var pitch_delta_val = (t_lane_val >= 0 && p_lane_val >= 0) ? abs(p_lane_val - t_lane_val) : 0;
    var pitch_plausible_val = (t_lane_val < 0 || p_lane_val < 0 || pitch_delta_val == 0);

    var is_noise_val = (p_dur_ms_val > 0 && p_dur_ms_val < noise_floor);
    var emb_dur_cap = max(noise_floor, grace_override * 3);
    var duration_plausible_val = !is_noise_val && (!is_embellishment_unit || p_dur_ms_val <= emb_dur_cap);

    var envelope_class_val = "sustain";
    if (is_noise_val) {
        envelope_class_val = "noise";
    } else if (is_embellishment_unit) {
        envelope_class_val = (p_dur_ms_val <= grace_override * 1.6) ? "embellishment_compact" : "embellishment_stretched";
    } else {
        envelope_class_val = (p_dur_ms_val <= grace_override * 2) ? "attack" : "sustain";
    }

    return {
        pitch_plausible: pitch_plausible_val,
        duration_plausible: duration_plausible_val,
        is_noise: is_noise_val,
        pitch_delta: pitch_delta_val,
        envelope_class: envelope_class_val
    };
}

/// @function scoring_event_match_pair_cost(_target, _player, _settings, _interval_owner_idx, _target_index)
/// @description Compute alignment cost for one target-player pair used by dynamic-programming matcher.
/// @param {struct} _target Target struct
/// @param {struct} _player Player onset struct
/// @param {struct} _settings Matcher settings
/// @param {real} _interval_owner_idx Interval owner index for player onset or -1
/// @param {real} _target_index Candidate target index
/// @returns {real} Pair cost (large number = disallowed pair)
function scoring_event_match_pair_cost(_target, _player, _settings, _interval_owner_idx, _target_index) {
    if (!is_struct(_target) || !is_struct(_player)) return 1000000000;

    var settings = scoring_event_match_normalize_settings(_settings);
    var max_delta_ms = variable_struct_exists(settings, "event_match_max_delta_ms") ? variable_struct_get(settings, "event_match_max_delta_ms") : 0;
    var lane_penalty = variable_struct_exists(settings, "event_match_lane_mismatch_penalty") ? variable_struct_get(settings, "event_match_lane_mismatch_penalty") : 0;
    var prior_penalty = variable_struct_exists(settings, "event_match_interval_prior_penalty") ? variable_struct_get(settings, "event_match_interval_prior_penalty") : 0;

    var t_ms = scoring_struct_get_real_default(_target, "expected_ms", 0);
    var p_ms = scoring_struct_get_real_default(_player, "start_ms", 0);
    var abs_delta = abs(p_ms - t_ms);
    var target_role = scoring_struct_get_string_default(_target, "source_kind", "note");
    var player_role = scoring_struct_get_string_default(_player, "inferred_role", "note");
    
    // Role-first feasibility gate: grace/embellishment cannot match melody notes
    var target_is_melody = (target_role == "note");
    var player_is_grace = (player_role == "embellishment_unit");
    if (target_is_melody && player_is_grace) {
        return 1000000000;  // Reject completely
    }
    
    var neighborhood_ms = scoring_event_match_target_neighborhood_ms(_target, settings);
    // Apply grace neighborhood multiplier for embellishment targets
    if (target_role == "embellishment_unit" || target_role == "emb_cluster") {
        neighborhood_ms *= variable_struct_exists(settings, "event_match_grace_neighborhood_multiplier") ? variable_struct_get(settings, "event_match_grace_neighborhood_multiplier") : 1;
    }
    if (abs_delta > neighborhood_ms) return 1000000000;

    var cost = abs_delta;
    // Apply grace early tolerance: reduce timing cost for grace notes played early
    if (player_is_grace && p_ms < t_ms) {
        cost = abs_delta * (variable_struct_exists(settings, "event_match_grace_timing_cost_multiplier") ? variable_struct_get(settings, "event_match_grace_timing_cost_multiplier") : 1);
    }
    var t_lane = scoring_struct_get_int_default(_target, "lane_idx", -1);
    var p_lane = scoring_struct_get_int_default(_player, "lane_idx", -1);
    if (t_lane >= 0 && p_lane >= 0 && t_lane != p_lane) {
        cost += lane_penalty;
    }

    var owner_idx = floor(real(_interval_owner_idx));
    if (owner_idx >= 0 && owner_idx != floor(real(_target_index))) {
        cost += prior_penalty;
    }

    // Role mismatch penalty (increased to 250 default)
    if (target_role != player_role) {
        var role_penalty = variable_struct_exists(settings, "event_match_role_mismatch_penalty") ? variable_struct_get(settings, "event_match_role_mismatch_penalty") : 0;
        // Melody protection: embellishments trying to match melody get 3× penalty
        if (target_is_melody && player_is_grace) {
            role_penalty *= variable_struct_exists(settings, "event_match_melody_protection_multiplier") ? variable_struct_get(settings, "event_match_melody_protection_multiplier") : 1;
        }
        cost += role_penalty;
    }

    var pair_eval = scoring_event_match_classify_pair(_target, _player, settings);
    if (is_struct(pair_eval)) {
        if (!bool(variable_struct_exists(pair_eval, "pitch_plausible") ? variable_struct_get(pair_eval, "pitch_plausible") : true)) {
            cost += variable_struct_exists(settings, "event_match_pitch_implausible_penalty") ? variable_struct_get(settings, "event_match_pitch_implausible_penalty") : 0;
        }
        if (!bool(variable_struct_exists(pair_eval, "duration_plausible") ? variable_struct_get(pair_eval, "duration_plausible") : true)) {
            cost += variable_struct_exists(settings, "event_match_duration_implausible_penalty") ? variable_struct_get(settings, "event_match_duration_implausible_penalty") : 0;
        }
        if (bool(variable_struct_exists(pair_eval, "is_noise") ? variable_struct_get(pair_eval, "is_noise") : false)) {
            cost += variable_struct_exists(settings, "event_match_noise_pair_penalty") ? variable_struct_get(settings, "event_match_noise_pair_penalty") : 0;
        }
    }

    // Grace-order penalty: if target is a target melody note and player onset falls in the
    // pre-target grace window, add a configurable penalty to favour embellishment assignment.
    var grace_order_penalty = scoring_struct_get_real_default(settings, "event_match_grace_order_penalty", 0);
    if (grace_order_penalty > 0) {
        var t_role = string(variable_struct_exists(_target, "gesture_role") ? variable_struct_get(_target, "gesture_role") : "standalone");
        var grace_anchor_lead_ms = scoring_struct_get_real_default(settings, "grace_anchor_lead_ms", 250);
        if ((t_role == "target_melody_note" || t_role == "anchor") && p_ms < (t_ms - grace_anchor_lead_ms * 0.25)) {
            cost += grace_order_penalty;
        }
    }

    return cost;
}

/// @function scoring_event_match_build_assignment(_target, _player, _settings, _target_index, _player_match_index, _pair_cost, _delta_ms)
/// @description Build a normalized assignment row used by both anchor reservation and DP matching.
/// @param {struct} _target Target struct
/// @param {struct} _player Player onset struct
/// @param {struct} _settings Matcher settings
/// @param {real} _target_index Global target index
/// @param {real} _player_match_index Global player-match index
/// @param {real} _pair_cost Pair cost
/// @param {real} _delta_ms Player minus target delta ms
/// @returns {struct} Assignment row
function scoring_event_match_build_assignment(_target, _player, _settings, _target_index, _player_match_index, _pair_cost, _delta_ms) {
    var settings = scoring_event_match_normalize_settings(_settings);
    var target = is_struct(_target) ? _target : {};
    var player = is_struct(_player) ? _player : {};
    var delta_ms = real(_delta_ms);
    var abs_delta_ms = abs(delta_ms);
    var pair_cost_val = real(_pair_cost);
    var t_lane_val = scoring_struct_get_int_default(target, "lane_idx", -1);
    var p_lane_val = scoring_struct_get_int_default(player, "lane_idx", -1);
    var p_dur_ms_val = scoring_struct_get_real_default(player, "dur_ms", 0);
    var src_kind_val = scoring_struct_get_string_default(target, "source_kind", "note");
    var target_source_span_index_val = scoring_struct_get_int_default(target, "source_span_index", -1);
    var target_source_global_span_index_val = scoring_struct_get_int_default(target, "source_global_span_index", target_source_span_index_val);
    var pair_eval = scoring_event_match_classify_pair(target, player, settings);
    var pitch_plausible_val = bool(is_struct(pair_eval) ? scoring_struct_get_bool_default(pair_eval, "pitch_plausible", true) : true);
    var is_noise_val = bool(is_struct(pair_eval) ? scoring_struct_get_bool_default(pair_eval, "is_noise", false) : false);
    var duration_plausible_val = bool(is_struct(pair_eval) ? scoring_struct_get_bool_default(pair_eval, "duration_plausible", true) : true);
    var envelope_class_val = string(is_struct(pair_eval) ? scoring_struct_get_string_default(pair_eval, "envelope_class", "unknown") : "unknown");
    var confidence_val = max(0, 1 - (pair_cost_val / max(1, scoring_struct_get_real_default(settings, "event_match_skip_target_penalty", 120))));
    var pitch_delta_val = floor(real(is_struct(pair_eval) ? scoring_struct_get_real_default(pair_eval, "pitch_delta", 0) : 0));

    return {
        target_index: floor(real(_target_index)),
        player_match_index: floor(real(_player_match_index)),
        player_span_index: scoring_struct_get_int_default(player, "player_index", -1),
        target_event_id: scoring_struct_get_string_default(target, "source_event_id", ""),
        target_source_span_index: target_source_span_index_val,
        target_source_global_span_index: target_source_global_span_index_val,
        source_kind: src_kind_val,
        measure: scoring_struct_get_int_default(target, "measure", -1),
        target_expected_ms: scoring_struct_get_real_default(target, "expected_ms", 0),
        target_lane_idx: t_lane_val,
        delta_ms: delta_ms,
        abs_delta_ms: abs_delta_ms,
        pair_cost: pair_cost_val,
        player_onset_ms: scoring_struct_get_real_default(player, "start_ms", 0),
        player_dur_ms: p_dur_ms_val,
        player_lane_idx: p_lane_val,
        confidence: confidence_val,
        pitch_plausible: pitch_plausible_val,
        duration_plausible: duration_plausible_val,
        is_noise: is_noise_val,
        is_unassigned: false,
        assignment_margin: 0,
        window_drift_ms: delta_ms,
        pitch_delta: pitch_delta_val,
        envelope_class: envelope_class_val
    };
}

/// @function scoring_event_match_collect_measure_keys(_targets)
/// @description Collect sorted unique measure keys present in compiled matcher targets.
/// @param {array} _targets Target rows
/// @returns {array} Sorted unique measure numbers
function scoring_event_match_collect_measure_keys(_targets) {
    var out = [];
    var seen = {};
    if (!is_array(_targets)) return out;

    for (var i = 0; i < array_length(_targets); i++) {
        var target = _targets[i];
        if (!is_struct(target)) continue;
        var measure_num = scoring_struct_get_int_default(target, "measure", -1);
        var mkey = string(measure_num);
        if (variable_struct_exists(seen, mkey)) continue;
        seen[$ mkey] = true;
        array_push(out, measure_num);
    }

    if (array_length(out) > 1) {
        array_sort(out, function(_a, _b) {
            return floor(real(_a)) - floor(real(_b));
        });
    }
    return out;
}

/// @function scoring_event_match_find_anchor_candidate(_target, _players, _candidate_player_indices, _player_claimed, _settings)
/// @description Choose the best unclaimed player onset for a note target, strongly preferring exact-lane anchors.
/// @param {struct} _target Target row
/// @param {array} _players Player rows
/// @param {array} _candidate_player_indices Candidate global player indices
/// @param {array} _player_claimed Claimed-player bool array
/// @param {struct} _settings Matcher settings
/// @returns {struct|undefined} Candidate struct {player_index,pair_cost,delta_ms}
function scoring_event_match_find_anchor_candidate(_target, _players, _candidate_player_indices, _player_claimed, _settings) {
    if (!is_struct(_target) || !is_array(_players) || !is_array(_candidate_player_indices)) return undefined;

    var settings = scoring_event_match_normalize_settings(_settings);
    var target_lane = scoring_struct_get_int_default(_target, "lane_idx", -1);
    var exact_candidates = [];
    var fallback_candidates = [];

    for (var i = 0; i < array_length(_candidate_player_indices); i++) {
        var player_index = floor(real(_candidate_player_indices[i]));
        if (player_index < 0 || player_index >= array_length(_players)) continue;
        if (is_array(_player_claimed) && bool(_player_claimed[player_index])) continue;

        var player = _players[player_index];
        if (!is_struct(player)) continue;

        var pair_eval = scoring_event_match_classify_pair(_target, player, settings);
        if (is_struct(pair_eval) && scoring_struct_get_bool_default(pair_eval, "is_noise", false)) continue;

        var pair_cost = scoring_event_match_pair_cost(_target, player, settings, -1, -1);
        if (pair_cost >= 1000000000) continue;

        var player_lane = scoring_struct_get_int_default(player, "lane_idx", -1);
        var lane_exact = (target_lane < 0 || player_lane < 0 || player_lane == target_lane);
        var delta_ms = scoring_struct_get_real_default(player, "start_ms", 0) - scoring_struct_get_real_default(_target, "expected_ms", 0);
        var anchor_cost = pair_cost;
        if (lane_exact) {
            anchor_cost = max(0, anchor_cost - scoring_struct_get_real_default(settings, "event_match_anchor_lane_bonus", 35));
            array_push(exact_candidates, { player_index: player_index, pair_cost: anchor_cost, delta_ms: delta_ms });
        } else {
            anchor_cost += scoring_struct_get_real_default(settings, "event_match_anchor_mismatch_penalty", 120);
            array_push(fallback_candidates, { player_index: player_index, pair_cost: anchor_cost, delta_ms: delta_ms });
        }
    }

    var source = array_length(exact_candidates) > 0 ? exact_candidates : fallback_candidates;
    if (array_length(source) <= 0) return undefined;

    array_sort(source, function(_a, _b) {
        var cost_delta = real(_a.pair_cost ?? 0) - real(_b.pair_cost ?? 0);
        if (abs(cost_delta) > 0.0001) return cost_delta;
        return abs(real(_a.delta_ms ?? 0)) - abs(real(_b.delta_ms ?? 0));
    });
    return source[0];
}

/// @function scoring_event_match_reclassify_grace_onsets(_targets, _players, _settings)
/// @description Reclassify player onsets from "note" to "embellishment_unit" if they sit within grace_anchor_lead_ms
/// before a planned grace target in the same lane. This uses certain information (planned grace targets from ABC)
/// to resolve uncertain information (player role inference from MIDI duration).
/// @param {array} _targets Sorted target structs with source_kind ("note" or "embellishment_unit")
/// @param {array} _players Sorted player onsets to potentially reclassify (mutated in-place)
/// @param {struct} _settings Matcher settings
/// @reads grace_anchor_lead_ms
/// @writes inferred_role on player onsets
/// @callers scoring_event_match_assign_targets
function scoring_event_match_reclassify_grace_onsets(_targets, _players, _settings) {
    if (!is_array(_targets) || !is_array(_players)) return;
    if (array_length(_targets) == 0 || array_length(_players) == 0) return;

    var settings = scoring_event_match_normalize_settings(_settings);
    var grace_lead_ms = scoring_struct_get_real_default(settings, "grace_anchor_lead_ms", 250);
    if (grace_lead_ms <= 0) return;

    var players_n = array_length(_players);
    var targets_n = array_length(_targets);

    for (var player_i = 0; player_i < players_n; player_i += 1) {
        var p = _players[player_i];
        if (!is_struct(p)) continue;
        if (string(p.inferred_role ?? "note") != "note") continue;

        var p_onset_ms = real(p.start_ms ?? 0);
        var p_lane = floor(real(p.lane_idx ?? 0));

        for (var ti = 0; ti < targets_n; ti += 1) {
            var t = _targets[ti];
            if (!is_struct(t)) continue;
            if (string(t.source_kind ?? "note") != "embellishment_unit") continue;
            if (floor(real(t.lane_idx ?? 0)) != p_lane) continue;

            var lead_distance = real(t.expected_ms ?? 0) - p_onset_ms;
            if (lead_distance > 0 && lead_distance <= grace_lead_ms) {
                p.inferred_role = "embellishment_unit";
                break;
            }
        }
    }
}

/// @function scoring_event_match_assign_targets_dp(_targets, _players, _settings)
/// @description Internal monotonic DP assignment over already-normalized target and player rows.
/// @param {array} _targets Sorted target structs
/// @param {array} _players Sorted player rows
/// @param {struct} _settings Matcher settings
/// @returns {struct} Match result over the provided local rows
function scoring_event_match_assign_targets_dp(_targets, _players, _settings) {
    var targets = is_array(_targets) ? _targets : [];
    var players = is_array(_players) ? _players : [];
    var settings = scoring_event_match_normalize_settings(_settings);

    var n_targets = array_length(targets);
    var n_players = array_length(players);
    var cols = n_players + 1;

    var skip_target_penalty = scoring_struct_get_real_default(settings, "event_match_skip_target_penalty", 120);
    var skip_player_penalty = scoring_struct_get_real_default(settings, "event_match_skip_player_penalty", 80);
    var lead_in_ms = scoring_struct_get_real_default(settings, "event_match_lead_in_ms", 80);
    var tail_out_ms = scoring_struct_get_real_default(settings, "event_match_tail_out_ms", 120);

    var intervals = scoring_on_beat_build_intervals(targets, lead_in_ms, tail_out_ms);
    var owner_by_player = array_create(n_players, -1);
    for (var pidx = 0; pidx < n_players; pidx++) {
        owner_by_player[pidx] = scoring_on_beat_find_interval_index(intervals, scoring_struct_get_real_default(players[pidx], "start_ms", 0));
    }

    var total_cells = (n_targets + 1) * cols;
    var dp = array_create(total_cells, 1000000000);
    var prev = array_create(total_cells, undefined);

    dp[0] = 0;

    for (var i0 = 1; i0 <= n_targets; i0++) {
        var idx_i0 = i0 * cols;
        var idx_im1 = (i0 - 1) * cols;
        dp[idx_i0] = dp[idx_im1] + skip_target_penalty;
        prev[idx_i0] = { i: i0 - 1, j: 0, op: "skip_target" };
    }
    for (var j0 = 1; j0 <= n_players; j0++) {
        dp[j0] = dp[j0 - 1] + skip_player_penalty;
        prev[j0] = { i: 0, j: j0 - 1, op: "skip_player" };
    }

    for (var i = 1; i <= n_targets; i++) {
        var t = targets[i - 1];
        for (var j = 1; j <= n_players; j++) {
            var index = i * cols + j;
            var best_cost = 1000000000;
            var best_prev = undefined;

            var c_skip_t = dp[(i - 1) * cols + j] + skip_target_penalty;
            if (c_skip_t < best_cost) {
                best_cost = c_skip_t;
                best_prev = { i: i - 1, j: j, op: "skip_target" };
            }

            var c_skip_p = dp[i * cols + (j - 1)] + skip_player_penalty;
            if (c_skip_p < best_cost) {
                best_cost = c_skip_p;
                best_prev = { i: i, j: j - 1, op: "skip_player" };
            }

            var p = players[j - 1];
            var pair_cost = scoring_event_match_pair_cost(t, p, settings, owner_by_player[j - 1], i - 1);
            if (pair_cost < 1000000000) {
                var c_match = dp[(i - 1) * cols + (j - 1)] + pair_cost;
                if (c_match < best_cost) {
                    best_cost = c_match;
                    best_prev = {
                        i: i - 1,
                        j: j - 1,
                        op: "match",
                        pair_cost: pair_cost,
                        delta_ms: scoring_struct_get_real_default(p, "start_ms", 0) - scoring_struct_get_real_default(t, "expected_ms", 0)
                    };
                }
            }

            dp[index] = best_cost;
            prev[index] = best_prev;
        }
    }

    var assignments_rev = [];
    var unassigned_targets_rev = [];
    var unassigned_players_rev = [];
    var bi = n_targets;
    var bj = n_players;

    while (bi > 0 || bj > 0) {
        var bidx = bi * cols + bj;
        var step = prev[bidx];
        if (!is_struct(step)) break;

        var op = scoring_struct_get_string_default(step, "op", "");
        if (op == "match") {
            var t_idx = bi - 1;
            var p_idx = bj - 1;
            var target = targets[t_idx];
            var player = players[p_idx];
            array_push(assignments_rev, scoring_event_match_build_assignment(
                target,
                player,
                settings,
                t_idx,
                p_idx,
                scoring_struct_get_real_default(step, "pair_cost", 0),
                scoring_struct_get_real_default(step, "delta_ms", 0)
            ));
        } else if (op == "skip_target") {
            array_push(unassigned_targets_rev, bi - 1);
        } else if (op == "skip_player") {
            array_push(unassigned_players_rev, bj - 1);
        }

        bi = floor(real(step.i ?? 0));
        bj = floor(real(step.j ?? 0));
    }

    var assignments = [];
    for (var ar = array_length(assignments_rev) - 1; ar >= 0; ar--) array_push(assignments, assignments_rev[ar]);
    var unassigned_targets = [];
    for (var ur = array_length(unassigned_targets_rev) - 1; ur >= 0; ur--) array_push(unassigned_targets, unassigned_targets_rev[ur]);
    var unassigned_players = [];
    for (var pr = array_length(unassigned_players_rev) - 1; pr >= 0; pr--) array_push(unassigned_players, unassigned_players_rev[pr]);

    return {
        targets: targets,
        players: players,
        intervals: intervals,
        assignments: assignments,
        unassigned_targets: unassigned_targets,
        unassigned_players: unassigned_players,
        total_cost: dp[n_targets * cols + n_players],
        target_count: n_targets,
        player_count: n_players,
        matched_count: array_length(assignments)
    };
}

/// @function scoring_event_match_assign_targets(_targets, _player_spans, _settings)
/// @description Assign player onsets to targets using a measure-windowed, target-first matcher with local DP fallback.
/// @param {array} _targets Sorted target structs
/// @param {array} _player_spans Raw player span array
/// @param {struct} _settings Matcher settings
/// @returns {struct} Match result {targets,players,assignments,unassigned_targets,unassigned_players,total_cost,...}
function scoring_event_match_assign_targets(_targets, _player_spans, _settings) {
    var targets = is_array(_targets) ? _targets : [];
    var players = scoring_event_match_collect_player_onsets(_player_spans);
    var settings = scoring_event_match_normalize_settings(_settings);
    
    // Preprocess: reclassify player onsets from "note" to "embellishment_unit" if they're positioned
    // within grace_anchor_lead_ms before planned grace targets. This uses the certain information
    // (planned grace targets from ABC) to resolve the uncertain player role inference.
    scoring_event_match_reclassify_grace_onsets(targets, players, settings);
    
    // Full-problem monotonic DP is the authoritative matcher.
    // This avoids anchor pre-commit artifacts and keeps the global objective intact.
    return scoring_event_match_assign_targets_dp(targets, players, settings);
}

/// @function scoring_build_event_match_summary(_export_info, _judge_id, _apply_to_runtime)
/// @description Legacy compatibility wrapper for retired event-match judge; returns overlap summary.
/// @param {struct|undefined} [_export_info] Optional export info context
/// @param {string} [_judge_id] Judge id (default "event_match_core")
/// @param {bool} [_apply_to_runtime] True to promote score to runtime maps
/// @returns {struct} Judge summary struct
function scoring_build_event_match_summary(_export_info = undefined, _judge_id = "event_match_core", _apply_to_runtime = true) {
    // Batch D archive path: non-overlap judges are retired from production.
    return scoring_build_ms_overlap_summary(_export_info, "ms_overlap", undefined, _apply_to_runtime);

    var tune_id = "";
    var bpm = variable_global_exists("current_bpm") ? real(global.current_bpm) : 0;
    var swing = variable_global_exists("swing_mult") ? string(global.swing_mult) : "";
    if (is_struct(_export_info)) {
        if (variable_struct_exists(_export_info, "tune_id")) tune_id = string(variable_struct_get(_export_info, "tune_id"));
        if (variable_struct_exists(_export_info, "bpm")) bpm = real(variable_struct_get(_export_info, "bpm"));
        if (variable_struct_exists(_export_info, "swing")) swing = string(variable_struct_get(_export_info, "swing"));
    }

    var player_key = scoring_get_player_id();
    var part_key = scoring_get_selected_part_key();
    var selected_tune_channel = scoring_get_selected_tune_channel();

    var planned_spans = [];
    var player_spans = [];
    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
        if (variable_struct_exists(global.timeline_state, "planned_spans") && is_array(global.timeline_state.planned_spans)) {
            planned_spans = global.timeline_state.planned_spans;
        }
        if (variable_struct_exists(global.timeline_state, "review_full_trace") && is_array(global.timeline_state.review_full_trace)
            && array_length(global.timeline_state.review_full_trace) > 0) {
            player_spans = global.timeline_state.review_full_trace;
        } else if (variable_struct_exists(global.timeline_state, "player_in") && is_array(global.timeline_state.player_in)) {
            player_spans = global.timeline_state.player_in;
        }
    }

    if (selected_tune_channel >= 0 && is_array(planned_spans)) {
        var filtered_planned = [];
        for (var pidx = 0; pidx < array_length(planned_spans); pidx++) {
            var pspan = planned_spans[pidx];
            if (!is_struct(pspan)) continue;
            var pchan = floor(real(pspan.channel ?? -1));
            if (pchan != selected_tune_channel) continue;
            pspan.global_span_index = pidx;
            array_push(filtered_planned, pspan);
        }
        planned_spans = filtered_planned;
    } else if (is_array(planned_spans)) {
        for (var pidx2 = 0; pidx2 < array_length(planned_spans); pidx2++) {
            var pspan2 = planned_spans[pidx2];
            if (!is_struct(pspan2)) continue;
            if (!variable_struct_exists(pspan2, "global_span_index")) {
                pspan2.global_span_index = pidx2;
            }
        }
    }

    var settings = scoring_event_match_normalize_settings(scoring_judge_get_effective_settings(_judge_id));

    var compiled = scoring_event_match_compile_slots(planned_spans, settings);
    var targets = [];
    var phrase_clusters = [];
    if (is_struct(compiled)) {
        targets = is_array(scoring_struct_get_or_default(compiled, "targets", [])) ? scoring_struct_get_or_default(compiled, "targets", []) : [];
        phrase_clusters = is_array(scoring_struct_get_or_default(compiled, "phrase_clusters", [])) ? scoring_struct_get_or_default(compiled, "phrase_clusters", []) : [];
    }
    var match_result = scoring_event_match_assign_targets(targets, player_spans, settings);
    var assignments = [];
    if (is_struct(match_result)) {
        assignments = is_array(scoring_struct_get_or_default(match_result, "assignments", [])) ? scoring_struct_get_or_default(match_result, "assignments", []) : [];
    }

    var by_target_index = {};
    var by_target_event = {};
    var by_player_span = {};
    for (var ai = 0; ai < array_length(assignments); ai++) {
        var a = assignments[ai];
        if (!is_struct(a)) continue;
        var t_idx_key = string(floor(real(a.target_index ?? -1)));
        by_target_index[$ t_idx_key] = a;
        var teid = string(a.target_event_id ?? "");
        if (teid != "") by_target_event[$ teid] = a;
        var p_span_key = string(floor(real(a.player_span_index ?? -1)));
        by_player_span[$ p_span_key] = a;
    }

    var max_delta = scoring_struct_get_real_default(settings, "event_match_max_delta_ms", 80);
    var measure_scores_accum = {};
    var total_targets = 0;
    var matched_targets = 0;
    var sum_score = 0;
    var sum_abs_delta = 0;
    var sum_signed_delta = 0;

    for (var ti = 0; ti < array_length(targets); ti++) {
        var t = targets[ti];
        if (!is_struct(t)) continue;

        var t_key = string(ti);
        var assn = variable_struct_exists(by_target_index, t_key) ? by_target_index[$ t_key] : undefined;
        var target_score = 0;
        var was_match = false;
        var delta = 0;

        if (is_struct(assn)) {
            delta = variable_struct_exists(assn, "delta_ms") ? real(variable_struct_get(assn, "delta_ms")) : 0;
            var abs_delta = abs(delta);
            target_score = clamp(100 - ((abs_delta / max_delta) * 100), 0, 100);
            was_match = true;
        }

        total_targets += 1;
        sum_score += target_score;
        if (was_match) {
            matched_targets += 1;
            sum_abs_delta += abs(delta);
            sum_signed_delta += delta;
        }

        var t_measure = floor(real(t.measure ?? -1));
        var mkey = string(t_measure);
        if (!variable_struct_exists(measure_scores_accum, mkey)) {
            measure_scores_accum[$ mkey] = {
                measure: t_measure,
                part: 1,
                start_ms: real(t.expected_ms ?? 0),
                end_ms: real(t.expected_ms ?? 0),
                total_ms: 1,
                matching_ms: 0,
                mismatch_ms: 0,
                expected_active_ms: 1,
                player_active_ms: 0,
                score_sum: 0,
                target_count: 0,
                matched_count: 0,
                miss_count: 0,
                sum_abs_delta_ms: 0,
                sum_signed_delta_ms: 0,
                score: 0
            };
        }

        var acc = measure_scores_accum[$ mkey];
        acc.score_sum += target_score;
        acc.target_count += 1;
        if (was_match) {
            acc.matched_count += 1;
            acc.sum_abs_delta_ms += abs(delta);
            acc.sum_signed_delta_ms += delta;
        } else {
            acc.miss_count += 1;
        }
        acc.score = (acc.target_count > 0) ? (acc.score_sum / acc.target_count) : 0;
        acc.matching_ms = acc.matched_count;
        acc.mismatch_ms = acc.target_count - acc.matched_count;
        acc.player_active_ms = acc.matched_count;
        acc.end_ms = max(acc.end_ms, real(t.expected_ms ?? 0));
        measure_scores_accum[$ mkey] = acc;
    }

    var measure_scores = [];
    var mkeys = struct_get_names(measure_scores_accum);
    for (var mi = 0; mi < array_length(mkeys); mi++) {
        var mk = mkeys[mi];
        var measure_row = measure_scores_accum[$ mk];
        if (!is_struct(measure_row)) continue;
        if (floor(real(measure_row.measure ?? -1)) < 1) continue;
        array_push(measure_scores, measure_row);
    }
    if (array_length(measure_scores) > 1) {
        array_sort(measure_scores, function(_a, _b) {
            return floor(real(_a.measure ?? -1)) - floor(real(_b.measure ?? -1));
        });
    }

    var overall = (total_targets > 0) ? (sum_score / total_targets) : 0;
    var mean_abs_delta = (matched_targets > 0) ? (sum_abs_delta / matched_targets) : 0;
    var mean_signed_delta = (matched_targets > 0) ? (sum_signed_delta / matched_targets) : 0;
    var extra_player_count = is_struct(match_result) ? array_length(scoring_struct_get_or_default(match_result, "unassigned_players", [])) : 0;
    var target_mode = bool(scoring_struct_get_bool_default(settings, "event_match_include_notes", false)) && bool(scoring_struct_get_bool_default(settings, "event_match_include_emb_clusters", false))
        ? "notes+phrase_clusters"
        : (bool(scoring_struct_get_bool_default(settings, "event_match_include_notes", false)) ? "notes_only" : "phrase_clusters_only");

    var raw = {
        total_ms: total_targets,
        matching_ms: matched_targets,
        mismatch_ms: max(0, total_targets - matched_targets),
        expected_active_ms: total_targets,
        player_active_ms: matched_targets,
        match_ratio: (total_targets > 0) ? (matched_targets / total_targets) : 0,
        target_count: total_targets,
        matched_count: matched_targets,
        miss_count: max(0, total_targets - matched_targets),
        extra_player_count: extra_player_count,
        mean_abs_delta_ms: mean_abs_delta,
        mean_signed_delta_ms: mean_signed_delta,
        hit_rate: (total_targets > 0) ? (matched_targets / total_targets) : 0,
        judge_mode: "event_match_core",
        matching_cost: is_struct(match_result) ? real(scoring_struct_get_or_default(match_result, "total_cost", 0)) : 0,
        target_mode: target_mode,
        phrase_cluster_count: array_length(phrase_clusters),
        phrase_clusters: phrase_clusters,
        targets: targets,
        players: is_struct(match_result) && is_array(scoring_struct_get_or_default(match_result, "players", [])) ? scoring_struct_get_or_default(match_result, "players", []) : [],
        assignments: assignments,
        assignment_by_target_index: by_target_index,
        assignment_by_target_event: by_target_event,
        assignment_by_player_span_index: by_player_span,
        unassigned_targets: is_struct(match_result) ? scoring_struct_get_or_default(match_result, "unassigned_targets", []) : [],
        unassigned_players: is_struct(match_result) ? scoring_struct_get_or_default(match_result, "unassigned_players", []) : []
    };

    var summary = {
        schema_version: 1,
        judge_id: string(_judge_id),
        judge_name: scoring_judge_display_name(string(_judge_id)),
        score_version: "v1",
        player_id: player_key,
        tune_id: tune_id,
        bpm: bpm,
        swing: swing,
        part_key: part_key,
        context_key: scoring_get_context_key(tune_id, player_key, bpm, swing, part_key),
        selected_judge_id: string(_judge_id),
        overall_score: overall,
        measure_scores: measure_scores,
        raw: raw,
        score_by_segment: []
    };

    scoring_apply_run_to_runtime(summary, bool(_apply_to_runtime));
    return summary;
}

/// @function scoring_build_note_match_summary(_export_info, _judge_id, _apply_to_runtime)
/// @description Legacy compatibility wrapper for retired note-match judge; returns overlap summary.
/// @param {struct|undefined} [_export_info] Optional export info context
/// @param {string} [_judge_id] Judge id (default "note_match")
/// @param {bool} [_apply_to_runtime] True to promote score to runtime maps
/// @returns {struct} Judge summary struct
function scoring_build_note_match_summary(_export_info = undefined, _judge_id = "note_match", _apply_to_runtime = true) {
    // Batch D archive path: Note Match is retired from production.
    return scoring_build_ms_overlap_summary(_export_info, "ms_overlap", undefined, _apply_to_runtime);

    var core_summary = scoring_build_event_match_summary(_export_info, "event_match_core", false);
    var core_raw = is_struct(core_summary)
        ? (is_struct(scoring_struct_get_or_default(core_summary, "raw", {})) ? scoring_struct_get_or_default(core_summary, "raw", {}) : {})
        : {};

    var targets = is_array(core_raw.targets ?? undefined) ? core_raw.targets : [];
    var players = is_array(core_raw.players ?? undefined) ? core_raw.players : [];
    var assignments = is_array(core_raw.assignments ?? undefined) ? core_raw.assignments : [];
    var by_target_index = is_struct(core_raw.assignment_by_target_index ?? undefined) ? core_raw.assignment_by_target_index : {};
    var unassigned_players = is_array(core_raw.unassigned_players ?? undefined) ? core_raw.unassigned_players : [];

    var target_count = array_length(targets);
    var matched_count = array_length(assignments);
    var player_count = array_length(players);
    var extra_player_count = array_length(unassigned_players);

    var planned_recall = (target_count > 0) ? (matched_count / target_count) : 0;
    var player_precision = (player_count > 0) ? (matched_count / player_count) : 0;
    var combined_f1 = 0;
    var denom = planned_recall + player_precision;
    if (denom > 0) {
        combined_f1 = (2 * planned_recall * player_precision) / denom;
    }
    var overall_score = clamp(combined_f1 * 100, 0, 100);

    var measure_map = {};
    for (var ti = 0; ti < target_count; ti++) {
        var tgt = targets[ti];
        if (!is_struct(tgt)) continue;
        var measure_num = floor(real(tgt.measure ?? -1));
        if (measure_num < 1) continue;
        var mkey = string(measure_num);
        if (!variable_struct_exists(measure_map, mkey)) {
            measure_map[$ mkey] = {
                measure: measure_num,
                part: 1,
                start_ms: real(tgt.expected_ms ?? 0),
                end_ms: real(tgt.expected_ms ?? 0),
                total_ms: 0,
                matching_ms: 0,
                mismatch_ms: 0,
                expected_active_ms: 0,
                player_active_ms: 0,
                target_count: 0,
                matched_count: 0,
                extra_count: 0,
                score: 0
            };
        }

        var row = measure_map[$ mkey];
        row.target_count += 1;
        row.total_ms += 1;
        row.expected_active_ms += 1;
        if (variable_struct_exists(by_target_index, string(ti))) {
            row.matched_count += 1;
            row.matching_ms += 1;
            row.player_active_ms += 1;
        }
        row.end_ms = max(row.end_ms, real(tgt.expected_ms ?? 0));
        measure_map[$ mkey] = row;
    }

    for (var upi = 0; upi < extra_player_count; upi++) {
        var player_idx = floor(real(unassigned_players[upi]));
        if (player_idx < 0 || player_idx >= player_count) continue;
        var p = players[player_idx];
        if (!is_struct(p)) continue;
        var pm = floor(real(p.measure ?? -1));
        if (pm < 1) continue;
        var pmkey = string(pm);
        if (!variable_struct_exists(measure_map, pmkey)) {
            measure_map[$ pmkey] = {
                measure: pm,
                part: 1,
                start_ms: real(p.start_ms ?? 0),
                end_ms: real(p.start_ms ?? 0),
                total_ms: 0,
                matching_ms: 0,
                mismatch_ms: 0,
                expected_active_ms: 0,
                player_active_ms: 0,
                target_count: 0,
                matched_count: 0,
                extra_count: 0,
                score: 0
            };
        }
        var prow = measure_map[$ pmkey];
        prow.extra_count += 1;
        prow.player_active_ms += 1;
        prow.end_ms = max(prow.end_ms, real(p.start_ms ?? 0));
        measure_map[$ pmkey] = prow;
    }

    var measure_scores = [];
    var mkeys = struct_get_names(measure_map);
    for (var mi = 0; mi < array_length(mkeys); mi++) {
        var mk = mkeys[mi];
        var mr = measure_map[$ mk];
        if (!is_struct(mr)) continue;

        var recall_m = (mr.target_count > 0) ? (mr.matched_count / mr.target_count) : 0;
        var precision_m_denom = mr.matched_count + mr.extra_count;
        var precision_m = (precision_m_denom > 0) ? (mr.matched_count / precision_m_denom) : 0;
        var f1_m = 0;
        var f1_m_denom = recall_m + precision_m;
        if (f1_m_denom > 0) {
            f1_m = (2 * recall_m * precision_m) / f1_m_denom;
        }

        mr.mismatch_ms = max(0, mr.target_count - mr.matched_count) + mr.extra_count;
        mr.score = clamp(f1_m * 100, 0, 100);
        array_push(measure_scores, mr);
    }

    if (array_length(measure_scores) > 1) {
        array_sort(measure_scores, function(_a, _b) {
            return floor(real(_a.measure ?? -1)) - floor(real(_b.measure ?? -1));
        });
    }

    var raw = {
        total_ms: target_count,
        matching_ms: matched_count,
        mismatch_ms: max(0, target_count - matched_count) + extra_player_count,
        expected_active_ms: target_count,
        player_active_ms: player_count,
        target_count: target_count,
        matched_count: matched_count,
        miss_count: max(0, target_count - matched_count),
        extra_player_count: extra_player_count,
        planned_recall: planned_recall,
        player_precision: player_precision,
        planned_notes_matched_pct: planned_recall,
        player_notes_matched_pct: player_precision,
        note_match_f1: combined_f1,
        note_match_avg: combined_f1,
        hit_rate: planned_recall,
        mean_abs_delta_ms: real(core_raw.mean_abs_delta_ms ?? 0),
        mean_signed_delta_ms: real(core_raw.mean_signed_delta_ms ?? 0),
        matching_cost: real(core_raw.matching_cost ?? 0),
        target_mode: string(core_raw.target_mode ?? ""),
        phrase_cluster_count: floor(real(core_raw.phrase_cluster_count ?? 0)),
        phrase_clusters: is_array(core_raw.phrase_clusters ?? undefined) ? core_raw.phrase_clusters : [],
        assignments: assignments,
        assignment_by_target_index: by_target_index,
        assignment_by_target_event: is_struct(core_raw.assignment_by_target_event ?? undefined) ? core_raw.assignment_by_target_event : {},
        assignment_by_player_span_index: is_struct(core_raw.assignment_by_player_span_index ?? undefined) ? core_raw.assignment_by_player_span_index : {},
        unassigned_targets: is_array(core_raw.unassigned_targets ?? undefined) ? core_raw.unassigned_targets : [],
        unassigned_players: unassigned_players
    };

    var summary = {
        schema_version: 1,
        judge_id: string(_judge_id),
        judge_name: scoring_judge_display_name(string(_judge_id)),
        score_version: "v1",
        player_id: is_struct(core_summary) ? string(scoring_struct_get_or_default(core_summary, "player_id", "")) : "",
        tune_id: is_struct(core_summary) ? string(scoring_struct_get_or_default(core_summary, "tune_id", "")) : "",
        bpm: is_struct(core_summary) ? real(scoring_struct_get_or_default(core_summary, "bpm", 0)) : 0,
        swing: is_struct(core_summary) ? string(scoring_struct_get_or_default(core_summary, "swing", "")) : "",
        part_key: is_struct(core_summary) ? string(scoring_struct_get_or_default(core_summary, "part_key", "all")) : "all",
        context_key: is_struct(core_summary) ? string(scoring_struct_get_or_default(core_summary, "context_key", "")) : "",
        selected_judge_id: string(_judge_id),
        overall_score: overall_score,
        measure_scores: measure_scores,
        raw: raw,
        score_by_segment: []
    };

    scoring_apply_run_to_runtime(summary, bool(_apply_to_runtime));
    return summary;
}

/// @function scoring_on_beat_delta_to_score(_abs_delta_ms, _settings)
/// @description Map absolute beat delta to a normalized 0-100 score using configurable ms bands.
/// @param {real} _abs_delta_ms Absolute delta in ms
/// @param {struct} _settings On-beat settings
/// @returns {real} Score 0-100
function scoring_on_beat_delta_to_score(_abs_delta_ms, _settings) {
    var d = abs(real(_abs_delta_ms));
    var a_ms = max(1, real(scoring_struct_get_or_default(_settings, "onbeat_grade_a_ms", 20)));
    var b_ms = max(a_ms, real(scoring_struct_get_or_default(_settings, "onbeat_grade_b_ms", 35)));
    var c_ms = max(b_ms, real(scoring_struct_get_or_default(_settings, "onbeat_grade_c_ms", 50)));
    var d_ms = max(c_ms, real(scoring_struct_get_or_default(_settings, "onbeat_grade_d_ms", 70)));
    var f_ms = max(d_ms, real(scoring_struct_get_or_default(_settings, "onbeat_miss_ms", 100)));

    if (d <= a_ms) return 100;
    if (d <= b_ms) return lerp(90, 100, (b_ms - d) / max(0.0001, b_ms - a_ms));
    if (d <= c_ms) return lerp(80, 90, (c_ms - d) / max(0.0001, c_ms - b_ms));
    if (d <= d_ms) return lerp(70, 80, (d_ms - d) / max(0.0001, d_ms - c_ms));
    if (d <= f_ms) return lerp(60, 70, (f_ms - d) / max(0.0001, f_ms - d_ms));
    return 0;
}

/// @function scoring_on_beat_build_intervals(_targets, _lead_in_ms, _tail_out_ms)
/// @description Build deterministic ownership intervals around target times using midpoint boundaries.
/// @param {array} _targets Sorted target array with expected_ms
/// @param {real} _lead_in_ms Start extension before first target
/// @param {real} _tail_out_ms End extension after last target
/// @returns {array} Interval array [{start_ms,end_ms,target_index}]
function scoring_on_beat_build_intervals(_targets, _lead_in_ms, _tail_out_ms) {
    var intervals = [];
    if (!is_array(_targets)) return intervals;
    var n = array_length(_targets);
    if (n <= 0) return intervals;

    var lead_in_ms = max(0, real(_lead_in_ms));
    var tail_out_ms = max(0, real(_tail_out_ms));

    for (var i = 0; i < n; i++) {
        var t = _targets[i];
        if (!is_struct(t)) continue;
        var tc = real(t.expected_ms ?? 0);

        var start_ms = 0;
        var end_ms = 0;

        if (i == 0) {
            start_ms = tc - lead_in_ms;
        } else {
            var t_prev = _targets[i - 1];
            var tp = is_struct(t_prev) ? real(t_prev.expected_ms ?? tc) : tc;
            start_ms = (tp + tc) * 0.5;
        }

        if (i == n - 1) {
            end_ms = tc + tail_out_ms;
        } else {
            var t_next = _targets[i + 1];
            var tn = is_struct(t_next) ? real(t_next.expected_ms ?? tc) : tc;
            end_ms = (tc + tn) * 0.5;
        }

        if (i > 0 && array_length(intervals) > 0) {
            var prev = intervals[array_length(intervals) - 1];
            start_ms = max(start_ms, real(prev.end_ms ?? start_ms));
        }
        if (end_ms < start_ms) end_ms = start_ms;

        array_push(intervals, {
            start_ms: start_ms,
            end_ms: end_ms,
            target_index: i
        });
    }

    return intervals;
}

/// @function scoring_on_beat_find_interval_index(_intervals, _time_ms)
/// @description Binary-search interval ownership for a player onset time.
/// @param {array} _intervals Interval array from scoring_on_beat_build_intervals
/// @param {real} _time_ms Onset time
/// @returns {real} Interval index or -1
function scoring_on_beat_find_interval_index(_intervals, _time_ms) {
    if (!is_array(_intervals)) return -1;
    var n = array_length(_intervals);
    if (n <= 0) return -1;

    var t = real(_time_ms);
    var lo = 0;
    var hi = n - 1;

    while (lo <= hi) {
        var mid = floor((lo + hi) * 0.5);
        var it = _intervals[mid];
        if (!is_struct(it)) return -1;
        var a = real(it.start_ms ?? 0);
        var b = real(it.end_ms ?? a);

        if (t < a) {
            hi = mid - 1;
        } else if (t >= b) {
            lo = mid + 1;
        } else {
            return mid;
        }
    }

    return -1;
}

/// @function scoring_build_on_beat_summary(_export_info, _judge_id, _apply_to_runtime)
/// @description Legacy compatibility wrapper for retired On Beat judges; returns overlap summary.
/// @param {struct|undefined} [_export_info] Optional export info context
/// @param {string} [_judge_id] On Beat judge id
/// @param {bool} [_apply_to_runtime] True to promote to active runtime score
/// @returns {struct} Scoring summary struct
function scoring_build_on_beat_summary(_export_info = undefined, _judge_id = "on_beat", _apply_to_runtime = true) {
    // Batch D archive path: On Beat judges are retired from production.
    return scoring_build_ms_overlap_summary(_export_info, "ms_overlap", undefined, _apply_to_runtime);

    var tune_id = "";
    var bpm = variable_global_exists("current_bpm") ? real(global.current_bpm) : 0;
    var swing = variable_global_exists("swing_mult") ? string(global.swing_mult) : "";
    if (is_struct(_export_info)) {
        if (variable_struct_exists(_export_info, "tune_id")) tune_id = string(variable_struct_get(_export_info, "tune_id"));
        if (variable_struct_exists(_export_info, "bpm")) bpm = real(variable_struct_get(_export_info, "bpm"));
        if (variable_struct_exists(_export_info, "swing")) swing = string(variable_struct_get(_export_info, "swing"));
    }

    var player_key = scoring_get_player_id();
    var part_key = scoring_get_selected_part_key();
    var selected_tune_channel = scoring_get_selected_tune_channel();
    var judge_id = string(_judge_id);
    if (judge_id == "") judge_id = "on_beat";
    var judge_name = scoring_judge_display_name(judge_id);

    var planned_spans = [];
    var player_spans = [];
    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
        if (variable_struct_exists(global.timeline_state, "planned_spans") && is_array(global.timeline_state.planned_spans)) {
            planned_spans = global.timeline_state.planned_spans;
        }
        if (variable_struct_exists(global.timeline_state, "review_full_trace") && is_array(global.timeline_state.review_full_trace)
            && array_length(global.timeline_state.review_full_trace) > 0) {
            player_spans = global.timeline_state.review_full_trace;
        } else if (variable_struct_exists(global.timeline_state, "player_in") && is_array(global.timeline_state.player_in)) {
            player_spans = global.timeline_state.player_in;
        }
    }

    if (selected_tune_channel >= 0 && is_array(planned_spans)) {
        var filtered_planned = [];
        for (var pidx = 0; pidx < array_length(planned_spans); pidx++) {
            var pspan = planned_spans[pidx];
            if (!is_struct(pspan)) continue;
            var pchan = floor(real(pspan.channel ?? -1));
            if (pchan != selected_tune_channel) continue;
            array_push(filtered_planned, pspan);
        }
        planned_spans = filtered_planned;
    }

    var settings = scoring_judge_get_effective_settings(judge_id);
    if (!is_struct(settings) || array_length(struct_get_names(settings)) <= 0) {
        settings = {
            onbeat_center_ms: 20,
            onbeat_grade_a_ms: 20,
            onbeat_grade_b_ms: 35,
            onbeat_grade_c_ms: 50,
            onbeat_grade_d_ms: 70,
            onbeat_miss_ms: 100,
            onbeat_match_window_ms: 140,
            grace_anchor_lead_ms: 250
        };
    }

    var kind = "note";
    var mode = "on";
    switch (judge_id) {
        case "on_beat_note_early": mode = "early"; break;
        case "on_beat_note_late": mode = "late"; break;
        case "on_beat_grace": kind = "grace"; break;
        case "on_beat_grace_early": kind = "grace"; mode = "early"; break;
        case "on_beat_grace_late": kind = "grace"; mode = "late"; break;
        case "on_beat": kind = "composite"; break;
    }

    var targets = [];
    if (kind == "composite") {
        var note_targets = scoring_on_beat_collect_targets(planned_spans, "note", settings);
        var grace_targets = scoring_on_beat_collect_targets(planned_spans, "grace", settings);
        for (var nti = 0; nti < array_length(note_targets); nti++) array_push(targets, note_targets[nti]);
        for (var gti = 0; gti < array_length(grace_targets); gti++) array_push(targets, grace_targets[gti]);
    } else {
        targets = scoring_on_beat_collect_targets(planned_spans, kind, settings);
    }

    var center_window = max(0, scoring_struct_get_real_default(settings, "onbeat_center_ms", 20));
    settings.event_match_max_delta_ms = max(1, scoring_struct_get_real_default(
        settings,
        "onbeat_match_window_ms",
        scoring_struct_get_real_default(settings, "event_match_max_delta_ms", 140)
    ));
    settings.event_match_include_notes = true;
    settings.event_match_include_emb_clusters = false;
    settings.event_match_note_requires_beat_start = true;
    settings.event_match_skip_grace_led_notes = false;

    var match_result = scoring_event_match_assign_targets(targets, player_spans, settings);
    var assignments = [];
    if (is_struct(match_result)) {
        var match_assignments = scoring_struct_get_or_default(match_result, "assignments", []);
        if (is_array(match_assignments)) assignments = match_assignments;
    }
    var candidates = array_create(array_length(targets), undefined);
    for (var ai = 0; ai < array_length(assignments); ai++) {
        var assn = assignments[ai];
        if (!is_struct(assn)) continue;
        var t_idx = floor(real(assn.target_index ?? -1));
        if (t_idx < 0 || t_idx >= array_length(targets)) continue;
        candidates[t_idx] = {
            player_index: floor(real(assn.player_span_index ?? -1)),
            delta_ms: real(assn.delta_ms ?? 0),
            abs_delta_ms: abs(real(assn.delta_ms ?? 0))
        };
    }

    var stray_count = is_struct(match_result) ? array_length(scoring_struct_get_or_default(match_result, "unassigned_players", [])) : 0;
    var wrong_lane_count = 0;

    var measure_scores_accum = {};

    var total_targets = 0;
    var matched_targets = 0;
    var sum_score = 0;
    var sum_abs_delta = 0;
    var sum_signed_delta = 0;

    for (var ti = 0; ti < array_length(targets); ti++) {
        var t = targets[ti];
        if (!is_struct(t)) continue;
        var t_ms = real(t.expected_ms ?? 0);
        var cand = (ti >= 0 && ti < array_length(candidates)) ? candidates[ti] : undefined;
        var target_score = 0;
        var was_match = false;
        var best_delta = 0;
        if (is_struct(cand)) {
            best_delta = real(cand.delta_ms ?? 0);
            var best_abs = abs(best_delta);
            var directional_ok = false;
            if (mode == "on") directional_ok = (abs(best_delta) <= center_window);
            if (mode == "early") directional_ok = (best_delta < -center_window);
            if (mode == "late") directional_ok = (best_delta > center_window);
            if (directional_ok) {
                target_score = scoring_on_beat_delta_to_score(best_abs, settings);
                was_match = true;
            }
        }

        total_targets += 1;
        sum_score += target_score;
        if (was_match) {
            matched_targets += 1;
            sum_abs_delta += abs(best_delta);
            sum_signed_delta += best_delta;
        }

        var t_measure = floor(real(t.measure ?? -1));
        var mkey = string(t_measure);
        if (!variable_struct_exists(measure_scores_accum, mkey)) {
            measure_scores_accum[$ mkey] = {
                measure: t_measure,
                part: 1,
                start_ms: t_ms,
                end_ms: t_ms,
                total_ms: 1,
                matching_ms: 0,
                mismatch_ms: 0,
                expected_active_ms: 1,
                player_active_ms: 0,
                score_sum: 0,
                target_count: 0,
                matched_count: 0,
                miss_count: 0,
                sum_abs_delta_ms: 0,
                sum_signed_delta_ms: 0,
                score: 0
            };
        }
        var acc = measure_scores_accum[$ mkey];
        acc.score_sum += target_score;
        acc.target_count += 1;
        if (was_match) {
            acc.matched_count += 1;
            acc.sum_abs_delta_ms += abs(best_delta);
            acc.sum_signed_delta_ms += best_delta;
        } else {
            acc.miss_count += 1;
        }
        acc.score = (acc.target_count > 0) ? (acc.score_sum / acc.target_count) : 0;
        acc.matching_ms = acc.matched_count;
        acc.mismatch_ms = acc.target_count - acc.matched_count;
        acc.player_active_ms = acc.matched_count;
        acc.end_ms = max(acc.end_ms, t_ms);
        measure_scores_accum[$ mkey] = acc;
    }

    var measure_scores = [];
    var mkeys = struct_get_names(measure_scores_accum);
    for (var mi = 0; mi < array_length(mkeys); mi++) {
        var mk = mkeys[mi];
        var mr = measure_scores_accum[$ mk];
        if (!is_struct(mr)) continue;
        array_push(measure_scores, mr);
    }
    if (array_length(measure_scores) > 1) {
        array_sort(measure_scores, function(_a, _b) {
            return floor(real(_a.measure ?? -1)) - floor(real(_b.measure ?? -1));
        });
    }

    var overall_score = (total_targets > 0) ? (sum_score / total_targets) : 0;
    var raw = {
        total_ms: total_targets,
        matching_ms: matched_targets,
        mismatch_ms: max(0, total_targets - matched_targets),
        expected_active_ms: total_targets,
        player_active_ms: matched_targets,
        match_ratio: (total_targets > 0) ? (matched_targets / total_targets) : 0,
        target_count: total_targets,
        matched_count: matched_targets,
        miss_count: max(0, total_targets - matched_targets),
        mean_abs_delta_ms: (matched_targets > 0) ? (sum_abs_delta / matched_targets) : 0,
        mean_signed_delta_ms: (matched_targets > 0) ? (sum_signed_delta / matched_targets) : 0,
        hit_rate: (total_targets > 0) ? (matched_targets / total_targets) : 0,
        judge_mode: mode,
        target_kind: kind,
        matcher_mode: "event_match_dp",
        interval_lead_in_ms: scoring_struct_get_real_default(settings, "event_match_lead_in_ms", 80),
        interval_tail_out_ms: scoring_struct_get_real_default(settings, "event_match_tail_out_ms", 120),
        stray_count: stray_count,
        wrong_lane_count: wrong_lane_count
    };

    var summary = {
        schema_version: 1,
        judge_id: judge_id,
        judge_name: judge_name,
        score_version: "v1",
        player_id: player_key,
        tune_id: tune_id,
        bpm: bpm,
        swing: swing,
        part_key: part_key,
        context_key: scoring_get_context_key(tune_id, player_key, bpm, swing, part_key),
        selected_judge_id: judge_id,
        overall_score: overall_score,
        measure_scores: measure_scores,
        raw: raw,
        score_by_segment: []
    };

    scoring_apply_run_to_runtime(summary, bool(_apply_to_runtime));
    return summary;
}

/// @function scoring_build_on_beat_rollup_summary(_export_info, _apply_to_runtime)
/// @description Legacy compatibility wrapper for retired On Beat rollup; returns overlap summary.
/// @param {struct|undefined} _export_info Optional export info context
/// @param {bool} _apply_to_runtime True to promote to active runtime score
/// @returns {struct} Rollup summary
function scoring_build_on_beat_rollup_summary(_export_info = undefined, _apply_to_runtime = true) {
    // Batch D archive path: On Beat rollup is retired from production.
    return scoring_build_ms_overlap_summary(_export_info, "ms_overlap", undefined, _apply_to_runtime);

    var note_summary = scoring_build_on_beat_summary(_export_info, "on_beat_note", false);
    var grace_summary = {};

    var note_overall = (is_struct(note_summary) && variable_struct_exists(note_summary, "overall_score"))
        ? real(variable_struct_get(note_summary, "overall_score")) : 0;
    var grace_overall = (is_struct(grace_summary) && variable_struct_exists(grace_summary, "overall_score"))
        ? real(variable_struct_get(grace_summary, "overall_score")) : 0;
    var note_raw = (is_struct(note_summary) && variable_struct_exists(note_summary, "raw") && is_struct(variable_struct_get(note_summary, "raw")))
        ? variable_struct_get(note_summary, "raw") : {};
    var grace_raw = (is_struct(grace_summary) && variable_struct_exists(grace_summary, "raw") && is_struct(variable_struct_get(grace_summary, "raw")))
        ? variable_struct_get(grace_summary, "raw") : {};

    var note_targets = (is_struct(note_raw) && variable_struct_exists(note_raw, "target_count")) ? real(variable_struct_get(note_raw, "target_count")) : 0;
    var grace_targets = (is_struct(grace_raw) && variable_struct_exists(grace_raw, "target_count")) ? real(variable_struct_get(grace_raw, "target_count")) : 0;
    var overall = 0;
    if ((note_targets + grace_targets) > 0) {
        overall = ((note_overall * note_targets) + (grace_overall * grace_targets)) / (note_targets + grace_targets);
    } else {
        overall = (note_overall + grace_overall) * 0.5;
    }
    var note_matched = (is_struct(note_raw) && variable_struct_exists(note_raw, "matched_count")) ? real(variable_struct_get(note_raw, "matched_count")) : 0;
    var grace_matched = (is_struct(grace_raw) && variable_struct_exists(grace_raw, "matched_count")) ? real(variable_struct_get(grace_raw, "matched_count")) : 0;
    var rollup_targets = note_targets + grace_targets;
    var rollup_matched = note_matched + grace_matched;
    var rollup_misses = max(0, rollup_targets - rollup_matched);

    var note_mean_abs = (is_struct(note_raw) && variable_struct_exists(note_raw, "mean_abs_delta_ms")) ? real(variable_struct_get(note_raw, "mean_abs_delta_ms")) : 0;
    var grace_mean_abs = (is_struct(grace_raw) && variable_struct_exists(grace_raw, "mean_abs_delta_ms")) ? real(variable_struct_get(grace_raw, "mean_abs_delta_ms")) : 0;
    var note_mean_signed = (is_struct(note_raw) && variable_struct_exists(note_raw, "mean_signed_delta_ms")) ? real(variable_struct_get(note_raw, "mean_signed_delta_ms")) : 0;
    var grace_mean_signed = (is_struct(grace_raw) && variable_struct_exists(grace_raw, "mean_signed_delta_ms")) ? real(variable_struct_get(grace_raw, "mean_signed_delta_ms")) : 0;
    var rollup_mean_abs = (rollup_matched > 0)
        ? (((note_mean_abs * note_matched) + (grace_mean_abs * grace_matched)) / rollup_matched)
        : 0;
    var rollup_mean_signed = (rollup_matched > 0)
        ? (((note_mean_signed * note_matched) + (grace_mean_signed * grace_matched)) / rollup_matched)
        : 0;

    var measure_map = {};
    var note_measures = (is_struct(note_summary) && variable_struct_exists(note_summary, "measure_scores") && is_array(variable_struct_get(note_summary, "measure_scores")))
        ? variable_struct_get(note_summary, "measure_scores") : [];
    var grace_measures = (is_struct(grace_summary) && variable_struct_exists(grace_summary, "measure_scores") && is_array(variable_struct_get(grace_summary, "measure_scores")))
        ? variable_struct_get(grace_summary, "measure_scores") : [];

    for (var ni = 0; ni < array_length(note_measures); ni++) {
        var nm = note_measures[ni];
        if (!is_struct(nm)) continue;
        var nkey = string(floor(real(nm.measure ?? -1)));
        if (!variable_struct_exists(measure_map, nkey)) {
            measure_map[$ nkey] = { measure: floor(real(nm.measure ?? -1)), note_score: 0, grace_score: 0, has_note: false, has_grace: false };
        }
        var nrow = measure_map[$ nkey];
        nrow.note_score = real(nm.score ?? 0);
        nrow.has_note = true;
        measure_map[$ nkey] = nrow;
    }

    for (var gi = 0; gi < array_length(grace_measures); gi++) {
        var gm = grace_measures[gi];
        if (!is_struct(gm)) continue;
        var gkey = string(floor(real(gm.measure ?? -1)));
        if (!variable_struct_exists(measure_map, gkey)) {
            measure_map[$ gkey] = { measure: floor(real(gm.measure ?? -1)), note_score: 0, grace_score: 0, has_note: false, has_grace: false };
        }
        var grow = measure_map[$ gkey];
        grow.grace_score = real(gm.score ?? 0);
        grow.has_grace = true;
        measure_map[$ gkey] = grow;
    }

    var measures = [];
    var mkeys = struct_get_names(measure_map);
    for (var mi = 0; mi < array_length(mkeys); mi++) {
        var mk = mkeys[mi];
        var mr = measure_map[$ mk];
        if (!is_struct(mr)) continue;
        var denom = (mr.has_note ? 1 : 0) + (mr.has_grace ? 1 : 0);
        if (denom <= 0) continue;
        var mscore = ((mr.has_note ? mr.note_score : 0) + (mr.has_grace ? mr.grace_score : 0)) / denom;
        array_push(measures, {
            measure: floor(real(mr.measure ?? -1)),
            part: 1,
            start_ms: 0,
            end_ms: 0,
            total_ms: denom,
            matching_ms: denom,
            mismatch_ms: 0,
            expected_active_ms: denom,
            player_active_ms: denom,
            score: mscore
        });
    }
    if (array_length(measures) > 1) {
        array_sort(measures, function(_a, _b) {
            return floor(real(_a.measure ?? -1)) - floor(real(_b.measure ?? -1));
        });
    }

    var summary = {
        schema_version: 1,
        judge_id: "on_beat",
        judge_name: scoring_judge_display_name("on_beat"),
        score_version: "v1",
        player_id: (is_struct(note_summary) && variable_struct_exists(note_summary, "player_id")) ? string(variable_struct_get(note_summary, "player_id")) : "",
        tune_id: (is_struct(note_summary) && variable_struct_exists(note_summary, "tune_id")) ? string(variable_struct_get(note_summary, "tune_id")) : "",
        bpm: (is_struct(note_summary) && variable_struct_exists(note_summary, "bpm")) ? real(variable_struct_get(note_summary, "bpm")) : 0,
        swing: (is_struct(note_summary) && variable_struct_exists(note_summary, "swing")) ? string(variable_struct_get(note_summary, "swing")) : "",
        part_key: (is_struct(note_summary) && variable_struct_exists(note_summary, "part_key")) ? string(variable_struct_get(note_summary, "part_key")) : "all",
        context_key: (is_struct(note_summary) && variable_struct_exists(note_summary, "context_key")) ? string(variable_struct_get(note_summary, "context_key")) : "",
        selected_judge_id: "on_beat",
        overall_score: overall,
        measure_scores: measures,
        raw: {
            note_overall_score: note_overall,
            grace_overall_score: grace_overall,
            rollup_mode: "note_only",
            total_ms: rollup_targets,
            matching_ms: rollup_matched,
            mismatch_ms: rollup_misses,
            expected_active_ms: rollup_targets,
            player_active_ms: rollup_matched,
            match_ratio: (rollup_targets > 0) ? (rollup_matched / rollup_targets) : 0,
            target_count: rollup_targets,
            matched_count: rollup_matched,
            miss_count: rollup_misses,
            hit_rate: (rollup_targets > 0) ? (rollup_matched / rollup_targets) : 0,
            mean_abs_delta_ms: rollup_mean_abs,
            mean_signed_delta_ms: rollup_mean_signed,
            judge_mode: "on"
        },
        score_by_segment: []
    };

    scoring_apply_run_to_runtime(summary, bool(_apply_to_runtime));
    return summary;
}

/// @function scoring_run_judge_summary(_export_info, _judge_id, _apply_to_runtime)
/// @description Execute the correct scoring pipeline for a judge id.
/// @param {struct|undefined} _export_info Optional export info context
/// @param {string} _judge_id Judge id
/// @param {bool} _apply_to_runtime Promote as active score
/// @returns {struct|undefined} Summary struct
function scoring_run_judge_summary(_export_info, _judge_id, _apply_to_runtime = false) {
    var judge_id = scoring_judge_normalize_id(_judge_id);
    if (judge_id == "") judge_id = "ms_overlap";
    if (judge_id == "ms_overlap_uncal") {
        return scoring_build_ms_overlap_summary(_export_info, judge_id, 0, _apply_to_runtime);
    }
    // Overlap-only production mode: calibrated and uncalibrated overlap judges remain active.
    return scoring_build_ms_overlap_summary(_export_info, "ms_overlap", undefined, _apply_to_runtime);
}

/// @function scoring_score_to_color(_score)
/// @description Map a 0–100 score to a grade-band RGB color (A=green, F=red).
/// @param {real} _score  Score value 0–100
/// @returns {real}  GameMaker color value
function scoring_score_to_color(_score) {
    var s = clamp(real(_score), 0, 100);
    if (s >= 90) return make_color_rgb(54, 122, 68);    // A
    if (s >= 80) return make_color_rgb(108, 148, 64);   // B
    if (s >= 70) return make_color_rgb(188, 156, 52);   // C
    if (s >= 60) return make_color_rgb(194, 112, 48);   // D
    return make_color_rgb(210, 80, 80);                 // F
}

/// @function scoring_score_to_grade(_score, [_judge_id])
/// @description Convert a 0–100 score to a letter grade (A–F) using thresholds for the requested judge (fallback to ms-overlap thresholds).
/// @param {real} _score  Score value 0–100
/// @param {string} [_judge_id] Judge ID used to resolve grade thresholds (default "ms_overlap")
/// @returns {string}  Letter grade "A".."F"
/// @reads   global.judge_settings_store (via scoring_judge_get_effective_settings)
function scoring_score_to_grade(_score) {
    var s = clamp(real(_score), 0, 100);
    var jid = "ms_overlap";
    if (argument_count > 1) jid = string(argument[1]);
    var cfg = scoring_judge_get_effective_settings(jid);
    if (!is_struct(cfg) || !variable_struct_exists(cfg, "grade_a") || !variable_struct_exists(cfg, "grade_b")
        || !variable_struct_exists(cfg, "grade_c") || !variable_struct_exists(cfg, "grade_d")) {
        cfg = scoring_ms_overlap_get_effective_settings();
    }
    if (s >= real(variable_struct_get(cfg, "grade_a"))) return "A";
    if (s >= real(variable_struct_get(cfg, "grade_b"))) return "B";
    if (s >= real(variable_struct_get(cfg, "grade_c"))) return "C";
    if (s >= real(variable_struct_get(cfg, "grade_d"))) return "D";
    return "F";
}

/// @function scoring_get_measure_visual_style(_measure, _default_color, _default_alpha)
/// @description Return a visual style struct for a measure based on its last scoring run. Returns default style if no data. Set-mode aware: reads active segment's score map.
/// @param {real} _measure        Measure number (1-based)
/// @param {real} _default_color  Fallback color
/// @param {real} _default_alpha  Fallback alpha
/// @returns {struct}  {has_score: bool, color, alpha, score}
/// @reads   global.timeline_state (score_selected_judge, score_measure_maps_by_key, score_by_segment), global.playback_context
/// @callers scr_game_viz (draw path)
function scoring_get_measure_visual_style(_measure, _default_color, _default_alpha) {
    var out = {
        has_score: false,
        color: _default_color,
        alpha: _default_alpha,
        score: -1
    };

    if (!variable_global_exists("timeline_state") || !is_struct(global.timeline_state)) return out;

    var judge_id = variable_struct_exists(global.timeline_state, "score_selected_judge")
        ? string(global.timeline_state.score_selected_judge)
        : "ms_overlap";
    var part_num = (argument_count > 3) ? floor(real(argument[3])) : -1;
    var nav_idx = (argument_count > 4) ? floor(real(argument[4])) : -1;
    var measure_key = (argument_count > 5) ? string(argument[5]) : "";

    var measure_num = floor(real(_measure));
    if (measure_key == "" && part_num >= 1 && measure_num >= 1) {
        measure_key = scoring_measure_ref_key(part_num, measure_num, nav_idx);
    }
    if (measure_key == "" && part_num >= 1 && measure_num >= 1) {
        measure_key = scoring_measure_ref_key(part_num, measure_num, -1);
    }

    // In set mode, read from the per-segment score data so measure numbers 1-N
    // resolve correctly for each tune rather than colliding across segments.
    var score_maps_by_key = undefined;
    var _is_set = variable_global_exists("playback_context")
        && is_struct(global.playback_context)
        && string(global.playback_context[$ "mode"] ?? "") == "set";

    if (_is_set
        && variable_struct_exists(global.timeline_state, "score_by_segment")
        && is_array(global.timeline_state.score_by_segment)) {
        var _active_seg = floor(real(global.playback_context[$ "active_segment"] ?? 0));
        var _by_seg = global.timeline_state.score_by_segment;
        var _seg_count = array_length(_by_seg);
        if (_seg_count > 0) {
            _active_seg = clamp(_active_seg, 0, _seg_count - 1);
            var _seg_data = _by_seg[_active_seg];
            if (is_struct(_seg_data) && variable_struct_exists(_seg_data, "score_measure_maps_by_key")) {
                score_maps_by_key = _seg_data.score_measure_maps_by_key;
            }
        }
    } else {
        if (variable_struct_exists(global.timeline_state, "score_measure_maps_by_key")
            && is_struct(global.timeline_state.score_measure_maps_by_key)) {
            score_maps_by_key = global.timeline_state.score_measure_maps_by_key;
        }
    }

    var measure_score = undefined;
    if (is_struct(score_maps_by_key)
        && variable_struct_exists(score_maps_by_key, judge_id)
        && is_struct(score_maps_by_key[$ judge_id])) {
        var measure_key_map = score_maps_by_key[$ judge_id];
        if (measure_key != "" && variable_struct_exists(measure_key_map, measure_key)) {
            measure_score = real(measure_key_map[$ measure_key]);
        }

        if (is_undefined(measure_score) && part_num >= 1 && measure_num >= 1) {
            var seed_key = scoring_measure_ref_key(part_num, measure_num, -1);
            if (seed_key != "" && variable_struct_exists(measure_key_map, seed_key)) {
                measure_score = real(measure_key_map[$ seed_key]);
            }
        }
    }
    if (is_undefined(measure_score)) return out;

    measure_score = clamp(real(measure_score), 0, 100);
    out.has_score = true;
    out.score = measure_score;
    out.color = scoring_score_to_color(measure_score);
    out.alpha = clamp(0.72 + ((measure_score / 100) * 0.18), 0.68, 0.92);
    return out;
}

/// @function scoring_get_last_run_summary()
/// @description Return the most recent scoring run summary struct, or undefined if none yet.
/// @returns {struct|undefined}  Last run summary from scoring_build_ms_overlap_summary
/// @reads   global.scoring_last_run
/// @callers scoring_find_measure_result, scoring_get_ui_overview_rows, scoring_get_judge_table_rows, etc.
function scoring_get_last_run_summary() {
    if (variable_global_exists("scoring_last_run") && is_struct(global.scoring_last_run)) {
        return global.scoring_last_run;
    }
    return undefined;
}

/// @function scoring_get_review_selected_loop_window()
/// @description Return the active post-play selected loop window when available.
/// @returns {struct|undefined} {iteration,start_ms,end_ms} or undefined when not active.
/// @reads global.timeline_state.playback_complete, global.timeline_state.loop_iteration_scores, global.timeline_state.review_selected_loop_iteration, global.timeline_state.review_selected_loop_window
function scoring_get_review_selected_loop_window() {
    if (!variable_global_exists("timeline_state") || !is_struct(global.timeline_state)) return undefined;
    if (!variable_struct_exists(global.timeline_state, "playback_complete")
        || !bool(global.timeline_state.playback_complete)) return undefined;
    if (!variable_struct_exists(global.timeline_state, "loop_iteration_scores")
        || !is_array(global.timeline_state.loop_iteration_scores)
        || array_length(global.timeline_state.loop_iteration_scores) <= 0) return undefined;
    if (!variable_struct_exists(global.timeline_state, "review_selected_loop_iteration")) return undefined;

    var _sel_it = floor(real(global.timeline_state.review_selected_loop_iteration));
    if (_sel_it <= 0) return undefined;
    if (!variable_struct_exists(global.timeline_state, "review_selected_loop_window")
        || !is_struct(global.timeline_state.review_selected_loop_window)) return undefined;

    var _w = global.timeline_state.review_selected_loop_window;
    var _s = real(_w[$ "start_ms"] ?? -1);
    var _e = real(_w[$ "end_ms"] ?? -1);
    if (!(_s >= 0) || !(_e > _s + 0.001)) return undefined;

    return {
        iteration: _sel_it,
        start_ms: _s,
        end_ms: _e
    };
}

/// @function scoring_window_aggregate_from_measure_results(_measure_results, _start_ms, _end_ms, _judge_id)
/// @description Aggregate scoring totals for measure results overlapping a selected time window.
/// @param {array} _measure_results Array of per-measure result structs.
/// @param {real} _start_ms Window start in ms.
/// @param {real} _end_ms Window end in ms.
/// @param {string} _judge_id Judge id for grade mapping.
/// @returns {struct} {has_data, score, grade, matching_ms, total_ms, expected_active_ms, player_active_ms, mismatch_ms, measures_count}
function scoring_window_aggregate_from_measure_results(_measure_results, _start_ms, _end_ms, _judge_id = "ms_overlap") {
    var out = {
        has_data: false,
        score: 0,
        grade: "F",
        matching_ms: 0,
        total_ms: 0,
        expected_active_ms: 0,
        player_active_ms: 0,
        mismatch_ms: 0,
        measures_count: 0
    };

    if (!is_array(_measure_results)) return out;

    var _s = real(_start_ms);
    var _e = real(_end_ms);
    if (!(_e > _s + 0.001)) return out;

    for (var _i = 0; _i < array_length(_measure_results); _i++) {
        var _m = _measure_results[_i];
        if (!is_struct(_m)) continue;
        var _ms = real(_m[$ "start_ms"] ?? -1);
        var _me = real(_m[$ "end_ms"] ?? _ms);
        if (!(_ms >= 0) || !(_me > _ms + 0.001)) continue;
        if (_me <= _s || _ms >= _e) continue;

        out.matching_ms += real(_m[$ "matching_ms"] ?? 0);
        out.total_ms += real(_m[$ "total_ms"] ?? 0);
        out.expected_active_ms += real(_m[$ "expected_active_ms"] ?? 0);
        out.player_active_ms += real(_m[$ "player_active_ms"] ?? 0);
        out.measures_count += 1;
    }

    if (out.measures_count <= 0) return out;

    var _settings = scoring_ms_overlap_get_effective_settings();
    var _count_rests = bool(_settings[$ "count_rests"] ?? false);
    var _denom = _count_rests ? max(1, out.total_ms) : max(1, out.expected_active_ms);
    out.score = clamp((out.matching_ms / _denom) * 100, 0, 100);
    out.mismatch_ms = max(0, _denom - out.matching_ms);
    out.grade = scoring_score_to_grade(out.score, string(_judge_id));
    out.has_data = true;
    return out;
}

/// @function scoring_find_measure_result(_measure_num, _judge_id)
/// @description Find and return the measure result struct for the given measure number and judge.
/// @param {real} _measure_num  Measure number (1-based)
/// @param {string} [_judge_id] Judge id (default "ms_overlap")
/// @returns {struct|undefined}  Measure result {measure, score, matching_ms, ...} or undefined
/// @reads   global.scoring_last_run, global.timeline_state (score_by_segment), global.playback_context
/// @callers scr_game_viz, scoring_get_detail_popup_rows, scoring_get_panel_focus
function scoring_find_measure_result(_measure_num, _judge_id = "ms_overlap", _part_num = -1, _nav_idx = -1, _measure_key = "") {
    var judge_id = string(_judge_id);
    if (judge_id == "") judge_id = "ms_overlap";
    var target_part = floor(real(_part_num));
    var target_nav = floor(real(_nav_idx));
    var target_key = string(_measure_key);

    // In set mode, look in the active segment's data so measure numbers 1-N
    // resolve to the correct tune instead of always matching tune 1.
    var _is_set = variable_global_exists("playback_context")
        && is_struct(global.playback_context)
        && string(global.playback_context[$ "mode"] ?? "") == "set";
    if (_is_set
        && variable_global_exists("timeline_state") && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "score_by_segment")
        && is_array(global.timeline_state.score_by_segment)) {
        var _active = floor(real(global.playback_context[$ "active_segment"] ?? 0));
        var _by_seg = global.timeline_state.score_by_segment;
        var _seg_count = array_length(_by_seg);
        if (_seg_count > 0) {
            _active = clamp(_active, 0, _seg_count - 1);
            var _seg_data = _by_seg[_active];
            if (is_struct(_seg_data)) {
                var arr = [];
                if (variable_struct_exists(_seg_data, "measure_results_by_judge")
                    && is_struct(_seg_data.measure_results_by_judge)
                    && variable_struct_exists(_seg_data.measure_results_by_judge, judge_id)
                    && is_array(_seg_data.measure_results_by_judge[$ judge_id])) {
                    arr = _seg_data.measure_results_by_judge[$ judge_id];
                } else if (variable_struct_exists(_seg_data, "measure_scores") && is_array(_seg_data.measure_scores)) {
                    arr = _seg_data.measure_scores;
                }

                var target = floor(real(_measure_num));
                for (var i = 0; i < array_length(arr); i++) {
                    var measure_result = arr[i];
                    if (scoring_measure_result_matches(measure_result, target, target_part, target_nav, target_key)) return measure_result;
                }
                return undefined;
            }
        }
    }

    var summary = scoring_get_last_run_summary();
    var arr = [];
    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "score_measure_results_by_judge")) {
        var judge_result_map = variable_struct_get(global.timeline_state, "score_measure_results_by_judge");
        if (is_struct(judge_result_map)
            && variable_struct_exists(judge_result_map, judge_id)
            && is_array(judge_result_map[$ judge_id])) {
            arr = judge_result_map[$ judge_id];
        }
    } else {
        if (!is_struct(summary)) return undefined;
        if (!variable_struct_exists(summary, "measure_scores") || !is_array(variable_struct_get(summary, "measure_scores"))) return undefined;
        arr = variable_struct_get(summary, "measure_scores");
    }

    var target = floor(real(_measure_num));
    for (var i = 0; i < array_length(arr); i++) {
        var measure_result = arr[i];
        if (scoring_measure_result_matches(measure_result, target, target_part, target_nav, target_key)) return measure_result;
    }
    return undefined;
}

/// @function scoring_get_note_popup_score_summary(_player_span, _planned_span, _judge_id, _player_span_index)
/// @description Build a compact score summary for the note popup using the currently selected judge.
/// @param {struct} _player_span  Player span struct from the clicked note
/// @param {struct|undefined} _planned_span Intended span matched to the player note
/// @param {string} [_judge_id] Judge id (defaults to current selected judge)
/// @param {real} [_player_span_index] Player span index from review trace (optional)
/// @returns {struct} Summary struct {judge_id, judge_name, score_value, score_text, grade, delta_ms, detail_text}
function scoring_get_note_popup_score_summary(_player_span, _planned_span, _judge_id = "", _player_span_index = -1) {
    var judge_id = scoring_judge_normalize_id(_judge_id);
    if (judge_id == "") {
        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
            && variable_struct_exists(global.timeline_state, "score_selected_judge")) {
            judge_id = scoring_judge_normalize_id(global.timeline_state.score_selected_judge);
        }
    }
    if (judge_id == "") judge_id = "ms_overlap";

    var judge_name = scoring_judge_display_name(judge_id);
    var player_start = is_struct(_player_span) ? real(scoring_struct_get_or_default(_player_span, "start_ms", 0)) : 0;
    var planned_start = is_struct(_planned_span) ? real(scoring_struct_get_or_default(_planned_span, "start_ms", player_start)) : player_start;
    var delta_ms = player_start - planned_start;
    var score_value = 0;
    var detail_text = "no intended overlap";
    var component_judge_id = judge_id;

    var measure_num = -1;
    var part_num = -1;
    var measure_key = "";
    if (is_struct(_planned_span) && variable_struct_exists(_planned_span, "measure")) {
        measure_num = floor(real(scoring_struct_get_or_default(_planned_span, "measure", -1)));
        part_num = floor(real(scoring_struct_get_or_default(_planned_span, "part", -1)));
        if (string(scoring_struct_get_or_default(_planned_span, "measure_ref_key", "")) != "") {
            measure_key = string(scoring_struct_get_or_default(_planned_span, "measure_ref_key", ""));
        } else if (string(scoring_struct_get_or_default(_planned_span, "measure_ref_key_seed", "")) != "") {
            measure_key = string(scoring_struct_get_or_default(_planned_span, "measure_ref_key_seed", ""));
        }
    } else if (is_struct(_player_span) && variable_struct_exists(_player_span, "measure")) {
        measure_num = floor(real(scoring_struct_get_or_default(_player_span, "measure", -1)));
        part_num = floor(real(scoring_struct_get_or_default(_player_span, "part", -1)));
        if (string(scoring_struct_get_or_default(_player_span, "measure_ref_key", "")) != "") {
            measure_key = string(scoring_struct_get_or_default(_player_span, "measure_ref_key", ""));
        } else if (string(scoring_struct_get_or_default(_player_span, "measure_ref_key_seed", "")) != "") {
            measure_key = string(scoring_struct_get_or_default(_player_span, "measure_ref_key_seed", ""));
        }
    }

    if (measure_key == "" && part_num >= 1 && measure_num >= 1) {
        measure_key = scoring_measure_ref_key(part_num, measure_num, -1);
    }

    if (measure_num >= 1) {
        var measure_result = scoring_find_measure_result(measure_num, judge_id, part_num, -1, measure_key);
        if (is_struct(measure_result)) {
            score_value = real(scoring_struct_get_or_default(measure_result, "score", 0));
            detail_text = "measure " + string(measure_num);
        }
    }

    var grade = scoring_score_to_grade(score_value, judge_id);
    return {
        judge_id: judge_id,
        judge_name: judge_name,
        score_value: score_value,
        score_text: string(round(clamp(score_value, 0, 100))) + "%",
        grade: grade,
        delta_ms: delta_ms,
        detail_text: detail_text,
        component_judge_id: component_judge_id
    };
}

/// @function scoring_get_ui_overview_rows()
/// @description Build a string array of overview scoring rows for display in the post-tune result panel.
/// @returns {array}  String rows like ["Judge: MS Overlap", "Score: 85.5% (B)", ...]
function scoring_get_ui_overview_rows() {
    var rows = [];
    var summary = scoring_get_last_run_summary();
    if (!is_struct(summary)) return rows;

    var judge_id = variable_struct_exists(summary, "judge_id") ? string(variable_struct_get(summary, "judge_id")) : "ms_overlap";
    var raw = variable_struct_exists(summary, "raw") ? variable_struct_get(summary, "raw") : {};
    var overall_value = variable_struct_exists(summary, "overall_score") ? real(variable_struct_get(summary, "overall_score")) : 0;
    var match_ratio = variable_struct_exists(raw, "match_ratio") ? (real(variable_struct_get(raw, "match_ratio")) * 100) : 0;
    var matching_ms = variable_struct_exists(raw, "matching_ms") ? real(variable_struct_get(raw, "matching_ms")) : 0;
    var total_ms = variable_struct_exists(raw, "total_ms") ? real(variable_struct_get(raw, "total_ms")) : 0;
    var target_shift_ms = variable_struct_exists(raw, "target_shift_ms") ? real(variable_struct_get(raw, "target_shift_ms")) : 0;
    var grade = scoring_score_to_grade(overall_value, judge_id);
    var judge_name = scoring_judge_display_name(judge_id);

    array_push(rows, "Judge: " + judge_name);
    array_push(rows, "Score: " + string_format(overall_value, 0, 2) + "% (" + grade + ")");
    array_push(rows, "Matched: " + string(round(matching_ms)) + " / " + string(round(total_ms)) + " ms");
    array_push(rows, "Ratio: " + string_format(match_ratio, 0, 2) + "%");
    if (judge_id == "ms_overlap_uncal") {
        array_push(rows, "Target shift (uncal): " + string(round(target_shift_ms)) + " ms");
    }
    return rows;
}

/// @function scoring_get_current_context_stats()
/// @description Build play history stats (play count, best/avg score) for the current tune and context.
/// Uses dynamic script_execute to read from event_history. Returns a default zero struct if unavailable.
/// @returns {struct}  {has_context, plays_count, best_score, avg_score}
function scoring_get_current_context_stats() {
    var out = {
        plays_count: 0,
        best_score: "-",
        avg_score: "-",
        has_context: false
    };

    var export_info_idx = asset_get_index("event_history_get_export_info");
    var load_index_idx = asset_get_index("event_history_load_tune_history_index");
    if (!script_exists(export_info_idx) || !script_exists(load_index_idx)) {
        return out;
    }

    var info = script_execute(export_info_idx);
    if (!is_struct(info)) return out;

    var tune_id = string(variable_struct_exists(info, "tune_id") ? variable_struct_get(info, "tune_id") : "");
    var player_key = string(variable_struct_exists(info, "player_id") ? variable_struct_get(info, "player_id") : "default");
    var part_key = string(variable_struct_exists(info, "part_key") ? variable_struct_get(info, "part_key") : "all");
    var bpm_key = real(variable_struct_exists(info, "bpm") ? variable_struct_get(info, "bpm") : 0);
    var swing_key = string(variable_struct_exists(info, "swing") ? variable_struct_get(info, "swing") : "");
    var context_id = tune_id + "|" + string_lower(player_key) + "|" + string(bpm_key) + "|" + swing_key + "|" + part_key;

    var history_index = script_execute(load_index_idx);
    var tunes = is_struct(history_index) && variable_struct_exists(history_index, "tunes")
        ? variable_struct_get(history_index, "tunes")
        : [];
    if (!is_array(tunes)) return out;

    for (var i = 0; i < array_length(tunes); i++) {
        var tune_entry = tunes[i];
        if (!is_struct(tune_entry)) continue;
        if (string(variable_struct_exists(tune_entry, "id") ? variable_struct_get(tune_entry, "id") : "") != tune_id) continue;

        var contexts = variable_struct_exists(tune_entry, "contexts") ? variable_struct_get(tune_entry, "contexts") : [];
        if (!is_array(contexts)) return out;

        for (var j = 0; j < array_length(contexts); j++) {
            var ctx = contexts[j];
            if (!is_struct(ctx)) continue;
            if (string(variable_struct_exists(ctx, "id") ? variable_struct_get(ctx, "id") : "") != context_id) continue;

            out.has_context = true;
            out.plays_count = max(0, floor(real(variable_struct_exists(ctx, "plays_count") ? variable_struct_get(ctx, "plays_count") : 0)));
            out.best_score = string(variable_struct_exists(ctx, "best_score") ? variable_struct_get(ctx, "best_score") : "-");

            var avg_raw = string(variable_struct_exists(ctx, "avg_score") ? variable_struct_get(ctx, "avg_score") : "");
            if (avg_raw == "") {
                var avg_real = real(variable_struct_exists(ctx, "avg_score_real") ? variable_struct_get(ctx, "avg_score_real") : -1);
                if (avg_real >= 0) avg_raw = string_format(avg_real, 0, 2);
            }
            out.avg_score = (avg_raw == "") ? "-" : avg_raw;
            return out;
        }

        return out;
    }

    return out;
}

/// @function scoring_format_optional_percent(_v)
/// @description Format optional numeric score values as integer percent text, preserving "-" for missing values.
/// @param _v Value from history stats
/// @returns {string} Formatted percent or "-"
function scoring_format_optional_percent(_v) {
    if (!is_numeric(_v) && (string(_v) == "-" || string(_v) == "")) return "-";
    var _r = real(_v);
    return (_r > 0 || string(_v) == "0") ? string(floor(clamp(_r, 0, 100))) + "%" : "-";
}

/// @function scoring_get_judge_table_rows(_measure_num, _judge_id)
/// @description Build row data for the judge results table in the scoring UI. Returns one row per active judge with score/grade/best/avg/plays fields.
/// @param {real}   [_measure_num]  Measure to focus on (-1 = overall)
/// @param {string} [_judge_id]     Judge ID (default "ms_overlap")
/// @returns {array}  Array of judge row structs {judge_id, judge_name, score, grade, best, avg, plays}
/// @reads   global.scoring_last_run (via helpers), global.timeline_state (via scoring_find_measure_result)
function scoring_get_judge_table_rows(_measure_num = -1, _judge_id = "", _part_num = -1, _nav_idx = -1, _measure_key = "") {
    var rows = [];
    var summary = scoring_get_last_run_summary();
    var context_stats = scoring_get_current_context_stats();
    if (!is_struct(summary)) return rows;

    var judge_filter = string(_judge_id);
    var registry = scoring_judge_settings_get_registry();
    if (!is_array(registry)) registry = [];

    var overall_by_judge = {};
    if (variable_global_exists("timeline_state")
        && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "score_overall_by_judge")) {
        var overall_map = variable_struct_get(global.timeline_state, "score_overall_by_judge");
        if (is_struct(overall_map)) overall_by_judge = overall_map;
    }

    var measure_num = floor(real(_measure_num));
    var part_num = floor(real(_part_num));
    var nav_idx = floor(real(_nav_idx));
    var selected_loop_window = scoring_get_review_selected_loop_window();
    var measure_key = string(_measure_key);
    if (measure_key == "" && part_num >= 1 && measure_num >= 1) {
        measure_key = scoring_measure_ref_key(part_num, measure_num, nav_idx);
    }
    var plays_text = string(variable_struct_exists(context_stats, "plays_count") ? variable_struct_get(context_stats, "plays_count") : 0);

    for (var ri = 0; ri < array_length(registry); ri++) {
        var r = registry[ri];
        if (!is_struct(r)) continue;
        if (!bool(r.enabled ?? true)) continue;

        var rid = string(r.id ?? "");
        if (rid == "") continue;
        if (judge_filter != "" && judge_filter != rid) continue;

        var run_score = variable_struct_exists(overall_by_judge, rid)
            ? real(overall_by_judge[$ rid])
            : (rid == string(variable_struct_exists(summary, "judge_id") ? variable_struct_get(summary, "judge_id") : "") ? real(variable_struct_exists(summary, "overall_score") ? variable_struct_get(summary, "overall_score") : 0) : 0);
        var display_score = run_score;
        if (is_struct(selected_loop_window) && measure_num < 1) {
            var _mr = [];
            if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
                && variable_struct_exists(global.timeline_state, "score_measure_results_by_judge")) {
                var judge_measure_map = variable_struct_get(global.timeline_state, "score_measure_results_by_judge");
                if (is_struct(judge_measure_map) && variable_struct_exists(judge_measure_map, rid)
                    && is_array(judge_measure_map[$ rid])) {
                    _mr = judge_measure_map[$ rid];
                }
            } else if (rid == string(variable_struct_exists(summary, "judge_id") ? variable_struct_get(summary, "judge_id") : "")
                && variable_struct_exists(summary, "measure_scores")
                && is_array(variable_struct_get(summary, "measure_scores"))) {
                _mr = variable_struct_get(summary, "measure_scores");
            }
            var _agg = scoring_window_aggregate_from_measure_results(
                _mr,
                scoring_struct_get_real_default(selected_loop_window, "start_ms", 0),
                scoring_struct_get_real_default(selected_loop_window, "end_ms", 0),
                rid
            );
            if (bool(_agg[$ "has_data"] ?? false)) {
                display_score = real(_agg[$ "score"] ?? display_score);
            }
        }
        if (measure_num >= 1) {
            var m_result = scoring_find_measure_result(measure_num, rid, part_num, nav_idx, measure_key);
            if (is_struct(m_result)) {
                display_score = real(variable_struct_exists(m_result, "score") ? variable_struct_get(m_result, "score") : run_score);
            }
        }

        var run_score_text = string(round(clamp(display_score, 0, 100))) + "%";
        var grade = scoring_score_to_grade(display_score, rid);

        array_push(rows, {
            judge_id: rid,
            judge_name: string(r.name ?? rid),
            score: run_score_text,
            grade: grade,
            best: scoring_format_optional_percent(variable_struct_exists(context_stats, "best_score") ? variable_struct_get(context_stats, "best_score") : "-"),
            avg: scoring_format_optional_percent(variable_struct_exists(context_stats, "avg_score") ? variable_struct_get(context_stats, "avg_score") : "-"),
            plays: plays_text
        });
    }

    return rows;
}

/// @function scoring_get_detail_popup_rows(_measure_num, _judge_id)
/// @description Build string rows for the per-measure (or overall) scoring detail popup using judge profile metadata.
/// @param {real}   [_measure_num]  Measure to report on (-1 = overall)
/// @param {string} [_judge_id]     Judge ID (default "ms_overlap")
/// @returns {array}  String rows for display
/// @reads   global.scoring_last_run, global.timeline_state (score_by_segment), global.playback_context
function scoring_get_detail_popup_rows(_measure_num = -1, _judge_id = "ms_overlap", _part_num = -1, _nav_idx = -1, _measure_key = "") {
    var rows = [];
    var judge_id = string(_judge_id);
    if (judge_id == "") judge_id = "ms_overlap";
    var judge_profile = scoring_judge_profile_get(judge_id);
    var judge_name = string(variable_struct_exists(judge_profile, "name") ? variable_struct_get(judge_profile, "name") : scoring_judge_display_name(judge_id));
    var judge_desc = string(variable_struct_exists(judge_profile, "description") ? variable_struct_get(judge_profile, "description") : "");

    var summary = scoring_get_last_run_summary();

    // In set mode, use the active segment's data as the default scope.
    var _is_set = variable_global_exists("playback_context")
        && is_struct(global.playback_context)
        && string(global.playback_context[$ "mode"] ?? "") == "set";
    var _seg_data = undefined;
    if (_is_set
        && variable_global_exists("timeline_state") && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "score_by_segment")
        && is_array(global.timeline_state.score_by_segment)) {
        var _active = floor(real(global.playback_context[$ "active_segment"] ?? 0));
        var _by_seg = global.timeline_state.score_by_segment;
        var _seg_count = array_length(_by_seg);
        if (_seg_count > 0) {
            _active = clamp(_active, 0, _seg_count - 1);
            _seg_data = _by_seg[_active];
        }
    }

    if (!is_struct(summary) && !is_struct(_seg_data)) {
        array_push(rows, "No scoring data available.");
        return rows;
    }

    // Default overall stats from segment (set mode) or flat summary (tune mode).
    var raw = {};
    var score_value = 0;
    if (is_struct(_seg_data)) {
        var _seg_raw_by_judge = variable_struct_exists(_seg_data, "raw_by_judge")
            ? variable_struct_get(_seg_data, "raw_by_judge")
            : {};
        if (is_struct(_seg_raw_by_judge) && variable_struct_exists(_seg_raw_by_judge, judge_id)) {
            raw = _seg_raw_by_judge[$ judge_id];
        } else {
            raw = _seg_data[$ "raw"] ?? {};
        }
        var _seg_overall_by_judge = variable_struct_exists(_seg_data, "overall_by_judge")
            ? variable_struct_get(_seg_data, "overall_by_judge")
            : {};
        if (is_struct(_seg_overall_by_judge) && variable_struct_exists(_seg_overall_by_judge, judge_id)) {
            score_value = real(_seg_overall_by_judge[$ judge_id]);
        } else {
            score_value = real(_seg_data[$ "overall_score"] ?? 0);
        }
    } else if (is_struct(summary)) {
        raw = variable_struct_exists(summary, "raw") ? variable_struct_get(summary, "raw") : {};
        score_value = real(variable_struct_exists(summary, "overall_score") ? variable_struct_get(summary, "overall_score") : 0);
        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
            && variable_struct_exists(global.timeline_state, "score_raw_by_judge")) {
            var raw_by_judge_map = variable_struct_get(global.timeline_state, "score_raw_by_judge");
            if (is_struct(raw_by_judge_map) && variable_struct_exists(raw_by_judge_map, judge_id)) {
                raw = raw_by_judge_map[$ judge_id];
            }
        }
        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
            && variable_struct_exists(global.timeline_state, "score_overall_by_judge")) {
            var overall_by_judge_map = variable_struct_get(global.timeline_state, "score_overall_by_judge");
            if (is_struct(overall_by_judge_map) && variable_struct_exists(overall_by_judge_map, judge_id)) {
                score_value = real(overall_by_judge_map[$ judge_id]);
            }
        }
    }
    var matching_ms = real(variable_struct_exists(raw, "matching_ms") ? variable_struct_get(raw, "matching_ms") : 0);
    var total_ms = max(1, real(variable_struct_exists(raw, "total_ms") ? variable_struct_get(raw, "total_ms") : 0));
    var expected_active_ms = real(variable_struct_exists(raw, "expected_active_ms") ? variable_struct_get(raw, "expected_active_ms") : total_ms);
    var player_active_ms = real(variable_struct_exists(raw, "player_active_ms") ? variable_struct_get(raw, "player_active_ms") : matching_ms);
    var target_shift_ms = real(variable_struct_exists(raw, "target_shift_ms") ? variable_struct_get(raw, "target_shift_ms") : 0);
    var audio_output_offset_ms = real(variable_struct_exists(raw, "audio_output_offset_ms") ? variable_struct_get(raw, "audio_output_offset_ms") : 0);
    var visual_alignment_offset_ms = real(variable_struct_exists(raw, "visual_alignment_offset_ms") ? variable_struct_get(raw, "visual_alignment_offset_ms") : 0);
    var input_capture_offset_ms = real(variable_struct_exists(raw, "input_capture_offset_ms") ? variable_struct_get(raw, "input_capture_offset_ms") : 0);
    var emb_group_count = real(variable_struct_exists(raw, "emb_group_count") ? variable_struct_get(raw, "emb_group_count") : 0);
    var emb_valid_interval_count = real(variable_struct_exists(raw, "emb_valid_interval_count") ? variable_struct_get(raw, "emb_valid_interval_count") : 0);
    var target_count = real(variable_struct_exists(raw, "target_count") ? variable_struct_get(raw, "target_count") : expected_active_ms);
    var matched_count = real(variable_struct_exists(raw, "matched_count") ? variable_struct_get(raw, "matched_count") : matching_ms);
    var miss_count = real(variable_struct_exists(raw, "miss_count") ? variable_struct_get(raw, "miss_count") : max(0, target_count - matched_count));
    var extra_player_count = real(variable_struct_exists(raw, "extra_player_count") ? variable_struct_get(raw, "extra_player_count") : 0);
    var mean_abs_delta_ms = real(variable_struct_exists(raw, "mean_abs_delta_ms") ? variable_struct_get(raw, "mean_abs_delta_ms") : 0);
    var mean_signed_delta_ms = real(variable_struct_exists(raw, "mean_signed_delta_ms") ? variable_struct_get(raw, "mean_signed_delta_ms") : 0);
    var hit_rate = real(variable_struct_exists(raw, "hit_rate") ? variable_struct_get(raw, "hit_rate") : ((target_count > 0) ? (matched_count / target_count) : 0));
    var judge_mode = string(variable_struct_exists(raw, "judge_mode") ? variable_struct_get(raw, "judge_mode") : "");
    var matching_cost = real(variable_struct_exists(raw, "matching_cost") ? variable_struct_get(raw, "matching_cost") : 0);
    var target_mode = string(variable_struct_exists(raw, "target_mode") ? variable_struct_get(raw, "target_mode") : "");

    var measure_num = floor(real(_measure_num));
    var part_num = floor(real(_part_num));
    var nav_idx = floor(real(_nav_idx));
    var selected_loop_window = scoring_get_review_selected_loop_window();
    var measure_key = string(_measure_key);
    if (measure_key == "" && part_num >= 1 && measure_num >= 1) {
        measure_key = scoring_measure_ref_key(part_num, measure_num, nav_idx);
    }
    var detail_scope = "overall";

    if (measure_num >= 1) {
        var measure_result = scoring_find_measure_result(measure_num, judge_id, part_num, nav_idx, measure_key);
        if (is_struct(measure_result)) {
            score_value = real(variable_struct_exists(measure_result, "score") ? variable_struct_get(measure_result, "score") : score_value);
            matching_ms = real(variable_struct_exists(measure_result, "matching_ms") ? variable_struct_get(measure_result, "matching_ms") : matching_ms);
            total_ms = max(1, real(variable_struct_exists(measure_result, "total_ms") ? variable_struct_get(measure_result, "total_ms") : total_ms));
            expected_active_ms = real(variable_struct_exists(measure_result, "expected_active_ms") ? variable_struct_get(measure_result, "expected_active_ms") : expected_active_ms);
            player_active_ms = real(variable_struct_exists(measure_result, "player_active_ms") ? variable_struct_get(measure_result, "player_active_ms") : player_active_ms);
            detail_scope = "measure " + string(measure_num);
        }
    } else if (is_struct(selected_loop_window)) {
        var _detail_mr = [];
        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
            && variable_struct_exists(global.timeline_state, "score_measure_results_by_judge")) {
            var detail_measure_map = variable_struct_get(global.timeline_state, "score_measure_results_by_judge");
            if (is_struct(detail_measure_map) && variable_struct_exists(detail_measure_map, judge_id)
                && is_array(detail_measure_map[$ judge_id])) {
                _detail_mr = detail_measure_map[$ judge_id];
            }
        } else if (judge_id == string(variable_struct_exists(summary, "judge_id") ? variable_struct_get(summary, "judge_id") : "")
            && variable_struct_exists(summary, "measure_scores")
            && is_array(variable_struct_get(summary, "measure_scores"))) {
            _detail_mr = variable_struct_get(summary, "measure_scores");
        }

        var _detail_agg = scoring_window_aggregate_from_measure_results(
            _detail_mr,
            scoring_struct_get_real_default(selected_loop_window, "start_ms", 0),
            scoring_struct_get_real_default(selected_loop_window, "end_ms", 0),
            judge_id
        );
        if (bool(_detail_agg[$ "has_data"] ?? false)) {
            score_value = real(_detail_agg[$ "score"] ?? score_value);
            matching_ms = real(_detail_agg[$ "matching_ms"] ?? matching_ms);
            total_ms = max(1, real(_detail_agg[$ "total_ms"] ?? total_ms));
            expected_active_ms = real(_detail_agg[$ "expected_active_ms"] ?? expected_active_ms);
            player_active_ms = real(_detail_agg[$ "player_active_ms"] ?? player_active_ms);
            detail_scope = "loop " + string(scoring_struct_get_real_default(selected_loop_window, "iteration", -1));
        }
    }

    var mismatch_ms = max(0, total_ms - matching_ms);
    var settings = scoring_ms_overlap_get_effective_settings();
    var count_rests = variable_struct_exists(settings, "count_rests") ? bool(variable_struct_get(settings, "count_rests")) : false;
    var denominator_mode = count_rests ? "total_ms" : "expected_active_ms";
    var match_ratio = (total_ms > 0) ? clamp(matching_ms / total_ms, 0, 1) : 0;
    var emb_mode = "";

    var metrics = {
        score: score_value,
        matching_ms: matching_ms,
        mismatch_ms: mismatch_ms,
        expected_active_ms: expected_active_ms,
        player_active_ms: player_active_ms,
        total_ms: total_ms,
        match_ratio: match_ratio,
        denominator_mode: denominator_mode,
        target_shift_ms: target_shift_ms,
        audio_output_offset_ms: audio_output_offset_ms,
        visual_alignment_offset_ms: visual_alignment_offset_ms,
        input_capture_offset_ms: input_capture_offset_ms,
        emb_group_count: emb_group_count,
        emb_valid_interval_count: emb_valid_interval_count,
        emb_mode: emb_mode,
        target_count: target_count,
        matched_count: matched_count,
        miss_count: miss_count,
        extra_player_count: extra_player_count,
        mean_abs_delta_ms: mean_abs_delta_ms,
        mean_signed_delta_ms: mean_signed_delta_ms,
        hit_rate: hit_rate,
        judge_mode: judge_mode,
        matching_cost: matching_cost,
        target_mode: target_mode
    };

    array_push(rows, "Judge: " + judge_name);
    if (judge_desc != "") array_push(rows, "About: " + judge_desc);
    array_push(rows, "Scope: " + detail_scope);

    var vars = variable_struct_exists(judge_profile, "variables") && is_array(variable_struct_get(judge_profile, "variables"))
        ? variable_struct_get(judge_profile, "variables")
        : [];

    var compact_order = variable_struct_exists(judge_profile, "compact_order") && is_array(variable_struct_get(judge_profile, "compact_order"))
        ? variable_struct_get(judge_profile, "compact_order")
        : [];
    var compact_limit = variable_struct_exists(judge_profile, "compact_limit")
        ? max(1, floor(real(variable_struct_get(judge_profile, "compact_limit"))))
        : 7;

    var vars_by_key = {};
    for (var vi = 0; vi < array_length(vars); vi++) {
        var cfg = vars[vi];
        if (!is_struct(cfg)) continue;
        var k = string(variable_struct_exists(cfg, "key") ? variable_struct_get(cfg, "key") : "");
        if (k == "") continue;
        vars_by_key[$ k] = cfg;
    }

    var emitted = {};
    var emitted_count = 0;

    // Emit compact priority rows first so short popup layouts show judge-specific essentials.
    for (var oi = 0; oi < array_length(compact_order); oi++) {
        if (emitted_count >= compact_limit) break;
        var ok = string(compact_order[oi]);
        if (ok == "" || !variable_struct_exists(vars_by_key, ok)) continue;
        if (!variable_struct_exists(metrics, ok)) continue;
        var ocfg = vars_by_key[$ ok];
        var oval = variable_struct_get(metrics, ok);
        var ofmt = string(variable_struct_exists(ocfg, "format") ? variable_struct_get(ocfg, "format") : "text");
        if (ofmt == "text" && string(oval) == "") continue;
        var olbl = string(variable_struct_exists(ocfg, "label") ? variable_struct_get(ocfg, "label") : ok);
        array_push(rows, scoring_detail_metric_format(olbl, oval, ofmt));
        emitted[$ ok] = true;
        emitted_count += 1;
    }

    // Emit remaining configured rows after priority rows.
    for (var vi2 = 0; vi2 < array_length(vars); vi2++) {
        var cfg2 = vars[vi2];
        if (!is_struct(cfg2)) continue;
        var key = string(variable_struct_exists(cfg2, "key") ? variable_struct_get(cfg2, "key") : "");
        if (key == "" || !variable_struct_exists(metrics, key)) continue;
        if (variable_struct_exists(emitted, key)) continue;
        var val = variable_struct_get(metrics, key);
        var fmt = string(variable_struct_exists(cfg2, "format") ? variable_struct_get(cfg2, "format") : "text");
        if (fmt == "text" && string(val) == "") continue;
        var label = string(variable_struct_exists(cfg2, "label") ? variable_struct_get(cfg2, "label") : key);
        array_push(rows, scoring_detail_metric_format(label, val, fmt));
    }

    return rows;
}

/// @function scoring_get_measure_popup_rows(_measure_num)
/// @description Delegates to scoring_get_detail_popup_rows for measure-specific popup.
/// @param {real} _measure_num  Measure number (1-based)
/// @returns {array}  String rows
function scoring_get_measure_popup_rows(_measure_num, _judge_id = "", _part_num = -1, _nav_idx = -1, _measure_key = "") {
    var judge_id = (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "score_selected_judge"))
        ? string(global.timeline_state.score_selected_judge)
        : "ms_overlap";
    if (string(_judge_id) != "") judge_id = string(_judge_id);
    return scoring_get_detail_popup_rows(_measure_num, judge_id, _part_num, _nav_idx, _measure_key);
}

/// @function scoring_get_panel_focus(_measure_num, _judge_id)
/// @description Build a panel focus struct for the scoring panel header (judge name, score %, subtitle).
/// @param {real}   [_measure_num]  Focused measure (-1 = overall)
/// @param {string} [_judge_id]     Judge ID (default "ms_overlap")
/// @returns {struct}  {judge_id, judge_name, score_value, score_percent_text, subtitle}
/// @reads   global.scoring_last_run, global.timeline_state (score_by_segment), global.playback_context
function scoring_get_panel_focus(_measure_num = -1, _judge_id = "ms_overlap", _part_num = -1, _nav_idx = -1, _measure_key = "") {
    var summary = scoring_get_last_run_summary();
    var judge_id = is_string(_judge_id) && string_length(_judge_id) > 0 ? string(_judge_id) : "ms_overlap";
    var judge_name = scoring_judge_display_name(judge_id);
    var score_value = 0;
    var subtitle = "overall";
    var selected_loop_window = scoring_get_review_selected_loop_window();

    // In set mode use the active segment's overall score for the panel default,
    // so the displayed % matches the current tune rather than the full set aggregate.
    var _is_set = variable_global_exists("playback_context")
        && is_struct(global.playback_context)
        && string(global.playback_context[$ "mode"] ?? "") == "set";
    var _seg_data = undefined;
    if (_is_set
        && variable_global_exists("timeline_state") && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "score_by_segment")
        && is_array(global.timeline_state.score_by_segment)) {
        var _active = floor(real(global.playback_context[$ "active_segment"] ?? 0));
        var _by_seg = global.timeline_state.score_by_segment;
        var _seg_count = array_length(_by_seg);
        if (_seg_count > 0) {
            _active = clamp(_active, 0, _seg_count - 1);
            _seg_data = _by_seg[_active];
        }
    }

    if (is_struct(_seg_data)) {
        var _focus_overall_by_judge = variable_struct_exists(_seg_data, "overall_by_judge")
            ? variable_struct_get(_seg_data, "overall_by_judge")
            : {};
        if (is_struct(_focus_overall_by_judge) && variable_struct_exists(_focus_overall_by_judge, judge_id)) {
            score_value = real(_focus_overall_by_judge[$ judge_id]);
        } else {
            score_value = real(_seg_data[$ "overall_score"] ?? 0);
        }
    } else if (is_struct(summary)) {
        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
            && variable_struct_exists(global.timeline_state, "score_overall_by_judge")) {
            var panel_overall_map = variable_struct_get(global.timeline_state, "score_overall_by_judge");
            if (is_struct(panel_overall_map) && variable_struct_exists(panel_overall_map, judge_id)) {
                score_value = real(panel_overall_map[$ judge_id]);
            } else {
                score_value = real(variable_struct_exists(summary, "overall_score") ? variable_struct_get(summary, "overall_score") : 0);
            }
        } else {
            score_value = real(variable_struct_exists(summary, "overall_score") ? variable_struct_get(summary, "overall_score") : 0);
        }
    }

    if (is_struct(summary) || is_struct(_seg_data)) {
        var measure_num = floor(real(_measure_num));
        var part_num = floor(real(_part_num));
        var nav_idx = floor(real(_nav_idx));
        var measure_key = string(_measure_key);
        if (measure_key == "" && part_num >= 1 && measure_num >= 1) {
            measure_key = scoring_measure_ref_key(part_num, measure_num, nav_idx);
        }
        if (measure_num >= 1) {
            var measure_result = scoring_find_measure_result(measure_num, judge_id, part_num, nav_idx, measure_key);
            if (is_struct(measure_result)) {
                score_value = real(variable_struct_exists(measure_result, "score") ? variable_struct_get(measure_result, "score") : score_value);
                subtitle = "measure " + string(measure_num);
            }
        } else if (is_struct(selected_loop_window)) {
            var _panel_mr = [];
            if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
                && variable_struct_exists(global.timeline_state, "score_measure_results_by_judge")) {
                var panel_measure_map = variable_struct_get(global.timeline_state, "score_measure_results_by_judge");
                if (is_struct(panel_measure_map) && variable_struct_exists(panel_measure_map, judge_id)
                    && is_array(panel_measure_map[$ judge_id])) {
                    _panel_mr = panel_measure_map[$ judge_id];
                }
            } else if (judge_id == string(variable_struct_exists(summary, "judge_id") ? variable_struct_get(summary, "judge_id") : "")
                && variable_struct_exists(summary, "measure_scores")
                && is_array(variable_struct_get(summary, "measure_scores"))) {
                _panel_mr = variable_struct_get(summary, "measure_scores");
            }
            var _panel_agg = scoring_window_aggregate_from_measure_results(
                _panel_mr,
                scoring_struct_get_real_default(selected_loop_window, "start_ms", 0),
                scoring_struct_get_real_default(selected_loop_window, "end_ms", 0),
                judge_id
            );
            if (bool(_panel_agg[$ "has_data"] ?? false)) {
                score_value = real(_panel_agg[$ "score"] ?? score_value);
                subtitle = "loop " + string(scoring_struct_get_real_default(selected_loop_window, "iteration", -1));
            }
        }
    }

    return {
        judge_id: judge_id,
        judge_name: judge_name,
        score_value: score_value,
        score_percent_text: string(round(clamp(score_value, 0, 100))) + "%",
        subtitle: subtitle
    };
}

/// @function scoring_profile_get_player_id(_player_id)
/// @description Resolve and sanitize player ID (alphanumeric + _ -) for use as a file path component. Falls back to global.current_player_id then "player_1".
/// @param {string} [_player_id]  Explicit player ID or undefined
/// @returns {string}  Lowercase sanitized player ID
/// @reads   global.current_player_id
function scoring_profile_get_player_id(_player_id = undefined) {
    var pid = "player_1";
    if (!is_undefined(_player_id)) pid = string(_player_id);
    else if (variable_global_exists("current_player_id")) pid = string(global.current_player_id);

    pid = string_trim(pid);
    if (pid == "") pid = "player_1";

    var safe = "";
    var n = string_length(pid);
    for (var i = 1; i <= n; i++) {
        var ch = string_copy(pid, i, 1);
        var code = ord(ch);
        var is_num = (code >= 48 && code <= 57);
        var is_upper = (code >= 65 && code <= 90);
        var is_lower = (code >= 97 && code <= 122);
        var is_ok = is_num || is_upper || is_lower || ch == "_" || ch == "-";
        safe += is_ok ? ch : "_";
    }

    if (safe == "") safe = "player_1";
    return string_lower(safe);
}

/// @function scoring_profile_get_root_folder()
/// @description Return the root config directory path ("datafiles/config").
/// @returns {string}  Root folder path
function scoring_profile_get_root_folder() {
    var config_root = scr_path("config");
    if (string_copy(config_root, string_length(config_root), 1) == "/") {
        config_root = string_copy(config_root, 1, string_length(config_root) - 1);
    }
    return config_root;
}

/// @function scoring_profile_get_player_folder(_player_id)
/// @description Return the per-player config directory path.
/// @returns {string}  Path: "datafiles/config/players/{id}"
function scoring_profile_get_player_folder(_player_id = undefined) {
    return scoring_profile_get_root_folder() + "/players/" + scoring_profile_get_player_id(_player_id);
}

/// @function scoring_profile_get_judge_settings_path(_player_id)
/// @description Return the full path to the judge_settings.json for a player.
/// @returns {string}  File path
function scoring_profile_get_judge_settings_path(_player_id = undefined) {
    return scoring_profile_get_player_folder(_player_id) + "/judge_settings.json";
}

/// @function scoring_profile_ensure_player_folder(_player_id)
/// @description Create datafiles/config, players/, and per-player directories if they don't exist.
/// @param {string} [_player_id]  Player ID or undefined
/// @returns {string}  The player folder path
function scoring_profile_ensure_player_folder(_player_id = undefined) {
    var root = scoring_profile_get_root_folder();
    if (!directory_exists(root)) directory_create(root);

    var players = root + "/players";
    if (!directory_exists(players)) directory_create(players);

    var folder = scoring_profile_get_player_folder(_player_id);
    if (!directory_exists(folder)) directory_create(folder);
    return folder;
}

/// @function scoring_json_read_struct(_filepath, _fallback)
/// @description Read and parse a JSON file from disk. Returns _fallback if file not found, empty, or invalid JSON.
/// @param {string} _filepath  File path relative to working_directory
/// @param {struct} _fallback  Return value on failure
/// @returns {struct}  Parsed struct, or _fallback
function scoring_json_read_struct(_filepath, _fallback) {
    var f = file_text_open_read(_filepath);
    if (f < 0) return _fallback;

    var raw = "";
    while (!file_text_eof(f)) {
        raw += file_text_read_string(f);
        file_text_readln(f);
    }
    file_text_close(f);

    if (string_trim(raw) == "") return _fallback;

    var parsed = undefined;
    try {
        parsed = json_parse(raw);
    } catch (e) {
        show_debug_message("WARNING: Failed to parse JSON: " + _filepath + " - " + string(e));
        return _fallback;
    }

    if (!is_struct(parsed)) return _fallback;
    return parsed;
}

/// @function scoring_json_write_struct(_filepath, _payload)
/// @description Serialize _payload to JSON and write to disk. Returns true on success.
/// @param {string} _filepath  Destination file path
/// @param {struct} _payload   Struct to serialize
/// @returns {bool}  true if write succeeded
function scoring_json_write_struct(_filepath, _payload) {
    var f = file_text_open_write(_filepath);
    if (f < 0) {
        show_debug_message("ERROR: Could not open for write: " + _filepath);
        return false;
    }
    file_text_write_string(f, json_stringify(_payload));
    file_text_close(f);
    return true;
}

/// @function scoring_judge_settings_get_store()
/// @description Return (or lazily create) global.judge_settings_store with default structure.
/// @returns {struct}  {selected_judge_id, judges: {}}
/// @reads   global.judge_settings_store
/// @writes  global.judge_settings_store (if not yet initialized)
function scoring_judge_settings_get_store() {
    if (!variable_global_exists("judge_settings_store") || !is_struct(global.judge_settings_store)) {
        global.judge_settings_store = {
            selected_judge_id: "ms_overlap",
            judges: {}
        };
    }
    if (!variable_struct_exists(global.judge_settings_store, "selected_judge_id")) {
        global.judge_settings_store.selected_judge_id = "ms_overlap";
    }
    if (!variable_struct_exists(global.judge_settings_store, "judges") || !is_struct(global.judge_settings_store.judges)) {
        global.judge_settings_store.judges = {};
    }
    return global.judge_settings_store;
}

/// @function scoring_judge_settings_get_registry()
/// @description Build the list of available judges with current settings merged from the store.
/// @returns {array}  Array of {id, name, description, enabled, settings} judge descriptors
/// @reads   global.judge_settings_store (via get_store)
function scoring_judge_settings_get_registry() {
    var store = scoring_judge_settings_get_store();
    var store_judges = is_struct(store) && variable_struct_exists(store, "judges") ? variable_struct_get(store, "judges") : undefined;
    var default_overlap_settings = {
        count_rests:     false,
        grade_a:         90,
        grade_b:         80,
        grade_c:         70,
        grade_d:         60
    };

    var overlap_shared = default_overlap_settings;
    if (is_struct(store_judges) && variable_struct_exists(store_judges, "ms_overlap")) {
        var overlap_entry = store_judges[$ "ms_overlap"];
        if (is_struct(overlap_entry) && variable_struct_exists(overlap_entry, "settings") && is_struct(variable_struct_get(overlap_entry, "settings"))) {
            overlap_shared = scoring_settings_merge(default_overlap_settings, variable_struct_get(overlap_entry, "settings"));
        }
    }

    // Clamp overlap grading thresholds to strict descending order.
    overlap_shared.grade_a = clamp(real(overlap_shared.grade_a), 51, 100);
    overlap_shared.grade_b = clamp(real(overlap_shared.grade_b), 41, overlap_shared.grade_a - 1);
    overlap_shared.grade_c = clamp(real(overlap_shared.grade_c), 31, overlap_shared.grade_b - 1);
    overlap_shared.grade_d = clamp(real(overlap_shared.grade_d), 1, overlap_shared.grade_c - 1);
    overlap_shared.count_rests = bool(overlap_shared.count_rests);

    var descriptors = [{
        id: "ms_overlap",
        name: "Matching ms calibrated",
        description: "Percent of measure milliseconds where tune and player match after scoring calibration offset.",
        bucket_id: "ms_overlap",
        settings: overlap_shared,
        default_enabled: true
    }, {
        id: "ms_overlap_uncal",
        name: "Matching ms uncal",
        description: "Percent of measure milliseconds where tune and player match with no scoring calibration offset.",
        bucket_id: "ms_overlap",
        settings: overlap_shared,
        default_enabled: true
    }];

    var out = [];
    for (var i = 0; i < array_length(descriptors); i++) {
        var d = descriptors[i];
        if (!is_struct(d)) continue;

        var enabled = bool(d.default_enabled ?? true);
        var jid = string(d.id ?? "");
        var bucket_id = string(d.bucket_id ?? jid);
        var settings_obj = scoring_settings_merge({}, d.settings);

        if (is_struct(store_judges) && variable_struct_exists(store_judges, bucket_id)) {
            var bucket_entry = store_judges[$ bucket_id];
            if (is_struct(bucket_entry) && variable_struct_exists(bucket_entry, "settings") && is_struct(variable_struct_get(bucket_entry, "settings"))) {
                settings_obj = scoring_settings_merge(settings_obj, variable_struct_get(bucket_entry, "settings"));
            }
        }
        if (is_struct(store_judges) && variable_struct_exists(store_judges, jid)) {
            var judge_entry = store_judges[$ jid];
            if (is_struct(judge_entry)) {
                if (variable_struct_exists(judge_entry, "enabled")) enabled = bool(variable_struct_get(judge_entry, "enabled"));
                if (variable_struct_exists(judge_entry, "settings") && is_struct(variable_struct_get(judge_entry, "settings"))) settings_obj = scoring_settings_merge(settings_obj, variable_struct_get(judge_entry, "settings"));
            }
        }

        array_push(out, {
            id: jid,
            name: string(d.name ?? jid),
            description: string(d.description ?? ""),
            enabled: enabled,
            settings_bucket: bucket_id,
            settings: settings_obj
        });
    }

    return out;
}

/// @function scoring_ms_overlap_get_effective_settings()
/// @description Return the active ms_overlap scoring settings struct (count_rests, grade_a/b/c/d) from the registry.
/// @returns {struct}  {count_rests, grade_a, grade_b, grade_c, grade_d}
/// @reads   global.judge_settings_store (via scoring_judge_settings_get_registry)
function scoring_ms_overlap_get_effective_settings() {
    var cfg = scoring_judge_get_effective_settings("ms_overlap");
    if (is_struct(cfg) && array_length(struct_get_names(cfg)) > 0) return cfg;
    return { count_rests: false, grade_a: 90, grade_b: 80, grade_c: 70, grade_d: 60 };
}

/// @function scoring_judge_settings_build_payload(_player_id)
/// @description Build a serializable judge_settings payload struct from current store + registry for disk export.
/// @param {string} [_player_id]  Player ID or undefined
/// @returns {struct}  {schema_version, export_type, player_id, selected_judge_id, judges: [...]}
/// @reads   global.judge_settings_store (via get_store, get_registry)
function scoring_judge_settings_build_payload(_player_id = undefined) {
    var store = scoring_judge_settings_get_store();
    var judges = scoring_judge_settings_get_registry();
    var judge_entries = [];
    var store_judges = is_struct(store) && variable_struct_exists(store, "judges") ? variable_struct_get(store, "judges") : undefined;

    for (var i = 0; i < array_length(judges); i++) {
        var j = judges[i];
        if (!is_struct(j)) continue;
        var jid = string(variable_struct_exists(j, "id") ? variable_struct_get(j, "id") : "");
        if (jid == "") continue;

        var enabled = bool(variable_struct_exists(j, "enabled") ? variable_struct_get(j, "enabled") : true);
        var settings_obj = {};

        if (is_struct(store_judges) && variable_struct_exists(store_judges, jid)) {
            var saved = store_judges[$ jid];
            if (is_struct(saved)) {
                if (variable_struct_exists(saved, "enabled")) enabled = bool(variable_struct_get(saved, "enabled"));
                if (variable_struct_exists(saved, "settings") && is_struct(variable_struct_get(saved, "settings"))) {
                    settings_obj = variable_struct_get(saved, "settings");
                }
            }
        }

        array_push(judge_entries, {
            id: jid,
            name: string(variable_struct_exists(j, "name") ? variable_struct_get(j, "name") : jid),
            enabled: enabled,
            settings: settings_obj
        });
    }

    return {
        schema_version: 1,
        export_type: "judge_settings",
        player_id: scoring_profile_get_player_id(_player_id),
        selected_judge_id: string(variable_struct_exists(store, "selected_judge_id") ? variable_struct_get(store, "selected_judge_id") : "ms_overlap"),
        judges: judge_entries
    };
}

/// @function scoring_judge_settings_save_for_player(_player_id)
/// @description Ensure player folder exists and write judge_settings.json to disk.
/// @param {string} [_player_id]  Player ID or undefined
/// @returns {bool}  True if write succeeded
function scoring_judge_settings_save_for_player(_player_id = undefined) {
    scoring_profile_ensure_player_folder(_player_id);
    var path = scoring_profile_get_judge_settings_path(_player_id);
    var payload = scoring_judge_settings_build_payload(_player_id);
    return scoring_json_write_struct(path, payload);
}

/// @function scoring_judge_settings_load_for_player(_player_id)
/// @description Load judge_settings.json from disk and populate global.judge_settings_store.
/// @param {string} [_player_id]  Player ID or undefined
/// @returns {struct}  The updated judge_settings_store
/// @writes  global.judge_settings_store
function scoring_judge_settings_load_for_player(_player_id = undefined) {
    var fallback = {
        schema_version: 1,
        export_type: "judge_settings",
        player_id: scoring_profile_get_player_id(_player_id),
        selected_judge_id: "ms_overlap",
        judges: []
    };

    var path = scoring_profile_get_judge_settings_path(_player_id);
    var data = scoring_json_read_struct(path, fallback);

    var store = scoring_judge_settings_get_store();
    store.selected_judge_id = scoring_judge_normalize_id(variable_struct_exists(data, "selected_judge_id") ? variable_struct_get(data, "selected_judge_id") : "ms_overlap");
    var store_judges = {};
    variable_struct_set(store, "judges", store_judges);

    var judges = variable_struct_exists(data, "judges") ? variable_struct_get(data, "judges") : [];
    if (is_array(judges)) {
        for (var i = 0; i < array_length(judges); i++) {
            var j = judges[i];
            if (!is_struct(j)) continue;
            var jid = string(variable_struct_exists(j, "id") ? variable_struct_get(j, "id") : "");
            if (jid == "") continue;

            var enabled = bool(variable_struct_exists(j, "enabled") ? variable_struct_get(j, "enabled") : true);
            var settings_obj = {};
            if (variable_struct_exists(j, "settings") && is_struct(variable_struct_get(j, "settings"))) {
                settings_obj = variable_struct_get(j, "settings");
            }

            store_judges[$ jid] = {
                enabled: enabled,
                settings: settings_obj
            };
        }
    }

    global.judge_settings_store = store;
    return store;
}

/// @function scoring_profile_get_app_settings_path(_player_id)
/// @description Return path to app_settings.json for the given player.
/// @returns {string}  File path
function scoring_profile_get_app_settings_path(_player_id = undefined) {
    return scoring_profile_get_player_folder(_player_id) + "/app_settings.json";
}

/// @function scoring_profile_get_tune_overrides_path(_player_id)
/// @description Return path to tune_overrides.json for the given player.
/// @returns {string}  File path
function scoring_profile_get_tune_overrides_path(_player_id = undefined) {
    return scoring_profile_get_player_folder(_player_id) + "/tune_overrides.json";
}

/// @function scoring_player_settings_build_payload(_player_id)
/// @description Build a serializable player app settings payload from current globals (MIDI devices, chanter, metronome, notebeam config).
/// @param {string} [_player_id]  Player ID or undefined
/// @returns {struct}  {schema_version, export_type, player_id, settings: {...}}
/// @reads   global.midi_input_device, global.midi_input_device_name, global.midi_input_channel, global.midi_output_device, global.midi_output_device_name, global.midi_ouput_channel, global.MIDI_chanter, global.metronome_mode, global.metronome_pattern_selection, global.metronome_volume, global.timeline_cfg
function scoring_player_settings_build_payload(_player_id = undefined) {
    var settings = {
        midi_input_device:       variable_global_exists("midi_input_device") ? real(global.midi_input_device) : 0,
        midi_input_device_name:  variable_global_exists("midi_input_device_name") ? string(global.midi_input_device_name) : "",
        midi_input_channel:      variable_global_exists("midi_input_channel") ? real(global.midi_input_channel) : 0,
        midi_output_device:      variable_global_exists("midi_output_device") ? real(global.midi_output_device) : 0,
        midi_output_device_name: variable_global_exists("midi_output_device_name") ? string(global.midi_output_device_name) : "",
        midi_output_channel:     variable_global_exists("midi_ouput_channel") ? real(global.midi_ouput_channel) : 0,
        MIDI_chanter:            variable_global_exists("MIDI_chanter") ? string(global.MIDI_chanter) : "blair",
        metronome_mode:          variable_global_exists("metronome_mode") ? real(global.metronome_mode) : 2,
        metronome_pattern:       variable_global_exists("metronome_pattern_selection") ? real(global.metronome_pattern_selection) : 0,
        metronome_volume:        variable_global_exists("metronome_volume") ? real(global.metronome_volume) : 100,
        set_bpm_percent:         variable_global_exists("player_set_bpm_percent") ? real(global.player_set_bpm_percent) : 1.0,
        notebeam_measures_ahead:  (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "measures_ahead")) ? real(global.timeline_cfg.measures_ahead) : 2.0,
        notebeam_measures_behind: (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "measures_behind")) ? real(global.timeline_cfg.measures_behind) : 1.0,
        filter_noise_ms: (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "filter_noise_ms")) ? max(0, real(global.timeline_cfg.filter_noise_ms)) : 10,
        audio_output_offset_ms: (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "audio_output_offset_ms")) ? real(global.timeline_cfg.audio_output_offset_ms) : 0,
        visual_alignment_offset_ms: (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "visual_alignment_offset_ms")) ? real(global.timeline_cfg.visual_alignment_offset_ms) : 0,
        input_capture_offset_ms: (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "input_capture_offset_ms")) ? real(global.timeline_cfg.input_capture_offset_ms) : 0
    };

    if (script_exists(asset_get_index("timing_calibration_build_settings_payload"))) {
        settings.timing_calibration = timing_calibration_build_settings_payload();
    }

    return {
        schema_version: 1,
        export_type: "player_app_settings",
        player_id: scoring_profile_get_player_id(_player_id),
        settings: settings
    };
}

/// @function scoring_player_settings_save_for_player(_player_id)
/// @description Build and write app_settings.json for the given player.
/// @returns {bool}  True if write succeeded
function scoring_player_settings_save_for_player(_player_id = undefined) {
    scoring_profile_ensure_player_folder(_player_id);
    var path = scoring_profile_get_app_settings_path(_player_id);
    var payload = scoring_player_settings_build_payload(_player_id);

    scoring_calibration_debug_log("[SAVE] path=" + path);

    var json_str = json_stringify(payload);
    var file_handle = file_text_open_write(path);
    if (file_handle < 0) {
        scoring_calibration_debug_log("[SAVE] ERROR: Could not open " + path + " for writing");
        return false;
    }

    file_text_write_string(file_handle, json_str);
    file_text_close(file_handle);
    
    return true;
}

/// @function scoring_player_settings_resolve_midi_input_index(_saved_name, _saved_index)
/// @description Find the current MIDI input device index by matching saved device name; falls back to saved index.
/// @returns {real}  Resolved device index (0-based, clamped to available count)
function scoring_player_settings_resolve_midi_input_index(_saved_name, _saved_index) {
    var count = midi_input_device_count();
    if (count <= 0) return 0;

    var wanted = string_trim(string(_saved_name));
    if (wanted != "") {
        for (var i = 0; i < count; i++) {
            if (string(midi_input_device_name(i)) == wanted) return i;
        }
    }

    return clamp(floor(real(_saved_index)), 0, count - 1);
}

/// @function scoring_player_settings_resolve_midi_output_index(_saved_name, _saved_index)
/// @description Find the current MIDI output device index by matching saved device name; falls back to saved index.
/// @returns {real}  Resolved device index (0-based, clamped to available count)
function scoring_player_settings_resolve_midi_output_index(_saved_name, _saved_index) {
    var count = midi_output_device_count();
    if (count <= 0) return 0;

    var wanted = string_trim(string(_saved_name));
    if (wanted != "") {
        for (var i = 0; i < count; i++) {
            if (string(midi_output_device_name(i)) == wanted) return i;
        }
    }

    return clamp(floor(real(_saved_index)), 0, count - 1);
}

/// @function scoring_player_settings_load_for_player(_player_id)
/// @description Load app_settings.json, retain the configured output identity, and write player settings to globals.
/// @param {string} [_player_id]  Player ID or undefined
/// @returns {bool}  true
/// @reads player app settings, MIDI device lists
/// @writes global.midi_output_readiness, global.midi_input_device, global.midi_input_device_name, global.midi_output_device, global.midi_output_device_name, global.midi_input_channel, global.midi_ouput_channel, global.MIDI_chanter, global.metronome_mode, global.metronome_pattern_selection, global.metronome_volume, global.timeline_cfg
/// @objects none
/// @callers obj_game_controller Create, scr_select_player
function scoring_player_settings_load_for_player(_player_id = undefined) {
    var fallback = {
        schema_version: 1,
        export_type: "player_app_settings",
        player_id: scoring_profile_get_player_id(_player_id),
        settings: {}
    };

    var path = scoring_profile_get_app_settings_path(_player_id);
    var data = scoring_json_read_struct(path, fallback);
    var s = variable_struct_exists(data, "settings") && is_struct(variable_struct_get(data, "settings")) ? variable_struct_get(data, "settings") : {};

    var in_idx_saved = real(variable_struct_exists(s, "midi_input_device") ? s[$ "midi_input_device"] : (variable_global_exists("midi_input_device") ? global.midi_input_device : 0));
    var in_name_saved = string(variable_struct_exists(s, "midi_input_device_name") ? s[$ "midi_input_device_name"] : "");
    var out_idx_saved = real(variable_struct_exists(s, "midi_output_device") ? s[$ "midi_output_device"] : (variable_global_exists("midi_output_device") ? global.midi_output_device : 0));
    var out_name_saved = string(variable_struct_exists(s, "midi_output_device_name") ? s[$ "midi_output_device_name"] : "");
    
    scoring_calibration_debug_log("[LOAD_MIDI] Saved: in='" + in_name_saved + "' out='" + out_name_saved + "'");

    if (midi_input_device_count() > 0) {
        global.midi_input_device = scoring_player_settings_resolve_midi_input_index(in_name_saved, in_idx_saved);
        global.midi_input_device_name = midi_input_device_name(global.midi_input_device);
    } else {
        global.midi_input_device = 0;
        global.midi_input_device_name = "no MIDI input devices found";
    }

    if (midi_output_device_count() > 0) {
        global.midi_output_device = scoring_player_settings_resolve_midi_output_index(out_name_saved, out_idx_saved);
        global.midi_output_device_name = midi_output_device_name(global.midi_output_device);
    } else {
        global.midi_output_device = 0;
        global.midi_output_device_name = "no MIDI output devices found";
    }
    if (variable_global_exists("midi_output_readiness") && is_struct(global.midi_output_readiness)) {
        var wanted_output = string_trim(out_name_saved);
        global.midi_output_readiness.configured_name = (wanted_output != "" && wanted_output != "not selected"
            && wanted_output != "no MIDI output devices found") ? wanted_output : global.midi_output_device_name;
    }
    
    scoring_calibration_debug_log("[LOAD_MIDI] Resolved: in='" + global.midi_input_device_name + "' out='" + global.midi_output_device_name + "'");
    scoring_calibration_debug_log("[LOAD_MIDI] MIDI_chanter='" + (global.MIDI_chanter ?? "MISSING") + "'");

    global.midi_input_channel = real(variable_struct_exists(s, "midi_input_channel") ? s[$ "midi_input_channel"] : (variable_global_exists("midi_input_channel") ? global.midi_input_channel : 0));
    global.midi_ouput_channel = real(variable_struct_exists(s, "midi_output_channel") ? s[$ "midi_output_channel"] : (variable_global_exists("midi_ouput_channel") ? global.midi_ouput_channel : 0));
    global.metronome_mode = floor(real(variable_struct_exists(s, "metronome_mode") ? s[$ "metronome_mode"] : (variable_global_exists("metronome_mode") ? global.metronome_mode : 2)));
    global.metronome_pattern_selection = floor(real(variable_struct_exists(s, "metronome_pattern") ? s[$ "metronome_pattern"] : (variable_global_exists("metronome_pattern_selection") ? global.metronome_pattern_selection : 0)));
    global.metronome_volume = floor(real(variable_struct_exists(s, "metronome_volume") ? s[$ "metronome_volume"] : (variable_global_exists("metronome_volume") ? global.metronome_volume : 100)));
    global.player_set_bpm_percent = clamp(real(variable_struct_exists(s, "set_bpm_percent") ? s[$ "set_bpm_percent"] : (variable_global_exists("player_set_bpm_percent") ? global.player_set_bpm_percent : 1.0)), 0.5, 2.0);

    if (variable_struct_exists(s, "MIDI_chanter")) {
        global.MIDI_chanter = string(s[$ "MIDI_chanter"]);
    }

    if (script_exists(asset_get_index("gv_ensure_timeline_cfg_defaults"))) {
        var _cfg = gv_ensure_timeline_cfg_defaults();
        if (variable_struct_exists(s, "notebeam_measures_ahead"))  variable_struct_set(_cfg, "measures_ahead",  max(0.25, real(s[$ "notebeam_measures_ahead"])));
        if (variable_struct_exists(s, "notebeam_measures_behind")) variable_struct_set(_cfg, "measures_behind", max(0.25, real(s[$ "notebeam_measures_behind"])));
        if (variable_struct_exists(s, "filter_noise_ms")) variable_struct_set(_cfg, "filter_noise_ms", max(0, real(s[$ "filter_noise_ms"])));
        // NOTE: Do NOT set timing offsets from top-level fields here — let timing_calibration_hydrate_from_settings() be the authoritative source
        // if (variable_struct_exists(s, "audio_output_offset_ms")) variable_struct_set(_cfg, "audio_output_offset_ms", real(s[$ "audio_output_offset_ms"]));
        // if (variable_struct_exists(s, "visual_alignment_offset_ms")) variable_struct_set(_cfg, "visual_alignment_offset_ms", real(s[$ "visual_alignment_offset_ms"]));
        // if (variable_struct_exists(s, "input_capture_offset_ms")) variable_struct_set(_cfg, "input_capture_offset_ms", real(s[$ "input_capture_offset_ms"]));
        // if (variable_struct_exists(s, "scoring_compare_offset_ms")) variable_struct_set(_cfg, "scoring_compare_offset_ms", real(s[$ "scoring_compare_offset_ms"]));
    }

    if (script_exists(asset_get_index("timing_calibration_hydrate_from_settings"))) {
        var _hydrate_ok = timing_calibration_hydrate_from_settings(s);
        scoring_calibration_debug_log("[STARTUP_RESULT] hydrate returned " + string(_hydrate_ok));
    }

    var picker = instance_find(obj_tune_picker, 0);
    if (picker != noone) {
        scr_tune_picker_set_instance_var(picker, "_sb_set_bpm_percent", global.player_set_bpm_percent);
    }

    return true;
}

/// @function scoring_tune_override_key(_tune_filename, _tune_uid)
/// @description Derive a stable UID key when available, otherwise use the legacy lowercase filename key.
/// @param {string} [_tune_filename] Optional explicit path; falls back to current tune/set.
/// @param {string} [_tune_uid] Canonical tune UID, preferred over filename.
/// @returns {string} UID key or legacy filename key, or "".
/// @reads global.current_tune_filename, global.current_tune_uid, global.current_set, global.current_set_item_index
/// @writes none
/// @objects none
/// @callers per-player tune preference load, resolve, save, apply, and workbench paths
function scoring_tune_override_key(_tune_filename = undefined, _tune_uid = undefined) {
    var uid = string_trim(string(_tune_uid ?? ""));
    if (uid == "" && is_undefined(_tune_uid) && is_undefined(_tune_filename)
        && variable_global_exists("current_tune_uid")) {
        uid = string_trim(string(global.current_tune_uid));
    }
    if (uid != "") return "uid:" + string_lower(uid);

    var source = "";
    if (!is_undefined(_tune_filename)) {
        source = string(_tune_filename);
    } else if (variable_global_exists("current_tune_filename")) {
        source = string(global.current_tune_filename);
    } else if (variable_global_exists("current_set") && is_array(global.current_set)) {
        var idx = variable_global_exists("current_set_item_index") ? floor(real(global.current_set_item_index)) : -1;
        if (idx >= 0 && idx < array_length(global.current_set) && is_struct(global.current_set[idx])) {
            source = string(global.current_set[idx][$ "tune_filename"] ?? "");
        }
    }

    source = string_trim(source);
    if (source == "") return "";

    source = string_replace_all(source, "\\", "/");
    var last_sep = 0;
    var n = string_length(source);
    for (var i = 1; i <= n; i++) {
        if (string_copy(source, i, 1) == "/") last_sep = i;
    }
    if (last_sep > 0 && last_sep < n) source = string_copy(source, last_sep + 1, n - last_sep);

    return string_lower(source);
}

/// @function scoring_tune_overrides_resolve_for_tune(_tune_filename, _tune_uid)
/// @description Find a player preference by UID and migrate a matching legacy filename entry on first use.
/// @param {string} _tune_filename Tune artifact path or filename.
/// @param {string} _tune_uid Canonical tune UID.
/// @returns {struct|undefined} Preference values, or undefined when none exist.
/// @reads global.player_tune_overrides
/// @writes global.player_tune_overrides and the current player's tune_overrides.json on migration.
/// @objects none
/// @callers scoring_tune_override_apply_current, scoring_tune_overrides_save_for_tune, scr_tune_workbench_get_player_settings
function scoring_tune_overrides_resolve_for_tune(_tune_filename, _tune_uid)
{
    var _store = scoring_tune_overrides_get_store();
    var _uid_key = scoring_tune_override_key(_tune_filename, _tune_uid);
    if (_uid_key != "" && variable_struct_exists(_store, _uid_key)) return _store[$ _uid_key];

    var _legacy_key = scoring_tune_override_key(_tune_filename, "");
    if (_legacy_key == "" || !variable_struct_exists(_store, _legacy_key)) return undefined;

    var _legacy = _store[$ _legacy_key];
    if (!is_struct(_legacy)) return undefined;
    if (_uid_key != "" && _uid_key != _legacy_key) {
        _store[$ _uid_key] = variable_clone(_legacy);
        global.player_tune_overrides = _store;
        if (!scoring_tune_overrides_save_for_player()) {
            show_debug_message("[TUNE-OVERRIDE] Legacy preference migration could not be persisted for " + _uid_key);
        }
    }
    return _legacy;
}

/// @function scoring_tune_overrides_save_for_tune(_tune_filename, _tune_uid, _values)
/// @description Save per-player BPM, swing, and grace preferences without changing active runtime tune state.
/// @param {string} _tune_filename Tune artifact path or filename.
/// @param {string} _tune_uid Canonical tune UID.
/// @param {struct} _values Preference fields to update.
/// @returns {bool} True when the preference store was persisted.
/// @reads global.player_tune_overrides
/// @writes global.player_tune_overrides and the current player's tune_overrides.json.
/// @objects none
/// @callers scr_tune_workbench_handle_detail_click
function scoring_tune_overrides_save_for_tune(_tune_filename, _tune_uid, _values)
{
    if (!is_struct(_values)) {
        show_debug_message("[TUNE-OVERRIDE] Cannot save preferences: values must be a struct.");
        return false;
    }
    var _key = scoring_tune_override_key(_tune_filename, _tune_uid);
    if (_key == "") {
        show_debug_message("[TUNE-OVERRIDE] Cannot save preferences without a tune identity.");
        return false;
    }

    var _existing = scoring_tune_overrides_resolve_for_tune(_tune_filename, _tune_uid);
    var _override = is_struct(_existing) ? variable_clone(_existing) : {
        bpm: 120,
        swing_mult: 0,
        gracenote_override_ms: 0,
        notebeam_measures_ahead: 2.0,
        notebeam_measures_behind: 1.0
    };
    var _fields = ["bpm", "swing_mult", "gracenote_override_ms"];
    for (var _i = 0; _i < array_length(_fields); _i++) {
        var _field = _fields[_i];
        if (variable_struct_exists(_values, _field)) {
            _override[$ _field] = real(variable_struct_get(_values, _field));
        }
    }

    var _store = scoring_tune_overrides_get_store();
    _store[$ _key] = _override;
    global.player_tune_overrides = _store;
    return scoring_tune_overrides_save_for_player();
}

/// @function scoring_tune_overrides_get_store()
/// @description Return (or lazily create) global.player_tune_overrides.
/// @returns {struct}  Map of tune_key → {bpm, swing_mult, gracenote_override_ms}
/// @reads   global.player_tune_overrides
/// @writes  global.player_tune_overrides (if not initialized)
function scoring_tune_overrides_get_store() {
    if (!variable_global_exists("player_tune_overrides") || !is_struct(global.player_tune_overrides)) {
        global.player_tune_overrides = {};
    }
    return global.player_tune_overrides;
}

/// @function scoring_tune_overrides_save_for_player(_player_id)
/// @description Write current tune override store to tune_overrides.json for the given player.
/// @returns {bool}  True if write succeeded
function scoring_tune_overrides_save_for_player(_player_id = undefined) {
    scoring_profile_ensure_player_folder(_player_id);
    var path = scoring_profile_get_tune_overrides_path(_player_id);
    var store = scoring_tune_overrides_get_store();

    var overrides = [];
    var keys = variable_struct_get_names(store);
    for (var i = 0; i < array_length(keys); i++) {
        var key = string(keys[i]);
        if (!variable_struct_exists(store, key)) continue;
        var ov = store[$ key];
        if (!is_struct(ov)) continue;

        array_push(overrides, {
            tune_key: key,
            bpm: real(ov[$ "bpm"] ?? 120),
            swing_mult: real(ov[$ "swing_mult"] ?? 0),
            gracenote_override_ms: real(ov[$ "gracenote_override_ms"] ?? 0),
            notebeam_measures_ahead: real(ov[$ "notebeam_measures_ahead"] ?? 2.0),
            notebeam_measures_behind: real(ov[$ "notebeam_measures_behind"] ?? 1.0)
        });
    }

    var payload = {
        schema_version: 1,
        export_type: "tune_overrides",
        player_id: scoring_profile_get_player_id(_player_id),
        overrides: overrides
    };

    return scoring_json_write_struct(path, payload);
}

/// @function scoring_tune_overrides_load_for_player(_player_id)
/// @description Load tune_overrides.json for the player and populate global.player_tune_overrides.
/// @param {string} [_player_id]  Player ID or undefined
/// @returns {struct}  The updated player_tune_overrides store
/// @writes  global.player_tune_overrides
function scoring_tune_overrides_load_for_player(_player_id = undefined) {
    var fallback = {
        schema_version: 1,
        export_type: "tune_overrides",
        player_id: scoring_profile_get_player_id(_player_id),
        overrides: []
    };

    var path = scoring_profile_get_tune_overrides_path(_player_id);
    var data = scoring_json_read_struct(path, fallback);

    var store = {};
    var list = variable_struct_exists(data, "overrides") ? data[$ "overrides"] : [];
    if (is_array(list)) {
        for (var i = 0; i < array_length(list); i++) {
            var ov = list[i];
            if (!is_struct(ov)) continue;
            var key = scoring_tune_override_key(string(ov[$ "tune_key"] ?? ""));
            if (key == "") continue;
            store[$ key] = {
                bpm: real(ov[$ "bpm"] ?? 120),
                swing_mult: real(ov[$ "swing_mult"] ?? 0),
                gracenote_override_ms: real(ov[$ "gracenote_override_ms"] ?? 0),
                notebeam_measures_ahead: real(ov[$ "notebeam_measures_ahead"] ?? 2.0),
                notebeam_measures_behind: real(ov[$ "notebeam_measures_behind"] ?? 1.0)
            };
        }
    }

    global.player_tune_overrides = store;
    return store;
}

/// @function scoring_tune_override_apply_current(_tune_filename, _tune_uid)
/// @description Apply the stored per-tune override (bpm/swing/gracenote/notebeam zoom) for the given tune to runtime globals.
/// @param {string} [_tune_filename]  Tune path; falls back to current tune
/// @param {string} [_tune_uid] Canonical tune UID.
/// @returns {bool}  true if override found and applied, false if not found
/// @reads   global.player_tune_overrides (via get_store)
/// @writes  global.current_tune_filename, global.current_bpm, global.swing_mult, global.gracenote_override_ms, global.timeline_cfg.measures_ahead/measures_behind
/// @objects none
/// @callers single-tune load flow, player switch
function scoring_tune_override_apply_current(_tune_filename = undefined, _tune_uid = undefined) {
    var filename_key = scoring_tune_override_key(_tune_filename, "");
    var uid = string_trim(string(_tune_uid ?? ""));
    if (uid == "" && is_undefined(_tune_filename) && variable_global_exists("current_tune_uid")) {
        uid = string_trim(string(global.current_tune_uid));
    }
    var key = scoring_tune_override_key(_tune_filename, uid);
    if (key == "") return false;

    if (filename_key != "") global.current_tune_filename = filename_key;
    var ov = (uid != "")
        ? scoring_tune_overrides_resolve_for_tune(_tune_filename, uid)
        : (variable_struct_exists(scoring_tune_overrides_get_store(), key)
            ? scoring_tune_overrides_get_store()[$ key] : undefined);
    if (!is_struct(ov)) return false;

    if (variable_struct_exists(ov, "bpm")) global.current_bpm = real(ov[$ "bpm"]);
    if (variable_struct_exists(ov, "swing_mult")) global.swing_mult = real(ov[$ "swing_mult"]);
    if (variable_struct_exists(ov, "gracenote_override_ms")) global.gracenote_override_ms = real(ov[$ "gracenote_override_ms"]);

    var _ensure_cfg_idx = asset_get_index("gv_ensure_timeline_cfg_defaults");
    if (script_exists(_ensure_cfg_idx)) {
        var _cfg = script_execute(_ensure_cfg_idx);
        if (is_struct(_cfg)) {
            if (variable_struct_exists(ov, "notebeam_measures_ahead")) {
                variable_struct_set(_cfg, "measures_ahead", max(0.25, real(ov[$ "notebeam_measures_ahead"])));
            }
            if (variable_struct_exists(ov, "notebeam_measures_behind")) {
                variable_struct_set(_cfg, "measures_behind", max(0.25, real(ov[$ "notebeam_measures_behind"])));
            }
        }
    }

    var _sync_zoom_idx = asset_get_index("gv_notebeam_sync_window_from_cfg");
    if (script_exists(_sync_zoom_idx)) {
        script_execute(_sync_zoom_idx);
    }

    return true;
}

/// @function scoring_tune_override_save_current(_tune_filename, _tune_uid)
/// @description Save current runtime bpm/swing/gracenote/notebeam zoom globals into the tune override store and write to disk.
/// @param {string} [_tune_filename]  Tune path; falls back to current tune
/// @param {string} [_tune_uid] Canonical tune UID.
/// @returns {bool}  true if saved successfully
/// @reads   global.current_bpm, global.swing_mult, global.gracenote_override_ms, global.timeline_cfg.measures_ahead/measures_behind
/// @writes  global.current_tune_filename, global.player_tune_overrides (via store)
/// @objects none
/// @callers tune settings +/- handlers, notebeam zoom button
function scoring_tune_override_save_current(_tune_filename = undefined, _tune_uid = undefined) {
    var filename_key = scoring_tune_override_key(_tune_filename, "");
    var uid = string_trim(string(_tune_uid ?? ""));
    if (uid == "" && is_undefined(_tune_filename) && variable_global_exists("current_tune_uid")) {
        uid = string_trim(string(global.current_tune_uid));
    }
    var key = scoring_tune_override_key(_tune_filename, uid);
    if (key == "") return false;

    if (filename_key != "") global.current_tune_filename = filename_key;

    var store = scoring_tune_overrides_get_store();
    var _cfg = (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg))
        ? global.timeline_cfg
        : {};
    store[$ key] = {
        bpm: variable_global_exists("current_bpm") ? real(global.current_bpm) : 120,
        swing_mult: variable_global_exists("swing_mult") ? real(global.swing_mult) : 0,
        gracenote_override_ms: variable_global_exists("gracenote_override_ms") ? real(global.gracenote_override_ms) : 0,
        notebeam_measures_ahead: variable_struct_exists(_cfg, "measures_ahead") ? real(_cfg[$ "measures_ahead"]) : 2.0,
        notebeam_measures_behind: variable_struct_exists(_cfg, "measures_behind") ? real(_cfg[$ "measures_behind"]) : 1.0
    };
    global.player_tune_overrides = store;
    return scoring_tune_overrides_save_for_player();
}

/// @function scoring_judge_settings_ensure_state()
/// @description Lazily initialize global.judge_settings_ui_state and sync selected_judge_id from store.
/// @reads   global.judge_settings_store (via get_store)
/// @writes  global.judge_settings_ui_state
function scoring_judge_settings_ensure_state() {
    if (!variable_global_exists("judge_settings_ui_state") || !is_struct(global.judge_settings_ui_state)) {
        global.judge_settings_ui_state = {
            selected_index: 0,
            hover_index: -1,
            selected_measure: -1,
            selected_judge_id: "ms_overlap"
        };
    }

    if (!variable_struct_exists(global.judge_settings_ui_state, "selected_index")) {
        global.judge_settings_ui_state.selected_index = 0;
    }
    if (!variable_struct_exists(global.judge_settings_ui_state, "hover_index")) {
        global.judge_settings_ui_state.hover_index = -1;
    }
    if (!variable_struct_exists(global.judge_settings_ui_state, "selected_measure")) {
        global.judge_settings_ui_state.selected_measure = -1;
    }
    if (!variable_struct_exists(global.judge_settings_ui_state, "selected_judge_id")) {
        global.judge_settings_ui_state.selected_judge_id = "ms_overlap";
    }

    var _rows = scoring_judge_settings_get_ui_rows();
    var _store = scoring_judge_settings_get_store();

    if (is_struct(_store) && variable_struct_exists(_store, "selected_judge_id")) {
        global.judge_settings_ui_state.selected_judge_id = string(_store.selected_judge_id);
    }

    if (array_length(_rows) > 0) {
        var _selected_id = string(global.judge_settings_ui_state.selected_judge_id);
        var _match_index = -1;
        for (var i = 0; i < array_length(_rows); i++) {
            var _row = _rows[i];
            if (!is_struct(_row)) continue;
            if (string(variable_struct_get(_row, "judge_id")) == _selected_id) {
                _match_index = i;
                break;
            }
        }

        if (_match_index < 0) {
            _match_index = clamp(floor(real(global.judge_settings_ui_state.selected_index)), 0, array_length(_rows) - 1);
        }

        global.judge_settings_ui_state.selected_index = _match_index;
        global.judge_settings_ui_state.selected_judge_id = string(variable_struct_get(_rows[_match_index], "judge_id"));
        _store.selected_judge_id = global.judge_settings_ui_state.selected_judge_id;
    } else if (string(global.judge_settings_ui_state.selected_judge_id) == "") {
        global.judge_settings_ui_state.selected_judge_id = "ms_overlap";
    }

    return global.judge_settings_ui_state;
}

function scoring_judge_settings_get_ui_rows() {
    var _rows = [];
    var _registry = scoring_judge_settings_get_registry();
    if (!is_array(_registry)) return _rows;

    for (var i = 0; i < array_length(_registry); i++) {
        var _j = _registry[i];
        if (!is_struct(_j)) continue;

        var _jid = string(variable_struct_exists(_j, "id") ? variable_struct_get(_j, "id") : "");
        if (_jid == "") continue;

        var _jname = string(variable_struct_exists(_j, "name") ? variable_struct_get(_j, "name") : _jid);
        var _desc = string(variable_struct_exists(_j, "description") ? variable_struct_get(_j, "description") : "");
        var _enabled = bool(variable_struct_exists(_j, "enabled") ? variable_struct_get(_j, "enabled") : true);
        var _settings = (variable_struct_exists(_j, "settings") && is_struct(variable_struct_get(_j, "settings")))
            ? variable_struct_get(_j, "settings")
            : {};

        array_push(_rows, {
            judge_id: _jid,
            judge_name: _jname,
            description: _desc,
            enabled: _enabled,
            settings: _settings
        });
    }

    return _rows;
}

/// @function scoring_judge_settings_draw_list_canvas(_x1, _y1, _x2, _y2)
/// @description Draw the judge settings list panel (judge tiles with name, description, enabled toggle) within the given canvas bounds.
/// @param {real} _x1  Left edge
/// @param {real} _y1  Top edge
/// @param {real} _x2  Right edge
/// @param {real} _y2  Bottom edge
/// @reads   global.judge_settings_ui_state (via scoring_judge_settings_ensure_state)
function scoring_judge_settings_draw_list_canvas(_x1, _y1, _x2, _y2) {
    var _state = scoring_judge_settings_ensure_state();
    var _rows = scoring_judge_settings_get_ui_rows();

    var _w = max(1, _x2 - _x1);
    var _h = max(1, _y2 - _y1);
    var _pad = 8;
    var _title_scale = 0.84;
    var _body_scale = 0.66;

    var _prev_font = draw_get_font();
    var _prev_col = draw_get_color();
    var _prev_alpha = draw_get_alpha();
    var _prev_halign = draw_get_halign();
    var _prev_valign = draw_get_valign();

    draw_set_alpha(0.90);
    draw_set_color(make_color_rgb(26, 33, 42));
    draw_rectangle(_x1, _y1, _x2, _y2, false);

    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
    draw_set_alpha(1);
    draw_set_color(make_color_rgb(236, 236, 236));
    draw_set_font(fnt_setting);
    draw_text_transformed(_x1 + _pad, _y1 + _pad, "Judges", _title_scale, _title_scale, 0);

    var _body_line_h = max(9, floor(string_height("Ag") * _body_scale) + 2);
    var _row_h = max(16, _body_line_h + 6);
    var _rows_y0 = _y1 + _pad + max(18, floor(string_height("Judges") * _title_scale)) + 4;

    if (!is_array(_rows) || array_length(_rows) <= 0) {
        draw_set_color(make_color_rgb(196, 196, 196));
        draw_text_transformed(_x1 + _pad, _rows_y0, "No judges configured.", _body_scale, _body_scale, 0);
        draw_set_font(_prev_font);
        draw_set_color(_prev_col);
        draw_set_alpha(_prev_alpha);
        draw_set_halign(_prev_halign);
        draw_set_valign(_prev_valign);
        return;
    }

    var _selected = clamp(floor(real(_state.selected_index)), 0, array_length(_rows) - 1);
    _state.selected_index = _selected;

    for (var i = 0; i < array_length(_rows); i++) {
        var _row = _rows[i];
        if (!is_struct(_row)) continue;

        var _ry = _rows_y0 + (i * _row_h);
        if (_ry + _row_h > _y1 + _h - _pad) break;

        if (i == _selected) {
            draw_set_alpha(0.65);
            draw_set_color(make_color_rgb(68, 102, 148));
            draw_rectangle(_x1 + 4, _ry - 2, _x2 - 4, _ry + _row_h - 4, false);
            draw_set_alpha(1);
        }

        draw_set_color(make_color_rgb(236, 236, 236));
        var _name = string(variable_struct_exists(_row, "judge_name") ? variable_struct_get(_row, "judge_name") : "Judge");
        var _status = bool(variable_struct_exists(_row, "enabled") ? variable_struct_get(_row, "enabled") : true)
            ? "On"
            : "Off";
        var _text_y = _ry + max(2, floor((_row_h - _body_line_h) * 0.5));
        draw_text_transformed(_x1 + _pad, _text_y, _name, _body_scale, _body_scale, 0);
        var _status_w = string_width(_status) * _body_scale;
        draw_text_transformed((_x1 + _w - _pad) - _status_w, _text_y, _status, _body_scale, _body_scale, 0);
    }

    var _selected_row = _rows[_selected];
    if (is_struct(_selected_row) && variable_struct_exists(_selected_row, "judge_id")) {
        _state.selected_judge_id = string(variable_struct_get(_selected_row, "judge_id"));
    }

    draw_set_font(_prev_font);
    draw_set_color(_prev_col);
    draw_set_alpha(_prev_alpha);
    draw_set_halign(_prev_halign);
    draw_set_valign(_prev_valign);
}

/// @function scoring_judge_settings_draw_detail_canvas(_x1, _y1, _x2, _y2)
/// @description Draw the detail panel for the selected judge (settings fields, save button, current context stats).
/// @param {real} _x1  Left edge
/// @param {real} _y1  Top edge
/// @param {real} _x2  Right edge
/// @param {real} _y2  Bottom edge
/// @reads   global.judge_settings_ui_state (via scoring_judge_settings_ensure_state), global.judge_settings_store
function scoring_judge_settings_draw_detail_canvas(_x1, _y1, _x2, _y2) {
    var _state = scoring_judge_settings_ensure_state();
    var _rows = scoring_judge_settings_get_ui_rows();

    var _prev_font = draw_get_font();
    var _prev_col = draw_get_color();
    var _prev_alpha = draw_get_alpha();
    var _prev_halign = draw_get_halign();
    var _prev_valign = draw_get_valign();

    var _title_scale = 0.84;
    var _body_scale = 0.66;

    draw_set_alpha(0.90);
    draw_set_color(make_color_rgb(24, 28, 34));
    draw_rectangle(_x1, _y1, _x2, _y2, false);

    var _pad = 8;
    var _line_h = max(9, floor(string_height("Ag") * _body_scale) + 2);
    var _y = _y1 + _pad;

    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
    draw_set_alpha(1);
    draw_set_font(fnt_setting);
    draw_set_color(make_color_rgb(236, 236, 236));
    draw_text_transformed(_x1 + _pad, _y, "Judge Details", _title_scale, _title_scale, 0);
    _y += max(18, floor(string_height("Judge Details") * _title_scale)) + 4;

    if (!is_array(_rows) || array_length(_rows) <= 0) {
        draw_set_color(make_color_rgb(196, 196, 196));
        draw_text_transformed(_x1 + _pad, _y, "No judge selected.", _body_scale, _body_scale, 0);
    } else {
        var _selected = clamp(floor(real(_state.selected_index)), 0, array_length(_rows) - 1);
        var _row = _rows[_selected];

        var _name = string(variable_struct_exists(_row, "judge_name") ? variable_struct_get(_row, "judge_name") : "Judge");
        var _desc = string(variable_struct_exists(_row, "description") ? variable_struct_get(_row, "description") : "");
        var _settings = (variable_struct_exists(_row, "settings") && is_struct(variable_struct_get(_row, "settings")))
            ? variable_struct_get(_row, "settings")
            : {};

        draw_set_color(make_color_rgb(236, 236, 236));
        draw_text_transformed(_x1 + _pad, _y, _name, _title_scale, _title_scale, 0);
        _y += max(16, floor(string_height(_name) * _title_scale)) + 4;

        draw_set_color(make_color_rgb(200, 200, 200));
        var _wrap_w = max(40, (_x2 - _x1) - (_pad * 2));
        draw_text_ext_transformed(_x1 + _pad, _y, _desc, _line_h + 1, _wrap_w / _body_scale, _body_scale, _body_scale, 0);
        var _desc_h = string_height_ext(_desc, _line_h + 1, _wrap_w / _body_scale) * _body_scale;
        _y += max(24, floor(_desc_h)) + 6;

        draw_set_color(make_color_rgb(90, 100, 114));
        draw_line(_x1 + _pad, _y, _x2 - _pad, _y);
        _y += 10;

        draw_set_color(make_color_rgb(236, 236, 236));
        draw_text_transformed(_x1 + _pad, _y, "Settings", _title_scale, _title_scale, 0);
        _y += max(16, floor(string_height("Settings") * _title_scale)) + 4;

        // Rebuild setting hitboxes each draw call.
        if (!variable_struct_exists(_state, "setting_hitboxes")) _state.setting_hitboxes = [];
        _state.setting_hitboxes = [];

        // Read live effective settings (store values merged with defaults).
        var _jid = string(variable_struct_exists(_row, "judge_id") ? variable_struct_get(_row, "judge_id") : "ms_overlap");
        var _cfg = scoring_judge_get_effective_settings(_jid);
        var _setting_defs = scoring_judge_get_setting_defs(_jid);

        var _row_h = max(22, _line_h + 8);
        var _ctrl_w = 90;
        var _cx     = _x2 - _pad - _ctrl_w;

        for (var si = 0; si < array_length(_setting_defs); si++) {
            var _def  = _setting_defs[si];
            var _key  = string(_def[$ "key"]);
            var _lbl  = string(_def[$ "label"]);
            var _type = string(_def[$ "type"]);
            var _step = real(_def[$ "step"]);
            var _val  = _cfg[$ _key];

            if (_y + _row_h > _y2 - _pad) break;

            var _row_y = _y + (_row_h - floor(string_height("Ag") * _body_scale)) * 0.5;
            var _by1   = _y + 3;
            var _by2   = _y + _row_h - 3;
            var _bmy   = (_by1 + _by2) * 0.5;

            draw_set_valign(fa_top);
            draw_set_color(make_color_rgb(216, 216, 216));
            draw_text_transformed(_x1 + _pad, _row_y, _lbl, _body_scale, _body_scale, 0);

            if (_type == "bool") {
                var _bx1  = _cx;
                var _bx2  = _x2 - _pad;
                var _is_on = bool(_val);
                draw_set_color(_is_on ? make_color_rgb(66, 148, 82) : make_color_rgb(72, 72, 90));
                draw_rectangle(_bx1, _by1, _bx2, _by2, false);
                draw_set_color(make_color_rgb(180, 190, 200));
                draw_rectangle(_bx1, _by1, _bx2, _by2, true);
                draw_set_color(c_white);
                draw_set_halign(fa_center);
                draw_text_transformed((_bx1 + _bx2) * 0.5, _bmy - floor(string_height("Ag") * _body_scale) * 0.5,
                    _is_on ? "On" : "Off", _body_scale, _body_scale, 0);
                draw_set_halign(fa_left);

                array_push(_state.setting_hitboxes, { x1: _bx1, y1: _by1, x2: _bx2, y2: _by2, action: "toggle", key: _key, step: _step });

            } else {
                var _bw      = 16;
                var _ddec_x1 = _cx;
                var _ddec_x2 = _cx + _bw;
                var _dec_x1  = _cx + _bw;
                var _dec_x2  = _cx + _bw * 2;
                var _inc_x1  = _x2 - _pad - _bw * 2;
                var _inc_x2  = _x2 - _pad - _bw;
                var _iinc_x1 = _x2 - _pad - _bw;
                var _iinc_x2 = _x2 - _pad;

                // Outer double-left (<<) — big step: same sprite as inner, adjacent pair forms <<
                draw_sprite_stretched_ext(spr_arrow_left, 0, _ddec_x1 + 2, _by1 + 2, (_ddec_x2 - _ddec_x1) - 4, (_by2 - _by1) - 4, c_white, 1);

                // Inner single-left (<) — step 1
                draw_sprite_stretched_ext(spr_arrow_left, 0, _dec_x1 + 2, _by1 + 2, (_dec_x2 - _dec_x1) - 4, (_by2 - _by1) - 4, c_white, 1);

                // Value
                var _ty = _bmy - floor(string_height("Ag") * _body_scale) * 0.5;
                draw_set_color(make_color_rgb(236, 236, 236));
                draw_set_halign(fa_center);
                draw_text_transformed((_dec_x2 + _inc_x1) * 0.5, _ty, string(floor(real(_val))), _body_scale, _body_scale, 0);
                draw_set_halign(fa_left);

                // Inner single-right (>) — step 1
                draw_sprite_stretched_ext(spr_arrow_right, 0, _inc_x1 + 2, _by1 + 2, (_inc_x2 - _inc_x1) - 4, (_by2 - _by1) - 4, c_white, 1);

                // Outer double-right (>>) — big step: same sprite as inner, adjacent pair forms >>
                draw_sprite_stretched_ext(spr_arrow_right, 0, _iinc_x1 + 2, _by1 + 2, (_iinc_x2 - _iinc_x1) - 4, (_by2 - _by1) - 4, c_white, 1);

                array_push(_state.setting_hitboxes, { x1: _ddec_x1, y1: _by1, x2: _ddec_x2, y2: _by2, action: "dec", key: _key, step: _step });
                array_push(_state.setting_hitboxes, { x1: _dec_x1,  y1: _by1, x2: _dec_x2,  y2: _by2, action: "dec", key: _key, step: 1 });
                array_push(_state.setting_hitboxes, { x1: _inc_x1,  y1: _by1, x2: _inc_x2,  y2: _by2, action: "inc", key: _key, step: 1 });
                array_push(_state.setting_hitboxes, { x1: _iinc_x1, y1: _by1, x2: _iinc_x2, y2: _by2, action: "inc", key: _key, step: _step });
            }

            _y += _row_h;
        }
    }

    draw_set_font(_prev_font);
    draw_set_color(_prev_col);
    draw_set_alpha(_prev_alpha);
    draw_set_halign(_prev_halign);
    draw_set_valign(_prev_valign);
}

/// @function scoring_judge_settings_handle_list_click(_mx, _my, _x1, _y1, _x2, _y2)
/// @description Handle mouse click on the judge settings list panel. Updates selected judge in global.judge_settings_ui_state and global.judge_settings_store.
/// @param {real} _mx,_my  Mouse coordinates
/// @param {real} _x1,_y1,_x2,_y2  Canvas bounds
/// @returns {bool}  true if a hit was detected
/// @reads   global.judge_settings_ui_state
/// @writes  global.judge_settings_ui_state, global.judge_settings_store (selected_judge_id)
function scoring_judge_settings_handle_list_click(_mx, _my, _x1, _y1, _x2, _y2) {
    var _state = scoring_judge_settings_ensure_state();
    var _rows = scoring_judge_settings_get_ui_rows();
    if (!is_array(_rows) || array_length(_rows) <= 0) return false;

    if (_mx < _x1 || _mx > _x2 || _my < _y1 || _my > _y2) return false;

    var _pad = 8;
    var _row_h = 26;
    var _header_h = 28;
    var _list_top = _y1 + _pad + _header_h;
    if (_my < _list_top) return false;

    var _row_idx = floor((_my - _list_top) / _row_h);
    if (_row_idx < 0 || _row_idx >= array_length(_rows)) return false;

    _state.selected_index = _row_idx;
    var _row = _rows[_row_idx];
    if (is_struct(_row) && variable_struct_exists(_row, "judge_id")) {
        _state.selected_judge_id = string(variable_struct_get(_row, "judge_id"));
    }

    var _store = scoring_judge_settings_get_store();
    if (is_struct(_store)) {
        _store.selected_judge_id = _state.selected_judge_id;
        global.judge_settings_store = _store;
    }

    return true;
}

/// @function scoring_judge_settings_handle_list_scroll(_delta, _mx, _my, _x1, _y1, _x2, _y2)
/// @description Handle mouse scroll on the judge settings list. Scrolls list view if pointer is within canvas bounds.
/// @param {real} _delta  Scroll delta
/// @param {real} _mx,_my  Mouse coordinates
/// @param {real} _x1,_y1,_x2,_y2  Canvas bounds
/// @returns {bool}  true if scroll consumed
function scoring_judge_settings_handle_list_scroll(_delta, _mx, _my, _x1, _y1, _x2, _y2) {
    var _rows = scoring_judge_settings_get_ui_rows();
    if (!is_array(_rows) || array_length(_rows) <= 0) return false;
    if (_mx < _x1 || _mx > _x2 || _my < _y1 || _my > _y2) return false;

    var _state = scoring_judge_settings_ensure_state();
    var _step = 0;
    if (_delta < 0) _step = -1;
    if (_delta > 0) _step = 1;
    if (_step == 0) return false;

    var _cur = clamp(floor(real(_state.selected_index)), 0, array_length(_rows) - 1);
    var _next = clamp(_cur + _step, 0, array_length(_rows) - 1);
    if (_next == _cur) return false;

    _state.selected_index = _next;
    var _row = _rows[_next];
    if (is_struct(_row) && variable_struct_exists(_row, "judge_id")) {
        _state.selected_judge_id = string(variable_struct_get(_row, "judge_id"));
    }

    var _store = scoring_judge_settings_get_store();
    if (is_struct(_store)) {
        _store.selected_judge_id = _state.selected_judge_id;
        global.judge_settings_store = _store;
    }

    return true;
}

function scoring_judge_settings_handle_detail_click(_mx, _my, _x1, _y1, _x2, _y2) {
    if (_mx < _x1 || _mx > _x2 || _my < _y1 || _my > _y2) return false;
    var _state = scoring_judge_settings_ensure_state();
    if (!variable_struct_exists(_state, "setting_hitboxes") || !is_array(variable_struct_get(_state, "setting_hitboxes"))
        || array_length(variable_struct_get(_state, "setting_hitboxes")) == 0) return true;
    var _hitboxes = variable_struct_get(_state, "setting_hitboxes");

    for (var i = 0; i < array_length(_hitboxes); i++) {
        var _hb = _hitboxes[i];
        if (_mx < real(_hb.x1) || _mx > real(_hb.x2) || _my < real(_hb.y1) || _my > real(_hb.y2)) continue;

        var _action = string(_hb[$ "action"]);
        var _key    = string(_hb[$ "key"]);
        var _step   = real(_hb[$ "step"]);

        var _store = scoring_judge_settings_get_store();
        if (!is_struct(_store)) return true;
        if (!variable_struct_exists(_store, "judges") || !is_struct(_store.judges)) _store.judges = {};

        var _selected_jid = string(_state.selected_judge_id ?? "ms_overlap");
        if (_selected_jid == "") _selected_jid = "ms_overlap";
        var _bucket_id = scoring_judge_settings_get_bucket_id(_selected_jid);
        if (_bucket_id == "") _bucket_id = _selected_jid;

        if (!variable_struct_exists(_store.judges, _bucket_id)) {
            _store.judges[$ _bucket_id] = { enabled: true, settings: {} };
        }
        if (!variable_struct_exists(_store.judges, _selected_jid)) {
            _store.judges[$ _selected_jid] = { enabled: true, settings: {} };
        }
        var _judge = _store.judges[$ _bucket_id];
        if (!variable_struct_exists(_judge, "settings") || !is_struct(_judge.settings)) _judge.settings = {};
        var _s = _judge.settings;

        // Read current effective value (defaults merged in).
        var _cfg = scoring_judge_get_effective_settings(_selected_jid);
        var _cur = variable_struct_exists(_cfg, _key) ? variable_struct_get(_cfg, _key) : undefined;
        var _new_val = _cur;

        switch (_action) {
            case "toggle": _new_val = !bool(_cur); break;
            case "dec":    _new_val = real(_cur) - _step; break;
            case "inc":    _new_val = real(_cur) + _step; break;
        }

        if (string_pos("on_beat", _selected_jid) == 1) {
            switch (_key) {
                case "onbeat_center_ms":
                    _new_val = clamp(floor(real(_new_val)), 0, 120);
                    break;
                case "onbeat_grade_a_ms":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "onbeat_center_ms", 0)), 220);
                    break;
                case "onbeat_grade_b_ms":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "onbeat_grade_a_ms", 0)), 220);
                    break;
                case "onbeat_grade_c_ms":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "onbeat_grade_b_ms", 0)), 220);
                    break;
                case "onbeat_grade_d_ms":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "onbeat_grade_c_ms", 0)), 220);
                    break;
                case "onbeat_miss_ms":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "onbeat_grade_d_ms", 0)), 260);
                    break;
                case "onbeat_match_window_ms":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "onbeat_miss_ms", 0)), 320);
                    break;
                case "grace_anchor_lead_ms":
                    _new_val = clamp(floor(real(_new_val)), 20, 500);
                    break;
            }
        } else {
            // Clamp and enforce grade ordering (A > B > C > D > 0).
            switch (_key) {
                case "count_rests":
                    _new_val = bool(_new_val);
                    break;
                case "grade_a":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "grade_b", 0)) + 1, 100);
                    break;
                case "grade_b":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "grade_c", 0)) + 1, real(scoring_struct_get_real_default(_cfg, "grade_a", 0)) - 1);
                    break;
                case "grade_c":
                    _new_val = clamp(floor(real(_new_val)), real(scoring_struct_get_real_default(_cfg, "grade_d", 0)) + 1, real(scoring_struct_get_real_default(_cfg, "grade_b", 0)) - 1);
                    break;
                case "grade_d":
                    _new_val = clamp(floor(real(_new_val)), 1, real(scoring_struct_get_real_default(_cfg, "grade_c", 0)) - 1);
                    break;
            }
        }

        _s[$ _key] = _new_val;
        _store.judges[$ _bucket_id] = _judge;
        global.judge_settings_store = _store;
        scoring_judge_settings_save_for_player();
        return true;
    }

    return true;
}

// ---------------------------------------------------------------------------
// Loop Session Scoring Overview
// ---------------------------------------------------------------------------

/// @function scoring_loop_overview_ensure_state()
/// @description Return (and lazily initialise) the loop score overview UI state struct.
/// @returns {struct}  {scroll_row: real}
/// @reads   global.loop_score_overview_ui_state
/// @writes  global.loop_score_overview_ui_state
function scoring_loop_overview_ensure_state() {
    if (!variable_global_exists("loop_score_overview_ui_state")
        || !is_struct(global.loop_score_overview_ui_state)) {
        global.loop_score_overview_ui_state = {
            scroll_row: 0,
            selected_iteration: -1
        };
    }
    if (!variable_struct_exists(global.loop_score_overview_ui_state, "scroll_row")) {
        global.loop_score_overview_ui_state.scroll_row = 0;
    }
    if (!variable_struct_exists(global.loop_score_overview_ui_state, "selected_iteration")) {
        global.loop_score_overview_ui_state.selected_iteration = -1;
    }
    return global.loop_score_overview_ui_state;
}

/// @function scoring_loop_overview_select_iteration(_iteration, _focus_playhead)
/// @description Persist selected loop iteration and projection window for post-play UI (tune structure + notebeam context).
/// @param {real} _iteration Iteration number (>0)
/// @param {bool} _focus_playhead If true, moves review playhead to selected window start.
/// @returns {bool} True when selection was applied.
/// @reads global.timeline_state.loop_iteration_scores
/// @writes global.loop_score_overview_ui_state.selected_iteration, global.timeline_state.review_selected_loop_iteration, global.timeline_state.review_selected_loop_window, global.timeline_state.playhead_ms
function scoring_loop_overview_select_iteration(_iteration, _focus_playhead = true) {
    if (!variable_global_exists("timeline_state") || !is_struct(global.timeline_state)) return false;
    if (!variable_struct_exists(global.timeline_state, "loop_iteration_scores")
        || !is_array(global.timeline_state.loop_iteration_scores)) return false;

    var _scores = global.timeline_state.loop_iteration_scores;
    var _want = floor(real(_iteration));
    if (_want <= 0) return false;

    var _found = undefined;
    for (var _i = 0; _i < array_length(_scores); _i++) {
        var _row = _scores[_i];
        if (!is_struct(_row)) continue;
        var _it = floor(real(_row[$ "iteration"] ?? -1));
        if (_it != _want) continue;
        _found = _row;
        break;
    }
    if (!is_struct(_found)) return false;

    var _state = scoring_loop_overview_ensure_state();
    _state.selected_iteration = _want;

    var _win_start = real(_found[$ "start_ms"] ?? 0);
    var _win_end = real(_found[$ "end_ms"] ?? _win_start);
    global.timeline_state.review_selected_loop_iteration = _want;
    global.timeline_state.review_selected_loop_window = {
        iteration: _want,
        start_ms: _win_start,
        end_ms: _win_end
    };

    if (_focus_playhead) {
        global.timeline_state.playhead_ms = _win_start;
        var _sync_idx = asset_get_index("gv_sync_now_line_display");
        if (script_exists(_sync_idx)) {
            script_execute(_sync_idx);
        }
    }
    return true;
}

/// @function scoring_build_loop_iteration_scores()
/// @description Compute a per-loop-iteration overall score from EVENT_HISTORY + timeline_state spans.
///              Stores results in global.timeline_state.loop_iteration_scores.
/// @returns {array}  Array of {iteration, score, grade, start_ms, end_ms} structs
/// @reads   global.EVENT_HISTORY, global.EVENT_RUNTIME_PLAYER, global.EVENT_RUNTIME_PLANNED, global.timeline_state (planned_spans, review_full_trace, player_in, measure_nav_entries)
/// @writes  global.timeline_state.loop_iteration_scores
function scoring_build_loop_iteration_scores() {
    var out = [];

    if (!variable_global_exists("timeline_state") || !is_struct(global.timeline_state)) return out;

    var eh_effective_idx = asset_get_index("event_history_get_effective_events");
    if (!script_exists(eh_effective_idx)) return out;

    var _hist = script_execute(eh_effective_idx);
    if (!is_array(_hist) || array_length(_hist) <= 0) return out;

    // --- Build per-iteration time windows from game events ---
    var win_map    = {};  // key = string(iter) -> {start_ms, end_ms}
    var iter_order = [];
    var _hn   = array_length(_hist);
    for (var i = 0; i < _hn; i++) {
        var ev = _hist[i];
        if (!is_struct(ev)) continue;
        var _iter = floor(real(variable_struct_exists(ev, "loop_iteration") ? ev[$ "loop_iteration"] : 0));
        if (_iter <= 0) continue;
        var _src = string(variable_struct_exists(ev, "source") ? ev[$ "source"] : "");
        if (_src != "game") continue;
        var _exp = real(variable_struct_exists(ev, "expected_time_ms") ? ev[$ "expected_time_ms"] : 0);

        var _k = string(_iter);
        if (!variable_struct_exists(win_map, _k)) {
            win_map[$ _k] = { start_ms: _exp, end_ms: _exp };
            array_push(iter_order, _iter);
        } else {
            var _w = win_map[$ _k];
            if (_exp < _w.start_ms) _w.start_ms = _exp;
            if (_exp > _w.end_ms)   _w.end_ms   = _exp;
        }
    }

    if (array_length(iter_order) <= 0) {
        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
            global.timeline_state.loop_iteration_scores = out;
            global.timeline_state.review_selected_loop_iteration = -1;
            global.timeline_state.review_selected_loop_window = { iteration: -1, start_ms: 0, end_ms: 0 };
        }
        return out;
    }

    // Sort iterations ascending
    array_sort(iter_order, function(_a, _b) { return _a - _b; });

    // --- Get shared spans and settings ---
    var planned_spans = variable_struct_exists(global.timeline_state, "planned_spans")
        ? variable_struct_get(global.timeline_state, "planned_spans") : [];
    var player_spans  = [];
    if (variable_struct_exists(global.timeline_state, "review_full_trace")
        && is_array(variable_struct_get(global.timeline_state, "review_full_trace"))
        && array_length(variable_struct_get(global.timeline_state, "review_full_trace")) > 0) {
        player_spans = variable_struct_get(global.timeline_state, "review_full_trace");
    } else if (variable_struct_exists(global.timeline_state, "player_in")
        && is_array(variable_struct_get(global.timeline_state, "player_in"))) {
        player_spans = variable_struct_get(global.timeline_state, "player_in");
    }

    // Scoring offset removed from calibration model (must keep feedback honest)

    var _settings = scoring_ms_overlap_get_effective_settings();
    var _count_rests = bool(variable_struct_exists(_settings, "count_rests") ? variable_struct_get(_settings, "count_rests") : false);
    var all_measures = scoring_measure_entries_from_timeline();

    // --- Score each iteration ---
    for (var ii = 0; ii < array_length(iter_order); ii++) {
        var _iter = iter_order[ii];
        var _k = string(_iter);
        if (!variable_struct_exists(win_map, _k)) continue;
        var _win = win_map[$ _k];
        var _s_ms = real(_win.start_ms);
        var _e_ms = real(_win.end_ms);
        if (_e_ms <= _s_ms + 1) continue;

        var _planned = scoring_filter_spans_in_window(planned_spans, _s_ms, _e_ms);
        var _player  = scoring_filter_spans_in_window(player_spans,  _s_ms, _e_ms);

        // Filter measure entries to this iteration's time window
        var _iter_measures = [];
        for (var mi = 0; mi < array_length(all_measures); mi++) {
            var me = all_measures[mi];
            if (!is_struct(me)) continue;
            var me_s = real(me[$ "start_ms"] ?? 0);
            var me_e = real(me[$ "end_ms"]   ?? me_s);
            // Include measure if it overlaps the iteration window
            if (me_e > _s_ms && me_s < _e_ms) {
                // Clamp the entry to the iteration window
                var me_clamped = {
                    measure:   me[$ "measure"]  ?? -1,
                    part:      me[$ "part"]     ?? 1,
                    start_ms:  max(me_s, _s_ms),
                    end_ms:    min(me_e, _e_ms)
                };
                array_push(_iter_measures, me_clamped);
            }
        }

        var _total = 0;
        var _match = 0;
        var _exp   = 0;

        if (array_length(_iter_measures) > 0) {
            for (var _mj = 0; _mj < array_length(_iter_measures); _mj++) {
                var _me2 = _iter_measures[_mj];
                var _ms2 = scoring_score_measure_ms_overlap(_me2, _planned, _player, _settings);
                _total += real(_ms2[$ "total_ms"]            ?? 0);
                _match += real(_ms2[$ "matching_ms"]         ?? 0);
                _exp   += real(_ms2[$ "expected_active_ms"]  ?? 0);
            }
        } else {
            // Fallback: raw window overlap (no measure boundaries available)
            var _raw_total = _e_ms - _s_ms;
            var _raw_match = 0;
            // Accumulate player time that overlaps planned spans in window
            for (var _fpi = 0; _fpi < array_length(_player); _fpi++) {
                var _fps = _player[_fpi];
                if (!is_struct(_fps)) continue;
                var _fps1 = max(real(_fps[$ "start_ms"] ?? 0), _s_ms);
                var _fps2 = min(real(_fps[$ "end_ms"]   ?? _fps1), _e_ms);
                for (var _fqi = 0; _fqi < array_length(_planned); _fqi++) {
                    var _fpl = _planned[_fqi];
                    if (!is_struct(_fpl)) continue;
                    var _fpl1 = max(real(_fpl[$ "start_ms"] ?? 0), _s_ms);
                    var _fpl2 = min(real(_fpl[$ "end_ms"]   ?? _fpl1), _e_ms);
                    if (real(_fpl[$ "lane_idx"] ?? -999) != real(_fps[$ "lane_idx"] ?? -998)) continue;
                    var _fov = max(0, min(_fps2, _fpl2) - max(_fps1, _fpl1));
                    _raw_match += _fov;
                }
            }
            _total = _raw_total;
            _match = _raw_match;
            _exp   = _raw_total;
        }

        var _denom = _count_rests ? max(1, _total) : max(1, _exp);
        var _score = clamp((_match / _denom) * 100, 0, 100);
        var _grade = scoring_score_to_grade(_score);

        array_push(out, {
            iteration: _iter,
            score:     _score,
            grade:     _grade,
            start_ms:  _s_ms,
            end_ms:    _e_ms
        });
    }

    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
        global.timeline_state.loop_iteration_scores = out;
    }

    // Post-play default selection policy: latest loop iteration.
    if (array_length(out) > 0) {
        var _last = out[array_length(out) - 1];
        if (is_struct(_last)) {
            var _last_it = floor(real(_last[$ "iteration"] ?? -1));
            if (_last_it > 0) {
                scoring_loop_overview_select_iteration(_last_it, false);
            }
        }
    }
    return out;
}

/// @function scoring_loop_overview_handle_click(_mx, _my, _bx1, _by1, _bx2, _by2)
/// @description Handle left-click selection inside the loop score overview rows.
/// @returns {bool} True when click selected a row.
/// @reads global.timeline_state.loop_iteration_scores
/// @writes global.loop_score_overview_ui_state.selected_iteration, global.timeline_state.review_selected_loop_iteration, global.timeline_state.review_selected_loop_window, global.timeline_state.playhead_ms
function scoring_loop_overview_handle_click(_mx, _my, _bx1, _by1, _bx2, _by2) {
    if (_mx < _bx1 || _mx > _bx2 || _my < _by1 || _my > _by2) return false;
    if (!variable_global_exists("timeline_state") || !is_struct(global.timeline_state)) return false;
    if (!variable_struct_exists(global.timeline_state, "loop_iteration_scores")
        || !is_array(global.timeline_state.loop_iteration_scores)) return false;

    if (variable_struct_exists(global.timeline_state, "loop_score_row_hitboxes")
        && is_array(global.timeline_state.loop_score_row_hitboxes)) {
        var _hitboxes = global.timeline_state.loop_score_row_hitboxes;
        for (var _hi = 0; _hi < array_length(_hitboxes); _hi++) {
            var _hb = _hitboxes[_hi];
            if (!is_struct(_hb)) continue;
            var _hx1 = real(_hb[$ "x1"] ?? -1);
            var _hy1 = real(_hb[$ "y1"] ?? -1);
            var _hx2 = real(_hb[$ "x2"] ?? -1);
            var _hy2 = real(_hb[$ "y2"] ?? -1);
            if (_mx < _hx1 || _mx > _hx2 || _my < _hy1 || _my > _hy2) continue;
            var _hit_iter = floor(real(_hb[$ "iteration"] ?? -1));
            if (_hit_iter > 0) {
                return scoring_loop_overview_select_iteration(_hit_iter, true);
            }
        }
    }

    var _scores = global.timeline_state.loop_iteration_scores;
    var _n_iters = array_length(_scores);
    if (_n_iters <= 0) return false;

    var _state = scoring_loop_overview_ensure_state();
    var _w = max(1, _bx2 - _bx1);
    var _h = max(1, _by2 - _by1);
    var _pad = 8;
    var _t_scl = 0.84;
    var _b_scl = 0.70;
    var _title_h = max(18, floor(string_height("Ag") * _t_scl)) + 4;
    var _header_h = max(14, floor(string_height("Ag") * _b_scl)) + 4;
    var _row_h = max(18, floor(string_height("Ag") * _b_scl)) + 6;
    var _content_y0 = _by1 + _pad + _title_h + _header_h;
    var _visible_rows = max(1, floor((_by2 - _content_y0 - _pad) / _row_h));
    var _max_scroll = max(0, _n_iters - _visible_rows);
    var _scroll = clamp(floor(real(variable_struct_exists(_state, "scroll_row") ? variable_struct_get(_state, "scroll_row") : 0)), 0, _max_scroll);

    if (_my < _content_y0 || _my > (_by2 - _pad)) return false;
    var _row_local = floor((_my - _content_y0) / _row_h);
    if (_row_local < 0 || _row_local >= _visible_rows) return false;

    var _idx = _scroll + _row_local;
    if (_idx < 0 || _idx >= _n_iters) return false;
    var _entry = _scores[_idx];
    if (!is_struct(_entry)) return false;

    var _iter = floor(real(_entry[$ "iteration"] ?? -1));
    if (_iter <= 0) return false;
    return scoring_loop_overview_select_iteration(_iter, true);
}

/// @function scoring_loop_overview_handle_scroll(_delta, _mx, _my, _bx1, _by1, _bx2, _by2)
/// @description Handle mouse-wheel scroll inside the loop score overview canvas. Advances scroll_row.
/// @param {real} _delta   +1 = scroll down, -1 = scroll up
/// @param {real} _mx      Mouse X (unused but reserved for bounds check)
/// @param {real} _my      Mouse Y
/// @param {real} _bx1     Canvas bbox left
/// @param {real} _by1     Canvas bbox top
/// @param {real} _bx2     Canvas bbox right
/// @param {real} _by2     Canvas bbox bottom
/// @reads   global.timeline_state.loop_iteration_scores
/// @writes  global.loop_score_overview_ui_state.scroll_row
function scoring_loop_overview_handle_scroll(_delta, _mx, _my, _bx1, _by1, _bx2, _by2) {
    if (_mx < _bx1 || _mx > _bx2 || _my < _by1 || _my > _by2) return;

    var _state = scoring_loop_overview_ensure_state();
    var _scores = (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "loop_iteration_scores"))
        ? global.timeline_state.loop_iteration_scores : [];
    var _n_rows = is_array(_scores) ? array_length(_scores) : 0;

    var _row_h = 22;
    var _view_h = max(1, _by2 - _by1) - 48;  // approx header height
    var _visible = max(1, floor(_view_h / _row_h));
    var _max_scroll = max(0, _n_rows - _visible);

    _state.scroll_row = clamp(floor(real(_state.scroll_row)) + _delta, 0, _max_scroll);
}

/// @function scoring_loop_overview_draw_canvas(_x1, _y1, _x2, _y2)
/// @description Draw the loop score overview matrix: rows = loop iterations, columns = judges.
/// @param {real} _x1  Canvas left
/// @param {real} _y1  Canvas top
/// @param {real} _x2  Canvas right
/// @param {real} _y2  Canvas bottom
/// @reads   global.timeline_state.loop_iteration_scores, global.loop_score_overview_ui_state
function scoring_loop_overview_draw_canvas(_x1, _y1, _x2, _y2) {
    var _prev_font   = draw_get_font();
    var _prev_col    = draw_get_color();
    var _prev_alpha  = draw_get_alpha();
    var _prev_halign = draw_get_halign();
    var _prev_valign = draw_get_valign();

    var _w = max(1, _x2 - _x1);
    var _h = max(1, _y2 - _y1);
    var _pad   = 8;
    var _t_scl = 0.84;   // title scale
    var _b_scl = 0.70;   // body scale

    draw_set_alpha(0.92);
    draw_set_color(make_color_rgb(20, 24, 30));
    draw_rectangle(_x1, _y1, _x2, _y2, false);
    draw_set_alpha(1);

    draw_set_font(fnt_setting);
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);

    var _state = scoring_loop_overview_ensure_state();
    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
        global.timeline_state.loop_score_row_hitboxes = [];
    }

    // Fetch loop iteration scores
    var _scores = [];
    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "loop_iteration_scores")) {
        _scores = global.timeline_state.loop_iteration_scores;
    }
    if (!is_array(_scores)) _scores = [];
    var _n_iters = array_length(_scores);

    // Column definitions: keep judge naming consistent with the scoring table window.
    var _judge_name = "MS Overlap";
    if (is_undefined(scoring_get_judge_table_rows) == false) {
        var _judge_rows = scoring_get_judge_table_rows(-1, "ms_overlap");
        if (is_array(_judge_rows) && array_length(_judge_rows) > 0 && is_struct(_judge_rows[0])) {
            var _row_name = string(_judge_rows[0][$ "judge_name"] ?? "");
            if (string_length(_row_name) > 0) _judge_name = _row_name;
        }
    }
    var _judges = [{ id: "ms_overlap", name: _judge_name }];
    var _n_judges = array_length(_judges);

    // Layout
    var _title_h   = max(18, floor(string_height("Ag") * _t_scl)) + 4;
    var _header_h  = max(14, floor(string_height("Ag") * _b_scl)) + 4;
    var _row_h     = max(18, floor(string_height("Ag") * _b_scl)) + 6;
    var _loop_col_w = 52;   // width of "Loop #" column
    var _judge_col_w = max(80, floor((_w - _loop_col_w - _pad * 2) / _n_judges));

    var _content_y0 = _y1 + _pad + _title_h + _header_h;

    var _visible_rows = max(1, floor((_y2 - _content_y0 - _pad) / _row_h));
    var _max_scroll   = max(0, _n_iters - _visible_rows);
    _state.scroll_row = clamp(floor(real(_state.scroll_row)), 0, _max_scroll);
    var _scroll = _state.scroll_row;

    // --- Title ---
    draw_set_color(make_color_rgb(236, 236, 236));
    draw_text_transformed(_x1 + _pad, _y1 + _pad, "Loop Scores", _t_scl, _t_scl, 0);

    if (_n_iters <= 0) {
        draw_set_color(make_color_rgb(160, 160, 160));
        draw_text_transformed(_x1 + _pad, _y1 + _pad + _title_h + 4, "No loop data yet.", _b_scl, _b_scl, 0);
        draw_set_font(_prev_font); draw_set_color(_prev_col);
        draw_set_alpha(_prev_alpha); draw_set_halign(_prev_halign);
        draw_set_valign(_prev_valign);
        return;
    }

    // --- Column header row ---
    var _hdr_y = _y1 + _pad + _title_h;
    draw_set_color(make_color_rgb(56, 62, 72));
    draw_rectangle(_x1 + _pad, _hdr_y, _x2 - _pad, _hdr_y + _header_h, false);

    draw_set_color(make_color_rgb(190, 190, 190));
    draw_text_transformed(_x1 + _pad + 2, _hdr_y + 2, "Loop", _b_scl, _b_scl, 0);
    for (var ji = 0; ji < _n_judges; ji++) {
        var _jx = _x1 + _pad + _loop_col_w + ji * _judge_col_w;
        draw_set_halign(fa_center);
        draw_text_transformed(_jx + floor(_judge_col_w * 0.5), _hdr_y + 2, string(_judges[ji].name), _b_scl, _b_scl, 0);
        draw_set_halign(fa_left);
    }

    // Divider
    draw_set_color(make_color_rgb(74, 74, 82));
    draw_line(_x1 + _pad, _hdr_y + _header_h, _x2 - _pad, _hdr_y + _header_h);

    // --- Data rows ---
    for (var ri = 0; ri < _visible_rows; ri++) {
        var _data_idx = ri + _scroll;
        if (_data_idx >= _n_iters) break;

        var _entry = _scores[_data_idx];
        if (!is_struct(_entry)) continue;
        var _score_val = real(_entry[$ "score"] ?? 0);
        var _grade_str = string(_entry[$ "grade"] ?? "-");
        var _iter_num  = floor(real(_entry[$ "iteration"] ?? (_data_idx + 1)));

        var _row_y = _content_y0 + ri * _row_h;
        var _row_bg = (_data_idx mod 2 == 0)
            ? make_color_rgb(28, 33, 40)
            : make_color_rgb(34, 39, 48);

        var _selected_it = floor(real(variable_struct_exists(_state, "selected_iteration") ? variable_struct_get(_state, "selected_iteration") : -1));
        var _is_selected_row = (_selected_it > 0) && (_iter_num == _selected_it);
        if (_is_selected_row) {
            _row_bg = make_color_rgb(52, 62, 84);
        }
        draw_set_alpha(0.80);
        draw_set_color(_row_bg);
        draw_rectangle(_x1 + _pad, _row_y, _x2 - _pad, _row_y + _row_h - 1, false);
        draw_set_alpha(1);

        if (_is_selected_row) {
            draw_set_alpha(0.95);
            draw_set_color(make_color_rgb(224, 206, 92));
            draw_line(_x1 + _pad, _row_y, _x2 - _pad, _row_y);
            draw_line(_x1 + _pad, _row_y + _row_h - 1, _x2 - _pad, _row_y + _row_h - 1);
            draw_set_alpha(1);
        }

        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
            array_push(global.timeline_state.loop_score_row_hitboxes, {
                iteration: _iter_num,
                x1: _x1 + _pad,
                y1: _row_y,
                x2: _x2 - _pad,
                y2: _row_y + _row_h - 1
            });
        }

        // Loop # label
        draw_set_color(make_color_rgb(190, 190, 190));
        draw_text_transformed(_x1 + _pad + 2, _row_y + 2, string(_iter_num), _b_scl, _b_scl, 0);

        // Score cell (one per judge — currently just ms_overlap)
        for (var ji = 0; ji < _n_judges; ji++) {
            var _jx = _x1 + _pad + _loop_col_w + ji * _judge_col_w;
            var _score_color = scoring_score_to_color(_score_val);
            var _cell_text   = string(floor(_score_val)) + "% " + _grade_str;
            draw_set_halign(fa_center);
            draw_set_color(_score_color);
            draw_text_transformed(_jx + floor(_judge_col_w * 0.5), _row_y + 2, _cell_text, _b_scl, _b_scl, 0);
            draw_set_halign(fa_left);
        }
    }

    // --- Scroll indicator (thin bar on right edge) ---
    if (_n_iters > _visible_rows) {
        var _bar_x = _x2 - _pad - 4;
        var _bar_h = max(1, _y2 - _content_y0 - _pad);
        var _thumb_h = max(12, floor(_bar_h * (_visible_rows / _n_iters)));
        var _thumb_y = _content_y0 + floor((_scroll / max(1, _max_scroll)) * (_bar_h - _thumb_h));
        draw_set_alpha(0.30);
        draw_set_color(c_gray);
        draw_rectangle(_bar_x, _content_y0, _bar_x + 4, _y2 - _pad, false);
        draw_set_alpha(0.70);
        draw_set_color(c_ltgray);
        draw_rectangle(_bar_x, _thumb_y, _bar_x + 4, _thumb_y + _thumb_h, false);
        draw_set_alpha(1);
    }

    draw_set_font(_prev_font);
    draw_set_color(_prev_col);
    draw_set_alpha(_prev_alpha);
    draw_set_halign(_prev_halign);
    draw_set_valign(_prev_valign);
}
