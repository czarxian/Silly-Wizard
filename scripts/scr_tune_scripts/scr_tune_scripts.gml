
// scr_tune_scripts â€” Playback & event preprocessing
// Purpose: Build runtime event lists (merge tune + metronome), start playback and provide the time-source callback that sends MIDI.
// Key functions: tune_start, script_tune_callback_batched

/// @function create_set_item(_tune_filename)
/// @description Create a new set item with default settings
/// @param _tune_filename The tune file path
/// @returns Set item struct
/// @reads global.metronome_mode, global.metronome_pattern_selection, global.metronome_volume, global.loop_jump_to_selection
/// @callers scr_button_try_load_tune_candidate, scr_tune_OK

function create_set_item(_tune_filename) {
    return {
        tune_filename: _tune_filename,
        bpm: undefined,  // undefined = use tune metadata
        metronome_mode: global.metronome_mode ?? 2,
        metronome_pattern: global.metronome_pattern_selection,
        metronome_volume: global.metronome_volume ?? 100,
        count_in_measures: 1,
        loop_jump_to_selection: global.loop_jump_to_selection ?? false,
        include_drum_roll: false,
        drum_roll_variant: undefined
    };
}

    /// @function playback_audio_backend_get()
    /// @description Return normalized playback output backend key.
    /// @returns {string} "midi" | "hybrid_metronome_sample"
    /// @reads global.PLAYBACK_AUDIO_BACKEND
    /// @writes none
    /// @objects none
    /// @callers script_tune_callback_batched
    function playback_audio_backend_get() {
        var backend = string_lower(string(variable_global_exists("PLAYBACK_AUDIO_BACKEND") ? global.PLAYBACK_AUDIO_BACKEND : "midi"));
        if (backend != "hybrid_metronome_sample") backend = "midi";
        return backend;
    }

    /// @function playback_should_use_metronome_sample_sink()
    /// @description Return true when the metronome channel should route to sample sink.
    /// @returns {bool}
    /// @reads global.PLAYBACK_AUDIO_BACKEND
    /// @writes none
    /// @objects none
    /// @callers script_tune_callback_batched
    function playback_should_use_metronome_sample_sink() {
        return playback_audio_backend_get() == "hybrid_metronome_sample";
    }

    /// @function playback_emit_metronome_sample(_velocity)
    /// @description Play configured metronome sample; returns true when sample sink was used.
    /// @param {real} _velocity Incoming event velocity.
    /// @returns {bool} true when sample was emitted, false to indicate MIDI fallback should be used.
    /// @reads global.METRONOME_SAMPLE_SOUND_EMPHASIS, global.METRONOME_SAMPLE_SOUND_NORMAL, global.METRONOME_SAMPLE_PRIORITY
    /// @writes none
    /// @objects none
    /// @callers script_tune_callback_batched
    function playback_emit_metronome_sample(_velocity) {
        var vel = max(0, real(_velocity));
        var snd_emphasis = variable_global_exists("METRONOME_SAMPLE_SOUND_EMPHASIS") ? floor(real(global.METRONOME_SAMPLE_SOUND_EMPHASIS)) : -1;
        var snd_normal = variable_global_exists("METRONOME_SAMPLE_SOUND_NORMAL") ? floor(real(global.METRONOME_SAMPLE_SOUND_NORMAL)) : -1;
        var chosen = -1;
        if (vel >= 90 && snd_emphasis >= 0) {
            chosen = snd_emphasis;
        } else if (snd_normal >= 0) {
            chosen = snd_normal;
        } else if (snd_emphasis >= 0) {
            chosen = snd_emphasis;
        }

        if (chosen < 0 || asset_get_type(chosen) != asset_sound) {
            return false;
        }

        var prio = variable_global_exists("METRONOME_SAMPLE_PRIORITY") ? floor(real(global.METRONOME_SAMPLE_PRIORITY)) : 5;
        audio_play_sound(chosen, prio, false);
        return true;
    }

/// @function timing_calibration_ensure_state()
/// @description Lazily initialise global.timing_calibration to its default struct and return it.
/// @reads global.timing_calibration
/// @writes global.timing_calibration (first call only)
/// @callers all timing_calibration_* functions
function timing_calibration_ensure_state() {
    if (!variable_global_exists("timing_calibration") || !is_struct(global.timing_calibration)) {
        global.timing_calibration = {
            active: false,
            status: "idle",
            active_device_key: "",
            device_profiles: {},
            audio_offset_ms: 0,
            visual_offset_ms: 0,
            input_offset_ms: 0,  // RESERVED: future use if true MIDI device timestamps become available
            last_message: "Timing offsets loaded.",
            calibration_mode_index: 0,
            calibration_advanced_open: false,
            calibration_preview: {
                active: false,
                loop_active: false,
                note: 69,
                channel: 0,
                velocity: 110,
                note_off_due_ms: 0,
                next_note_on_ms: 0,
                last_impact_ms: 0,
                impact_seq: 0,
                visual_last_impact_ms: 0,
                visual_next_impact_ms: 0,
                visual_impact_seq: 0,
                interval_ms: 900,
                pulse_ms: 35
            },
            calibration_session: {
                active: false,
                commit_on_close: false,
                snapshot_audio_ms: 0,
                snapshot_visual_ms: 0,
                snapshot_input_ms: 0
            },
            calibration_logs: [],
            calibration_result: {
                internal_midi_offset_ms: 0,
                external_audio_offset_ms: 5,
                system_audio_output_offset_ms: 7,
                system_visual_alignment_offset_ms: 0,
                audio_output_offset_ms: 7,
                visual_alignment_offset_ms: 0,
                midi_internal_offset_ms: 0,
                jitter_audio_ms: 0,
                jitter_midi_ms: 0,
                timestamp: 0
            },
            midi_loopback: {
                active: false,
                status: "idle"
            },
            external_audio_loopback: {
                active: false,
                status: "idle"
            },
            jitter_summary: {
                scheduler_late_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 },
                controller_step_interval_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 },
                midi_process_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 },
                draw_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 }
            }
        };
    }

    var state = global.timing_calibration;
    if (!variable_struct_exists(state, "active_device_key")) state.active_device_key = "";
    if (!variable_struct_exists(state, "device_profiles") || !is_struct(state.device_profiles)) state.device_profiles = {};
    if (!variable_struct_exists(state, "audio_offset_ms")) state.audio_offset_ms = 0;
    if (!variable_struct_exists(state, "visual_offset_ms")) state.visual_offset_ms = 0;
    if (!variable_struct_exists(state, "input_offset_ms")) state.input_offset_ms = 0;  // RESERVED
    if (!variable_struct_exists(state, "calibration_mode_index")) state.calibration_mode_index = 0;
    if (!variable_struct_exists(state, "calibration_advanced_open")) state.calibration_advanced_open = false;
    if (!variable_struct_exists(state, "calibration_preview") || !is_struct(state.calibration_preview)) {
        state.calibration_preview = {
            active: false,
            loop_active: false,
            note: 69,
            channel: 0,
            velocity: 110,
            note_off_due_ms: 0,
            next_note_on_ms: 0,
            last_impact_ms: 0,
            impact_seq: 0,
            visual_last_impact_ms: 0,
            visual_next_impact_ms: 0,
            visual_impact_seq: 0,
            interval_ms: 900,
            pulse_ms: 35
        };
    }
    if (!variable_struct_exists(state, "calibration_session") || !is_struct(state.calibration_session)) {
        state.calibration_session = {
            active: false,
            commit_on_close: false,
            snapshot_audio_ms: 0,
            snapshot_visual_ms: 0,
            snapshot_input_ms: 0
        };
    }
    if (!variable_struct_exists(state.calibration_preview, "loop_active")) state.calibration_preview.loop_active = false;
    if (!variable_struct_exists(state.calibration_preview, "next_note_on_ms")) state.calibration_preview.next_note_on_ms = 0;
    if (!variable_struct_exists(state.calibration_preview, "last_impact_ms")) state.calibration_preview.last_impact_ms = 0;
    if (!variable_struct_exists(state.calibration_preview, "impact_seq")) state.calibration_preview.impact_seq = 0;
    if (!variable_struct_exists(state.calibration_preview, "visual_last_impact_ms")) state.calibration_preview.visual_last_impact_ms = 0;
    if (!variable_struct_exists(state.calibration_preview, "visual_next_impact_ms")) state.calibration_preview.visual_next_impact_ms = 0;
    if (!variable_struct_exists(state.calibration_preview, "visual_impact_seq")) state.calibration_preview.visual_impact_seq = 0;
    if (!variable_struct_exists(state.calibration_preview, "interval_ms")) state.calibration_preview.interval_ms = 900;
    if (!variable_struct_exists(state.calibration_preview, "pulse_ms")) state.calibration_preview.pulse_ms = 35;
    if (!variable_struct_exists(state.calibration_session, "active")) state.calibration_session.active = false;
    if (!variable_struct_exists(state.calibration_session, "commit_on_close")) state.calibration_session.commit_on_close = false;
    if (!variable_struct_exists(state.calibration_session, "snapshot_audio_ms")) state.calibration_session.snapshot_audio_ms = 0;
    if (!variable_struct_exists(state.calibration_session, "snapshot_visual_ms")) state.calibration_session.snapshot_visual_ms = 0;
    if (!variable_struct_exists(state.calibration_session, "snapshot_input_ms")) state.calibration_session.snapshot_input_ms = 0;
    if (!variable_struct_exists(state, "calibration_logs") || !is_array(state.calibration_logs)) state.calibration_logs = [];
    if (!variable_struct_exists(state, "calibration_result") || !is_struct(state.calibration_result)) {
        state.calibration_result = {
            internal_midi_offset_ms: 0,
            external_audio_offset_ms: 5,
            system_audio_output_offset_ms: 7,
            system_visual_alignment_offset_ms: 0,
            audio_output_offset_ms: 7,
            visual_alignment_offset_ms: 0,
            midi_internal_offset_ms: 0,
            jitter_audio_ms: 0,
            jitter_midi_ms: 0,
            timestamp: 0
        };
    } else {
        var result = state.calibration_result;
        if (!variable_struct_exists(result, "internal_midi_offset_ms")) result.internal_midi_offset_ms = 0;
        if (!variable_struct_exists(result, "external_audio_offset_ms")) result.external_audio_offset_ms = 5;
        if (!variable_struct_exists(result, "system_audio_output_offset_ms")) result.system_audio_output_offset_ms = 7;
        if (!variable_struct_exists(result, "system_visual_alignment_offset_ms")) result.system_visual_alignment_offset_ms = 0;
        if (!variable_struct_exists(result, "audio_output_offset_ms")) result.audio_output_offset_ms = real(result.system_audio_output_offset_ms ?? 7);
        if (!variable_struct_exists(result, "visual_alignment_offset_ms")) result.visual_alignment_offset_ms = real(result.system_visual_alignment_offset_ms ?? 0);
        if (!variable_struct_exists(result, "midi_internal_offset_ms")) result.midi_internal_offset_ms = 0;
        if (!variable_struct_exists(result, "jitter_audio_ms")) result.jitter_audio_ms = 0;
        if (!variable_struct_exists(result, "jitter_midi_ms")) result.jitter_midi_ms = 0;
        if (!variable_struct_exists(result, "timestamp")) result.timestamp = 0;
    }
    if (!variable_struct_exists(state, "midi_loopback") || !is_struct(state.midi_loopback)) {
        state.midi_loopback = { active: false, status: "idle" };
    }
    if (!variable_struct_exists(state, "external_audio_loopback") || !is_struct(state.external_audio_loopback)) {
        state.external_audio_loopback = { active: false, status: "idle" };
    }
    if (!variable_struct_exists(state, "jitter_summary") || !is_struct(state.jitter_summary)) {
        state.jitter_summary = {
            scheduler_late_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 },
            controller_step_interval_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 },
            midi_process_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 },
            draw_ms: { p50: 0, p95: 0, p99: 0, max: 0, n: 0 }
        };
    }

    return global.timing_calibration;
}

/// @function timing_calibration_get_status_text()
/// @description Return the human-readable status string from the calibration state.
/// @reads global.timing_calibration (via timing_calibration_ensure_state)
function timing_calibration_get_status_text() {
    var state = timing_calibration_ensure_state();
    return string(state.last_message ?? "Timing calibration has not been run.");
}

/// @function timing_calibration_is_active()
/// @description Return true if a calibration run is currently in progress.
/// @reads global.timing_calibration (via timing_calibration_ensure_state)
function timing_calibration_is_active() {
    var state = timing_calibration_ensure_state();
    return state.active;
}

/// @function timing_calibration_get_mode_labels()
/// @description Return the calibration mode labels used by the prototype UI.
/// @returns Array of mode labels
function timing_calibration_get_mode_labels() {
    return ["Bouncing Ball", "Converging Beams"];
}

/// @function timing_calibration_begin_session()
/// @description Capture a calibration snapshot when the calibration window is opened.
/// @returns Bool active session
/// @writes global.timing_calibration.calibration_session
function timing_calibration_begin_session() {
    var state = timing_calibration_ensure_state();
    var session = state.calibration_session;
    if (!bool(session.active ?? false)) {
        var cur_offsets = timing_calibration_get_current_offsets();
        session.snapshot_audio_ms = real(variable_struct_exists(cur_offsets, "audio_output_offset_ms") ? variable_struct_get(cur_offsets, "audio_output_offset_ms") : 0);
        session.snapshot_visual_ms = real(variable_struct_exists(cur_offsets, "visual_alignment_offset_ms") ? variable_struct_get(cur_offsets, "visual_alignment_offset_ms") : 0);
        session.snapshot_input_ms = real(variable_struct_exists(cur_offsets, "input_capture_offset_ms") ? variable_struct_get(cur_offsets, "input_capture_offset_ms") : 0);
        session.active = true;
    }
    session.commit_on_close = false;
    state.calibration_session = session;
    return true;
}

/// @function timing_calibration_set_session_commit_on_close(_commit)
/// @description Set whether closing the calibration window should commit or restore session offsets.
/// @param _commit Bool commit on close
/// @returns Bool commit state
/// @writes global.timing_calibration.calibration_session.commit_on_close
function timing_calibration_set_session_commit_on_close(_commit) {
    var state = timing_calibration_ensure_state();
    state.calibration_session.commit_on_close = bool(_commit);
    return bool(state.calibration_session.commit_on_close);
}

/// @function timing_calibration_get_session_commit_on_close()
/// @description Return the current commit-on-close flag for the calibration session.
/// @returns Bool commit state
function timing_calibration_get_session_commit_on_close() {
    var state = timing_calibration_ensure_state();
    return bool(state.calibration_session.commit_on_close ?? false);
}

/// @function timing_calibration_close_session(_commit)
/// @description End calibration, release its active note, and restore snapshot offsets when canceled.
/// @param {bool} _commit True to keep current values, false to restore the snapshot.
/// @returns {bool} Success.
/// @reads global.timing_calibration, MIDI output identity
/// @writes global.timeline_cfg offsets, global.timing_calibration, MIDI output and debug output
/// @objects none
/// @callers ui_window_apply_layer_state
function timing_calibration_close_session(_commit) {
    var state = timing_calibration_ensure_state();
    var session = state.calibration_session;
    var commit = bool(_commit);

    // Always stop any running preview loop when leaving the calibration window.
    var preview = state.calibration_preview;
    timing_calibration_release_preview_note(preview);
    preview.active = false;
    preview.loop_active = false;
    preview.note_off_due_ms = 0;
    preview.next_note_on_ms = 0;
    state.calibration_preview = preview;

    if (bool(session.active ?? false) && !commit) {
        timing_calibration_apply_offsets(
            real(session.snapshot_audio_ms ?? 0),
            real(session.snapshot_visual_ms ?? 0),
            "session-cancel"
        );
        var cfg = gv_ensure_timeline_cfg_defaults();
        variable_struct_set(cfg, "input_capture_offset_ms", real(session.snapshot_input_ms ?? 0));
        state.last_message = "Calibration canceled. Previous offsets restored.";
    }

    session.active = false;
    session.commit_on_close = false;
    state.calibration_session = session;
    return true;
}

/// @function timing_calibration_get_mode_label(_mode_index)
/// @description Return a safe calibration mode label for the given index.
/// @param _mode_index Requested mode index
/// @returns Mode label string
function timing_calibration_get_mode_label(_mode_index = 0) {
    var labels = timing_calibration_get_mode_labels();
    if (array_length(labels) <= 0) return "Calibration";
    var idx = floor(real(_mode_index));
    idx = (idx mod array_length(labels) + array_length(labels)) mod array_length(labels);
    return string(labels[idx]);
}

/// @function timing_calibration_get_current_mode_index()
/// @description Return the current prototype calibration mode index.
/// @returns Integer mode index
function timing_calibration_get_current_mode_index() {
    var state = timing_calibration_ensure_state();
    return max(0, floor(real(state.calibration_mode_index ?? 0)));
}

/// @function timing_calibration_set_mode_index(_delta)
/// @description Cycle the calibration mode index by a signed step.
/// @param _delta Signed integer step
/// @returns Integer new mode index
/// @writes global.timing_calibration.calibration_mode_index, global.timing_calibration.last_message
function timing_calibration_set_mode_index(_delta) {
    var state = timing_calibration_ensure_state();
    var labels = timing_calibration_get_mode_labels();
    var count = array_length(labels);
    if (count <= 0) return 0;

    var delta = floor(real(_delta ?? 0));
    var cur = floor(real(state.calibration_mode_index ?? 0));
    var next = (cur + delta) mod count;
    if (next < 0) next += count;
    state.calibration_mode_index = next;
    state.last_message = "Calibration mode: " + timing_calibration_get_mode_label(next);
    return next;
}

/// @function timing_calibration_toggle_advanced_panel()
/// @description Toggle the prototype calibration advanced panel open/closed state.
/// @returns Bool new state
/// @writes global.timing_calibration.calibration_advanced_open, global.timing_calibration.last_message
function timing_calibration_toggle_advanced_panel() {
    var state = timing_calibration_ensure_state();
    state.calibration_advanced_open = !bool(state.calibration_advanced_open ?? false);
    state.last_message = state.calibration_advanced_open
        ? "Advanced calibration details shown."
        : "Advanced calibration details hidden.";
    return bool(state.calibration_advanced_open);
}

/// @function timing_calibration_reset_to_system_defaults()
/// @description Restore the current audio/visual offsets to the measured system defaults.
/// @returns Struct applied offsets
/// @writes global.timeline_cfg.audio_output_offset_ms, global.timeline_cfg.visual_alignment_offset_ms
function timing_calibration_reset_to_system_defaults() {
    var state = timing_calibration_ensure_state();
    var audio_ms = real(state.calibration_result.system_audio_output_offset_ms ?? 7);
    var visual_ms = real(state.calibration_result.system_visual_alignment_offset_ms ?? 0);
    timing_calibration_apply_offsets(audio_ms, visual_ms, "system-defaults");
    state.last_message = "System defaults restored (audio " + string_format(audio_ms, 0, 2) + " ms, visual " + string_format(visual_ms, 0, 2) + " ms).";
    timing_calibration_store_current_device_profile();
    if (script_exists(asset_get_index("scoring_player_settings_save_for_player"))) {
        scoring_player_settings_save_for_player();
    }
    return timing_calibration_get_current_offsets();
}

/// @function timing_calibration_save_current_profile()
/// @description Persist the current offsets to the active device profile and player settings.
/// @returns Bool success
/// @writes global.timing_calibration.device_profiles
function timing_calibration_save_current_profile() {
    var state = timing_calibration_ensure_state();
    timing_calibration_store_current_device_profile();
    if (script_exists(asset_get_index("scoring_player_settings_save_for_player"))) {
        scoring_player_settings_save_for_player();
    }
    state.last_message = "Calibration profile saved for current device.";
    return true;
}

/// @function timing_calibration_release_preview_note(_preview)
/// @description Release the calibration note on the output where it was started.
/// @param {struct} _preview Calibration preview state.
/// @returns {bool} Whether there was no active note or its note-off was sent.
/// @reads MIDI output identity and calibration preview state
/// @writes MIDI output, calibration preview state and debug output
/// @objects none
/// @callers timing_calibration_close_session, timing_calibration_start_preview_click, timing_calibration_step_preview_click
function timing_calibration_release_preview_note(_preview) {
    if (!is_struct(_preview) || !bool(_preview.active ?? false)) return true;
    var output_idx = _preview.output_device;
    var available = output_idx >= 0 && output_idx < midi_output_device_count()
        && midi_output_device_name(output_idx) == _preview.output_device_name
        && midi_output_device_is_open(output_idx);
    if (available) {
        midi_output_message_send_short(output_idx, 128 + floor(real(_preview.channel)), floor(real(_preview.note)), 0);
    } else {
        show_debug_message("[CALIBRATION] Preview note-off could not be sent; its MIDI output is unavailable.");
    }
    _preview.active = false;
    return available;
}

/// @function timing_calibration_start_preview_click()
/// @description Toggle the calibration click loop on the shared ready MIDI output.
/// @returns {bool} True when loop is running, false when stopped or unavailable.
/// @reads global.midi_output_readiness, global.MIDI_chanter, calibration state and offsets
/// @writes global.timing_calibration, MIDI output device/message state, debug output
/// @objects none
/// @callers scr_calibration_test_preview
function timing_calibration_start_preview_click() {
    var state = timing_calibration_ensure_state();
    var preview = state.calibration_preview;
    if (!is_struct(preview)) {
        preview = { active: false, loop_active: false, note: 69, channel: 0, velocity: 110, note_off_due_ms: 0, next_note_on_ms: 0, last_impact_ms: 0, impact_seq: 0, visual_last_impact_ms: 0, visual_next_impact_ms: 0, visual_impact_seq: 0, interval_ms: 900, pulse_ms: 35 };
    }

    if (bool(preview.loop_active ?? false)) {
        var released = timing_calibration_release_preview_note(preview);
        preview.active = false;
        preview.loop_active = false;
        preview.note_off_due_ms = 0;
        preview.next_note_on_ms = 0;
        preview.last_impact_ms = 0;
        preview.impact_seq = 0;
        preview.visual_last_impact_ms = 0;
        preview.visual_next_impact_ms = 0;
        preview.visual_impact_seq = 0;
        state.calibration_preview = preview;
        state.last_message = released ? "Calibration test stopped." : "Calibration note-off could not be sent; output unavailable.";
        scoring_calibration_debug_log("[PREVIEW] stopped out='" + string(preview.output_device_name) + "'");
        return false;
    }

    var blocked = MIDI_output_readiness_reason();
    if (blocked != "") {
        state.last_message = "Calibration test unavailable: " + blocked;
        show_debug_message("[CALIBRATION] " + state.last_message);
        return false;
    }
    var output_idx = global.midi_output_readiness.device;
    midi_output_message_send_short(output_idx, 176 + 0, 123, 0);
    midi_output_message_send_short(output_idx, 176 + 9, 123, 0);

    var mode_idx = timing_calibration_get_current_mode_index();
    var canonical_note = (mode_idx == 0) ? "e" : "a";
    var mapped_note = chanter_canonical_to_midi(canonical_note, global.MIDI_chanter ?? "default");
    var note = is_undefined(mapped_note) ? ((mode_idx == 0) ? 64 : 69) : floor(real(mapped_note));
    preview.active = false;
    preview.loop_active = true;
    preview.output_device = output_idx;
    preview.output_device_name = global.midi_output_readiness.device_name;
    preview.note = floor(real(note));
    preview.channel = 0;
    preview.velocity = 110;
    preview.interval_ms = max(350, real(preview.interval_ms ?? 900));
    preview.pulse_ms = clamp(real(preview.pulse_ms ?? 35), 15, preview.interval_ms - 60);
    var offsets = timing_calibration_get_current_offsets();
    var audio_sched_offset_ms = real(variable_struct_exists(offsets, "audio_output_offset_ms") ? variable_struct_get(offsets, "audio_output_offset_ms") : 0);
    var now_engine_ms = timing_get_engine_now_ms();
    var now_audio_ms = now_engine_ms + audio_sched_offset_ms;
    preview.note_off_due_ms = 0;
    preview.next_note_on_ms = now_audio_ms;
    preview.last_impact_ms = now_audio_ms;
    preview.impact_seq = 0;
    preview.visual_last_impact_ms = now_engine_ms;
    preview.visual_next_impact_ms = now_engine_ms;
    preview.visual_impact_seq = 0;

    scoring_calibration_debug_log("[PREVIEW] start mode='" + timing_calibration_get_mode_label(mode_idx) + "' note=" + string(preview.note)
        + " out='" + string(global.midi_output_device_name) + "' audio_offset_ms=" + string_format(audio_sched_offset_ms, 0, 2));
    state.calibration_preview = preview;
    state.last_message = "Calibration test running in " + timing_calibration_get_mode_label(mode_idx) + " mode on " + string(global.midi_output_device_name) + ".";
    return true;
}

/// @function timing_calibration_step_preview_click()
/// @description Tick calibration's preview loop while the shared MIDI output remains ready.
/// @returns {bool} True while preview loop or note gate is active.
/// @reads global.timing_calibration, global.midi_output_readiness, global.MIDI_chanter, calibration offsets
/// @writes global.timing_calibration, MIDI output and debug output
/// @objects none
/// @callers obj_game_controller Begin Step
function timing_calibration_step_preview_click() {
    var state = timing_calibration_ensure_state();
    var preview = state.calibration_preview;
    if (!is_struct(preview)) return false;
    if (!bool(preview.loop_active ?? false) && !bool(preview.active ?? false)) return false;

    var blocked = MIDI_output_readiness_reason();
    if (blocked != "" || preview.output_device != global.midi_output_readiness.device
        || preview.output_device_name != global.midi_output_readiness.device_name) {
        var released = timing_calibration_release_preview_note(preview);
        state.last_message = "Calibration test stopped: MIDI output changed or became unavailable."
            + (released ? "" : " Note-off could not be sent.");
        show_debug_message("[CALIBRATION] " + state.last_message);
        preview.loop_active = false;
        preview.note_off_due_ms = 0;
        preview.next_note_on_ms = 0;
        preview.last_impact_ms = 0;
        preview.impact_seq = 0;
        preview.visual_last_impact_ms = 0;
        preview.visual_next_impact_ms = 0;
        preview.visual_impact_seq = 0;
        state.calibration_preview = preview;
        return false;
    }

    var output_idx = preview.output_device;

    var offsets = timing_calibration_get_current_offsets();
    var audio_sched_offset_ms = real(variable_struct_exists(offsets, "audio_output_offset_ms") ? variable_struct_get(offsets, "audio_output_offset_ms") : 0);
    var now_engine_ms = timing_get_engine_now_ms();
    var now_audio_ms = now_engine_ms + audio_sched_offset_ms;

    if (bool(preview.loop_active ?? false) && now_engine_ms >= real(preview.visual_next_impact_ms ?? 0)) {
        preview.visual_last_impact_ms = now_engine_ms;
        preview.visual_impact_seq = floor(real(preview.visual_impact_seq ?? 0)) + 1;
        preview.visual_next_impact_ms = now_engine_ms + real(preview.interval_ms ?? 900);
    }

    if (bool(preview.active ?? false) && now_audio_ms >= real(preview.note_off_due_ms ?? 0)) {
        midi_output_message_send_short(output_idx, 128 + floor(real(preview.channel ?? 0)), floor(real(preview.note ?? 69)), 0);
        midi_output_message_send_short(output_idx, 176 + floor(real(preview.channel ?? 0)), 120, 0);
        midi_output_message_send_short(output_idx, 176 + floor(real(preview.channel ?? 0)), 123, 0);
        preview.active = false;
        preview.note_off_due_ms = 0;
    }

    if (bool(preview.loop_active ?? false) && now_audio_ms >= real(preview.next_note_on_ms ?? 0) && !bool(preview.active ?? false)) {
        var mode_idx = timing_calibration_get_current_mode_index();
        var canonical_note = (mode_idx == 0) ? "e" : "a";
        var mapped_note = chanter_canonical_to_midi(canonical_note, global.MIDI_chanter ?? "default");
        preview.note = is_undefined(mapped_note) ? ((mode_idx == 0) ? 64 : 69) : floor(real(mapped_note));
        // Pre-clear voice so each impact pulse starts from silence.
        midi_output_message_send_short(output_idx, 128 + floor(real(preview.channel ?? 0)), floor(real(preview.note ?? 69)), 0);
        midi_output_message_send_short(output_idx, 176 + floor(real(preview.channel ?? 0)), 120, 0);
        midi_output_message_send_short(output_idx, 144 + floor(real(preview.channel ?? 0)), floor(real(preview.note ?? 69)), floor(real(preview.velocity ?? 110)));
        preview.active = true;
        preview.last_impact_ms = now_audio_ms;
        preview.impact_seq = floor(real(preview.impact_seq ?? 0)) + 1;
        preview.note_off_due_ms = now_audio_ms + real(preview.pulse_ms ?? 35);
        preview.next_note_on_ms = now_audio_ms + real(preview.interval_ms ?? 900);
    }

    state.calibration_preview = preview;
    return bool(preview.loop_active ?? false) || bool(preview.active ?? false);
}

/// @function timing_calibration_draw_preview_canvas(_x1, _y1, _x2, _y2)
/// @description Draw calibration preview visuals locked to the same impact schedule used by preview audio pulses.
/// @param {real} _x1 Left canvas coordinate
/// @param {real} _y1 Top canvas coordinate
/// @param {real} _x2 Right canvas coordinate
/// @param {real} _y2 Bottom canvas coordinate
/// @returns {bool} True when calibration preview visuals were drawn
/// @reads global.timing_calibration.calibration_preview, global.timeline_cfg.audio_output_offset_ms
/// @callers obj_field_base Draw
function timing_calibration_draw_preview_canvas(_x1, _y1, _x2, _y2) {
    var x1 = real(_x1);
    var y1 = real(_y1);
    var x2 = real(_x2);
    var y2 = real(_y2);

    var state = timing_calibration_ensure_state();
    var preview = state.calibration_preview;
    var mode_idx = timing_calibration_get_current_mode_index();
    var running = is_struct(preview) && bool(preview.loop_active ?? false);

    draw_set_alpha(1);
    draw_set_color(make_color_rgb(30, 34, 42));
    draw_rectangle(x1, y1, x2, y2, false);

    var pad = 14;
    var ix1 = x1 + pad;
    var iy1 = y1 + pad;
    var ix2 = x2 - pad;
    var iy2 = y2 - pad;
    if (ix2 <= ix1 + 4 || iy2 <= iy1 + 4) return true;

    draw_set_color(make_color_rgb(58, 66, 80));
    draw_rectangle(ix1, iy1, ix2, iy2, true);

    var now_engine_ms = timing_get_engine_now_ms();
    var interval_ms = running ? max(1, real(preview.interval_ms ?? 900)) : 900;
    var last_impact_ms = running ? real(preview.visual_last_impact_ms ?? now_engine_ms) : now_engine_ms;
    var phase = clamp((now_engine_ms - last_impact_ms) / interval_ms, 0, 1);
    var impact_age_ms = now_engine_ms - last_impact_ms;

    if (mode_idx == 0) {
        var track_y = (iy1 + iy2) * 0.5;
        var rail_left = ix1 + 8;
        var rail_right = ix2 - 8;

        draw_set_alpha(0.9);
        draw_set_color(make_color_rgb(198, 206, 220));
        draw_line_width(rail_left, track_y, rail_right, track_y, 3);

        draw_set_alpha(0.5);
        draw_set_color(make_color_rgb(244, 111, 91));
        draw_line_width(rail_left, track_y - 10, rail_left, track_y + 10, 2);
        draw_line_width(rail_right, track_y - 10, rail_right, track_y + 10, 2);

        var seq = running ? floor(real(preview.visual_impact_seq ?? 0)) : 0;
        var left_to_right = ((seq mod 2) == 1);
        var ball_x = left_to_right
            ? lerp(rail_left, rail_right, phase)
            : lerp(rail_right, rail_left, phase);
        var ball_r = 10;

        if (impact_age_ms <= 85) {
            var flash = 1 - (impact_age_ms / 85);
            draw_set_alpha(0.35 * flash);
            draw_set_color(make_color_rgb(255, 235, 140));
            var wall_x = left_to_right ? rail_left : rail_right;
            draw_circle(wall_x, track_y, 18 + flash * 14, false);
        }

        draw_set_alpha(1);
        draw_set_color(make_color_rgb(243, 197, 91));
        draw_circle(ball_x, track_y, ball_r, false);
    } else {
        var mid_x = (ix1 + ix2) * 0.5;
        var beam_y1 = iy1 + 12;
        var beam_y2 = iy2 - 12;
        var left_x = lerp(ix1 + 6, mid_x, phase);
        var right_x = lerp(ix2 - 6, mid_x, phase);
        draw_set_alpha(0.8);
        draw_set_color(make_color_rgb(117, 190, 218));
        draw_line_width(left_x, beam_y1, left_x, beam_y2, 4);
        draw_line_width(right_x, beam_y1, right_x, beam_y2, 4);
        // Keep center line width fixed; amplify impact readability via color + vertical pulse only.
        var center_pulse = 0;
        if (impact_age_ms <= 140) {
            center_pulse = 1 - (impact_age_ms / 140);
        }
        var center_y_pad = 2 + (12 * center_pulse);
        var center_y1 = max(iy1 + 2, beam_y1 - center_y_pad);
        var center_y2 = min(iy2 - 2, beam_y2 + center_y_pad);

        var base_r = 255;
        var base_g = 235;
        var base_b = 140;
        var hit_r = 255;
        var hit_g = 110;
        var hit_b = 90;
        var center_r = floor(lerp(base_r, hit_r, center_pulse));
        var center_g = floor(lerp(base_g, hit_g, center_pulse));
        var center_b = floor(lerp(base_b, hit_b, center_pulse));

        draw_set_alpha(0.4 + (0.45 * center_pulse));
        draw_set_color(make_color_rgb(center_r, center_g, center_b));
        draw_line_width(mid_x, center_y1, mid_x, center_y2, 2);
    }

    draw_set_alpha(1);
    draw_set_color(c_white);

    return true;
}

/// @function timing_calibration_get_current_offsets()
/// @description Return current split offsets (audio and visual) from global.timeline_cfg.
/// @returns Struct {audio_output_offset_ms, visual_alignment_offset_ms, input_capture_offset_ms}
/// @reads global.timeline_cfg (via gv_ensure_timeline_cfg_defaults)
function timing_calibration_get_current_offsets() {
    var cfg = gv_ensure_timeline_cfg_defaults();
    var audio_offset_ms = 0;
    var visual_offset_ms = 0;
    var input_offset_ms = 0;
    if (variable_struct_exists(cfg, "audio_output_offset_ms")) audio_offset_ms = real(variable_struct_get(cfg, "audio_output_offset_ms"));
    if (variable_struct_exists(cfg, "visual_alignment_offset_ms")) visual_offset_ms = real(variable_struct_get(cfg, "visual_alignment_offset_ms"));
    if (variable_struct_exists(cfg, "input_capture_offset_ms")) input_offset_ms = real(variable_struct_get(cfg, "input_capture_offset_ms"));

    return {
        audio_output_offset_ms: audio_offset_ms,
        visual_alignment_offset_ms: visual_offset_ms,
        input_capture_offset_ms: input_offset_ms
    };
}

/// @function timing_calibration_get_device_key()
/// @description Build a stable per-device signature key for calibration profiles.
/// @returns Device key string
/// @reads global.midi_input_device_name, global.midi_output_device_name, global.MIDI_chanter
function timing_calibration_get_device_key() {
    var midi_in = variable_global_exists("midi_input_device_name") ? string(global.midi_input_device_name) : "midi_in_unknown";
    var midi_out = variable_global_exists("midi_output_device_name") ? string(global.midi_output_device_name) : "midi_out_unknown";
    var chanter = variable_global_exists("MIDI_chanter") ? string(global.MIDI_chanter) : "default";
    return string_lower(string_trim(midi_in)) + "|" + string_lower(string_trim(midi_out)) + "|" + string_lower(string_trim(chanter));
}

/// @function timing_calibration_store_current_device_profile()
/// @description Persist current split offsets (audio/visual/input) to the active device profile.
/// @returns Struct profile stored for current device
/// @reads global.timeline_cfg (via timing_calibration_get_current_offsets)
/// @writes global.timing_calibration.device_profiles, global.timing_calibration.active_device_key
function timing_calibration_store_current_device_profile() {
    var state = timing_calibration_ensure_state();
    var device_key = timing_calibration_get_device_key();
    var offsets = timing_calibration_get_current_offsets();
    
    scoring_calibration_debug_log("[STORE_PROFILE] device_key='" + device_key + "' | audio_ms=" + string(offsets.audio_output_offset_ms ?? 0) + " | visual_ms=" + string(offsets.visual_alignment_offset_ms ?? 0) + " | input_ms=" + string(offsets.input_capture_offset_ms ?? 0));

    state.active_device_key = device_key;
    state.device_profiles[$ device_key] = {
        audio_output_offset_ms: real(offsets.audio_output_offset_ms ?? 0),
        visual_alignment_offset_ms: real(offsets.visual_alignment_offset_ms ?? 0),
        input_capture_offset_ms: real(offsets.input_capture_offset_ms ?? 0)
    };

    return state.device_profiles[$ device_key];
}

/// @function timing_calibration_apply_profile_for_current_device()
/// @description Apply saved split offsets for the active device profile if one exists.
/// @returns True if profile existed and was applied
/// @writes global.timeline_cfg.* offsets (via timing_calibration_apply_offsets)
function timing_calibration_apply_profile_for_current_device() {
    var state = timing_calibration_ensure_state();
    var device_key = timing_calibration_get_device_key();
    state.active_device_key = device_key;
    
    scoring_calibration_debug_log("[APPLY_PROFILE] Attempting to match device_key: '" + device_key + "'");
    
    if (!is_struct(state.device_profiles)) {
        scoring_calibration_debug_log("[APPLY_PROFILE] device_profiles is not a struct");
        return false;
    }
    
    if (!variable_struct_exists(state.device_profiles, device_key)) {
        var available_keys = struct_get_names(state.device_profiles);
        scoring_calibration_debug_log("[APPLY_PROFILE] Key NOT found. Available: " + string(available_keys));
        return false;
    }

    var prof = state.device_profiles[$ device_key];
    if (!is_struct(prof)) {
        scoring_calibration_debug_log("[APPLY_PROFILE] Profile is not a struct");
        return false;
    }
    
    scoring_calibration_debug_log("[APPLY_PROFILE] SUCCESS! Applying audio_ms=" + string(prof.audio_output_offset_ms ?? 0) + " | visual_ms=" + string(prof.visual_alignment_offset_ms ?? 0) + " | input_ms=" + string(prof.input_capture_offset_ms ?? 0));
    timing_calibration_apply_offsets(
        real(prof.audio_output_offset_ms ?? 0),
        real(prof.visual_alignment_offset_ms ?? 0),
        "profile-load",
        real(prof.input_capture_offset_ms ?? 0)
    );
    return true;
}

/// @function timing_calibration_build_settings_payload()
/// @description Build calibration settings payload (audio/visual offsets) for player app settings save.
/// @returns Struct payload for embedding under app settings
function timing_calibration_build_settings_payload() {
    var state = timing_calibration_ensure_state();
    return {
        active_device_key: string(state.active_device_key ?? ""),
        device_profiles: state.device_profiles,
        calibration_result: state.calibration_result
    };
}

/// @function timing_calibration_hydrate_from_settings(_settings)
/// @description Restore calibration settings from a saved app settings payload and apply current-device profile.
/// @param _settings Settings struct loaded from app_settings.json
/// @returns True if a matching current-device profile was applied
/// @writes global.timing_calibration.*
function timing_calibration_hydrate_from_settings(_settings) {
    var state = timing_calibration_ensure_state();
    if (!is_struct(_settings)) {
        scoring_calibration_debug_log("[HYDRATE] _settings is not a struct - hydration failed");
        return false;
    }

    var tc = variable_struct_exists(_settings, "timing_calibration") && is_struct(variable_struct_get(_settings, "timing_calibration"))
        ? variable_struct_get(_settings, "timing_calibration")
        : _settings;
    
    scoring_calibration_debug_log("[HYDRATE] Found timing_calibration: device_profiles=" + string(variable_struct_exists(tc, "device_profiles")));

    if (variable_struct_exists(tc, "active_device_key")) {
        state.active_device_key = string(tc[$ "active_device_key"]);
    }
    if (variable_struct_exists(tc, "device_profiles") && is_struct(tc[$ "device_profiles"])) {
        state.device_profiles = tc[$ "device_profiles"];
        var _profile_keys = struct_get_names(state.device_profiles);
        for (var _pi = 0; _pi < array_length(_profile_keys); _pi++) {
            var _pk = string(_profile_keys[_pi]);
            if (!variable_struct_exists(state.device_profiles, _pk)) continue;
            var _prof = state.device_profiles[$ _pk];
            if (!is_struct(_prof)) continue;
            if (!variable_struct_exists(_prof, "audio_output_offset_ms")) _prof.audio_output_offset_ms = 0;
            if (!variable_struct_exists(_prof, "visual_alignment_offset_ms")) _prof.visual_alignment_offset_ms = 0;
            if (!variable_struct_exists(_prof, "input_capture_offset_ms")) _prof.input_capture_offset_ms = 0;
            state.device_profiles[$ _pk] = _prof;
        }
        var dp_keys = struct_get_names(tc[$ "device_profiles"]);
        scoring_calibration_debug_log("[HYDRATE] Loaded device_profiles with " + string(array_length(dp_keys)) + " keys");
    }
    if (variable_struct_exists(tc, "calibration_result") && is_struct(tc[$ "calibration_result"])) {
        state.calibration_result = tc[$ "calibration_result"];
    }

    var result = timing_calibration_apply_profile_for_current_device();
    scoring_calibration_debug_log("[HYDRATE] apply_profile_for_current_device returned: " + string(result));
    return result;
}

/// @function timing_calibration_log_add(_event_type, _value)
/// @description Append a calibration log entry using shared format: {timestamp_ms, event_type, value}.
/// @param _event_type One of send/receive/info/error
/// @param _value Event-specific payload (struct or primitive)
/// @returns Struct log entry
/// @writes global.timing_calibration.calibration_logs
function timing_calibration_log_add(_event_type, _value) {
    var state = timing_calibration_ensure_state();
    var ev = {
        timestamp_ms: timing_get_engine_now_ms(),
        event_type: string_lower(string(_event_type)),
        value: _value
    };
    array_push(state.calibration_logs, ev);
    return ev;
}

/// @function timing_calibration_logs_reset()
/// @description Clear in-memory calibration logs.
/// @writes global.timing_calibration.calibration_logs
function timing_calibration_logs_reset() {
    var state = timing_calibration_ensure_state();
    state.calibration_logs = [];
}

/// @function timing_calibration_export_logs(_path)
/// @description Export calibration logs to CSV with columns: timestamp_ms,event_type,value.
/// @param _path Optional output path
/// @returns Export path on success, "" on failure
function timing_calibration_export_logs(_path = "") {
    var state = timing_calibration_ensure_state();
    var path = string(_path);
    if (path == "") {
        var stamp = string(floor(timing_get_engine_now_ms()));
        path = "calibration_logs_" + stamp + ".csv";
    }

    var fh = file_text_open_write(path);
    if (fh < 0) {
        timing_calibration_log_add("error", "Failed to open export path: " + path);
        return "";
    }

    file_text_write_string(fh, "timestamp_ms,event_type,value\n");
    var logs = state.calibration_logs;
    for (var i = 0; i < array_length(logs); i++) {
        var row = logs[i];
        if (!is_struct(row)) continue;
        var ts = string(real(row.timestamp_ms ?? 0));
        var et = string(row.event_type ?? "info");
        var vv = row.value;
        var value_text = is_struct(vv) || is_array(vv) ? json_stringify(vv) : string(vv);
        value_text = string_replace_all(value_text, "\"", "'");
        value_text = string_replace_all(value_text, ",", ";");
        file_text_write_string(fh, ts + "," + et + "," + value_text + "\n");
    }

    file_text_close(fh);
    timing_calibration_log_add("info", "Exported calibration logs: " + path);
    return path;
}

/// @function timing_calibration_import_result_json(_path)
/// @description Import calibration result JSON from disk and apply to current calibration state.
/// @param _path File path
/// @returns True when imported
/// @writes global.timing_calibration.calibration_result
function timing_calibration_import_result_json(_path) {
    var path = string(_path);
    if (path == "" || !file_exists(path)) {
        timing_calibration_log_add("error", "Import result path not found: " + path);
        return false;
    }

    var fh = file_text_open_read(path);
    if (fh < 0) {
        timing_calibration_log_add("error", "Failed to open import path: " + path);
        return false;
    }

    var raw = "";
    while (!file_text_eof(fh)) {
        raw += file_text_read_string(fh);
        file_text_readln(fh);
    }
    file_text_close(fh);

    var parsed = undefined;
    try {
        parsed = json_parse(raw);
    } catch (ex) {
        timing_calibration_log_add("error", "Invalid calibration result JSON");
        return false;
    }
    if (!is_struct(parsed)) {
        timing_calibration_log_add("error", "Imported calibration result is not an object");
        return false;
    }

    var state = timing_calibration_ensure_state();
    state.calibration_result = {
        audio_output_offset_ms: variable_struct_exists(parsed, "audio_output_offset_ms") ? real(variable_struct_get(parsed, "audio_output_offset_ms")) : 0,
        midi_internal_offset_ms: variable_struct_exists(parsed, "midi_internal_offset_ms") ? real(variable_struct_get(parsed, "midi_internal_offset_ms")) : 0,
        jitter_audio_ms: variable_struct_exists(parsed, "jitter_audio_ms") ? real(variable_struct_get(parsed, "jitter_audio_ms")) : 0,
        jitter_midi_ms: variable_struct_exists(parsed, "jitter_midi_ms") ? real(variable_struct_get(parsed, "jitter_midi_ms")) : 0,
        timestamp: variable_struct_exists(parsed, "timestamp") ? real(variable_struct_get(parsed, "timestamp")) : timing_get_engine_now_ms()
    };
    timing_calibration_log_add("info", "Imported calibration result from " + path);
    return true;
}

/// @function timing_calibration_find_loopmidi_devices()
/// @description Find loopMIDI input/output ports by name; if not found, falls back to active globals and reports whether loopMIDI was found.
/// @returns Struct {input_index, output_index, input_name, output_name}
function timing_calibration_find_loopmidi_devices() {
    var in_idx = variable_global_exists("midi_input_device") ? floor(real(global.midi_input_device)) : 0;
    var out_idx = variable_global_exists("midi_output_device") ? floor(real(global.midi_output_device)) : 0;
    var in_count = midi_input_device_count();
    var out_count = midi_output_device_count();
    var in_valid = (in_count > 0 && in_idx >= 0 && in_idx < in_count);
    var out_valid = (out_count > 0 && out_idx >= 0 && out_idx < out_count);
    var in_name = in_valid ? midi_input_device_name(in_idx) : "";
    var out_name = out_valid ? midi_output_device_name(out_idx) : "";

    // For internal loopback calibration, always prefer explicit loopMIDI ports when present.
    var found_loop_input = false;
    var found_loop_output = false;
    for (var i = 0; i < in_count; i++) {
        var nm_in = string_lower(string(midi_input_device_name(i)));
        if (string_pos("loopmidi", nm_in) > 0 || string_pos("loop midi", nm_in) > 0) {
            in_idx = i;
            in_name = midi_input_device_name(i);
            in_valid = true;
            found_loop_input = true;
            break;
        }
    }

    for (var j = 0; j < out_count; j++) {
        var nm_out = string_lower(string(midi_output_device_name(j)));
        if (string_pos("loopmidi", nm_out) > 0 || string_pos("loop midi", nm_out) > 0) {
            out_idx = j;
            out_name = midi_output_device_name(j);
            out_valid = true;
            found_loop_output = true;
            break;
        }
    }

    // Final clamp fallback if no valid selection found.
    if (!in_valid && in_count > 0) {
        in_idx = 0;
        in_name = midi_input_device_name(0);
    }
    if (!out_valid && out_count > 0) {
        out_idx = 0;
        out_name = midi_output_device_name(0);
    }

    return {
        input_index: in_idx,
        output_index: out_idx,
        input_name: in_name,
        output_name: out_name,
        found_loop_input: found_loop_input,
        found_loop_output: found_loop_output
    };
}

/// @function timing_calibration_should_suppress_midi_thru()
/// @description Return true while MIDI loopback calibration is active to prevent MIDI thru feedback loops.
/// @returns Bool
function timing_calibration_should_suppress_midi_thru() {
    var state = timing_calibration_ensure_state();
    return is_struct(state.midi_loopback) && bool(state.midi_loopback.active ?? false);
}

/// @function timing_calibration_start_midi_loopback(_trials)
/// @description Start internal MIDI loopback calibration.
/// @param {real} _trials Number of loopback trials.
/// @returns {bool} Whether the test started.
/// @reads global.midi_output_readiness, MIDI devices and calibration state
/// @writes global.midi_output_readiness, global.timing_calibration.midi_loopback, global.timing_calibration.calibration_logs, MIDI devices
/// @objects none
/// @callers calibration UI and timing_calibration_dev_run_midi_loopback
function timing_calibration_start_midi_loopback(_trials = 20) {
    var state = timing_calibration_ensure_state();
    var trials = max(1, floor(real(_trials)));
    var ports = timing_calibration_find_loopmidi_devices();
    if (!bool(ports.found_loop_input ?? false) || !bool(ports.found_loop_output ?? false)) {
        show_debug_message("[CAL_LOOPBACK] warning: loopMIDI port(s) not found; using currently selected devices."
            + " | found_in=" + string(bool(ports.found_loop_input ?? false))
            + " | found_out=" + string(bool(ports.found_loop_output ?? false))
            + " | selected_in='" + string(ports.input_name) + "'"
            + " | selected_out='" + string(ports.output_name) + "'");
        timing_calibration_log_add("warning", {
            mode: "midi_loopback",
            reason: "missing_loopmidi_ports",
            found_loop_input: bool(ports.found_loop_input ?? false),
            found_loop_output: bool(ports.found_loop_output ?? false),
            selected_input_name: string(ports.input_name),
            selected_output_name: string(ports.output_name)
        });
    }

    timing_calibration_logs_reset();
    timing_calibration_log_add("info", {
        mode: "midi_loopback",
        trials: trials,
        input_name: ports.input_name,
        output_name: ports.output_name
    });

    state.midi_loopback = {
        active: true,
        status: "running",
        total_trials: trials,
        completed_trials: 0,
        awaiting_receive: false,
        note: 65,
        velocity: 110,
        channel: 0,
        cycle_interval_ms: 1000,
        pulse_duration_ms: 500,
        next_send_ms: timing_get_engine_now_ms(),
        note_off_due_ms: 0,
        pulse_note_off_sent: true,
        last_send_ms: 0,
        timeout_ms: 1000,
        send_times: [],
        latency_pairs_ms: [],
        rx_note_on_total: 0,
        rx_note_on_match_total: 0,
        rx_note_on_mismatch_total: 0,
        manual_poll_enabled_by_loopback: true,
        prev_input_device: variable_global_exists("midi_input_device") ? floor(real(global.midi_input_device)) : 0,
        prev_output_device: variable_global_exists("midi_output_device") ? floor(real(global.midi_output_device)) : 0,
        prev_input_name: variable_global_exists("midi_input_device_name") ? string(global.midi_input_device_name) : "",
        prev_output_name: variable_global_exists("midi_output_device_name") ? string(global.midi_output_device_name) : "",
        loop_input_device: floor(real(ports.input_index)),
        loop_output_device: floor(real(ports.output_index))
    };

    global.midi_input_device = state.midi_loopback.loop_input_device;
    global.midi_output_device = state.midi_loopback.loop_output_device;
    midi_input_device_open(global.midi_input_device);
    if (global.midi_output_readiness.device == global.midi_output_device
        && global.midi_output_device >= 0 && global.midi_output_device < midi_output_device_count()
        && !midi_output_device_is_open(global.midi_output_device)) {
        MIDI_output_readiness_invalidate("MIDI output is being reopened by calibration.");
    }
    midi_output_device_open(global.midi_output_device);
    MIDI_enable_manual_polling();
    if (midi_input_device_count() > 0 && global.midi_input_device >= 0 && global.midi_input_device < midi_input_device_count()) {
        global.midi_input_device_name = midi_input_device_name(global.midi_input_device);
    }
    if (midi_output_device_count() > 0 && global.midi_output_device >= 0 && global.midi_output_device < midi_output_device_count()) {
        global.midi_output_device_name = midi_output_device_name(global.midi_output_device);
    }

    state.last_message = "MIDI loopback calibration started (" + string(trials) + " trials).";
    show_debug_message("[CAL_LOOPBACK] start in=" + string(state.midi_loopback.loop_input_device)
        + " '" + string(global.midi_input_device_name) + "'"
        + " | out=" + string(state.midi_loopback.loop_output_device)
        + " '" + string(global.midi_output_device_name) + "'"
        + " | pulse_ms=" + string(state.midi_loopback.pulse_duration_ms)
        + " | cycle_ms=" + string(state.midi_loopback.cycle_interval_ms)
        + " | trials=" + string(trials));
    if (string_lower(string(global.midi_input_device_name)) == string_lower(string(global.midi_output_device_name))) {
        show_debug_message("[CAL_LOOPBACK] warning: input/output resolved to the same device; two-port roundtrip may not work.");
    }
    return true;
}

/// @function timing_calibration_finish_midi_loopback(_ok)
/// @description Finalize MIDI loopback test, compute latency/jitter, restore previous MIDI devices, and persist result.
/// @param _ok Whether run completed successfully
/// @returns Struct calibration result
function timing_calibration_finish_midi_loopback(_ok) {
    var state = timing_calibration_ensure_state();
    var ml = state.midi_loopback;
    var vals = is_struct(ml) && is_array(ml.latency_pairs_ms) ? ml.latency_pairs_ms : [];

    var n = array_length(vals);
    var run_ok = bool(_ok) && (n > 0);
    var latency_mean = 0;
    if (n > 0) {
        for (var i = 0; i < n; i++) latency_mean += real(vals[i]);
        latency_mean /= n;
    }

    var variance = 0;
    if (n > 0) {
        for (var j = 0; j < n; j++) {
            var d = real(vals[j]) - latency_mean;
            variance += d * d;
        }
        variance /= n;
    }
    var jitter = sqrt(max(0, variance));

    if (run_ok) {
        state.calibration_result.midi_internal_offset_ms = latency_mean;
        state.calibration_result.jitter_midi_ms = jitter;
        state.calibration_result.timestamp = timing_get_engine_now_ms();
    }

    if (is_struct(ml)) {
        if (bool(ml.note_on_pending ?? false)) {
            var status_off = 128 + floor(real(ml.channel ?? 0));
            var note = floor(real(ml.note ?? 65));
            midi_output_message_send_short(global.midi_output_device, status_off, note, 0);
            ml.note_on_pending = false;
            ml.pulse_note_off_sent = true;
        }
        global.midi_input_device = floor(real(ml.prev_input_device ?? global.midi_input_device));
        global.midi_output_device = floor(real(ml.prev_output_device ?? global.midi_output_device));
        global.midi_input_device_name = string(ml.prev_input_name ?? global.midi_input_device_name);
        global.midi_output_device_name = string(ml.prev_output_name ?? global.midi_output_device_name);
        if (bool(ml.manual_poll_enabled_by_loopback ?? false)) {
            MIDI_disable_manual_polling();
        }
    }

    state.midi_loopback = { active: false, status: run_ok ? "done" : "error" };
    state.last_message = run_ok
        ? "MIDI loopback complete: latency=" + string_format(latency_mean, 0, 2) + " ms, jitter=" + string_format(jitter, 0, 2) + " ms"
        : "MIDI loopback failed: no valid receive samples.";
    var _send_count = is_struct(ml) && is_array(ml.send_times) ? array_length(ml.send_times) : 0;
    var _rx_total = is_struct(ml) ? floor(real(ml.rx_note_on_total ?? 0)) : 0;
    var _rx_match_total = is_struct(ml) ? floor(real(ml.rx_note_on_match_total ?? 0)) : 0;
    var _rx_mismatch_total = is_struct(ml) ? floor(real(ml.rx_note_on_mismatch_total ?? 0)) : 0;
    var _loopback_summary = "[CAL_LOOPBACK] " + string(state.last_message)
        + " | trials=" + string(n)
        + " | sends=" + string(_send_count)
        + " | rx_note_on_total=" + string(_rx_total)
        + " | rx_note_on_match_total=" + string(_rx_match_total)
        + " | rx_note_on_mismatch_total=" + string(_rx_mismatch_total)
        + " | offset_ms=" + string_format(latency_mean, 0, 2)
        + " | jitter_ms=" + string_format(jitter, 0, 2);
    show_debug_message(_loopback_summary);

    if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)
        && variable_struct_exists(global.timeline_cfg, "score_lane_debug_file_log")
        && bool(global.timeline_cfg.score_lane_debug_file_log)) {
        var _log_path = variable_struct_exists(global.timeline_cfg, "score_lane_debug_file_path")
            ? string(variable_struct_get(global.timeline_cfg, "score_lane_debug_file_path"))
            : "score_lane_debug.log";
        if (_log_path == "") _log_path = "score_lane_debug.log";
        var _f = file_text_open_append(_log_path);
        if (_f != -1) {
            file_text_write_string(_f, _loopback_summary);
            file_text_writeln(_f);
            file_text_close(_f);
        }
    }
    timing_calibration_log_add(run_ok ? "info" : "error", {
        completed_trials: n,
        midi_internal_offset_ms: latency_mean,
        jitter_midi_ms: jitter
    });

    if (run_ok && script_exists(asset_get_index("scoring_player_settings_save_for_player")) && variable_global_exists("current_player_id")) {
        scoring_player_settings_save_for_player(global.current_player_id);
    }

    return state.calibration_result;
}

/// @function timing_calibration_step_midi_loopback()
/// @description Update MIDI loopback calibration runner. Call once per step.
/// @returns Bool active
function timing_calibration_step_midi_loopback() {
    var state = timing_calibration_ensure_state();
    var ml = state.midi_loopback;
    if (!is_struct(ml) || !bool(ml.active ?? false)) return false;

    var now = timing_get_engine_now_ms();
    var _pulse_note_off_sent = variable_struct_exists(ml, "pulse_note_off_sent")
        ? bool(variable_struct_get(ml, "pulse_note_off_sent"))
        : true;
    var _last_send_ms = variable_struct_exists(ml, "last_send_ms")
        ? real(variable_struct_get(ml, "last_send_ms"))
        : 0;
    var _pulse_duration_ms = variable_struct_exists(ml, "pulse_duration_ms")
        ? real(variable_struct_get(ml, "pulse_duration_ms"))
        : 500;
    if (!_pulse_note_off_sent && _last_send_ms > 0 && now - _last_send_ms >= _pulse_duration_ms) {
        var status_off_pulse = 128 + floor(real(ml.channel ?? 0));
        var note_pulse = floor(real(ml.note ?? 65));
        midi_output_message_send_short(global.midi_output_device, status_off_pulse, note_pulse, 0);
        ml.note_on_pending = false;
        ml.pulse_note_off_sent = true;
    }

    if (bool(ml.awaiting_receive ?? false)) {
        if (now - real(ml.last_send_ms ?? 0) > real(ml.timeout_ms ?? 500)) {
            if (bool(ml.note_on_pending ?? false)) {
                var status_off = 128 + floor(real(ml.channel ?? 0));
                var note = floor(real(ml.note ?? 65));
                midi_output_message_send_short(global.midi_output_device, status_off, note, 0);
                ml.note_on_pending = false;
                ml.pulse_note_off_sent = true;
            }
            timing_calibration_log_add("error", {
                event: "timeout",
                trial: floor(real(ml.completed_trials ?? 0)) + 1
            });
            // Advance trial index on timeout so runs can terminate even without loopback receive.
            ml.completed_trials = floor(real(ml.completed_trials ?? 0)) + 1;
            ml.awaiting_receive = false;
            ml.next_send_ms = max(now, real(ml.last_send_ms ?? now) + real(ml.cycle_interval_ms ?? 1000));
        }
        state.midi_loopback = ml;
        return true;
    }

    if (floor(real(ml.completed_trials ?? 0)) >= floor(real(ml.total_trials ?? 0))) {
        timing_calibration_finish_midi_loopback(true);
        return false;
    }

    if (now < real(ml.next_send_ms ?? 0)) {
        state.midi_loopback = ml;
        return true;
    }

    var status_on = 144 + floor(real(ml.channel ?? 0));
    var note = floor(real(ml.note ?? 65));
    var vel = floor(real(ml.velocity ?? 110));

    midi_output_message_send_short(global.midi_output_device, status_on, note, vel);

    ml.last_send_ms = now;
    ml.note_off_due_ms = now + real(ml.pulse_duration_ms ?? 500);
    ml.awaiting_receive = true;
    ml.note_on_pending = true;
    ml.pulse_note_off_sent = false;
    array_push(ml.send_times, now);
    timing_calibration_log_add("send", {
        trial: floor(real(ml.completed_trials ?? 0)) + 1,
        note: note,
        channel: floor(real(ml.channel ?? 0))
    });

    state.midi_loopback = ml;
    return true;
}

/// @function timing_calibration_on_midi_message(_status_type, _note_midi, _velocity, _channel)
/// @description Calibration receive hook called from MIDI_process_messages for each MIDI message.
/// @param _status_type MIDI status high nibble (128/144)
/// @param _note_midi MIDI note number
/// @param _velocity MIDI velocity
/// @param _channel MIDI channel
function timing_calibration_on_midi_message(_status_type, _note_midi, _velocity, _channel) {
    var state = timing_calibration_ensure_state();
    var ml = state.midi_loopback;
    if (!is_struct(ml) || !bool(ml.active ?? false)) return;

    var status_type = floor(real(_status_type));
    var note = floor(real(_note_midi));
    var vel = floor(real(_velocity));
    var chan = floor(real(_channel));
    if (!(status_type == 144 && vel > 0)) return;

    ml.rx_note_on_total = floor(real(ml.rx_note_on_total ?? 0)) + 1;
    var expected_note = floor(real(ml.note ?? 65));
    var expected_chan = floor(real(ml.channel ?? 0));
    if (note != expected_note || chan != expected_chan) {
        ml.rx_note_on_mismatch_total = floor(real(ml.rx_note_on_mismatch_total ?? 0)) + 1;
        state.midi_loopback = ml;
        return;
    }

    ml.rx_note_on_match_total = floor(real(ml.rx_note_on_match_total ?? 0)) + 1;
    if (!bool(ml.awaiting_receive ?? false)) {
        state.midi_loopback = ml;
        return;
    }

    var now = timing_get_engine_now_ms();
    var send_ms = real(ml.last_send_ms ?? now);
    var latency_ms = max(0, now - send_ms);

    array_push(ml.latency_pairs_ms, latency_ms);
    ml.awaiting_receive = false;
    ml.completed_trials = floor(real(ml.completed_trials ?? 0)) + 1;
    ml.next_send_ms = max(now, send_ms + real(ml.cycle_interval_ms ?? 1000));

    timing_calibration_log_add("receive", {
        trial: ml.completed_trials,
        note: note,
        channel: chan,
        latency_ms: latency_ms
    });

    state.midi_loopback = ml;
}

/// @function apply_calibration_offset(_subsystem, _raw_timestamp_ms)
/// @description Apply loaded calibration offset for the requested subsystem.
/// @param _subsystem audio|midi_in|midi_out
/// @param _raw_timestamp_ms Raw timestamp
/// @returns Adjusted timestamp in ms
function apply_calibration_offset(_subsystem, _raw_timestamp_ms) {
    var sub = string_lower(string(_subsystem));
    var t = real(_raw_timestamp_ms);
    var offset_ms = 0;

    if (sub == "audio") {
        if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "audio_output_offset_ms")) {
            offset_ms = real(variable_struct_get(global.timeline_cfg, "audio_output_offset_ms"));
        }
    } else if (sub == "midi_in") {
        if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "input_capture_offset_ms")) {
            offset_ms = real(variable_struct_get(global.timeline_cfg, "input_capture_offset_ms"));
        }
    } else if (sub == "midi_out") {
        offset_ms = 0;
    }

    return t + offset_ms;
}

/// @function timing_calibration_dev_run_midi_loopback(_trials)
/// @description Developer helper to run MIDI loopback calibration.
/// @returns Bool started
function timing_calibration_dev_run_midi_loopback(_trials = 20) {
    return timing_calibration_start_midi_loopback(_trials);
}

/// @function timing_calibration_start_external_audio_loopback(_trials)
/// @description Start external audio loopback calibration.
/// @param {real} _trials Number of pulse trials.
/// @returns {bool} Whether the test started.
/// @reads MIDI devices and calibration state
/// @writes global.timing_calibration.external_audio_loopback, global.timing_calibration.calibration_logs, MIDI devices and recorder
/// @objects none
/// @callers calibration UI and timing_calibration_dev_run_external_audio_loopback
function timing_calibration_start_external_audio_loopback(_trials = 20) {
    var state = timing_calibration_ensure_state();
    var trials = max(1, floor(real(_trials)));
    // Start audio recording from input device (typically line-in from loopback cable)
    var audio_rec_index = -1;
    if (audio_get_recorder_count() > 0) {
        audio_rec_index = audio_start_recording(0);
    }

    state.external_audio_loopback = {
        active: true,
        status: "running",
        detection_mode: "real_audio_onset",
        total_trials: trials,
        completed_trials: 0,
        note: 69,
        velocity: 127,
        channel: 0,
        cycle_interval_ms: 1000,
        pulse_duration_ms: 180,
        next_send_ms: timing_get_engine_now_ms(),
        last_send_ms: 0,
        note_on_pending: false,
        pulse_note_off_sent: true,
        awaiting_audio: false,
        send_times: [],
        latency_pairs_ms: [],
        registered_samples: 0,
        recorder_channel_index: audio_rec_index,
        recording_start_ms: timing_get_engine_now_ms(),
        audio_frames_processed: 0,
        async_packet_count: 0,
        async_channel_mismatch_count: 0,
        last_async_ms: 0,
        detection_threshold: 0.002,
        detection_ratio: 4.0,
        detect_min_latency_ms: 3,
        detect_max_latency_ms: 600,
        warmup_end_ms: timing_get_engine_now_ms() + 300,
        noise_floor_ema: 0,
        noise_floor_ready: false,
        prev_audio_level: 0,
        max_audio_level_seen: 0,
        max_window_level_seen: 0,
        sample_rate: 48000
    };

    timing_calibration_log_add("info", {
        mode: "external_audio_loopback",
        trials: trials,
        midi_out_name: variable_global_exists("midi_output_device_name") ? string(global.midi_output_device_name) : "",
        audio_recorder_index: audio_rec_index,
        detection_mode: "real_audio_onset"
    });

    state.last_message = "External audio loopback started (" + string(trials) + " pulses; real audio onset detection).";
    show_debug_message("[CAL_EXT_AUDIO] start out='" + string(variable_global_exists("midi_output_device_name") ? global.midi_output_device_name : "")
        + "' | pulse_ms=" + string(state.external_audio_loopback.pulse_duration_ms)
        + " | cycle_ms=" + string(state.external_audio_loopback.cycle_interval_ms)
        + " | trials=" + string(trials)
        + " | audio_recorder=" + string(audio_rec_index)
        + " | detect_mode=" + string(state.external_audio_loopback.detection_mode));
    return true;
}

/// @function timing_calibration_on_audio_recording_async(_async_map)
/// @description Process Audio Recording async chunks and register onset timings for external loopback.
/// @param _async_map async_load ds_map from Audio Recording event
/// @returns Bool handled
function timing_calibration_on_audio_recording_async(_async_map) {
    var state = timing_calibration_ensure_state();
    var ext = state.external_audio_loopback;
    if (!is_struct(ext) || !bool(ext.active ?? false)) return false;
    if (!is_struct(_async_map) && !is_real(_async_map)) {
        // async_load is a DS map id, so just proceed with accessors below.
    }

    var ch_idx = floor(real(_async_map[? "channel_index"]));
    var expected_ch = floor(real(ext.recorder_channel_index ?? -1));
    if (expected_ch < 0 || ch_idx != expected_ch) {
        ext.async_channel_mismatch_count = floor(real(ext.async_channel_mismatch_count ?? 0)) + 1;
        state.external_audio_loopback = ext;
        return false;
    }

    var tmp_buf = floor(real(_async_map[? "buffer_id"]));
    var data_len = floor(real(_async_map[? "data_len"]));
    if (tmp_buf < 0 || data_len <= 0) return false;

    ext.async_packet_count = floor(real(ext.async_packet_count ?? 0)) + 1;
    ext.last_async_ms = timing_get_engine_now_ms();

    var channels = 2;
    var bytes_per_sample = 4;
    var sample_rate = max(1, real(ext.sample_rate ?? 48000));
    var bytes_per_frame = max(1, channels * bytes_per_sample);
    var frames = floor(data_len / bytes_per_frame);
    if (frames <= 0) return false;

    var now_ms = timing_get_engine_now_ms();
    var frame_cursor = floor(real(ext.audio_frames_processed ?? 0));
    var threshold = real(ext.detection_threshold ?? 0.05);
    var min_lat_ms = real(ext.detect_min_latency_ms ?? 3);
    var max_lat_ms = real(ext.detect_max_latency_ms ?? 250);
    var prev_level = real(ext.prev_audio_level ?? 0);

    buffer_seek(tmp_buf, buffer_seek_start, 0);
    var packet_peak = 0;

    for (var i = 0; i < frames; i++) {
        var l = buffer_read(tmp_buf, buffer_f32);
        var r = buffer_read(tmp_buf, buffer_f32);
        var level = max(abs(real(l)), abs(real(r)));
        if (level > packet_peak) packet_peak = level;

        prev_level = level;
    }

    ext.audio_frames_processed = frame_cursor + frames;
    ext.prev_audio_level = prev_level;
    ext.max_audio_level_seen = max(real(ext.max_audio_level_seen ?? 0), packet_peak);

    // Track ambient level while idle so threshold adapts to the real input noise floor.
    var now_floor_ms = timing_get_engine_now_ms();
    var floor_alpha = 0.08;
    if (!bool(ext.awaiting_audio ?? false)) {
        var floor_prev = real(ext.noise_floor_ema ?? 0);
        if (!bool(ext.noise_floor_ready ?? false)) {
            ext.noise_floor_ema = packet_peak;
            ext.noise_floor_ready = true;
        } else {
            ext.noise_floor_ema = floor_prev + (packet_peak - floor_prev) * floor_alpha;
        }
    }

    if (now_floor_ms < real(ext.warmup_end_ms ?? 0)) {
        state.external_audio_loopback = ext;
        return true;
    }

    if (ext.awaiting_audio) {
        ext.max_window_level_seen = max(real(ext.max_window_level_seen ?? 0), packet_peak);
        var send_ms = real(ext.last_send_ms ?? now_ms);
        var dt_now = now_ms - send_ms;
        var floor_now = real(ext.noise_floor_ema ?? 0);
        var rel_thresh = max(threshold, floor_now * real(ext.detection_ratio ?? 4.0), floor_now + 0.001);
        if (dt_now >= min_lat_ms && dt_now <= max_lat_ms && packet_peak >= rel_thresh) {
            var latency_ms = max(0, dt_now);
            timing_calibration_external_audio_register_sample(latency_ms);
            ext.awaiting_audio = false;
            ext.completed_trials = floor(real(ext.completed_trials ?? 0)) + 1;

            timing_calibration_log_add("audio_detect", {
                mode: "external_audio_loopback",
                trial: ext.completed_trials,
                latency_ms: latency_ms,
                threshold: rel_thresh,
                noise_floor: floor_now,
                packet_peak: packet_peak
            });
        }
    }

    state.external_audio_loopback = ext;
    return true;
}

/// @function timing_calibration_external_audio_register_sample(_latency_ms)
/// @description Register one measured external-audio latency sample in ms.
/// @param _latency_ms Measured latency in ms for a trial
/// @returns Bool true when accepted
/// @writes global.timing_calibration.external_audio_loopback
function timing_calibration_external_audio_register_sample(_latency_ms) {
    var state = timing_calibration_ensure_state();
    var ext = state.external_audio_loopback;
    if (!is_struct(ext) || !bool(ext.active ?? false)) return false;

    var sample_ms = max(0, real(_latency_ms));
    array_push(ext.latency_pairs_ms, sample_ms);
    ext.registered_samples = floor(real(ext.registered_samples ?? 0)) + 1;

    timing_calibration_log_add("receive", {
        mode: "external_audio_loopback",
        sample_index: ext.registered_samples,
        latency_ms: sample_ms
    });

    state.external_audio_loopback = ext;
    return true;
}

/// @function timing_calibration_finish_external_audio_loopback(_ok)
/// @description Finalize external audio loopback, compute audio offset/jitter from registered samples, and apply audio offset.
/// @param _ok Whether run completed successfully
/// @returns Struct calibration result
function timing_calibration_finish_external_audio_loopback(_ok) {
    var state = timing_calibration_ensure_state();
    var ext = state.external_audio_loopback;
    var vals = is_struct(ext) && is_array(ext.latency_pairs_ms) ? ext.latency_pairs_ms : [];
    var detection_mode = is_struct(ext) ? string(ext.detection_mode ?? "") : "";
    var is_real_mode = (detection_mode == "real_audio_onset");

    var n = array_length(vals);
    var run_ok = bool(_ok) && is_real_mode && (n > 0);
    var latency_mean = 0;
    if (n > 0) {
        for (var i = 0; i < n; i++) latency_mean += real(vals[i]);
        latency_mean /= n;
    }

    var variance = 0;
    if (n > 0) {
        for (var j = 0; j < n; j++) {
            var d = real(vals[j]) - latency_mean;
            variance += d * d;
        }
        variance /= n;
    }
    var jitter = sqrt(max(0, variance));

    if (run_ok) {
        state.calibration_result.audio_output_offset_ms = latency_mean;
        state.calibration_result.jitter_audio_ms = jitter;
        state.calibration_result.timestamp = timing_get_engine_now_ms();
        var cur_offsets = timing_calibration_get_current_offsets();
        timing_calibration_apply_offsets(latency_mean, real(cur_offsets.visual_alignment_offset_ms ?? 0), "external-audio-loopback");
    }

    if (is_struct(ext) && bool(ext.note_on_pending ?? false)) {
        var status_off = 128 + floor(real(ext.channel ?? 0));
        var note = floor(real(ext.note ?? 65));
        midi_output_message_send_short(global.midi_output_device, status_off, note, 0);
    }

    // Stop audio recording if active
    if (is_struct(ext) && floor(real(ext.recorder_channel_index ?? -1)) >= 0) {
        audio_stop_recording(floor(real(ext.recorder_channel_index)));
    }

    state.external_audio_loopback = { active: false, status: run_ok ? "done" : "error" };
    state.last_message = run_ok
        ? "External audio loopback complete: latency=" + string_format(latency_mean, 0, 2) + " ms, jitter=" + string_format(jitter, 0, 2) + " ms"
        : "External audio loopback failed: no registered audio samples.";

    var _send_count = is_struct(ext) && is_array(ext.send_times) ? array_length(ext.send_times) : 0;
    var _sample_count = is_struct(ext) ? floor(real(ext.registered_samples ?? 0)) : 0;
    var _packet_count = is_struct(ext) ? floor(real(ext.async_packet_count ?? 0)) : 0;
    var _channel_mismatch_count = is_struct(ext) ? floor(real(ext.async_channel_mismatch_count ?? 0)) : 0;
    var _max_audio_level = is_struct(ext) ? real(ext.max_audio_level_seen ?? 0) : 0;
    var _max_window_level = is_struct(ext) ? real(ext.max_window_level_seen ?? 0) : 0;
    var _noise_floor = is_struct(ext) ? real(ext.noise_floor_ema ?? 0) : 0;
    var _summary = "[CAL_EXT_AUDIO] " + string(state.last_message)
        + " | trials=" + string(n)
        + " | sends=" + string(_send_count)
        + " | samples=" + string(_sample_count)
        + " | async_packets=" + string(_packet_count)
        + " | async_ch_mismatch=" + string(_channel_mismatch_count)
        + " | peak=" + string_format(_max_audio_level, 0, 4)
        + " | peak_window=" + string_format(_max_window_level, 0, 4)
        + " | noise_floor=" + string_format(_noise_floor, 0, 4)
        + " | offset_ms=" + string_format(latency_mean, 0, 2)
        + " | jitter_ms=" + string_format(jitter, 0, 2);
    show_debug_message(_summary);

    if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)
        && variable_struct_exists(global.timeline_cfg, "score_lane_debug_file_log")
        && bool(global.timeline_cfg.score_lane_debug_file_log)) {
        var _log_path = variable_struct_exists(global.timeline_cfg, "score_lane_debug_file_path")
            ? string(variable_struct_get(global.timeline_cfg, "score_lane_debug_file_path"))
            : "score_lane_debug.log";
        if (_log_path == "") _log_path = "score_lane_debug.log";
        var _f = file_text_open_append(_log_path);
        if (_f != -1) {
            file_text_write_string(_f, _summary);
            file_text_writeln(_f);
            file_text_close(_f);
        }
    }

    timing_calibration_log_add(run_ok ? "info" : "error", {
        mode: "external_audio_loopback",
        completed_trials: n,
        audio_output_offset_ms: latency_mean,
        jitter_audio_ms: jitter
    });

    if (run_ok && script_exists(asset_get_index("scoring_player_settings_save_for_player")) && variable_global_exists("current_player_id")) {
        scoring_player_settings_save_for_player(global.current_player_id);
    }

    return state.calibration_result;
}

/// @function timing_calibration_step_external_audio_loopback()
/// @description Update external audio loopback pulse runner. Emits pulse trials and waits for async audio onset detection.
/// @returns Bool active
function timing_calibration_step_external_audio_loopback() {
    var state = timing_calibration_ensure_state();
    var ext = state.external_audio_loopback;
    if (!is_struct(ext) || !bool(ext.active ?? false)) return false;

    var now = timing_get_engine_now_ms();
    var pulse_sent = bool(ext.pulse_note_off_sent ?? true);
    var last_send_ms = real(ext.last_send_ms ?? 0);
    var pulse_duration_ms = real(ext.pulse_duration_ms ?? 30);
    
    // Send note-off after pulse duration
    if (!pulse_sent && last_send_ms > 0 && now - last_send_ms >= pulse_duration_ms) {
        var status_off_pulse = 128 + floor(real(ext.channel ?? 0));
        var note_pulse = floor(real(ext.note ?? 65));
        midi_output_message_send_short(global.midi_output_device, status_off_pulse, note_pulse, 0);
        ext.note_on_pending = false;
        ext.pulse_note_off_sent = true;
    }

    // Timeout if async audio detection did not find onset in time.
    if (ext.awaiting_audio && now - last_send_ms > real(ext.detect_max_latency_ms ?? 250)) {
        // Timeout: no audio detected
        ext.awaiting_audio = false;
        ext.completed_trials = floor(real(ext.completed_trials ?? 0)) + 1;
        
        timing_calibration_log_add("audio_timeout", {
            mode: "external_audio_loopback",
            trial: ext.completed_trials,
            peak_window: real(ext.max_window_level_seen ?? 0),
            threshold: real(ext.detection_threshold ?? 0)
        });
        ext.max_window_level_seen = 0;
    }

    if (floor(real(ext.completed_trials ?? 0)) >= floor(real(ext.total_trials ?? 0))) {
        timing_calibration_finish_external_audio_loopback(true);
        return false;
    }

    if (now < real(ext.next_send_ms ?? 0)) {
        state.external_audio_loopback = ext;
        return true;
    }

    var status_on = 144 + floor(real(ext.channel ?? 0));
    var note = floor(real(ext.note ?? 65));
    var vel = floor(real(ext.velocity ?? 110));
    midi_output_message_send_short(global.midi_output_device, status_on, note, vel);

    ext.last_send_ms = now;
    ext.note_on_pending = true;
    ext.pulse_note_off_sent = false;
    ext.awaiting_audio = true;
    ext.next_send_ms = now + real(ext.cycle_interval_ms ?? 1000);
    array_push(ext.send_times, now);

    timing_calibration_log_add("send", {
        mode: "external_audio_loopback",
        trial: floor(real(ext.completed_trials ?? 0)) + 1,
        note: note,
        channel: floor(real(ext.channel ?? 0))
    });

    state.external_audio_loopback = ext;
    return true;
}

/// @function timing_calibration_dev_run_external_audio_loopback(_trials)
/// @description Developer helper to run external audio loopback pulse stage.
/// @returns Bool started
function timing_calibration_dev_run_external_audio_loopback(_trials = 20) {
    return timing_calibration_start_external_audio_loopback(_trials);
}

/// @function timing_calibration_dev_export_logs(_path)
/// @description Developer helper to export current calibration logs.
/// @returns Export path string or empty string on failure
function timing_calibration_dev_export_logs(_path = "") {
    return timing_calibration_export_logs(_path);
}

/// @function timing_calibration_dev_import_results(_path)
/// @description Developer helper to import a calibration result JSON file.
/// @returns Bool success
function timing_calibration_dev_import_results(_path) {
    return timing_calibration_import_result_json(_path);
}

/// @function timing_calibration_dev_view_current()
/// @description Developer helper to inspect current calibration result object.
/// @returns Calibration result struct
function timing_calibration_dev_view_current() {
    var state = timing_calibration_ensure_state();
    return state.calibration_result;
}

/// @function timing_calibration_summarize_ring_buffer(_buf, _count)
/// @description Compute p50/p95/p99/max/n stats from a numeric ring buffer snapshot.
/// @param _buf Numeric array buffer
/// @param _count Number of valid samples in buffer
/// @returns Struct {p50, p95, p99, max, n}
function timing_calibration_summarize_ring_buffer(_buf, _count) {
    var n = min(array_length(_buf), max(0, floor(real(_count))));
    if (n <= 0) {
        return { p50: 0, p95: 0, p99: 0, max: 0, n: 0 };
    }

    var vals = array_create(n, 0);
    for (var i = 0; i < n; i++) {
        vals[i] = max(0, real(_buf[i]));
    }
    array_sort(vals, true);

    var i50 = floor((n - 1) * 0.50);
    var i95 = floor((n - 1) * 0.95);
    var i99 = floor((n - 1) * 0.99);
    return {
        p50: real(vals[i50]),
        p95: real(vals[i95]),
        p99: real(vals[i99]),
        max: real(vals[n - 1]),
        n: n
    };
}

/// @function perf_report_metric_buffer_create(_capacity)
/// @description Create a fixed-capacity metric ring buffer for one report scope.
/// @param {real} _capacity Maximum retained samples.
/// @returns {struct} Metric buffer state.
/// @reads none
/// @writes none
/// @objects none
/// @callers perf_report_metrics_create
function perf_report_metric_buffer_create(_capacity) {
    var capacity = max(8, floor(real(_capacity)));
    return { values: array_create(capacity, 0), head: 0, count: 0 };
}

/// @function perf_report_metrics_create()
/// @description Create all fixed metric buffers used by one report scope.
/// @returns {struct} Metric-keyed buffer set.
/// @reads none
/// @writes none
/// @objects none
/// @callers perf_report_scope_create
function perf_report_metrics_create() {
    return {
        scheduler_late_ms: perf_report_metric_buffer_create(128),
        controller_step_interval_ms: perf_report_metric_buffer_create(256),
        controller_step_ms: perf_report_metric_buffer_create(256),
        midi_process_ms: perf_report_metric_buffer_create(256),
        game_viz_draw_ms: perf_report_metric_buffer_create(256),
        scheduler_group_proc_ms: perf_report_metric_buffer_create(128),
        midi_send_ms: perf_report_metric_buffer_create(128),
        deferred_work_ms: perf_report_metric_buffer_create(256),
        render_total_ms: perf_report_metric_buffer_create(256),
        timeline_draw_ms: perf_report_metric_buffer_create(128),
        tunestructure_draw_ms: perf_report_metric_buffer_create(128),
        gameviz_controls_draw_ms: perf_report_metric_buffer_create(128),
        gameviz_structure_draw_ms: perf_report_metric_buffer_create(128),
        notebeam_anchor_draw_ms: perf_report_metric_buffer_create(128)
    };
}

/// @function perf_report_scheduler_accuracy_create()
/// @description Create fixed whole-run scheduler accuracy counters and histograms for one report scope.
/// @returns {struct} Scheduler accuracy accumulator.
/// @reads none
/// @writes none
/// @objects none
/// @callers perf_report_scope_create
function perf_report_scheduler_accuracy_create() {
    return {
        n: 0,
        startup_n: 0,
        signed_sum_ms: 0,
        signed_min_ms: 1000000000,
        signed_max_ms: -1000000000,
        abs_sum_ms: 0,
        abs_max_ms: 0,
        startup_abs_max_ms: 0,
        early_count: 0,
        within_0_5_count: 0,
        within_1_count: 0,
        within_2_count: 0,
        within_5_count: 0,
        within_10_count: 0,
        within_20_count: 0,
        signed_hist_min_ms: -20,
        signed_hist_bin_width_ms: 0.5,
        signed_hist_counts: array_create(82, 0),
        abs_hist_bin_width_ms: 0.5,
        abs_hist_counts: array_create(42, 0)
    };
}

/// @function perf_report_scope_create(_index, _title, _filename, _start_ms, _content_end_ms, _end_ms)
/// @description Create one preallocated overall, tune-segment, or transition reporting scope.
/// @returns {struct} Report scope state.
/// @reads none
/// @writes none
/// @objects none
/// @callers perf_report_begin_run
function perf_report_scope_create(_index, _title, _filename, _start_ms, _content_end_ms, _end_ms) {
    return {
        segment_index: floor(real(_index)),
        title: string(_title),
        filename: string(_filename),
        start_ms: real(_start_ms),
        content_end_ms: real(_content_end_ms),
        end_ms: real(_end_ms),
        spike_count: 0,
        startup_spike_count: 0,
        boundary_spike_count: 0,
        scheduler_accuracy: perf_report_scheduler_accuracy_create(),
        worst_incidents: array_create(12, undefined),
        worst_incident_count: 0,
        metrics: perf_report_metrics_create()
    };
}

/// @function perf_report_begin_run(_play_id)
/// @description Initialize one authoritative report state for the accepted playback plan.
/// @param {real} _play_id Playback run identifier.
/// @returns {struct} Initialized report state.
/// @reads global.playback_context, playback/runtime configuration, MIDI devices, benchmark power label
/// @writes global.perf_report_state, global.PERF_REPORT_LATEST
/// @objects none
/// @callers tune_start
function perf_report_begin_run(_play_id) {
    var mode = "tune";
    var title = variable_global_exists("current_tune_name") ? string(global.current_tune_name) : "unknown";
    var source_segments = [];
    if (variable_global_exists("playback_context") && is_struct(global.playback_context)) {
        mode = variable_struct_exists(global.playback_context, "mode")
            ? string(variable_struct_get(global.playback_context, "mode"))
            : "tune";
        title = variable_struct_exists(global.playback_context, "display_title")
            ? string(variable_struct_get(global.playback_context, "display_title"))
            : title;
        var context_segments = variable_struct_exists(global.playback_context, "segments")
            ? variable_struct_get(global.playback_context, "segments")
            : [];
        if (is_array(context_segments)) source_segments = context_segments;
    }

    var segments = array_create(array_length(source_segments), undefined);
    for (var i = 0; i < array_length(source_segments); i++) {
        var source = source_segments[i];
        if (!is_struct(source)) continue;
        var start_ms = real(source[$ "start_ms"] ?? 0);
        var end_ms = real(source[$ "end_ms"] ?? start_ms);
        var content_end_ms = variable_struct_exists(source, "content_end_ms")
            ? real(source[$ "content_end_ms"])
            : end_ms;
        segments[i] = perf_report_scope_create(
            i,
            string(source[$ "title"] ?? ("Tune " + string(i + 1))),
            string(source[$ "filename"] ?? ""),
            start_ms,
            content_end_ms,
            end_ms
        );
    }

    var score_visible = true;
    if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)
        && variable_struct_exists(global.timeline_cfg, "timeline_score_visibility_mode")) {
        score_visible = floor(real(variable_struct_get(global.timeline_cfg, "timeline_score_visibility_mode"))) == 0;
    }

    global.perf_report_state = {
        schema_version: 3,
        active: true,
        play_id: floor(real(_play_id)),
        mode: mode,
        title: title,
        overall: perf_report_scope_create(-1, title, "", 0, 0, 0),
        segments: segments,
        transition: perf_report_scope_create(-2, "Transitions", "", 0, 0, 0),
        scheduler_startup_backlog_active: true,
        segment_switches: [],
        render_frame_accum_ms: 0,
        context: {
            scheduler_mode: string(variable_global_exists("PLAYBACK_SCHEDULER_MODE") ? global.PLAYBACK_SCHEDULER_MODE : "timesource"),
            game_step_fps: real(variable_global_exists("GAME_STEP_FPS") ? global.GAME_STEP_FPS : game_get_speed(gamespeed_fps)),
            audio_backend: playback_audio_backend_get(),
            score_visible: score_visible,
            midi_input_device: string(variable_global_exists("midi_input_device") ? global.midi_input_device : "unavailable"),
            midi_output_device: string(variable_global_exists("midi_output_device") ? global.midi_output_device : "unavailable"),
            visual_cache_enabled: bool(variable_global_exists("GV_VISUAL_CACHE_ENABLED") ? global.GV_VISUAL_CACHE_ENABLED : false),
            anchor_render_only: bool(variable_global_exists("GV_ANCHOR_RENDER_ONLY") ? global.GV_ANCHOR_RENDER_ONLY : false),
            set_prepare_total_ms: real(variable_global_exists("SET_PREP_LAST_TOTAL_MS") ? global.SET_PREP_LAST_TOTAL_MS : 0),
            set_prepare_score_ms: real(variable_global_exists("SET_PREP_LAST_SCORE_MS") ? global.SET_PREP_LAST_SCORE_MS : 0),
            set_prepare_nav_ms: real(variable_global_exists("SET_PREP_LAST_NAV_MS") ? global.SET_PREP_LAST_NAV_MS : 0),
            build_identifier: "unavailable",
            power_plan: string(variable_global_exists("PERF_BENCHMARK_POWER_MODE_LABEL")
                ? global.PERF_BENCHMARK_POWER_MODE_LABEL
                : "unavailable")
        },
        completed_summary: undefined
    };
    global.PERF_REPORT_LATEST = undefined;
    return global.perf_report_state;
}

/// @function perf_report_scheduler_incident_category(_scheduled_ms)
/// @description Categorize a scheduled group as startup, segment boundary, tune content, or transition.
/// @param {real} _scheduled_ms Playback-relative scheduled time.
/// @returns {string} Incident category.
/// @reads global.perf_report_state, global.PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS
/// @writes none
/// @objects none
/// @callers perf_report_record_scheduler_accuracy, perf_report_record_spike
function perf_report_scheduler_incident_category(_scheduled_ms) {
    var scheduled_ms = real(_scheduled_ms);
    var startup_ms = variable_global_exists("PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS")
        ? max(0, real(global.PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS))
        : 200;
    if (scheduled_ms <= startup_ms) return "startup";
    var segment_index = perf_report_resolve_segment_index(scheduled_ms);
    if (segment_index < 0) return "transition";
    var scope = global.perf_report_state.segments[segment_index];
    if (is_struct(scope) && abs(scheduled_ms - real(scope.start_ms)) <= 100) return "segment_start";
    return "tune_content";
}

/// @function perf_report_scope_store_worst_incident(_scope, _incident)
/// @description Retain a bounded top-12 list of worst scheduler incidents for one scope.
/// @param {struct} _scope Target report scope.
/// @param {struct} _incident Immutable incident record.
/// @returns none
/// @reads none
/// @writes _scope.worst_incidents, _scope.worst_incident_count
/// @objects none
/// @callers perf_report_scope_record_scheduler_accuracy
function perf_report_scope_store_worst_incident(_scope, _incident) {
    if (!is_struct(_scope) || !is_struct(_incident) || !is_array(_scope.worst_incidents)) return;
    var incidents = _scope.worst_incidents;
    var capacity = array_length(incidents);
    if (capacity <= 0) return;
    var count = clamp(floor(real(_scope.worst_incident_count)), 0, capacity);
    if (count < capacity) {
        incidents[count] = _incident;
        _scope.worst_incident_count = count + 1;
        _scope.worst_incidents = incidents;
        return;
    }
    var smallest_index = 0;
    var smallest_abs_ms = real(variable_struct_get(incidents[0], "abs_error_ms"));
    for (var i = 1; i < capacity; i++) {
        var incident_abs_ms = real(variable_struct_get(incidents[i], "abs_error_ms"));
        if (incident_abs_ms < smallest_abs_ms) {
            smallest_abs_ms = incident_abs_ms;
            smallest_index = i;
        }
    }
    if (real(variable_struct_get(_incident, "abs_error_ms")) > smallest_abs_ms) incidents[smallest_index] = _incident;
    _scope.worst_incidents = incidents;
}

/// @function perf_report_scope_record_scheduler_accuracy(_scope, _signed_error_ms, _category, _incident)
/// @description Update exact whole-run scheduler counters and fixed histograms for one scope.
/// @param {struct} _scope Target report scope.
/// @param {real} _signed_error_ms Actual minus scheduled time.
/// @param {string} _category Startup/boundary/content category.
/// @param {struct|undefined} _incident Optional bounded incident record.
/// @returns none
/// @reads none
/// @writes _scope.scheduler_accuracy, _scope.worst_incidents
/// @objects none
/// @callers perf_report_record_scheduler_accuracy
function perf_report_scope_record_scheduler_accuracy(_scope, _signed_error_ms, _category, _incident = undefined) {
    if (!is_struct(_scope) || !is_struct(_scope.scheduler_accuracy)) return;
    var accuracy = _scope.scheduler_accuracy;
    var signed_ms = real(_signed_error_ms);
    var abs_ms = abs(signed_ms);
    if (string(_category) == "startup") {
        accuracy.startup_n += 1;
        accuracy.startup_abs_max_ms = max(real(accuracy.startup_abs_max_ms), abs_ms);
        _scope.scheduler_accuracy = accuracy;
        if (is_struct(_incident)) perf_report_scope_store_worst_incident(_scope, _incident);
        return;
    }

    accuracy.n += 1;
    accuracy.signed_sum_ms += signed_ms;
    accuracy.signed_min_ms = min(real(accuracy.signed_min_ms), signed_ms);
    accuracy.signed_max_ms = max(real(accuracy.signed_max_ms), signed_ms);
    accuracy.abs_sum_ms += abs_ms;
    accuracy.abs_max_ms = max(real(accuracy.abs_max_ms), abs_ms);
    if (signed_ms < 0) accuracy.early_count += 1;
    if (abs_ms <= 0.5) accuracy.within_0_5_count += 1;
    if (abs_ms <= 1) accuracy.within_1_count += 1;
    if (abs_ms <= 2) accuracy.within_2_count += 1;
    if (abs_ms <= 5) accuracy.within_5_count += 1;
    if (abs_ms <= 10) accuracy.within_10_count += 1;
    if (abs_ms <= 20) accuracy.within_20_count += 1;

    var signed_counts = accuracy.signed_hist_counts;
    var signed_index = floor((signed_ms - real(accuracy.signed_hist_min_ms)) / real(accuracy.signed_hist_bin_width_ms)) + 1;
    signed_index = clamp(signed_index, 0, array_length(signed_counts) - 1);
    signed_counts[signed_index] += 1;
    accuracy.signed_hist_counts = signed_counts;

    var abs_counts = accuracy.abs_hist_counts;
    var abs_index = floor(abs_ms / real(accuracy.abs_hist_bin_width_ms));
    abs_index = clamp(abs_index, 0, array_length(abs_counts) - 1);
    abs_counts[abs_index] += 1;
    accuracy.abs_hist_counts = abs_counts;
    _scope.scheduler_accuracy = accuracy;
    if (is_struct(_incident)) perf_report_scope_store_worst_incident(_scope, _incident);
}

/// @function perf_report_record_scheduler_accuracy(_signed_error_ms, _actual_ms, _scheduled_ms)
/// @description Record one scheduler dispatch into whole-run overall and attributed scope accuracy data.
/// @param {real} _signed_error_ms Actual minus scheduled time.
/// @param {real} _actual_ms Actual playback-relative dispatch time.
/// @param {real} _scheduled_ms Scheduled playback-relative dispatch time.
/// @returns none
/// @reads global.perf_report_state, scheduler/timeline context
/// @writes report scheduler accuracy and bounded incidents
/// @objects none
/// @callers script_tune_callback_batched
function perf_report_record_scheduler_accuracy(_signed_error_ms, _actual_ms, _scheduled_ms) {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)
        || !bool(global.perf_report_state.active)) return;
    var signed_ms = real(_signed_error_ms);
    var abs_ms = abs(signed_ms);
    var scheduled_ms = real(_scheduled_ms);
    var category = perf_report_scheduler_incident_category(scheduled_ms);
    if (bool(global.perf_report_state.scheduler_startup_backlog_active)) {
        if (category == "startup" || abs_ms >= 20) {
            category = "startup";
        } else {
            global.perf_report_state.scheduler_startup_backlog_active = false;
        }
    }
    var segment_index = perf_report_resolve_segment_index(scheduled_ms);
    var incident = undefined;
    if (abs_ms >= 5 || category == "startup") {
        var measure = -1;
        if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)
            && variable_struct_exists(global.timeline_state, "current_measure")) {
            measure = floor(real(global.timeline_state.current_measure));
        }
        incident = {
            signed_error_ms: signed_ms,
            abs_error_ms: abs_ms,
            actual_ms: real(_actual_ms),
            scheduled_ms: scheduled_ms,
            category: category,
            segment_index: segment_index,
            group_index: variable_global_exists("tune_group_index") ? floor(real(global.tune_group_index)) : -1,
            measure: measure
        };
    }
    perf_report_scope_record_scheduler_accuracy(global.perf_report_state.overall, signed_ms, category, incident);
    if (segment_index >= 0 && segment_index < array_length(global.perf_report_state.segments)) {
        perf_report_scope_record_scheduler_accuracy(global.perf_report_state.segments[segment_index], signed_ms, category, incident);
    } else if (string(global.perf_report_state.mode) == "set") {
        perf_report_scope_record_scheduler_accuracy(global.perf_report_state.transition, signed_ms, category, incident);
    }
}

/// @function perf_report_histogram_percentile(_counts, _bin_width_ms, _percentile)
/// @description Estimate an absolute-error percentile from a fixed nonnegative histogram.
/// @returns {real} Upper edge of the percentile bin in milliseconds.
/// @reads none
/// @writes none
/// @objects none
/// @callers perf_report_scheduler_accuracy_summarize
function perf_report_histogram_percentile(_counts, _bin_width_ms, _percentile) {
    if (!is_array(_counts) || array_length(_counts) <= 0) return 0;
    var total = 0;
    for (var i = 0; i < array_length(_counts); i++) total += max(0, floor(real(_counts[i])));
    if (total <= 0) return 0;
    var target = max(1, ceil(total * clamp(real(_percentile), 0, 1)));
    var running = 0;
    for (var j = 0; j < array_length(_counts); j++) {
        running += max(0, floor(real(_counts[j])));
        if (running >= target) return (j + 1) * real(_bin_width_ms);
    }
    return array_length(_counts) * real(_bin_width_ms);
}

/// @function perf_report_scheduler_accuracy_summarize(_scope)
/// @description Build persisted whole-run scheduler accuracy bands, histograms, and sorted worst incidents.
/// @returns {struct} Completed scheduler accuracy summary.
/// @reads _scope.scheduler_accuracy, _scope.worst_incidents
/// @writes none
/// @objects none
/// @callers perf_report_scope_summarize
function perf_report_scheduler_accuracy_summarize(_scope) {
    var accuracy = _scope.scheduler_accuracy;
    var n = max(0, floor(real(accuracy.n)));
    var denominator = max(1, n);
    var incident_count = clamp(floor(real(_scope.worst_incident_count)), 0, array_length(_scope.worst_incidents));
    var incidents = array_create(incident_count, undefined);
    for (var i = 0; i < incident_count; i++) incidents[i] = _scope.worst_incidents[i];
    array_sort(incidents, function(a, b) { return real(b.abs_error_ms) - real(a.abs_error_ms); });
    return {
        n: n,
        startup_n: floor(real(accuracy.startup_n)),
        signed_mean_ms: n > 0 ? real(accuracy.signed_sum_ms) / denominator : 0,
        signed_min_ms: n > 0 ? real(accuracy.signed_min_ms) : 0,
        signed_max_ms: n > 0 ? real(accuracy.signed_max_ms) : 0,
        abs_mean_ms: n > 0 ? real(accuracy.abs_sum_ms) / denominator : 0,
        abs_p50_ms: perf_report_histogram_percentile(accuracy.abs_hist_counts, accuracy.abs_hist_bin_width_ms, 0.50),
        abs_p95_ms: perf_report_histogram_percentile(accuracy.abs_hist_counts, accuracy.abs_hist_bin_width_ms, 0.95),
        abs_p99_ms: perf_report_histogram_percentile(accuracy.abs_hist_counts, accuracy.abs_hist_bin_width_ms, 0.99),
        abs_max_ms: real(accuracy.abs_max_ms),
        startup_abs_max_ms: real(accuracy.startup_abs_max_ms),
        early_count: floor(real(accuracy.early_count)),
        within_0_5_count: floor(real(accuracy.within_0_5_count)),
        within_0_5_pct: n > 0 ? real(accuracy.within_0_5_count) * 100 / denominator : 0,
        within_1_count: floor(real(accuracy.within_1_count)),
        within_1_pct: n > 0 ? real(accuracy.within_1_count) * 100 / denominator : 0,
        within_2_count: floor(real(accuracy.within_2_count)),
        within_2_pct: n > 0 ? real(accuracy.within_2_count) * 100 / denominator : 0,
        within_5_count: floor(real(accuracy.within_5_count)),
        within_5_pct: n > 0 ? real(accuracy.within_5_count) * 100 / denominator : 0,
        within_10_count: floor(real(accuracy.within_10_count)),
        within_10_pct: n > 0 ? real(accuracy.within_10_count) * 100 / denominator : 0,
        within_20_count: floor(real(accuracy.within_20_count)),
        within_20_pct: n > 0 ? real(accuracy.within_20_count) * 100 / denominator : 0,
        signed_hist_min_ms: real(accuracy.signed_hist_min_ms),
        signed_hist_bin_width_ms: real(accuracy.signed_hist_bin_width_ms),
        signed_hist_counts: accuracy.signed_hist_counts,
        abs_hist_bin_width_ms: real(accuracy.abs_hist_bin_width_ms),
        abs_hist_counts: accuracy.abs_hist_counts,
        worst_incidents: incidents
    };
}

/// @function perf_report_scope_record(_scope, _metric_key, _value)
/// @description Append one numeric sample to a preallocated scope metric buffer.
/// @returns {bool} True when recorded.
/// @reads none
/// @writes _scope metric state
/// @objects none
/// @callers perf_report_record_sample
function perf_report_scope_record(_scope, _metric_key, _value) {
    if (!is_struct(_scope) || !variable_struct_exists(_scope, "metrics") || !is_struct(_scope.metrics)) return false;
    var key = string(_metric_key);
    if (!variable_struct_exists(_scope.metrics, key)) return false;
    var metric = _scope.metrics[$ key];
    if (!is_struct(metric) || !is_array(metric.values) || array_length(metric.values) <= 0) return false;
    var values = metric.values;
    var capacity = array_length(values);
    var head = ((floor(real(metric.head)) mod capacity) + capacity) mod capacity;
    values[head] = max(0, real(_value));
    metric.values = values;
    metric.head = (head + 1) mod capacity;
    metric.count = min(capacity, floor(real(metric.count)) + 1);
    _scope.metrics[$ key] = metric;
    return true;
}

/// @function perf_report_resolve_segment_index(_time_ms)
/// @description Resolve a playback time to tune-content segment index; returns -1 for transition/unowned time.
/// @returns {real} Segment index or -1.
/// @reads global.perf_report_state
/// @writes none
/// @objects none
/// @callers perf_report_record_sample, perf_report_record_spike
function perf_report_resolve_segment_index(_time_ms) {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)) return -1;
    var segments = global.perf_report_state.segments;
    if (!is_array(segments)) return -1;
    var time_ms = real(_time_ms);
    for (var i = 0; i < array_length(segments); i++) {
        var scope = segments[i];
        if (!is_struct(scope)) continue;
        if (time_ms >= real(scope.start_ms) && time_ms < real(scope.content_end_ms)) return i;
    }
    return -1;
}

/// @function perf_report_record_sample(_metric_key, _value, _time_ms)
/// @description Record one sample into overall and the matching tune or transition scope without allocation or logging.
/// @param {string} _metric_key Metric field name.
/// @param {real} _value Sample value in milliseconds.
/// @param {real|undefined} _time_ms Playback-relative attribution time; defaults to current elapsed time.
/// @returns {bool} True when overall sample was recorded.
/// @reads global.perf_report_state, global.tune_start_real
/// @writes global.perf_report_state metric buffers
/// @objects none
/// @callers RT budget metric recorders, obj_game_controller Step
function perf_report_record_sample(_metric_key, _value, _time_ms = undefined) {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)
        || !bool(global.perf_report_state.active)) return false;
    var time_ms = is_undefined(_time_ms)
        ? timing_get_engine_now_ms() - real(global.tune_start_real ?? 0)
        : real(_time_ms);
    var recorded = perf_report_scope_record(global.perf_report_state.overall, _metric_key, _value);
    var segment_index = perf_report_resolve_segment_index(time_ms);
    if (segment_index >= 0 && segment_index < array_length(global.perf_report_state.segments)) {
        perf_report_scope_record(global.perf_report_state.segments[segment_index], _metric_key, _value);
    } else if (string(global.perf_report_state.mode) == "set") {
        perf_report_scope_record(global.perf_report_state.transition, _metric_key, _value);
    }
    return recorded;
}

/// @function perf_report_record_segment_switch(_segment_index, _scheduled_ms, _cache_ms, _ui_ms, _total_ms, _cache_hit)
/// @description Persist one bounded set-boundary timing record; normal Step/cadence accounting remains unchanged.
/// @param {real} _segment_index Activated segment index.
/// @param {real} _scheduled_ms Segment start time.
/// @param {real} _cache_ms Cached runtime-state swap duration.
/// @param {real} _ui_ms UI enqueue duration.
/// @param {real} _total_ms Total synchronous boundary duration.
/// @param {bool} _cache_hit Whether the prebuilt runtime cache was available.
/// @returns none
/// @reads global.perf_report_state
/// @writes global.perf_report_state.segment_switches
/// @callers gv_timeline_step_tick
function perf_report_record_segment_switch(_segment_index, _scheduled_ms, _cache_ms, _ui_ms, _total_ms, _cache_hit) {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)
        || !bool(global.perf_report_state.active)) return;
    if (!is_array(global.perf_report_state.segment_switches)) global.perf_report_state.segment_switches = [];
    if (array_length(global.perf_report_state.segment_switches) >= 64) return;
    array_push(global.perf_report_state.segment_switches, {
        segment_index: floor(real(_segment_index)),
        scheduled_ms: real(_scheduled_ms),
        cache_ms: max(0, real(_cache_ms)),
        ui_ms: max(0, real(_ui_ms)),
        total_ms: max(0, real(_total_ms)),
        cache_hit: bool(_cache_hit)
    });
}

/// @function perf_report_render_component_add(_metric_key, _value)
/// @description Add one instrumented visual owner cost to the current render-cycle total and its component buffer.
/// @param {string} _metric_key Component metric field name.
/// @param {real} _value Component duration in milliseconds.
/// @returns none
/// @reads global.perf_report_state
/// @writes global.perf_report_state.render_frame_accum_ms and metric buffers
/// @objects obj_field_base
/// @callers tune_rt_budget_diag_record_anchor_draw_ms
function perf_report_render_component_add(_metric_key, _value) {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)
        || !bool(global.perf_report_state.active)) return;
    var value_ms = max(0, real(_value));
    global.perf_report_state.render_frame_accum_ms += value_ms;
    perf_report_record_sample(_metric_key, value_ms);
}

/// @function perf_report_render_frame_complete(_draw_gui_ms)
/// @description Finalize the current instrumented render total at the Draw GUI boundary and reset its accumulator.
/// @param {real} _draw_gui_ms Duration of the Game Viz Draw GUI pass in milliseconds.
/// @returns none
/// @reads global.perf_report_state
/// @writes global.perf_report_state.render_frame_accum_ms and render_total_ms buffers
/// @objects obj_game_viz
/// @callers obj_game_viz Draw GUI event
function perf_report_render_frame_complete(_draw_gui_ms) {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)
        || !bool(global.perf_report_state.active)) return;
    var gui_ms = max(0, real(_draw_gui_ms));
    var total_ms = max(0, real(global.perf_report_state.render_frame_accum_ms)) + gui_ms;
    global.perf_report_state.render_frame_accum_ms = 0;
    perf_report_record_sample("notebeam_anchor_draw_ms", gui_ms);
    perf_report_record_sample("render_total_ms", total_ms);
}

/// @function perf_report_record_spike(_time_ms)
/// @description Increment overall and attributed segment/transition severe-incident counters.
/// @param {real} _time_ms Playback-relative incident time.
/// @returns none
/// @reads global.perf_report_state
/// @writes global.perf_report_state spike counts
/// @objects none
/// @callers tune_rt_budget_diag_trace_scheduler_spike
function perf_report_record_spike(_time_ms) {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)
        || !bool(global.perf_report_state.active)) return;
    var category = perf_report_scheduler_incident_category(_time_ms);
    if (bool(global.perf_report_state.scheduler_startup_backlog_active)) category = "startup";
    if (category == "startup") {
        global.perf_report_state.overall.startup_spike_count += 1;
    } else {
        global.perf_report_state.overall.spike_count += 1;
        if (category == "segment_start") global.perf_report_state.overall.boundary_spike_count += 1;
    }
    var segment_index = perf_report_resolve_segment_index(_time_ms);
    if (segment_index >= 0 && segment_index < array_length(global.perf_report_state.segments)) {
        if (category == "startup") global.perf_report_state.segments[segment_index].startup_spike_count += 1;
        else {
            global.perf_report_state.segments[segment_index].spike_count += 1;
            if (category == "segment_start") global.perf_report_state.segments[segment_index].boundary_spike_count += 1;
        }
    } else if (string(global.perf_report_state.mode) == "set") {
        if (category == "startup") global.perf_report_state.transition.startup_spike_count += 1;
        else global.perf_report_state.transition.spike_count += 1;
    }
}

/// @function perf_report_classify_scope(_summary)
/// @description Classify one completed scope as n/a, ok, caution, or warn using centralized thresholds.
/// @returns {struct} {status, reasons, primary_metric, primary_value}
/// @reads summary metrics
/// @writes none
/// @objects none
/// @callers perf_report_scope_summarize
function perf_report_classify_scope(_summary) {
    var cadence = _summary[$ "controller_step_interval_ms"];
    var scheduler = _summary[$ "scheduler_late_ms"];
    var scheduler_accuracy = _summary[$ "scheduler_accuracy"];
    var cadence_n = is_struct(cadence) ? floor(real(cadence.n)) : 0;
    var scheduler_n = is_struct(scheduler_accuracy)
        ? floor(real(scheduler_accuracy.n))
        : (is_struct(scheduler) ? floor(real(scheduler.n)) : 0);
    if (cadence_n < 64 || scheduler_n < 32) {
        return { status: "n/a", reasons: ["Insufficient active-play samples"], primary_metric: "sample_count", primary_value: min(cadence_n, scheduler_n) };
    }

    var reasons = [];
    var status = "ok";
    var primary_metric = "";
    var primary_value = 0;
    var cadence_p95 = real(cadence.p95);
    var cadence_p99 = real(cadence.p99);
    var cadence_max = real(cadence.max);
    var scheduler_p95 = is_struct(scheduler_accuracy) ? real(scheduler_accuracy.abs_p95_ms) : real(scheduler.p95);
    var scheduler_p99 = is_struct(scheduler_accuracy) ? real(scheduler_accuracy.abs_p99_ms) : real(scheduler.p99);
    var scheduler_max = is_struct(scheduler_accuracy) ? real(scheduler_accuracy.abs_max_ms) : real(scheduler.max);
    var spikes = floor(real(_summary[$ "spike_count"] ?? 0));
    var boundary_spikes = floor(real(_summary[$ "boundary_spike_count"] ?? 0));
    var content_spikes = max(0, spikes - boundary_spikes);

    if (cadence_p95 >= 6 || cadence_p99 >= 10) {
        status = "warn";
        array_push(reasons, "Controller cadence exceeded the hard target");
        primary_metric = "controller_step_interval_ms";
        primary_value = max(cadence_p95, cadence_p99);
    } else if (cadence_p95 > 4.5 || cadence_p99 > 6) {
        status = "caution";
        array_push(reasons, "Controller cadence exceeded the preferred target");
        primary_metric = "controller_step_interval_ms";
        primary_value = max(cadence_p95, cadence_p99);
    }

    if (scheduler_p95 >= 6 || scheduler_p99 >= 15) {
        status = "warn";
        array_push(reasons, "Scheduler lateness exceeded the hard target");
        primary_metric = "scheduler_late_ms";
        primary_value = max(scheduler_p95, scheduler_p99);
    } else if (scheduler_p95 > 4 || scheduler_p99 > 8) {
        if (status == "ok") status = "caution";
        array_push(reasons, "Scheduler lateness exceeded the preferred target");
        if (primary_metric == "") {
            primary_metric = "scheduler_late_ms";
            primary_value = max(scheduler_p95, scheduler_p99);
        }
    }

    if (cadence_max >= 100 || scheduler_max >= 100) {
        status = "warn";
        array_push(reasons, "Extreme steady-state runtime stall detected");
        primary_metric = "scheduler_accuracy.abs_max_ms";
        primary_value = max(cadence_max, scheduler_max);
    } else if (content_spikes >= 2) {
        status = "warn";
        array_push(reasons, "Repeated tune-content scheduler stalls detected");
        primary_metric = "content_spike_count";
        primary_value = content_spikes;
    } else if (boundary_spikes >= 2) {
        status = "warn";
        array_push(reasons, "Repeated segment-boundary scheduler stalls detected");
        primary_metric = "boundary_spike_count";
        primary_value = boundary_spikes;
    } else if (content_spikes == 1) {
        if (status == "ok") status = "caution";
        array_push(reasons, "One isolated tune-content scheduler stall detected");
        if (primary_metric == "") {
            primary_metric = "content_spike_count";
            primary_value = 1;
        }
    } else if (boundary_spikes == 1) {
        if (status == "ok") status = "caution";
        array_push(reasons, "One isolated segment-boundary scheduler stall detected");
        if (primary_metric == "") {
            primary_metric = "boundary_spike_count";
            primary_value = 1;
        }
    }

    return { status: status, reasons: reasons, primary_metric: primary_metric, primary_value: primary_value };
}

/// @function perf_report_scope_summarize(_scope)
/// @description Convert one live report scope into immutable percentile summaries and classification.
/// @returns {struct} Completed scope summary.
/// @reads _scope metric buffers
/// @writes none
/// @objects none
/// @callers perf_report_complete
function perf_report_scope_summarize(_scope) {
    var out = {
        segment_index: floor(real(_scope.segment_index)),
        title: string(_scope.title),
        filename: string(_scope.filename),
        start_ms: real(_scope.start_ms),
        content_end_ms: real(_scope.content_end_ms),
        end_ms: real(_scope.end_ms),
        spike_count: floor(real(_scope.spike_count)),
        startup_spike_count: floor(real(_scope.startup_spike_count)),
        boundary_spike_count: floor(real(_scope.boundary_spike_count)),
        scheduler_accuracy: perf_report_scheduler_accuracy_summarize(_scope)
    };
    var metric_names = variable_struct_get_names(_scope.metrics);
    for (var i = 0; i < array_length(metric_names); i++) {
        var key = metric_names[i];
        var metric = _scope.metrics[$ key];
        out[$ key] = timing_calibration_summarize_ring_buffer(metric.values, metric.count);
    }
    out.status = perf_report_classify_scope(out);
    return out;
}

/// @function perf_report_complete()
/// @description Finalize overall, per-tune, and transition summaries and publish them for immediate UI use.
/// @returns {struct|undefined} Completed schema-v3 report.
/// @reads global.perf_report_state and playback totals/settings
/// @writes global.perf_report_state.completed_summary, global.PERF_REPORT_LATEST
/// @objects none
/// @callers final scheduler callbacks, tune_cleanup_after_finish
function perf_report_complete() {
    if (!variable_global_exists("perf_report_state") || !is_struct(global.perf_report_state)) return undefined;
    var state = global.perf_report_state;
    if (!bool(state.active) && variable_struct_exists(state, "completed_summary") && is_struct(state.completed_summary)) {
        return state.completed_summary;
    }
    var segment_summaries = array_create(array_length(state.segments), undefined);
    for (var i = 0; i < array_length(state.segments); i++) {
        if (is_struct(state.segments[i])) segment_summaries[i] = perf_report_scope_summarize(state.segments[i]);
    }
    var out = {
        schema_version: 3,
        ts_local: date_datetime_string(date_current_datetime()),
        play_id: floor(real(state.play_id)),
        metric_clock: "mixed_hires_controller_engine_scheduler",
        mode: string(state.mode),
        title: string(state.title),
        bpm: variable_global_exists("current_bpm") ? real(global.current_bpm) : 0,
        swing: variable_global_exists("swing_mult") ? real(global.swing_mult) : 0,
        grace_ms: variable_global_exists("gracenote_override_ms") ? real(global.gracenote_override_ms) : 0,
        elapsed_ms: variable_global_exists("perf_run_last_elapsed_ms") ? real(global.perf_run_last_elapsed_ms) : 0,
        groups_total: variable_global_exists("perf_run_last_groups_total") ? floor(real(global.perf_run_last_groups_total)) : 0,
        events_total: variable_global_exists("perf_run_last_events_total") ? floor(real(global.perf_run_last_events_total)) : 0,
        context: state.context,
        segment_switches: is_array(state.segment_switches) ? state.segment_switches : [],
        overall: perf_report_scope_summarize(state.overall),
        segments: segment_summaries,
        transition: perf_report_scope_summarize(state.transition)
    };
    var player_capture_enabled = !variable_global_exists("EVENT_RUNTIME_CAPTURE_ENABLED") || bool(global.EVENT_RUNTIME_CAPTURE_ENABLED);
    var player_event_count = (variable_global_exists("EVENT_RUNTIME_PLAYER") && is_array(global.EVENT_RUNTIME_PLAYER))
        ? array_length(global.EVENT_RUNTIME_PLAYER)
        : 0;
    variable_struct_set(out.context, "player_input_capture_enabled", player_capture_enabled);
    variable_struct_set(out.context, "player_input_event_count", player_event_count);
    variable_struct_set(out.context, "player_input_observed", player_capture_enabled && player_event_count > 0);
    variable_struct_set(out.context, "workload_profile", player_capture_enabled
        ? (player_event_count > 0 ? "player_input" : "play_only")
        : "player_input_unknown");
    variable_struct_set(out, "status", variable_struct_get(variable_struct_get(out, "overall"), "status"));
    state.active = false;
    state.completed_summary = out;
    global.perf_report_state = state;
    global.PERF_REPORT_LATEST = out;
    return out;
}

/// @function timing_calibration_capture_jitter_summary()
/// @description Snapshot current RT jitter diagnostics into global.timing_calibration.jitter_summary.
/// @returns Struct jitter summary
/// @reads global.rt_budget_sched_late_buf/count, global.rt_budget_controller_step_dt_buf/count, global.rt_budget_midi_step_buf/count, global.rt_budget_draw_buf/count
/// @writes global.timing_calibration.jitter_summary
/// @callers tune_cleanup_after_finish
function timing_calibration_capture_jitter_summary() {
    var state = timing_calibration_ensure_state();

    var sched = (variable_global_exists("rt_budget_sched_late_buf") && is_array(global.rt_budget_sched_late_buf))
        ? timing_calibration_summarize_ring_buffer(global.rt_budget_sched_late_buf, real(global.rt_budget_sched_late_count ?? 0))
        : { p50: 0, p95: 0, p99: 0, max: 0, n: 0 };
    var ctrl_dt = (variable_global_exists("rt_budget_controller_step_dt_buf") && is_array(global.rt_budget_controller_step_dt_buf))
        ? timing_calibration_summarize_ring_buffer(global.rt_budget_controller_step_dt_buf, real(global.rt_budget_controller_step_dt_count ?? 0))
        : { p50: 0, p95: 0, p99: 0, max: 0, n: 0 };
    var midi = (variable_global_exists("rt_budget_midi_step_buf") && is_array(global.rt_budget_midi_step_buf))
        ? timing_calibration_summarize_ring_buffer(global.rt_budget_midi_step_buf, real(global.rt_budget_midi_step_count ?? 0))
        : { p50: 0, p95: 0, p99: 0, max: 0, n: 0 };
    var draw = (variable_global_exists("rt_budget_draw_buf") && is_array(global.rt_budget_draw_buf))
        ? timing_calibration_summarize_ring_buffer(global.rt_budget_draw_buf, real(global.rt_budget_draw_count ?? 0))
        : { p50: 0, p95: 0, p99: 0, max: 0, n: 0 };

    state.jitter_summary = {
        scheduler_late_ms: sched,
        controller_step_interval_ms: ctrl_dt,
        midi_process_ms: midi,
        draw_ms: draw
    };

    return state.jitter_summary;
}

/// @function perf_run_summary_get_performances_root()
/// @description Resolve and ensure the performances folder used for compact run summaries.
/// @returns {string} Folder path ending with '/'
/// @reads none
/// @writes filesystem (creates performances directory when missing)
/// @callers perf_run_summary_append_latest
function perf_run_summary_get_performances_root() {
    var root = scr_path("performances");
    if (string_copy(root, string_length(root), 1) != "/") {
        root += "/";
    }
    if (!directory_exists(root)) {
        directory_create(root);
    }
    return root;
}

/// @function perf_run_summary_prune(_path, _max_records)
/// @description Keep only the newest completed report records in the compact JSONL ledger.
/// @param {string} _path Absolute or sandbox-relative JSONL path.
/// @param {real} _max_records Maximum records to retain.
/// @returns {bool} True when the file was already within bounds or was pruned successfully.
/// @reads none
/// @writes datafiles/performances/run_summaries.jsonl
/// @objects none
/// @callers perf_run_summary_append_latest
function perf_run_summary_prune(_path, _max_records) {
    var max_records = max(1, floor(real(_max_records)));
    if (!file_exists(_path)) return true;

    var read_file = file_text_open_read(_path);
    if (read_file < 0) return false;

    var records = [];
    while (!file_text_eof(read_file)) {
        var line = string_trim(file_text_readln(read_file));
        if (line != "") array_push(records, line);
    }
    file_text_close(read_file);

    var record_count = array_length(records);
    if (record_count <= max_records) return true;

    var write_file = file_text_open_write(_path);
    if (write_file < 0) return false;
    for (var record_index = record_count - max_records; record_index < record_count; record_index++) {
        file_text_write_string(write_file, records[record_index]);
        file_text_writeln(write_file);
    }
    file_text_close(write_file);
    return true;
}

/// @function perf_run_summary_append_latest(_jitter_summary)
/// @description Append one schema-v3 report per play ID and retain only the newest 200 reports.
/// @param {struct} _jitter_summary Completed schema-v3 report.
/// @returns {bool} True when a summary line was appended
/// @reads global.playback_run_id, global.tune_start_real
/// @writes datafiles/performances/run_summaries.jsonl, global.perf_run_summary_last_written_play_id
/// @objects none
/// @callers tune_cleanup_after_finish
function perf_run_summary_append_latest(_jitter_summary = undefined) {
    var play_id = -1;
    if (variable_global_exists("playback_run_id")) {
        play_id = floor(real(global.playback_run_id));
    }
    if (play_id < 0 && variable_global_exists("tune_start_real")) {
        play_id = floor(real(global.tune_start_real));
    }

    if (play_id >= 0
        && variable_global_exists("perf_run_summary_last_written_play_id")
        && floor(real(global.perf_run_summary_last_written_play_id)) == play_id) {
        return false;
    }

    if (!is_struct(_jitter_summary)
        || !variable_struct_exists(_jitter_summary, "schema_version")
        || floor(real(variable_struct_get(_jitter_summary, "schema_version"))) != 3) {
        show_debug_message("[PERF_SUMMARY] Refused non-schema-v3 report.");
        return false;
    }

    var path = perf_run_summary_get_performances_root() + "run_summaries.jsonl";
    var f = file_text_open_append(path);
    if (f < 0) {
        show_debug_message("[PERF_SUMMARY] Could not open run summaries file: " + path);
        return false;
    }

    file_text_write_string(f, json_stringify(_jitter_summary));
    file_text_writeln(f);
    file_text_close(f);

    if (play_id >= 0) {
        global.perf_run_summary_last_written_play_id = play_id;
    }

    if (!perf_run_summary_prune(path, 200)) {
        show_debug_message("[PERF_SUMMARY] Could not prune run summaries file: " + path);
    }

    return true;
}



/// @function midi_to_letter(_midi_note)
/// @description Convert MIDI note number to bagpipe letter notation
/// @param _midi_note The MIDI note number
/// @returns String letter notation
/// @reads global.MIDI_chanter (via chanter_midi_to_display)

function midi_to_letter(_midi_note, _channel = -1) {
    return chanter_midi_to_display(_midi_note, _channel, global.MIDI_chanter ?? "default");
}

/// @function diag_log_get_debug_root()
/// @description Resolve and ensure the runtime debug directory, always returning a trailing slash path.
/// @returns {string} Debug directory path ending with '/'
/// @reads none
/// @writes filesystem (creates debug directory when missing)
/// @callers diag_log_append_line, perf_diag_emit
function diag_log_get_debug_root() {
    var log_dir = scr_path("debug");
    if (string_copy(log_dir, string_length(log_dir), 1) != "/") {
        log_dir += "/";
    }
    if (!directory_exists(log_dir)) {
        directory_create(log_dir);
    }
    return log_dir;
}

/// @function diag_log_detect_channel(_file_name)
/// @description Infer a diagnostic channel label from a target log filename.
/// @param {string} _file_name Log filename
/// @returns {string} Channel label (`perf`, `bpm`, `calibration`, or `generic`)
/// @reads none
/// @writes none
/// @callers diag_log_build_record
function diag_log_detect_channel(_file_name) {
    var lower_name = string_lower(string(_file_name));
    if (string_pos("perf", lower_name) > 0) return "perf";
    if (string_pos("bpm", lower_name) > 0) return "bpm";
    if (string_pos("calibration", lower_name) > 0) return "calibration";
    return "generic";
}

/// @function diag_log_detect_event(_msg)
/// @description Classify a diagnostic message with a coarse event tag to simplify filtering.
/// @param {string} _msg Diagnostic message text
/// @returns {string} Event tag
/// @reads none
/// @writes none
/// @callers diag_log_build_record
function diag_log_detect_event(_msg) {
    var msg = string(_msg);
    if (string_pos("[PLAY_PHASE] PLAY_START", msg) > 0) return "play_start";
    if (string_pos("[PLAY_PHASE] PLAY_STOP", msg) > 0) return "play_stop";
    if (string_pos("[RT_BUDGET]", msg) > 0) return "rt_budget";
    if (string_pos("[START-PLAY", msg) > 0) return "start_play";
    if (string_pos("[BPM-", msg) > 0) return "bpm_change";
    if (string_pos("[CALIB", msg) > 0 || string_pos("[JUDGE_", msg) > 0 || string_pos("[HYDRATE", msg) > 0) return "calibration";
    return "message";
}

/// @function diag_log_build_record(_line, _file_name)
/// @description Build a structured JSONL-ready record for diagnostics.
/// @param {string} _line Raw message text
/// @param {string} _file_name Target filename used for channel inference
/// @returns {struct} Structured diagnostic record
/// @reads global.current_tune_name, global.current_bpm, global.swing_mult, global.gracenote_override_ms, global.playback_run_id
/// @writes none
/// @callers diag_log_append_line
function diag_log_build_record(_line, _file_name) {
    var msg = string(_line);
    var now_dt = date_current_datetime();
    var record = {
        ts_local: date_datetime_string(now_dt),
        engine_ms: timing_get_engine_now_ms(),
        channel: diag_log_detect_channel(_file_name),
        event: diag_log_detect_event(msg),
        message: msg
    };

    if (variable_global_exists("current_tune_name")) {
        record.tune = string(global.current_tune_name ?? "");
    }
    if (variable_global_exists("current_bpm")) {
        record.bpm = real(global.current_bpm ?? 0);
    }
    if (variable_global_exists("gracenote_override_ms")) {
        record.grace_ms = real(global.gracenote_override_ms ?? 0);
    }
    if (variable_global_exists("swing_mult")) {
        record.swing = string(global.swing_mult ?? 0);
    }
    if (variable_global_exists("playback_run_id")) {
        record.play_id = floor(real(variable_global_get("playback_run_id") ?? -1));
    }

    return record;
}

/// @function diag_session_get_run_uuid()
/// @description Return a stable per-process session UUID used to correlate startup and play markers.
/// @returns {string} Session UUID string
/// @reads global.DIAG_SESSION_RUN_UUID
/// @writes global.DIAG_SESSION_RUN_UUID
/// @objects none
/// @callers diag_session_marker_write
function diag_session_get_run_uuid() {
    if (variable_global_exists("DIAG_SESSION_RUN_UUID")) {
        var existing = string(global.DIAG_SESSION_RUN_UUID ?? "");
        if (string_length(existing) > 0) return existing;
    }

    var now_dt = date_current_datetime();
    var stamp = string(date_get_year(now_dt))
        + event_history_pad2(date_get_month(now_dt))
        + event_history_pad2(date_get_day(now_dt))
        + "-"
        + event_history_pad2(date_get_hour(now_dt))
        + event_history_pad2(date_get_minute(now_dt))
        + event_history_pad2(date_get_second(now_dt));

    global.DIAG_SESSION_RUN_UUID = "sw-" + stamp + "-" + string(current_time) + "-" + string(irandom(999999));
    return string(global.DIAG_SESSION_RUN_UUID);
}

/// @function diag_file_logging_enabled()
/// @description Return whether the performance diagnostic file gate permits file logging.
/// @returns {bool} True when file logging is enabled or the gate has not been initialized.
/// @reads global.PERF_DIAG_FILE_LOG_ENABLED
/// @writes none
/// @objects none
/// @callers diag_session_marker_write, diag_log_append_line, perf_diag_emit, gv_draw_timeline_canvas_overlay
function diag_file_logging_enabled() {
    return !variable_global_exists("PERF_DIAG_FILE_LOG_ENABLED")
        || bool(global.PERF_DIAG_FILE_LOG_ENABLED);
}

/// @function diag_session_marker_write(_kind, _play_id)
/// @description Append an explicit startup/play marker JSONL line with resolved filesystem roots; skip active-play markers when diagnostic file logging is disabled.
/// @param {string} _kind Marker kind (for example "startup" or "play_start")
/// @param {real} _play_id Optional play identifier; pass -1 when not applicable
/// @returns {bool} True when marker write succeeded
/// @reads global.DIAG_SESSION_RUN_UUID, global.tune_scheduler_active, global.PERF_DIAG_FILE_LOG_ENABLED
/// @writes file at <user_data_root>/debug/session_markers.jsonl
/// @objects none
/// @callers obj_game_controller Create_0, tune_start
function diag_session_marker_write(_kind, _play_id = -1) {
    if (variable_global_exists("tune_scheduler_active") && bool(global.tune_scheduler_active)
        && !diag_file_logging_enabled()) return false;

    var kind = string(_kind ?? "");
    if (kind == "") kind = "unknown";

    var user_root = scr_path("data");
    var content_root = scr_path("tunes");

    var debug_root = scr_path("debug");

    if (string_copy(debug_root, string_length(debug_root), 1) != "/") {
        debug_root += "/";
    }
    if (!directory_exists(debug_root)) {
        directory_create(debug_root);
    }

    var record = {
        ts_local: date_datetime_string(date_current_datetime()),
        kind: kind,
        run_uuid: diag_session_get_run_uuid(),
        play_id: floor(real(_play_id)),
        working_directory: working_directory,
        program_directory: program_directory,
        user_data_root: user_root,
        content_root: content_root,
        tune_workspace: scr_path("tunes"),
        tune_builtin_root: scr_path("tunes_builtin")
    };

    var path = debug_root + "session_markers.jsonl";
    var f = file_text_open_append(path);
    if (f < 0) return false;

    file_text_write_string(f, json_stringify(record));
    file_text_writeln(f);
    file_text_close(f);
    return true;
}

/// @function diag_log_get_max_lines()
/// @description Resolve the maximum retained JSONL lines per diagnostic file before rollover.
/// @returns {real} Maximum lines per active log file
/// @reads global.DIAG_LOG_MAX_LINES
/// @writes none
/// @callers diag_log_rotate_if_needed
function diag_log_get_max_lines() {
    if (variable_global_exists("DIAG_LOG_MAX_LINES")) {
        return max(100, floor(real(variable_global_get("DIAG_LOG_MAX_LINES") ?? 5000)));
    }
    return 5000;
}

/// @function diag_log_get_max_backups()
/// @description Resolve the number of rotated backup files to retain per diagnostic log.
/// @returns {real} Number of backup generations to keep
/// @reads global.DIAG_LOG_MAX_BACKUPS
/// @writes none
/// @callers diag_log_rotate_if_needed
function diag_log_get_max_backups() {
    if (variable_global_exists("DIAG_LOG_MAX_BACKUPS")) {
        return max(0, floor(real(variable_global_get("DIAG_LOG_MAX_BACKUPS") ?? 3)));
    }
    return 3;
}

/// @function diag_log_count_lines_upto(_path, _stop_after)
/// @description Count lines in a text file, stopping early once `_stop_after` is exceeded.
/// @param {string} _path Text file path
/// @param {real} _stop_after Early-stop threshold
/// @returns {real} Counted lines (may stop at `_stop_after + 1`)
/// @reads none
/// @writes none
/// @callers diag_log_rotate_if_needed
function diag_log_count_lines_upto(_path, _stop_after) {
    if (!file_exists(_path)) return 0;

    var h = file_text_open_read(_path);
    if (h == -1) return 0;

    var threshold = max(1, floor(real(_stop_after)));
    var n = 0;
    while (!file_text_eof(h)) {
        file_text_readln(h);
        n += 1;
        if (n > threshold) break;
    }
    file_text_close(h);
    return n;
}

/// @function diag_log_rotate_if_needed(_log_path)
/// @description Rotate a diagnostic log into numbered backups when retained line count exceeds threshold.
/// @param {string} _log_path Absolute or working-directory relative log path
/// @returns {bool} True when rollover occurred
/// @reads global.DIAG_LOG_MAX_LINES, global.DIAG_LOG_MAX_BACKUPS
/// @writes diagnostic log files (`.1`, `.2`, ... backups)
/// @callers diag_log_append_line
function diag_log_rotate_if_needed(_log_path) {
    static _rotate_check_cache = {};

    var path = string(_log_path);
    if (path == "" || !file_exists(path)) return false;

    var now_ms = timing_get_engine_now_ms();
    var cache_key = path;
    var state = variable_struct_exists(_rotate_check_cache, cache_key)
        ? _rotate_check_cache[$ cache_key]
        : {
            append_count: 0,
            next_check_ms: 0
        };
    if (!is_struct(state)) {
        state = {
            append_count: 0,
            next_check_ms: 0
        };
    }

    state.append_count = floor(real(state.append_count ?? 0)) + 1;
    var should_check = (state.append_count >= 64) || (now_ms >= real(state.next_check_ms ?? 0));
    if (!should_check) {
        _rotate_check_cache[$ cache_key] = state;
        return false;
    }

    state.append_count = 0;
    state.next_check_ms = now_ms + 2000;
    _rotate_check_cache[$ cache_key] = state;

    var max_lines = diag_log_get_max_lines();
    var line_count = diag_log_count_lines_upto(path, max_lines);
    if (line_count <= max_lines) return false;

    var backup_count = diag_log_get_max_backups();
    if (backup_count <= 0) {
        file_delete(path);
        return true;
    }

    var oldest = path + "." + string(backup_count);
    if (file_exists(oldest)) {
        file_delete(oldest);
    }

    for (var i = backup_count - 1; i >= 1; i--) {
        var src = path + "." + string(i);
        if (!file_exists(src)) continue;

        var dst = path + "." + string(i + 1);
        if (file_exists(dst)) {
            file_delete(dst);
        }
        file_rename(src, dst);
    }

    var first_backup = path + ".1";
    if (file_exists(first_backup)) {
        file_delete(first_backup);
    }
    file_rename(path, first_backup);

    _rotate_check_cache[$ cache_key] = {
        append_count: 0,
        next_check_ms: now_ms + 2000
    };
    return true;
}

/// @function diag_log_append_line(_line, _file_name, _mirror_output, _output_prefix)
/// @description Shared diagnostic writer; optionally mirrors Output and gates perf files and active-play file writes independently.
/// @param {string} _line Line text to write
/// @param {string} _file_name File name under debug root (ignored when empty)
/// @param {bool} _mirror_output Whether to also emit to Output window
/// @param {string} _output_prefix Prefix used only for Output window display
/// @returns {bool} True when write attempted successfully
/// @reads global.PERF_DIAG_FILE_LOG_ENABLED, global.tune_scheduler_active
/// @writes optional Output and file at <primary_data_root>/debug/<_file_name>
/// @objects none
/// @callers perf_diag_emit, scr_button_bpm_debug_log, scoring_calibration_debug_log, gv_tune_structure_refresh_model_from_measure_nav, gv_draw_timeline_canvas_overlay
function diag_log_append_line(_line, _file_name, _mirror_output = false, _output_prefix = "") {
    var msg = string(_line);
    if (msg == "") return false;

    if (_mirror_output) {
        show_debug_message(string(_output_prefix) + msg);
    }

    var file_name = string(_file_name);
    if (file_name == "") return false;
    if (!diag_file_logging_enabled()
        && (file_name == "perf_benchmark.log"
            || (variable_global_exists("tune_scheduler_active") && bool(global.tune_scheduler_active)))) return false;

    var record = diag_log_build_record(msg, file_name);
    var json_line = json_stringify(record);

    var log_path = diag_log_get_debug_root() + file_name;
    diag_log_rotate_if_needed(log_path);
    var f = file_text_open_append(log_path);
    if (f == -1) return false;

    file_text_write_string(f, json_line);
    file_text_writeln(f);
    file_text_close(f);
    return true;
}

/// @function perf_diag_emit(_line)
/// @description Emit performance diagnostics to independently gated file and Output destinations.
/// @param _line Diagnostic line text
/// @returns {undefined}
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.PERF_DIAG_FILE_LOG_ENABLED, global.PERF_DIAG_LOG_PATH, global.PERF_DIAG_OUTPUT_WINDOW_ENABLED
/// @writes optional Output and file at PERF_DIAG_LOG_PATH or <primary_data_root>/debug/perf_benchmark.log
/// @objects none
/// @callers tune_rt_budget_diag_record_scheduler_late_ms, tune_rt_budget_diag_record_scheduler_group, tune_rt_budget_diag_record_controller_step_ms, tune_rt_budget_diag_record_midi_step_ms, tune_rt_budget_diag_record_draw_ms, tune_rt_budget_diag_record_draw_interval_ms, tune_rt_budget_diag_record_anchor_draw_ms, tune_rt_budget_diag_record_controller_step_interval_ms, tune_rt_budget_diag_record_scheduler_step_pump, MIDI_timing_diag_record_poll_delay
function perf_diag_emit(_line) {
    var msg = string(_line);
    if (msg == "") return;
    if (variable_global_exists("RT_BUDGET_DIAG_ENABLED") && !global.RT_BUDGET_DIAG_ENABLED) return;


    var mirror_output = variable_global_exists("PERF_DIAG_OUTPUT_WINDOW_ENABLED")
        && bool(global.PERF_DIAG_OUTPUT_WINDOW_ENABLED);
    if (mirror_output) show_debug_message(msg);
    if (!diag_file_logging_enabled()) return;

    var log_path = variable_global_exists("PERF_DIAG_LOG_PATH")
        ? string(global.PERF_DIAG_LOG_PATH)
        : "";
    if (log_path != "") {
        var perf_record = diag_log_build_record(msg, "perf_benchmark.log");
        var perf_json_line = json_stringify(perf_record);
        diag_log_rotate_if_needed(log_path);
        var f = file_text_open_append(log_path);
        if (f != -1) {
            file_text_write_string(f, perf_json_line);
            file_text_writeln(f);
            file_text_close(f);
        }
        return;
    }

    diag_log_append_line(msg, "perf_benchmark.log", false);
}

/// @function tune_rt_budget_diag_should_record_runtime_sample()
/// @description Return whether runtime RT budget samples should be recorded this frame.
/// @returns {bool} True when playback is active, or when idle recording override is enabled.
/// @reads global.RT_BUDGET_DIAG_INCLUDE_IDLE_RUNTIME, global.tune_scheduler_active, global.playback_events_active
/// @writes none
function tune_rt_budget_diag_should_record_runtime_sample() {
    if (variable_global_exists("RT_BUDGET_DIAG_INCLUDE_IDLE_RUNTIME")
        && bool(global.RT_BUDGET_DIAG_INCLUDE_IDLE_RUNTIME)) {
        return true;
    }

    var _scheduler_active = variable_global_exists("tune_scheduler_active") && bool(global.tune_scheduler_active);
    var _events_active = false;
    if (variable_global_exists("playback_events_active")) {
        var _pea = global.playback_events_active;
        if (is_array(_pea)) {
            _events_active = (array_length(_pea) > 0);
        } else if (is_struct(_pea)) {
            _events_active = true;
        } else {
            _events_active = (real(_pea) != 0);
        }
    }

    // Runtime samples should represent active playback only.
    return _scheduler_active && _events_active;
}

/// @function tune_rt_budget_diag_now_ms()
/// @description Return a high-resolution monotonic timestamp in milliseconds for diagnostics.
/// @returns {real} Monotonic milliseconds from get_timer().
/// @reads none
/// @writes none
function tune_rt_budget_diag_now_ms() {
    return get_timer() * 0.001;
}

/// @function tune_rt_budget_diag_since_start_ms(_now_ms)
/// @description Return elapsed runtime since tune start using high-resolution anchor when available.
/// @param _now_ms Current high-resolution timestamp in ms.
/// @returns {real} Elapsed milliseconds since playback start.
/// @reads global.tune_start_real_hi_ms, global.tune_start_real
/// @writes none
function tune_rt_budget_diag_since_start_ms(_now_ms) {
    var _start_ms = variable_global_exists("tune_start_real_hi_ms")
        ? real(global.tune_start_real_hi_ms)
        : real(global.tune_start_real ?? 0);
    return real(_now_ms) - _start_ms;
}

/// @function tune_rt_budget_diag_trace_scheduler_spike(_late_ms, _real_elapsed, _scheduled_elapsed)
/// @description Emit a contextual scheduler spike trace when late_ms exceeds threshold (cooldown-limited).
/// @param _late_ms Current scheduler lateness in ms
/// @param _real_elapsed Real elapsed ms since tune start
/// @param _scheduled_elapsed Scheduled elapsed ms for current group
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.tune_group_index, global.tune_event_groups, global.tune_deferred_queue, global.tune_deferred_head, global.PLAYBACK_SCHEDULER_MAX_GROUPS_PER_STEP, global.PLAYBACK_SCHEDULER_STEP_MAX_PUMP_US, global.PLAYBACK_SCHEDULER_STEP_LOOKAHEAD_MS, global.PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS, global.playback_context, global.timeline_state
/// @writes global.rt_budget_sched_spike_last_log_ms
/// @callers script_tune_callback_batched
function tune_rt_budget_diag_trace_scheduler_spike(_late_ms, _real_elapsed, _scheduled_elapsed) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;

    var startup_spike_grace_ms = max(0, real(global.PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS ?? 0));
    var incident_category = perf_report_scheduler_incident_category(_scheduled_elapsed);
    if (real(_real_elapsed) <= startup_spike_grace_ms && incident_category != "startup") return;

    var late_ms = real(_late_ms);
    var spike_threshold_ms = 20;
    if (late_ms < spike_threshold_ms) return;

    var now_ms = timing_get_engine_now_ms();
    var cooldown_ms = 400;
    var last_log_ms = variable_global_exists("rt_budget_sched_spike_last_log_ms")
        ? real(global.rt_budget_sched_spike_last_log_ms)
        : -1000000000;
    if ((now_ms - last_log_ms) < cooldown_ms) return;

    var groups_total = (variable_global_exists("tune_event_groups") && is_array(global.tune_event_groups))
        ? array_length(global.tune_event_groups)
        : 0;
    var group_idx = variable_global_exists("tune_group_index")
        ? floor(real(global.tune_group_index))
        : -1;

    var deferred_pending = 0;
    if (variable_global_exists("tune_deferred_queue") && is_array(global.tune_deferred_queue)) {
        var qn = array_length(global.tune_deferred_queue);
        var qh = variable_global_exists("tune_deferred_head") ? floor(real(global.tune_deferred_head)) : 0;
        qh = clamp(qh, 0, qn);
        deferred_pending = max(0, qn - qh);
    }

    var active_seg = -1;
    if (variable_global_exists("playback_context") && is_struct(global.playback_context)) {
        active_seg = floor(real(global.playback_context[$ "active_segment"] ?? -1));
    }

    var measure = -1;
    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
        measure = floor(real(global.timeline_state.current_measure ?? -1));
    }

    if (!variable_global_exists("rt_budget_sched_spike_count")) {
        global.rt_budget_sched_spike_count = 0;
    }
    global.rt_budget_sched_spike_count = floor(real(global.rt_budget_sched_spike_count)) + 1;
    perf_report_record_spike(_scheduled_elapsed);

    perf_diag_emit("[SCHED_SPIKE] late_ms=" + string_format(late_ms, 0, 3)
        + " real_ms=" + string_format(real(_real_elapsed), 0, 3)
        + " sched_ms=" + string_format(real(_scheduled_elapsed), 0, 3)
        + " group_idx=" + string(group_idx)
        + " groups_total=" + string(groups_total)
        + " deferred_pending=" + string(deferred_pending)
        + " max_groups_step=" + string(max(1, floor(real(global.PLAYBACK_SCHEDULER_MAX_GROUPS_PER_STEP ?? 32))))
        + " step_budget_us=" + string_format(max(100, real(global.PLAYBACK_SCHEDULER_STEP_MAX_PUMP_US ?? 1000)), 0, 0)
        + " lookahead_ms=" + string_format(max(0, real(global.PLAYBACK_SCHEDULER_STEP_LOOKAHEAD_MS ?? 0)), 0, 3)
        + " active_seg=" + string(active_seg)
        + " measure=" + string(measure));

    global.rt_budget_sched_spike_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_scheduler_late_ms(_late_ms, _sample_time_ms)
/// @description Record a scheduler-late sample to the ring buffer; logs a summary every RT_BUDGET_DIAG_LOG_INTERVAL_MS.
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS, global.RT_BUDGET_SCHED_WARMUP_MS, global.tune_start_real
/// @writes global.rt_budget_sched_late_buf, global.rt_budget_sched_late_head, global.rt_budget_sched_late_count, global.rt_budget_diag_last_log_ms
function tune_rt_budget_diag_record_scheduler_late_ms(_late_ms, _sample_time_ms = undefined) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;

    var now_ms = timing_get_engine_now_ms();
    var warmup_ms = variable_global_exists("RT_BUDGET_SCHED_WARMUP_MS")
        ? max(0, real(global.RT_BUDGET_SCHED_WARMUP_MS))
        : 1000;
    if (variable_global_exists("tune_start_real") && global.tune_start_real != undefined) {
        var since_start_ms = now_ms - real(global.tune_start_real);
        if (since_start_ms < warmup_ms) return;
    }

    if (!variable_global_exists("rt_budget_sched_late_buf") || !is_array(global.rt_budget_sched_late_buf)) {
        global.rt_budget_sched_late_buf = array_create(128, 0);
        global.rt_budget_sched_late_head = 0;
        global.rt_budget_sched_late_count = 0;
        global.rt_budget_diag_last_log_ms = now_ms;
    }

    var buf = global.rt_budget_sched_late_buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(global.rt_budget_sched_late_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = real(_late_ms);

    global.rt_budget_sched_late_buf = buf;
    global.rt_budget_sched_late_head = (head + 1) mod n_buf;
    global.rt_budget_sched_late_count = min(n_buf, floor(real(global.rt_budget_sched_late_count ?? 0)) + 1);
    perf_report_record_sample("scheduler_late_ms", _late_ms, _sample_time_ms);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_diag_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_sched_late_count ?? 0));
    if (count < 8) return;

    var vals = array_create(count, 0);
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
    }
    array_sort(vals, function(a, b) { return real(a) - real(b); });

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];

    perf_diag_emit("[RT_BUDGET] scheduler_late_ms p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " n=" + string(count));

    global.rt_budget_diag_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_scheduler_group(_group_events, _proc_ms, _midi_send_ms, _midi_send_count, _sample_time_ms)
/// @description Record per-group CPU cost samples (proc_ms, midi_send_ms, event count).
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS, global.RT_BUDGET_SCHED_WARMUP_MS, global.tune_start_real
/// @writes global.rt_budget_sched_group_proc_buf/events_buf/send_ms_buf/send_count_buf/head/count/last_log_ms
function tune_rt_budget_diag_record_scheduler_group(_group_events, _proc_ms, _midi_send_ms = -1, _midi_send_count = -1, _sample_time_ms = undefined) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;

    var now_ms = timing_get_engine_now_ms();
    var warmup_ms = variable_global_exists("RT_BUDGET_SCHED_WARMUP_MS")
        ? max(0, real(global.RT_BUDGET_SCHED_WARMUP_MS))
        : 1000;
    if (variable_global_exists("tune_start_real") && global.tune_start_real != undefined) {
        var since_start_ms = now_ms - real(global.tune_start_real);
        if (since_start_ms < warmup_ms) return;
    }

    if (!variable_global_exists("rt_budget_sched_group_proc_buf") || !is_array(global.rt_budget_sched_group_proc_buf)) {
        global.rt_budget_sched_group_proc_buf = array_create(128, 0);
        global.rt_budget_sched_group_events_buf = array_create(128, 0);
        global.rt_budget_sched_group_send_ms_buf = array_create(128, 0);
        global.rt_budget_sched_group_send_count_buf = array_create(128, 0);
        global.rt_budget_sched_group_head = 0;
        global.rt_budget_sched_group_count = 0;
        global.rt_budget_sched_group_last_log_ms = now_ms;
    }

    var proc_buf = global.rt_budget_sched_group_proc_buf;
    var ev_buf = global.rt_budget_sched_group_events_buf;
    var send_ms_buf = global.rt_budget_sched_group_send_ms_buf;
    var send_count_buf = global.rt_budget_sched_group_send_count_buf;
    var n_buf = array_length(proc_buf);
    if (n_buf <= 0 || array_length(ev_buf) != n_buf || array_length(send_ms_buf) != n_buf || array_length(send_count_buf) != n_buf) return;

    var head = floor(real(global.rt_budget_sched_group_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    proc_buf[head] = max(0, real(_proc_ms));
    ev_buf[head] = max(0, floor(real(_group_events)));
    send_ms_buf[head] = max(0, real(_midi_send_ms));
    send_count_buf[head] = max(0, floor(real(_midi_send_count)));

    global.rt_budget_sched_group_proc_buf = proc_buf;
    global.rt_budget_sched_group_events_buf = ev_buf;
    global.rt_budget_sched_group_send_ms_buf = send_ms_buf;
    global.rt_budget_sched_group_send_count_buf = send_count_buf;
    global.rt_budget_sched_group_head = (head + 1) mod n_buf;
    global.rt_budget_sched_group_count = min(n_buf, floor(real(global.rt_budget_sched_group_count ?? 0)) + 1);
    perf_report_record_sample("scheduler_group_proc_ms", _proc_ms, _sample_time_ms);
    if (real(_midi_send_ms) >= 0) perf_report_record_sample("midi_send_ms", _midi_send_ms, _sample_time_ms);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_sched_group_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_sched_group_count ?? 0));
    if (count < 8) return;

    var proc_vals = array_create(count, 0);
    var ev_vals = array_create(count, 0);
    var send_ms_vals = array_create(count, 0);
    var sum_proc = 0;
    var sum_events = 0;
    var sum_send_ms = 0;
    var sum_send_count = 0;
    for (var i = 0; i < count; i++) {
        var _proc_sample_ms = real(proc_buf[i]);
        var _ev_sample_n = max(0, real(ev_buf[i]));
        var _send_sample_ms = max(0, real(send_ms_buf[i]));
        var _send_sample_count = max(0, real(send_count_buf[i]));
        proc_vals[i] = _proc_sample_ms;
        ev_vals[i] = _ev_sample_n;
        send_ms_vals[i] = _send_sample_ms;
        sum_proc += _proc_sample_ms;
        sum_events += _ev_sample_n;
        sum_send_ms += _send_sample_ms;
        sum_send_count += _send_sample_count;
    }
    array_sort(proc_vals, true);
    array_sort(ev_vals, true);
    array_sort(send_ms_vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var proc_p50 = proc_vals[i50];
    var proc_p95 = proc_vals[i95];
    var proc_p99 = proc_vals[i99];
    var ev_p50 = ev_vals[i50];
    var ev_p95 = ev_vals[i95];
    var ev_p99 = ev_vals[i99];
    var send_ms_p50 = send_ms_vals[i50];
    var send_ms_p95 = send_ms_vals[i95];
    var send_ms_p99 = send_ms_vals[i99];

    var proc_avg = sum_proc / max(1, count);
    var proc_per_event_us = (sum_proc * 1000) / max(1, sum_events);
    var send_per_event_us = (sum_send_ms * 1000) / max(1, sum_send_count);

    perf_diag_emit("[RT_BUDGET] scheduler_group_proc_ms p50=" + string_format(proc_p50, 0, 3)
        + " p95=" + string_format(proc_p95, 0, 3)
        + " p99=" + string_format(proc_p99, 0, 3)
        + " avg=" + string_format(proc_avg, 0, 3)
        + " per_event_us=" + string_format(proc_per_event_us, 0, 3)
        + " | midi_send_ms p50=" + string_format(send_ms_p50, 0, 3)
        + " p95=" + string_format(send_ms_p95, 0, 3)
        + " p99=" + string_format(send_ms_p99, 0, 3)
        + " send_per_event_us=" + string_format(send_per_event_us, 0, 3)
        + " | group_events p50=" + string_format(ev_p50, 0, 0)
        + " p95=" + string_format(ev_p95, 0, 0)
        + " p99=" + string_format(ev_p99, 0, 0)
        + " n=" + string(count));

    global.rt_budget_sched_group_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_controller_step_ms(_step_ms)
/// @description Record a game controller step duration sample.
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS, global.RT_BUDGET_SCHED_WARMUP_MS, global.tune_start_real
/// @writes global.rt_budget_controller_step_buf/head/count/last_log_ms
function tune_rt_budget_diag_record_controller_step_ms(_step_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;
    if (!tune_rt_budget_diag_should_record_runtime_sample()) return;

    var now_ms = timing_get_engine_now_ms();
    var warmup_ms = variable_global_exists("RT_BUDGET_SCHED_WARMUP_MS")
        ? max(0, real(global.RT_BUDGET_SCHED_WARMUP_MS))
        : 1000;
    if (variable_global_exists("tune_start_real") && global.tune_start_real != undefined) {
        var since_start_ms = now_ms - real(global.tune_start_real);
        if (since_start_ms < warmup_ms) return;
    }

    if (!variable_global_exists("rt_budget_controller_step_buf") || !is_array(global.rt_budget_controller_step_buf)) {
        global.rt_budget_controller_step_buf = array_create(256, 0);
        global.rt_budget_controller_step_head = 0;
        global.rt_budget_controller_step_count = 0;
        global.rt_budget_controller_step_last_log_ms = now_ms;
    }

    var buf = global.rt_budget_controller_step_buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(global.rt_budget_controller_step_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = max(0, real(_step_ms));

    global.rt_budget_controller_step_buf = buf;
    global.rt_budget_controller_step_head = (head + 1) mod n_buf;
    global.rt_budget_controller_step_count = min(n_buf, floor(real(global.rt_budget_controller_step_count ?? 0)) + 1);
    perf_report_record_sample("controller_step_ms", _step_ms);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_controller_step_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_controller_step_count ?? 0));
    if (count < 16) return;

    var vals = array_create(count, 0);
    var sum_vals = 0;
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
        sum_vals += vals[i];
    }
    array_sort(vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];
    var pmax = vals[count - 1];
    var avg = sum_vals / max(1, count);

    perf_diag_emit("[RT_BUDGET] controller_step_ms p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " max=" + string_format(pmax, 0, 3)
        + " avg=" + string_format(avg, 0, 3)
        + " n=" + string(count));

    global.rt_budget_controller_step_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_controller_phase_ms(_phase_kind, _phase_ms)
/// @description Record per-phase controller-step durations (scheduler/timeline/deferred) into keyed rolling stats.
/// @param {string} _phase_kind Stable phase key.
/// @param {real} _phase_ms Measured phase duration in milliseconds.
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS, global.RT_BUDGET_SCHED_WARMUP_MS, global.tune_start_real
/// @writes global.rt_budget_controller_phase_stats
/// @callers obj_game_controller Step event
function tune_rt_budget_diag_record_controller_phase_ms(_phase_kind, _phase_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;
    if (!tune_rt_budget_diag_should_record_runtime_sample()) return;

    var now_ms = timing_get_engine_now_ms();
    var warmup_ms = variable_global_exists("RT_BUDGET_SCHED_WARMUP_MS")
        ? max(0, real(global.RT_BUDGET_SCHED_WARMUP_MS))
        : 1000;
    if (variable_global_exists("tune_start_real") && global.tune_start_real != undefined) {
        var since_start_ms = now_ms - real(global.tune_start_real);
        if (since_start_ms < warmup_ms) return;
    }

    var kind = string(_phase_kind ?? "unknown");
    if (string_length(kind) <= 0) kind = "unknown";

    if (!variable_global_exists("rt_budget_controller_phase_stats") || !is_struct(global.rt_budget_controller_phase_stats)) {
        global.rt_budget_controller_phase_stats = {};
    }

    var stats = variable_struct_exists(global.rt_budget_controller_phase_stats, kind)
        ? global.rt_budget_controller_phase_stats[$ kind]
        : {
            buf: array_create(128, 0),
            head: 0,
            count: 0,
            last_log_ms: now_ms
        };

    if (!is_struct(stats) || !variable_struct_exists(stats, "buf") || !is_array(stats.buf)) {
        stats = {
            buf: array_create(128, 0),
            head: 0,
            count: 0,
            last_log_ms: now_ms
        };
    }

    var buf = stats.buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(stats.head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = max(0, real(_phase_ms));

    stats.buf = buf;
    stats.head = (head + 1) mod n_buf;
    stats.count = min(n_buf, floor(real(stats.count ?? 0)) + 1);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(stats.last_log_ms ?? 0)) < interval_ms) {
        global.rt_budget_controller_phase_stats[$ kind] = stats;
        return;
    }

    var count = floor(real(stats.count ?? 0));
    if (count < 16) {
        global.rt_budget_controller_phase_stats[$ kind] = stats;
        return;
    }

    var vals = array_create(count, 0);
    var sum_vals = 0;
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
        sum_vals += vals[i];
    }
    array_sort(vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];
    var pmax = vals[count - 1];
    var avg = sum_vals / max(1, count);

    perf_diag_emit("[RT_BUDGET] controller_phase_ms kind=" + kind
        + " p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " max=" + string_format(pmax, 0, 3)
        + " avg=" + string_format(avg, 0, 3)
        + " n=" + string(count));

    stats.last_log_ms = now_ms;
    global.rt_budget_controller_phase_stats[$ kind] = stats;
}

/// @function tune_rt_budget_diag_record_midi_step_ms(_step_ms)
/// @description Record a MIDI polling step duration sample (no warmup guard).
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS
/// @writes global.rt_budget_midi_step_buf/head/count/last_log_ms
function tune_rt_budget_diag_record_midi_step_ms(_step_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;
    if (!tune_rt_budget_diag_should_record_runtime_sample()) return;

    var now_ms = timing_get_engine_now_ms();

    if (!variable_global_exists("rt_budget_midi_step_buf") || !is_array(global.rt_budget_midi_step_buf)) {
        global.rt_budget_midi_step_buf = array_create(256, 0);
        global.rt_budget_midi_step_head = 0;
        global.rt_budget_midi_step_count = 0;
        global.rt_budget_midi_step_last_log_ms = now_ms;
    }

    var buf = global.rt_budget_midi_step_buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(global.rt_budget_midi_step_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = max(0, real(_step_ms));

    global.rt_budget_midi_step_buf = buf;
    global.rt_budget_midi_step_head = (head + 1) mod n_buf;
    global.rt_budget_midi_step_count = min(n_buf, floor(real(global.rt_budget_midi_step_count ?? 0)) + 1);
    perf_report_record_sample("midi_process_ms", _step_ms);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_midi_step_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_midi_step_count ?? 0));
    if (count < 16) return;

    var vals = array_create(count, 0);
    var sum_vals = 0;
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
        sum_vals += vals[i];
    }
    array_sort(vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];
    var pmax = vals[count - 1];
    var avg = sum_vals / max(1, count);

    perf_diag_emit("[RT_BUDGET] midi_process_ms p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " max=" + string_format(pmax, 0, 3)
        + " avg=" + string_format(avg, 0, 3)
        + " n=" + string(count));

    global.rt_budget_midi_step_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_draw_ms(_draw_ms)
/// @description Record a frame draw duration sample (no warmup guard).
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS
/// @writes global.rt_budget_draw_buf/head/count/last_log_ms
function tune_rt_budget_diag_record_draw_ms(_draw_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;
    if (!tune_rt_budget_diag_should_record_runtime_sample()) return;

    var now_ms = timing_get_engine_now_ms();

    if (!variable_global_exists("rt_budget_draw_buf") || !is_array(global.rt_budget_draw_buf)) {
        global.rt_budget_draw_buf = array_create(256, 0);
        global.rt_budget_draw_head = 0;
        global.rt_budget_draw_count = 0;
        global.rt_budget_draw_last_log_ms = now_ms;
    }

    var buf = global.rt_budget_draw_buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(global.rt_budget_draw_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = max(0, real(_draw_ms));

    global.rt_budget_draw_buf = buf;
    global.rt_budget_draw_head = (head + 1) mod n_buf;
    global.rt_budget_draw_count = min(n_buf, floor(real(global.rt_budget_draw_count ?? 0)) + 1);
    perf_report_record_sample("game_viz_draw_ms", _draw_ms);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_draw_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_draw_count ?? 0));
    if (count < 16) return;

    var vals = array_create(count, 0);
    var sum_vals = 0;
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
        sum_vals += vals[i];
    }
    array_sort(vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];
    var pmax = vals[count - 1];
    var avg = sum_vals / max(1, count);

    perf_diag_emit("[RT_BUDGET] draw_ms p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " max=" + string_format(pmax, 0, 3)
        + " avg=" + string_format(avg, 0, 3)
        + " n=" + string(count));

    global.rt_budget_draw_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_draw_interval_ms(_draw_dt_ms)
/// @description Record time between draw passes (frame pacing/jitter), with playback warmup guard.
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS, global.RT_BUDGET_SCHED_WARMUP_MS, global.tune_start_real
/// @writes global.rt_budget_draw_dt_buf/head/count/last_log_ms
function tune_rt_budget_diag_record_draw_interval_ms(_draw_dt_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;
    if (!tune_rt_budget_diag_should_record_runtime_sample()) return;
    if (variable_global_exists("RT_BUDGET_DIAG_INCLUDE_DRAW_INTERVAL") && !global.RT_BUDGET_DIAG_INCLUDE_DRAW_INTERVAL) return;
    if (_draw_dt_ms <= 0) return;

    var now_ms = timing_get_engine_now_ms();
    var warmup_ms = variable_global_exists("RT_BUDGET_SCHED_WARMUP_MS")
        ? max(0, real(global.RT_BUDGET_SCHED_WARMUP_MS))
        : 1000;
    if (variable_global_exists("tune_start_real") && global.tune_start_real != undefined) {
        var since_start_ms = now_ms - real(global.tune_start_real);
        if (since_start_ms < warmup_ms) return;
    }

    if (!variable_global_exists("rt_budget_draw_dt_buf") || !is_array(global.rt_budget_draw_dt_buf)) {
        global.rt_budget_draw_dt_buf = array_create(256, 0);
        global.rt_budget_draw_dt_head = 0;
        global.rt_budget_draw_dt_count = 0;
        global.rt_budget_draw_dt_last_log_ms = now_ms;
    }

    var buf = global.rt_budget_draw_dt_buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(global.rt_budget_draw_dt_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = max(0, real(_draw_dt_ms));

    global.rt_budget_draw_dt_buf = buf;
    global.rt_budget_draw_dt_head = (head + 1) mod n_buf;
    global.rt_budget_draw_dt_count = min(n_buf, floor(real(global.rt_budget_draw_dt_count ?? 0)) + 1);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_draw_dt_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_draw_dt_count ?? 0));
    if (count < 16) return;

    var vals = array_create(count, 0);
    var sum_vals = 0;
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
        sum_vals += vals[i];
    }
    array_sort(vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];
    var pmax = vals[count - 1];
    var avg = sum_vals / max(1, count);

    perf_diag_emit("[RT_BUDGET] draw_interval_ms p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " max=" + string_format(pmax, 0, 3)
        + " avg=" + string_format(avg, 0, 3)
        + " n=" + string(count));

    global.rt_budget_draw_dt_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_anchor_draw_ms(_anchor_kind, _draw_ms)
/// @description Accumulate per-anchor draw time into a keyed stats struct (no warmup guard).
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS
/// @writes global.rt_budget_anchor_draw_stats (keyed by _anchor_kind string)
function tune_rt_budget_diag_record_anchor_draw_ms(_anchor_kind, _draw_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;
    var report_kind = string(_anchor_kind ?? "unknown");
    switch (report_kind) {
        case "timeline": perf_report_render_component_add("timeline_draw_ms", _draw_ms); break;
        case "tunestructure": perf_report_render_component_add("tunestructure_draw_ms", _draw_ms); break;
        case "gameviz": perf_report_render_component_add("gameviz_controls_draw_ms", _draw_ms); break;
        case "gameviz_structure": perf_report_render_component_add("gameviz_structure_draw_ms", _draw_ms); break;
        case "notebeam": perf_report_render_component_add("notebeam_anchor_draw_ms", _draw_ms); break;
    }
    if (variable_global_exists("RT_BUDGET_DIAG_INCLUDE_ANCHOR_DRAW") && !global.RT_BUDGET_DIAG_INCLUDE_ANCHOR_DRAW) return;

    var kind = string(_anchor_kind ?? "unknown");
    if (string_length(kind) <= 0) kind = "unknown";
    var now_ms = timing_get_engine_now_ms();

    if (!variable_global_exists("rt_budget_anchor_draw_stats") || !is_struct(global.rt_budget_anchor_draw_stats)) {
        global.rt_budget_anchor_draw_stats = {};
    }

    var stats = variable_struct_exists(global.rt_budget_anchor_draw_stats, kind)
        ? global.rt_budget_anchor_draw_stats[$ kind]
        : {
            buf: array_create(128, 0),
            head: 0,
            count: 0,
            last_log_ms: now_ms
        };

    if (!is_struct(stats) || !variable_struct_exists(stats, "buf") || !is_array(stats.buf)) {
        stats = {
            buf: array_create(128, 0),
            head: 0,
            count: 0,
            last_log_ms: now_ms
        };
    }

    var buf = stats.buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(stats.head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = max(0, real(_draw_ms));

    stats.buf = buf;
    stats.head = (head + 1) mod n_buf;
    stats.count = min(n_buf, floor(real(stats.count ?? 0)) + 1);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(stats.last_log_ms ?? 0)) < interval_ms) {
        global.rt_budget_anchor_draw_stats[$ kind] = stats;
        return;
    }

    var count = floor(real(stats.count ?? 0));
    if (count < 16) {
        global.rt_budget_anchor_draw_stats[$ kind] = stats;
        return;
    }

    var vals = array_create(count, 0);
    var sum_vals = 0;
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
        sum_vals += vals[i];
    }
    array_sort(vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];
    var pmax = vals[count - 1];
    var avg = sum_vals / max(1, count);

    perf_diag_emit("[RT_BUDGET] anchor_draw_ms kind=" + kind
        + " p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " max=" + string_format(pmax, 0, 3)
        + " avg=" + string_format(avg, 0, 3)
        + " n=" + string(count));

    stats.last_log_ms = now_ms;
    global.rt_budget_anchor_draw_stats[$ kind] = stats;
}

/// @function tune_rt_budget_diag_record_controller_step_interval_ms(_step_dt_ms)
/// @description Record the time between game-controller steps (jitter measurement).
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS, global.RT_BUDGET_SCHED_WARMUP_MS, global.tune_start_real
/// @writes global.rt_budget_controller_step_dt_buf/head/count/last_log_ms
function tune_rt_budget_diag_record_controller_step_interval_ms(_step_dt_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;
    if (!tune_rt_budget_diag_should_record_runtime_sample()) return;
    if (_step_dt_ms <= 0) return;

    var now_ms = timing_get_engine_now_ms();
    var warmup_ms = variable_global_exists("RT_BUDGET_SCHED_WARMUP_MS")
        ? max(0, real(global.RT_BUDGET_SCHED_WARMUP_MS))
        : 1000;
    if (variable_global_exists("tune_start_real") && global.tune_start_real != undefined) {
        var since_start_ms = now_ms - real(global.tune_start_real);
        if (since_start_ms < warmup_ms) return;
    }

    if (!variable_global_exists("rt_budget_controller_step_dt_buf") || !is_array(global.rt_budget_controller_step_dt_buf)) {
        global.rt_budget_controller_step_dt_buf = array_create(256, 0);
        global.rt_budget_controller_step_dt_head = 0;
        global.rt_budget_controller_step_dt_count = 0;
        global.rt_budget_controller_step_dt_last_log_ms = now_ms;
    }

    var buf = global.rt_budget_controller_step_dt_buf;
    var n_buf = array_length(buf);
    if (n_buf <= 0) return;

    var head = floor(real(global.rt_budget_controller_step_dt_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    buf[head] = max(0, real(_step_dt_ms));

    global.rt_budget_controller_step_dt_buf = buf;
    global.rt_budget_controller_step_dt_head = (head + 1) mod n_buf;
    global.rt_budget_controller_step_dt_count = min(n_buf, floor(real(global.rt_budget_controller_step_dt_count ?? 0)) + 1);
    perf_report_record_sample("controller_step_interval_ms", _step_dt_ms);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_controller_step_dt_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_controller_step_dt_count ?? 0));
    if (count < 16) return;

    var vals = array_create(count, 0);
    var sum_vals = 0;
    for (var i = 0; i < count; i++) {
        vals[i] = real(buf[i]);
        sum_vals += vals[i];
    }
    array_sort(vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);
    var p50 = vals[i50];
    var p95 = vals[i95];
    var p99 = vals[i99];
    var pmax = vals[count - 1];
    var avg = sum_vals / max(1, count);

    perf_diag_emit("[RT_BUDGET] controller_step_interval_ms p50=" + string_format(p50, 0, 3)
        + " p95=" + string_format(p95, 0, 3)
        + " p99=" + string_format(p99, 0, 3)
        + " max=" + string_format(pmax, 0, 3)
        + " avg=" + string_format(avg, 0, 3)
        + " n=" + string(count));

    global.rt_budget_controller_step_dt_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_record_scheduler_step_pump(_dispatched, _max_overdue_ms, _min_overdue_ms)
/// @description Record one scheduler pump cycle (dispatched count, overdue stats).
/// @reads global.RT_BUDGET_DIAG_ENABLED, global.RT_BUDGET_DIAG_LOG_INTERVAL_MS, global.RT_BUDGET_SCHED_WARMUP_MS, global.tune_start_real
/// @writes global.rt_budget_sched_step_overdue_buf/dispatched_buf/early_buf/head/count/last_log_ms
function tune_rt_budget_diag_record_scheduler_step_pump(_dispatched, _max_overdue_ms, _min_overdue_ms) {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;

    var now_ms = timing_get_engine_now_ms();
    var warmup_ms = variable_global_exists("RT_BUDGET_SCHED_WARMUP_MS")
        ? max(0, real(global.RT_BUDGET_SCHED_WARMUP_MS))
        : 1000;
    if (variable_global_exists("tune_start_real") && global.tune_start_real != undefined) {
        var since_start_ms = now_ms - real(global.tune_start_real);
        if (since_start_ms < warmup_ms) return;
    }

    if (!variable_global_exists("rt_budget_sched_step_overdue_buf") || !is_array(global.rt_budget_sched_step_overdue_buf)) {
        global.rt_budget_sched_step_overdue_buf = array_create(128, 0);
        global.rt_budget_sched_step_dispatched_buf = array_create(128, 0);
        global.rt_budget_sched_step_early_buf = array_create(128, 0);
        global.rt_budget_sched_step_head = 0;
        global.rt_budget_sched_step_count = 0;
        global.rt_budget_sched_step_last_log_ms = now_ms;
    }

    var overdue_buf = global.rt_budget_sched_step_overdue_buf;
    var dispatched_buf = global.rt_budget_sched_step_dispatched_buf;
    var early_buf = global.rt_budget_sched_step_early_buf;
    var n_buf = array_length(overdue_buf);
    if (n_buf <= 0 || array_length(dispatched_buf) != n_buf || array_length(early_buf) != n_buf) return;

    var head = floor(real(global.rt_budget_sched_step_head ?? 0));
    head = ((head mod n_buf) + n_buf) mod n_buf;
    overdue_buf[head] = max(0, real(_max_overdue_ms));
    early_buf[head] = max(0, -real(_min_overdue_ms));
    dispatched_buf[head] = max(0, floor(real(_dispatched)));

    global.rt_budget_sched_step_overdue_buf = overdue_buf;
    global.rt_budget_sched_step_dispatched_buf = dispatched_buf;
    global.rt_budget_sched_step_early_buf = early_buf;
    global.rt_budget_sched_step_head = (head + 1) mod n_buf;
    global.rt_budget_sched_step_count = min(n_buf, floor(real(global.rt_budget_sched_step_count ?? 0)) + 1);

    var interval_ms = max(250, real(global.RT_BUDGET_DIAG_LOG_INTERVAL_MS ?? 1000));
    if ((now_ms - real(global.rt_budget_sched_step_last_log_ms ?? 0)) < interval_ms) return;

    var count = floor(real(global.rt_budget_sched_step_count ?? 0));
    if (count < 8) return;

    var overdue_vals = array_create(count, 0);
    var early_vals = array_create(count, 0);
    var dispatch_vals = array_create(count, 0);
    for (var i = 0; i < count; i++) {
        overdue_vals[i] = real(overdue_buf[i]);
        early_vals[i] = real(early_buf[i]);
        dispatch_vals[i] = real(dispatched_buf[i]);
    }
    array_sort(overdue_vals, true);
    array_sort(early_vals, true);
    array_sort(dispatch_vals, true);

    var i50 = floor((count - 1) * 0.50);
    var i95 = floor((count - 1) * 0.95);
    var i99 = floor((count - 1) * 0.99);

    perf_diag_emit("[RT_BUDGET] scheduler_step_pump dispatched p50=" + string_format(dispatch_vals[i50], 0, 0)
        + " p95=" + string_format(dispatch_vals[i95], 0, 0)
        + " p99=" + string_format(dispatch_vals[i99], 0, 0)
        + " | overdue_ms p50=" + string_format(overdue_vals[i50], 0, 3)
        + " p95=" + string_format(overdue_vals[i95], 0, 3)
        + " p99=" + string_format(overdue_vals[i99], 0, 3)
        + " | early_ms p50=" + string_format(early_vals[i50], 0, 3)
        + " p95=" + string_format(early_vals[i95], 0, 3)
        + " p99=" + string_format(early_vals[i99], 0, 3)
        + " n=" + string(count));

    global.rt_budget_sched_step_last_log_ms = now_ms;
}

/// @function tune_rt_budget_diag_reset_for_new_run()
/// @description Reset RT budget rolling windows so each play run reports isolated metrics.
/// @reads global.RT_BUDGET_DIAG_ENABLED
/// @writes global.rt_budget_* buffer heads/counts and keyed stats
/// @objects none
/// @callers tune_start
function tune_rt_budget_diag_reset_for_new_run() {
    if (!variable_global_exists("RT_BUDGET_DIAG_ENABLED") || !global.RT_BUDGET_DIAG_ENABLED) return;

    if (variable_global_exists("rt_budget_sched_late_head")) global.rt_budget_sched_late_head = 0;
    if (variable_global_exists("rt_budget_sched_late_count")) global.rt_budget_sched_late_count = 0;

    if (variable_global_exists("rt_budget_sched_group_head")) global.rt_budget_sched_group_head = 0;
    if (variable_global_exists("rt_budget_sched_group_count")) global.rt_budget_sched_group_count = 0;

    if (variable_global_exists("rt_budget_controller_step_head")) global.rt_budget_controller_step_head = 0;
    if (variable_global_exists("rt_budget_controller_step_count")) global.rt_budget_controller_step_count = 0;

    if (variable_global_exists("rt_budget_midi_step_head")) global.rt_budget_midi_step_head = 0;
    if (variable_global_exists("rt_budget_midi_step_count")) global.rt_budget_midi_step_count = 0;

    if (variable_global_exists("rt_budget_draw_head")) global.rt_budget_draw_head = 0;
    if (variable_global_exists("rt_budget_draw_count")) global.rt_budget_draw_count = 0;

    if (variable_global_exists("rt_budget_draw_dt_head")) global.rt_budget_draw_dt_head = 0;
    if (variable_global_exists("rt_budget_draw_dt_count")) global.rt_budget_draw_dt_count = 0;

    if (variable_global_exists("rt_budget_controller_step_dt_head")) global.rt_budget_controller_step_dt_head = 0;
    if (variable_global_exists("rt_budget_controller_step_dt_count")) global.rt_budget_controller_step_dt_count = 0;

    if (variable_global_exists("rt_budget_sched_step_head")) global.rt_budget_sched_step_head = 0;
    if (variable_global_exists("rt_budget_sched_step_count")) global.rt_budget_sched_step_count = 0;

    // Reinitialize keyed rolling stats so prior run windows do not bleed into current run.
    global.rt_budget_controller_phase_stats = {};
    global.rt_budget_anchor_draw_stats = {};
    global.rt_budget_controller_step_prev_start_us = get_timer();
    global.rt_budget_draw_prev_start_ms = timing_get_engine_now_ms();
}

/// @function tune_group_events_by_timestamp(_events)
/// @description Group events by timestamp to batch simultaneous events
/// @param _events Array of event structs with .time property
/// @returns Array of timestamp groups: [{time: ms, events: [...]}, ...]

function tune_group_events_by_timestamp(_events) {
    var groups = [];
    var current_timestamp = -1;
    var current_group = undefined;
    
    // Events are already sorted by time from preprocessing
    for (var i = 0; i < array_length(_events); i++) {
        var ev = _events[i];
        
        if (ev.time != current_timestamp) {
            // New timestamp - start new group
            current_timestamp = ev.time;
            current_group = {
                time: current_timestamp,
                events: []
            };
            array_push(groups, current_group);
        }
        
        // Add event to current group
        array_push(current_group.events, ev);
    }

    // Precompute stable playback order once per group to keep callback hot path minimal.
    for (var g = 0; g < array_length(groups); g++) {
        var grp = groups[g];
        if (!is_struct(grp) || !is_array(grp.events)) continue;

        var n_group_events = array_length(grp.events);
        var ordered_events = array_create(n_group_events, undefined);
        var ordered_count = 0;

        for (var oi = 0; oi < n_group_events; oi++) {
            var oev = grp.events[oi];
            if (oev.type == "note_off") {
                ordered_events[ordered_count] = oev;
                ordered_count += 1;
            }
        }
        for (var oi = 0; oi < n_group_events; oi++) {
            var oev = grp.events[oi];
            if (oev.type == "marker") {
                ordered_events[ordered_count] = oev;
                ordered_count += 1;
            }
        }
        for (var oi = 0; oi < n_group_events; oi++) {
            var oev = grp.events[oi];
            if (oev.type == "note_on") {
                ordered_events[ordered_count] = oev;
                ordered_count += 1;
            }
        }

        grp.ordered_events = ordered_events;
        grp.ordered_count = ordered_count;

        var loop_iteration = 0;
        var loop_has_active_measure = false;
        for (var li = 0; li < ordered_count; li++) {
            var lev = ordered_events[li];
            if (!is_struct(lev)) continue;
            if (loop_iteration <= 0 && variable_struct_exists(lev, "loop_iteration")) {
                loop_iteration = floor(real(lev.loop_iteration));
            }
            if (!loop_has_active_measure && variable_struct_exists(lev, "measure")) {
                var lev_measure = floor(real(lev.measure));
                if (lev_measure >= 1) loop_has_active_measure = true;
            }
        }
        grp.loop_iteration = max(0, loop_iteration);
        grp.loop_is_spacer = (grp.loop_iteration > 0) && !loop_has_active_measure;
        groups[g] = grp;
    }
    
    show_debug_message("âœ“ Batched " + string(array_length(_events)) + " events into " + string(array_length(groups)) + " timestamp groups");
    return groups;
}

/// @function tune_scheduler_enqueue_deferred(_item)
/// @description Push a deferred work item onto global.tune_deferred_queue (e.g. panel_note_on).
/// @reads global.tune_deferred_queue, global.tune_deferred_head
/// @writes global.tune_deferred_queue (initialises if absent)
function tune_scheduler_enqueue_deferred(_item) {
    if (!is_struct(_item)) return;
    if (!variable_global_exists("tune_deferred_queue") || !is_array(global.tune_deferred_queue)) {
        global.tune_deferred_queue = [];
        global.tune_deferred_head = 0;
    }
    array_push(global.tune_deferred_queue, _item);
}

/// @function tune_scheduler_process_deferred(_max_items, _max_budget_us)
/// @description Drain up to _max_items deferred work items within a microsecond budget.
/// @param _max_items Max items to process per call (default 128)
/// @param _max_budget_us Microsecond budget before stopping (default 1200; 0 = unlimited)
/// @returns Number of items processed
/// @reads global.tune_deferred_queue, global.tune_deferred_head, global.MIDI_chanter, global.current_tune_name
/// @writes global.tune_deferred_queue, global.tune_deferred_head, global.current_note_display
function tune_scheduler_process_deferred(_max_items = 128, _max_budget_us = 1200) {
    if (!variable_global_exists("tune_deferred_queue") || !is_array(global.tune_deferred_queue)) return 0;

    var queue = global.tune_deferred_queue;
    var qn = array_length(queue);
    if (qn <= 0) {
        global.tune_deferred_head = 0;
        return 0;
    }

    var head = floor(real(global.tune_deferred_head ?? 0));
    if (head < 0) head = 0;
    if (head >= qn) {
        global.tune_deferred_queue = [];
        global.tune_deferred_head = 0;
        return 0;
    }

    var max_items = max(1, floor(real(_max_items)));
    var max_budget_us = max(0, real(_max_budget_us));
    var start_us = get_timer();
    var processed = 0;

    while (head < qn && processed < max_items) {
        if (max_budget_us > 0 && (get_timer() - start_us) >= max_budget_us) break;

        var item = queue[head];
        head += 1;
        if (!is_struct(item)) {
            processed += 1;
            continue;
        }

        var kind = string(item.kind ?? "");
        if (kind == "panel_note_on") {
            cn_panel_on_tune_note_on(real(item.measure ?? 0), real(item.note ?? 0), real(item.channel ?? 0), real(item.time_ms ?? 0));
        }
        else if (kind == "panel_note_off") {
            cn_panel_on_tune_note_off(real(item.measure ?? 0), real(item.note ?? 0), real(item.channel ?? 0), real(item.time_ms ?? 0));
        }
        else if (kind == "panel_beat") {
            cn_panel_on_beat_marker(real(item.measure ?? 0), real(item.beat ?? 0), (item.countin ?? false));
        }
        else if (kind == "current_note_display") {
            var note_letter = midi_to_letter(real(item.note ?? 0), real(item.channel ?? 0));
            global.current_note_display = note_letter + " (delta: " + string(real(item.delta_ms ?? 0)) + "ms)";
        }
        else if (kind == "set_segment_ui") {
            scr_gameinfo_update_title(floor(real(item.segment_index ?? 0)));
        }
        processed += 1;
    }

    if (head > 0) {
        if (head >= qn) {
            global.tune_deferred_queue = [];
            global.tune_deferred_head = 0;
        } else if (head >= 256 && (head * 2) >= qn) {
            var remaining = [];
            for (var ri = head; ri < qn; ri++) array_push(remaining, queue[ri]);
            global.tune_deferred_queue = remaining;
            global.tune_deferred_head = 0;
        } else {
            global.tune_deferred_head = head;
        }
    }

    return processed;
}

/// @function tune_scheduler_flush_deferred_all()
/// @description Flush the entire deferred queue in chunks until empty (end-of-tune shutdown).
/// @callers tune_cleanup_after_finish, tune_start
function tune_scheduler_flush_deferred_all() {
    var guard = 0;
    while (guard < 100000) {
        var processed = tune_scheduler_process_deferred(4096, 0);
        if (processed <= 0) break;
        guard += processed;
    }
}

/// @function tune_start(tune_events)
/// @description Stop Workbench preview, group playable events and start the gameplay scheduler.
/// @param _tune_events Array of playable event structs from scr_goto_playroom preprocessing
/// @returns false if no event groups were produced; undefined on success
/// @reads global.tune_picker, global.loop_runtime_current_iteration, global.enable_current_note_layer, global.PLAYBACK_SCHEDULER_* globals, global.PLAYBACK_AUDIO_BACKEND
/// @writes picker preview state, global.tune_event_groups, global.tune_group_index, global.current_tune_name, global.tune_start_real, global.tune_timer, global.tune_scheduler_active, global.tune_scheduler_mode_step, global.tune_deferred_queue, global.tune_deferred_head, global.PLAYBACK_SCHEDULER_* (init if absent)
/// @objects obj_tune (reads tune_data.filename), obj_tune_picker (read+write)
/// @callers start_play

function tune_start(_tune_events) {
    if (variable_global_exists("tune_picker")) scr_tune_workbench_preview_stop(global.tune_picker);
    if (!variable_global_exists("loop_runtime_current_iteration")) {
        global.loop_runtime_current_iteration = 0;
    }

    if (!variable_global_exists("enable_current_note_layer") || global.enable_current_note_layer) {
        cn_panel_prepare_tune_plan(_tune_events);
    }

    // Group events by timestamp for batched processing
    global.tune_event_groups = tune_group_events_by_timestamp(_tune_events);
    global.tune_group_index = 0;
    if (array_length(global.tune_event_groups) <= 0) {
        show_debug_message("WARNING: No tune event groups to schedule.");
        return false;
    }

    tune_rt_budget_diag_reset_for_new_run();

    // Reset compact run-summary state for this playback.
    global.perf_run_last_elapsed_ms = 0;
    global.perf_run_last_groups_total = array_length(global.tune_event_groups);
    global.perf_run_last_events_total = array_length(_tune_events);
    var _ornament_note_on_count = 0;
    var _ornament_note_off_count = 0;
    for (var _event_index = 0; _event_index < array_length(_tune_events); _event_index++) {
        var _event = _tune_events[_event_index];
        if (!bool(_event[$ "is_embellishment"] ?? false)) continue;
        if (string(_event[$ "type"] ?? "") == "note_on") _ornament_note_on_count += 1;
        else if (string(_event[$ "type"] ?? "") == "note_off") _ornament_note_off_count += 1;
    }
    global.perf_run_last_ornament_note_on_count = _ornament_note_on_count;
    global.perf_run_last_ornament_note_off_count = _ornament_note_off_count;
    global.perf_run_last_ornament_note_on_dispatched = 0;
    global.perf_run_last_ornament_note_off_dispatched = 0;
    global.rt_budget_sched_spike_count = 0;
    
    // Cache tune filename for event logging (avoid repeated lookups)
    global.current_tune_name = obj_tune.tune_data.filename ?? "unknown";

    // Initialize event history before playback
    event_history_clear();
    
    // Initialize current note display
    global.current_note_display = "";

    // Optional scheduler correction (absolute-time catch-up)
    if (!variable_global_exists("PLAYBACK_SCHEDULER_CATCHUP")) {
        global.PLAYBACK_SCHEDULER_CATCHUP = true;
    }
    if (!variable_global_exists("PLAYBACK_SCHEDULER_MODE")) {
        global.PLAYBACK_SCHEDULER_MODE = "timesource";
    }
    if (!variable_global_exists("PLAYBACK_SCHEDULER_STEP_LOOKAHEAD_MS")) {
        global.PLAYBACK_SCHEDULER_STEP_LOOKAHEAD_MS = 1.0;
    }
    if (!variable_global_exists("PLAYBACK_SCHEDULER_MAX_GROUPS_PER_STEP")) {
        global.PLAYBACK_SCHEDULER_MAX_GROUPS_PER_STEP = 12;
    }
    if (!variable_global_exists("PLAYBACK_SCHEDULER_STEP_MAX_PUMP_US")) {
        global.PLAYBACK_SCHEDULER_STEP_MAX_PUMP_US = 1500;
    }
    if (!variable_global_exists("PLAYBACK_SCHEDULER_STARTUP_DRAIN_MS")) {
        global.PLAYBACK_SCHEDULER_STARTUP_DRAIN_MS = 4.0;
    }
    if (!variable_global_exists("PLAYBACK_SCHEDULER_STARTUP_ARM_DELAY_MS")) {
        global.PLAYBACK_SCHEDULER_STARTUP_ARM_DELAY_MS = 40.0;
    }
    if (!variable_global_exists("PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS")) {
        global.PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS = 200.0;
    }
    if (!variable_global_exists("PLAYBACK_DEFERRED_MAX_ITEMS_PER_STEP")) {
        global.PLAYBACK_DEFERRED_MAX_ITEMS_PER_STEP = 192;
    }
    if (!variable_global_exists("PLAYBACK_DEFERRED_MAX_BUDGET_US")) {
        global.PLAYBACK_DEFERRED_MAX_BUDGET_US = 1800;
    }
    global.tune_deferred_queue = [];
    global.tune_deferred_head = 0;

    var use_step_scheduler = string_lower(string(global.PLAYBACK_SCHEDULER_MODE)) == "step";
    global.tune_scheduler_mode_step = use_step_scheduler;
    global.tune_scheduler_active = true;

    var startup_arm_delay_ms = (!use_step_scheduler)
        ? max(0, real(global.PLAYBACK_SCHEDULER_STARTUP_ARM_DELAY_MS ?? 0))
        : 0;

    // Anchor playback start with optional timesource startup delay to avoid first-group startup stalls.
    global.tune_start_real = timing_get_engine_now_ms() + startup_arm_delay_ms;
    var play_id_ms = floor(real(global.tune_start_real));
    global.playback_run_id = play_id_ms;
    perf_report_begin_run(play_id_ms);

    var tune_name = string(variable_global_exists("current_tune_name") ? global.current_tune_name : "unknown");
    var cfg_bpm = variable_global_exists("current_bpm") ? real(global.current_bpm) : 0;
    var cfg_grace_ms = variable_global_exists("gracenote_override_ms") ? real(global.gracenote_override_ms) : 0;
    var cfg_swing = variable_global_exists("swing_mult") ? real(global.swing_mult) : 1;
    var scheduler_mode_label = "timesource";
    if (use_step_scheduler) scheduler_mode_label = "step";
    var audio_backend_label = playback_audio_backend_get();
    diag_session_marker_write("play_start", play_id_ms);
    perf_diag_emit("[PLAY_PHASE] PLAY_START tune=" + tune_name
        + " play_id=" + string(play_id_ms)
        + " bpm=" + string_format(cfg_bpm, 0, 3)
        + " grace_ms=" + string_format(cfg_grace_ms, 0, 3)
        + " swing=" + string_format(cfg_swing, 0, 3)
        + " scheduler_mode=" + scheduler_mode_label
        + " audio_backend=" + audio_backend_label
        + " groups_total=" + string(array_length(global.tune_event_groups))
        + " ornament_note_on=" + string(_ornament_note_on_count)
        + " ornament_note_off=" + string(_ornament_note_off_count));

    var audio_sched_offset_ms = 0;
    if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)) {
        if (variable_struct_exists(global.timeline_cfg, "audio_output_offset_ms")) {
            audio_sched_offset_ms = real(variable_struct_get(global.timeline_cfg, "audio_output_offset_ms"));
        }
    }
    var first_due_ms = real(global.tune_event_groups[0].time ?? 0) + audio_sched_offset_ms;
    first_due_ms = max(0.001, first_due_ms);
    var first_timer_due_ms = first_due_ms + startup_arm_delay_ms;
    if (use_step_scheduler) {
        global.tune_timer = noone;
        tune_scheduler_step_tick();
    } else {
        // Initialize timer and process immediately-due groups inline to avoid startup skew.
        global.tune_timer = time_source_create(
            time_source_global,
            0.001,
            time_source_units_seconds,
            script_tune_callback_batched,
            [],
            1,
            time_source_expire_after
        );

        var startup_elapsed_ms = timing_get_engine_now_ms() - global.tune_start_real;
        var startup_drain_ms = max(0, real(global.PLAYBACK_SCHEDULER_STARTUP_DRAIN_MS ?? 0));
        if (first_timer_due_ms <= startup_elapsed_ms + startup_drain_ms) {
            script_tune_callback_batched();
        } else {
            time_source_reconfigure(
                global.tune_timer,
                first_timer_due_ms / 1000,
                time_source_units_seconds,
                script_tune_callback_batched,
                [],
                1,
                time_source_expire_after
            );
            time_source_start(global.tune_timer);
        }
    }

    return true;
}

/// @function script_tune_callback_batched()
/// @description Dispatch one gameplay event group through the shared MIDI note sender and gameplay panel/history callbacks.
/// @returns {undefined}
/// @reads global.tune_event_groups, global.tune_group_index, global.tune_start_real, global.loop_runtime_active, global.loop_runtime_current_iteration, global.timeline_state, global.enable_current_note_layer, global.midi_output_device, global.METRONOME_CONFIG, global.MIDI_chanter, global.EVENT_HISTORY_AUTO_EXPORT, global.EVENT_HISTORY_EXPORTED, global.PLAYBACK_SCHEDULER_CATCHUP, global.PLAYBACK_AUDIO_BACKEND, global.METRONOME_SAMPLE_SOUND_EMPHASIS, global.METRONOME_SAMPLE_SOUND_NORMAL, global.METRONOME_SAMPLE_PRIORITY
/// @writes global.loop_runtime_current_iteration, global.tune_group_index, global.tune_scheduler_active, global.EVENT_HISTORY_EXPORTED, global.loop_runtime_active, global.timeline_state.last_dispatched_expected_ms, global.timeline_state.current_measure, global.timeline_state.loop_session
/// @callers tune_scheduler_step_tick (step mode) or GML time_source callback (legacy mode)

function script_tune_callback_batched() {
    if (!variable_global_exists("tune_event_groups") || !is_array(global.tune_event_groups)) return;
    if (!variable_global_exists("tune_group_index")) return;
    if (global.tune_group_index < 0 || global.tune_group_index >= array_length(global.tune_event_groups)) return;

    var group = global.tune_event_groups[global.tune_group_index];
    if (variable_global_exists("loop_runtime_active") && global.loop_runtime_active) {
        global.loop_runtime_current_iteration = floor(real(group.loop_iteration ?? 0));
    }
    var real_elapsed = timing_get_engine_now_ms() - global.tune_start_real;
    var expected_elapsed = real(group.time ?? 0);
    var audio_sched_offset_ms = 0;
    if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)) {
        if (variable_struct_exists(global.timeline_cfg, "audio_output_offset_ms")) {
            audio_sched_offset_ms = real(variable_struct_get(global.timeline_cfg, "audio_output_offset_ms"));
        }
    }
    var scheduled_elapsed = expected_elapsed + audio_sched_offset_ms;
    perf_report_record_scheduler_accuracy(real_elapsed - scheduled_elapsed, real_elapsed, scheduled_elapsed);
    tune_rt_budget_diag_record_scheduler_late_ms(real_elapsed - scheduled_elapsed, expected_elapsed);
    tune_rt_budget_diag_trace_scheduler_spike(real_elapsed - scheduled_elapsed, real_elapsed, scheduled_elapsed);
    if (variable_global_exists("timeline_state") && is_struct(global.timeline_state)) {
        global.timeline_state.last_dispatched_expected_ms = real(expected_elapsed);
        if (variable_struct_exists(global.timeline_state, "loop_session")
            && is_struct(global.timeline_state.loop_session)) {
            var _ls = global.timeline_state.loop_session;
            if (bool(_ls.active)) {
                var _group_iter = floor(real(group.loop_iteration ?? 0));
                var _group_is_spacer = bool(group.loop_is_spacer ?? false);
                var _pass_total = max(0, floor(real(_ls.passes_total ?? 0)));

                if (_group_iter > 0) {
                    _ls.current_pass_index = _group_iter;
                    _ls.passes_completed = clamp(_group_iter - 1, 0, _pass_total);
                    if (_group_is_spacer) {
                        _ls.phase = "spacer";
                        _ls.phase_start_ms = real(expected_elapsed);
                        _ls.phase_end_ms = real(expected_elapsed) + max(0, real(_ls.spacer_duration_ms ?? 0));
                    } else {
                        _ls.phase = "pass";
                        if (_ls.current_pass_index == 1 && !bool(_ls.jump_enabled)) {
                            _ls.phase_start_ms = max(0, real(_ls.start_ms ?? 0));
                        } else {
                            _ls.phase_start_ms = real(expected_elapsed);
                        }
                        _ls.phase_end_ms = real(_ls.phase_start_ms) + max(0, real(_ls.pass_duration_ms ?? 0));
                    }
                } else {
                    _ls.phase = "prelude";
                    _ls.current_pass_index = 0;
                    _ls.passes_completed = 0;
                    _ls.phase_start_ms = 0;
                    _ls.phase_end_ms = max(0, real(_ls.start_ms ?? 0));
                }

                global.timeline_state.loop_session = _ls;
            }
        }
    }
    var callback_start_us = get_timer();
    var n_group_events = array_length(group.events);
    var ordered_events = variable_struct_exists(group, "ordered_events") && is_array(group.ordered_events)
        ? group.ordered_events : group.events;
    var ordered_count = variable_struct_exists(group, "ordered_count")
        ? floor(real(group.ordered_count))
        : array_length(ordered_events);
    if (ordered_count > array_length(ordered_events)) ordered_count = array_length(ordered_events);

    var use_current_note_panel = (!variable_global_exists("enable_current_note_layer") || global.enable_current_note_layer);
    var met_channel = 9;
    if (variable_global_exists("METRONOME_CONFIG") && is_struct(global.METRONOME_CONFIG)) {
        if (variable_struct_exists(global.METRONOME_CONFIG, "channel")) {
            met_channel = floor(real(variable_struct_get(global.METRONOME_CONFIG, "channel")));
        }
    }
    var route_metronome_to_sample = playback_should_use_metronome_sample_sink();
    
    // Temp: log first and last few groups to verify delta calculation
    if (variable_global_exists("PLAYBACK_DEBUG_GROUP_TIMING")
        && global.PLAYBACK_DEBUG_GROUP_TIMING
        && (global.tune_group_index < 3 || global.tune_group_index > array_length(global.tune_event_groups) - 3)) {
        show_debug_message("Group " + string(global.tune_group_index) + " (" + string(n_group_events) + " events): real=" + string(real_elapsed) + " expected=" + string(scheduled_elapsed) + " delta=" + string(real_elapsed - scheduled_elapsed));
    }
    
    // Process ALL events in this timestamp group
    var has_last_note_on = false;
    var last_note_on_note = 0;
    var last_note_on_channel = 0;
    var latest_group_measure = -1;
    var latest_group_bar_measure = -1;
    var midi_send_accum_us = 0;
    var midi_send_count = 0;
    var ornament_note_on_count = 0;
    var ornament_note_off_count = 0;
    for (var i = 0; i < ordered_count; i++) {
        var ev = ordered_events[i];
        var ev_channel = struct_exists(ev, "channel") ? ev.channel : 0;
        var is_metronome_midi = (ev.type == "note_on" || ev.type == "note_off") && ev_channel == met_channel;
        
        // PLAY EVENT using Giavapps MIDI send_short
        if (ev.type == "note_on") {
            if (bool(ev[$ "is_embellishment"] ?? false)) {
                ornament_note_on_count += 1;
                global.perf_run_last_ornament_note_on_dispatched = real(global.perf_run_last_ornament_note_on_dispatched ?? 0) + 1;
            }
            var sent_note_on = false;
            if (is_metronome_midi && route_metronome_to_sample) {
                sent_note_on = playback_emit_metronome_sample(ev.velocity);
            }

            if (!sent_note_on) {
                var _send_t0_us = get_timer();
                MIDI_send_tune_note(global.midi_output_device, ev);
                midi_send_accum_us += (get_timer() - _send_t0_us);
                midi_send_count += 1;
            }

            // Track for UI update (only if not metronome channel)
            if (!is_metronome_midi) {
                has_last_note_on = true;
                last_note_on_note = ev.note;
                last_note_on_channel = ev.channel;
                if (use_current_note_panel) {
                    tune_scheduler_enqueue_deferred({
                        kind: "panel_note_on",
                        measure: real(ev.measure ?? 0),
                        note: real(ev.note ?? 0),
                        channel: real(ev.channel ?? 0),
                        time_ms: real(ev.time ?? expected_elapsed)
                    });
                }
            }
        } 
        else if (ev.type == "note_off") {
            if (bool(ev[$ "is_embellishment"] ?? false)) {
                ornament_note_off_count += 1;
                global.perf_run_last_ornament_note_off_dispatched = real(global.perf_run_last_ornament_note_off_dispatched ?? 0) + 1;
            }
            var suppress_note_off = is_metronome_midi && route_metronome_to_sample;
            if (!suppress_note_off) {
                var _send_t0_us = get_timer();
                MIDI_send_tune_note(global.midi_output_device, ev);
                midi_send_accum_us += (get_timer() - _send_t0_us);
                midi_send_count += 1;
            }
            if (!is_metronome_midi) {
                if (use_current_note_panel) {
                    tune_scheduler_enqueue_deferred({
                        kind: "panel_note_off",
                        measure: real(ev.measure ?? 0),
                        note: real(ev.note ?? 0),
                        channel: real(ev.channel ?? 0),
                        time_ms: real(ev.time ?? expected_elapsed)
                    });
                }
            }
        }
        else if (ev.type == "marker") {
            // No MIDI output for marker entries.
            var marker_kind = string(ev.marker_type ?? "");
            if (marker_kind == "beat" || marker_kind == "countin_beat") {
                if (use_current_note_panel) {
                    tune_scheduler_enqueue_deferred({
                        kind: "panel_beat",
                        measure: real(ev.measure ?? 0),
                        beat: real(ev.beat ?? 0),
                        countin: (marker_kind == "countin_beat")
                    });
                }
            }

            if (marker_kind == "bar") {
                var marker_measure_num = floor(real(ev.measure ?? -1));
                if (marker_measure_num >= 1) {
                    latest_group_bar_measure = max(latest_group_bar_measure, marker_measure_num);
                }
            }
        }

        if (!is_metronome_midi && struct_exists(ev, "measure")) {
            var ev_measure_num = floor(real(ev.measure));
            if (ev_measure_num >= 1) {
                latest_group_measure = max(latest_group_measure, ev_measure_num);
            }
        }
        
        if (!is_metronome_midi) {
            event_runtime_capture_planned(struct_exists(ev, "event_id") ? ev.event_id : 0, real_elapsed,
                struct_exists(ev, "loop_iteration") ? real(ev.loop_iteration) : undefined);
        }
    }

    if ((ornament_note_on_count > 0 || ornament_note_off_count > 0)
        && (!variable_global_exists("PLAYBACK_DEBUG_GROUP_TIMING") || global.PLAYBACK_DEBUG_GROUP_TIMING)) {
        show_debug_message("[PLAYBACK-ORNAMENT] group=" + string(global.tune_group_index)
            + " note_on=" + string(ornament_note_on_count)
            + " note_off=" + string(ornament_note_off_count));
    }

    if (variable_global_exists("timeline_state")
        && is_struct(global.timeline_state)
        && variable_struct_exists(global.timeline_state, "active")
        && global.timeline_state.active) {
        var _prev_group_measure = variable_struct_exists(global.timeline_state, "current_measure")
            ? floor(real(global.timeline_state.current_measure))
            : -1;

        var _resolved_group_measure = _prev_group_measure;

        // Authoritative live boundary: only bar markers advance current measure.
        if (latest_group_bar_measure >= 1) {
            _resolved_group_measure = latest_group_bar_measure;
        }
        // Bootstrap before first bar marker only; afterwards keep stable until next bar.
        else if (_resolved_group_measure < 1 && latest_group_measure >= 1) {
            _resolved_group_measure = latest_group_measure;
        }

        if (_resolved_group_measure >= 1) {
            global.timeline_state.current_measure = _resolved_group_measure;
        }
    }
    
    // Update UI once per group (only for note_on events)
    if (has_last_note_on) {
        tune_scheduler_enqueue_deferred({
            kind: "current_note_display",
            note: real(last_note_on_note),
            channel: real(last_note_on_channel),
            delta_ms: real(real_elapsed - scheduled_elapsed)
        });
    }
    
    // Advance to next group
    global.tune_group_index++;
    
    // Check if done
    if (global.tune_group_index >= array_length(global.tune_event_groups)) {
        if (variable_global_exists("tune_scheduler_mode_step") && !global.tune_scheduler_mode_step
            && variable_global_exists("tune_timer") && global.tune_timer != noone) {
            time_source_stop(global.tune_timer);
        }
        var finish_tune_name = string(variable_global_exists("current_tune_name") ? global.current_tune_name : "unknown");
        var finish_cfg_bpm = variable_global_exists("current_bpm") ? real(global.current_bpm) : 0;
        var finish_cfg_grace_ms = variable_global_exists("gracenote_override_ms") ? real(global.gracenote_override_ms) : 0;
        var finish_cfg_swing = variable_global_exists("swing_mult") ? real(global.swing_mult) : 1;
        var finish_play_id_ms = variable_global_exists("tune_start_real") ? floor(real(global.tune_start_real)) : -1;
        global.perf_run_last_elapsed_ms = real(expected_elapsed);
        global.perf_run_last_groups_total = array_length(global.tune_event_groups);
        perf_diag_emit("[PLAY_PHASE] PLAY_STOP tune=" + finish_tune_name
            + " play_id=" + string(finish_play_id_ms)
            + " bpm=" + string_format(finish_cfg_bpm, 0, 3)
            + " grace_ms=" + string_format(finish_cfg_grace_ms, 0, 3)
            + " swing=" + string_format(finish_cfg_swing, 0, 3)
            + " elapsed_ms=" + string_format(real(expected_elapsed), 0, 3)
            + " groups_total=" + string(array_length(global.tune_event_groups)));
        global.tune_scheduler_active = false;
        tune_scheduler_flush_deferred_all();
        MIDI_send_off();
        MIDI_disable_manual_polling();
        gv_on_tune_playback_finished(expected_elapsed);
        tune_rt_budget_diag_record_scheduler_group(n_group_events, (get_timer() - callback_start_us) * 0.001, midi_send_accum_us * 0.001, midi_send_count, expected_elapsed);
        if (global.EVENT_HISTORY_AUTO_EXPORT && !global.EVENT_HISTORY_EXPORTED) {
            export_event_history();
            global.EVENT_HISTORY_EXPORTED = true;
        }
        global.loop_runtime_current_iteration = 0;
        global.loop_runtime_active = false;
        if (variable_global_exists("timeline_state")
            && is_struct(global.timeline_state)
            && variable_struct_exists(global.timeline_state, "loop_session")
            && is_struct(global.timeline_state.loop_session)) {
            var _ls_done = global.timeline_state.loop_session;
            _ls_done.phase = "complete";
            _ls_done.active = false;
            _ls_done.current_pass_index = max(0, floor(real(_ls_done.passes_total ?? 0)));
            _ls_done.passes_completed = max(0, floor(real(_ls_done.passes_total ?? 0)));
            _ls_done.phase_start_ms = real(expected_elapsed);
            _ls_done.phase_end_ms = real(expected_elapsed);
            global.timeline_state.loop_session = _ls_done;
        }
        perf_report_complete();
        // Schedule cleanup one beat later (600ms at moderate tempo)
        schedule_tune_cleanup(600);
        // show_debug_message("Tune finished.");
        return;
    }
    
    // Step scheduler runs from Step event and does not arm a time_source timer.
    if (variable_global_exists("tune_scheduler_mode_step") && global.tune_scheduler_mode_step) {
        tune_rt_budget_diag_record_scheduler_group(n_group_events, (get_timer() - callback_start_us) * 0.001, midi_send_accum_us * 0.001, midi_send_count, expected_elapsed);
        return;
    }

    // Schedule next group
    var next_time = real(global.tune_event_groups[global.tune_group_index].time ?? 0) + audio_sched_offset_ms;
    var prev_time = expected_elapsed + audio_sched_offset_ms;
    var delta_ms = next_time - prev_time;
    if (global.PLAYBACK_SCHEDULER_CATCHUP) {
        var real_elapsed_now = timing_get_engine_now_ms() - global.tune_start_real;
        delta_ms = next_time - real_elapsed_now;
    }
    delta_ms = max(delta_ms, 0.001);  // Clamp to minimum time source period
    
    time_source_reconfigure(
        global.tune_timer,
        delta_ms / 1000,
        time_source_units_seconds,
        script_tune_callback_batched,
        [],
        1,
        time_source_expire_after
    );
    
    time_source_start(global.tune_timer);
    tune_rt_budget_diag_record_scheduler_group(n_group_events, (get_timer() - callback_start_us) * 0.001, midi_send_accum_us * 0.001, midi_send_count, expected_elapsed);
}

/// @function tune_scheduler_step_tick()
/// @description Per-frame pump called from obj_game_controller Step event; dispatches all overdue event groups within a budget.
/// @reads global.tune_scheduler_mode_step, global.tune_scheduler_active, global.tune_event_groups, global.tune_group_index, global.tune_start_real, global.PLAYBACK_SCHEDULER_STEP_LOOKAHEAD_MS, global.PLAYBACK_SCHEDULER_MAX_GROUPS_PER_STEP, global.PLAYBACK_SCHEDULER_STEP_MAX_PUMP_US
/// @callers obj_game_controller (Step event)
function tune_scheduler_step_tick() {
    if (!variable_global_exists("tune_scheduler_mode_step") || !global.tune_scheduler_mode_step) return;
    if (!variable_global_exists("tune_scheduler_active") || !global.tune_scheduler_active) return;
    if (!variable_global_exists("tune_event_groups") || !is_array(global.tune_event_groups)) return;
    if (!variable_global_exists("tune_group_index")) return;

    var n_groups = array_length(global.tune_event_groups);
    if (global.tune_group_index < 0 || global.tune_group_index >= n_groups) return;

    var elapsed_ms = timing_get_engine_now_ms() - real(global.tune_start_real ?? 0);
    var audio_sched_offset_ms = 0;
    if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)) {
        if (variable_struct_exists(global.timeline_cfg, "audio_output_offset_ms")) {
            audio_sched_offset_ms = real(variable_struct_get(global.timeline_cfg, "audio_output_offset_ms"));
        }
    }
    var lookahead_ms = max(0, real(global.PLAYBACK_SCHEDULER_STEP_LOOKAHEAD_MS ?? 0));
    var max_groups = max(1, floor(real(global.PLAYBACK_SCHEDULER_MAX_GROUPS_PER_STEP ?? 32)));
    var max_pump_us = max(100, real(global.PLAYBACK_SCHEDULER_STEP_MAX_PUMP_US ?? 1000));
    var pump_start_us = get_timer();

    var dispatched = 0;
    var max_overdue_ms = -1000000000;
    var min_overdue_ms = 1000000000;
    while (dispatched < max_groups && global.tune_group_index < n_groups) {
        if (get_timer() - pump_start_us >= max_pump_us) break;
        var due_time_ms = real(global.tune_event_groups[global.tune_group_index].time ?? 0) + audio_sched_offset_ms;
        if (due_time_ms > elapsed_ms + lookahead_ms) break;
        var overdue_ms = elapsed_ms - due_time_ms;
        if (overdue_ms > max_overdue_ms) max_overdue_ms = overdue_ms;
        if (overdue_ms < min_overdue_ms) min_overdue_ms = overdue_ms;
        script_tune_callback_batched();
        dispatched += 1;
        elapsed_ms = timing_get_engine_now_ms() - real(global.tune_start_real ?? 0);
        if (!variable_global_exists("tune_scheduler_active") || !global.tune_scheduler_active) break;
    }

    if (dispatched > 0) {
        tune_rt_budget_diag_record_scheduler_step_pump(dispatched, max_overdue_ms, min_overdue_ms);
    }
}

// ============ OLD SINGLE-EVENT CALLBACK (PRESERVED FOR REFERENCE) ============

/// @function script_tune_callback()
/// @description LEGACY single-event GML time-source callback â€” superseded by script_tune_callback_batched. Preserved for reference only.
/// @reads global.tune_events, global.tune_index, global.tune_start_real, global.METRONOME_CONFIG, global.midi_output_device, global.tune_timer
/// @writes global.current_note_display, global.tune_index
function script_tune_callback() {

    var ev = global.tune_events[global.tune_index];

    // Debugging: compare real time vs expected tune time
    var real_elapsed = timing_get_engine_now_ms() - global.tune_start_real;
    var expected_elapsed = ev.time;
    // show_debug_message("Event " + string(global.tune_index)
    //     + " expected=" + string(expected_elapsed)
    //     + " real=" + string(real_elapsed));
    
    // Temp: log first and last few events to verify delta calculation
    if (global.tune_index < 3 || global.tune_index > array_length(global.tune_events) - 3) {
        show_debug_message("Event " + string(global.tune_index) + ": real=" + string(real_elapsed) + " expected=" + string(expected_elapsed) + " delta=" + string(real_elapsed - expected_elapsed));
    }

    // PLAY EVENT using Giavapps MIDI send_short
    // Formula: Status Byte = Base Event Code + Channel
    // Note On: 144 + channel, Note Off: 128 + channel
    if (ev.type == "note_on") {
        var status_byte = 144 + ev.channel;
        midi_output_message_send_short(global.midi_output_device, status_byte, ev.note, ev.velocity);
        // show_debug_message("Note ON: " + string(ev.note) + " velocity=" + string(ev.velocity) + " channel=" + string(ev.channel));
    } 
    else if (ev.type == "note_off") {
        var status_byte = 128 + ev.channel;
        midi_output_message_send_short(global.midi_output_device, status_byte, ev.note, 0);
        // show_debug_message("Note OFF: " + string(ev.note) + " channel=" + string(ev.channel));
    }

	//Write to the beam drawing array
		//Future function

	//Write to the EVENT LOG
	// Log event to history for analysis
var note_letter = "";
if (ev.type == "note_on") {
    // Convert MIDI note back to letter (for display/analysis)
    note_letter = midi_to_letter(ev.note, ev.channel);
}

// TEMPORARILY DISABLED FOR TIMING TEST
/*
event_history_add({
    timestamp_ms: real_elapsed,  // Actual elapsed time since tune start
    expected_time_ms: expected_elapsed,  // Expected elapsed time
    actual_time_ms: real_elapsed,  // Same as timestamp for game playback
    delta_ms: real_elapsed - expected_elapsed,  // Timing error (+ = late, - = early)
    
    measure: 0,  // Populated later when metronome added
    beat: 0,
    beat_fraction: 0,
    
    event_type: ev.type,
    source: "game",
    
    note_midi: ev.note ?? 0,
    note_letter: note_letter,
    velocity: ev.velocity ?? 0,
    channel: ev.channel ?? 0,
    
    tune_name: obj_tune.tune_data.filename ?? "unknown",
    event_id: 0,
    is_embellishment: false,
    embellishment_name: "",
    
    timing_quality: "on_time"  // Always perfect for game playback
});
*/
	
	//Write to the Current-Note window (only for non-metronome events)
	if (ev.type == "note_on" && ev.channel != global.METRONOME_CONFIG.channel) {
		var display_text = note_letter + " (delta: " + string(real_elapsed - expected_elapsed) + "ms)";
		global.current_note_display = display_text;
	}

    // Advance index
    global.tune_index++;

    // If no more events, stop
    if (global.tune_index >= array_length(global.tune_events)) {
        var finish_tune_name = string(variable_global_exists("current_tune_name") ? global.current_tune_name : "unknown");
        var finish_cfg_bpm = variable_global_exists("current_bpm") ? real(global.current_bpm) : 0;
        var finish_cfg_grace_ms = variable_global_exists("gracenote_override_ms") ? real(global.gracenote_override_ms) : 0;
        var finish_cfg_swing = variable_global_exists("swing_mult") ? real(global.swing_mult) : 1;
        var finish_play_id_ms = variable_global_exists("tune_start_real") ? floor(real(global.tune_start_real)) : -1;
        global.perf_run_last_elapsed_ms = real(expected_elapsed);
        global.perf_run_last_events_total = array_length(global.tune_events);
        perf_diag_emit("[PLAY_PHASE] PLAY_STOP tune=" + finish_tune_name
            + " play_id=" + string(finish_play_id_ms)
            + " bpm=" + string_format(finish_cfg_bpm, 0, 3)
            + " grace_ms=" + string_format(finish_cfg_grace_ms, 0, 3)
            + " swing=" + string_format(finish_cfg_swing, 0, 3)
            + " elapsed_ms=" + string_format(real(expected_elapsed), 0, 3)
            + " events_total=" + string(array_length(global.tune_events)));
        time_source_stop(global.tune_timer);
        MIDI_send_off();
        MIDI_disable_manual_polling();
        gv_on_tune_playback_finished(expected_elapsed);
        perf_report_complete();
        // Schedule cleanup one beat later (600ms at moderate tempo)
        schedule_tune_cleanup(600);
        // show_debug_message("Tune finished.");
        return;
    }

    // Compute next delay (absolute-time catch-up when enabled)
    var next_time  = global.tune_events[global.tune_index].time;
    var prev_time  = ev.time;
    var delta_ms   = next_time - prev_time;
    if (global.PLAYBACK_SCHEDULER_CATCHUP) {
        var real_elapsed_now = timing_get_engine_now_ms() - global.tune_start_real;
        delta_ms = next_time - real_elapsed_now;
    }
    delta_ms = max(delta_ms, 0.001);

    time_source_reconfigure(
        global.tune_timer,
        delta_ms / 1000,
        time_source_units_seconds,
        script_tune_callback,
        [],
        1,
        time_source_expire_after
    );

    time_source_start(global.tune_timer);
}

/// @function schedule_tune_cleanup(_delay_ms)
/// @description Schedule post-play cleanup bookkeeping after a delay.
/// @param _delay_ms Delay in milliseconds before cleanup (typically one beat duration)

function schedule_tune_cleanup(_delay_ms) {
    var scheduled_play_id = variable_global_exists("tune_start_real") ? floor(real(global.tune_start_real)) : -1;
    var cleanup_timer = time_source_create(
        time_source_global,
        _delay_ms / 1000,
        time_source_units_seconds,
        tune_cleanup_after_finish,
        [scheduled_play_id],
        1,
        time_source_expire_after
    );
    time_source_start(cleanup_timer);
    show_debug_message("â± Scheduled tune cleanup in " + string(_delay_ms) + "ms (play_id=" + string(scheduled_play_id) + ")");
}

/// @function tune_cleanup_after_finish(_scheduled_play_id)
/// @description Stale-safe cleanup callback: preserve legacy calibration summary and persist the immutable completed report once.
/// @reads current play ID, RT diagnostic buffers, global.perf_report_state
/// @writes global.timing_calibration.jitter_summary, run_summaries.jsonl

function tune_cleanup_after_finish(_scheduled_play_id = -1) {
    var current_play_id = variable_global_exists("tune_start_real") ? floor(real(global.tune_start_real)) : -1;
    if (floor(real(_scheduled_play_id)) != current_play_id) {
        show_debug_message("[CLEANUP] skipped stale cleanup callback scheduled_play_id=" + string(_scheduled_play_id)
            + " current_play_id=" + string(current_play_id));
        return;
    }

    timing_calibration_capture_jitter_summary();
    var completed_report = perf_report_complete();
    perf_run_summary_append_latest(completed_report);
    show_debug_message("âœ“ Tune cleanup complete");
}

/// @function timing_calibration_apply_offsets(_audio_ms, _visual_ms, _source_label)
/// @description Apply audio and visual timing offsets (active offsets). Input offset reserved for future MIDI timestamp work.
/// @param _audio_ms Audio output scheduling offset in ms
/// @param _visual_ms Visual alignment offset in ms
/// @param _source_label Optional text label for diagnostics
/// @param [_input_ms] Optional input capture offset in ms; omitted preserves current value
/// @returns Struct { audio_output_offset_ms, visual_alignment_offset_ms, input_capture_offset_ms }
/// @writes global.timeline_cfg.audio_output_offset_ms, global.timeline_cfg.visual_alignment_offset_ms, global.timeline_cfg.input_capture_offset_ms
function timing_calibration_apply_offsets(_audio_ms, _visual_ms, _source_label = "manual", _input_ms = undefined) {
    var cfg = gv_ensure_timeline_cfg_defaults();
    var audio_ms = real(_audio_ms ?? 0);
    var visual_ms = real(_visual_ms ?? 0);
    var input_ms = is_undefined(_input_ms)
        ? (variable_struct_exists(cfg, "input_capture_offset_ms") ? real(variable_struct_get(cfg, "input_capture_offset_ms")) : 0)
        : real(_input_ms);

    variable_struct_set(cfg, "audio_output_offset_ms", audio_ms);
    variable_struct_set(cfg, "visual_alignment_offset_ms", visual_ms);
    variable_struct_set(cfg, "input_capture_offset_ms", input_ms);

    show_debug_message("[CALIBRATION] offsets applied source=" + string(_source_label)
        + " audio=" + string_format(audio_ms, 0, 2)
        + " visual=" + string_format(visual_ms, 0, 2)
        + " input=" + string_format(input_ms, 0, 2));

    return {
        audio_output_offset_ms: audio_ms,
        visual_alignment_offset_ms: visual_ms,
        input_capture_offset_ms: input_ms
    };
}
