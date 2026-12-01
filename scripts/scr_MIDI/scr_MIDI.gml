// scr_MIDI — MIDI device & message utilities
// Purpose: Low-level MIDI I/O, device scanning/opening and input processing used by playback and player input.
// Key responsibilities:
//  - Device scanning/opening (MIDI_scan_input_devices, MIDI_scan_output_devices)
//  - Process incoming MIDI (MIDI_process_messages) and send messages for playback (midi_output_message_send_short)
//  - Helper functions (MIDI_send_off, MIDI_check_errors)
// Related scripts/objects: scr_tune_scripts (playback), obj_player (input)

// Script assets have changed for v2.3.0 see
// https://help.yoyogames.com/hc/en-us/articles/360005277377 for more information

//Macro
//#macro <variable> <expression>;

//Need to re do these to account for broader note range etc.
	#macro NoteOnEvent 144 //midi on event for channel 0
	#macro NoteOffEvent 128 //midi off event for channel 0
	
	#macro NOTE_a 15
	#macro NOTE_g 13
	#macro NOTE_fshp 12
	#macro NOTE_f 11
	#macro NOTE_e 10
	#macro NOTE_d 8
	#macro NOTE_cshp 7
	#macro NOTE_c 6
	#macro NOTE_B 5
	#macro NOTE_A 3
	#macro NOTE_G 1		//set a value for low G,
	
	#macro MidiLowNoteOffset 55
	#macro NoteXOffset 100
	#macro default_velocity 100
	#macro DRUM_Base 41
	
	global.Midi_Note_Values[0]="F#";
	global.Midi_Note_Values[1]="G";
	global.Midi_Note_Values[2]="G#";
	global.Midi_Note_Values[3]="A";
	global.Midi_Note_Values[4]="A#";
	global.Midi_Note_Values[5]="B";
	global.Midi_Note_Values[6]="c";
	global.Midi_Note_Values[7]="c#";
	global.Midi_Note_Values[8]="d";
	global.Midi_Note_Values[9]="d#";
	global.Midi_Note_Values[10]="e";
	global.Midi_Note_Values[11]="f";
	global.Midi_Note_Values[12]="f#";
	global.Midi_Note_Values[13]="g";
	global.Midi_Note_Values[14]="g#";
	global.Midi_Note_Values[15]="a";
	
	/// @function MIDI_enable_manual_polling()
	/// @description Enable manual MIDI message and error polling.
	/// @writes none
	/// @callers MIDI_start_manual_check_messages, timing_calibration_start_midi_loopback, start_play
	function MIDI_enable_manual_polling() {
		midi_input_message_manual_checking(1);
		midi_error_manual_checking(1);
	}

	/// @function MIDI_disable_manual_polling()
	/// @description Disable manual MIDI message and error polling.
	/// @writes none
	/// @callers MIDI_stop_checking_messages_and_errors, timing_calibration_finish_midi_loopback, script_tune_callback_batched, script_tune_callback
	function MIDI_disable_manual_polling() {
		midi_input_message_manual_checking(0);
		midi_error_manual_checking(0);
	}

	/// @function MIDI_output_prime_start(_device)
	/// @description Send gameplay's immediate device-0 constructed prime while retaining the selected output.
	/// @param {real} _device MIDI output device index.
	/// @returns {bool} Whether the selected output is available and the messages were submitted.
	/// @reads MIDI output device list and open state
	/// @writes MIDI output message buffer, MIDI output, debug output
	/// @objects none
	/// @callers MIDI_output_readiness_step
	function MIDI_output_prime_start(_device) {
		if (!is_real(_device) || _device < 0 || floor(_device) != _device
			|| _device >= midi_output_device_count() || !midi_output_device_is_open(_device)) {
			show_debug_message("[MIDI-OUTPUT] Cannot prime an unavailable output.");
			return false;
		}
		if (!midi_output_device_is_open(0)) {
			show_debug_message("[MIDI-OUTPUT] Prime target 0 is not open; messages may not be delivered.");
		}
		show_debug_message("[MIDI-OUTPUT] Prime target 0; configured output "
			+ string(_device) + " '" + midi_output_device_name(_device) + "'.");
		midi_output_message_clear();
		midi_output_message_byte(144);
		midi_output_message_byte(65);
		midi_output_message_byte(110);
		midi_output_message_send(0);
		midi_output_message_clear();
		midi_output_message_byte(128);
		midi_output_message_byte(65);
		midi_output_message_byte(0);
		midi_output_message_send(0);
		return true;
	}

	/// @function MIDI_output_readiness_set(_status, _message)
	/// @description Publish and log a selected-output readiness transition.
	/// @param {string} _status Readiness status.
	/// @param {string} _message User-facing status.
	/// @returns {undefined}
	/// @reads global.midi_output_readiness
	/// @writes global.midi_output_readiness, debug output
	/// @objects none
	/// @callers MIDI_output_readiness_step, MIDI_output_readiness_invalidate
	function MIDI_output_readiness_set(_status, _message) {
		var _state = global.midi_output_readiness;
		if (_state.status != _status || _state.message != _message) {
			show_debug_message("[MIDI-OUTPUT] " + _message);
		}
		_state.status = _status;
		_state.message = _message;
	}

	/// @function MIDI_output_readiness_invalidate(_message, _close_owned)
	/// @description Invalidate readiness; optionally close a service-owned output.
	/// @param {string} _message User-facing reason.
	/// @param {bool} [_close_owned] Close the previously selected service-owned device if still available.
	/// @returns {undefined}
	/// @reads global.midi_output_readiness, MIDI output identity and open state
	/// @writes global.midi_output_readiness, MIDI output and debug output
	/// @objects none
	/// @callers MIDI_output_readiness_step, MIDI_stop_checking_messages_and_errors, scr_settings_OK, calibration loopback starts
	function MIDI_output_readiness_invalidate(_message, _close_owned = false) {
		if (!variable_global_exists("midi_output_readiness") || !is_struct(global.midi_output_readiness)) return;
		var _state = global.midi_output_readiness;
		if (_close_owned && _state.opened_by_service && _state.device >= 0
			&& _state.device < midi_output_device_count()
			&& midi_output_device_name(_state.device) == _state.device_name
			&& midi_output_device_is_open(_state.device)) {
			midi_output_device_close(_state.device);
		}
		_state.device = -1;
		_state.device_name = "";
		_state.opened_by_service = false;
		_state.next_check_us = 0;
		MIDI_output_readiness_set("unavailable", _message);
	}

	/// @function MIDI_output_readiness_step()
	/// @description Open the configured output and send the device-0 prime in the main menu; monitor readiness.
	/// @returns {undefined}
	/// @reads global.midi_output_readiness, global.midi_output_device, global.midi_output_device_name, global.tune_picker, global.timing_calibration, room
	/// @writes global.midi_output_readiness, global.midi_output_device, global.midi_output_device_name, MIDI output and debug output
	/// @objects obj_tune_picker (read)
	/// @callers obj_game_controller Begin Step
	function MIDI_output_readiness_step() {
		var _state = global.midi_output_readiness;
		if (room != Room_main_menu) return;
		var _cal = variable_global_exists("timing_calibration") ? global.timing_calibration : undefined;
		var _advanced = false;
		var _cal_preview = false;
		if (is_struct(_cal)) {
			var _keys = ["midi_loopback", "external_audio_loopback"];
			for (var _i = 0; _i < array_length(_keys); _i++) {
				var _mode = variable_struct_exists(_cal, _keys[_i]) ? _cal[$ _keys[_i]] : undefined;
				if (is_struct(_mode) && bool(_mode.active ?? false)) _advanced = true;
			}
			if (variable_struct_exists(_cal, "calibration_preview") && is_struct(_cal.calibration_preview)) {
				_cal_preview = bool(_cal.calibration_preview.loop_active ?? false)
					|| bool(_cal.calibration_preview.active ?? false);
			}
		}
		if (_advanced) return;
		if (_cal_preview || (variable_global_exists("tune_picker") && instance_exists(global.tune_picker)
			&& variable_instance_exists(global.tune_picker, "audio_preview") && global.tune_picker.audio_preview.active)) return;

		var _selection = global.midi_output_device;
		var _name = string(_state.configured_name);
		if (_selection != _state.selection_index || _name != _state.selection_name) {
			MIDI_output_readiness_invalidate("MIDI output selection changed.", true);
			_state.selection_index = _selection;
			_state.selection_name = _name;
		}

		var _now = get_timer();
		if (_now < _state.next_check_us) return;
		_state.next_check_us = _now + 100000;

		var _count = midi_output_device_count();
		var _index = _selection;
		var _selected_valid = is_real(_index) && _index >= 0 && floor(_index) == _index && _index < _count
			&& midi_output_device_name(_index) == _name;
		if (!_selected_valid) {
			_index = -1;
			for (var _i = 0; _i < _count; _i++) {
				if (midi_output_device_name(_i) == _name) {
					_index = _i;
					break;
				}
			}
			if (_index >= 0) {
				global.midi_output_device = _index;
				global.midi_output_device_name = _name;
				_state.selection_index = _index;
			}
		}
		if (_index >= 0 && global.midi_output_device_name != _name) global.midi_output_device_name = _name;
		if (_index < 0) {
			if (_state.status != "unavailable" || _state.device >= 0) {
				MIDI_output_readiness_invalidate("Selected MIDI output is unavailable.", true);
			} else {
				MIDI_output_readiness_set("unavailable", "Selected MIDI output is unavailable.");
			}
			_state.next_check_us = _now + 1000000;
			return;
		}
		if (_state.status == "ready" && _state.device == _index && _state.device_name == _name
			&& midi_output_device_is_open(_index)) return;
		if (_state.status != "unavailable" || _state.device >= 0) {
			MIDI_output_readiness_invalidate("MIDI output was closed or changed.", true);
		}

		var _opened = !midi_output_device_is_open(_index);
		if (_opened) midi_output_device_open(_index);
		if (!midi_output_device_is_open(_index)) {
			MIDI_output_readiness_set("unavailable", "Selected MIDI output could not be opened.");
			_state.next_check_us = _now + 1000000;
			return;
		}
		_state.device = _index;
		_state.device_name = _name;
		_state.opened_by_service = _opened;
		if (!MIDI_output_prime_start(_index)) {
			MIDI_output_readiness_invalidate("Selected MIDI output could not be primed.", true);
			_state.next_check_us = _now + 1000000;
			return;
		}
		MIDI_output_readiness_set("ready", "MIDI output ready: " + _state.device_name + ".");
	}

	/// @function MIDI_output_readiness_reason()
	/// @description Return a blocking reason unless the configured selected output is ready.
	/// @returns {string} Empty when ready, otherwise a user-facing reason.
	/// @reads global.midi_output_readiness, global.midi_output_device, global.midi_output_device_name, global.timing_calibration, MIDI output identity and open state
	/// @writes none
	/// @objects none
	/// @callers scr_tune_workbench_preview_play, scr_tune_workbench_preview_step, timing_calibration_start_preview_click, timing_calibration_step_preview_click
	function MIDI_output_readiness_reason() {
		var _state = global.midi_output_readiness;
		if (_state.status != "ready") return _state.message;
		if (variable_global_exists("timing_calibration") && is_struct(global.timing_calibration)) {
			var _cal = global.timing_calibration;
			var _keys = ["midi_loopback", "external_audio_loopback"];
			for (var _i = 0; _i < array_length(_keys); _i++) {
				var _mode = variable_struct_exists(_cal, _keys[_i]) ? _cal[$ _keys[_i]] : undefined;
				if (is_struct(_mode) && bool(_mode.active ?? false)) return "MIDI output is in use by calibration.";
			}
		}
		if (_state.device != global.midi_output_device || _state.device_name != string(global.midi_output_device_name)
			|| _state.device_name != _state.configured_name
			|| _state.device < 0 || _state.device >= midi_output_device_count()
			|| midi_output_device_name(_state.device) != _state.device_name || !midi_output_device_is_open(_state.device)) {
			return "Selected MIDI output changed or became unavailable.";
		}
		return "";
	}



//Start manual checking
	/// @function MIDI_start_manual_check_messages()
	/// @description Enable manual MIDI polling, initialize timing diagnostics and submit the existing device-0 prime.
	/// @returns {undefined}
	/// @reads global.MIDI_TIMING_DIAG_ENABLED
	/// @writes global.MIDI_TIMING_DIAG_ENABLED, global.MIDI_TIMING_DIAG_LOG_INTERVAL_MS, global.midi_input_clock_offset_ms, global.midi_timing_delay_buf, global.midi_timing_skew_buf, global.midi_timing_delay_head, global.midi_timing_delay_count, global.midi_timing_diag_last_log_ms, global.midi_timing_diag_zero_count, global.midi_timing_diag_negative_raw_count, global.midi_timing_diag_source_midi_count, global.midi_timing_diag_source_wall_count, MIDI output and debug output
	/// @objects none
	/// @callers start_play
	function MIDI_start_manual_check_messages()
	{
		MIDI_enable_manual_polling();//Enables manual checking of MIDI Messages and errors
		show_debug_message("starting to check MIDI input");

			// Timing diagnostics (off by default). Enable with: global.MIDI_TIMING_DIAG_ENABLED = true;
			if (!variable_global_exists("MIDI_TIMING_DIAG_ENABLED")) global.MIDI_TIMING_DIAG_ENABLED = false;
			if (!variable_global_exists("MIDI_TIMING_DIAG_LOG_INTERVAL_MS")) global.MIDI_TIMING_DIAG_LOG_INTERVAL_MS = 1000;
			global.midi_input_clock_offset_ms = undefined;
			global.midi_timing_delay_buf = array_create(128, 0);
			global.midi_timing_skew_buf = array_create(128, 0);
			global.midi_timing_delay_head = 0;
			global.midi_timing_delay_count = 0;
			global.midi_timing_diag_last_log_ms = timing_get_engine_now_ms();
			global.midi_timing_diag_zero_count = 0;
			global.midi_timing_diag_negative_raw_count = 0;
			global.midi_timing_diag_source_midi_count = 0;
			global.midi_timing_diag_source_wall_count = 0;
	
	//```
		//Play an initial E using the construct method... otherwise it doesnt seem to work for some reason
		midi_output_message_clear();//Clears the MIDI Message buffer
		midi_output_message_byte(144);//Adds one byte to the MIDI Message buffer
		midi_output_message_byte(65);//Adds one byte to the MIDI Message buffer
		midi_output_message_byte(110);//Adds one byte to the MIDI Message buffer
		midi_output_message_send(0);//Sends the MIDI Message to the MIDI Output Device
		show_debug_message("playing initial E to prime buffer");
	
		midi_output_message_clear();//Clears the MIDI Message buffer
		midi_output_message_byte(128);//Adds one byte to the MIDI Message buffer
		midi_output_message_byte(65);//Adds one byte to the MIDI Message buffer
		midi_output_message_byte(0);//Adds one byte to the MIDI Message buffer
		midi_output_message_send(0);//Sends the MIDI Message to the MIDI Output Device
		show_debug_message("stop playing initial E");
	}

/// @function MIDI_timing_diag_record_poll_delay(_delay_ms, _raw_skew_ms, _clock_source)
/// @description Record a MIDI poll delay sample into the rolling diagnostic buffer. No-ops if MIDI_TIMING_DIAG_ENABLED is false.
/// @param {real}   _delay_ms      Processing delay from message timestamp to now (ms)
/// @param {real}   [_raw_skew_ms] Raw clock skew in ms
/// @param {string} [_clock_source] Clock source label
/// @reads   global.MIDI_TIMING_DIAG_ENABLED, global.midi_timing_delay_buf, global.midi_timing_skew_buf, global.midi_timing_delay_head, global.midi_timing_delay_count, global.midi_timing_diag_last_log_ms
/// @writes  global.midi_timing_delay_buf, global.midi_timing_skew_buf, global.midi_timing_delay_head, global.midi_timing_delay_count, global.midi_timing_diag_last_log_ms, global.midi_timing_diag_zero_count, global.midi_timing_diag_negative_raw_count, global.midi_timing_diag_source_midi_count, global.midi_timing_diag_source_wall_count
function MIDI_timing_diag_record_poll_delay(_delay_ms, _raw_skew_ms = 0, _clock_source = "") {
	if (!variable_global_exists("MIDI_TIMING_DIAG_ENABLED") || !global.MIDI_TIMING_DIAG_ENABLED) return;
	if (!variable_global_exists("midi_timing_delay_buf") || !is_array(global.midi_timing_delay_buf)) return;
	if (!variable_global_exists("midi_timing_skew_buf") || !is_array(global.midi_timing_skew_buf)) return;

	var buf = global.midi_timing_delay_buf;
	var skew_buf = global.midi_timing_skew_buf;
	var n_buf = array_length(buf);
	if (n_buf <= 0) return;

	var head = floor(real(global.midi_timing_delay_head ?? 0));
	head = ((head mod n_buf) + n_buf) mod n_buf;
	var delay_ms = max(0, real(_delay_ms));
	var raw_skew_ms = real(_raw_skew_ms);
	buf[head] = delay_ms;
	skew_buf[head] = raw_skew_ms;
	if (delay_ms <= 0.0001) global.midi_timing_diag_zero_count += 1;
	if (raw_skew_ms < 0) global.midi_timing_diag_negative_raw_count += 1;
	if (string(_clock_source) == "midi_input_message_time") global.midi_timing_diag_source_midi_count += 1;
	else global.midi_timing_diag_source_wall_count += 1;

	global.midi_timing_delay_buf = buf;
	global.midi_timing_skew_buf = skew_buf;
	global.midi_timing_delay_head = (head + 1) mod n_buf;
	global.midi_timing_delay_count = min(n_buf, floor(real(global.midi_timing_delay_count ?? 0)) + 1);

	var now_ms = timing_get_engine_now_ms();
	var interval_ms = max(250, real(global.MIDI_TIMING_DIAG_LOG_INTERVAL_MS ?? 1000));
	if ((now_ms - real(global.midi_timing_diag_last_log_ms ?? 0)) < interval_ms) return;

	var count = floor(real(global.midi_timing_delay_count ?? 0));
	if (count < 8) return;

	var vals = array_create(count, 0);
	var skew_vals = array_create(count, 0);
	for (var i = 0; i < count; i++) {
		vals[i] = real(buf[i]);
		skew_vals[i] = real(skew_buf[i]);
	}
	array_sort(vals, function(a, b) { return real(a) - real(b); });
	array_sort(skew_vals, function(a, b) { return real(a) - real(b); });

	var i50 = floor((count - 1) * 0.50);
	var i95 = floor((count - 1) * 0.95);
	var i99 = floor((count - 1) * 0.99);
	var p50 = vals[i50];
	var p95 = vals[i95];
	var p99 = vals[i99];
	var s50 = skew_vals[i50];
	var s95 = skew_vals[i95];
	var s99 = skew_vals[i99];
	var zero_pct = (real(global.midi_timing_diag_zero_count ?? 0) * 100.0) / max(1, count);
	var neg_pct = (real(global.midi_timing_diag_negative_raw_count ?? 0) * 100.0) / max(1, count);
	var src_midi = floor(real(global.midi_timing_diag_source_midi_count ?? 0));
	var src_wall = floor(real(global.midi_timing_diag_source_wall_count ?? 0));

	perf_diag_emit("[MIDI_TIMING] poll_delay_ms p50=" + string_format(p50, 0, 3)
		+ " p95=" + string_format(p95, 0, 3)
		+ " p99=" + string_format(p99, 0, 3)
		+ " | raw_skew_ms p50=" + string_format(s50, 0, 3)
		+ " p95=" + string_format(s95, 0, 3)
		+ " p99=" + string_format(s99, 0, 3)
		+ " | zero%=" + string_format(zero_pct, 0, 1)
		+ " neg%=" + string_format(neg_pct, 0, 1)
		+ " src[midi/wall]=" + string(src_midi) + "/" + string(src_wall)
		+ " n=" + string(count));

	global.midi_timing_diag_zero_count = 0;
	global.midi_timing_diag_negative_raw_count = 0;
	global.midi_timing_diag_source_midi_count = 0;
	global.midi_timing_diag_source_wall_count = 0;
	global.midi_timing_diag_last_log_ms = now_ms;
}

//```

/// @function MIDI_process_messages()
/// @description Process buffered input normally, or drain it during Workbench preview without gameplay/history capture or new MIDI-thru notes.
/// @returns {undefined}
/// @reads   global.tune_picker.audio_preview, global.midi_input_device, global.midi_output_device, global.chanter_channel, global.midi_input_clock_offset_ms, global.MIDI_chanter, global.tune_start_real, global.EVENT_HISTORY_ENABLED, global.EVENT_RUNTIME_CAPTURE_ENABLED, global.enable_current_note_layer, global.current_tune_name, global.timeline_cfg
/// @writes  global.midi_input_clock_offset_ms (re-anchor on drift)
/// @objects obj_tune_picker (read); normal path calls game-viz, panel and history handlers
/// @callers obj_game_controller Begin Step, scr_tune_workbench_preview_stop (drain while still active)
function MIDI_process_messages()
	{
		////Loops through each MIDI Input Message…
		var messages, bytes, byte, byte1, byte2, byte3, byte2note, m, b, time, _MIDI_input_device, _MIDI_output_device, _MIDI_event_number, _last_MIDI_on_event, _chanter_channel;
		byte1=0;
		byte2=0;
		byte3=0;
		byte2note=0;
		messages = midi_input_message_count(global.midi_input_device);
		if (scr_tune_workbench_preview_is_active()) {
			var _preview = global.tune_picker.audio_preview;
			if (_preview.device >= 0 && _preview.device < midi_output_device_count()
				&& midi_output_device_name(_preview.device) == _preview.device_name
				&& midi_output_device_is_open(_preview.device)) {
				var _chanter = variable_global_exists("MIDI_chanter") && !is_undefined(global.MIDI_chanter)
					? global.MIDI_chanter : "default";
				// Release any pre-preview MIDI-thru note, but never open a new one.
				for (var _pi = 0; _pi < messages; _pi++) {
					if (midi_input_message_size(global.midi_input_device, _pi) < 3) continue;
					var _status = midi_input_message_byte(global.midi_input_device, _pi, 0);
					var _kind = _status & 240;
					var _velocity = midi_input_message_byte(global.midi_input_device, _pi, 2);
					if (_kind != 128 && !(_kind == 144 && _velocity == 0)) continue;
					var _note = midi_input_message_byte(global.midi_input_device, _pi, 1);
					var _canonical = chanter_midi_to_canonical(_note, _chanter, _status & 15);
					if (string_length(_canonical) > 0) {
						var _mapped = chanter_canonical_to_midi(_canonical, _chanter);
						if (!is_undefined(_mapped)) _note = _mapped;
					}
					MIDI_send_tune_note(_preview.device, { type: "note_off", channel: 0, note: _note, velocity: 0 });
				}
			}
			return;
		}

		static _cal_is_active_idx = -1;
		static _cal_is_active_has = false;
		static _cal_rx_idx = -1;
		static _cal_rx_has = false;
		static _apply_idx = -1;
		static _apply_has = false;
		static _suppress_idx = -1;
		static _suppress_has = false;
		if (_cal_is_active_idx < 0) {
			_cal_is_active_idx = asset_get_index("timing_calibration_is_active");
			_cal_is_active_has = script_exists(_cal_is_active_idx);
		}
		if (_cal_rx_idx < 0) {
			_cal_rx_idx = asset_get_index("timing_calibration_on_midi_message");
			_cal_rx_has = script_exists(_cal_rx_idx);
		}
		if (_apply_idx < 0) {
			_apply_idx = asset_get_index("apply_calibration_offset");
			_apply_has = script_exists(_apply_idx);
		}
		if (_suppress_idx < 0) {
			_suppress_idx = asset_get_index("timing_calibration_should_suppress_midi_thru");
			_suppress_has = script_exists(_suppress_idx);
		}

		var _use_current_note_panel = (!variable_global_exists("enable_current_note_layer") || global.enable_current_note_layer);
		var _has_tune_start_real = (variable_global_exists("tune_start_real") && global.tune_start_real != undefined);
		var _tune_start_real = _has_tune_start_real ? real(global.tune_start_real) : 0;
		var _suppress_midi_thru = _suppress_has ? bool(script_execute(_suppress_idx)) : false;
		var _event_history_enabled = variable_global_exists("EVENT_HISTORY_ENABLED") && global.EVENT_HISTORY_ENABLED;
		var _runtime_capture_enabled = variable_global_exists("EVENT_RUNTIME_CAPTURE_ENABLED") && global.EVENT_RUNTIME_CAPTURE_ENABLED;
		var _use_legacy_history = !_runtime_capture_enabled;
		var _midi_timing_diag_enabled = variable_global_exists("MIDI_TIMING_DIAG_ENABLED") && global.MIDI_TIMING_DIAG_ENABLED;
		var _audio_offset_ms = 0;
		var _visual_offset_ms = 0;
		var _input_offset_ms = 0;
		if (_event_history_enabled && variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg)) {
			_audio_offset_ms = variable_struct_exists(global.timeline_cfg, "audio_output_offset_ms")
				? real(variable_struct_get(global.timeline_cfg, "audio_output_offset_ms"))
				: 0;
			_visual_offset_ms = variable_struct_exists(global.timeline_cfg, "visual_alignment_offset_ms")
				? real(variable_struct_get(global.timeline_cfg, "visual_alignment_offset_ms"))
				: 0;
			_input_offset_ms = variable_struct_exists(global.timeline_cfg, "input_capture_offset_ms")
				? real(variable_struct_get(global.timeline_cfg, "input_capture_offset_ms"))
				: 0;
		}

		var _cal_is_active = false;
		if (_cal_is_active_has) {
			_cal_is_active = bool(script_execute(_cal_is_active_idx));
		}
		if (messages <= 0 && !_cal_is_active) {
			return;
		}
		if (_cal_is_active) {
			static _cal_rx_scan_last_ms = -1000;
			var _scan_now_ms = timing_get_engine_now_ms();
			var _cal_rebind_candidate = -1;
			if ((_scan_now_ms - _cal_rx_scan_last_ms) >= 250) {
				var _scan = "";
				var _in_count = midi_input_device_count();
				var _selected_in = floor(real(global.midi_input_device));
				for (var _di = 0; _di < _in_count; _di++) {
					var _msg_count = (_di == _selected_in) ? messages : midi_input_message_count(_di);
					if (_di != _selected_in && _msg_count > 0 && _cal_rebind_candidate < 0) {
						_cal_rebind_candidate = _di;
					}
					if (_msg_count > 0 || _di == _selected_in) {
						if (_scan != "") _scan += " | ";
						_scan += "in[" + string(_di) + "]=" + string(_msg_count)
							+ " '" + string(midi_input_device_name(_di)) + "'";
					}
				}
				show_debug_message("[CAL_LOOPBACK_RX_SCAN] " + _scan);
				_cal_rx_scan_last_ms = _scan_now_ms;
				if (_cal_rebind_candidate >= 0) {
					global.midi_input_device = _cal_rebind_candidate;
					if (_cal_rebind_candidate < midi_input_device_count()) {
						global.midi_input_device_name = midi_input_device_name(_cal_rebind_candidate);
					}
					messages = midi_input_message_count(global.midi_input_device);
					show_debug_message("[CAL_LOOPBACK_RX_SCAN] rebound input to index "
						+ string(global.midi_input_device) + " '" + string(global.midi_input_device_name) + "'");
				}
			}
		}
		if (messages <= 0) {
			return;
		}
		_last_MIDI_on_event = 0;
		_MIDI_input_device = global.midi_input_device;
		_MIDI_output_device = global.midi_output_device;
		_chanter_channel = global.chanter_channel;
		var _midi_chanter_name = (variable_global_exists("MIDI_chanter") && !is_undefined(global.MIDI_chanter))
			? global.MIDI_chanter
			: "default";
		var _playback_complete = false;
		var _timeline_state = undefined;
		if (variable_global_exists("timeline_state")) {
			_timeline_state = global.timeline_state;
			if (is_struct(_timeline_state) && variable_struct_exists(_timeline_state, "playback_complete")) {
				_playback_complete = bool(variable_struct_get(_timeline_state, "playback_complete"));
			}
		}
		// Prefer MIDI device message timestamp when available; fallback to realtime.
		
//		```
			for (m = 0; m < messages; m++)	{
				////Composes the MIDI Input Message...
				bytes = midi_input_message_size(_MIDI_input_device,m);
		
//		```
		
		var wall_now = timing_get_engine_now_ms();
		var raw_abs_time = wall_now;
		var clock_source = "current_time";
		var msg_time = midi_input_message_time(_MIDI_input_device, m);
		if (!is_undefined(msg_time)) {
			var msg_time_real = real(msg_time);
			if (msg_time_real >= 0) {
				if (!variable_global_exists("midi_input_clock_offset_ms") || is_undefined(global.midi_input_clock_offset_ms)) {
					global.midi_input_clock_offset_ms = wall_now - msg_time_real;
				}

				raw_abs_time = msg_time_real + real(global.midi_input_clock_offset_ms);
				// Re-anchor if clock offset becomes clearly invalid.
				if (abs(raw_abs_time - wall_now) > 10000) {
					global.midi_input_clock_offset_ms = wall_now - msg_time_real;
					raw_abs_time = msg_time_real + real(global.midi_input_clock_offset_ms);
				}
				clock_source = "midi_input_message_time";
			}
		}

		time = raw_abs_time;
		var raw_poll_skew_ms = wall_now - raw_abs_time;
		var processing_delay_ms = max(0, raw_poll_skew_ms);
		if (_midi_timing_diag_enabled) {
			MIDI_timing_diag_record_poll_delay(processing_delay_ms, raw_poll_skew_ms, clock_source);
		}
		
//		```
		_MIDI_event_number = global.Midi_event_number;
		_last_MIDI_on_event = global.Midi_last_event_number;

		byte1 = (bytes > 0) ? midi_input_message_byte(_MIDI_input_device, m, 0) : 0;
		byte2 = (bytes > 1) ? midi_input_message_byte(_MIDI_input_device, m, 1) : 0;
		byte3 = (bytes > 2) ? midi_input_message_byte(_MIDI_input_device, m, 2) : 0;
		byte2note = byte2 - MidiLowNoteOffset;

	//	if (byte1>=NoteOnEvent && byte1<=(NoteOnEvent+15)) {
	//		//write note to MIDI log if it is a note event
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_time]=time;
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_source]="player";
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_type]=byte1;
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_note]=byte2note;
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_velocity]=byte3;
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_measure]=global.metronome_current_measure;
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_beat]=global.metronome_current_beat;
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_length]=0;
	//		global.MIDI_log[_MIDI_event_number][MIDI_log_note_off]=0;
	//		global.Midi_last_event_number=_MIDI_event_number;
	//		global.Midi_event_number++;
	//
	//		show_debug_message( string(global.MIDI_log[_MIDI_event_number][MIDI_log_time]) + " - gametime: " + string(global.metronome_curent_time));
	//		//write to notebeam drawing table.
	//		//should add an if statement so note beams is optional.
	//		array_push(global.ID_note_beams.draw_array, _MIDI_event_number);
	//	}
	//
	//	else if (byte1>=NoteOffEvent && byte1<NoteOnEvent) {
	//		global.MIDI_log[_last_MIDI_on_event][MIDI_log_note_off] = time;
	//		global.MIDI_log[_last_MIDI_on_event][MIDI_log_length] = global.MIDI_log[_last_MIDI_on_event][MIDI_log_note_off]-global.MIDI_log[_last_MIDI_on_event][MIDI_log_time];
//```
//		//		show_debug_message( string(global.MIDI_log[_last_MIDI_on_event][MIDI_log_note_off]));
//	}
//```
		//  Having parsed the input, do something with it!
		var log_channel = (byte1 >= 128) ? (byte1 & 15) : 0;
		var normalized_time = time;
		if (_has_tune_start_real) {
			normalized_time = time - _tune_start_real;
		}
		var status_type = byte1 & 240;  // Clear channel bits
		var raw_note_midi = byte2;
		var normalized_note_midi = raw_note_midi;
		var canonical_note = "";
		var is_note_message = (status_type == 144 || status_type == 128);
		if (is_note_message) {
			canonical_note = chanter_midi_to_canonical(raw_note_midi, _midi_chanter_name, log_channel);
			if (string_length(canonical_note) > 0) {
				var mapped_note = chanter_canonical_to_midi(canonical_note, _midi_chanter_name);
				if (!is_undefined(mapped_note)) {
					normalized_note_midi = mapped_note;
				}
			}
		}

		if (_cal_rx_has) {
			// Use raw MIDI note for loopback calibration matching; chanter normalization is gameplay-only.
			script_execute(_cal_rx_idx, status_type, raw_note_midi, byte3, log_channel);
		}

		if (_apply_has) {
			normalized_time = script_execute(_apply_idx, "midi_in", normalized_time);
		}

		if (status_type == 144 && byte3 > 0) {
			gv_on_player_note_on(normalized_note_midi, log_channel, normalized_time, byte3, canonical_note);
		} else if (status_type == 128 || (status_type == 144 && byte3 <= 0)) {
			gv_on_player_note_off(normalized_note_midi, log_channel, normalized_time, canonical_note);
		}

		if (_use_current_note_panel) {
			if (status_type == 144 && byte3 > 0) {
				cn_panel_on_player_note_on(normalized_note_midi, log_channel, normalized_time);
			} else if (status_type == 128 || (status_type == 144 && byte3 <= 0)) {
				cn_panel_on_player_note_off(normalized_note_midi, log_channel, normalized_time);
			}
		}

		// Determine event type from MIDI status byte once for runtime capture and legacy fallback.
		var ev_type = "unknown";
		if (status_type == 144) {  // Note On
			ev_type = (byte3 > 0) ? "note_on" : "note_off";  // Velocity-zero = note off
		} else if (status_type == 128) {  // Note Off
			ev_type = "note_off";
		}

		if (_runtime_capture_enabled) {
			event_runtime_capture_player(ev_type, normalized_time, normalized_note_midi, log_channel, byte3);
		}

		if (_event_history_enabled) {
			if (_use_legacy_history) {
				// Legacy export/judge path fallback when runtime sidecar capture is disabled.
				event_history_add({
					timestamp_ms: normalized_time,
					raw_timestamp_ms: raw_abs_time,
					normalized_time_ms: normalized_time,
					processing_delay_ms: processing_delay_ms,
					clock_source: clock_source,
					expected_time_ms: 0,
					actual_time_ms: normalized_time,
					delta_ms: 0,
					canonical_time_ms: normalized_time + _input_offset_ms,
					audio_target_time_ms: normalized_time + _audio_offset_ms,
					visual_target_time_ms: normalized_time + _visual_offset_ms,
					input_aligned_time_ms: normalized_time + _input_offset_ms,
					event_type: ev_type,
					source: "player",
					note_midi: normalized_note_midi,
					note_midi_raw: raw_note_midi,
					note_canonical: canonical_note,
					velocity: byte3,
					channel: log_channel,
					tune_name: variable_global_exists("current_tune_name") ? global.current_tune_name : "unknown",
					event_id: 0,
					marker_type: "",
					measure: 0,
					beat: 0,
					beat_fraction: 0,
					audio_output_offset_ms: _audio_offset_ms,
					visual_alignment_offset_ms: _visual_offset_ms,
					input_capture_offset_ms: _input_offset_ms,
				});
			}
		}
		var out_status = byte1;
		if (byte1 < 240) {
			// Force output to channel 0 for channel voice messages.
			out_status = (byte1 & 240);
		}
		var out_data1 = byte2;
		if (is_note_message) {
			out_data1 = normalized_note_midi;
		}
		if (!_suppress_midi_thru && !_playback_complete) {
			midi_output_message_send_short(_MIDI_output_device, out_status, out_data1, byte3);  //Sends the MIDI Message to the MIDI Output Device
		}
//```
//			show_debug_message("Send to" + string(_MIDI_output_device) + "Note: " + string(byte2note) );
//			show_debug_message(string(time) + "  " + string(byte1) + "  " + string(byte2) + "  " + string(byte3));
//			global.MIDI_log[_MIDI_event_number][MIDI_log_time]=time;
//			global.MIDI_log[_MIDI_event_number][MIDI_log_source]="pipes";
//			global.MIDI_log[_MIDI_event_number][MIDI_log_type]=byte1;			
//			global.MIDI_log[_MIDI_event_number][MIDI_log_note]=byte2;
//			global.MIDI_log[_MIDI_event_number][MIDI_log_note_off]= ;
//			global.MIDI_log[_MIDI_event_number][MIDI_log_velocity]=byte3;
//			show_debug_message("time: " + string(MIDI_log[_MIDI_event_number][MIDI_log_time])+"type: " + string(MIDI_log[_MIDI_event_number][MIDI_log_type])+"note: " + string(MIDI_log[_MIDI_event_number][MIDI_log_note]) );
	}
}

/// @function MIDI_send_tune_note(_device, _event)
/// @description Dispatch a prepared note event through the shared Giavapps MIDI output path.
/// @param {real} _device Open output device index.
/// @param {struct} _event Valid note_on or note_off with channel, note and velocity.
/// @returns {undefined}
/// @reads function parameters
/// @writes MIDI output only
/// @objects none
/// @callers script_tune_callback_batched, MIDI_process_messages, scr_tune_workbench_preview_step, scr_tune_workbench_preview_stop
function MIDI_send_tune_note(_device, _event) {
	if (_event.type == "note_on") {
		midi_output_message_send_short(_device, 144 + _event.channel, _event.note, _event.velocity);
	} else if (_event.type == "note_off") {
		midi_output_message_send_short(_device, 128 + _event.channel, _event.note, 0);
	} else {
		show_debug_message("[MIDI] Expected a prepared note event, received " + string(_event.type));
	}
}

/// @function MIDI_send_off()
/// @description Send MIDI note-off for all 128 notes on all 16 channels to the current output device. Call on tune end or stop.
/// @reads   global.midi_output_device
/// @callers scr_button_scripts (stop/end-of-tune path), obj_game_controller Destroy
function MIDI_send_off() 	{
	// Send note-off to all notes on all channels on the main output device
	if (!variable_global_exists("midi_output_device")) {
		show_debug_message("MIDI output device not initialized");
		return;
	}

	var out_idx = floor(real(global.midi_output_device));
	var out_count = midi_output_device_count();
	if (out_idx < 0 || out_idx >= out_count) {
		show_debug_message("MIDI_send_off skipped: invalid output device index " + string(out_idx));
		return;
	}
	
	var channel, note;
	for (channel = 0; channel < 16; channel++) {
		var status_byte = 128 + channel; // Note-off (128) + channel
		for (note = 0; note < 128; note++) {
			midi_output_message_send_short(out_idx, status_byte, note, 0);
		}
	}
	show_debug_message("✓ All notes stopped on all channels");
}

/// @function MIDI_check_errors()
/// @description Poll and log any pending MIDI error messages. Call each step when MIDI checking is active.
/// @callers obj_game_controller Step
function MIDI_check_errors() 	{
	var errors, e;
	errors = midi_error_count();
	for(e=0; e<errors; e++)		{
		show_debug_message(midi_error_string(e));
	}
}

/// @function MIDI_stop_checking_messages_and_errors()
/// @description Invalidate selected-output readiness, disable polling, and close all MIDI devices.
/// @returns {undefined}
/// @reads global.midi_output_readiness
/// @writes global.midi_output_readiness, MIDI input/output and debug output
/// @objects none
/// @callers obj_game_controller Destroy, scr_button_scripts
function MIDI_stop_checking_messages_and_errors()  {
	MIDI_output_readiness_invalidate("MIDI outputs closed.");
	MIDI_disable_manual_polling();//Disables manual checking of MIDI Messages and errors
	midi_input_device_close_all();
	midi_output_device_close_all();
}

//Find Blair Chanter device number
//****This should be changed to allow any input to be selected via a menu system
//function MIDI_set_global_chanternumber()
//	{
//		var devices, d, str;
//		devices = midi_input_device_count();
//		global.chantername = "Blair Pipe MIDI"; //Name of target chanter, hard coded to Blair
//		global.chanternumber = 0; //Sets defualt chanter number to first input device
//		str="";
//		//Loops through each MIDI Input Device to find the blair…
//		for(d = 0; d < devices; d++)  {
//			if (midi_input_device_name(d) = global.chantername)  {
//				global.chanternumber = d;
//			}
//		}
//		show_debug_message(global.chantername + " set to: " + string(global.chanternumber));	
//	}

/// @function MIDI_show_input_devices()
/// @description Show a dialog listing all available MIDI input device names (debug utility).
function MIDI_show_input_devices() {
	    var str, i;
		str = "MIDI INPUT DEVICES\n\n";
		for(i=0; i<midi_input_device_count(); i++)  {
			str += midi_input_device_name(i)+"\n";
		}
		show_message(str);
}

/// @function MIDI_scan_input_devices()
/// @description Populate global.midi_input_devices with current device name list.
/// @writes  global.midi_input_devices
/// @callers obj_game_controller Create, obj_ui_controller (device settings)
function MIDI_scan_input_devices() {
	global.midi_input_devices = [];
	var device_count = midi_input_device_count();
	for (var i = 0; i < device_count; i++) {
		global.midi_input_devices[i] = midi_input_device_name(i);
	}
}

/// @function MIDI_scan_output_devices()
/// @description Populate global.midi_output_devices with current device name list.
/// @writes  global.midi_output_devices
/// @callers obj_game_controller Create, obj_ui_controller (device settings)
function MIDI_scan_output_devices() {
	global.midi_output_devices = [];
	var device_count = midi_output_device_count();
	for (var i = 0; i < device_count; i++) {
		global.midi_output_devices[i] = midi_output_device_name(i);
	}
}
	
/// @function MIDI_show_output_devices()
/// @description Show a dialog listing all available MIDI output device names (debug utility).
function MIDI_show_output_devices() {
	var str, i;
	str = "MIDI OUTPUT DEVICES\n\n";
	for(i=0; i<midi_output_device_count(); i++)  {
		str += midi_output_device_name(i)+"\n";
	}
	show_message(str);
}
