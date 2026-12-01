// scr_UI_scripts — UI layer utilities & field sync
// Purpose: Helpers for mapping layer names/indices, refreshing UI assets, and updating fields from global arrays.
// Key functions: GetLayerNameFromIndex, GetLayerIndexFromName, scr_update_fields, scr_ui_refresh

/// @function ui_select_file(_filter)
/// @description Open the native file dialog and report selection status.
/// @param {string} _filter Native file type filter.
/// @returns {struct} Selection status and path.
/// @reads os_type
/// @writes debug output
/// @objects none
/// @callers Tune Workbench import
function ui_select_file(_filter) {
	if (os_type != os_windows && os_type != os_macosx) {
		return { status: "unsupported", path: "" };
	}
	var _path;
	try {
		_path = string(get_open_filename(string(_filter), ""));
	} catch (_error) {
		show_debug_message("[UI] File selection failed: " + string(_error));
		return { status: "error", path: "", message: "File selection failed; see debug output." };
	}
	if (_path == "") return { status: "cancelled", path: "" };
	return { status: "selected", path: _path };
}

/// @desc UI Layer Utilities
//test//
/// @function GetLayerNameFromIndex(_index)
	/// @description Return the layer name string for a given index, or "unknown layer" if invalid.
	/// @reads global.ui_layer_names
	function GetLayerNameFromIndex(_index) {
	    if (_index >= 0 && _index < array_length(global.ui_layer_names)) {
	        return global.ui_layer_names[_index];
	    }
	    return "unknown layer";
	}

/// @function GetLayerIndexFromName(_name)
	/// @description Return the numeric index for a given layer name, or -1 if not found.
	/// @reads global.ui_layer_names
	function GetLayerIndexFromName(_name) {
	    var len = array_length(global.ui_layer_names);
	    for (var i = 0; i < len; i++) {
	        if (global.ui_layer_names[i] == _name) {
	            return i;
	        }
	    }
	    return -1;
	}

	/// @function ui_window_register(_id, _layer_name, _group, _exclusive, _modal, _room_modes)
	/// @description Register one layer-backed window descriptor and seed its current visibility state.
	/// @param {string} _id Stable window identifier.
	/// @param {string} _layer_name Room layer name.
	/// @param {string} _group Exclusive/coexistence group name.
	/// @param {bool} _exclusive Close other open windows in the same group when shown.
	/// @param {bool} _modal Whether this window blocks input to other layers.
	/// @param {struct} _room_modes Struct mapping room mode IDs to desired visibility.
	/// @returns {bool} True when the descriptor was registered.
	/// @reads RoomUI layer visibility
	/// @writes global.ui_window_registry, global.ui_window_states, global.ui_window_modal_stack
	/// @objects RoomUI layers
	/// @callers ui_window_state_init
	function ui_window_register(_id, _layer_name, _group, _exclusive, _modal, _room_modes) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) {
			global.ui_window_registry = {};
		}
		if (!variable_global_exists("ui_window_states") || !is_struct(global.ui_window_states)) {
			global.ui_window_states = {};
		}
		if (!variable_global_exists("ui_window_modal_stack") || !is_array(global.ui_window_modal_stack)) {
			global.ui_window_modal_stack = [];
		}

		var _key = string(_id);
		var _layer = string(_layer_name);
		if (_key == "" || _layer == "") return false;

		variable_struct_set(global.ui_window_registry, _key, {
			id: _key,
			layer_name: _layer,
			group: string(_group),
			exclusive: bool(_exclusive),
			modal: bool(_modal),
			room_modes: is_struct(_room_modes) ? _room_modes : {}
		});

		var _layer_id = layer_get_id(_layer);
		var _is_open = (_layer_id != -1) && layer_get_visible(_layer_id);
		variable_struct_set(global.ui_window_states, _key, { is_open: _is_open, focus_name: "" });
		return true;
	}

	/// @function ui_window_state_init()
	/// @description Initialize descriptors for the project's existing UI layers.
	/// @returns {bool} True when the registry is ready.
	/// @reads RoomUI layer names and visibility
	/// @writes global.ui_window_registry, global.ui_window_states, global.ui_window_modal_stack
	/// @objects obj_ui_controller
	/// @callers obj_ui_controller Create
	function ui_window_state_init() {
		if (variable_global_exists("ui_window_registry") && is_struct(global.ui_window_registry)) return true;

		global.ui_window_registry = {};
		global.ui_window_states = {};
		global.ui_window_modal_stack = [];

		var _definitions = [
			{ id: "main_menu_layer", group: "menu_root", exclusive: false, modal: false, modes: { main: true, play: false } },
			{ id: "settings_window_layer", group: "menu_dialog", exclusive: true, modal: false, modes: { main: false, play: false } },
			{ id: "tune_window_layer", group: "menu_dialog", exclusive: true, modal: true, modes: { main: false, play: false } },
			{ id: "gameplay_layer", group: "play_root", exclusive: false, modal: false, modes: { main: false, play: true } },
			{ id: "current_note_layer", group: "play_overlay", exclusive: false, modal: false, modes: { main: false, play: false } },
			{ id: "judge_settings_layer", group: "menu_dialog", exclusive: true, modal: false, modes: { main: false, play: false } },
			{ id: "player_window_layer", group: "menu_dialog", exclusive: true, modal: false, modes: { main: false, play: false } },
			{ id: "loop_score_overview_layer", group: "play_overlay", exclusive: false, modal: false, modes: { main: false, play: false } },
			{ id: "calibration_window_layer", group: "menu_dialog", exclusive: true, modal: false, modes: { main: false, play: false } }
		];

		for (var _i = 0; _i < array_length(_definitions); _i++) {
			var _def = _definitions[_i];
			ui_window_register(_def.id, _def.id, _def.group, _def.exclusive, _def.modal, _def.modes);
		}
		return true;
	}

	/// @function ui_window_apply_layer_state(_id, _open, _force_refresh)
	/// @description Apply registered layer visibility/activation, stopping Workbench audio before closing it or opening MIDI settings/calibration.
	/// @param {string} _id Registered window identifier.
	/// @param {bool} _open Desired open state.
	/// @param {bool} _force_refresh Force a visibility cycle for an already-open layer.
	/// @returns {bool} True when the layer exists and the desired state was applied.
	/// @reads global.tune_picker, global.ui_window_registry, global.ui_window_states, global.ui_window_modal_stack
	/// @writes picker preview state, RoomUI layer visibility/activation, global.ui_window_states, global.ui_window_modal_stack
	/// @objects RoomUI layers, obj_tune_picker (read+write)
	/// @callers ui_window_set_open, ui_window_hide_all_except, ui_window_hide_group, ui_window_apply_room_mode
	function ui_window_apply_layer_state(_id, _open, _force_refresh = false) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) return false;
		var _key = string(_id);
		if (!variable_struct_exists(global.ui_window_registry, _key)) return false;
		var _def = variable_struct_get(global.ui_window_registry, _key);
		var _layer_id = layer_get_id(string(_def.layer_name));
		if (_layer_id == -1) return false;

		var _was_open = layer_get_visible(_layer_id);
		if ((!_open && _key == "tune_window_layer")
			|| (_open && (_key == "calibration_window_layer" || _key == "settings_window_layer"))) {
			if (variable_global_exists("tune_picker")) scr_tune_workbench_preview_stop(global.tune_picker);
		}
		if (_open) {
			if (_force_refresh && _was_open) layer_set_visible(_layer_id, false);
			layer_set_visible(_layer_id, true);
			instance_activate_layer(_layer_id);
		} else {
			layer_set_visible(_layer_id, false);
			instance_deactivate_layer(_layer_id);
		}

		if (!is_struct(global.ui_window_states)) global.ui_window_states = {};
		var _state = variable_struct_exists(global.ui_window_states, _key)
			? variable_struct_get(global.ui_window_states, _key)
			: { is_open: false, focus_name: "" };
		_state.is_open = bool(_open);
		variable_struct_set(global.ui_window_states, _key, _state);

		if (bool(_def.modal)) {
			var _stack = global.ui_window_modal_stack;
			for (var _i = array_length(_stack) - 1; _i >= 0; _i--) {
				if (string(_stack[_i]) == _key) array_delete(_stack, _i, 1);
			}
			if (_open) array_push(_stack, _key);
			global.ui_window_modal_stack = _stack;
		}

		if (_key == "calibration_window_layer" && _was_open != bool(_open)) {
			if (_open) {
				var _apply_idx = asset_get_index("timing_calibration_apply_profile_for_current_device");
				var _begin_idx = asset_get_index("timing_calibration_begin_session");
				if (script_exists(_apply_idx)) script_execute(_apply_idx);
				if (script_exists(_begin_idx)) script_execute(_begin_idx);
			} else {
				var _commit_idx = asset_get_index("timing_calibration_get_session_commit_on_close");
				var _close_idx = asset_get_index("timing_calibration_close_session");
				if (script_exists(_commit_idx) && script_exists(_close_idx)) {
					script_execute(_close_idx, script_execute(_commit_idx));
				}
			}
			var _refresh_idx = asset_get_index("scr_button_calibration_refresh_ui");
			if (script_exists(_refresh_idx)) script_execute(_refresh_idx);
		}
		return true;
	}

	/// @function ui_window_is_open(_id)
	/// @description Query actual layer visibility for a registered window.
	/// @param {string} _id Registered window identifier.
	/// @returns {bool} True when its layer exists and is visible.
	/// @reads global.ui_window_registry, RoomUI layer visibility
	/// @writes none
	/// @objects RoomUI layers
	/// @callers ui_window_toggle, ui_window_top_modal_layer
	function ui_window_is_open(_id) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) return false;
		var _key = string(_id);
		if (!variable_struct_exists(global.ui_window_registry, _key)) return false;
		var _def = variable_struct_get(global.ui_window_registry, _key);
		var _layer_id = layer_get_id(string(_def.layer_name));
		return (_layer_id != -1) && layer_get_visible(_layer_id);
	}

	/// @function ui_window_set_open(_id, _open, _force_refresh)
	/// @description Idempotently show or hide a registered window and apply its exclusive group.
	/// @param {string} _id Registered window identifier.
	/// @param {bool} _open Desired visibility.
	/// @param {bool} _force_refresh Force refresh for the target layer.
	/// @returns {bool} True when the request was applied to a layer in the current room.
	/// @reads global.ui_window_registry, RoomUI layer availability
	/// @writes global.ui_window_states, global.ui_window_modal_stack, RoomUI layer visibility/activation
	/// @objects RoomUI layers
	/// @callers ui_window_toggle, ui_window_set_layer_open, ui_window_close_top_modal
	function ui_window_set_open(_id, _open, _force_refresh = false) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) return false;
		var _key = string(_id);
		if (!variable_struct_exists(global.ui_window_registry, _key)) return false;
		var _def = variable_struct_get(global.ui_window_registry, _key);
		if (layer_get_id(string(_def.layer_name)) == -1) return false;
		if (bool(_open) && bool(_def.exclusive)) {
			var _ids = variable_struct_get_names(global.ui_window_registry);
			for (var _i = 0; _i < array_length(_ids); _i++) {
				var _other_id = string(_ids[_i]);
				if (_other_id == _key) continue;
				var _other = variable_struct_get(global.ui_window_registry, _other_id);
				if (string(_other.group) == string(_def.group)) {
					ui_window_apply_layer_state(_other_id, false, false);
				}
			}
		}
		return ui_window_apply_layer_state(_key, bool(_open), bool(_force_refresh));
	}

	/// @function ui_window_toggle(_id)
	/// @description Toggle one registered window.
	/// @param {string} _id Registered window identifier.
	/// @returns {bool} True when the request was applied.
	/// @reads global.ui_window_registry, RoomUI layer visibility
	/// @writes global.ui_window_states, global.ui_window_modal_stack, RoomUI layer visibility/activation
	/// @objects RoomUI layers
	/// @callers scr_toggle_loop_score_overview
	function ui_window_toggle(_id) {
		return ui_window_set_open(_id, !ui_window_is_open(_id));
	}

	/// @function ui_window_id_for_layer(_layer_name)
	/// @description Resolve a registered window ID from its room layer name.
	/// @param {string} _layer_name Room layer name.
	/// @returns {string} Window ID, or "" when the layer is not registered.
	/// @reads global.ui_window_registry
	/// @writes none
	/// @objects none
	/// @callers ui_window_set_layer_open
	function ui_window_id_for_layer(_layer_name) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) return "";
		var _ids = variable_struct_get_names(global.ui_window_registry);
		for (var _i = 0; _i < array_length(_ids); _i++) {
			var _id = string(_ids[_i]);
			var _def = variable_struct_get(global.ui_window_registry, _id);
			if (string(_def.layer_name) == string(_layer_name)) return _id;
		}
		return "";
	}

	/// @function ui_window_set_layer_open(_layer_name, _open)
	/// @description Set a registered layer's visibility through the window coordinator.
	/// @param {string} _layer_name Room layer name.
	/// @param {bool} _open Desired visibility.
	/// @returns {bool} True when a registered layer was updated.
	/// @reads global.ui_window_registry
	/// @writes global.ui_window_states, global.ui_window_modal_stack, RoomUI layer visibility/activation
	/// @objects RoomUI layers
	/// @callers scr_hide_window, scr_open_window, tune/settings popup handlers
	function ui_window_set_layer_open(_layer_name, _open) {
		var _id = ui_window_id_for_layer(_layer_name);
		if (_id == "") return false;
		return ui_window_set_open(_id, _open);
	}

	/// @function ui_window_hide_all_except(_id, _preserve_menu_root)
	/// @description Hide registered UI layers except a target window and optionally the main-menu root.
	/// @param {string} _id Window ID to keep open.
	/// @param {bool} _preserve_menu_root Keep main_menu_layer visible.
	/// @returns {bool} True when the registry was available.
	/// @reads global.ui_window_registry
	/// @writes global.ui_window_states, global.ui_window_modal_stack, RoomUI layer visibility/activation
	/// @objects RoomUI layers
	/// @callers scr_open_window
	function ui_window_hide_all_except(_id, _preserve_menu_root = true) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) return false;
		var _keep = string(_id);
		var _ids = variable_struct_get_names(global.ui_window_registry);
		for (var _i = 0; _i < array_length(_ids); _i++) {
			var _other_id = string(_ids[_i]);
			if (_other_id == _keep) continue;
			if (_preserve_menu_root && _other_id == "main_menu_layer") continue;
			ui_window_apply_layer_state(_other_id, false, false);
		}
		return true;
	}

	/// @function ui_window_hide_group(_group)
	/// @description Hide every registered window in a named group.
	/// @param {string} _group Exclusive/coexistence group name.
	/// @returns {bool} True when the registry was available.
	/// @reads global.ui_window_registry
	/// @writes global.ui_window_states, global.ui_window_modal_stack, RoomUI layer visibility/activation
	/// @objects RoomUI layers
	/// @callers navigation and close-group handlers
	function ui_window_hide_group(_group) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) return false;
		var _ids = variable_struct_get_names(global.ui_window_registry);
		for (var _i = 0; _i < array_length(_ids); _i++) {
			var _id = string(_ids[_i]);
			var _def = variable_struct_get(global.ui_window_registry, _id);
			if (string(_def.group) == string(_group)) ui_window_apply_layer_state(_id, false, false);
		}
		return true;
	}

	/// @function ui_window_apply_room_mode(_mode)
	/// @description Apply the registered layer visibility map for main-menu or gameplay room mode.
	/// @param {string} _mode "main" or "play".
	/// @returns {bool} True when a recognized mode was applied.
	/// @reads global.ui_window_registry, global.ui_window_states
	/// @writes global.ui_window_states, global.ui_window_modal_stack, RoomUI layer visibility/activation
	/// @objects RoomUI layers
	/// @callers obj_game_controller Step
	function ui_window_apply_room_mode(_mode) {
		if (!variable_global_exists("ui_window_registry") || !is_struct(global.ui_window_registry)) return false;
		var _mode_key = string(_mode);
		if (_mode_key != "main" && _mode_key != "play") return false;

		var _ids = variable_struct_get_names(global.ui_window_registry);
		for (var _i = 0; _i < array_length(_ids); _i++) {
			var _id = string(_ids[_i]);
			var _def = variable_struct_get(global.ui_window_registry, _id);
			var _modes = variable_struct_get(_def, "room_modes");
			var _visible = is_struct(_modes)
				&& variable_struct_exists(_modes, _mode_key)
				&& bool(variable_struct_get(_modes, _mode_key));
			var _force = (_mode_key == "play" && _id == "gameplay_layer");
			ui_window_apply_layer_state(_id, _visible, _force);
		}

		return true;
	}

	/// @function ui_window_top_modal_layer()
	/// @description Return the layer index of the top visible modal, or -1 when none is open.
	/// @returns {real} Layer index or -1.
	/// @reads global.ui_window_modal_stack, global.ui_window_registry, RoomUI layer visibility
	/// @writes none
	/// @objects RoomUI layers
	/// @callers ui_window_input_allowed
	function ui_window_top_modal_layer() {
		if (!variable_global_exists("ui_window_modal_stack") || !is_array(global.ui_window_modal_stack)) return -1;
		for (var _i = array_length(global.ui_window_modal_stack) - 1; _i >= 0; _i--) {
			var _id = string(global.ui_window_modal_stack[_i]);
			if (!ui_window_is_open(_id)) continue;
			var _def = variable_struct_get(global.ui_window_registry, _id);
			return GetLayerIndexFromName(string(_def.layer_name));
		}
		return -1;
	}

	/// @function ui_window_close_top_modal()
	/// @description Close the highest currently visible registered modal window.
	/// @returns {bool} True when a modal window was closed.
	/// @reads global.ui_window_modal_stack, global.ui_window_registry
	/// @writes global.ui_window_states, global.ui_window_modal_stack, RoomUI layer visibility/activation
	/// @objects RoomUI layers
	/// @callers Escape/modal close handlers (workbench shell)
	function ui_window_close_top_modal() {
		if (!variable_global_exists("ui_window_modal_stack") || !is_array(global.ui_window_modal_stack)) return false;
		for (var _i = array_length(global.ui_window_modal_stack) - 1; _i >= 0; _i--) {
			var _id = string(global.ui_window_modal_stack[_i]);
			if (!ui_window_is_open(_id)) continue;
			return ui_window_set_open(_id, false);
		}
		global.ui_window_modal_stack = [];
		return false;
	}

	/// @function ui_window_input_allowed(_inst)
	/// @description Whether an instance may receive UI actions while a modal window is open.
	/// @param {Id.Instance} _inst UI instance to check.
	/// @returns {bool} True when no modal is open or the instance belongs to the top modal layer.
	/// @reads global.ui_window_modal_stack, global.ui_window_registry, instance UI layer
	/// @writes none
	/// @objects UI instances
	/// @callers scr_handle_button_click, obj_tune_picker Step, obj_field_base Mouse/Step
	function ui_window_input_allowed(_inst) {
		var _modal_layer = ui_window_top_modal_layer();
		if (_modal_layer < 0) return true;
		if (_inst == noone || !instance_exists(_inst) || !variable_instance_exists(_inst, "ui_layer_num")) return false;
		return real(variable_instance_get(_inst, "ui_layer_num")) == _modal_layer;
	}

	
	/// @function scr_hide_window(_target, _inst)
	/// @description Safely hide a UI layer by name, index, or fallback to inst.ui_layer_num. Returns true if hidden.
	/// @param _target Layer name string, layer index number, or undefined
	/// @param _inst Optional context instance with ui_layer_num fallback
	/// @returns true if a layer was successfully hidden
	/// @reads global.ui_window_registry, target/instance layer
	/// @writes global.ui_window_states, global.ui_window_modal_stack, layer visibility/activation
	/// @objects RoomUI layers, optional context instance
	/// @callers scr_settings_OK, scr_tune_OK, scr_button_apply_post_tune_load_ui
	function scr_hide_window(_target, _inst) {
	    var _layer_name = "";
	    if (!is_undefined(_target) && is_string(_target)) {
	        _layer_name = string(_target);
	        if (layer_get_id(_layer_name) == -1) {
	            var _mapped_idx = GetLayerIndexFromName(_layer_name);
	            if (_mapped_idx >= 0) _layer_name = GetLayerNameFromIndex(_mapped_idx);
	        }
	    } else if (!is_undefined(_target) && is_real(_target)) {
	        _layer_name = GetLayerNameFromIndex(floor(real(_target)));
	    } else if (!is_undefined(_inst) && variable_instance_exists(_inst, "ui_layer_num")) {
	        _layer_name = GetLayerNameFromIndex(real(variable_instance_get(_inst, "ui_layer_num")));
	    }

	    if (_layer_name == "" || _layer_name == "unknown layer") return false;
	    if (ui_window_set_layer_open(_layer_name, false)) return true;

	    var _layer_id = layer_get_id(_layer_name);
	    if (_layer_id == -1) return false;
	    layer_set_visible(_layer_id, false);
	    instance_deactivate_layer(_layer_id);
	    return true;
	}
	
	/// @function scr_update_fields(_ui_layer_num)
	/// @description Refresh all field instances in a given UI layer from their target global arrays.
	/// @param _ui_layer_num Layer index to refresh
	/// @reads global.ui_assets[_ui_layer_num]
	/// @objects field instances in the layer (sets field_contents)
	/// @callers scr_open_window, scr_tune_OK, scr_button_apply_post_tune_load_ui
	function scr_update_fields(_ui_layer_num) {
	    var assets = global.ui_assets[_ui_layer_num];
	
	    for (var i = 0; i < array_length(assets); i++) {
	        var entry = assets[i];
	        var inst  = entry[1];
	
	        if (instance_exists(inst) && inst.ui_type == "field") {
	            with (inst) {
	                var target_array;
	
	                if (is_string(field_target)) {
	                    // resolve the global variable by name
	                    target_array = variable_global_get(field_target);
	                } else {
	                    target_array = field_target; // already a reference
	                }
	
	                if (is_array(target_array)) {
	                    var len = array_length(target_array);
	                    if (field_value >= 0 && field_value < len) {
	                        field_contents = target_array[field_value];
	                    }
	                }
	            }
	        }
	    }
	}
	
	/// @function scr_ui_refresh(_layer_num)
	/// @description Re-link any stale instance IDs in the ui_assets array for a given layer.
	/// @reads global.ui_assets[_layer_num]
	/// @writes global.ui_assets[_layer_num] (replaces stale IDs with live obj_UI_parent instances)
	/// @objects obj_UI_parent (iterates to find matching ui_num)
	function scr_ui_refresh(_layer_num) {
	    if (!is_array(global.ui_assets) || !is_array(global.ui_assets[_layer_num])) return;
	
	    for (var i = 0; i < array_length(global.ui_assets[_layer_num]); i++) {
	        var entry = global.ui_assets[_layer_num][i];
	        var num   = entry[0];
	        var oldID = entry[1];
	
	        if (!instance_exists(oldID)) {
	            with (obj_UI_parent) {
	                if (ui_num == num && ui_layer_num == _layer_num) {
	                    global.ui_assets[_layer_num][i][1] = id;
	                }
	            }
	        }
	    }
	}

/// @function cn_panel_init_state()
/// @description Initialise global.current_note_panel to its default empty state.
/// @reads global.timeline_cfg (reads filter_noise_ms)
/// @writes global.current_note_panel
/// @callers cn_panel_try_bind_refs, cn_panel_prepare_tune_plan (lazy init)
function cn_panel_init_state() {
	var panel_min_note_ms = 10;
	if (variable_global_exists("timeline_cfg") && is_struct(global.timeline_cfg) && variable_struct_exists(global.timeline_cfg, "filter_noise_ms")) {
		panel_min_note_ms = max(0, real(global.timeline_cfg.filter_noise_ms));
	}

	global.current_note_panel = {
		bound: false,
		refs: {
			last_tune: noone,
			current_tune: noone,
			next_tune: noone,
			last_player: noone,
			current_player: noone,
			next_player: noone
		},
		min_note_ms: panel_min_note_ms,
		core_min_note_ms: 100,
		filter_marker_symbol: "^",
		current_measure: 0,
		tune_plan_by_measure: {},
		plan_last_beat_by_measure: {},
		tune_played_by_measure: {},
		player_played_by_measure: {},
		render_tokens: {},
		classified_events: [],
		pending_tune_notes: {},
		pending_player_notes: {}
	};
}

/// @function cn_panel_note_key(_channel, _note_midi)
/// @description Build a unique string key for a channel+MIDI note pair.
function cn_panel_note_key(_channel, _note_midi) {
	return string(_channel) + ":" + string(_note_midi);
}

/// @function cn_panel_append_note(_map, _measure, _note, _note_class)
/// @description Append a note token to the given measure in a note-map struct.
/// @param _map The measure→slot struct to modify (e.g. tune_plan_by_measure)
/// @param _measure Integer measure number (ignored if < 1)
/// @param _note Note display string to append
/// @param _note_class CSS-like class tag for rendering (default "normal")
function cn_panel_append_note(_map, _measure, _note, _note_class = "normal") {
	if (_measure < 1) return;
	var key = string(_measure);
	var slot = _map[$ key];
	if (is_undefined(slot)) {
		slot = {
			text: "",
			count: 0,
			tokens: []
		};
	}
	if (!variable_struct_exists(slot, "tokens") || !is_array(slot.tokens)) {
		slot.tokens = [];
	}
	if (slot.count > 0) {
		slot.text += " ";
		array_push(slot.tokens, {
			text: " ",
			class: "space"
		});
	}
	var token_text = string(_note);
	slot.text += token_text;
	array_push(slot.tokens, {
		text: token_text,
		class: string(_note_class)
	});
	slot.count += 1;
	_map[$ key] = slot;
}

/// @function cn_panel_append_separator(_map, _measure)
/// @description Append a "|" beat-separator token to the given measure in a note-map.
function cn_panel_append_separator(_map, _measure) {
	if (_measure < 1) return;
	cn_panel_append_note(_map, _measure, "|", "separator");
}

/// @function cn_panel_append_filtered_marker(_map, _measure)
/// @description Append the noise-filter marker symbol (default "^") to a measure in a note-map.
/// @reads global.current_note_panel (reads filter_marker_symbol)
function cn_panel_append_filtered_marker(_map, _measure) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;
	var marker = string(global.current_note_panel.filter_marker_symbol ?? "^");
	if (string_length(marker) <= 0) marker = "^";
	cn_panel_append_note(_map, _measure, marker, "filtered_noise");
}

/// @function cn_panel_get_tokens(_map, _measure)
/// @description Return the token array for a given measure from a note-map, or [].
function cn_panel_get_tokens(_map, _measure) {
	if (_measure < 1) return [];
	var slot = _map[$ string(_measure)];
	if (is_undefined(slot)) return [];
	var tokens = slot.tokens;
	if (is_undefined(tokens) || !is_array(tokens)) return [];
	return tokens;
}

/// @function cn_panel_tokens_to_text(_tokens)
/// @description Concatenate token text strings into a single display string.
function cn_panel_tokens_to_text(_tokens) {
	var out = "";
	for (var i = 0; i < array_length(_tokens); i++) {
		var tk = _tokens[i];
		out += string(tk.text ?? "");
	}
	return out;
}

/// @function cn_panel_record_event(_source, _measure, _note_midi, _channel, _duration_ms, _note_class, _is_filtered, _time_ms)
/// @description Append a classified event struct to the panel's classified_events log.
/// @writes global.current_note_panel.classified_events
function cn_panel_record_event(_source, _measure, _note_midi, _channel, _duration_ms, _note_class, _is_filtered, _time_ms) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;
	var note_text = midi_to_letter(_note_midi, _channel);
	array_push(global.current_note_panel.classified_events, {
		source: string(_source),
		measure: real(_measure),
		note_midi: real(_note_midi),
		note_text: note_text,
		channel: real(_channel),
		duration_ms: real(_duration_ms),
		note_class: string(_note_class),
		is_filtered: _is_filtered,
		time_ms: real(_time_ms)
	});
}

/// @function cn_panel_get_text(_map, _measure)
/// @description Return the concatenated text string for a measure from a note-map, or "".
function cn_panel_get_text(_map, _measure) {
	if (_measure < 1) return "";
	var slot = _map[$ string(_measure)];
	if (is_undefined(slot)) return "";
	return string(slot.text ?? "");
}

/// @function cn_panel_try_bind_refs()
/// @description Scan global.ui_assets and bind the 6 current-note label instances into global.current_note_panel.refs.
/// @reads global.ui_assets, global.current_note_panel
/// @writes global.current_note_panel.refs, global.current_note_panel.bound
/// @callers cn_panel_render, cn_panel_prepare_tune_plan
function cn_panel_try_bind_refs() {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) {
		cn_panel_init_state();
	}
	if (global.current_note_panel.bound) return;

	if (!variable_global_exists("ui_assets") || !is_array(global.ui_assets)) return;

	var refs = global.current_note_panel.refs;
	for (var layer_idx = 0; layer_idx < array_length(global.ui_assets); layer_idx++) {
		if (!is_array(global.ui_assets[layer_idx])) continue;
		for (var i = 0; i < array_length(global.ui_assets[layer_idx]); i++) {
			var entry = global.ui_assets[layer_idx][i];
			if (!is_array(entry) || array_length(entry) < 2) continue;
			var inst = entry[1];
			if (!instance_exists(inst)) continue;

			var key = "";
			if (variable_instance_exists(inst, "ui_name")) {
				key = string(inst.ui_name);
			}
			if (key == "" || key == "n/a") continue;

			switch (key) {
				case "obj_last_measure_tune_notes": refs.last_tune = inst; break;
				case "obj_current_measure_tune_notes": refs.current_tune = inst; break;
				case "obj_next_measure_tune_notes": refs.next_tune = inst; break;
				case "obj_last_measure_player_notes": refs.last_player = inst; break;
				case "obj_current_measure_player_notes": refs.current_player = inst; break;
				case "obj_next_measure_player_notes": refs.next_player = inst; break;
			}
		}
	}

	global.current_note_panel.refs = refs;
	if (instance_exists(refs.last_tune) && instance_exists(refs.current_tune) && instance_exists(refs.next_tune)
		&& instance_exists(refs.last_player) && instance_exists(refs.current_player)) {
		global.current_note_panel.bound = true;
	}
}

/// @function cn_panel_set_field(_field_id, _text)
/// @description Set field_contents on a UI field instance.
/// @objects _field_id instance (sets field_contents)
function cn_panel_set_field(_field_id, _text) {
	if (!instance_exists(_field_id)) return;
	with (_field_id) {
		field_contents = _text;
	}
}

/// @function cn_panel_get_max_measure()
/// @description Scan all note maps in the panel and return the highest measure number seen.
/// @reads global.current_note_panel (tune_plan_by_measure, tune_played_by_measure, player_played_by_measure)
/// @callers cn_panel_scroll_measure
function cn_panel_get_max_measure() {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return 1;

	var panel = global.current_note_panel;
	var max_measure = 1;
	var maps = [
		panel.tune_plan_by_measure,
		panel.tune_played_by_measure,
		panel.player_played_by_measure
	];

	for (var i = 0; i < array_length(maps); i++) {
		var map = maps[i];
		if (!is_struct(map)) continue;

		var names = variable_struct_get_names(map);
		for (var j = 0; j < array_length(names); j++) {
			var key = names[j];
			var measure = floor(real(key));
			if (measure > max_measure) max_measure = measure;
		}
	}

	return max_measure;
}

/// @function cn_panel_scroll_measure(_delta)
/// @description Advance the displayed measure by delta steps, clamped to the tune's measure range.
/// @param _delta Integer steps to scroll (+1 or -1 typically)
/// @returns New current_measure value
/// @reads global.current_note_panel
/// @writes global.current_note_panel.current_measure
/// @callers scr_current_note_measure_scroll
function cn_panel_scroll_measure(_delta) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return 1;

	var panel = global.current_note_panel;
	var current_measure = max(1, floor(real(panel.current_measure ?? 1)));
	var target_measure = current_measure + floor(real(_delta));
	var max_measure = max(1, cn_panel_get_max_measure());

	target_measure = clamp(target_measure, 1, max_measure);
	panel.current_measure = target_measure;
	global.current_note_panel = panel;
	cn_panel_render();

	return target_measure;
}

/// @function cn_panel_render()
/// @description Read the current measure from global.current_note_panel and push note text to all 6 bound field instances.
/// @reads global.current_note_panel (all note maps)
/// @writes global.current_note_panel.render_tokens
/// @objects label instances referenced via global.current_note_panel.refs (sets field_contents)
/// @callers cn_panel_scroll_measure, cn_panel_on_tune_note_off, cn_panel_on_player_note_off, cn_panel_on_beat_marker, cn_panel_prepare_tune_plan
function cn_panel_render() {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;
	cn_panel_try_bind_refs();
	var panel = global.current_note_panel;
	var m = panel.current_measure;

	var last_tune_tokens = cn_panel_get_tokens(panel.tune_played_by_measure, m - 1);
	var current_tune_tokens = cn_panel_get_tokens(panel.tune_played_by_measure, m);
	var next_tune_tokens = cn_panel_get_tokens(panel.tune_plan_by_measure, m + 1);
	var last_player_tokens = cn_panel_get_tokens(panel.player_played_by_measure, m - 1);
	var current_player_tokens = cn_panel_get_tokens(panel.player_played_by_measure, m);
	var next_player_tokens = cn_panel_get_tokens(panel.player_played_by_measure, m + 1);

	var last_tune_text = cn_panel_tokens_to_text(last_tune_tokens);
	var current_tune_text = cn_panel_tokens_to_text(current_tune_tokens);
	var next_tune_text = cn_panel_tokens_to_text(next_tune_tokens);
	var last_player_text = cn_panel_tokens_to_text(last_player_tokens);
	var current_player_text = cn_panel_tokens_to_text(current_player_tokens);
	var next_player_text = cn_panel_tokens_to_text(next_player_tokens);

	panel.render_tokens[$ "obj_last_measure_tune_notes"] = last_tune_tokens;
	panel.render_tokens[$ "obj_current_measure_tune_notes"] = current_tune_tokens;
	panel.render_tokens[$ "obj_next_measure_tune_notes"] = next_tune_tokens;
	panel.render_tokens[$ "obj_last_measure_player_notes"] = last_player_tokens;
	panel.render_tokens[$ "obj_current_measure_player_notes"] = current_player_tokens;
	panel.render_tokens[$ "obj_next_measure_player_notes"] = next_player_tokens;
	global.current_note_panel = panel;

	cn_panel_set_field(panel.refs.last_tune, last_tune_text);
	cn_panel_set_field(panel.refs.current_tune, current_tune_text);
	cn_panel_set_field(panel.refs.next_tune, next_tune_text);
	cn_panel_set_field(panel.refs.last_player, last_player_text);
	cn_panel_set_field(panel.refs.current_player, current_player_text);
	cn_panel_set_field(panel.refs.next_player, next_player_text);
}

/// @function cn_panel_prepare_tune_plan(_events)
/// @description Parse the tune's playable event array and pre-fill the tune_plan_by_measure map.
/// @param _events Array of tune playable event structs (from global.playback_events)
/// @reads global.METRONOME_CONFIG (channel filter)
/// @writes global.current_note_panel (all sub-maps reset and rebuilt)
/// @callers scr_tune_scripts (on tune load / tune start)
function cn_panel_prepare_tune_plan(_events) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) {
		cn_panel_init_state();
	}
	global.current_note_panel.current_measure = 1;
	global.current_note_panel.tune_plan_by_measure = {};
	global.current_note_panel.plan_last_beat_by_measure = {};
	global.current_note_panel.tune_played_by_measure = {};
	global.current_note_panel.player_played_by_measure = {};
	global.current_note_panel.render_tokens = {};
	global.current_note_panel.classified_events = [];
	global.current_note_panel.pending_tune_notes = {};
	global.current_note_panel.pending_player_notes = {};

	for (var i = 0; i < array_length(_events); i++) {
		var ev = _events[i];
		if (ev.type != "note_on") continue;
		if (!struct_exists(ev, "channel") || ev.channel == global.METRONOME_CONFIG.channel) continue;
		var measure = real(ev.measure ?? 0);
		if (measure < 1) continue;
		var plan_key = string(measure);
		var beat = real(ev.beat ?? 0);
		if (beat > 0) {
			var last_beat = global.current_note_panel.plan_last_beat_by_measure[$ plan_key];
			if (!is_undefined(last_beat) && beat != last_beat) {
				cn_panel_append_separator(global.current_note_panel.tune_plan_by_measure, measure);
			}
			global.current_note_panel.plan_last_beat_by_measure[$ plan_key] = beat;
		}
		var note_text = midi_to_letter(ev.note, ev.channel);
		cn_panel_append_note(global.current_note_panel.tune_plan_by_measure, measure, note_text, "planned");
	}

	cn_panel_try_bind_refs();
	cn_panel_render();
}

/// @function cn_panel_on_tune_note_on(_measure, _note_midi, _channel, _time_ms)
/// @description Record a tune note_on into pending_tune_notes for duration tracking.
/// @reads global.current_note_panel, global.METRONOME_CONFIG
/// @writes global.current_note_panel.current_measure, global.current_note_panel.pending_tune_notes
/// @callers scr_tune_scripts (playback engine note callbacks)
function cn_panel_on_tune_note_on(_measure, _note_midi, _channel, _time_ms) {
	if (_measure < 1) return;
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;
	if (_channel == global.METRONOME_CONFIG.channel) return;

	global.current_note_panel.current_measure = _measure;
	var key = cn_panel_note_key(_channel, _note_midi);
	global.current_note_panel.pending_tune_notes[$ key] = {
		start_ms: real(_time_ms),
		measure: _measure,
		note_midi: _note_midi,
		channel: _channel
	};
	cn_panel_render();
}

/// @function cn_panel_on_tune_note_off(_measure, _note_midi, _channel, _time_ms)
/// @description Resolve a pending tune note, classify as short/core/noise, and append to tune_played_by_measure.
/// @reads global.current_note_panel, global.METRONOME_CONFIG
/// @writes global.current_note_panel.pending_tune_notes, global.current_note_panel.tune_played_by_measure
/// @callers scr_tune_scripts (playback engine note callbacks)
function cn_panel_on_tune_note_off(_measure, _note_midi, _channel, _time_ms) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;
	if (_channel == global.METRONOME_CONFIG.channel) return;

	var key = cn_panel_note_key(_channel, _note_midi);
	var pending = global.current_note_panel.pending_tune_notes[$ key];
	if (is_undefined(pending)) return;

	var duration_ms = real(_time_ms) - real(pending.start_ms);
	global.current_note_panel.pending_tune_notes[$ key] = undefined;
	if (duration_ms < real(global.current_note_panel.min_note_ms)) {
		var filtered_measure = real(pending.measure ?? _measure);
		if (filtered_measure >= 1) {
			cn_panel_append_filtered_marker(global.current_note_panel.tune_played_by_measure, filtered_measure);
			cn_panel_record_event("tune", filtered_measure, _note_midi, _channel, duration_ms, "filtered_noise", true, _time_ms);
			cn_panel_render();
		}
		return;
	}

	var resolved_measure = real(pending.measure ?? _measure);
	if (resolved_measure < 1) return;
	var note_text = midi_to_letter(_note_midi, _channel);
	var tune_class = (duration_ms < real(global.current_note_panel.core_min_note_ms)) ? "short_noncore" : "core_melody";
	cn_panel_append_note(global.current_note_panel.tune_played_by_measure, resolved_measure, note_text, tune_class);
	cn_panel_record_event("tune", resolved_measure, _note_midi, _channel, duration_ms, tune_class, false, _time_ms);
	cn_panel_render();
}

/// @function cn_panel_on_player_note_on(_note_midi, _channel, _time_ms)
/// @description Record a player note_on (channel 0 only) into pending_player_notes.
/// @reads global.current_note_panel
/// @writes global.current_note_panel.pending_player_notes
/// @callers MIDI_process_messages or scr_tune_scripts player note callbacks
function cn_panel_on_player_note_on(_note_midi, _channel, _time_ms) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;
	if (_channel != 0) return;

	var measure = real(global.current_note_panel.current_measure ?? 0);
	if (measure < 1) return;
	var key = cn_panel_note_key(_channel, _note_midi);
	global.current_note_panel.pending_player_notes[$ key] = {
		start_ms: real(_time_ms),
		measure: measure,
		note_midi: _note_midi,
		channel: _channel
	};
	cn_panel_render();
}

/// @function cn_panel_on_player_note_off(_note_midi, _channel, _time_ms)
/// @description Resolve a pending player note and append to player_played_by_measure.
/// @reads global.current_note_panel
/// @writes global.current_note_panel.pending_player_notes, global.current_note_panel.player_played_by_measure
/// @callers MIDI_process_messages or scr_tune_scripts player note callbacks
function cn_panel_on_player_note_off(_note_midi, _channel, _time_ms) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;
	if (_channel != 0) return;

	var key = cn_panel_note_key(_channel, _note_midi);
	var pending = global.current_note_panel.pending_player_notes[$ key];
	if (is_undefined(pending)) return;

	var duration_ms = real(_time_ms) - real(pending.start_ms);
	global.current_note_panel.pending_player_notes[$ key] = undefined;
	if (duration_ms < real(global.current_note_panel.min_note_ms)) {
		var filtered_measure = real(pending.measure ?? 0);
		if (filtered_measure >= 1) {
			cn_panel_append_filtered_marker(global.current_note_panel.player_played_by_measure, filtered_measure);
			cn_panel_record_event("player", filtered_measure, _note_midi, _channel, duration_ms, "filtered_noise", true, _time_ms);
			cn_panel_render();
		}
		return;
	}

	var measure = real(pending.measure ?? 0);
	if (measure < 1) return;

	var note_text = midi_to_letter(_note_midi, _channel);
	var player_class = "core_melody";
	cn_panel_append_note(global.current_note_panel.player_played_by_measure, measure, note_text, player_class);
	cn_panel_record_event("player", measure, _note_midi, _channel, duration_ms, player_class, false, _time_ms);
	cn_panel_render();
}

/// @function cn_panel_on_beat_marker(_measure, _beat, _is_countin)
/// @description On each beat marker event, advance current_measure and append beat separators to both note maps.
/// @reads global.current_note_panel
/// @writes global.current_note_panel.current_measure, global.current_note_panel.tune_played_by_measure, global.current_note_panel.player_played_by_measure
/// @callers scr_tune_scripts (playback engine beat marker callbacks)
function cn_panel_on_beat_marker(_measure, _beat, _is_countin) {
	if (!variable_global_exists("current_note_panel") || !is_struct(global.current_note_panel)) return;

	var measure = real(_measure);
	if (measure < 1) {
		measure = max(1, real(global.current_note_panel.current_measure ?? 1));
	}
	if (measure < 1) measure = 1;

	global.current_note_panel.current_measure = measure;
	cn_panel_append_separator(global.current_note_panel.tune_played_by_measure, measure);
	cn_panel_append_separator(global.current_note_panel.player_played_by_measure, measure);
	cn_panel_render();
}