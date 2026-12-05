// scr_tune_library — Tune library loader & picker helper
// Purpose: Scans workspace and built-in tune manifests and populates UI rows for the tune picker.
// Key functions: scr_load_tune_library, scr_tune_picker_populate, scr_tune_picker_rebuild_view_model
// Related objects: obj_tune_picker, obj_tune_row, obj_ui_controller

// Script assets have changed for v2.3.0 see
// https://help.yoyogames.com/hc/en-us/articles/360005277377 for more information
function scr_tune_library_normalize_root(_root)
{
    var root = string(_root ?? "");
    root = string_trim(root);
    root = string_replace_all(root, "\\", "/");
    if (string_length(root) <= 0) return "";
    if (string_copy(root, string_length(root), 1) != "/") {
        root += "/";
    }
    return root;
}

/// @function scr_tune_library_get_parent_dir(_path)
/// @description Return the parent directory for a path, normalized to '/'.
/// @param {string} _path File or folder path.
/// @returns {string} Parent directory ending with '/', or "" when unavailable.
function scr_tune_library_get_parent_dir(_path)
{
    var path = string(_path ?? "");
    path = string_replace_all(path, "\\", "/");
    if (string_length(path) <= 0) return "";

    var last = 0;
    for (var i = 1; i <= string_length(path); i++) {
        if (string_copy(path, i, 1) == "/") last = i;
    }

    if (last <= 0) return "";
    return string_copy(path, 1, last);
}

/// @function scr_load_tune_library()
/// @description Scan workspace and built-in manifests, merge history, and record index persistence status.
/// @returns {struct} Library struct with tunes and index_persisted.
/// @reads   workspace and built-in manifests, global.current_player_id (via history merge)
/// @writes  writable library index (caller stores result into global.tune_library)
/// @objects none
/// @callers obj_game_controller Create_0 (via scr_build_tune_library), scr_button_scripts
function scr_load_tune_library()
{
    var workspace = scr_build_tune_library(scr_path("tunes"), "workspace");
    var builtin = scr_build_tune_library(scr_path("tunes_builtin"), "builtin");
    var tunes = workspace[$ "tunes"];
    var builtin_tunes = builtin[$ "tunes"];
    for (var index = 0; index < array_length(builtin_tunes); index++) {
        array_push(tunes, builtin_tunes[index]);
    }
    var library = scr_tune_library_merge_history({ tunes: tunes });
    scr_tune_library_sort_entries(library);
    library[$ "index_persisted"] = scr_tune_library_persist(library);
    return library;
}

/// @function scr_tune_library_sort_entries(_library)
/// @description Sort merged tune-library entries by stable tune ID for deterministic rebuilds.
/// @param {struct} _library Library struct with a tunes array.
/// @returns {struct} The same library struct, with entries sorted in place.
function scr_tune_library_sort_entries(_library)
{
    var tunes = scr_tune_library_get_tunes(_library);
    if (!is_array(tunes)) return _library;

    for (var i = 1; i < array_length(tunes); i++) {
        var key = tunes[i];
        var key_id = string_lower(string(scr_tune_struct_get(key, "tune_uid", "")));
        var j = i - 1;
        while (j >= 0) {
            var previous_id = string_lower(string(scr_tune_struct_get(tunes[j], "tune_uid", "")));
            if (previous_id <= key_id) break;
            tunes[j + 1] = tunes[j];
            j -= 1;
        }
        tunes[j + 1] = key;
    }

    return _library;
}

/// @function scr_tune_library_persist(_library)
/// @description Persist the rebuilt tune library index in the writable runtime library folder.
/// @param {struct} _library Completed library struct after history merge.
/// @returns {bool} True when the index was replaced successfully.
/// @writes scr_path("library")/tune_library.json
function scr_tune_library_persist(_library)
{
    if (!is_struct(_library)) return false;

    var library_dir = scr_path_ensure_dir("library");
    if (library_dir == "") {
        show_debug_message("[TUNE-LIBRARY] Cannot persist index: library directory unavailable.");
        return false;
    }

    var target_path = library_dir + "tune_library.json";
    var temp_path = target_path + ".tmp";
    var file_handle = file_text_open_write(temp_path);
    if (file_handle < 0) {
        show_debug_message("[TUNE-LIBRARY] Cannot open index temp file: " + temp_path);
        return false;
    }

    file_text_write_string(file_handle, json_stringify(_library));
    file_text_close(file_handle);

    if (file_exists(target_path) && !file_delete(target_path)) {
        file_delete(temp_path);
        show_debug_message("[TUNE-LIBRARY] Cannot replace existing index: " + target_path);
        return false;
    }

    if (!file_rename(temp_path, target_path)) {
        file_delete(temp_path);
        show_debug_message("[TUNE-LIBRARY] Cannot publish index: " + target_path);
        return false;
    }

    return true;
}

/// @function scr_tune_picker_get_tune_id(_entry)
/// @description Derive a stable lowercase string ID for a tune entry, preferring canonical tune_uid.
/// @param {struct} _entry  Tune library entry struct
/// @returns {string}  Stable tune ID, or "" if entry is invalid
function scr_tune_picker_get_tune_id(_entry)
{
    if (!is_struct(_entry)) return "";

    if (variable_struct_exists(_entry, "tune_uid")) {
        var explicit_id = string_lower(string_trim(string(variable_struct_get(_entry, "tune_uid"))));
        if (string_length(explicit_id) > 0) return explicit_id;
    }

    if (variable_struct_exists(_entry, "filename")) {
        var filename_id = string_lower(string_trim(string(variable_struct_get(_entry, "filename"))));
        if (is_undefined(event_history_make_tune_history_id) == false) {
            var normalized_id = event_history_make_tune_history_id(variable_struct_get(_entry, "filename"));
            if (string_length(normalized_id) > 0) return normalized_id;
        }
        if (string_length(filename_id) > 0) return filename_id;
    }

    if (variable_struct_exists(_entry, "title")) {
        var title_id = string_lower(string_trim(string(variable_struct_get(_entry, "title"))));
        if (string_length(title_id) > 0) return "title:" + title_id;
    }

    return "";
}

/// @function scr_tune_picker_voice_to_part_channel(_voice)
/// @description Convert a voice name string to its MIDI channel number. "pipes_melody"=2, "pipes_harmony1"=3, "pipes_harmony2"=4, "pipes_harmony3"=5.
/// @param {string} _voice  Voice name (e.g. "pipes_melody", "pipes_harmony1")
/// @returns {real}  MIDI channel number, or -1 if unrecognized
function scr_tune_picker_voice_to_part_channel(_voice)
{
    var _entry = voice_registry_entry_for_voice(_voice);
    return is_undefined(_entry) ? -1 : _entry.channel;
}

/// @function scr_tune_picker_collect_player_part_channels(_data)
/// @description Scan tune event data to collect distinct player MIDI channels (2-5). Used when building the tune library to generate player_part_channels metadata.
/// @param {array|struct} _data  Raw events array or struct with .events array
/// @returns {array}  Sorted array of channel numbers (e.g. [2, 3]); [2] as default if none found
function scr_tune_picker_collect_player_part_channels(_data)
{
    var channels = [];
    var seen = {};
    var events = [];

    if (is_array(_data)) {
        events = _data;
    }
    else if (is_struct(_data)
        && variable_struct_exists(_data, "events")
        && is_array(variable_struct_get(_data, "events"))) {
        events = variable_struct_get(_data, "events");
    }

    var event_count = array_length(events);
    for (var i = 0; i < event_count; i++) {
        var ev = events[i];
        if (!is_struct(ev)) continue;

        var part_channel = -1;
        if (variable_struct_exists(ev, "voice")) {
            part_channel = scr_tune_picker_voice_to_part_channel(variable_struct_get(ev, "voice"));
        }

        if (part_channel < 2 || part_channel > 5) {
            if (variable_struct_exists(ev, "channel")) {
                var ev_channel = floor(real(variable_struct_get(ev, "channel")));
                if (ev_channel >= 2 && ev_channel <= 5) {
                    part_channel = ev_channel;
                }
            }
        }

        if (part_channel < 2 || part_channel > 5) continue;

        var key = string(part_channel);
        if (!is_undefined(seen[$ key])) continue;
        seen[$ key] = true;
        array_push(channels, part_channel);
    }

    if (array_length(channels) <= 0) {
        channels = [2];
    }

    array_sort(channels, function(a, b) {
        return real(a) - real(b);
    });

    return channels;
}

/// @function scr_tune_picker_get_entry_part_channels(_entry)
/// @description Get the player MIDI channels available for a tune entry. Reads player_part_channels if present, falls back to player_part_count.
/// @param {struct} _entry  Tune library entry struct
/// @returns {array}  Array of channel numbers; [2] as default
function scr_tune_picker_get_entry_part_channels(_entry)
{
    if (is_struct(_entry) && variable_struct_exists(_entry, "player_part_channels")) {
        var part_channels = variable_struct_get(_entry, "player_part_channels");
        if (is_array(part_channels) && array_length(part_channels) > 0) {
            return part_channels;
        }
    }

    if (is_struct(_entry) && variable_struct_exists(_entry, "player_part_count")) {
        var part_count = max(1, floor(real(variable_struct_get(_entry, "player_part_count"))));
        var fallback_channels = [];
        for (var i = 0; i < part_count && i < 4; i++) {
            array_push(fallback_channels, 2 + i);
        }
        if (array_length(fallback_channels) > 0) return fallback_channels;
    }

    return [2];
}

/// @function scr_tune_picker_get_entry_part_count(_entry)
/// @description Count available player parts for a tune entry.
/// @param {struct} _entry  Tune library entry struct
/// @returns {real}  Number of available parts (at least 1)
function scr_tune_picker_get_entry_part_count(_entry)
{
    return array_length(scr_tune_picker_get_entry_part_channels(_entry));
}

/// @function scr_tune_picker_get_selected_part_channel()
/// @description Get the currently selected player MIDI channel from the picker instance, or global.selected_player_tune_channel as fallback.
/// @returns {real}  Selected channel number, or -1 if none
/// @reads   global.selected_player_tune_channel
/// @writes  none
/// @objects obj_tune_picker (read)
/// @callers scr_tune_picker_get_selected_entry, scr_button_scripts
function scr_tune_picker_get_selected_part_channel()
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) {
        if (variable_global_exists("selected_player_tune_channel")) {
            return floor(real(global.selected_player_tune_channel));
        }
        return -1;
    }

    return floor(real(scr_tune_picker_get_instance_var(picker, "selected_part_channel", -1)));
}

/// @function scr_tune_picker_find_part_index(_entry, _channel)
/// @description Find the 0-based index of a channel in the entry's part_channels list.
/// @param {struct} _entry  Tune library entry struct
/// @param {real} _channel  MIDI channel number to find
/// @returns {real}  Index in part_channels array, or -1 if not found
function scr_tune_picker_find_part_index(_entry, _channel)
{
    var part_channels = scr_tune_picker_get_entry_part_channels(_entry);
    var target_channel = floor(real(_channel));

    for (var i = 0; i < array_length(part_channels); i++) {
        if (floor(real(part_channels[i])) == target_channel) return i;
    }

    return -1;
}

/// @function scr_tune_picker_get_part_label(_entry, _channel)
/// @description Get a short display label (e.g. "P1") for a given channel within a tune entry.
/// @param {struct} _entry  Tune library entry struct
/// @param {real} _channel  MIDI channel number
/// @returns {string}  Label string or "" if not found
function scr_tune_picker_get_part_label(_entry, _channel)
{
    var part_index = scr_tune_picker_find_part_index(_entry, _channel);
    if (part_index < 0) return "";
    return "P" + string(part_index + 1);
}

/// @function scr_tune_picker_set_selected_part_channel(_entry, _channel)
/// @description Set a validated player part and stop any preview when the part changes.
/// @param {struct} _entry  Tune library entry struct
/// @param {real} _channel  Desired MIDI channel (-1 = use first available)
/// @returns {bool}  true on success, false if picker not found
/// @reads   picker selected_part_channel and audio_preview
/// @writes  global.selected_player_tune_channel, picker audio_preview/audio_preview_message
/// @objects obj_tune_picker (write)
/// @callers scr_tune_picker_set_selected_by_index, scr_tune_picker_clear_selection
function scr_tune_picker_set_selected_part_channel(_entry, _channel = -1)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var part_channels = scr_tune_picker_get_entry_part_channels(_entry);
    if (!is_array(part_channels) || array_length(part_channels) <= 0) {
        part_channels = [2];
    }

    var part_channel = floor(real(_channel));
    if (scr_tune_picker_find_part_index(_entry, part_channel) < 0) {
        part_channel = floor(real(part_channels[0]));
    }

    if (picker.selected_part_channel != part_channel) scr_tune_workbench_preview_stop(picker);
    scr_tune_picker_set_instance_var(picker, "selected_part_channel", part_channel);
    global.selected_player_tune_channel = part_channel;

    // Keep the active score image window aligned with the selected part whenever a loaded tune is available.
    if (variable_global_exists("tune") && instance_exists(global.tune)) {
        var _tune_data = variable_instance_get(global.tune, "tune_data");
        if (is_struct(_tune_data) && string(_tune_data[$ "filename"] ?? "") != "") {
            scr_score_sprites_reload_current_tune();
        }
    }
    return true;
}

/// @function scr_tune_library_find_history_index(_history_index, _tune_id)
/// @description Search a history index struct for a given tune ID. Matches by id field then filename.
/// @param {struct} _history_index  History index struct with .tunes array (from event_history_load_tune_history_index)
/// @param {string} _tune_id  Lowercase tune ID to find
/// @returns {real}  Index in history_index.tunes, or -1 if not found
function scr_tune_library_find_history_index(_history_index, _tune_id)
{
    if (!is_struct(_history_index)
        || !variable_struct_exists(_history_index, "tunes")
        || !is_array(_history_index.tunes)) {
        return -1;
    }

    var target_id = string_lower(string_trim(string(_tune_id ?? "")));
    if (string_length(target_id) <= 0) return -1;

    for (var i = 0; i < array_length(_history_index.tunes); i++) {
        var entry = _history_index.tunes[i];
        if (!is_struct(entry)) continue;

        var entry_id = string_lower(string_trim(string(entry.tune_uid ?? "")));
        if (string_length(entry_id) > 0 && entry_id == target_id) {
            return i;
        }

        // History files created before the canonical index may still use id.
        entry_id = string_lower(string_trim(string(entry.id ?? "")));
        if (string_length(entry_id) > 0 && entry_id == target_id) {
            return i;
        }

        var filename_id = string_lower(string_trim(string(entry.filename ?? "")));
        if (string_length(filename_id) > 0 && filename_id == target_id) {
            return i;
        }
    }

    return -1;
}

/// @function scr_tune_library_apply_history_entry(_entry, _history_entry)
/// @description Copy play stats from a history entry into a tune library entry (plays_count, last_played, score, etc.).
/// @param {struct} _entry  Tune library entry struct to update (mutated in place)
/// @param {struct} _history_entry  History entry struct with stat fields
/// @returns {struct}  Updated _entry
function scr_tune_library_apply_history_entry(_entry, _history_entry)
{
    if (!is_struct(_entry) || !is_struct(_history_entry)) return _entry;

    if (variable_struct_exists(_history_entry, "plays_count")) {
        var plays_count = floor(max(0, real(variable_struct_get(_history_entry, "plays_count"))));
        variable_struct_set(_entry, "plays_count", plays_count);
        variable_struct_set(_entry, "times_played", plays_count);
    }

    if (variable_struct_exists(_history_entry, "last_played_utc")) {
        var last_played_utc = string(variable_struct_get(_history_entry, "last_played_utc"));
        variable_struct_set(_entry, "last_played_utc", last_played_utc);
        variable_struct_set(_entry, "last_played", last_played_utc);
    }

    if (variable_struct_exists(_history_entry, "last_play_date")) {
        variable_struct_set(_entry, "last_play_date", string(variable_struct_get(_history_entry, "last_play_date")));
    }

    if (variable_struct_exists(_history_entry, "last_score")) {
        var last_score = string(variable_struct_get(_history_entry, "last_score"));
        variable_struct_set(_entry, "last_score", last_score);
        variable_struct_set(_entry, "score", last_score);
    }

    if (variable_struct_exists(_history_entry, "best_score")) {
        variable_struct_set(_entry, "best_score", string(variable_struct_get(_history_entry, "best_score")));
    }

    if (variable_struct_exists(_history_entry, "last_bpm")) {
        variable_struct_set(_entry, "last_bpm", variable_struct_get(_history_entry, "last_bpm"));
    }

    if (variable_struct_exists(_history_entry, "last_swing")) {
        variable_struct_set(_entry, "last_swing", string(variable_struct_get(_history_entry, "last_swing")));
    }

    return _entry;
}

/// @function scr_tune_library_merge_history(_library)
/// @description Merge play history stats into all tune entries in the library. Reads per-player context if available.
/// @param {struct} _library  Library struct with .tunes array (mutated in place)
/// @returns {struct}  Updated library struct
/// @reads   global.current_player_id
/// @writes  none (mutates passed-in library struct)
/// @objects none
/// @callers scr_load_tune_library
function scr_tune_library_merge_history(_library)
{
    var library_tunes = scr_tune_library_get_tunes(_library);
    if (!is_array(library_tunes)) {
        return _library;
    }

    var history_index = undefined;
    if (is_undefined(event_history_load_tune_history_index) == false) {
        history_index = event_history_load_tune_history_index();
    }

    var history_tunes = scr_tune_library_get_tunes(history_index);

    var current_player_id = variable_global_exists("current_player_id")
        ? string_lower(string_trim(string(global.current_player_id)))
        : "default";
    if (current_player_id == "") current_player_id = "default";

    for (var i = 0; i < array_length(library_tunes); i++) {
        var entry = library_tunes[i];
        if (!is_struct(entry)) continue;

        var entry_id = scr_tune_picker_get_tune_id(entry);
        variable_struct_set(entry, "id", entry_id);

        var history_idx = scr_tune_library_find_history_index(history_index, entry_id);
        if (is_array(history_tunes) && history_idx >= 0 && history_idx < array_length(history_tunes)) {
            entry = scr_tune_library_apply_history_entry(entry, history_tunes[history_idx]);

            // Override with per-player context stats
            var h_entry = history_tunes[history_idx];
            if (variable_struct_exists(h_entry, "contexts") && is_array(variable_struct_get(h_entry, "contexts"))) {
                var contexts = variable_struct_get(h_entry, "contexts");
                var player_best_real = undefined;
                var player_last_score = "";
                var player_last_played = "";
                var player_plays = 0;
                for (var ci = 0; ci < array_length(contexts); ci++) {
                    var ctx = contexts[ci];
                    if (!is_struct(ctx)) continue;
                    var ctx_pid = string_lower(string_trim(string(event_history_struct_get(ctx, "player_id", ""))));
                    if (ctx_pid != current_player_id) continue;
                    player_plays += max(0, floor(real(event_history_struct_get(ctx, "plays_count", 0))));
                    var ctx_last = string(event_history_struct_get(ctx, "last_played_utc", ""));
                    if (ctx_last > player_last_played) {
                        player_last_played = ctx_last;
                        player_last_score = string(event_history_struct_get(ctx, "last_score", ""));
                    }
                    var ctx_best_real = event_history_try_score_real(event_history_struct_get(ctx, "best_score", ""));
                    if (!is_undefined(ctx_best_real) && (is_undefined(player_best_real) || ctx_best_real > player_best_real)) {
                        player_best_real = ctx_best_real;
                    }
                }
                if (player_plays > 0) {
                    variable_struct_set(entry, "plays_count", player_plays);
                    variable_struct_set(entry, "times_played", player_plays);
                } else {
                    variable_struct_set(entry, "plays_count", 0);
                    variable_struct_set(entry, "times_played", 0);
                    variable_struct_set(entry, "last_score", "");
                    variable_struct_set(entry, "score", "");
                    variable_struct_set(entry, "best_score", "");
                }
                if (player_last_score != "") {
                    variable_struct_set(entry, "last_score", player_last_score);
                    variable_struct_set(entry, "score", player_last_score);
                }
                if (!is_undefined(player_best_real)) {
                    variable_struct_set(entry, "best_score", string_format(player_best_real, 0, 2));
                }
            }
        }

        library_tunes[i] = entry;
    }

    variable_struct_set(_library, "tunes", library_tunes);

    return _library;
}

/// @function scr_tune_picker_find_index_by_id(_library, _tune_id)
/// @description Search a library struct for a tune entry matching the given ID.
/// @param {struct} _library  Library struct with .tunes array
/// @param {string} _tune_id  Lowercase tune ID to find
/// @returns {real}  Index in tunes array, or -1 if not found
function scr_tune_picker_find_index_by_id(_library, _tune_id)
{
    var tunes = scr_tune_library_get_tunes(_library);
    if (!is_array(tunes)) {
        return -1;
    }

    var target_id = string_lower(string_trim(string(_tune_id ?? "")));
    if (string_length(target_id) <= 0) return -1;

    for (var i = 0; i < array_length(tunes); i++) {
        if (scr_tune_picker_get_tune_id(tunes[i]) == target_id) {
            return i;
        }
    }

    return -1;
}

/// @function scr_tune_library_get_tunes(_library)
/// @description Safe accessor for the tunes array within a library struct.
/// @param {struct} _library  Library struct
/// @returns {array|undefined}  Tunes array or undefined if missing/invalid
function scr_tune_library_get_tunes(_library)
{
    if (!is_struct(_library)) return undefined;
    if (!variable_struct_exists(_library, "tunes")) return undefined;

    var tunes = variable_struct_get(_library, "tunes");
    if (!is_array(tunes)) return undefined;

    return tunes;
}

/// @function scr_tune_struct_get(_struct, _key, _default)
/// @description Safe struct field accessor with a default fallback.
/// @param {struct} _struct  Any struct
/// @param {string} _key  Field name
/// @param _default  Value returned if field is missing
/// @returns  Field value or _default
function scr_tune_struct_get(_struct, _key, _default = undefined)
{
    if (!is_struct(_struct)) return _default;
    if (!variable_struct_exists(_struct, _key)) return _default;
    return variable_struct_get(_struct, _key);
}

/// @function scr_tune_picker_get_instance_var(_picker, _name, _default)
/// @description Safe instance variable getter for the picker instance. Returns _default if instance is noone or variable doesn't exist.
/// @param _picker  obj_tune_picker instance id or noone
/// @param {string} _name  Variable name
/// @param _default  Fallback value
/// @returns  Variable value or _default
function scr_tune_picker_get_instance_var(_picker, _name, _default = undefined)
{
    if (_picker == noone) return _default;
    if (!variable_instance_exists(_picker, _name)) return _default;
    return variable_instance_get(_picker, _name);
}

/// @function scr_tune_picker_set_instance_var(_picker, _name, _value)
/// @description Safe instance variable setter for the picker instance.
/// @param _picker  obj_tune_picker instance id or noone
/// @param {string} _name  Variable name
/// @param _value  Value to set
/// @returns {bool}  true on success, false if picker is noone
function scr_tune_picker_set_instance_var(_picker, _name, _value)
{
    if (_picker == noone) return false;
    variable_instance_set(_picker, _name, _value);
    return true;
}

/// @function scr_tune_instance_get(_inst, _name, _default)
/// @description Safe instance variable getter for any instance. Returns _default if instance doesn't exist or variable is missing.
/// @param _inst  Any instance id
/// @param {string} _name  Variable name
/// @param _default  Fallback value
/// @returns  Variable value or _default
function scr_tune_instance_get(_inst, _name, _default = undefined)
{
    if (_inst == noone || !instance_exists(_inst)) return _default;
    if (!variable_instance_exists(_inst, _name)) return _default;
    return variable_instance_get(_inst, _name);
}

/// @function scr_tune_instance_set(_inst, _name, _value)
/// @description Safe instance variable setter for any instance.
/// @param _inst  Any instance id
/// @param {string} _name  Variable name
/// @param _value  Value to set
/// @returns {bool}  true on success, false if instance doesn't exist
function scr_tune_instance_set(_inst, _name, _value)
{
    if (_inst == noone || !instance_exists(_inst)) return false;
    variable_instance_set(_inst, _name, _value);
    return true;
}

/// @function scr_tune_picker_find_instance_by_ui_name(_obj, _ui_name)
/// @description Find the first instance of _obj whose ui_name property matches _ui_name.
/// @param _obj  Object asset to search
/// @param {string} _ui_name  Target ui_name string
/// @returns  Matching instance id, or noone if not found
/// @reads   none
/// @writes  none
/// @objects _obj (read all instances)
/// @callers scr_tune_picker_sync_selected_entry_ui, scr_tune_picker_get_explicit_canvas_anchor
function scr_tune_picker_find_instance_by_ui_name(_obj, _ui_name)
{
    var count = instance_number(_obj);
    for (var i = 0; i < count; i++) {
        var inst = instance_find(_obj, i);
        if (inst == noone) continue;
        var inst_ui_name = string(scr_tune_instance_get(inst, "ui_name", ""));
        if (inst_ui_name == _ui_name) return inst;
    }
    return noone;
}

/// @function scr_tune_picker_get_library(_picker)
/// @description Get the library struct from a picker instance, validated.
/// @param _picker  obj_tune_picker instance id
/// @returns {struct|undefined}  Library struct or undefined if picker/library invalid
function scr_tune_picker_get_library(_picker)
{
    var library = scr_tune_picker_get_instance_var(_picker, "library", undefined);
    if (!is_struct(library)) return undefined;
    if (!is_array(scr_tune_library_get_tunes(library))) return undefined;
    return library;
}

/// @function scr_tune_picker_clear_selection()
/// @description Stop preview and clear the current tune/part selection on the picker and related globals.
/// @returns {bool}  false if picker not found (still clears globals)
/// @reads   picker audio_preview
/// @writes  global.tune_selection, global.selected_player_tune_channel, picker preview state
/// @objects obj_tune_picker (write)
/// @callers scr_tune_picker_set_selected_by_index, scr_tune_picker_activate_index
function scr_tune_picker_clear_selection()
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) {
        if (variable_global_exists("tune_selection")) global.tune_selection = -1;
        global.selected_player_tune_channel = -1;
        return false;
    }

    scr_tune_workbench_preview_stop(picker);
    scr_tune_picker_set_instance_var(picker, "selected_index", -1);
    scr_tune_picker_set_instance_var(picker, "selected_tune_id", "");
    scr_tune_picker_set_instance_var(picker, "selected_tune_filename", "");
    scr_tune_picker_set_instance_var(picker, "selected_part_channel", -1);
    if (variable_global_exists("tune_selection")) global.tune_selection = -1;
    global.selected_player_tune_channel = -1;
    return true;
}

/// @function scr_tune_picker_set_selected_by_index(_index, _part_channel)
/// @description Select a library tune by index, stopping preview before changing the selected source.
/// @param {real} _index  Zero-based index in the tunes array
/// @param {real} _part_channel  Preferred part channel; -1 = use first available
/// @returns {bool}  true on success, false if picker/index invalid
/// @reads   picker selection and audio_preview
/// @writes  global.tune_selection, global.selected_player_tune_channel, picker preview state
/// @objects obj_tune_picker (write)
/// @callers scr_tune_picker_select_index, scr_tune_picker_activate_index, scr_tune_picker_set_selected_by_id
function scr_tune_picker_set_selected_by_index(_index, _part_channel = -1)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var library = scr_tune_picker_get_library(picker);
    var tunes = scr_tune_library_get_tunes(library);
    if (!is_array(tunes)) {
        return scr_tune_picker_clear_selection();
    }

    var idx = floor(real(_index));
    if (idx < 0 || idx >= array_length(tunes)) {
        return scr_tune_picker_clear_selection();
    }

    var entry = tunes[idx];

    if (picker.selected_index != idx) scr_tune_workbench_preview_stop(picker);
    scr_tune_picker_set_instance_var(picker, "selected_index", idx);
    scr_tune_picker_set_instance_var(picker, "selected_tune_id", scr_tune_picker_get_tune_id(entry));
    scr_tune_picker_set_instance_var(picker, "selected_tune_filename", variable_struct_exists(entry, "filename")
        ? string(variable_struct_get(entry, "filename"))
        : "");
    scr_tune_picker_set_selected_part_channel(entry, _part_channel);

    if (variable_global_exists("tune_selection")) global.tune_selection = idx;
    return true;
}

/// @function scr_tune_picker_set_selected_by_id(_tune_id)
/// @description Select a tune by its string ID. Finds the index then delegates to scr_tune_picker_set_selected_by_index.
/// @param {string} _tune_id  Lowercase tune ID string
/// @returns {bool}  true on success, false if not found or picker missing
/// @reads   none
/// @writes  global.tune_selection, global.selected_player_tune_channel
/// @objects obj_tune_picker (write)
/// @callers scr_button_scripts (restore selection after library reload)
function scr_tune_picker_set_selected_by_id(_tune_id)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var idx = scr_tune_picker_find_index_by_id(scr_tune_picker_get_library(picker), _tune_id);
    if (idx < 0) return scr_tune_picker_clear_selection();

    return scr_tune_picker_set_selected_by_index(idx);
}

/// @function scr_tune_picker_get_selected_entry()
/// @description Get the currently selected tune entry struct. Prefers ID-based lookup so selection survives reordering.
/// @returns {struct|undefined}  Selected tune entry struct, or undefined if no valid selection
/// @reads   none
/// @writes  none (may update selected_index on picker to resync with id)
/// @objects obj_tune_picker (read+write)
/// @callers scr_button_scripts scr_tune_OK, scr_tune_picker_sync_selected_entry_ui
function scr_tune_picker_get_selected_entry()
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return undefined;

    var library = scr_tune_picker_get_library(picker);
    var tunes = scr_tune_library_get_tunes(library);
    if (!is_array(tunes)) {
        return undefined;
    }

    // Prefer ID-based selection so selection survives reordering/filtering.
    var selected_id = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "selected_tune_id", ""))));
    if (string_length(selected_id) > 0) {
        var idx_by_id = scr_tune_picker_find_index_by_id(library, selected_id);
        if (idx_by_id >= 0 && idx_by_id < array_length(tunes)) {
            scr_tune_picker_set_instance_var(picker, "selected_index", idx_by_id);
            return tunes[idx_by_id];
        }
    }

    var idx = floor(real(scr_tune_picker_get_instance_var(picker, "selected_index", -1)));
    if (idx < 0 || idx >= array_length(tunes)) return undefined;

    var entry = tunes[idx];
    scr_tune_picker_set_instance_var(picker, "selected_tune_id", scr_tune_picker_get_tune_id(entry));
    scr_tune_picker_set_instance_var(picker, "selected_tune_filename", variable_struct_exists(entry, "filename")
        ? string(variable_struct_get(entry, "filename"))
        : "");

    var selected_part_channel = scr_tune_picker_get_selected_part_channel();
    if (scr_tune_picker_find_part_index(entry, selected_part_channel) < 0) {
        scr_tune_picker_set_selected_part_channel(entry, selected_part_channel);
    }
    return entry;
}

/// @function scr_tune_picker_get_tune_title(_entry)
/// @description Extract display title from a tune library entry; falls back to filename.
/// @param {struct} _entry  Tune library entry struct
/// @returns {string}  Title string or ""
function scr_tune_picker_get_tune_title(_entry)
{
    if (!is_struct(_entry)) return "";

    if (variable_struct_exists(_entry, "title")) {
        var title = string_trim(string(variable_struct_get(_entry, "title")));
        if (string_length(title) > 0) return title;
    }

    if (variable_struct_exists(_entry, "filename")) {
        return string(variable_struct_get(_entry, "filename"));
    }

    return "";
}

/// @function scr_tune_picker_get_tune_rhythm_key(_entry)
/// @description Get the lowercase rhythm key for a tune entry (e.g. "reel", "jig").
/// @param {struct} _entry  Tune library entry struct
/// @returns {string}  Lowercase rhythm key, or "unknown" if missing
function scr_tune_picker_get_tune_rhythm_key(_entry)
{
    if (!is_struct(_entry)) return "unknown";

    var rhythm = "";
    if (variable_struct_exists(_entry, "rhythm_type")) {
        rhythm = string(variable_struct_get(_entry, "rhythm_type"));
    } else if (variable_struct_exists(_entry, "rhythm")) {
        rhythm = string(variable_struct_get(_entry, "rhythm"));
    }

    rhythm = string_lower(string_trim(rhythm));
    if (string_length(rhythm) <= 0) return "unknown";

    return rhythm;
}

/// @function scr_tune_picker_get_tune_category(_entry)
/// @description Return the normalized tune category, derived from ABC G: metadata.
/// @param {struct} _entry Tune library entry.
/// @returns {string} Lowercase category, or "unknown" when unavailable.
function scr_tune_picker_get_tune_category(_entry)
{
    if (!is_struct(_entry)) return "unknown";
    var _category = string_lower(string_trim(string(scr_tune_struct_get(_entry, "category", ""))));
    return (_category == "") ? "unknown" : _category;
}

/// @function scr_tune_library_score_image_status(_tune_dir)
/// @description Inspect score manifests and listed image files without loading gameplay sprites.
/// @param {string} _tune_dir Tune folder ending in '/'.
/// @returns {struct} {status, available, image_count}
function scr_tune_library_score_image_status(_tune_dir)
{
    var _voice_dirs = ["", "pipes_melody/", "pipes_harmony1/", "pipes_harmony2/", "pipes_harmony3/"];
    var _manifest_found = false;
    var _listed_images = 0;
    var _existing_images = 0;

    for (var _vi = 0; _vi < array_length(_voice_dirs); _vi++) {
        var _score_dir = _tune_dir + "score/" + _voice_dirs[_vi];
        var _manifest_path = _score_dir + "score_images.json";
        if (!file_exists(_manifest_path)) continue;
        _manifest_found = true;

        var _manifest = scr_tune_parse_json_file(_manifest_path);
        if (!is_struct(_manifest)) continue;

        var _images = scr_tune_struct_get(_manifest, "images", []);
        if (is_array(_images)) {
            for (var _ii = 0; _ii < array_length(_images); _ii++) {
                _listed_images += 1;
                if (file_exists(_score_dir + string(_images[_ii]))) _existing_images += 1;
            }
        }

        var _groups = scr_score_manifest_get_group_list(_manifest);
        for (var _gi = 0; _gi < array_length(_groups); _gi++) {
            var _group = _groups[_gi];
            if (!is_struct(_group)) continue;
            var _subdir = string(scr_tune_struct_get(_group, "subdir", ""));
            if (_subdir == "") continue;
            if (string_copy(_subdir, string_length(_subdir), 1) != "/") _subdir += "/";
            var _group_dir = _score_dir + _subdir;
            var _group_manifest = scr_tune_parse_json_file(_group_dir + "score_images.json");
            if (!is_struct(_group_manifest)) continue;
            var _group_images = scr_tune_struct_get(_group_manifest, "images", []);
            if (!is_array(_group_images)) continue;
            for (var _gii = 0; _gii < array_length(_group_images); _gii++) {
                _listed_images += 1;
                if (file_exists(_group_dir + string(_group_images[_gii]))) _existing_images += 1;
            }
        }
    }

    var _status = !_manifest_found ? "missing_manifest"
        : (_existing_images > 0 ? "available"
        : (_listed_images > 0 ? "missing_images" : "empty_manifest"));
    return { status: _status, available: _existing_images > 0, image_count: _existing_images };
}

/// @function scr_tune_picker_format_label(_raw)
/// @description Convert a raw snake_case or slugged string to Title Case display label.
/// @param {string} _raw  Raw string (e.g. "march_slow")
/// @returns {string}  Formatted label (e.g. "March Slow")
function scr_tune_picker_format_label(_raw)
{
    var text = string_trim(string(_raw ?? ""));
    if (string_length(text) <= 0) return "";

    text = string_lower(string_replace_all(text, "_", " "));

    var out = "";
    var cap_next = true;

    for (var i = 1; i <= string_length(text); i++) {
        var ch = string_char_at(text, i);
        if (cap_next && ch >= "a" && ch <= "z") {
            ch = string_upper(ch);
        }

        out += ch;
        cap_next = (ch == " " || ch == "-" || ch == "/" || ch == "(");
    }

    return out;
}

/// @function scr_tune_picker_get_rhythm_label(_rhythm_key)
/// @description Get a human-readable label for a rhythm filter key.
/// @param {string} _rhythm_key  Lowercase rhythm key (e.g. "reel", "all")
/// @returns {string}  Display label (e.g. "All Rhythms", "Reel")
function scr_tune_picker_get_rhythm_label(_rhythm_key)
{
    var key = string_lower(string_trim(string(_rhythm_key ?? "all")));
    if (string_length(key) <= 0 || key == "all") return "All Rhythms";
    if (key == "unknown") return "Unknown Rhythm";
    return scr_tune_picker_format_label(key);
}

/// @function scr_tune_picker_get_sort_mode_label(_sort_mode)
/// @description Get a human-readable label for a sort mode key.
/// @param {string} _sort_mode  Sort mode key ("title_asc" or "title_desc")
/// @returns {string}  Label string
function scr_tune_picker_get_sort_mode_label(_sort_mode)
{
    var mode = string_lower(string_trim(string(_sort_mode ?? "title_asc")));
    return (mode == "title_desc") ? "Title Z-A" : "Title A-Z";
}

/// @function scr_tune_picker_get_tune_meta_line(_entry)
/// @description Format a compact one-line metadata string for a tune entry (rhythm | meter).
/// @param {struct} _entry  Tune library entry struct
/// @returns {string}  Formatted meta line (e.g. "Reel  |  4/4")
function scr_tune_picker_get_tune_meta_line(_entry)
{
    if (!is_struct(_entry)) return "";

    var rhythm = scr_tune_picker_get_rhythm_label(scr_tune_picker_get_tune_rhythm_key(_entry));
    var meter = string_trim(string(scr_tune_picker_get_struct_value(_entry, ["meter"], "")));
    if (string_length(meter) <= 0) meter = "--";

    return rhythm + "  |  " + meter;
}

/// @function scr_tune_picker_get_struct_value(_entry, _keys, _fallback)
/// @description Read the first non-empty value from a struct by trying multiple key names in order.
/// @param {struct} _entry  Any struct
/// @param {array} _keys  Array of key name strings to try in order
/// @param _fallback  Default value if none found (default "--")
/// @returns {string}  First matching non-empty value as string, or fallback
function scr_tune_picker_get_struct_value(_entry, _keys, _fallback = "--")
{
    if (!is_struct(_entry) || !is_array(_keys)) return string(_fallback);

    for (var i = 0; i < array_length(_keys); i++) {
        var key = string(_keys[i]);
        if (variable_struct_exists(_entry, key)) {
            var value = string_trim(string(variable_struct_get(_entry, key)));
            if (string_length(value) > 0) return value;
        }
    }

    return string(_fallback);
}

/// @function scr_tune_picker_get_tune_meta_cells(_entry, _part_label)
/// @description Build a 6-element display cell array for a tune row: [rhythm, meter, plays, last_date, score, part_label].
/// @param {struct} _entry  Tune library entry struct
/// @param {string} _part_label  Part label suffix (e.g. "P2"); optional
/// @returns {array}  6-element string array for row display
function scr_tune_picker_get_tune_meta_cells(_entry, _part_label = "")
{
    var rhythm = scr_tune_picker_get_rhythm_label(scr_tune_picker_get_tune_rhythm_key(_entry));
    if (rhythm == "Unknown Rhythm") rhythm = "--";

    var meter = scr_tune_picker_get_struct_value(_entry, ["meter"], "--");
    var plays = scr_tune_picker_get_struct_value(_entry, ["plays_count", "times_played", "play_count"], "--");
    var last_play = scr_tune_picker_get_struct_value(_entry, ["last_play_date", "last_played_utc", "last_played", "last_play", "last_play_ymd"], "--");
    var score_value = scr_tune_picker_get_struct_value(_entry, ["last_score", "best_score", "score"], "--");

    // Abbreviate date to MM-DD for display.
    // Handles: YYYYMMDD, YYYYMMDD-HHMMSS, YYYY-MM-DD.
    if (last_play != "--" && string_length(last_play) >= 6) {
        var _dp = string_pos("-", last_play);
        if (_dp == 0 || _dp == 9) {
            // YYYYMMDD or YYYYMMDD-HHMMSS: months at pos 5-6, day at pos 7-8
            last_play = string_copy(last_play, 5, 2) + "-" + string_copy(last_play, 7, 2);
        } else if (_dp == 5) {
            // YYYY-MM-DD: month at pos 6-7, day at pos 9-10
            last_play = string_copy(last_play, 6, 2) + "-" + string_copy(last_play, 9, 2);
        }
    }

    // Format score as rounded percentage
    if (score_value != "--" && string_length(score_value) > 0) {
        var _ord1 = string_ord_at(score_value, 1);
        if ((_ord1 >= 48 && _ord1 <= 57) || _ord1 == 46) { // digit or '.'
            var _snum = real(score_value);
            if (_snum >= 0 && _snum <= 1.0) {
                score_value = string(floor(_snum * 100 + 0.5)) + "%";
            } else if (_snum > 1) {
                score_value = string(round(_snum)) + "%";
            }
        }
    }

    return [
        rhythm,
        meter,
        "P " + plays,
        last_play,
        score_value,
        string(_part_label ?? "")
    ];
}

/// @function scr_tune_picker_fit_text(_text, _max_width)
/// @description Clip a string to fit within a pixel width, appending "..." if truncated.
/// @param {string} _text  Text to fit
/// @param {real} _max_width  Max pixel width (uses current font)
/// @returns {string}  Fitted string
function scr_tune_picker_fit_text(_text, _max_width)
{
    var text = string(_text ?? "");
    if (_max_width <= 0) return "";
    if (string_width(text) <= _max_width) return text;

    var ellipsis = "...";
    var clipped = text;
    while (string_length(clipped) > 0 && string_width(clipped + ellipsis) > _max_width) {
        clipped = string_delete(clipped, string_length(clipped), 1);
    }

    if (string_length(clipped) <= 0) return ellipsis;
    return clipped + ellipsis;
}

/// @function scr_tune_picker_fit_text_scaled(_text, _max_width, _scale_x)
/// @description Clip a string to fit within a pixel width accounting for horizontal draw scale.
/// @param {string} _text  Text to fit
/// @param {real} _max_width  Max pixel width
/// @param {real} _scale_x  Horizontal draw scale factor
/// @returns {string}  Fitted string
function scr_tune_picker_fit_text_scaled(_text, _max_width, _scale_x)
{
    var text = string(_text ?? "");
    var scale_x = max(real(_scale_x), 0.05);
    if (_max_width <= 0) return "";
    if ((string_width(text) * scale_x) <= _max_width) return text;

    var ellipsis = "...";
    var clipped = text;
    while (string_length(clipped) > 0 && ((string_width(clipped + ellipsis) * scale_x) > _max_width)) {
        clipped = string_delete(clipped, string_length(clipped), 1);
    }

    if (string_length(clipped) <= 0) return ellipsis;
    return clipped + ellipsis;
}

/// @function scr_tune_picker_draw_text_scaled(_x, _y, _text, _scale_x, _scale_y)
/// @description Draw text at position with explicit x/y scale via draw_text_transformed.
/// @param {real} _x  Draw x
/// @param {real} _y  Draw y
/// @param {string} _text  Text string
/// @param {real} _scale_x  Horizontal scale
/// @param {real} _scale_y  Vertical scale
function scr_tune_picker_draw_text_scaled(_x, _y, _text, _scale_x, _scale_y)
{
    var sx = max(real(_scale_x), 0.05);
    var sy = max(real(_scale_y), 0.05);
    draw_text_transformed(_x, _y, string(_text ?? ""), sx, sy, 0);
}

/// @function scr_tune_picker_make_rect(_x1, _y1, _x2, _y2)
/// @description Create a normalized rectangle struct from two corner points.
/// @param {real} _x1  First corner x
/// @param {real} _y1  First corner y
/// @param {real} _x2  Opposite corner x
/// @param {real} _y2  Opposite corner y
/// @returns {struct}  {x1, y1, x2, y2, w, h} with x1<=x2 and y1<=y2
function scr_tune_picker_make_rect(_x1, _y1, _x2, _y2)
{
    var x1 = floor(min(_x1, _x2));
    var y1 = floor(min(_y1, _y2));
    var x2 = floor(max(_x1, _x2));
    var y2 = floor(max(_y1, _y2));

    return {
        x1: x1,
        y1: y1,
        x2: x2,
        y2: y2,
        w: max(0, x2 - x1),
        h: max(0, y2 - y1)
    };
}

/// @function scr_tune_picker_rect_contains(_rect, _x, _y)
/// @description Test whether a point falls within a rect struct.
/// @param {struct} _rect  Rectangle struct from scr_tune_picker_make_rect
/// @param {real} _x  Point x
/// @param {real} _y  Point y
/// @returns {bool}
function scr_tune_picker_rect_contains(_rect, _x, _y)
{
    if (!is_struct(_rect)) return false;
    return (_x >= _rect.x1 && _x <= _rect.x2 && _y >= _rect.y1 && _y <= _rect.y2);
}

/// @function scr_tune_picker_get_mouse_gui_x()
/// @description Get the mouse x position in GUI space. Uses device_mouse_x_to_gui if available.
/// @returns {real}  Mouse x in GUI coordinates
function scr_tune_picker_get_mouse_gui_x()
{
    if (is_undefined(device_mouse_x_to_gui) == false) return device_mouse_x_to_gui(0);
    return display_mouse_get_x();
}

/// @function scr_tune_picker_get_mouse_gui_y()
/// @description Get the mouse y position in GUI space. Uses device_mouse_y_to_gui if available.
/// @returns {real}  Mouse y in GUI coordinates
function scr_tune_picker_get_mouse_gui_y()
{
    if (is_undefined(device_mouse_y_to_gui) == false) return device_mouse_y_to_gui(0);
    return display_mouse_get_y();
}

/// @function scr_tune_picker_collect_canvas_anchor_bounds(_tune_layer)
/// @description Scan all obj_UI_parent instances on a layer to compute the bounding region for the tune picker canvas, plus special rows for close/metro/ok buttons.
/// @param {real} _tune_layer  UI layer number to filter by; -1 = no filter
/// @returns {struct}  Bounds struct: {left, top, right, bottom, close_bottom, metro_top, ok_top, count}
/// @reads   none
/// @writes  none
/// @objects obj_UI_parent (read all instances)
/// @callers scr_tune_picker_get_canvas_fallback_bounds
function scr_tune_picker_collect_canvas_anchor_bounds(_tune_layer)
{
    var result = {
        left: 1000000,
        top: 1000000,
        right: -1000000,
        bottom: -1000000,
        close_bottom: -1000000,
        metro_top: 1000000,
        ok_top: 1000000,
        count: 0
    };

    var inst_count = instance_number(obj_UI_parent);
    for (var i = 0; i < inst_count; i++) {
        var inst = instance_find(obj_UI_parent, i);
        if (inst == noone) continue;

        var ui_name = string(scr_tune_instance_get(inst, "ui_name", ""));
        if (string_length(ui_name) <= 0) continue;

        var is_legacy_row = (string_pos("obj_tune_field_", ui_name) == 1)
            || (string_pos("obj_tune_checkbox_", ui_name) == 1);
        if (is_legacy_row) continue;

        var is_tune_anchor = (string_pos("obj_tune_", ui_name) == 1)
            || (string_pos("metro_", ui_name) == 1);
        if (!is_tune_anchor) continue;

        var inst_layer = real(scr_tune_instance_get(inst, "ui_layer_num", -1));
        if (_tune_layer >= 0 && inst_layer != _tune_layer) continue;

        var bx1 = real(scr_tune_instance_get(inst, "bbox_left", 0));
        var by1 = real(scr_tune_instance_get(inst, "bbox_top", 0));
        var bx2 = real(scr_tune_instance_get(inst, "bbox_right", 0));
        var by2 = real(scr_tune_instance_get(inst, "bbox_bottom", 0));
        if (bx2 <= bx1 || by2 <= by1) continue;

        result.left = min(result.left, bx1);
        result.top = min(result.top, by1);
        result.right = max(result.right, bx2);
        result.bottom = max(result.bottom, by2);
        result.count += 1;

        if (ui_name == "obj_tune_win_close_button") {
            result.close_bottom = max(result.close_bottom, by2);
        }

        if (ui_name == "obj_tune_ok_button") {
            result.ok_top = min(result.ok_top, by1);
        }

        if (string_pos("metro_", ui_name) == 1) {
            result.metro_top = min(result.metro_top, by1);
        }
    }

    return result;
}

/// @function scr_tune_picker_get_explicit_canvas_anchor(_tune_layer)
/// @description Find the "tune_library_canvas_anchor" instance and return its bounding rect.
/// @param {real} _tune_layer  UI layer number (for filtering)
/// @returns {struct|undefined}  Rect struct or undefined if anchor not found or too small
/// @reads   none
/// @writes  none
/// @objects obj_UI_parent (read)
/// @callers scr_tune_picker_get_canvas_fallback_bounds
function scr_tune_picker_get_explicit_canvas_anchor(_tune_layer)
{
    var anchor = scr_tune_picker_find_instance_by_ui_name(obj_UI_parent, "tune_library_canvas_anchor");

    if (anchor == noone || !instance_exists(anchor)) return undefined;

    var ax1 = real(scr_tune_instance_get(anchor, "bbox_left", 0));
    var ay1 = real(scr_tune_instance_get(anchor, "bbox_top", 0));
    var ax2 = real(scr_tune_instance_get(anchor, "bbox_right", ax1 + 1));
    var ay2 = real(scr_tune_instance_get(anchor, "bbox_bottom", ay1 + 1));
    if (ax2 <= ax1 || ay2 <= ay1) return undefined;

    return scr_tune_picker_make_rect(ax1, ay1, ax2, ay2);
}

/// @function scr_tune_picker_get_canvas_fallback_bounds(_tune_layer, _prefer_window_bounds)
/// @description Compute the canvas drawing area for the tune picker. Uses explicit anchor first, then scans obj_UI_parent bounds, then falls back to a fixed proportional region.
/// @param {real} _tune_layer  UI layer number for anchor search
/// @param {bool} _prefer_window_bounds  If true, requires 3+ anchors (stricter window detection)
/// @returns {struct|undefined}  Rect struct or undefined if no viable region found
/// @reads   none
/// @writes  none
/// @objects obj_UI_parent (read)
/// @callers scr_tune_picker_update_canvas_layout
function scr_tune_picker_get_canvas_fallback_bounds(_tune_layer, _prefer_window_bounds = false)
{
    var explicit_anchor = scr_tune_picker_get_explicit_canvas_anchor(_tune_layer);
    if (is_struct(explicit_anchor)
        && real(scr_tune_struct_get(explicit_anchor, "w", 0)) > 120
        && real(scr_tune_struct_get(explicit_anchor, "h", 0)) > 90) {
        // Designer-controlled path: the anchor rectangle is the full canvas area.
        return explicit_anchor;
    }

    var prefer_window_bounds = (_prefer_window_bounds == true);

    var gui_w = display_get_gui_width();
    var gui_h = display_get_gui_height();
    if (gui_w <= 0) gui_w = display_get_width();
    if (gui_h <= 0) gui_h = display_get_height();
    if (gui_w <= 0) gui_w = 1920;
    if (gui_h <= 0) gui_h = 1080;

    var win_left = floor(gui_w * 0.15);
    var win_top = floor(gui_h * 0.10);
    var win_w = max(260, floor(gui_w * 0.50));
    var win_h = max(320, floor(gui_h * 0.80));
    var win_right = win_left + win_w;

    var frame_margin_x = max(4, floor(win_w * 0.02));
    var frame_left = win_left + frame_margin_x;
    var frame_right = win_right - frame_margin_x;
    var frame_top_min = win_top + floor(win_h * 0.10);
    var frame_bottom_max = win_top + floor(win_h * 0.66);

    var anchor_bounds = scr_tune_picker_collect_canvas_anchor_bounds(_tune_layer);
    var anchor_count = floor(real(scr_tune_struct_get(anchor_bounds, "count", 0)));
    var min_anchor_count = prefer_window_bounds ? 3 : 1;

    if (anchor_count >= min_anchor_count) {
        var left = real(scr_tune_struct_get(anchor_bounds, "left", 0)) - 10;
        var right = real(scr_tune_struct_get(anchor_bounds, "right", 0)) + 10;
        var top = real(scr_tune_struct_get(anchor_bounds, "top", 0)) + 14;
        var bottom = real(scr_tune_struct_get(anchor_bounds, "bottom", 0)) - 8;

        var close_bottom = real(scr_tune_struct_get(anchor_bounds, "close_bottom", -1000000));
        if (close_bottom > -900000) {
            top = max(top, close_bottom + 8);
        }

        var metro_top = real(scr_tune_struct_get(anchor_bounds, "metro_top", 1000000));
        if (metro_top < 900000) {
            bottom = min(bottom, metro_top - 6);
        } else {
            var ok_top = real(scr_tune_struct_get(anchor_bounds, "ok_top", 1000000));
            if (ok_top < 900000) {
                bottom = min(bottom, ok_top - 10);
            }
        }

        // Clamp to the expected tune-window frame to avoid drifting outside the panel.
        left = max(left, frame_left);
        right = min(right, frame_right);
        top = max(top, frame_top_min);
        bottom = min(bottom, frame_bottom_max);

        if (right > left + 120 && bottom > top + 90) {
            return scr_tune_picker_make_rect(left, top, right, bottom);
        }
    }

    var list_left = frame_left;
    var list_right = frame_right;
    var list_top = frame_top_min;
    var list_bottom = frame_bottom_max;

    if (list_right <= list_left || list_bottom <= list_top) return undefined;

    return scr_tune_picker_make_rect(list_left, list_top, list_right, list_bottom);
}

/// @function scr_tune_picker_sync_selected_entry_ui()
/// @description Sync candidate preview fields or the selected tune's UI fields.
/// @returns {bool}  true if a valid entry was synced, false otherwise
/// @reads   picker candidate state, player preferences, global.metronome_pattern_selection, global.metronome_pattern_options
/// @writes  candidate fields or selected-tune UI fields, globals and migrated player preferences
/// @objects obj_tune_picker (read), obj_field_base (write)
/// @callers picker selection, candidate actions, library population and tune controls
function scr_tune_picker_sync_selected_entry_ui()
{
    var picker = scr_set_builder_get_picker();
    if (picker != noone && bool(scr_tune_picker_get_instance_var(picker, "candidate_active", false))) {
        var candidate = scr_tune_picker_get_instance_var(picker, "candidate_data", {});
        var settings = scr_tune_picker_get_instance_var(picker, "candidate_preview_settings", undefined);
        if (!bool(scr_tune_struct_get(candidate, "ingested", false))
            || !bool(scr_tune_struct_get(candidate, "compiled_ok", false))
            || bool(scr_tune_struct_get(candidate, "validation_failed", false))) settings = undefined;
        scr_tune_workbench_sync_preview_fields(settings);
        return is_struct(settings);
    }
    var entry = scr_tune_picker_get_selected_entry();
    if (!is_struct(entry)) return false;
    var is_sets_view = picker != noone
        && string(scr_tune_picker_get_instance_var(picker, "view_mode", "tunes")) == "sets";

	var selected_part_channel = scr_tune_picker_get_selected_part_channel();
	if (scr_tune_picker_find_part_index(entry, selected_part_channel) < 0) {
		scr_tune_picker_set_selected_part_channel(entry, selected_part_channel);
	}

    global.gameinfo_title[0] = scr_tune_picker_get_tune_title(entry);
    scr_update_fields(3);

    var tempo_str = string(scr_tune_struct_get(entry, "tempo_default", "120"));
    var swing_val = real(scr_tune_struct_get(entry, "swing_mult", scr_tune_struct_get(entry, "swing", 0)));
    var grace_val = real(scr_tune_struct_get(entry, "gracenote_override_ms", 0));
    var override_resolve_script = asset_get_index("scoring_tune_overrides_resolve_for_tune");
    if (!is_sets_view
        && script_exists(override_resolve_script)) {
        var ov = script_execute(override_resolve_script,
            string(scr_tune_struct_get(entry, "filename", "")),
            string(scr_tune_struct_get(entry, "tune_uid", "")));
        if (is_struct(ov)) {
            if (variable_struct_exists(ov, "bpm")) tempo_str = string(real(ov[$ "bpm"]));
            if (variable_struct_exists(ov, "swing_mult")) swing_val = real(ov[$ "swing_mult"]);
            if (variable_struct_exists(ov, "gracenote_override_ms")) grace_val = real(ov[$ "gracenote_override_ms"]);
        }
    }

    var metro_field_3_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_3");
    if (string_length(tempo_str) > 0 && instance_exists(metro_field_3_inst)) {
        scr_tune_instance_set(metro_field_3_inst, "field_value", real(tempo_str));
        scr_tune_instance_set(metro_field_3_inst, "field_contents", tempo_str);
    }

    var metro_field_6_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_6");
    if (instance_exists(metro_field_6_inst)) {
        scr_tune_instance_set(metro_field_6_inst, "field_value", swing_val);
        scr_tune_instance_set(metro_field_6_inst, "field_contents", string(swing_val));
    }

    var metro_field_7_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_7");
    if (instance_exists(metro_field_7_inst)) {
        scr_tune_instance_set(metro_field_7_inst, "field_value", grace_val);
        scr_tune_instance_set(metro_field_7_inst, "field_contents", string(grace_val));
    }

    var time_sig = string(scr_tune_struct_get(entry, "meter", "4/4"));
    global.selected_tune_time_sig = time_sig;
    metronome_update_pattern_list(time_sig);

    var metro_field_2_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_2");
    if (instance_exists(metro_field_2_inst) && array_length(global.metronome_pattern_options) > 0) {
        scr_tune_instance_set(metro_field_2_inst, "field_value", global.metronome_pattern_selection);
        scr_tune_instance_set(metro_field_2_inst, "field_contents", global.metronome_pattern_options[global.metronome_pattern_selection]);
    }

    return true;
}

/// @function scr_tune_workbench_sync_preview_fields(_settings)
/// @description Display candidate-local preview settings or unavailable fields without touching runtime globals.
/// @param {struct|undefined} _settings Candidate settings, or undefined when unavailable.
/// @returns {undefined}
/// @reads candidate preview settings
/// @writes lower Workbench field values and contents, debug output on missing fields
/// @objects obj_field_base
/// @callers scr_tune_picker_sync_selected_entry_ui, candidate exit paths
function scr_tune_workbench_sync_preview_fields(_settings) {
    var _names = ["metro_field_3", "metro_field_6", "metro_field_7"];
    var _keys = ["bpm", "swing_mult", "gracenote_override_ms"];
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _field = scr_tune_picker_find_instance_by_ui_name(obj_field_base, _names[_i]);
        if (!instance_exists(_field)) {
            show_debug_message("[TUNE-WORKBENCH] Preview field unavailable: " + _names[_i]);
            continue;
        }
        var _value = is_struct(_settings) ? real(_settings[$ _keys[_i]]) : 0;
        scr_tune_instance_set(_field, "field_value", _value);
        scr_tune_instance_set(_field, "field_contents", is_struct(_settings) ? string(_value) : "Unavailable");
    }
}

/// @function scr_tune_picker_select_index(_index)
/// @description Select a tune by index, sync the UI fields, and refresh visible rows.
/// @param {real} _index  Zero-based index in the filtered tunes array
/// @returns {bool}  true on success
/// @reads   none
/// @writes  global.tune_selection, global.gameinfo_title, global.selected_tune_time_sig
/// @objects obj_tune_picker (write), obj_field_base (write)
/// @callers scr_tune_picker_activate_index, scr_tune_picker_handle_click
function scr_tune_picker_select_index(_index)
{
    if (!scr_tune_picker_set_selected_by_index(_index)) return false;

    scr_tune_picker_sync_selected_entry_ui();
    scr_tune_picker_refresh_visible_rows();
    return true;
}

/// @function scr_tune_picker_activate_index(_index)
/// @description Select a tune by row. Part selection is a separate explicit control in the workbench.
/// @param {real} _index  Zero-based index in the library tunes array
/// @returns {bool}  true on success
/// @reads   none
/// @writes  global.tune_selection, global.selected_player_tune_channel, global.gameinfo_title, global.selected_tune_time_sig
/// @objects obj_tune_picker (write), obj_field_base (write)
/// @callers scr_tune_picker_handle_click
function scr_tune_picker_activate_index(_index)
{
    return scr_tune_picker_select_index(_index);
}

/// @function scr_tune_picker_get_visible_source_index(_row_idx)
/// @description Map a visible row index (0-based from top of list) to the corresponding source index in the library tunes array, accounting for scroll offset and filter.
/// @param {real} _row_idx  0-based row index in the visible list
/// @returns {real}  Source index in tunes array, or -1 if out of range
/// @reads   none
/// @writes  none
/// @objects obj_tune_picker (read)
/// @callers scr_tune_picker_handle_click, scr_tune_picker_draw_canvas
function scr_tune_picker_get_visible_source_index(_row_idx)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return -1;

    var library = scr_tune_picker_get_library(picker);
    var tunes = scr_tune_library_get_tunes(library);
    if (!is_array(tunes)) {
        return -1;
    }

    var row_idx = floor(real(_row_idx));
    if (row_idx < 0) return -1;

    var filtered_indices = scr_tune_picker_get_instance_var(picker, "view_filtered_indices", undefined);
    if (!is_array(filtered_indices)) {
        return -1;
    }

    var scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(picker, "view_scroll_offset", 0))));
    var source_pos = scroll_offset + row_idx;
    if (source_pos < 0 || source_pos >= array_length(filtered_indices)) return -1;

    var source_idx = floor(real(filtered_indices[source_pos]));
    if (source_idx < 0 || source_idx >= array_length(tunes)) return -1;

    return source_idx;
}

/// @function scr_tune_picker_rebuild_view_model()
/// @description Rebuild the picker's filtered/sorted index list. Also refreshes rhythm_options and clamps scroll offset.
/// @returns {bool}  true on success, false if picker/library not available
/// @reads   none
/// @writes  none (mutates picker instance vars: view_filtered_indices, view_rhythm_options, view_scroll_offset, view_sort_mode, view_filter_rhythm)
/// @objects obj_tune_picker (read+write)
/// @callers scr_tune_picker_set_filter_rhythm, scr_tune_picker_set_sort_mode, scr_tune_picker_refresh_visible_rows
function scr_tune_picker_rebuild_view_model()
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var library = scr_tune_picker_get_library(picker);
    var tunes = scr_tune_library_get_tunes(library);
    if (!is_array(tunes)) {
        scr_tune_picker_set_instance_var(picker, "view_filtered_indices", []);
        scr_tune_picker_set_instance_var(picker, "view_rhythm_options", ["all"]);
        scr_tune_picker_set_instance_var(picker, "view_scroll_offset", 0);
        return false;
    }

    var filter_key = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_filter_rhythm", "all"))));
    if (string_length(filter_key) <= 0) filter_key = "all";
    scr_tune_picker_set_instance_var(picker, "view_filter_rhythm", filter_key);
    var category_filter = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_filter_category", "all"))));
    if (category_filter == "") category_filter = "all";
    var meter_filter = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_filter_meter", "all"))));
    if (meter_filter == "") meter_filter = "all";
    var search_text = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_search_text", ""))));

    var sort_mode = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_sort_mode", "title_asc"))));
    if (string_length(sort_mode) <= 0) sort_mode = "title_asc";
    scr_tune_picker_set_instance_var(picker, "view_sort_mode", sort_mode);

    var rhythm_seen = {};
    var rhythm_keys = array_create(0);
    var category_seen = {};
    var category_keys = array_create(0);
    var meter_seen = {};
    var meter_keys = array_create(0);
    var filtered_indices = array_create(0);

    for (var i = 0; i < array_length(tunes); i++) {
        var entry = tunes[i];
        var rhythm_key = scr_tune_picker_get_tune_rhythm_key(entry);
        var category_key = scr_tune_picker_get_tune_category(entry);
        var meter_key = string_lower(string_trim(string(scr_tune_struct_get(entry, "meter", ""))));
        if (meter_key == "") meter_key = "unknown";

        if (is_undefined(rhythm_seen[$ rhythm_key])) {
            rhythm_seen[$ rhythm_key] = true;
            array_push(rhythm_keys, rhythm_key);
        }

        if (is_undefined(category_seen[$ category_key])) {
            category_seen[$ category_key] = true;
            array_push(category_keys, category_key);
        }
        if (is_undefined(meter_seen[$ meter_key])) {
            meter_seen[$ meter_key] = true;
            array_push(meter_keys, meter_key);
        }

        var search_match = true;
        if (search_text != "") {
            var search_blob = string_lower(
                scr_tune_picker_get_tune_title(entry) + " "
                + string(scr_tune_struct_get(entry, "composer", "")) + " "
                + scr_tune_picker_get_tune_rhythm_key(entry) + " "
                + category_key + " " + meter_key + " "
                + string(scr_tune_struct_get(entry, "filename", ""))
            );
            var tags = scr_tune_struct_get(entry, "tags", []);
            if (is_array(tags)) {
                for (var tag_index = 0; tag_index < array_length(tags); tag_index++) {
                    search_blob += " " + string(tags[tag_index]);
                }
                search_blob = string_lower(search_blob);
            }
            search_match = string_pos(search_text, search_blob) > 0;
        }

        if ((filter_key == "all" || rhythm_key == filter_key)
            && (category_filter == "all" || category_key == category_filter)
            && (meter_filter == "all" || meter_key == meter_filter)
            && search_match) {
            array_push(filtered_indices, i);
        }
    }

    array_sort(rhythm_keys, function(a, b) {
        if (a == b) return 0;
        return (a < b) ? -1 : 1;
    });

    var rhythm_options = ["all"];
    for (var rk = 0; rk < array_length(rhythm_keys); rk++) {
        array_push(rhythm_options, rhythm_keys[rk]);
    }
    scr_tune_picker_set_instance_var(picker, "view_rhythm_options", rhythm_options);
    array_sort(category_keys, function(a, b) {
        if (a == b) return 0;
        return (a < b) ? -1 : 1;
    });
    array_sort(meter_keys, function(a, b) {
        if (a == b) return 0;
        return (a < b) ? -1 : 1;
    });
    var category_options = ["all"];
    for (var ck = 0; ck < array_length(category_keys); ck++) array_push(category_options, category_keys[ck]);
    var meter_options = ["all"];
    for (var mk = 0; mk < array_length(meter_keys); mk++) array_push(meter_options, meter_keys[mk]);
    scr_tune_picker_set_instance_var(picker, "view_category_options", category_options);
    scr_tune_picker_set_instance_var(picker, "view_meter_options", meter_options);

    var sort_desc = (sort_mode == "title_desc");
    for (var si = 1; si < array_length(filtered_indices); si++) {
        var key_index = filtered_indices[si];
        var key_title = string_lower(scr_tune_picker_get_tune_title(tunes[key_index]));
        var sj = si - 1;

        while (sj >= 0) {
            var scan_index = filtered_indices[sj];
            var scan_title = string_lower(scr_tune_picker_get_tune_title(tunes[scan_index]));
            var should_shift = sort_desc
                ? (scan_title < key_title)
                : (scan_title > key_title);

            if (!should_shift && scan_title == key_title) {
                should_shift = sort_desc
                    ? (scan_index < key_index)
                    : (scan_index > key_index);
            }

            if (!should_shift) break;

            filtered_indices[sj + 1] = filtered_indices[sj];
            sj--;
        }

        filtered_indices[sj + 1] = key_index;
    }

    scr_tune_picker_set_instance_var(picker, "view_filtered_indices", filtered_indices);

    var visible_rows = max(1, floor(real(scr_tune_picker_get_instance_var(picker, "view_visible_rows", 14))));
    scr_tune_picker_set_instance_var(picker, "view_visible_rows", visible_rows);

    var max_scroll = max(array_length(filtered_indices) - visible_rows, 0);
    var current_scroll = floor(real(scr_tune_picker_get_instance_var(picker, "view_scroll_offset", 0)));
    scr_tune_picker_set_instance_var(picker, "view_scroll_offset", clamp(current_scroll, 0, max_scroll));

    return true;
}

/// @function scr_tune_picker_set_filter_rhythm(_rhythm_key)
/// @description Set the rhythm filter key on the picker, reset scroll, and refresh visible rows.
/// @param {string} _rhythm_key  Rhythm key (e.g. "reel", "all")
/// @returns {bool}  true on success
/// @reads   none
/// @writes  none (mutates picker instance: view_filter_rhythm, view_scroll_offset)
/// @objects obj_tune_picker (write)
/// @callers scr_tune_picker_cycle_filter_rhythm, scr_button_scripts
function scr_tune_picker_set_filter_rhythm(_rhythm_key)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var key = string_lower(string_trim(string(_rhythm_key ?? "all")));
    if (string_length(key) <= 0) key = "all";

    scr_tune_picker_set_instance_var(picker, "view_filter_rhythm", key);
    scr_tune_picker_set_instance_var(picker, "view_scroll_offset", 0);
    return scr_tune_picker_refresh_visible_rows();
}

/// @function scr_tune_picker_set_sort_mode(_sort_mode)
/// @description Set the sort mode on the picker and refresh visible rows.
/// @param {string} _sort_mode  "title_asc" or "title_desc"
/// @returns {bool}  true on success
/// @reads   none
/// @writes  none (mutates picker instance: view_sort_mode)
/// @objects obj_tune_picker (write)
/// @callers scr_tune_picker_cycle_sort_mode, scr_button_scripts
function scr_tune_picker_set_sort_mode(_sort_mode)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var mode = string_lower(string_trim(string(_sort_mode ?? "title_asc")));
    if (string_length(mode) <= 0) mode = "title_asc";

    scr_tune_picker_set_instance_var(picker, "view_sort_mode", mode);
    return scr_tune_picker_refresh_visible_rows();
}

/// @function scr_tune_picker_scroll_rows(_delta_rows)
/// @description Scroll the picker list by a number of rows, clamped to valid range.
/// @param {real} _delta_rows  Rows to scroll (positive = down, negative = up)
/// @returns {bool}  true on success
/// @reads   none
/// @writes  none (mutates picker instance: view_scroll_offset)
/// @objects obj_tune_picker (write)
/// @callers obj_tune_picker (mouse wheel event), scr_button_scripts
function scr_tune_picker_scroll_rows(_delta_rows)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var filtered_indices = scr_tune_picker_get_instance_var(picker, "view_filtered_indices", undefined);
    if (!is_array(filtered_indices)) {
        scr_tune_picker_rebuild_view_model();
        filtered_indices = scr_tune_picker_get_instance_var(picker, "view_filtered_indices", []);
    }

    var delta = floor(real(_delta_rows));
    if (delta == 0) return true;

    var visible_rows = max(1, floor(real(scr_tune_picker_get_instance_var(picker, "view_visible_rows", 14))));
    var max_scroll = max(array_length(filtered_indices) - visible_rows, 0);
    var next_offset = floor(real(scr_tune_picker_get_instance_var(picker, "view_scroll_offset", 0))) + delta;
    scr_tune_picker_set_instance_var(picker, "view_scroll_offset", clamp(next_offset, 0, max_scroll));

    return true;
}

/// @function scr_tune_picker_cycle_filter_rhythm(_delta)
/// @description Advance the rhythm filter by _delta steps through available rhythm options.
/// @param {real} _delta  Steps to advance (+1 or -1 typically)
/// @returns {bool}  true on success
/// @reads   none
/// @writes  none (mutates picker: view_filter_rhythm, view_scroll_offset)
/// @objects obj_tune_picker (write)
/// @callers scr_button_scripts (filter arrow buttons)
function scr_tune_picker_cycle_filter_rhythm(_delta)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var options = scr_tune_picker_get_instance_var(picker, "view_rhythm_options", undefined);
    if (!is_array(options) || array_length(options) <= 0) {
        scr_tune_picker_rebuild_view_model();
        options = scr_tune_picker_get_instance_var(picker, "view_rhythm_options", []);
    }

    var option_count = array_length(options);
    if (option_count <= 0) return false;

    var current_key = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_filter_rhythm", "all"))));
    var current_idx = 0;
    for (var i = 0; i < option_count; i++) {
        if (string_lower(string(options[i])) == current_key) {
            current_idx = i;
            break;
        }
    }

    var delta = floor(real(_delta));
    if (delta == 0) delta = 1;
    var next_idx = (current_idx + delta + (option_count * 4)) mod option_count;
    return scr_tune_picker_set_filter_rhythm(options[next_idx]);
}

/// @function scr_tune_picker_cycle_filter_option(_state_name, _options_name, _delta)
/// @description Cycle a picker metadata filter through its available values, including All.
/// @param {string} _state_name Instance variable containing current filter.
/// @param {string} _options_name Instance variable containing filter options.
/// @param {real} _delta Direction to cycle.
/// @returns {bool} True when the filter changed.
/// @reads obj_tune_picker filter state and options.
/// @writes obj_tune_picker filter state and scroll offset.
/// @objects obj_tune_picker (read+write)
/// @callers scr_tune_picker_handle_click
function scr_tune_picker_cycle_filter_option(_state_name, _options_name, _delta)
{
    var _picker = instance_find(obj_tune_picker, 0);
    if (_picker == noone) return false;
    var _options = scr_tune_picker_get_instance_var(_picker, _options_name, []);
    if (!is_array(_options) || array_length(_options) <= 0) return false;
    var _current = string_lower(string(scr_tune_picker_get_instance_var(_picker, _state_name, "all")));
    var _current_idx = 0;
    for (var _i = 0; _i < array_length(_options); _i++) {
        if (string_lower(string(_options[_i])) == _current) {
            _current_idx = _i;
            break;
        }
    }
    var _next_idx = (_current_idx + floor(real(_delta)) + array_length(_options) * 4) mod array_length(_options);
    scr_tune_picker_set_instance_var(_picker, _state_name, string(_options[_next_idx]));
    scr_tune_picker_set_instance_var(_picker, "view_scroll_offset", 0);
    return scr_tune_picker_refresh_visible_rows();
}

/// @function scr_tune_workbench_candidate_entry(_candidate)
/// @description Build candidate title and part metadata from the compiled candidate.
/// @param {struct} _candidate Active candidate.
/// @returns {struct} Candidate detail entry.
/// @reads compiled candidate events and voice registry
/// @writes none
/// @objects none
/// @callers scr_tune_workbench_draw_pane, scr_tune_picker_handle_click
function scr_tune_workbench_candidate_entry(_candidate)
{
    var _compiled = scr_tune_struct_get(_candidate, "compiled", {});
    var _events = scr_tune_struct_get(_compiled, "events", {});
    var _channels = [];
    if (is_struct(_events)) {
        var _voices = variable_struct_get_names(_events);
        for (var _i = 0; _i < array_length(_voices); _i++) {
            var _channel = scr_tune_picker_voice_to_part_channel(_voices[_i]);
            if (_channel >= 2 && _channel <= 5 && !array_contains(_channels, _channel)) array_push(_channels, _channel);
        }
    }
    if (array_length(_channels) == 0) _channels = [2];
    array_sort(_channels, function(a, b) { return real(a) - real(b); });
    var _title = string(scr_tune_struct_get(_compiled, "title", ""));
    if (string_trim(_title) == "") _title = string(scr_tune_struct_get(_candidate, "source_name", "Untitled"));
    return { title: _title, player_part_channels: _channels };
}

/// @function scr_tune_workbench_refresh_candidate(_picker)
/// @description Revalidate the session candidate before review or Score refresh, preserving its cleanup identity on failure.
/// @param {instance} _picker Tune Workbench picker.
/// @returns {bool} Whether the same candidate is still valid.
/// @reads in-memory candidate identity, source and tune artifacts
/// @writes picker candidate, detail, browser layout, preview and candidate fields
/// @objects obj_tune_picker (read+write)
/// @callers scr_tune_workbench_handle_detail_click, scr_tune_workbench_handle_candidate_click, scr_tune_workbench_preview_play
function scr_tune_workbench_refresh_candidate(_picker)
{
    var _candidate = scr_tune_picker_get_instance_var(_picker, "candidate_data", {});
    var _validated = tune_candidate_load(_candidate);
    if (string(scr_tune_struct_get(_validated, "status", "")) != "ready") {
        scr_tune_workbench_preview_stop(_picker);
        _candidate[$ "validation_failed"] = true;
        _picker.candidate_active = true;
        scr_tune_picker_sync_selected_entry_ui();
        scr_tune_picker_set_instance_var(_picker, "detail_cache_uid", "");
        scr_tune_picker_set_instance_var(_picker, "candidate_message",
            string(scr_tune_struct_get(_validated, "message", "Candidate could not be revalidated.")));
        scr_tune_picker_set_instance_var(_picker, "view_layout", undefined);
        return false;
    }
    _validated[$ "validation_failed"] = false;
    scr_tune_picker_set_instance_var(_picker, "candidate_data", _validated);
    scr_tune_picker_set_instance_var(_picker, "detail_cache_uid", "");
    if (_picker.candidate_active) scr_tune_picker_sync_selected_entry_ui();
    return true;
}

/// @function scr_tune_workbench_discard_candidate(_picker, _restore_fields)
/// @description Stop preview and discard the candidate only after rendering drains, retaining its slot on failure.
/// @param {instance} _picker Tune Workbench picker.
/// @param {bool} [_restore_fields] Restore selected-tune fields after candidate exit.
/// @returns {bool} Whether the candidate was discarded.
/// @reads picker candidate cleanup identity, render state, preview and selected tune
/// @writes candidate files, picker candidate/detail/field state, MIDI output and migrated preferences after candidate exit
/// @objects obj_tune_picker
/// @callers scr_tune_workbench_handle_candidate_click, scr_tune_workbench_accept_candidate
function scr_tune_workbench_discard_candidate(_picker, _restore_fields = true) {
    scr_tune_workbench_preview_stop(_picker);
    var _render = is_struct(_picker.candidate_data) ? _picker.candidate_data[$ "render"] : undefined;
    if (is_struct(_render) && (_render.status == "rendering" || _render.status == "cancelling")) {
        _picker.candidate_message = "Wait for score rendering to stop before removing the candidate.";
        return false;
    }
    var _was_active = _picker.candidate_active;
    var _revision = scr_tune_picker_get_instance_var(_picker, "candidate_cleanup_revision", 0);
    if (_revision > 0 && !tune_candidate_discard(_revision)) {
        show_debug_message("[TUNE-WORKBENCH] Could not remove candidate: " + tune_candidate_slot_dir(_revision));
        _picker.candidate_active = true;
        _picker.candidate_message = "Candidate cleanup failed; retry Cancel or see debug output.";
        scr_tune_picker_sync_selected_entry_ui();
        return false;
    }
    var _sprites = scr_tune_picker_get_instance_var(_picker, "detail_score_sprites", []);
    for (var _i = 0; _i < array_length(_sprites); _i++) {
        if (sprite_exists(_sprites[_i])) sprite_delete(_sprites[_i]);
    }
    _picker.detail_score_sprites = [];
    _picker.candidate_data = { status: "empty" };
    _picker.candidate_active = false;
    _picker.candidate_preview_settings = undefined;
    _picker.candidate_render_action = undefined;
    _picker.candidate_cleanup_revision = 0;
    _picker.candidate_part_channel = -1;
    _picker.detail_tab = "Overview";
    _picker.detail_cache_uid = "";
    _picker.detail_scroll_offset = 0;
    _picker.view_layout = undefined;
    if (_was_active && _restore_fields && !scr_tune_picker_sync_selected_entry_ui()) scr_tune_workbench_sync_preview_fields(undefined);
    return true;
}

/// @function scr_tune_workbench_accept_candidate(_picker)
/// @description Publish a drained candidate, refresh the picker and discard staging after publication.
/// @param {instance} _picker Tune Workbench picker.
/// @returns {bool} Whether publication succeeded.
/// @reads candidate artifacts, render state, library manifests and picker state
/// @writes workspace tune, library index, global.tune_library, picker state and MIDI output
/// @objects obj_tune_picker
/// @callers scr_tune_workbench_handle_candidate_click
function scr_tune_workbench_accept_candidate(_picker) {
    scr_tune_workbench_preview_stop(_picker);
    var _candidate = _picker.candidate_data;
    var _result;
    try {
        _result = tune_candidate_publish(_candidate);
    } catch (_error) {
        show_debug_message("[TUNE-WORKBENCH] Candidate publication failed: " + string(_error));
        _picker.candidate_message = "Candidate publication failed; inspect the destination and debug output.";
        return false;
    }
    if (!_result.ok) {
        _picker.detail_cache_uid = "";
        _picker.candidate_message = _result.message;
        return false;
    }
    _candidate[$ "published"] = true;
    var _message = "Tune accepted.";
    var _render = _candidate[$ "render"];
    if (is_struct(_render) && _render.status == "failed") _message += " " + string(_render.message);
    try {
        var _refreshed = scr_tune_picker_populate();
        var _library = scr_tune_picker_get_library(_picker);
        var _selected = _refreshed && scr_tune_picker_set_selected_by_id(_result.uid);
        if (!_selected) _message += " Library refresh or selection failed; reopen the Workbench.";
        if (!is_struct(_library) || !bool(scr_tune_struct_get(_library, "index_persisted", false))) {
            _message += " Library index could not be saved; see debug output.";
        }
    } catch (_refresh_error) {
        show_debug_message("[TUNE-WORKBENCH] Accepted tune library refresh failed: " + string(_refresh_error));
        _message += " Library refresh failed; see debug output.";
    }
    if (!scr_tune_workbench_discard_candidate(_picker)) {
        _picker.candidate_message = _message + " Candidate cleanup failed; retry Cancel or see debug output.";
        return true;
    }
    _picker.candidate_message = _message;
    return true;
}

/// @function scr_tune_workbench_queue_render_action(_picker, _kind, _path)
/// @description Defer candidate actions until the owned renderer job has drained.
/// @param {instance} _picker Tune Workbench picker.
/// @param {string} _kind accept, cancel, or replace.
/// @param {string} [_path] Replacement ABC path.
/// @returns {bool} Whether the action was deferred or cancellation failed.
/// @reads candidate render state and native job
/// @writes candidate pending action, render state and status
/// @objects obj_tune_picker
/// @callers scr_tune_workbench_handle_candidate_click
function scr_tune_workbench_queue_render_action(_picker, _kind, _path = "") {
    var _candidate = _picker.candidate_data;
    var _render = is_struct(_candidate) ? _candidate[$ "render"] : undefined;
    if (!is_struct(_render) || (_render.status != "rendering" && _render.status != "cancelling")) return false;
    scr_tune_workbench_preview_stop(_picker);
    if (_kind != "accept" && _render.status == "rendering") {
        if (score_renderer_cancel() != 0) {
            _picker.candidate_message = "Cannot stop score rendering: " + score_renderer_error();
            show_debug_message("[SCORE-RENDER] " + _picker.candidate_message);
            return true;
        }
        _render.status = "cancelling";
        _render.message = "Stopping score rendering.";
    }
    _picker.candidate_render_action = { kind: _kind, path: _path, revision: _candidate.revision };
    _picker.candidate_message = _kind == "accept" ? "Accept will continue when score rendering finishes." : "Stopping score rendering.";
    return true;
}

/// @function scr_tune_workbench_render_tick(_picker)
/// @description Poll candidate rendering even when the Workbench is hidden, then run deferred actions.
/// @param {instance} _picker Tune Workbench picker.
/// @returns {undefined}
/// @reads candidate identity, renderer status and deferred action
/// @writes candidate state, score files, picker cache and deferred action
/// @objects obj_tune_picker
/// @callers obj_tune_picker Step
function scr_tune_workbench_render_tick(_picker) {
    var _candidate = _picker.candidate_data;
    var _render = is_struct(_candidate) ? _candidate[$ "render"] : undefined;
    if (!is_struct(_render) || (_render.status != "rendering" && _render.status != "cancelling")) return;
    if (real(_candidate.revision) != real(_picker.candidate_cleanup_revision)
        || real(_render.revision) != real(_candidate.revision)) {
        if (_render.status == "rendering") {
            if (score_renderer_cancel() == 0) _render.status = "cancelling";
            else show_debug_message("[SCORE-RENDER] Cannot cancel stale job: " + score_renderer_error());
        }
        var _stale_status = score_renderer_poll();
        if (_stale_status != -1 && _stale_status != -2) {
            _render.status = "failed";
            _render.message = "Stale score output was discarded.";
            _picker.candidate_render_action = undefined;
        }
        _picker.candidate_message = "Candidate identity changed during score rendering; files were retained.";
        return;
    }
    if (tune_candidate_render_poll(_candidate)) {
        _picker.detail_cache_uid = "";
        _picker.candidate_message = _render.message;
    }
    if (_render.status == "rendering" || _render.status == "cancelling") return;
    var _action = _picker.candidate_render_action;
    _picker.candidate_render_action = undefined;
    if (!is_struct(_action)) return;
    if (_action.revision != _candidate.revision) {
        _picker.candidate_message = "Stale candidate action was not applied.";
        return;
    }
    if (_action.kind == "accept") {
        scr_tune_workbench_accept_candidate(_picker);
    } else if (_action.kind == "cancel") {
        var _published = bool(scr_tune_struct_get(_candidate, "published", false));
        if (scr_tune_workbench_discard_candidate(_picker)) {
            _picker.candidate_message = _published ? "Candidate staging removed; tune remains accepted." : "Candidate cancelled.";
        }
    } else if (_action.kind == "replace") {
        scr_tune_workbench_import_path(_picker, _action.path);
    }
}

/// @function scr_tune_workbench_handle_detail_click(_entry, _gui_x, _gui_y)
/// @description Handle detail tabs, candidate review revalidation, toggles, settings and scrolling.
/// @param {struct} _entry Selected tune row or candidate placeholder.
/// @param {real} _gui_x GUI pointer x.
/// @param {real} _gui_y GUI pointer y.
/// @returns {bool} True when an action was handled.
/// @reads global.player_tune_overrides, global.selected_player_tune_channel, candidate artifacts and picker state
/// @writes global.player_tune_overrides, current player's tune_overrides.json, global.selected_player_tune_channel, picker detail, preview and candidate-local part state
/// @objects obj_tune_picker (read+write)
/// @callers scr_tune_picker_handle_click
function scr_tune_workbench_handle_detail_click(_entry, _gui_x, _gui_y)
{
    var _picker = instance_find(obj_tune_picker, 0);
    if (_picker == noone || !is_struct(_entry)) return false;
    var _candidate_active = bool(scr_tune_picker_get_instance_var(_picker, "candidate_active", false));
    var _score_labels_rect = scr_tune_picker_get_instance_var(_picker, "detail_score_labels_rect", undefined);
    if (scr_tune_picker_rect_contains(_score_labels_rect, _gui_x, _gui_y)) {
        var _show_labels = bool(scr_tune_picker_get_instance_var(_picker, "detail_score_labels", false));
        scr_tune_picker_set_instance_var(_picker, "detail_score_labels", !_show_labels);
        return true;
    }

    var _tab_rects = scr_tune_picker_get_instance_var(_picker, "detail_tab_rects", []);
    var _tabs = _candidate_active ? ["Diagnostics", "Structure", "Score", "Rhythm", "ABC"] : ["Overview", "Structure", "Score", "Rhythm", "ABC"];
    for (var _ti = 0; _ti < array_length(_tab_rects); _ti++) {
        if (!scr_tune_picker_rect_contains(_tab_rects[_ti], _gui_x, _gui_y)) continue;
        if (_candidate_active && (_tabs[_ti] == "Score" || _tabs[_ti] == "Rhythm")
            && !scr_tune_workbench_refresh_candidate(_picker)) return true;
        scr_tune_picker_set_instance_var(_picker, "detail_tab", _tabs[_ti]);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", 0);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", 0);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_focused", true);
        return true;
    }

    var _scroll_max = max(0, floor(real(scr_tune_picker_get_instance_var(_picker, "detail_scroll_max", 0))));
    var _scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(_picker, "detail_scroll_offset", 0))));
    var _scroll_up = scr_tune_picker_get_instance_var(_picker, "detail_scroll_up_rect", undefined);
    var _scroll_down = scr_tune_picker_get_instance_var(_picker, "detail_scroll_down_rect", undefined);
    var _scroll_track = scr_tune_picker_get_instance_var(_picker, "detail_scroll_track_rect", undefined);
    if (scr_tune_picker_rect_contains(_scroll_up, _gui_x, _gui_y)) {
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", max(0, _scroll_offset - 1));
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_focused", true);
        return true;
    }
    if (scr_tune_picker_rect_contains(_scroll_down, _gui_x, _gui_y)) {
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", min(_scroll_max, _scroll_offset + 1));
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_focused", true);
        return true;
    }
    if (scr_tune_picker_rect_contains(_scroll_track, _gui_x, _gui_y)) {
        var _scroll_direction = (_gui_y < real(_scroll_track.y1) + (real(_scroll_track.h) * 0.5)) ? -1 : 1;
        var _scroll_page = max(1, floor(real(scr_tune_picker_get_instance_var(_picker, "detail_scroll_page", 1))));
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", clamp(_scroll_offset + (_scroll_direction * _scroll_page), 0, _scroll_max));
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_focused", true);
        return true;
    }

    var _toggle_rect = scr_tune_picker_get_instance_var(_picker, "detail_abc_toggle_rect", undefined);
    if (scr_tune_picker_rect_contains(_toggle_rect, _gui_x, _gui_y)) {
        var _prepared = bool(scr_tune_picker_get_instance_var(_picker, "detail_abc_prepared", true));
        scr_tune_picker_set_instance_var(_picker, "detail_abc_prepared", !_prepared);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", 0);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", 0);
        return true;
    }

    var _part_rects = scr_tune_picker_get_instance_var(_picker, "detail_part_rects", []);
    for (var _pi = 0; _pi < array_length(_part_rects); _pi++) {
        if (!scr_tune_picker_rect_contains(_part_rects[_pi], _gui_x, _gui_y)) continue;
        if (_candidate_active && !scr_tune_workbench_refresh_candidate(_picker)) return true;
        var _channels = scr_tune_picker_get_entry_part_channels(_entry);
        if (array_length(_channels) <= 1) return true;
        var _selected_channel = _candidate_active
            ? scr_tune_picker_get_instance_var(_picker, "candidate_part_channel", -1)
            : scr_tune_picker_get_selected_part_channel();
        var _current_idx = scr_tune_picker_find_part_index(_entry, _selected_channel);
        if (_current_idx < 0) _current_idx = 0;
        var _step = (_pi == 0) ? -1 : 1;
        var _next_idx = (_current_idx + _step + array_length(_channels)) mod array_length(_channels);
        scr_tune_workbench_preview_stop(_picker);
        if (_candidate_active) {
            scr_tune_picker_set_instance_var(_picker, "candidate_part_channel", _channels[_next_idx]);
            return true;
        }
        scr_tune_picker_set_selected_part_channel(_entry, _channels[_next_idx]);
        scr_tune_picker_set_instance_var(_picker, "detail_cache_uid", "");
        scr_tune_picker_sync_selected_entry_ui();
        scr_tune_picker_refresh_visible_rows();
        return true;
    }

    if (_candidate_active) return false;

    var _pref_rects = scr_tune_picker_get_instance_var(_picker, "detail_pref_rects", []);
    for (var _pref_i = 0; _pref_i < array_length(_pref_rects); _pref_i++) {
        var _pref_item = _pref_rects[_pref_i];
        if (!is_struct(_pref_item) || !scr_tune_picker_rect_contains(_pref_item.rect, _gui_x, _gui_y)) continue;
        scr_tune_workbench_preview_stop(_picker);
        var _settings = scr_tune_workbench_get_player_settings(_entry);
        var _key = string(_pref_item.key);
        var _delta = real(_pref_item.delta);
        if (_key == "bpm") _settings.bpm = clamp(_settings.bpm + _delta, 1, 300);
        else if (_key == "swing_mult") _settings.swing_mult = clamp(_settings.swing_mult + (_delta * 0.1), 0, 4);
        else if (_key == "gracenote_override_ms") _settings.gracenote_override_ms = clamp(_settings.gracenote_override_ms + (_delta * 5), 0, 500);

        var _save_idx = asset_get_index("scoring_tune_overrides_save_for_tune");
        var _saved = script_exists(_save_idx)
            && script_execute(
                _save_idx,
                string(scr_tune_struct_get(_entry, "filename", "")),
                string(scr_tune_struct_get(_entry, "tune_uid", "")),
                _settings
            );
        scr_tune_picker_set_instance_var(_picker, "detail_message", _saved ? "Player preferences saved." : "Could not save player preferences.");
        if (!_saved) show_debug_message("[TUNE-WORKBENCH] Failed to persist player preferences for " + string(scr_tune_struct_get(_entry, "tune_uid", "")));
        scr_tune_picker_sync_selected_entry_ui();
        return true;
    }
    return false;
}

/// @function scr_tune_picker_cycle_sort_mode(_delta)
/// @description Cycle through available sort modes by _delta steps.
/// @param {real} _delta  Steps to advance
/// @returns {bool}  true on success
/// @reads   none
/// @writes  none (mutates picker: view_sort_mode)
/// @objects obj_tune_picker (write)
/// @callers scr_button_scripts (sort toggle button)
function scr_tune_picker_cycle_sort_mode(_delta)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var modes = ["title_asc", "title_desc"];
    var current_mode = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_sort_mode", "title_asc"))));
    var current_idx = (current_mode == "title_desc") ? 1 : 0;

    var delta = floor(real(_delta));
    if (delta == 0) delta = 1;

    var next_idx = (current_idx + delta + 8) mod array_length(modes);
    return scr_tune_picker_set_sort_mode(modes[next_idx]);
}

/// @function scr_tune_picker_update_canvas_layout()
/// @description Compute two-row browser and detail bounds, list capacity and candidate browser entry; hide legacy rows.
/// @returns {bool}  true on success
/// @reads   none
/// @writes  none (mutates picker instance: canvas_rect, row_height, view_visible_rows, etc.)
/// @objects obj_tune_picker (write), obj_field_base (hide legacy), obj_btn_check (hide legacy)
/// @callers obj_tune_picker Draw event, scr_tune_picker_draw_canvas bootstrap
function scr_tune_picker_update_canvas_layout()
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var tune_layer = -1;
    if (is_undefined(GetLayerIndexFromName) == false) tune_layer = GetLayerIndexFromName("tune_window_layer");

    var legacy_fields = array_create(0);
    var legacy_checks = array_create(0);

    var field_count = instance_number(obj_field_base);
    for (var fi = 0; fi < field_count; fi++) {
        var field_inst = instance_find(obj_field_base, fi);
        if (field_inst == noone) continue;
        var field_ui_name = string(scr_tune_instance_get(field_inst, "ui_name", ""));
        var field_ui_layer = real(scr_tune_instance_get(field_inst, "ui_layer_num", -1));
        if (field_ui_name != "" && string_pos("obj_tune_field_", field_ui_name) == 1) {
            if (tune_layer < 0 || field_ui_layer == tune_layer) {
                array_push(legacy_fields, field_inst);
            }
        }
    }

    var check_count = instance_number(obj_btn_check);
    for (var ci = 0; ci < check_count; ci++) {
        var check_inst = instance_find(obj_btn_check, ci);
        if (check_inst == noone) continue;
        var check_ui_name = string(scr_tune_instance_get(check_inst, "ui_name", ""));
        var check_ui_layer = real(scr_tune_instance_get(check_inst, "ui_layer_num", -1));
        if (check_ui_name != "" && string_pos("obj_tune_checkbox_", check_ui_name) == 1) {
            if (tune_layer < 0 || check_ui_layer == tune_layer) {
                array_push(legacy_checks, check_inst);
            }
        }
    }

    var has_legacy_rows = (array_length(legacy_fields) > 0 || array_length(legacy_checks) > 0);
    var use_legacy_bounds = has_legacy_rows;

    if (has_legacy_rows) {
        var legacy_row_ids = {};
        var legacy_row_count = 0;
        var legacy_row_min = 1000000;
        var legacy_row_max = -1000000;

        for (var lid_f = 0; lid_f < array_length(legacy_fields); lid_f++) {
            var legacy_field = legacy_fields[lid_f];
            if (!instance_exists(legacy_field)) continue;

            var field_id_raw = scr_tune_instance_get(legacy_field, "field_ID", undefined);
            if (is_undefined(field_id_raw)) continue;

            var field_id = floor(real(field_id_raw));
            if (field_id <= 0) continue;

            var field_key = string(field_id);
            if (is_undefined(legacy_row_ids[$ field_key])) {
                legacy_row_ids[$ field_key] = true;
                legacy_row_count += 1;
                legacy_row_min = min(legacy_row_min, field_id);
                legacy_row_max = max(legacy_row_max, field_id);
            }
        }

        for (var lid_c = 0; lid_c < array_length(legacy_checks); lid_c++) {
            var legacy_check = legacy_checks[lid_c];
            if (!instance_exists(legacy_check)) continue;

            var check_id_raw = scr_tune_instance_get(legacy_check, "button_ID", undefined);
            if (is_undefined(check_id_raw)) continue;

            var check_id = floor(real(check_id_raw));
            if (check_id <= 0) continue;

            var check_key = string(check_id);
            if (is_undefined(legacy_row_ids[$ check_key])) {
                legacy_row_ids[$ check_key] = true;
                legacy_row_count += 1;
                legacy_row_min = min(legacy_row_min, check_id);
                legacy_row_max = max(legacy_row_max, check_id);
            }
        }

        // If legacy rows are only partially present (for example 8-14 with 1-7 removed),
        // ignore their bounds and use anchor/gui fallback bounds for full-window canvas layout.
        if (legacy_row_count > 0 && !(legacy_row_min == 1 && legacy_row_max == legacy_row_count)) {
            use_legacy_bounds = false;
        }
    }

    var left = 1000000;
    var top = 1000000;
    var right = -1000000;
    var bottom = -1000000;

    if (has_legacy_rows) {
        if (use_legacy_bounds) {
            for (var fi = 0; fi < array_length(legacy_fields); fi++) {
                var field_inst = legacy_fields[fi];
                if (!instance_exists(field_inst)) continue;
                left = min(left, real(scr_tune_instance_get(field_inst, "bbox_left", left)));
                top = min(top, real(scr_tune_instance_get(field_inst, "bbox_top", top)));
                right = max(right, real(scr_tune_instance_get(field_inst, "bbox_right", right)));
                bottom = max(bottom, real(scr_tune_instance_get(field_inst, "bbox_bottom", bottom)));
            }

            for (var ci = 0; ci < array_length(legacy_checks); ci++) {
                var check_inst = legacy_checks[ci];
                if (!instance_exists(check_inst)) continue;
                left = min(left, real(scr_tune_instance_get(check_inst, "bbox_left", left)));
                top = min(top, real(scr_tune_instance_get(check_inst, "bbox_top", top)));
                right = max(right, real(scr_tune_instance_get(check_inst, "bbox_right", right)));
                bottom = max(bottom, real(scr_tune_instance_get(check_inst, "bbox_bottom", bottom)));
            }
        }

        for (var fhide = 0; fhide < array_length(legacy_fields); fhide++) {
            var hide_field = legacy_fields[fhide];
            if (!instance_exists(hide_field)) continue;
            with (hide_field) {
                visible = false;
                field_script_index = -1;
            }
        }

        for (var chide = 0; chide < array_length(legacy_checks); chide++) {
            var hide_check = legacy_checks[chide];
            if (!instance_exists(hide_check)) continue;
            with (hide_check) {
                visible = false;
                button_script_index = -1;
                button_checked = 0;
                image_index = 0;
            }
        }
    }

    if (right <= left || bottom <= top) {
        var fallback_bounds = scr_tune_picker_get_canvas_fallback_bounds(tune_layer, !use_legacy_bounds);
        if (is_struct(fallback_bounds)) {
            left = real(scr_tune_struct_get(fallback_bounds, "x1", left));
            top = real(scr_tune_struct_get(fallback_bounds, "y1", top));
            right = real(scr_tune_struct_get(fallback_bounds, "x2", right));
            bottom = real(scr_tune_struct_get(fallback_bounds, "y2", bottom));
        }
    }

    if (right <= left || bottom <= top) {
        scr_tune_picker_set_instance_var(picker, "view_layout", undefined);
        return false;
    }

    var bounds = scr_tune_picker_make_rect(left, top, right, bottom);
    var pad = 8;
    var control_scale = 0.58;
    var info_scale = 0.50;
    var title_scale = 0.87;
    var meta_scale = 0.75;

    draw_set_font(fnt_button);
    var control_text_h = ceil(string_height("Ag") * control_scale);
    draw_set_font(fnt_setting);
    var title_text_h = ceil(string_height("Ag") * title_scale);
    draw_set_font(fnt_measure);
    var meta_text_h = ceil(string_height("Ag") * meta_scale);

    var row_pad_top = 6;
    var row_line_gap = 0;
    var row_pad_bottom = 6;

    var control_h = max(40, control_text_h + 14);
    var control_gap = 10;
    var row_h = max(56, row_pad_top + max(title_text_h, meta_text_h) + row_pad_bottom);
    var row_gap = 6;
    var arrow_w = 24;
    var sort_w = clamp(floor(bounds.w * 0.20), 140, 200);
    var filter_value_w = clamp(floor(bounds.w * 0.38), 170, 330);
    var row_split_ratio = 0.50;
    var meta_column_ratios = [0.29, 0.11, 0.12, 0.24, 0.13, 0.11]; // Rhythm, Meter, Plays, Date(MM-DD), Score, Part

    var controls_y1 = bounds.y1 + 2;
    var controls_y2 = controls_y1 + control_h;
    var search_rect = scr_tune_picker_make_rect(bounds.x1 + pad, controls_y1, bounds.x1 + floor(bounds.w * 0.45), controls_y2);
    var reload_w = arrow_w;
    var reload_rect = scr_tune_picker_make_rect(bounds.x2 - pad - reload_w, controls_y1, bounds.x2 - pad, controls_y2);
    var sets_rect = scr_tune_picker_make_rect(reload_rect.x1 - 8 - floor(bounds.w * 0.12), controls_y1, reload_rect.x1 - 8, controls_y2);
    var sort_rect = scr_tune_picker_make_rect(sets_rect.x1 - 8 - floor(bounds.w * 0.14), controls_y1, sets_rect.x1 - 8, controls_y2);
    var info_rect = scr_tune_picker_make_rect(search_rect.x2 + 8, controls_y1, sort_rect.x1 - 8, controls_y2);

    var filter_y1 = controls_y2 + 4;
    var filter_y2 = filter_y1 + control_h;
    var filter_area_left = bounds.x1 + pad;
    var filter_area_w = bounds.w - (pad * 2);
    var rhythm_group_w = floor(filter_area_w * 0.38);
    var filter_prev_rect = scr_tune_picker_make_rect(filter_area_left, filter_y1, filter_area_left + arrow_w, filter_y2);
    var filter_value_rect = scr_tune_picker_make_rect(filter_prev_rect.x2 + 4, filter_y1, filter_area_left + rhythm_group_w - arrow_w - 4, filter_y2);
    var filter_next_rect = scr_tune_picker_make_rect(filter_area_left + rhythm_group_w - arrow_w, filter_y1, filter_area_left + rhythm_group_w, filter_y2);
    var category_rect = scr_tune_picker_make_rect(filter_area_left + rhythm_group_w + 8, filter_y1, filter_area_left + floor(filter_area_w * 0.72), filter_y2);
    var meter_rect = scr_tune_picker_make_rect(category_rect.x2 + 8, filter_y1, bounds.x2 - pad, filter_y2);

    var list_rect = scr_tune_picker_make_rect(bounds.x1 + pad, filter_y2 + control_gap, bounds.x2 - pad, bounds.y2 - 4);
    var scrollbar_rect = scr_tune_picker_make_rect(list_rect.x2 - 14, list_rect.y1, list_rect.x2, list_rect.y2);
    var rows_rect = scr_tune_picker_make_rect(list_rect.x1, list_rect.y1, scrollbar_rect.x1 - 6, list_rect.y2);

    var visible_rows = max(1, floor((rows_rect.h + row_gap) / (row_h + row_gap)));

    // Keep the results list and detail pane side by side; Sets keeps its existing wider editor pane.
    var view_mode = string(scr_tune_picker_get_instance_var(picker, "view_mode", "tunes"));
    var right_pane_rect = undefined;
    if (view_mode == "sets" || view_mode == "tunes") {
        var pane_gap   = 8;
        var left_ratio = (view_mode == "sets") ? 0.55 : 0.42;
        var left_w     = floor(list_rect.w * left_ratio) - floor(pane_gap * 0.5);
        var right_x1   = list_rect.x1 + left_w + pane_gap;
        right_pane_rect = scr_tune_picker_make_rect(right_x1, list_rect.y1, list_rect.x2, list_rect.y2);
        var left_list_rect = scr_tune_picker_make_rect(list_rect.x1, list_rect.y1, list_rect.x1 + left_w, list_rect.y2);
        scrollbar_rect = scr_tune_picker_make_rect(left_list_rect.x2 - 14, left_list_rect.y1, left_list_rect.x2, left_list_rect.y2);
        rows_rect      = scr_tune_picker_make_rect(left_list_rect.x1, left_list_rect.y1, scrollbar_rect.x1 - 6, left_list_rect.y2);
        visible_rows   = max(1, floor((rows_rect.h + row_gap) / (row_h + row_gap)));
    }
    var candidate_rect = undefined;
    var import_rect = undefined;
    if (view_mode == "tunes") {
        var left_x1 = list_rect.x1;
        var left_x2 = rows_rect.x2 + 20;
        var browser_w = left_x2 - left_x1;
        var gap = 4;
        var usable_w = browser_w - gap * 3;
        var search_w = floor(usable_w * 0.35);
        var sort_w_tune = floor(usable_w * 0.23);
        var sets_w = floor(usable_w * 0.15);
        search_rect = scr_tune_picker_make_rect(left_x1, controls_y1, left_x1 + search_w, controls_y2);
        sort_rect = scr_tune_picker_make_rect(search_rect.x2 + gap, controls_y1, search_rect.x2 + gap + sort_w_tune, controls_y2);
        sets_rect = scr_tune_picker_make_rect(sort_rect.x2 + gap, controls_y1, sort_rect.x2 + gap + sets_w, controls_y2);
        import_rect = scr_tune_picker_make_rect(sets_rect.x2 + gap, controls_y1, left_x2, controls_y2);

        var group_w = floor((browser_w - gap * 2) / 3);
        var tune_arrow_w = min(arrow_w, floor(group_w * 0.18));
        filter_prev_rect = scr_tune_picker_make_rect(left_x1, filter_y1, left_x1 + tune_arrow_w, filter_y2);
        filter_next_rect = scr_tune_picker_make_rect(left_x1 + group_w - tune_arrow_w, filter_y1, left_x1 + group_w, filter_y2);
        filter_value_rect = scr_tune_picker_make_rect(filter_prev_rect.x2 + 2, filter_y1, filter_next_rect.x1 - 2, filter_y2);
        category_rect = scr_tune_picker_make_rect(left_x1 + group_w + gap, filter_y1, left_x1 + group_w * 2 + gap, filter_y2);
        meter_rect = scr_tune_picker_make_rect(category_rect.x2 + gap, filter_y1, left_x2, filter_y2);

        var list_top = filter_y2 + control_gap;
        reload_rect = scr_tune_picker_make_rect(left_x2 - 24, list_top, left_x2, list_top + 24);
        info_rect = scr_tune_picker_make_rect(left_x1, list_top, reload_rect.x1 - 4, list_top + 24);
        list_top += 28;
        var candidate = scr_tune_picker_get_instance_var(picker, "candidate_data", {});
        if (string(scr_tune_struct_get(candidate, "status", "")) == "ready") {
            candidate_rect = scr_tune_picker_make_rect(left_x1, list_top, left_x2, list_top + row_h);
            list_top += row_h + row_gap;
        }
        scrollbar_rect = scr_tune_picker_make_rect(left_x2 - 14, list_top, left_x2, list_rect.y2);
        rows_rect = scr_tune_picker_make_rect(left_x1, list_top, scrollbar_rect.x1 - 6, list_rect.y2);
        visible_rows = max(1, floor((rows_rect.h + row_gap) / (row_h + row_gap)));
        right_pane_rect = scr_tune_picker_make_rect(right_pane_rect.x1, controls_y1, right_pane_rect.x2, list_rect.y2);
        control_scale = 0.44;
    }
    scr_tune_picker_set_instance_var(picker, "view_row_height", row_h);
    scr_tune_picker_set_instance_var(picker, "view_row_gap", row_gap);
    scr_tune_picker_set_instance_var(picker, "view_visible_rows", visible_rows);
    scr_tune_picker_set_instance_var(picker, "view_layout", {
        bounds: bounds,
        filter_prev_rect: filter_prev_rect,
        filter_value_rect: filter_value_rect,
        filter_next_rect: filter_next_rect,
        search_rect: search_rect,
        category_rect: category_rect,
        meter_rect: meter_rect,
        sort_rect: sort_rect,
        sets_rect: sets_rect,
        reload_rect: reload_rect,
        info_rect: info_rect,
        import_rect: import_rect,
        candidate_rect: candidate_rect,
        list_rect: list_rect,
        rows_rect: rows_rect,
        scrollbar_rect: scrollbar_rect,
        right_pane_rect: right_pane_rect,
        view_mode: view_mode,
        control_scale: control_scale,
        info_scale: info_scale,
        title_scale: title_scale,
        meta_scale: meta_scale,
        title_text_h: title_text_h,
        meta_text_h: meta_text_h,
        row_pad_top: row_pad_top,
        row_line_gap: row_line_gap,
        row_pad_bottom: row_pad_bottom,
        row_split_ratio: row_split_ratio,
        meta_column_ratios: meta_column_ratios,
        row_height: row_h,
        row_gap: row_gap,
        visible_rows: visible_rows
    });

    return true;
}

/// @function scr_tune_picker_draw_box(_rect, _sprite, _hovered, _selected, _outline)
/// @description Draw a background sprite stretched to a rect, with optional hover/selected tinting and outline.
/// @param {struct} _rect  Rectangle struct from scr_tune_picker_make_rect
/// @param _sprite  Sprite asset to draw as background
/// @param {bool} _hovered  Apply hover colour tint if true
/// @param {bool} _selected  Apply selected colour tint if true
/// @param {bool} _outline  Draw border outline if true
function scr_tune_picker_draw_box(_rect, _sprite, _hovered = false, _selected = false, _outline = true)
{
    if (!is_struct(_rect) || _rect.w <= 0 || _rect.h <= 0) return;

    var border_col = make_color_rgb(122, 125, 127);
    var border_alpha = (160 / 255);
    var selection_col = make_color_rgb(124, 197, 118);

    draw_set_alpha(1);
    draw_set_color(c_white);

    if (!is_undefined(_sprite) && _sprite != noone) {
        draw_sprite_stretched(_sprite, 0, _rect.x1, _rect.y1, _rect.w, _rect.h);
    } else {
        // Custom fill scales cleanly for two-line rows unlike 1-line sprite assets.
        draw_set_alpha(0.92);
        draw_set_color(make_color_rgb(39, 44, 56));
        draw_rectangle(_rect.x1, _rect.y1, _rect.x2, _rect.y2, false);
        draw_set_alpha(1);
        draw_set_color(c_white);
    }

    if (_selected) {
        draw_set_alpha(0.16);
        draw_set_color(selection_col);
        draw_rectangle(_rect.x1, _rect.y1, _rect.x2, _rect.y2, false);
    }
    else if (_hovered) {
        draw_set_alpha(0.10);
        draw_set_color(border_col);
        draw_rectangle(_rect.x1, _rect.y1, _rect.x2, _rect.y2, false);
    }

    if (_outline) {
        draw_set_alpha(border_alpha);
        draw_set_color(border_col);
        draw_rectangle(_rect.x1, _rect.y1, _rect.x2, _rect.y2, true);
        draw_set_alpha(1);
    }

    draw_set_color(c_white);
}

    /// @function scr_tune_workbench_read_text(_path)
    /// @description Read a UTF-8 text artifact line-by-line for the read-only detail views.
    /// @param {string} _path File path.
    /// @returns {string} File contents, or "" when the file is unavailable.
    /// @reads file at _path
    /// @writes none
    /// @objects none
    /// @callers scr_tune_workbench_detail_prepare
    function scr_tune_workbench_read_text(_path)
    {
        if (!file_exists(_path)) return "";
        var _file = file_text_open_read(_path);
        if (_file < 0) return "";
        var _text = "";
        while (!file_text_eof(_file)) {
            _text += file_text_read_string(_file);
            if (!file_text_eof(_file)) _text += "\n";
            file_text_readln(_file);
        }
        file_text_close(_file);
        return _text;
    }

    /// @function scr_tune_workbench_detail_prepare(_entry)
    /// @description Cache tune artifacts and selected-part Score sprites, gating candidate Score on completed rendering.
    /// @param {struct} _entry Selected tune library row or candidate placeholder.
    /// @returns {bool} True when the tune identity is cached.
    /// @reads tune manifests, compiled data, raw/prepared ABC, score assets, candidate render state and part, global.selected_player_tune_channel.
    /// @writes selected obj_tune_picker detail cache and preview sprites.
    /// @objects obj_tune_picker (read+write)
    /// @callers scr_tune_workbench_draw_details
    function scr_tune_workbench_detail_prepare(_entry)
    {
        var _picker = instance_find(obj_tune_picker, 0);
        if (_picker == noone || !is_struct(_entry)) return false;
        var _candidate_active = bool(scr_tune_picker_get_instance_var(_picker, "candidate_active", false));
        var _candidate = _candidate_active ? scr_tune_picker_get_instance_var(_picker, "candidate_data", {}) : {};
        var _channel = _candidate_active
            ? scr_tune_picker_get_instance_var(_picker, "candidate_part_channel", -1)
            : scr_tune_picker_get_selected_part_channel();
        if (_candidate_active && scr_tune_picker_find_part_index(_entry, _channel) < 0) {
            var _candidate_channels = scr_tune_picker_get_entry_part_channels(_entry);
            _channel = _candidate_channels[0];
            scr_tune_picker_set_instance_var(_picker, "candidate_part_channel", _channel);
        }
        var _cache_key = _candidate_active
            ? "candidate|" + string(scr_tune_struct_get(_candidate, "revision", "")) + "|" + string(_channel)
            : string(scr_tune_struct_get(_entry, "source", "workspace"))
                + "|" + string(scr_tune_struct_get(_entry, "filename", "")) + "|" + string(_channel);
        if (string(scr_tune_picker_get_instance_var(_picker, "detail_cache_uid", "")) == _cache_key) return true;

        var _old_sprites = scr_tune_picker_get_instance_var(_picker, "detail_score_sprites", []);
        for (var _old_i = 0; _old_i < array_length(_old_sprites); _old_i++) {
            if (sprite_exists(_old_sprites[_old_i])) sprite_delete(_old_sprites[_old_i]);
        }

        var _artifact = "";
        var _dir = "";
        var _manifest = undefined;
        var _compiled = undefined;
        var _raw_abc = "";
        var _prepared_abc = "";
        if (_candidate_active) {
            _compiled = bool(scr_tune_struct_get(_candidate, "compiled_ok", false)) ? _candidate.compiled : undefined;
            _raw_abc = string(scr_tune_struct_get(_candidate, "raw", ""));
            _prepared_abc = string(scr_tune_struct_get(_candidate, "prepared", ""));
            _artifact = string(scr_tune_struct_get(_candidate, "compiled_path", ""));
            if (_artifact != "") {
                _dir = scr_tune_load_manifest_dir_from_artifact(_artifact);
                try {
                    _manifest = tune_manifest_read(_dir);
                } catch (_manifest_error) {
                    show_debug_message("[TUNE-WORKBENCH] Cannot read candidate manifest: " + string(_manifest_error));
                }
                if (!is_struct(_manifest)) {
                    show_debug_message("[TUNE-WORKBENCH] Candidate manifest is unavailable: " + _dir);
                }
            }
        } else {
            var _source = string(scr_tune_struct_get(_entry, "source", "workspace"));
            var _root = scr_path(_source == "builtin" ? "tunes_builtin" : "tunes");
            _artifact = _root + string(scr_tune_struct_get(_entry, "filename", ""));
            _dir = scr_tune_load_manifest_dir_from_artifact(_artifact);
            _manifest = tune_manifest_read(_dir);
            _compiled = scr_tune_parse_json_file(_artifact);
            if (is_struct(_manifest)) {
                var _source_info = scr_tune_struct_get(_manifest, "source", {});
                var _abc_name = string(scr_tune_struct_get(_source_info, "abc", ""));
                if (_abc_name != "") _raw_abc = scr_tune_workbench_read_text(_dir + _abc_name);
                _prepared_abc = scr_tune_workbench_read_text(_dir + "prepared.abc");
            }
        }

        var _score_manifest = undefined;
        var _score_error = "";
        var _score_dir = _dir + "score/";
        var _render = _candidate_active ? _candidate[$ "render"] : undefined;
        var _score_available = !_candidate_active || (is_struct(_render) && _render.status == "ready");
        if (_candidate_active && !_score_available && is_struct(_render)) {
            _score_error = string(_render[$ "message"] ?? "Score is not available.");
        }
        if (_artifact != "" && _score_available) {
            try {
                _score_manifest = scr_score_manifest_read(_artifact, _channel);
                if (is_struct(_score_manifest)) {
                    var _score_source = scr_score_manifest_resolve_source(_score_manifest, _channel);
                    _score_manifest = _score_source.manifest;
                    var _score_subdir = string(scr_tune_struct_get(_score_manifest, "score_subdir", ""));
                    if (_score_subdir != "") _score_dir += _score_subdir;
                    var _selected_group = scr_tune_struct_get(_score_source, "selected_group", undefined);
                    if (is_struct(_selected_group)) {
                        var _group_subdir = string(scr_tune_struct_get(_selected_group, "subdir", ""));
                        if (_group_subdir != "") {
                            if (string_copy(_group_subdir, string_length(_group_subdir), 1) != "/") _group_subdir += "/";
                            _score_dir += _group_subdir;
                        }
                    }
                } else if (_candidate_active) {
                    var _voice_entry = voice_registry_entry_for_channel(_channel);
                    var _voice_name = is_struct(_voice_entry) ? string(_voice_entry.voice) : "pipes_melody";
                    if (file_exists(_score_dir + _voice_name + "/score_images.json")
                        || file_exists(_score_dir + "pipes_melody/score_images.json")
                        || file_exists(_score_dir + "score_images.json")) {
                        _score_error = "Score manifest has no valid image list.";
                    }
                }
            } catch (_score_exception) {
                show_debug_message("[TUNE-WORKBENCH] Invalid score manifest: " + string(_score_exception));
                _score_manifest = undefined;
                _score_error = "Score manifest is invalid; see debug output.";
            }
        }

        var _sprites = [];
        var _images = is_struct(_score_manifest) ? scr_tune_struct_get(_score_manifest, "images", []) : [];
        if (is_array(_images)) {
            for (var _image_i = 0; _image_i < array_length(_images); _image_i++) {
                if (!is_string(_images[_image_i]) || string_trim(_images[_image_i]) == "") {
                    _score_error = "Score manifest contains an invalid image entry.";
                    array_push(_sprites, noone);
                    continue;
                }
                var _image_path = _score_dir + string(_images[_image_i]);
                if (!file_exists(_image_path)) {
                    _score_error = "Score manifest references a missing image.";
                    array_push(_sprites, noone);
                    continue;
                }
                var _sprite = sprite_add(_image_path, 1, false, false, 0, 0);
                if (sprite_exists(_sprite)) {
                    array_push(_sprites, _sprite);
                } else {
                    _score_error = "A score image could not be loaded.";
                    array_push(_sprites, noone);
                }
            }
        } else if (is_struct(_score_manifest)) {
            _score_error = "Score image list is malformed.";
        }
        if (!is_struct(_score_manifest) && _score_error == "") _score_error = "No score image manifest is available.";
        else if (array_length(_sprites) == 0 && _score_error == "") _score_error = "The selected score manifest has no image pages.";

        scr_tune_picker_set_instance_var(_picker, "detail_cache_uid", _cache_key);
        scr_tune_picker_set_instance_var(_picker, "detail_manifest", _manifest);
        scr_tune_picker_set_instance_var(_picker, "detail_compiled", _compiled);
        scr_tune_picker_set_instance_var(_picker, "detail_raw_abc", _raw_abc);
        scr_tune_picker_set_instance_var(_picker, "detail_prepared_abc", _prepared_abc);
        scr_tune_picker_set_instance_var(_picker, "detail_score_manifest", _score_manifest);
        scr_tune_picker_set_instance_var(_picker, "detail_score_dir", _score_dir);
        scr_tune_picker_set_instance_var(_picker, "detail_score_sprites", _sprites);
        scr_tune_picker_set_instance_var(_picker, "detail_score_error", _score_error);
        return true;
    }

    /// @function scr_tune_workbench_get_player_settings(_entry)
    /// @description Resolve displayed player-specific BPM, Swing, and grace values without changing runtime settings.
    /// @param {struct} _entry Tune library row.
    /// @returns {struct} Values and preference-presence flag.
    /// @reads global.player_tune_overrides
    /// @writes global.player_tune_overrides and current player's tune_overrides.json if a legacy key is migrated.
    /// @objects none
    /// @callers scr_tune_workbench_draw_details, scr_tune_workbench_handle_detail_click, scr_tune_workbench_preview_play
    function scr_tune_workbench_get_player_settings(_entry)
    {
        var _values = {
            bpm: max(1, real(scr_tune_struct_get(_entry, "tempo_default", 120))),
            swing_mult: 0,
            gracenote_override_ms: 0,
            has_player_override: false
        };
        var _resolver = asset_get_index("scoring_tune_overrides_resolve_for_tune");
        if (script_exists(_resolver)) {
            var _override = script_execute(
                _resolver,
                string(scr_tune_struct_get(_entry, "filename", "")),
                string(scr_tune_struct_get(_entry, "tune_uid", ""))
            );
            if (is_struct(_override)) {
                _values.has_player_override = true;
                _values.bpm = max(1, real(scr_tune_struct_get(_override, "bpm", _values.bpm)));
                _values.swing_mult = max(0, real(scr_tune_struct_get(_override, "swing_mult", 0)));
                _values.gracenote_override_ms = max(0, real(scr_tune_struct_get(_override, "gracenote_override_ms", 0)));
            }
        }
        return _values;
    }

/// @function scr_tune_workbench_preview_is_active()
/// @description Query the picker-owned audio transport without creating gameplay state.
/// @returns {bool} Whether Workbench audio preview is running.
/// @reads global.tune_picker.audio_preview
/// @writes none
/// @objects obj_tune_picker (read)
/// @callers MIDI_process_messages, scr_tune_workbench_preview_step
function scr_tune_workbench_preview_is_active() {
    return variable_global_exists("tune_picker") && instance_exists(global.tune_picker)
        && variable_instance_exists(global.tune_picker, "audio_preview")
        && global.tune_picker.audio_preview.active;
}

/// @function scr_tune_workbench_preview_block_reason()
/// @description Check audio exclusivity without initializing or changing gameplay/calibration state.
/// @returns {string} Blocking reason, or an empty string.
/// @reads global.tune_scheduler_active, global.timeline_state, global.timing_calibration, UI window visibility
/// @writes none
/// @objects RoomUI layers (read)
/// @callers scr_tune_workbench_preview_play, scr_tune_workbench_preview_step
function scr_tune_workbench_preview_block_reason() {
    if ((variable_global_exists("tune_scheduler_active") && global.tune_scheduler_active)
        || gv_is_live_playback()) {
        return "Stop gameplay before starting audio preview.";
    }
    if (ui_window_is_open("calibration_window_layer") || ui_window_is_open("settings_window_layer")) {
        return "Close MIDI settings or calibration before starting audio preview.";
    }
    if (variable_global_exists("timing_calibration")) {
        var _cal = global.timing_calibration;
        if (bool(scr_tune_struct_get(_cal, "active", false))) return "Calibration is using the audio output.";
        var _keys = ["calibration_session", "calibration_preview", "midi_loopback", "external_audio_loopback"];
        for (var _i = 0; _i < array_length(_keys); _i++) {
            var _state = scr_tune_struct_get(_cal, _keys[_i], {});
            if (bool(scr_tune_struct_get(_state, "active", false))
                || bool(scr_tune_struct_get(_state, "loop_active", false))) return "Calibration is using the audio output.";
        }
    }
    return "";
}

/// @function scr_tune_workbench_preview_stop(_picker, _message, _error)
/// @description Release preview-owned notes while retaining the shared MIDI output.
/// @param {instance} _picker Owning picker, including during its CleanUp event.
/// @param {string} [_message] Visible completion, stop or error message.
/// @param {bool} [_error] Also report this failure to debug output.
/// @returns {undefined}
/// @reads picker audio_preview, MIDI output identity, global.midi_input_device
/// @writes picker audio_preview/audio_preview_message, MIDI output, pending input buffer and debug output
/// @objects obj_tune_picker (read+write)
/// @callers Workbench actions, preview play/step, picker CleanUp, UI window lifecycle, scr_settings_OK, start_play, tune_start
function scr_tune_workbench_preview_stop(_picker, _message = "Preview stopped.", _error = false) {
    if (!instance_exists(_picker) || !variable_instance_exists(_picker, "audio_preview")) return;
    var _preview = _picker.audio_preview;
    var _was_active = _preview.active;
    if (_was_active) {
        var _available = _preview.device >= 0 && _preview.device < midi_output_device_count()
            && midi_output_device_name(_preview.device) == _preview.device_name
            && midi_output_device_is_open(_preview.device);
        if (_available) {
            var _keys = variable_struct_get_names(_preview.notes);
            for (var _i = 0; _i < array_length(_keys); _i++) {
                MIDI_send_tune_note(_preview.device, _preview.notes[$ _keys[_i]]);
            }
        } else {
            _message = "Preview output was disconnected or closed; its notes could not be released.";
            _error = true;
        }
        // Do not capture buffered preview/loopback input as gameplay after Stop.
        if (variable_global_exists("midi_input_device")
            && global.midi_input_device >= 0 && global.midi_input_device < midi_input_device_count()) {
            MIDI_process_messages();
        }
        _preview.active = false;
        _preview.groups = [];
        _preview.group_index = 0;
        _preview.notes = {};
        _preview.device = -1;
    }
    if (_was_active || _error) _picker.audio_preview_message = _message;
    if (_error) show_debug_message("[TUNE-PREVIEW] " + _message);
}

/// @function scr_tune_workbench_preview_play(_picker, _entry)
/// @description Prepare all voices for isolated MIDI preview on the shared ready output.
/// @param {instance} _picker Owning picker.
/// @param {struct} _entry Selected library entry or candidate detail entry.
/// @returns {bool} Whether preview started.
/// @reads selected tune/candidate artifacts, candidate settings or player preferences, MIDI output readiness, rhythm/embellishment libraries
/// @writes picker preview state; normal loader cache refresh and legacy preference migration; MIDI output and debug output
/// @objects obj_tune_picker (read+write)
/// @callers scr_tune_workbench_handle_candidate_click
function scr_tune_workbench_preview_play(_picker, _entry) {
    if (_picker.audio_preview.active) return true;
    var _blocked = scr_tune_workbench_preview_block_reason();
    if (!ui_window_is_open("tune_window_layer")) _blocked = "Open the Tune Workbench before starting preview.";
    if (_blocked == "") _blocked = MIDI_output_readiness_reason();
    if (_blocked != "") {
        scr_tune_workbench_preview_stop(_picker, _blocked, true);
        return false;
    }
    var _candidate_active = bool(scr_tune_picker_get_instance_var(_picker, "candidate_active", false));
    var _compiled, _authored, _settings, _artifact, _events;
    try {
        if (_candidate_active) {
            if (!scr_tune_workbench_refresh_candidate(_picker)) {
                scr_tune_workbench_preview_stop(_picker, _picker.candidate_message, true);
                return false;
            }
            var _candidate = _picker.candidate_data;
            if (!bool(scr_tune_struct_get(_candidate, "ingested", false))
                || !bool(scr_tune_struct_get(_candidate, "compiled_ok", false))) {
                scr_tune_workbench_preview_stop(_picker, "Candidate ingestion must succeed before audio preview.", true);
                return false;
            }
            _compiled = _candidate.compiled;
            _artifact = _candidate.compiled_path;
            var _manifest = tune_manifest_read(scr_tune_load_manifest_dir_from_artifact(_artifact));
            if (!is_struct(_manifest)) {
                scr_tune_workbench_preview_stop(_picker, "Candidate manifest is unavailable for audio preview.", true);
                return false;
            }
            _authored = scr_tune_struct_get(_manifest, "authored", {});
            _settings = _picker.candidate_preview_settings;
            if (!is_struct(_settings)) {
                scr_tune_workbench_preview_stop(_picker, "Candidate preview settings are unavailable.", true);
                return false;
            }
        } else {
            if (!is_struct(_entry)) {
                scr_tune_workbench_preview_stop(_picker, "Select a tune to audio-preview.", true);
                return false;
            }
            _artifact = scr_path(string(scr_tune_struct_get(_entry, "source", "workspace")) == "builtin" ? "tunes_builtin" : "tunes")
                + string(scr_tune_struct_get(_entry, "filename", ""));
            var _loaded = scr_tune_load_manifest_struct(_artifact);
            if (!_loaded.ok) {
                tune_diagnostics_log(_loaded.diagnostics, "[TUNE-PREVIEW]");
                scr_tune_workbench_preview_stop(_picker, "Tune could not be loaded for preview; see debug output.", true);
                return false;
            }
            _compiled = _loaded.tune_data.compiled;
            _authored = _loaded.tune_data.authored;
            _settings = scr_tune_workbench_get_player_settings(_entry);
        }
        _events = run_build(_compiled, run_build_single_config(_authored, _settings));
    } catch (_load_error) {
        scr_tune_workbench_preview_stop(_picker, "Preview preparation failed: " + string(_load_error), true);
        return false;
    }
    if (!is_array(_events) || array_length(_events) == 0) {
        scr_tune_workbench_preview_stop(_picker, "Musical processing produced no preview events.", true);
        return false;
    }
    var _first_ms = 0;
    var _previous_ms = undefined;
    var _note_count = 0;
    for (var _i = 0; _i < array_length(_events); _i++) {
        var _ev = _events[_i];
        if (!is_struct(_ev) || !is_real(_ev[$ "time"]) || is_nan(_ev.time) || is_infinity(_ev.time)
            || (!is_undefined(_previous_ms) && _ev.time < _previous_ms) || !is_string(_ev[$ "type"])
            || (_ev.type != "marker" && _ev.type != "note_on" && _ev.type != "note_off")) {
            scr_tune_workbench_preview_stop(_picker, "Musical processing produced invalid or unordered preview events.", true);
            return false;
        }
        _previous_ms = _ev.time;
        _first_ms = min(_first_ms, _ev.time);
        if (_ev.type == "marker") continue;
        if (!is_real(_ev[$ "channel"]) || _ev.channel < 0 || _ev.channel > 15 || floor(_ev.channel) != _ev.channel
            || !is_real(_ev[$ "note"]) || _ev.note < 0 || _ev.note > 127 || floor(_ev.note) != _ev.note
            || !is_real(_ev[$ "velocity"]) || _ev.velocity < 0 || _ev.velocity > 127 || floor(_ev.velocity) != _ev.velocity) {
            scr_tune_workbench_preview_stop(_picker, "Musical processing produced an invalid MIDI note.", true);
            return false;
        }
        if (_ev.type == "note_on" && _ev.velocity > 0) _note_count++;
    }
    if (_note_count == 0) {
        scr_tune_workbench_preview_stop(_picker, "This tune has no sounding notes to preview.", true);
        return false;
    }
    // Move the entire run together so negative-time leading ornaments remain audible.
    for (var _i = 0; _i < array_length(_events); _i++) _events[_i].time -= _first_ms;

    _blocked = MIDI_output_readiness_reason();
    if (_blocked != "") {
        scr_tune_workbench_preview_stop(_picker, _blocked, true);
        return false;
    }
    var _device = global.midi_output_readiness.device;
    var _groups = tune_group_events_by_timestamp(_events);
    _picker.audio_preview = {
        active: true, groups: _groups, group_index: 0,
        start_ms: get_timer() * 0.001, device: _device, device_name: midi_output_device_name(_device),
        notes: {}, candidate: _candidate_active, artifact: _artifact,
        part_channel: _candidate_active ? _picker.candidate_part_channel : _picker.selected_part_channel
    };
    _picker.audio_preview_message = "Playing all voices at " + string(_settings.bpm) + " BPM.";
    return true;
}

/// @function scr_tune_workbench_preview_step()
/// @description Dispatch preview groups using a private clock and cursor while the shared output remains ready.
/// @returns {undefined}
/// @reads picker preview/source/part, MIDI device identity, gameplay/calibration exclusivity, UI visibility
/// @writes picker audio_preview/audio_preview_message, MIDI output and debug output
/// @objects obj_tune_picker (read+write)
/// @callers obj_game_controller Begin Step
function scr_tune_workbench_preview_step() {
    if (!scr_tune_workbench_preview_is_active()) return;
    var _picker = global.tune_picker;
    var _preview = _picker.audio_preview;
    if (!ui_window_is_open("tune_window_layer") || _picker.view_mode != "tunes") {
        scr_tune_workbench_preview_stop(_picker);
        return;
    }
    var _blocked = scr_tune_workbench_preview_block_reason();
    if (_blocked != "") {
        scr_tune_workbench_preview_stop(_picker, _blocked, true);
        return;
    }
    var _candidate_active = _picker.candidate_active;
    var _entry = scr_tune_picker_get_selected_entry();
    var _artifact = _candidate_active ? string(scr_tune_struct_get(_picker.candidate_data, "compiled_path", ""))
        : scr_path(string(scr_tune_struct_get(_entry, "source", "workspace")) == "builtin" ? "tunes_builtin" : "tunes")
            + string(scr_tune_struct_get(_entry, "filename", ""));
    var _part = _candidate_active ? _picker.candidate_part_channel : _picker.selected_part_channel;
    if (_candidate_active != _preview.candidate || _artifact != _preview.artifact || _part != _preview.part_channel) {
        scr_tune_workbench_preview_stop(_picker);
        return;
    }
    if (MIDI_output_readiness_reason() != "" || global.midi_output_device != _preview.device || _preview.device >= midi_output_device_count()
        || midi_output_device_name(_preview.device) != _preview.device_name || !midi_output_device_is_open(_preview.device)) {
        scr_tune_workbench_preview_stop(_picker, "Preview stopped because the MIDI output changed or became unavailable.", true);
        return;
    }
    var _elapsed = get_timer() * 0.001 - _preview.start_ms;
    var _dispatched = 0;
    while (_preview.group_index < array_length(_preview.groups) && _dispatched < 32) {
        var _group = _preview.groups[_preview.group_index];
        if (_group.time > _elapsed) break;
        for (var _i = 0; _i < _group.ordered_count; _i++) {
            var _ev = _group.ordered_events[_i];
            if (_ev.type == "marker") continue;
            MIDI_send_tune_note(_preview.device, _ev);
            var _key = string(_ev.channel) + "|" + string(_ev.note);
            if (_ev.type == "note_on" && _ev.velocity > 0) {
                _preview.notes[$ _key] = { type: "note_off", channel: _ev.channel, note: _ev.note, velocity: 0 };
            } else if (variable_struct_exists(_preview.notes, _key)) {
                variable_struct_remove(_preview.notes, _key);
            }
        }
        _preview.group_index++;
        _dispatched++;
    }
    if (_preview.group_index >= array_length(_preview.groups)) scr_tune_workbench_preview_stop(_picker, "Preview finished.");
}

    /// @function scr_tune_workbench_wrap_line(_text, _max_width, _scale, _font)
    /// @description Wrap a display-only line without removing or changing any source characters.
    /// @param {string} _text Source line.
    /// @param {real} _max_width Available rendered width.
    /// @param {real} _scale Text scale.
    /// @param {asset.GMFont} [_font] Font used for measurement and subsequent drawing.
    /// @returns {array} Ordered display fragments whose concatenation equals the source line.
    /// @reads none
    /// @writes none
    /// @objects none
    /// @callers scr_tune_workbench_draw_details
    function scr_tune_workbench_wrap_line(_text, _max_width, _scale, _font = fnt_button)
    {
        var _source = string(_text);
        var _parts = [];
        var _fragment = "";
        var _width = max(1, real(_max_width));
        var _text_scale = max(0.05, real(_scale));
        draw_set_font(_font);
        for (var _i = 1; _i <= string_length(_source); _i++) {
            var _character = string_char_at(_source, _i);
            var _candidate = _fragment + _character;
            if (_fragment != "" && string_width(_candidate) * _text_scale > _width) {
                array_push(_parts, _fragment);
                _fragment = _character;
            } else {
                _fragment = _candidate;
            }
        }
        if (_fragment != "" || array_length(_parts) == 0) array_push(_parts, _fragment);
        return _parts;
    }

    /// @function scr_tune_workbench_build_musical_lines(_abc, _bars)
    /// @description Associate written Structure bars with prepared-ABC musical lines without changing bar semantics.
    /// @param {string} _abc Prepared ABC text whose line breaks define musical grouping.
    /// @param {array} _bars Compiled written-bar spans.
    /// @returns {struct} Line groups and an explicit diagnostic for any unmatched mapping.
    /// @reads abc_tokenize, abc_line_is_header
    /// @writes none
    /// @objects none
    /// @callers scr_tune_workbench_draw_details
    function scr_tune_workbench_build_musical_lines(_abc, _bars)
    {
        var _groups = [];
        var _source = string_replace_all(string_replace_all(string(_abc), "\r\n", "\n"), "\r", "\n");
        var _source_lines = string_split(_source, "\n");
        var _bar_index = 0;
        var _section_pending = false;
        var _mapping_problem = false;

        for (var _li = 0; _li < array_length(_source_lines); _li++) {
            var _line_text = string_trim(string(_source_lines[_li]));
            if (_line_text == "" || string_char_at(_line_text, 1) == "%") {
                if (array_length(_groups) > 0) _section_pending = true;
                continue;
            }
            if (abc_line_is_header(_line_text)) {
                if (string_lower(string_copy(_line_text, 1, 2)) == "p:") _section_pending = true;
                continue;
            }
            var _comment_pos = string_pos("%", _line_text);
            if (_comment_pos > 0) _line_text = string_copy(_line_text, 1, _comment_pos - 1);
            if (string_trim(_line_text) == "") continue;

            var _tokens = abc_tokenize(_line_text);
            var _completed_bars = 0;
            var _segment_has_content = false;
            for (var _ti = 0; _ti < array_length(_tokens); _ti++) {
                var _token_type = string(scr_tune_struct_get(_tokens[_ti], "type", ""));
                var _is_boundary = _token_type == "bar"
                    || _token_type == "double_bar"
                    || _token_type == "end_bar"
                    || _token_type == "start_bar";
                if (_is_boundary) {
                    if (_segment_has_content) {
                        _completed_bars++;
                        _segment_has_content = false;
                    }
                } else {
                    _segment_has_content = true;
                }
            }
            if (_segment_has_content) _completed_bars++;
            if (_completed_bars <= 0) continue;

            var _group = {
                source_line: _li,
                section_before: _section_pending,
                bars: []
            };
            _section_pending = false;
            for (var _bi = 0; _bi < _completed_bars; _bi++) {
                if (_bar_index >= array_length(_bars)) {
                    _mapping_problem = true;
                    break;
                }
                array_push(_group.bars, _bar_index);
                _bar_index++;
            }
            if (array_length(_group.bars) > 0) array_push(_groups, _group);
        }

        if (_bar_index < array_length(_bars)) {
            var _unmapped = { source_line: -1, section_before: false, bars: [] };
            while (_bar_index < array_length(_bars)) {
                array_push(_unmapped.bars, _bar_index);
                _bar_index++;
            }
            array_push(_groups, _unmapped);
            _mapping_problem = true;
        }

        return {
            lines: _groups,
            mapping_problem: _mapping_problem,
            mapped_bar_count: min(_bar_index, array_length(_bars)),
            total_bar_count: array_length(_bars)
        };
    }

    /// @function scr_tune_workbench_draw_detail_scrollbar(_viewport, _total_rows, _visible_rows, _offset, _gui_x, _gui_y)
    /// @description Draw an indexed detail-view scrollbar with functional step controls and track paging.
    /// @param {struct} _viewport Content viewport rectangle.
    /// @param {real} _total_rows Total scrollable rows.
    /// @param {real} _visible_rows Rows visible in the viewport.
    /// @param {real} _offset Current shared detail scroll offset.
    /// @param {real} _gui_x Pointer x in GUI coordinates.
    /// @param {real} _gui_y Pointer y in GUI coordinates.
    /// @returns {real} Clamped current scroll offset.
    /// @reads none
    /// @writes picker detail scrollbar hitboxes and detail_scroll_max.
    /// @objects obj_tune_picker
    /// @callers scr_tune_workbench_draw_details
    function scr_tune_workbench_draw_detail_scrollbar(_viewport, _total_rows, _visible_rows, _offset, _gui_x, _gui_y)
    {
        var _picker = instance_find(obj_tune_picker, 0);
        if (_picker == noone || !is_struct(_viewport)) return 0;
        var _total = max(0, floor(real(_total_rows)));
        var _visible = max(1, floor(real(_visible_rows)));
        var _max_scroll = max(0, _total - _visible);
        var _scroll = clamp(floor(real(_offset)), 0, _max_scroll);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", _max_scroll);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_up_rect", undefined);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_down_rect", undefined);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_track_rect", undefined);
        if (_max_scroll <= 0) return _scroll;

        var _x1 = real(_viewport.x2) + 2;
        var _x2 = real(_viewport.x2) + 18;
        var _top = real(_viewport.y1);
        var _bottom = real(_viewport.y2);
        var _button_h = min(18, max(14, floor((_bottom - _top) * 0.08)));
        var _up = scr_tune_picker_make_rect(_x1, _top, _x2, _top + _button_h);
        var _down = scr_tune_picker_make_rect(_x1, _bottom - _button_h, _x2, _bottom);
        var _track = scr_tune_picker_make_rect(_x1 + 2, _up.y2 + 2, _x2 - 2, _down.y1 - 2);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_up_rect", _up);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_down_rect", _down);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_track_rect", _track);
        scr_tune_picker_draw_box(_track, spr_cell_dark, scr_tune_picker_rect_contains(_track, _gui_x, _gui_y), false);
        scr_tune_picker_draw_box(_up, spr_cell_dark, scr_tune_picker_rect_contains(_up, _gui_x, _gui_y), false);
        scr_tune_picker_draw_box(_down, spr_cell_dark, scr_tune_picker_rect_contains(_down, _gui_x, _gui_y), false);
        scr_tune_picker_draw_center_text(_up, "^", fnt_button, c_white, 0.42);
        scr_tune_picker_draw_center_text(_down, "v", fnt_button, c_white, 0.42);

        var _track_h = max(1, real(_track.h));
        var _thumb_h = min(_track_h, max(18, floor(_track_h * _visible / max(1, _total))));
        var _thumb_y = real(_track.y1);
        if (_track_h > _thumb_h) {
            _thumb_y += floor((_track_h - _thumb_h) * (_scroll / max(1, _max_scroll)));
        }
        var _thumb = scr_tune_picker_make_rect(_track.x1, _thumb_y, _track.x2, _thumb_y + _thumb_h);
        scr_tune_picker_draw_box(_thumb, spr_cell_dark, scr_tune_picker_rect_contains(_thumb, _gui_x, _gui_y), false);
        return _scroll;
    }

    /// @function scr_tune_workbench_layout_musical_lines(_model, _bars, _viewport, _bar_height, _scroll)
    /// @description Compute duration-proportional line and measure rectangles for the Structure view.
    /// @param {struct} _model Prepared-ABC line groups from scr_tune_workbench_build_musical_lines.
    /// @param {array} _bars Compiled written-bar spans.
    /// @param {struct} _viewport Content viewport rectangle.
    /// @param {real} _bar_height Fixed height for all measure rectangles in this view.
    /// @param {real} _scroll First visible musical line.
    /// @returns {struct} Shared cell placements, visible-line count, and clamped scroll offset.
    /// @reads none
    /// @writes none
    /// @objects none
    /// @callers scr_tune_workbench_draw_details
    function scr_tune_workbench_layout_musical_lines(_model, _bars, _viewport, _bar_height, _scroll)
    {
        var _lines = is_struct(_model) ? scr_tune_struct_get(_model, "lines", []) : [];
        if (!is_array(_lines)) _lines = [];
        var _bar_h = max(24, real(_bar_height));
        var _row_step = _bar_h + 12;
        var _visible = max(1, floor(real(_viewport.h) / _row_step));
        var _max_scroll = max(0, array_length(_lines) - _visible);
        var _offset = clamp(floor(real(_scroll)), 0, _max_scroll);
        var _placements = [];
        var _section_extra = 0;
        var _width = max(1, real(_viewport.w) - 8);
        var _gap = 4;
        var _pickup_slot = min(48, floor(_width * 0.12));
        var _content_x = real(_viewport.x1) + 2;

        for (var _li = _offset; _li < min(array_length(_lines), _offset + _visible + 1); _li++) {
            var _line = _lines[_li];
            if (bool(scr_tune_struct_get(_line, "section_before", false)) && _li > _offset) _section_extra += 8;
            var _cell_y = real(_viewport.y1) + ((_li - _offset) * _row_step) + _section_extra;
            var _indices = scr_tune_struct_get(_line, "bars", []);
            if (!is_array(_indices) || array_length(_indices) <= 0) continue;

            var _first_bar = _bars[_indices[0]];
            var _first_role = string(scr_tune_struct_get(_first_bar, "role", "full"));
            var _has_leading_pickup = (_first_role == "pickup");
            var _normal_duration = 0;
            for (var _ci = 0; _ci < array_length(_indices); _ci++) {
                var _bar = _bars[_indices[_ci]];
                var _duration = max(0, real(scr_tune_struct_get(_bar, "duration_units", 0)));
                if (!(_has_leading_pickup && _ci == 0)) _normal_duration += _duration;
            }
            var _normal_count = array_length(_indices) - (_has_leading_pickup ? 1 : 0);
            var _normal_space = max(1, _width - _pickup_slot - (_gap * max(0, _normal_count - 1)));
            if (_normal_duration <= 0) _normal_duration = max(1, _normal_count);
            var _unit_scale = _normal_space / _normal_duration;
            var _cell_x = _content_x + _pickup_slot;

            for (var _ci = 0; _ci < array_length(_indices); _ci++) {
                var _bar_index = _indices[_ci];
                var _bar = _bars[_bar_index];
                var _duration = max(0, real(scr_tune_struct_get(_bar, "duration_units", 0)));
                var _cell_w = max(1, _duration * _unit_scale);
                var _cell_left = _cell_x;
                if (_has_leading_pickup && _ci == 0) {
                    _cell_w = min(max(1, _pickup_slot - _gap), max(1, _duration * _unit_scale));
                    _cell_left = _content_x + _pickup_slot - _gap - _cell_w;
                } else {
                    _cell_x += _cell_w + _gap;
                }
                array_push(_placements, {
                    bar_index: _bar_index,
                    line_index: _li,
                    rect: scr_tune_picker_make_rect(_cell_left, _cell_y, _cell_left + _cell_w, _cell_y + _bar_h)
                });
            }
        }

        return {
            placements: _placements,
            visible_lines: _visible,
            max_scroll: _max_scroll,
            scroll_offset: _offset,
            section_extra: _section_extra
        };
    }

    /// @function scr_tune_workbench_layout_score_lines(_model, _bars, _sprites, _viewport, _scroll)
    /// @description Join written score fragments at a common scale capped to 8% of usable viewport width in height, retaining ABC lines and pickup alignment.
    /// @param {struct} _model Existing prepared-ABC written-line groups.
    /// @param {array} _bars Compiled written spans in image-list order.
    /// @param {array} _sprites Selected-part sprites in image-list order; missing assets retain diagnostic space.
    /// @param {struct} _viewport Score content viewport.
    /// @param {real} _scroll First visible musical line.
    /// @returns {struct} Score placements with uniform image_scale, visible_lines, and clamped scroll_offset.
    /// @reads Loaded sprite dimensions, not manifest dimension metadata or playback mappings.
    /// @writes none
    /// @objects none
    /// @callers scr_tune_workbench_draw_details
    function scr_tune_workbench_layout_score_lines(_model, _bars, _sprites, _viewport, _scroll)
    {
        var _lines = scr_tune_struct_get(_model, "lines", []);
        var _sizes = [];
        var _max_height = 1;
        for (var _bi = 0; _bi < array_length(_bars); _bi++) {
            var _sprite = (_bi < array_length(_sprites)) ? _sprites[_bi] : noone;
            // Missing assets still occupy a labelled diagnostic slot.
            var _size = { w: 120, h: 38 };
            if (sprite_exists(_sprite)) {
                _size.w = max(1, sprite_get_width(_sprite));
                _size.h = max(1, sprite_get_height(_sprite));
            }
            array_push(_sizes, _size);
            _max_height = max(_max_height, _size.h);
        }

        var _pickup_width = 0;
        var _body_width = 0;
        for (var _li = 0; _li < array_length(_lines); _li++) {
            var _indices = scr_tune_struct_get(_lines[_li], "bars", []);
            var _line_width = 0;
            for (var _ci = 0; _ci < array_length(_indices); _ci++) {
                var _bar_index = _indices[_ci];
                var _role = string(scr_tune_struct_get(_bars[_bar_index], "role",
                    scr_tune_struct_get(_bars[_bar_index], "pickup_role", "full")));
                if (_ci == 0 && _role == "pickup") {
                    _pickup_width = max(_pickup_width, _sizes[_bar_index].w);
                } else {
                    _line_width += _sizes[_bar_index].w;
                }
            }
            _body_width = max(_body_width, _line_width);
        }

        var _available_width = max(1, real(_viewport.w) - 8);
        var _max_display_height = _available_width * 0.08;
        var _scale = min(_available_width / max(1, _pickup_width + _body_width),
            _max_display_height / _max_height);
        var _row_h = _max_height * _scale;
        var _row_step = _row_h + 12;
        // Include section spacing in the page capacity so the last line remains reachable.
        var _visible = max(1, floor(real(_viewport.h) / (_row_step + 8)));
        var _max_scroll = max(0, array_length(_lines) - _visible);
        var _offset = clamp(floor(real(_scroll)), 0, _max_scroll);
        var _placements = [];
        var _section_extra = 0;
        var _body_x = real(_viewport.x1) + 2 + (_pickup_width * _scale);
        for (var _li = _offset; _li < min(array_length(_lines), _offset + _visible + 1); _li++) {
            var _line = _lines[_li];
            if (bool(scr_tune_struct_get(_line, "section_before", false)) && _li > _offset) _section_extra += 8;
            var _y = real(_viewport.y1) + ((_li - _offset) * _row_step) + _section_extra;
            var _indices = scr_tune_struct_get(_line, "bars", []);
            var _x = _body_x;
            for (var _ci = 0; _ci < array_length(_indices); _ci++) {
                var _bar_index = _indices[_ci];
                var _role = string(scr_tune_struct_get(_bars[_bar_index], "role",
                    scr_tune_struct_get(_bars[_bar_index], "pickup_role", "full")));
                var _w = _sizes[_bar_index].w * _scale;
                var _h = _sizes[_bar_index].h * _scale;
                var _left = _x;
                if (_ci == 0 && _role == "pickup") _left = _body_x - _w;
                else _x += _w;
                // Keep subpixel bounds: rounding each fragment introduces gaps between staff lines.
                array_push(_placements, {
                    bar_index: _bar_index,
                    line_index: _li,
                    image_scale: _scale,
                    rect: { x1: _left, y1: _y, x2: _left + _w, y2: _y + _h, w: _w, h: _h }
                });
            }
        }
        return {
            placements: _placements,
            visible_lines: _visible,
            max_scroll: _max_scroll,
            scroll_offset: _offset
        };
    }

    /// @function scr_tune_workbench_detail_scissor(_rect, _enabled)
    /// @description Apply or restore a GUI-scaled GPU scissor around one detail content viewport.
    /// @param {struct} _rect GUI-space clipping rectangle.
    /// @param {bool} _enabled Enable clipping when true, otherwise disable it.
    /// @returns {bool} True when the scissor state was applied or restored.
    /// @reads GUI and game-window dimensions, current GPU scissor region.
    /// @writes GPU scissor region and picker scissor backup state.
    /// @objects obj_tune_picker
    /// @callers scr_tune_workbench_draw_details
    function scr_tune_workbench_detail_scissor(_rect, _enabled)
    {
        var _picker = instance_find(obj_tune_picker, 0);
        if (_picker == noone) return false;
        if (!_enabled) {
            if (bool(scr_tune_picker_get_instance_var(_picker, "detail_scissor_saved", false))) {
                var _previous_scissor = scr_tune_picker_get_instance_var(_picker, "detail_previous_scissor", undefined);
                if (is_struct(_previous_scissor)) gpu_set_scissor(_previous_scissor);
                scr_tune_picker_set_instance_var(_picker, "detail_scissor_saved", false);
                scr_tune_picker_set_instance_var(_picker, "detail_previous_scissor", undefined);
            }
            return true;
        }
        if (!is_struct(_rect)) return false;
        var _gui_w = max(1, display_get_gui_width());
        var _gui_h = max(1, display_get_gui_height());
        var _target_w = max(1, window_get_width());
        var _target_h = max(1, window_get_height());
        var _sx = _target_w / _gui_w;
        var _sy = _target_h / _gui_h;
        if (!bool(scr_tune_picker_get_instance_var(_picker, "detail_scissor_saved", false))) {
            scr_tune_picker_set_instance_var(_picker, "detail_previous_scissor", gpu_get_scissor());
            scr_tune_picker_set_instance_var(_picker, "detail_scissor_saved", true);
        }
        gpu_set_scissor(
            floor(real(_rect.x1) * _sx),
            floor(real(_rect.y1) * _sy),
            max(1, ceil(real(_rect.w) * _sx)),
            max(1, ceil(real(_rect.h) * _sy))
        );
        return true;
    }

    /// @function scr_tune_workbench_draw_details(_entry, _pane, _gui_x, _gui_y)
    /// @description Draw selected content and candidate render diagnostics; candidate Rhythm uses staged data and session settings.
    /// @param {struct} _entry Selected tune library row or candidate placeholder.
    /// @param {struct} _pane Detail-pane rectangle.
    /// @param {real} _gui_x GUI pointer x.
    /// @param {real} _gui_y GUI pointer y.
    /// @returns {bool} True when a detail pane was drawn.
    /// @reads tune and candidate data and preview settings, player preferences, score cache, picker view layout.
    /// @writes detail hit rectangles and Score-label state on obj_tune_picker.
    /// @objects obj_tune_picker
    /// @callers scr_tune_workbench_draw_pane
    function scr_tune_workbench_draw_details(_entry, _pane, _gui_x, _gui_y)
    {
        if (!is_struct(_pane)) return false;
        var _picker = instance_find(obj_tune_picker, 0);
        if (_picker == noone) return false;
        var _layout = scr_tune_picker_get_instance_var(_picker, "view_layout", {});
        var _normal_large = real(scr_tune_struct_get(_layout, "title_scale", 0.87));
        var _normal_small = real(scr_tune_struct_get(_layout, "meta_scale", 0.75));
        scr_tune_picker_set_instance_var(_picker, "detail_abc_toggle_rect", undefined);
        scr_tune_picker_set_instance_var(_picker, "detail_score_labels_rect", undefined);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_up_rect", undefined);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_down_rect", undefined);
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_track_rect", undefined);
        scr_tune_picker_draw_box(_pane, noone, false, false);
        var _candidate_active = bool(scr_tune_picker_get_instance_var(_picker, "candidate_active", false));
        var _tabs = ["Overview", "Structure", "Score", "Rhythm", "ABC"];
        var _tab_rects = [];
        var _tab_gap = 3;
        var _tab_y1 = real(_pane.y1) + 8;
        var _tab_y2 = _tab_y1 + 28;
        var _tab_w = floor((real(_pane.w) - 20 - (_tab_gap * (array_length(_tabs) - 1))) / array_length(_tabs));
        var _active_tab = string(scr_tune_picker_get_instance_var(_picker, "detail_tab", "Overview"));
        for (var _ti = 0; _ti < array_length(_tabs); _ti++) {
            var _tx1 = real(_pane.x1) + 10 + (_ti * (_tab_w + _tab_gap));
            var _tab_rect = scr_tune_picker_make_rect(_tx1, _tab_y1, _tx1 + _tab_w, _tab_y2);
            array_push(_tab_rects, _tab_rect);
            var _enabled = is_struct(_entry);
            var _selected = _active_tab == _tabs[_ti] || (_candidate_active && _active_tab == "Diagnostics" && _ti == 0);
            scr_tune_picker_draw_box(_tab_rect, spr_cell_dark, _enabled && scr_tune_picker_rect_contains(_tab_rect, _gui_x, _gui_y), _selected);
            scr_tune_picker_draw_center_text(_tab_rect, _tabs[_ti], fnt_button, _enabled ? c_white : c_gray, 0.44);
        }
        scr_tune_picker_set_instance_var(_picker, "detail_tab_rects", _tab_rects);
        draw_set_font(fnt_measure);

        var _content = scr_tune_picker_make_rect(real(_pane.x1) + 10, _tab_y2 + 8, real(_pane.x2) - 10, real(_pane.y2) - 10);
        if (!is_struct(_entry)) {
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", 0);
            draw_set_color(c_ltgray);
            var _empty = scr_tune_picker_fit_text_scaled("Select a tune to inspect its metadata and artifacts.", real(_content.w), _normal_small);
            scr_tune_picker_draw_text_scaled(real(_content.x1), real(_content.y1) + 8, _empty, _normal_small, _normal_small);
            return true;
        }
        scr_tune_workbench_detail_prepare(_entry);
        var _title = scr_tune_picker_get_tune_title(_entry);
        var _detail_x = real(_content.x1);
        var _detail_w = max(1, real(_content.w) - 24);
        var _settings = _candidate_active ? {} : scr_tune_workbench_get_player_settings(_entry);
        var _scroll_rows = 0;
        var _visible_rows = 1;
        var _scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(_picker, "detail_scroll_offset", 0))));

        if (_active_tab == "Diagnostics" && _candidate_active) {
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
            var _candidate = scr_tune_picker_get_instance_var(_picker, "candidate_data", {});
            var _collector = scr_tune_struct_get(_candidate, "diagnostics", {});
            var _items = scr_tune_struct_get(_collector, "items", []);
            var _diagnostic_rows = [];
            var _summary = "Candidate - not accepted; audio preview only";
            array_push(_diagnostic_rows, _summary);
            if (variable_struct_exists(_candidate, "ingested")) {
                array_push(_diagnostic_rows, bool(_candidate.ingested)
                    ? "Tune ingested." : "Ingestion did not complete.");
            }
            var _candidate_render = _candidate[$ "render"];
            if (is_struct(_candidate_render)) {
                var _render_rows = scr_tune_workbench_wrap_line(string(_candidate_render.message), _detail_w, _normal_small, fnt_measure);
                for (var _rr = 0; _rr < array_length(_render_rows); _rr++) array_push(_diagnostic_rows, _render_rows[_rr]);
            }
            array_push(_diagnostic_rows, string(scr_tune_struct_get(_candidate, "source_name", "")));
            if (!is_array(_items) || array_length(_items) == 0) array_push(_diagnostic_rows, "No diagnostics.");
            else {
                for (var _di = 0; _di < array_length(_items); _di++) {
                    var _item = _items[_di];
                    var _line = string_upper(string(_item.severity)) + " [" + string(_item.code) + "] " + string(_item.message);
                    var _wrapped = scr_tune_workbench_wrap_line(_line, _detail_w, _normal_small, fnt_measure);
                    for (var _dw = 0; _dw < array_length(_wrapped); _dw++) array_push(_diagnostic_rows, _wrapped[_dw]);
                }
            }
            var _diagnostic_h = max(20, string_height("Ag") * _normal_small + 5);
            var _diagnostic_view = scr_tune_picker_make_rect(_detail_x, real(_content.y1), real(_content.x2) - 20, real(_content.y2));
            _visible_rows = max(1, floor(real(_diagnostic_view.h) / _diagnostic_h));
            _scroll_rows = array_length(_diagnostic_rows);
            _scroll_offset = clamp(_scroll_offset, 0, max(0, _scroll_rows - _visible_rows));
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", _scroll_offset);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_page", _visible_rows);
            scr_tune_workbench_detail_scissor(_diagnostic_view, true);
            draw_set_color(c_white);
            for (var _dr = _scroll_offset; _dr < min(_scroll_rows, _scroll_offset + _visible_rows); _dr++) {
                scr_tune_picker_draw_text_scaled(_detail_x, real(_diagnostic_view.y1) + (_dr - _scroll_offset) * _diagnostic_h,
                    string(_diagnostic_rows[_dr]), _normal_small, _normal_small);
            }
            scr_tune_workbench_detail_scissor(_diagnostic_view, false);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", max(0, _scroll_rows - _visible_rows));
            scr_tune_workbench_draw_detail_scrollbar(_diagnostic_view, _scroll_rows, _visible_rows, _scroll_offset, _gui_x, _gui_y);
        } else if (_active_tab == "Overview") {
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", 0);
            var _part_rects = [];
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", _part_rects);
            scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
            scr_tune_workbench_detail_scissor(_content, true);

            var _title_scale = _normal_large;
            draw_set_font(fnt_setting);
            var _title_rows = scr_tune_workbench_wrap_line(_title, _detail_w, _title_scale, fnt_setting);
            var _y = real(_content.y1) + 3;
            for (var _ti = 0; _ti < array_length(_title_rows); _ti++) {
                scr_tune_picker_draw_text_scaled(_detail_x, _y, _title_rows[_ti], _title_scale, _title_scale);
                _y += max(16, string_height("Ag") * _title_scale + 2);
            }

            draw_set_font(fnt_measure);
            var _row_h = max(22, string_height("Ag") * _normal_small + 5);
            var _col_gap = 14;
            var _col_w = max(1, (_detail_w - _col_gap) * 0.5);
            var _overview_rows = [
                { label: "Composer", value: string(scr_tune_struct_get(_entry, "composer", "Unknown")) },
                { label: "Category", value: scr_tune_picker_format_label(scr_tune_picker_get_tune_category(_entry)) },
                { label: "Rhythm / meter", value: scr_tune_picker_format_label(scr_tune_picker_get_tune_rhythm_key(_entry))
                    + " / " + string(scr_tune_struct_get(_entry, "meter", "Unknown")) },
                { label: "Measures", value: string(scr_tune_struct_get(_entry, "measures_total", 0)) },
                { label: "Parts", value: string(scr_tune_picker_get_entry_part_count(_entry)) },
                { label: "Pickup", value: bool(scr_tune_struct_get(_entry, "has_pickup", false)) ? "Yes" : "No" },
                { label: "Score assets", value: scr_tune_picker_format_label(scr_tune_struct_get(_entry, "score_status", "unknown"))
                    + " (" + string(scr_tune_struct_get(_entry, "score_image_count", 0)) + ")" },
                { label: "Compile", value: bool(scr_tune_struct_get(_entry, "compiled_ok", false)) ? "Valid" : "Diagnostics present" }
            ];
            for (var _oi = 0; _oi < array_length(_overview_rows); _oi++) {
                var _col = _oi mod 2;
                var _row = floor(_oi / 2);
                var _cell_x = _detail_x + (_col * (_col_w + _col_gap));
                var _cell_y = _y + (_row * _row_h);
                var _cell = scr_tune_picker_make_rect(_cell_x, _cell_y, _cell_x + _col_w, _cell_y + _row_h);
                var _label = string(_overview_rows[_oi].label) + ": ";
                var _value = string(_overview_rows[_oi].value);
                var _label_width = min(_col_w * 0.44, string_width(_label) * _normal_small);
                var _value_width = max(1, _col_w - _label_width - 4);
                draw_set_color(c_ltgray);
                scr_tune_picker_draw_text_scaled(_cell.x1, _cell.y1 + 2,
                    scr_tune_picker_fit_text_scaled(_label, _label_width, _normal_small), _normal_small, _normal_small);
                draw_set_color(c_white);
                scr_tune_picker_draw_text_scaled(_cell.x1 + _label_width + 4, _cell.y1 + 2,
                    scr_tune_picker_fit_text_scaled(_value, _value_width, _normal_small), _normal_small, _normal_small);
            }
            _y += ceil(array_length(_overview_rows) / 2) * _row_h + 8;

            var _part_y = _y;
            var _part_button_w = 22;
            var _part_button_h = 21;
            var _part_prev = scr_tune_picker_make_rect(_detail_x, _part_y, _detail_x + _part_button_w, _part_y + _part_button_h);
            var _part_next = scr_tune_picker_make_rect(_detail_x + _part_button_w + 4, _part_y,
                _detail_x + (_part_button_w * 2) + 4, _part_y + _part_button_h);
            scr_tune_picker_draw_box(_part_prev, spr_cell_dark, scr_tune_picker_rect_contains(_part_prev, _gui_x, _gui_y), false);
            scr_tune_picker_draw_box(_part_next, spr_cell_dark, scr_tune_picker_rect_contains(_part_next, _gui_x, _gui_y), false);
            scr_tune_picker_draw_center_text(_part_prev, "<", fnt_button, c_white, 0.42);
            scr_tune_picker_draw_center_text(_part_next, ">", fnt_button, c_white, 0.42);
            draw_set_font(fnt_measure);
            array_push(_part_rects, _part_prev);
            array_push(_part_rects, _part_next);
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", _part_rects);
            var _part_text = "Part: " + scr_tune_picker_get_part_label(_entry, scr_tune_picker_get_selected_part_channel());
            _part_text = scr_tune_picker_fit_text_scaled(_part_text, max(1, _detail_w - 58), _normal_small);
            draw_set_color(c_white);
            scr_tune_picker_draw_text_scaled(_detail_x + 54, _part_y + 3, _part_text, _normal_small, _normal_small);

            var _player_y = _part_y + 28;
            var _player_values = [
                "BPM: " + string(_settings.bpm),
                "Swing: " + string(_settings.swing_mult),
                "Gracenote: " + string(_settings.gracenote_override_ms == 0 ? "Auto" : string(_settings.gracenote_override_ms) + " ms")
            ];
            for (var _pi = 0; _pi < array_length(_player_values); _pi++) {
                var _px = _detail_x + ((_pi mod 2) * (_col_w + _col_gap));
                var _py = _player_y + (floor(_pi / 2) * _row_h);
                var _player_text = scr_tune_picker_fit_text_scaled(_player_values[_pi], _col_w, _normal_small);
                draw_set_color(c_ltgray);
                scr_tune_picker_draw_text_scaled(_px, _py + 2, _player_text, _normal_small, _normal_small);
            }
            var _detail_message = string(scr_tune_picker_get_instance_var(_picker, "detail_message", ""));
            if (_detail_message != "") {
                var _message_y = _player_y + _row_h + 2;
                draw_set_color(c_orange);
                scr_tune_picker_draw_text_scaled(_detail_x, _message_y,
                    scr_tune_picker_fit_text_scaled(_detail_message, _detail_w, _normal_small), _normal_small, _normal_small);
            }
            scr_tune_workbench_detail_scissor(_content, false);
        } else if (_active_tab == "Structure" || _active_tab == "Score") {
            var _compiled = scr_tune_picker_get_instance_var(_picker, "detail_compiled", undefined);
            var _structure = is_struct(_compiled) ? scr_tune_struct_get(_compiled, "structure", {}) : {};
            var _bars = scr_tune_struct_get(_structure, "bars", []);
            if (!is_array(_bars) || array_length(_bars) <= 0) _bars = scr_tune_struct_get(_structure, "measures", []);
            if (!is_array(_bars) || array_length(_bars) <= 0) {
                scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
                scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
                scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", 0);
                scr_tune_workbench_detail_scissor(_content, true);
                draw_set_color(c_ltgray);
                var _unavailable = "Compiled structure is unavailable.";
                _unavailable = scr_tune_picker_fit_text_scaled(_unavailable, _detail_w, _normal_small);
                scr_tune_picker_draw_text_scaled(_detail_x, real(_content.y1) + 4, _unavailable, _normal_small, _normal_small);
                if (_active_tab == "Score") {
                    var _unavailable_score_error = string(scr_tune_picker_get_instance_var(_picker, "detail_score_error", ""));
                    if (_unavailable_score_error != "") {
                        draw_set_color(c_red);
                        var _error_rows = scr_tune_workbench_wrap_line(_unavailable_score_error, _detail_w, _normal_small, fnt_measure);
                        var _error_line_h = ceil(string_height("Ag") * _normal_small) + 3;
                        for (var _ei = 0; _ei < array_length(_error_rows); _ei++) {
                            scr_tune_picker_draw_text_scaled(_detail_x, real(_content.y1) + 4 + (_ei + 1) * _error_line_h,
                                _error_rows[_ei], _normal_small, _normal_small);
                        }
                    }
                }
                scr_tune_workbench_detail_scissor(_content, false);
            } else {
                scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
                scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
                var _prepared_abc = string(scr_tune_picker_get_instance_var(_picker, "detail_prepared_abc", ""));
                var _line_model = scr_tune_workbench_build_musical_lines(_prepared_abc, _bars);
                var _header_y = real(_content.y1) + 2;
                var _header_line_h = ceil(string_height("Ag") * _normal_small) + 3;
                var _view_y = _header_y;
                var _problems = [];
                if (bool(_line_model.mapping_problem)) {
                    array_push(_problems, "ABC line mapping incomplete for " + string(array_length(_bars)) + " written bars.");
                }
                if (_active_tab == "Score") {
                    var _manifest = scr_tune_picker_get_instance_var(_picker, "detail_score_manifest", undefined);
                    var _sprites = scr_tune_picker_get_instance_var(_picker, "detail_score_sprites", []);
                    var _images = is_struct(_manifest) ? scr_tune_struct_get(_manifest, "images", undefined) : undefined;
                    var _loaded_images = 0;
                    for (var _loaded_i = 0; _loaded_i < array_length(_sprites); _loaded_i++) {
                        if (sprite_exists(_sprites[_loaded_i])) _loaded_images++;
                    }
                    var _image_count = is_array(_images) ? array_length(_images) : -1;
                    var _score_error = string(scr_tune_picker_get_instance_var(_picker, "detail_score_error", ""));
                    if (_score_error != "") array_push(_problems, _score_error);
                    else if (_image_count >= 0 && _loaded_images != _image_count) {
                        array_push(_problems, "Score assets loaded: " + string(_loaded_images) + "/" + string(_image_count) + ".");
                    }
                    var _score_count_mismatch = _image_count < 0 || _image_count != array_length(_bars);
                    var _render_state = _candidate_active ? _picker.candidate_data[$ "render"] : undefined;
                    var _render_busy = is_struct(_render_state) && (_render_state.status == "rendering" || _render_state.status == "cancelling");
                    if (_score_count_mismatch && !_render_busy) {
                        array_push(_problems, "WRITTEN MISMATCH: " + string(array_length(_bars)) + " spans / "
                            + (_image_count >= 0 ? string(_image_count) : "no image list") + " images");
                    }

                    var _labels_rect = scr_tune_picker_make_rect(
                        real(_content.x2) - 82, _header_y - 1, real(_content.x2), _header_y + 17
                    );
                    scr_tune_picker_set_instance_var(_picker, "detail_score_labels_rect", _labels_rect);
                    var _labels_on = bool(scr_tune_picker_get_instance_var(_picker, "detail_score_labels", false));
                    scr_tune_picker_draw_box(_labels_rect, spr_cell_dark,
                        scr_tune_picker_rect_contains(_labels_rect, _gui_x, _gui_y), _labels_on);
                    scr_tune_picker_draw_center_text(_labels_rect, _labels_on ? "IDs: On" : "IDs: Off",
                        fnt_button, c_white, 0.38);
                    draw_set_font(fnt_measure);

                    _view_y += 22;
                    if (_candidate_active) {
                        var _part_y = _header_y;
                        var _part_prev = scr_tune_picker_make_rect(_detail_x, _part_y, _detail_x + 22, _part_y + 21);
                        var _part_next = scr_tune_picker_make_rect(_detail_x + 26, _part_y, _detail_x + 48, _part_y + 21);
                        scr_tune_picker_set_instance_var(_picker, "detail_part_rects", [_part_prev, _part_next]);
                        scr_tune_picker_draw_box(_part_prev, spr_cell_dark, scr_tune_picker_rect_contains(_part_prev, _gui_x, _gui_y), false);
                        scr_tune_picker_draw_box(_part_next, spr_cell_dark, scr_tune_picker_rect_contains(_part_next, _gui_x, _gui_y), false);
                        scr_tune_picker_draw_center_text(_part_prev, "<", fnt_button, c_white, 0.42);
                        scr_tune_picker_draw_center_text(_part_next, ">", fnt_button, c_white, 0.42);
                        draw_set_font(fnt_measure);
                        draw_set_color(c_white);
                        var _candidate_channel = scr_tune_picker_get_instance_var(_picker, "candidate_part_channel", -1);
                        var _part_text = "Part: " + scr_tune_picker_get_part_label(_entry, _candidate_channel);
                        var _voice = voice_registry_entry_for_channel(_candidate_channel);
                        if (is_struct(_voice)) _part_text += " (" + string(_voice.voice) + ")";
                        var _shown_voice = is_struct(_manifest) ? string(scr_tune_struct_get(_manifest, "part_voice", "")) : "";
                        if (_shown_voice != "" && is_struct(_voice) && _shown_voice != string(_voice.voice)) {
                            array_push(_problems, "Score shows " + _shown_voice + " instead of " + string(_voice.voice) + ".");
                        }
                        scr_tune_picker_draw_text_scaled(_detail_x + 54, _part_y + 3,
                            scr_tune_picker_fit_text_scaled(_part_text, max(1, _labels_rect.x1 - _detail_x - 60), _normal_small), _normal_small, _normal_small);
                        _view_y = _header_y + max(26, _header_line_h + 3);
                    }
                }
                draw_set_font(fnt_measure);
                draw_set_color(c_red);
                for (var _problem_i = 0; _problem_i < array_length(_problems); _problem_i++) {
                    var _problem_rows = scr_tune_workbench_wrap_line(_problems[_problem_i], _detail_w, _normal_small, fnt_measure);
                    for (var _problem_row = 0; _problem_row < array_length(_problem_rows); _problem_row++) {
                        scr_tune_picker_draw_text_scaled(_detail_x, _view_y, _problem_rows[_problem_row], _normal_small, _normal_small);
                        _view_y += _header_line_h;
                    }
                }

                var _viewport = scr_tune_picker_make_rect(_detail_x, _view_y, real(_content.x2) - 20, real(_content.y2) - 2);
                var _bar_height = 38;
                var _score_sprites = scr_tune_picker_get_instance_var(_picker, "detail_score_sprites", []);
                var _line_layout;
                if (_active_tab == "Score") {
                    _line_layout = scr_tune_workbench_layout_score_lines(
                        _line_model, _bars, _score_sprites, _viewport, _scroll_offset
                    );
                } else {
                    _line_layout = scr_tune_workbench_layout_musical_lines(
                        _line_model, _bars, _viewport, _bar_height, _scroll_offset
                    );
                }
                _scroll_rows = array_length(scr_tune_struct_get(_line_model, "lines", []));
                _visible_rows = real(_line_layout.visible_lines);
                _scroll_offset = real(_line_layout.scroll_offset);
                scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", _scroll_offset);
                scr_tune_picker_set_instance_var(_picker, "detail_scroll_page", _visible_rows);

                scr_tune_workbench_detail_scissor(_viewport, true);
                var _placements = scr_tune_struct_get(_line_layout, "placements", []);
                var _score_manifest = scr_tune_picker_get_instance_var(_picker, "detail_score_manifest", undefined);
                var _score_images = is_struct(_score_manifest)
                    ? scr_tune_struct_get(_score_manifest, "images", undefined) : undefined;
                var _score_labels = bool(scr_tune_picker_get_instance_var(_picker, "detail_score_labels", false));
                for (var _pi = 0; _pi < array_length(_placements); _pi++) {
                    var _placement = _placements[_pi];
                    var _bar_index = floor(real(_placement.bar_index));
                    if (_bar_index < 0 || _bar_index >= array_length(_bars)) continue;
                    var _bar = _bars[_bar_index];
                    var _role = string(scr_tune_struct_get(_bar, "role", scr_tune_struct_get(_bar, "pickup_role", "full")));
                    var _rect = _placement.rect;
                    var _border_col = (_role == "pickup") ? c_yellow : ((_role == "complement") ? c_orange : make_color_rgb(162, 168, 178));

                    if (_active_tab == "Structure") {
                        scr_tune_picker_draw_box(_rect, spr_cell_dark, false, false, false);
                        draw_set_color(_border_col);
                        draw_rectangle(_rect.x1, _rect.y1, _rect.x2, _rect.y2, false);
                        draw_set_font(fnt_measure);
                        var _bar_label = "Bar " + string(scr_tune_struct_get(_bar, "bar_index", _bar_index) + 1);
                        _bar_label += " / " + _role;
                        _bar_label = scr_tune_picker_fit_text_scaled(_bar_label, max(1, _rect.w - 8), _normal_small);
                        while (string_width(_bar_label) * _normal_small > max(0, _rect.w - 8)) {
                            _bar_label = string_delete(_bar_label, string_length(_bar_label), 1);
                        }
                        var _label_y = _rect.y1 + max(0, (_rect.h - string_height("Ag") * _normal_small) * 0.5);
                        draw_set_color(c_white);
                        scr_tune_picker_draw_text_scaled(_rect.x1 + 4, _label_y, _bar_label, _normal_small, _normal_small);
                    } else {
                        var _asset_missing = true;
                        var _image_name = "";
                        var _image_list_valid = is_array(_score_images);
                        var _has_image_entry = _image_list_valid && _bar_index < array_length(_score_images);
                        var _image_entry_valid = _has_image_entry
                            && is_string(_score_images[_bar_index])
                            && string_trim(string(_score_images[_bar_index])) != "";
                        if (_image_entry_valid) _image_name = string(_score_images[_bar_index]);

                        if (!_has_image_entry || !_image_entry_valid) {
                            draw_set_color(c_red);
                            var _identity_label = !_image_list_valid ? "Image list unavailable"
                                : (!_has_image_entry ? "No image for span" : "Invalid image entry");
                            scr_tune_picker_draw_center_text(_rect, _identity_label, fnt_measure, c_red, _normal_small);
                        } else {
                            var _sprite = (_bar_index < array_length(_score_sprites))
                                ? _score_sprites[_bar_index] : noone;
                            if (!sprite_exists(_sprite)) {
                                draw_set_color(c_red);
                                scr_tune_picker_draw_center_text(_rect, "Asset missing", fnt_measure, c_red, _normal_small);
                            } else {
                                _asset_missing = false;
                                var _fit = real(_placement.image_scale);
                                draw_sprite_ext(_sprite, 0, _rect.x1, _rect.y1,
                                    _fit, _fit, 0, c_white, 1);
                            }
                        }
                        if (_asset_missing || _role == "pickup" || _role == "complement") {
                            draw_set_color(_border_col);
                            draw_rectangle(_rect.x1, _rect.y1, _rect.x2, _rect.y2, true);
                        }
                        if (_score_labels) {
                            var _id_text = "#" + string(_bar_index) + " "
                                + (_image_entry_valid ? _image_name
                                    : (!_image_list_valid ? "<no list>" : (!_has_image_entry ? "<no image>" : "<invalid>")));
                            draw_set_font(fnt_measure);
                            var _id_scale = _normal_small;
                            _id_text = scr_tune_picker_fit_text_scaled(_id_text, max(1, _rect.w - 4), _id_scale);
                            var _id_w = min(max(1, _rect.w - 2), string_width(_id_text) * _id_scale + 4);
                            var _id_h = max(10, string_height(_id_text) * _id_scale + 3);
                            draw_set_alpha(0.82);
                            draw_set_color(c_black);
                            draw_rectangle(_rect.x1 + 1, _rect.y1 + 1, _rect.x1 + _id_w, _rect.y1 + _id_h, false);
                            draw_set_alpha(1);
                            draw_set_color(c_white);
                            scr_tune_picker_draw_text_scaled(_rect.x1 + 3, _rect.y1 + 2, _id_text, _id_scale, _id_scale);
                        }
                    }
                }
                scr_tune_workbench_detail_scissor(_viewport, false);
                scr_tune_picker_set_instance_var(_picker, "detail_scroll_max",
                    max(0, _scroll_rows - floor(_visible_rows)));
                scr_tune_workbench_draw_detail_scrollbar(
                    _viewport, _scroll_rows, _visible_rows, _scroll_offset, _gui_x, _gui_y
                );
            }
        } else if (_active_tab == "Rhythm" && _candidate_active
            && (!bool(scr_tune_struct_get(_picker.candidate_data, "ingested", false))
                || !bool(scr_tune_struct_get(_picker.candidate_data, "compiled_ok", false))
                || bool(scr_tune_struct_get(_picker.candidate_data, "validation_failed", false))
                || !is_struct(scr_tune_picker_get_instance_var(_picker, "detail_manifest", undefined))
                || !is_struct(scr_tune_struct_get(scr_tune_picker_get_instance_var(_picker, "detail_manifest", undefined), "authored", undefined))
                || !is_struct(scr_tune_picker_get_instance_var(_picker, "detail_compiled", undefined)))) {
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", 0);
            draw_set_color(c_ltgray);
            var _rhythm_unavailable = "Candidate Rhythm unavailable; check Overview and Output.";
            scr_tune_picker_draw_text_scaled(_detail_x, real(_content.y1) + 4,
                scr_tune_picker_fit_text_scaled(_rhythm_unavailable, _detail_w, _normal_small), _normal_small, _normal_small);
        } else if (_active_tab == "Rhythm") {
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
            var _manifest = scr_tune_picker_get_instance_var(_picker, "detail_manifest", undefined);
            var _authored = is_struct(_manifest) ? scr_tune_struct_get(_manifest, "authored", {}) : {};
            var _rhythm_entry = _candidate_active
                ? scr_tune_picker_get_instance_var(_picker, "detail_compiled", {}) : _entry;
            var _meter = string(scr_tune_struct_get(_rhythm_entry, "meter", ""));
            var _registry = tune_rhythm_registry_load();
            var _rhythm = tune_rhythm_resolve(_registry, _meter, {
                pointing_id: string(scr_tune_struct_get(_authored, "pointing_id", "")),
                pulse_id: string(scr_tune_struct_get(_authored, "pulse_id", ""))
            });
            var _pointing = scr_tune_struct_get(_rhythm, "pointing", {});
            var _pulse = scr_tune_struct_get(_rhythm, "pulse", {});
            var _group_id = string(scr_tune_struct_get(_authored, "grouping_id", ""));
            var _group = tune_rhythm_profile_find(
                scr_tune_struct_get(_registry, "grouping_profiles", []),
                _group_id,
                "grouping_id"
            );
            var _weights = scr_tune_struct_get(_pulse, "normalized_weights", []);
            var _weight_text = "Unavailable";
            if (is_array(_weights) && array_length(_weights) > 0) {
                _weight_text = "";
                for (var _wi = 0; _wi < array_length(_weights); _wi++) {
                    if (_wi > 0) _weight_text += ", ";
                    _weight_text += string_format(real(_weights[_wi]), 1, 2);
                }
            }
            var _groups = is_struct(_group) ? scr_tune_struct_get(_group, "groups", []) : [];
            var _group_text = is_array(_groups) ? json_stringify(_groups) : "Unavailable";
            var _group_display = (_group_id == "" ? "Meter default" : _group_id) + " " + _group_text;
            var _bpm_display = string(scr_tune_struct_get(_rhythm_entry, "tempo_default", 120));
            var _swing_display = "Unavailable";
            var _grace_display = "Unavailable";
            var _pointing_display = string(scr_tune_struct_get(_rhythm, "pointing_id", "written"))
                + " (" + string(scr_tune_struct_get(_pointing, "mode", "written")) + ")";
            var _pulse_display = string(scr_tune_struct_get(_rhythm, "pulse_id", "meter default"));
            var _rhythm_rows = [{ section: true, label: "Player-facing" }];
            if (_candidate_active) {
                var _headers = abc_parse_headers(string(scr_tune_picker_get_instance_var(_picker, "detail_raw_abc", "")));
                var _header_fields = ["r", "m", "q"];
                var _header_labels = ["ABC R", "ABC M", "ABC Q"];
                for (var _hi = 0; _hi < array_length(_header_fields); _hi++) {
                    var _header_value = string_trim(string(scr_tune_struct_get(_headers, _header_fields[_hi], "")));
                    array_push(_rhythm_rows, { section: false, label: _header_labels[_hi],
                        value: _header_value == "" ? "Not stated" : _header_value, diagnostic: false });
                }
                array_push(_rhythm_rows, { section: false, label: "Compiled meter",
                    value: _meter == "" ? "Unavailable" : _meter, diagnostic: false });
                if (real(scr_tune_struct_get(_rhythm_entry, "tempo_default", 0)) <= 0) _bpm_display = "Unavailable";
                if (_group_id == "") _group_display = "Not specified";
                else if (!is_struct(_group) || !is_array(_groups) || array_length(_groups) == 0) _group_display = _group_id + " (unavailable)";
                if (!is_struct(_pointing)) _pointing_display = "Unavailable";
                if (!is_struct(_pulse)) _pulse_display = "Unavailable (straight timing)";
                var _preview_settings = scr_tune_picker_get_instance_var(_picker, "candidate_preview_settings", undefined);
                if (is_struct(_preview_settings)) {
                    _swing_display = string(_preview_settings.swing_mult);
                    _grace_display = _preview_settings.gracenote_override_ms == 0
                        ? "Automatic" : string(_preview_settings.gracenote_override_ms) + " ms";
                    var _preview_bpm = string(_preview_settings.bpm);
                    if (_preview_settings.bpm_from_fallback) _preview_bpm += " (fallback)";
                    array_push(_rhythm_rows, { section: false, label: "Preview BPM", value: _preview_bpm, diagnostic: false });
                }
            } else {
                _swing_display = string(_settings.swing_mult);
                _grace_display = _settings.gracenote_override_ms == 0
                    ? "Automatic" : string(_settings.gracenote_override_ms) + " ms";
            }
            array_push(_rhythm_rows, { section: false, label: "Tune rhythm", value: scr_tune_picker_format_label(scr_tune_picker_get_tune_rhythm_key(_rhythm_entry)), diagnostic: false });
            array_push(_rhythm_rows, { section: false, label: "Pulse weights", value: _weight_text, diagnostic: false });
            array_push(_rhythm_rows, { section: false, label: "Grouping", value: _group_display, diagnostic: false });
            array_push(_rhythm_rows, { section: false, label: "Default BPM", value: _bpm_display, diagnostic: false });
            array_push(_rhythm_rows, { section: false, label: _candidate_active ? "Preview Swing" : "Player Swing", value: _swing_display, diagnostic: false });
            array_push(_rhythm_rows, { section: false, label: _candidate_active ? "Preview grace" : "Player grace", value: _grace_display, diagnostic: false });
            array_push(_rhythm_rows, { section: true, label: "Resolved / diagnostic data" });
            array_push(_rhythm_rows, { section: false, label: "Resolved pointing", value: _pointing_display, diagnostic: true });
            array_push(_rhythm_rows, { section: false, label: "Resolved pulse profile", value: _pulse_display, diagnostic: true });
            if (_candidate_active) {
                var _wrapped_rhythm_rows = [];
                for (var _wrap_i = 0; _wrap_i < array_length(_rhythm_rows); _wrap_i++) {
                    var _wrap_row = _rhythm_rows[_wrap_i];
                    if (bool(_wrap_row.section)) {
                        array_push(_wrapped_rhythm_rows, _wrap_row);
                        continue;
                    }
                    var _wrap_label_w = min(_detail_w * 0.34, string_width(string(_wrap_row.label) + ":") * _normal_small + 8);
                    var _fragments = scr_tune_workbench_wrap_line(string(_wrap_row.value),
                        max(1, _detail_w - _wrap_label_w - 8), _normal_small, fnt_measure);
                    for (var _fragment_i = 0; _fragment_i < array_length(_fragments); _fragment_i++) {
                        array_push(_wrapped_rhythm_rows, { section: false, label: _wrap_row.label,
                            value: _fragments[_fragment_i], diagnostic: _wrap_row.diagnostic,
                            continuation: _fragment_i > 0 });
                    }
                }
                _rhythm_rows = _wrapped_rhythm_rows;
            }
            var _row_h = max(20, string_height("Ag") * _normal_small + 5);
            var _rhythm_viewport = scr_tune_picker_make_rect(_detail_x, real(_content.y1) + _row_h,
                real(_content.x2) - 20, real(_content.y2) - 2);
            _visible_rows = max(1, floor(real(_rhythm_viewport.h) / _row_h));
            _scroll_rows = array_length(_rhythm_rows);
            _scroll_offset = clamp(_scroll_offset, 0, max(0, _scroll_rows - _visible_rows));
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", _scroll_offset);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_page", _visible_rows);
            scr_tune_workbench_detail_scissor(_rhythm_viewport, true);
            for (var _ri = _scroll_offset; _ri < array_length(_rhythm_rows); _ri++) {
                var _row = _rhythm_rows[_ri];
                var _visual_row = _ri - _scroll_offset;
                var _row_y = real(_rhythm_viewport.y1) + (_visual_row * _row_h);
                if (_visual_row >= 0 && _row_y < real(_rhythm_viewport.y2)) {
                    if (bool(_row.section)) {
                        draw_set_color(c_ltgray);
                        scr_tune_picker_draw_text_scaled(_detail_x, _row_y, string(_row.label), _normal_small, _normal_small);
                    } else {
                        var _label_w = min(_detail_w * 0.34, string_width(string(_row.label) + ":") * _normal_small + 8);
                        draw_set_color(bool(_row.diagnostic) ? c_ltgray : c_white);
                        if (!bool(scr_tune_struct_get(_row, "continuation", false))) {
                            scr_tune_picker_draw_text_scaled(_detail_x, _row_y,
                                scr_tune_picker_fit_text_scaled(string(_row.label) + ":", _label_w, _normal_small), _normal_small, _normal_small);
                        }
                        draw_set_color(bool(_row.diagnostic) ? c_ltgray : c_white);
                        scr_tune_picker_draw_text_scaled(_detail_x + _label_w + 8, _row_y,
                            scr_tune_picker_fit_text_scaled(string(_row.value), max(1, _detail_w - _label_w - 8), _normal_small), _normal_small, _normal_small);
                    }
                }
            }
            scr_tune_workbench_detail_scissor(_rhythm_viewport, false);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", max(0, _scroll_rows - _visible_rows));
            scr_tune_workbench_draw_detail_scrollbar(
                _rhythm_viewport, _scroll_rows, _visible_rows, _scroll_offset, _gui_x, _gui_y
            );
        } else if (_active_tab == "ABC") {
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
            var _abc_toggle = scr_tune_picker_make_rect(real(_content.x2) - 112, real(_content.y1), real(_content.x2), real(_content.y1) + 24);
            scr_tune_picker_set_instance_var(_picker, "detail_abc_toggle_rect", _abc_toggle);
            scr_tune_picker_draw_box(_abc_toggle, spr_cell_dark, scr_tune_picker_rect_contains(_abc_toggle, _gui_x, _gui_y), true);
            var _prepared = bool(scr_tune_picker_get_instance_var(_picker, "detail_abc_prepared", true));
            scr_tune_picker_draw_center_text(_abc_toggle, _prepared ? "Prepared ABC" : "Raw ABC", fnt_button, c_white, 0.42);
            draw_set_font(fnt_measure);
            var _abc = string(scr_tune_picker_get_instance_var(_picker, _prepared ? "detail_prepared_abc" : "detail_raw_abc", ""));
            var _abc_viewport = scr_tune_picker_make_rect(_detail_x, real(_abc_toggle.y2) + 6,
                real(_content.x2) - 20, real(_content.y2) - 2);
            var _abc_scale = _normal_small;
            var _abc_line_h = max(14, string_height("Ag") * _abc_scale + 3);
            var _abc_rows = [];
            if (_abc == "") {
                array_push(_abc_rows, { text: _prepared ? "Prepared ABC is unavailable." : "Raw ABC is unavailable.", height: _abc_line_h, line_end: true, musical: false, blank: false });
            } else {
                var _abc_lines = string_split(string_replace_all(_abc, "\r", ""), "\n");
                for (var _ali = 0; _ali < array_length(_abc_lines); _ali++) {
                    var _abc_line = string(_abc_lines[_ali]);
                    if (string_trim(_abc_line) == "") {
                        array_push(_abc_rows, { text: "", height: _abc_line_h + 5, line_end: false, musical: false, blank: true });
                        continue;
                    }
                    var _is_header = abc_line_is_header(_abc_line);
                    var _field_chars = _is_header ? string_pos(":", _abc_line) : 0;
                    var _abc_parts = scr_tune_workbench_wrap_line(_abc_line, real(_abc_viewport.w) - 8, _abc_scale, fnt_measure);
                    for (var _part_i = 0; _part_i < array_length(_abc_parts); _part_i++) {
                        var _part_text = string(_abc_parts[_part_i]);
                        var _prefix_chars = min(_field_chars, string_length(_part_text));
                        array_push(_abc_rows, {
                            text: _part_text,
                            field_chars: _prefix_chars,
                            height: _abc_line_h,
                            line_end: (_part_i == array_length(_abc_parts) - 1),
                            musical: !_is_header
                        });
                        _field_chars -= _prefix_chars;
                    }
                }
            }
            _visible_rows = max(1, floor(real(_abc_viewport.h) / _abc_line_h));
            _scroll_rows = array_length(_abc_rows);
            _scroll_offset = clamp(_scroll_offset, 0, max(0, _scroll_rows - _visible_rows));
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", _scroll_offset);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_page", _visible_rows);
            scr_tune_workbench_detail_scissor(_abc_viewport, true);
            var _abc_y = real(_abc_viewport.y1);
            for (var _ar = _scroll_offset; _ar < array_length(_abc_rows) && _abc_y < real(_abc_viewport.y2); _ar++) {
                var _abc_row = _abc_rows[_ar];
                if (!bool(scr_tune_struct_get(_abc_row, "blank", false))) {
                    var _field_length = real(scr_tune_struct_get(_abc_row, "field_chars", 0));
                    var _field_prefix = string_copy(string(_abc_row.text), 1, _field_length);
                    var _field_value = string_delete(string(_abc_row.text), 1, _field_length);
                    draw_set_color(c_ltgray);
                    scr_tune_picker_draw_text_scaled(_detail_x, _abc_y, _field_prefix, _abc_scale, _abc_scale);
                    draw_set_color(c_white);
                    scr_tune_picker_draw_text_scaled(_detail_x + string_width(_field_prefix) * _abc_scale,
                        _abc_y, _field_value, _abc_scale, _abc_scale);
                    if (bool(_abc_row.line_end) && bool(_abc_row.musical)) {
                        var _end_x = _detail_x + (string_width(string(_abc_row.text)) * _abc_scale) + 3;
                        if (_end_x < real(_abc_viewport.x2) - 5) {
                            draw_set_color(c_ltgray);
                            scr_tune_picker_draw_text_scaled(_end_x, _abc_y, "|", _abc_scale, _abc_scale);
                        }
                    }
                }
                _abc_y += real(_abc_row.height);
            }
            scr_tune_workbench_detail_scissor(_abc_viewport, false);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", max(0, _scroll_rows - _visible_rows));
            scr_tune_workbench_draw_detail_scrollbar(
                _abc_viewport, _scroll_rows, _visible_rows, _scroll_offset, _gui_x, _gui_y
            );
        } else {
            scr_tune_picker_set_instance_var(_picker, "detail_abc_toggle_rect", undefined);
            scr_tune_picker_set_instance_var(_picker, "detail_score_labels_rect", undefined);
            scr_tune_picker_set_instance_var(_picker, "detail_part_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_pref_rects", []);
            scr_tune_picker_set_instance_var(_picker, "detail_scroll_max", 0);
        }

        draw_set_color(c_white);
        draw_set_alpha(1);
        return true;
    }

/// @function scr_tune_picker_draw_center_text(_rect, _text, _font, _colour, _scale)
/// @description Draw text centred within a rect using a given font, colour, and scale.
/// @param {struct} _rect  Rectangle struct
/// @param {string} _text  Text to draw
/// @param _font  Font asset
/// @param {real} _colour  Draw colour
/// @param {real} _scale  Uniform scale factor (default 1)
function scr_tune_picker_draw_center_text(_rect, _text, _font, _colour, _scale = 1)
{
    if (!is_struct(_rect)) return;

    var scale = max(real(_scale), 0.05);

    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
    draw_set_font(_font);
    draw_set_color(_colour);

    var label = string(_text ?? "");
    var tw = string_width(label) * scale;
    var th = string_height(label) * scale;
    var tx = _rect.x1 + max(4, floor((_rect.w - tw) * 0.5));
    var ty = _rect.y1 + max(3, floor((_rect.h - th) * 0.5));
    scr_tune_picker_draw_text_scaled(tx, ty, label, scale, scale);
    draw_set_color(c_white);
}

/// @function scr_tune_picker_is_pointer_over_list(_x, _y)
/// @description Test whether a GUI-space point is within the picker's current list rows rect.
/// @param {real} _x  GUI mouse x
/// @param {real} _y  GUI mouse y
/// @returns {bool}
/// @reads   none
/// @writes  none
/// @objects obj_tune_picker (read)
/// @callers obj_tune_picker Step event (hover detection)
function scr_tune_picker_is_pointer_over_list(_x, _y)
{
    var picker = instance_find(obj_tune_picker, 0);
    var layout = scr_tune_picker_get_instance_var(picker, "view_layout", undefined);
    if (picker == noone || !is_struct(layout)) return false;

    var rows_rect = scr_tune_struct_get(layout, "rows_rect", undefined);
    var scrollbar_rect = scr_tune_struct_get(layout, "scrollbar_rect", undefined);

    return scr_tune_picker_rect_contains(rows_rect, _x, _y)
        || scr_tune_picker_rect_contains(scrollbar_rect, _x, _y);
}

/// @function scr_tune_workbench_draw_pane(_pane, _gui_x, _gui_y)
/// @description Draw the identity, preview and candidate action controls above selected-view content.
/// @param {struct} _pane Detail pane bounds.
/// @param {real} _gui_x Pointer x.
/// @param {real} _gui_y Pointer y.
/// @returns {bool} Whether the pane was drawn.
/// @reads picker candidate, accepted selection, preview and status messages
/// @writes picker detail, action hit rectangles and transient status presentation
/// @objects obj_tune_picker
/// @callers scr_tune_picker_draw_canvas
function scr_tune_workbench_draw_pane(_pane, _gui_x, _gui_y) {
    var _picker = instance_find(obj_tune_picker, 0);
    if (_picker == noone || !is_struct(_pane)) return false;
    var _active = bool(scr_tune_picker_get_instance_var(_picker, "candidate_active", false));
    var _candidate = scr_tune_picker_get_instance_var(_picker, "candidate_data", {});
    var _can_accept = _active && bool(scr_tune_struct_get(_candidate, "ingested", false))
        && bool(scr_tune_struct_get(_candidate, "compiled_ok", false))
        && !bool(scr_tune_struct_get(_candidate, "validation_failed", false))
        && !bool(scr_tune_struct_get(_candidate, "published", false));
    var _entry = _active
        ? scr_tune_workbench_candidate_entry(scr_tune_picker_get_instance_var(_picker, "candidate_data", {}))
        : scr_tune_picker_get_selected_entry();
    var _playing = _picker.audio_preview.active;
    var _button_h = 38;
    var _gap = 4;
    var _action_w = min(75, floor(real(_pane.w) * 0.14));
    var _cancel = scr_tune_picker_make_rect(_pane.x2 - _action_w, _pane.y1, _pane.x2, _pane.y1 + _button_h);
    var _accept = scr_tune_picker_make_rect(_cancel.x1 - _gap - _action_w, _pane.y1, _cancel.x1 - _gap, _pane.y1 + _button_h);
    var _stop = scr_tune_picker_make_rect(_accept.x1 - _gap - _button_h, _pane.y1, _accept.x1 - _gap, _pane.y1 + _button_h);
    var _play = scr_tune_picker_make_rect(_stop.x1 - _gap - _button_h, _pane.y1, _stop.x1 - _gap, _pane.y1 + _button_h);
    var _identity = scr_tune_picker_make_rect(_pane.x1, _pane.y1, _play.x1 - _gap, _pane.y1 + _button_h);
    scr_tune_picker_set_instance_var(_picker, "audio_preview_play_rect", _play);
    scr_tune_picker_set_instance_var(_picker, "audio_preview_stop_rect", _stop);
    scr_tune_picker_set_instance_var(_picker, "candidate_accept_rect", _accept);
    scr_tune_picker_set_instance_var(_picker, "candidate_cancel_rect", _cancel);
    scr_tune_picker_draw_box(_identity, spr_cell_dark, false, false);
    draw_set_font(fnt_button);
    var _identity_text = is_struct(_entry) ? ((_active ? "Candidate: " : "") + scr_tune_picker_get_tune_title(_entry)) : "Select a tune";
    _identity_text = scr_tune_picker_fit_text_scaled(_identity_text, max(1, _identity.w - 12), 0.5);
    scr_tune_picker_draw_center_text(_identity, _identity_text, fnt_button, c_white, 0.5);
    var _play_frame = !_playing && is_struct(_entry) ? (scr_tune_picker_rect_contains(_play, _gui_x, _gui_y) ? 2 : 0) : 1;
    var _stop_frame = _playing ? (scr_tune_picker_rect_contains(_stop, _gui_x, _gui_y) ? 2 : 0) : 1;
    draw_set_color(c_white);
    draw_sprite_stretched(spr_button_play, _play_frame, _play.x1, _play.y1, _play.w, _play.h);
    draw_sprite_stretched(spr_button_stop, _stop_frame, _stop.x1, _stop.y1, _stop.w, _stop.h);
    scr_tune_picker_draw_box(_accept, spr_cell_dark, _can_accept && scr_tune_picker_rect_contains(_accept, _gui_x, _gui_y), false);
    scr_tune_picker_draw_box(_cancel, spr_cell_dark, _active && scr_tune_picker_rect_contains(_cancel, _gui_x, _gui_y), false);
    scr_tune_picker_draw_center_text(_accept, "Accept", fnt_button, _can_accept ? c_white : c_gray, 0.40);
    scr_tune_picker_draw_center_text(_cancel, "Cancel", fnt_button, _active ? c_white : c_gray, 0.40);
    var _detail = scr_tune_picker_make_rect(_pane.x1, _pane.y1 + _button_h + 4, _pane.x2, _pane.y2);
    var _drawn = scr_tune_workbench_draw_details(_entry, _detail, _gui_x, _gui_y);
    var _candidate_message = string(_picker.candidate_message);
    var _audio_message = string(_picker.audio_preview_message);
    if (_audio_message != _picker.workbench_status_audio) {
        _picker.workbench_status_audio = _audio_message;
        if (_audio_message != "") {
            _picker.workbench_status_text = _audio_message;
            _picker.workbench_status_until = get_timer() + 6000000;
        }
    }
    if (_candidate_message != _picker.workbench_status_candidate) {
        _picker.workbench_status_candidate = _candidate_message;
        if (_candidate_message != "") {
            _picker.workbench_status_text = _candidate_message;
            _picker.workbench_status_until = get_timer() + 6000000;
        }
    }
    if (_picker.workbench_status_text != "" && get_timer() < _picker.workbench_status_until) {
        draw_set_font(fnt_measure);
        var _status_rows = scr_tune_workbench_wrap_line(_picker.workbench_status_text, max(1, _detail.w - 32), 0.75, fnt_measure);
        var _status_line_h = max(18, ceil(string_height("Ag") * 0.75) + 2);
        var _status_h = array_length(_status_rows) * _status_line_h + 8;
        var _status = scr_tune_picker_make_rect(_detail.x1 + 10, max(_detail.y1 + 44, _detail.y2 - _status_h - 8), _detail.x2 - 10, _detail.y2 - 8);
        scr_tune_picker_draw_box(_status, spr_cell_dark, false, false);
        draw_set_font(fnt_measure);
        draw_set_color(c_orange);
        scr_tune_workbench_detail_scissor(_status, true);
        for (var _status_i = 0; _status_i < array_length(_status_rows); _status_i++) {
            scr_tune_picker_draw_text_scaled(_status.x1 + 6, _status.y1 + 4 + _status_i * _status_line_h, _status_rows[_status_i], 0.75, 0.75);
        }
        scr_tune_workbench_detail_scissor(_status, false);
        draw_set_color(c_white);
    }
    return _drawn;
}

/// @function scr_tune_workbench_import_path(_picker, _path)
/// @description Replace the drained candidate and ingest a selected ABC, then start score rendering.
/// @param {instance} _picker Tune Workbench picker.
/// @param {string} _path Selected ABC path.
/// @returns {undefined}
/// @reads selected ABC and candidate state
/// @writes candidate artifacts, render state, picker fields and MIDI output
/// @objects obj_tune_picker
/// @callers scr_tune_workbench_handle_candidate_click, scr_tune_workbench_render_tick
function scr_tune_workbench_import_path(_picker, _path) {
    scr_tune_workbench_preview_stop(_picker);
    var _restore_after_failed_import = _picker.candidate_active;
    if (_picker.candidate_cleanup_revision > 0 && !scr_tune_workbench_discard_candidate(_picker, false)) return;
    scr_tune_picker_set_instance_var(_picker, "view_search_focused", false);
    keyboard_string = "";
    scr_tune_picker_set_instance_var(_picker, "candidate_data", { status: "empty" });
    scr_tune_picker_set_instance_var(_picker, "candidate_active", false);
    scr_tune_picker_set_instance_var(_picker, "view_layout", undefined);
    scr_tune_picker_set_instance_var(_picker, "candidate_part_channel", -1);
    scr_tune_picker_set_instance_var(_picker, "detail_tab", "Overview");
    scr_tune_picker_set_instance_var(_picker, "detail_cache_uid", "");
    var _result;
    try {
        _result = tune_candidate_import(_path);
    } catch (_import_error) {
        show_debug_message("[TUNE-WORKBENCH] Candidate import failed: " + string(_import_error));
        scr_tune_picker_set_instance_var(_picker, "candidate_message", "Candidate import failed; see debug output.");
        if (_restore_after_failed_import && !scr_tune_picker_sync_selected_entry_ui()) scr_tune_workbench_sync_preview_fields(undefined);
        return;
    }
    scr_tune_picker_set_instance_var(_picker, "candidate_message", _result.message);
    if (!_result.ok) {
        if (_restore_after_failed_import && !scr_tune_picker_sync_selected_entry_ui()) scr_tune_workbench_sync_preview_fields(undefined);
        return;
    }
    var _candidate = _result.candidate;
    if (_candidate.status != "ready") {
        scr_tune_picker_set_instance_var(_picker, "candidate_message", string(scr_tune_struct_get(_candidate, "message", "Could not reload the candidate.")));
        if (_restore_after_failed_import && !scr_tune_picker_sync_selected_entry_ui()) scr_tune_workbench_sync_preview_fields(undefined);
        return;
    }
    scr_tune_picker_set_instance_var(_picker, "candidate_data", _candidate);
    scr_tune_picker_set_instance_var(_picker, "candidate_cleanup_revision", _candidate.revision);
    scr_tune_picker_set_instance_var(_picker, "candidate_active", true);
    _picker.candidate_preview_settings = undefined;
    if (bool(scr_tune_struct_get(_candidate, "ingested", false))
        && bool(scr_tune_struct_get(_candidate, "compiled_ok", false))
        && is_struct(scr_tune_struct_get(_candidate, "compiled", undefined))) {
        var _candidate_bpm = real(scr_tune_struct_get(_candidate.compiled, "tempo_default", 0));
        _picker.candidate_preview_settings = {
            bpm: _candidate_bpm > 0 ? _candidate_bpm : 120,
            swing_mult: 0,
            gracenote_override_ms: 0,
            bpm_from_fallback: _candidate_bpm <= 0
        };
        tune_candidate_render_begin(_candidate);
    }
    scr_tune_picker_sync_selected_entry_ui();
    scr_tune_picker_set_instance_var(_picker, "detail_tab", "Diagnostics");
    scr_tune_picker_set_instance_var(_picker, "detail_cache_uid", "");
    scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", 0);
}

/// @function scr_tune_workbench_handle_candidate_click(_gui_x, _gui_y)
/// @description Route Preview and candidate actions, deferring lifecycle changes until rendering drains.
/// @param {real} _gui_x Pointer x.
/// @param {real} _gui_y Pointer y.
/// @returns {bool} Whether a control handled the click.
/// @reads native file selection, candidate artifacts, picker candidate state and selected-tune preferences after candidate exit
/// @writes candidate selection/settings, picker fields/layout, inspection/preview, transient status, MIDI output and migrated preferences after candidate exit
/// @objects obj_tune_picker
/// @callers scr_tune_picker_handle_click
function scr_tune_workbench_handle_candidate_click(_gui_x, _gui_y) {
    var _picker = instance_find(obj_tune_picker, 0);
    if (_picker == noone) return false;
    if (scr_tune_picker_rect_contains(_picker.audio_preview_play_rect, _gui_x, _gui_y)) {
        if (!_picker.audio_preview.active) {
            _picker.workbench_status_audio = "";
            var _entry = _picker.candidate_active
                ? scr_tune_workbench_candidate_entry(_picker.candidate_data) : scr_tune_picker_get_selected_entry();
            scr_tune_workbench_preview_play(_picker, _entry);
        }
        return true;
    }
    if (scr_tune_picker_rect_contains(_picker.audio_preview_stop_rect, _gui_x, _gui_y)) {
        scr_tune_workbench_preview_stop(_picker);
        return true;
    }
    if (scr_tune_picker_rect_contains(_picker.candidate_accept_rect, _gui_x, _gui_y)) {
        _picker.workbench_status_candidate = "";
        var _accept_candidate = _picker.candidate_data;
        if (_picker.candidate_active && bool(scr_tune_struct_get(_accept_candidate, "ingested", false))
            && bool(scr_tune_struct_get(_accept_candidate, "compiled_ok", false))
            && !bool(scr_tune_struct_get(_accept_candidate, "validation_failed", false))
            && !bool(scr_tune_struct_get(_accept_candidate, "published", false))) {
            if (!scr_tune_workbench_queue_render_action(_picker, "accept")) scr_tune_workbench_accept_candidate(_picker);
        }
        return true;
    }
    if (scr_tune_picker_rect_contains(_picker.candidate_cancel_rect, _gui_x, _gui_y)) {
        _picker.workbench_status_candidate = "";
        if (_picker.candidate_active) {
            if (scr_tune_workbench_queue_render_action(_picker, "cancel")) return true;
            var _published = bool(scr_tune_struct_get(_picker.candidate_data, "published", false));
            if (scr_tune_workbench_discard_candidate(_picker)) {
                _picker.candidate_message = _published ? "Candidate staging removed; tune remains accepted." : "Candidate cancelled.";
            }
        }
        return true;
    }
    if (scr_tune_picker_rect_contains(scr_tune_picker_get_instance_var(_picker, "candidate_import_rect", undefined), _gui_x, _gui_y)) {
        var _picker_start_us = get_timer();
        var _selection = ui_select_file("ABC files|*.abc");
        // The native picker blocks game steps; retain the preview position on cancellation.
        if (_picker.audio_preview.active) _picker.audio_preview.start_ms += (get_timer() - _picker_start_us) * 0.001;
        if (_selection.status == "cancelled") return true;
        _picker.workbench_status_candidate = "";
        if (_selection.status != "selected") {
            scr_tune_picker_set_instance_var(_picker, "candidate_message",
                string(scr_tune_struct_get(_selection, "message", "File selection is not supported on this platform.")));
            return true;
        }
        if (!scr_tune_workbench_queue_render_action(_picker, "replace", _selection.path)) {
            scr_tune_workbench_import_path(_picker, _selection.path);
        }
        return true;
    }
    if (scr_tune_picker_rect_contains(scr_tune_picker_get_instance_var(_picker, "candidate_view_rect", undefined), _gui_x, _gui_y)) {
        var _active = bool(scr_tune_picker_get_instance_var(_picker, "candidate_active", false));
        var _candidate = scr_tune_picker_get_instance_var(_picker, "candidate_data", {});
        if (!_active && string(scr_tune_struct_get(_candidate, "status", "")) != "ready") {
            scr_tune_picker_set_instance_var(_picker, "candidate_message", string(scr_tune_struct_get(_candidate, "message", "No candidate has been imported.")));
            return true;
        }
        if (!_active && !scr_tune_workbench_refresh_candidate(_picker)) return true;
        scr_tune_workbench_preview_stop(_picker);
        scr_tune_picker_set_instance_var(_picker, "candidate_active", !_active);
        if (!scr_tune_picker_sync_selected_entry_ui() && _active) scr_tune_workbench_sync_preview_fields(undefined);
        scr_tune_picker_set_instance_var(_picker, "candidate_message", "");
        scr_tune_picker_set_instance_var(_picker, "detail_tab", _active ? "Overview" : "Diagnostics");
        scr_tune_picker_set_instance_var(_picker, "detail_cache_uid", "");
        scr_tune_picker_set_instance_var(_picker, "detail_scroll_offset", 0);
        return true;
    }
    return false;
}

/// @function scr_tune_picker_handle_click(_gui_x, _gui_y)
/// @description Route clicks to candidate import/review, tune selection, details, filters, or set-builder actions.
/// @param {real} _gui_x  GUI mouse x at click
/// @param {real} _gui_y  GUI mouse y at click
/// @returns {bool}  true if click was handled
/// @reads   global.tune_library, global.player_tune_overrides, global.selected_player_tune_channel, candidate state
/// @writes  candidate selection, global.tune_selection, global.selected_player_tune_channel, picker view/preview state, current player's tune_overrides.json
/// @objects obj_tune_picker (read+write)
/// @callers obj_tune_picker Mouse_1 event
function scr_tune_picker_handle_click(_gui_x, _gui_y)
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var layout = scr_tune_picker_get_instance_var(picker, "view_layout", undefined);
    if (!is_struct(layout)) {
        if (!scr_tune_picker_refresh_visible_rows()) return false;
        layout = scr_tune_picker_get_instance_var(picker, "view_layout", undefined);
    }
    if (!is_struct(layout)) return false;

    var filter_prev_rect = scr_tune_struct_get(layout, "filter_prev_rect", undefined);
    var filter_value_rect = scr_tune_struct_get(layout, "filter_value_rect", undefined);
    var filter_next_rect = scr_tune_struct_get(layout, "filter_next_rect", undefined);
    var search_rect = scr_tune_struct_get(layout, "search_rect", undefined);
    var category_rect = scr_tune_struct_get(layout, "category_rect", undefined);
    var meter_rect = scr_tune_struct_get(layout, "meter_rect", undefined);
    var sort_rect = scr_tune_struct_get(layout, "sort_rect", undefined);
    var sets_rect = scr_tune_struct_get(layout, "sets_rect", undefined);
    var reload_rect = scr_tune_struct_get(layout, "reload_rect", undefined);
    var scrollbar_rect = scr_tune_struct_get(layout, "scrollbar_rect", undefined);
    var rows_rect = scr_tune_struct_get(layout, "rows_rect", undefined);
    var right_pane_rect = scr_tune_struct_get(layout, "right_pane_rect", undefined);
    var bounds = scr_tune_struct_get(layout, "bounds", undefined);
    var row_height = real(scr_tune_struct_get(layout, "row_height", 0));
    var row_gap = real(scr_tune_struct_get(layout, "row_gap", 0));
    var layout_visible_rows = floor(real(scr_tune_struct_get(layout, "visible_rows", 1)));
    var view_mode = string(scr_tune_picker_get_instance_var(picker, "view_mode", "tunes"));

    if (view_mode == "tunes") {
        scr_tune_picker_set_instance_var(picker, "candidate_import_rect", scr_tune_struct_get(layout, "import_rect", undefined));
        scr_tune_picker_set_instance_var(picker, "candidate_view_rect", scr_tune_struct_get(layout, "candidate_rect", undefined));
        if (scr_tune_workbench_handle_candidate_click(_gui_x, _gui_y)) return true;
    }

    // --- Sets mode: route right pane clicks first ---
    if (view_mode == "sets" && is_struct(right_pane_rect)) {
        if (scr_set_builder_handle_click_right(_gui_x, _gui_y)) return true;
    } else if (view_mode == "tunes" && is_struct(right_pane_rect)
        && scr_tune_picker_rect_contains(right_pane_rect, _gui_x, _gui_y)) {
        scr_tune_picker_set_instance_var(picker, "detail_scroll_focused", true);
        var _detail_entry = bool(scr_tune_picker_get_instance_var(picker, "candidate_active", false))
            ? scr_tune_workbench_candidate_entry(scr_tune_picker_get_instance_var(picker, "candidate_data", {}))
            : scr_tune_picker_get_selected_entry();
        if (is_struct(_detail_entry) && scr_tune_workbench_handle_detail_click(_detail_entry, _gui_x, _gui_y)) return true;
    }

    // --- Browser controls and the preserved set-builder route ---
    if (view_mode == "sets") {
        if (scr_tune_picker_rect_contains(sets_rect, _gui_x, _gui_y)
            || scr_tune_picker_rect_contains(filter_prev_rect, _gui_x, _gui_y)
            || scr_tune_picker_rect_contains(filter_value_rect, _gui_x, _gui_y)
            || scr_tune_picker_rect_contains(filter_next_rect, _gui_x, _gui_y)) {
            scr_tune_picker_set_instance_var(picker, "view_mode", "tunes");
            scr_tune_picker_set_instance_var(picker, "view_list_scroll_focused", true);
            scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", false);
            scr_tune_picker_set_instance_var(picker, "set_builder_scroll_offset", 0);
            scr_tune_picker_set_instance_var(picker, "view_layout", undefined); // force layout rebuild
            scr_tune_picker_refresh_visible_rows();
            return true;
        }
    } else {
        if (scr_tune_picker_rect_contains(search_rect, _gui_x, _gui_y)) {
            scr_tune_picker_set_instance_var(picker, "view_search_focused", true);
            keyboard_string = "";
            return true;
        }
        if (scr_tune_picker_rect_contains(filter_prev_rect, _gui_x, _gui_y)) {
            scr_tune_picker_cycle_filter_rhythm(-1);
            return true;
        }
        if (scr_tune_picker_rect_contains(filter_value_rect, _gui_x, _gui_y)
            || scr_tune_picker_rect_contains(filter_next_rect, _gui_x, _gui_y)) {
            scr_tune_picker_cycle_filter_rhythm(1);
            return true;
        }
        if (scr_tune_picker_rect_contains(category_rect, _gui_x, _gui_y)) {
            scr_tune_picker_cycle_filter_option("view_filter_category", "view_category_options", 1);
            return true;
        }
        if (scr_tune_picker_rect_contains(meter_rect, _gui_x, _gui_y)) {
            scr_tune_picker_cycle_filter_option("view_filter_meter", "view_meter_options", 1);
            return true;
        }
        if (scr_tune_picker_rect_contains(sort_rect, _gui_x, _gui_y)) {
            var _sort_mode = string(scr_tune_picker_get_instance_var(picker, "view_sort_mode", "title_asc"));
            scr_tune_picker_set_sort_mode(_sort_mode == "title_desc" ? "title_asc" : "title_desc");
            return true;
        }
        if (scr_tune_picker_rect_contains(sets_rect, _gui_x, _gui_y)) {
            scr_tune_workbench_preview_stop(picker);
            var _leaving_candidate = bool(scr_tune_picker_get_instance_var(picker, "candidate_active", false));
            scr_tune_picker_set_instance_var(picker, "candidate_active", false);
            scr_tune_picker_set_instance_var(picker, "detail_tab", "Overview");
            scr_tune_picker_set_instance_var(picker, "detail_cache_uid", "");
            scr_tune_picker_set_instance_var(picker, "view_mode", "sets");
            if (_leaving_candidate) {
                var _slot = floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_sel_slot", -1)));
                if (!scr_set_builder_sync_fields_from_slot(_slot) && !scr_tune_picker_sync_selected_entry_ui()) {
                    scr_tune_workbench_sync_preview_fields(undefined);
                }
            }
            scr_tune_picker_set_instance_var(picker, "view_search_focused", false);
            scr_tune_picker_set_instance_var(picker, "view_list_scroll_focused", false);
            scr_tune_picker_set_instance_var(picker, "detail_scroll_focused", false);
            scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", true);
            var player_set_speed = variable_global_exists("player_set_bpm_percent") ? real(global.player_set_bpm_percent) : 1.0;
            scr_tune_picker_set_instance_var(picker, "_sb_set_bpm_percent", clamp(player_set_speed, 0.5, 2.0));
            scr_tune_picker_set_instance_var(picker, "set_builder_scroll_offset", 0);
            scr_tune_picker_set_instance_var(picker, "view_layout", undefined); // force layout rebuild
            scr_tune_picker_refresh_visible_rows();
            return true;
        }
        if (scr_tune_picker_rect_contains(reload_rect, _gui_x, _gui_y)) {
            scr_regenerate_tune_library();
            return true;
        }
    }

    if (scr_tune_picker_rect_contains(scrollbar_rect, _gui_x, _gui_y)) {
        var filtered_indices = scr_tune_picker_get_instance_var(picker, "view_filtered_indices", []);
        var total = array_length(filtered_indices);
        var visible_rows = max(1, floor(real(scr_tune_picker_get_instance_var(picker, "view_visible_rows", 1))));
        var max_scroll = max(total - visible_rows, 0);

        if (max_scroll > 0) {
            var scrollbar_h = real(scr_tune_struct_get(scrollbar_rect, "h", 0));
            var scrollbar_y1 = real(scr_tune_struct_get(scrollbar_rect, "y1", 0));
            var _arrow_h = min(18, max(14, floor(scrollbar_h * 0.08)));
            if (_gui_y < scrollbar_y1 + _arrow_h) {
                scr_tune_picker_scroll_rows(-1);
                scr_tune_picker_set_instance_var(picker, "view_list_scroll_focused", true);
                scr_tune_picker_refresh_visible_rows();
                return true;
            }
            if (_gui_y > real(scr_tune_struct_get(scrollbar_rect, "y2", 0)) - _arrow_h) {
                scr_tune_picker_scroll_rows(1);
                scr_tune_picker_set_instance_var(picker, "view_list_scroll_focused", true);
                scr_tune_picker_refresh_visible_rows();
                return true;
            }

            var _track_y1 = scrollbar_y1 + _arrow_h + 2;
            var _track_y2 = real(scr_tune_struct_get(scrollbar_rect, "y2", 0)) - _arrow_h - 2;
            var _track_h = max(1, _track_y2 - _track_y1);
            var handle_h = max(20, floor((_track_h * visible_rows) / max(total, 1)));
            handle_h = min(handle_h, _track_h);

            var handle_y = _track_y1;
            if (_track_h > handle_h) {
                handle_y += floor((_track_h - handle_h) * (real(scr_tune_picker_get_instance_var(picker, "view_scroll_offset", 0)) / max_scroll));
            }

            if (_gui_y < handle_y) scr_tune_picker_scroll_rows(-visible_rows);
            else if (_gui_y > handle_y + handle_h) scr_tune_picker_scroll_rows(visible_rows);
            scr_tune_picker_set_instance_var(picker, "view_list_scroll_focused", true);
            scr_tune_picker_refresh_visible_rows();
        }

        return true;
    }

    if (scr_tune_picker_rect_contains(rows_rect, _gui_x, _gui_y)) {
        var row_stride = row_height + row_gap;
        var local_y = _gui_y - real(scr_tune_struct_get(rows_rect, "y1", 0));
        var row_idx = floor(local_y / row_stride);

        if (row_idx >= 0 && row_idx < layout_visible_rows) {
            var row_top = real(scr_tune_struct_get(rows_rect, "y1", 0)) + (row_idx * row_stride);
            if (_gui_y <= row_top + row_height) {
                var source_idx = scr_tune_picker_get_visible_source_index(row_idx);
                if (source_idx >= 0) {
                    if (view_mode == "sets") {
                        scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", true);
                        // Append the clicked tune to the set builder slot list
                        var lib_tunes = scr_tune_library_get_tunes(scr_tune_picker_get_library(picker));
                        if (is_array(lib_tunes) && source_idx < array_length(lib_tunes)) {
                            var add_entry = lib_tunes[source_idx];
                            scr_set_builder_append_tune(
                                string(scr_tune_struct_get(add_entry, "filename", "")),
                                real(scr_tune_struct_get(add_entry, "tempo_default", 120)),
                                1.0,
                                scr_tune_picker_get_tune_title(add_entry)
                            );
                        }
                    } else {
                        scr_tune_workbench_preview_stop(picker);
                        scr_tune_picker_set_instance_var(picker, "candidate_active", false);
                        scr_tune_picker_set_instance_var(picker, "detail_tab", "Overview");
                        scr_tune_picker_set_instance_var(picker, "detail_cache_uid", "");
                        scr_tune_picker_set_instance_var(picker, "view_list_scroll_focused", true);
                        scr_tune_picker_activate_index(source_idx);
                    }
                    return true;
                }
            }
        }

        return true;
    }

    return scr_tune_picker_rect_contains(bounds, _gui_x, _gui_y);
}

/// @function scr_tune_picker_draw_canvas()
/// @description Draw the two-row browser, candidate browser entry, set builder and selected inspection pane.
/// @returns {bool} True when the canvas was drawn.
/// @reads   global.tune_library, global.tune_selection, global.selected_player_tune_channel, global.player_tune_overrides, picker candidate state
/// @writes  obj_tune_picker view/detail caches and dynamic score-preview sprites
/// @objects obj_tune_picker (read+write), obj_field_base (legacy row hide)
/// @callers obj_tune_picker Draw GUI event
function scr_tune_picker_draw_canvas()
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var tune_layer_id = layer_get_id("tune_window_layer");
    if (tune_layer_id == -1 || !layer_get_visible(tune_layer_id)) return false;

    var layout = scr_tune_picker_get_instance_var(picker, "view_layout", undefined);
    if (!is_struct(layout)) {
        if (!scr_tune_picker_refresh_visible_rows()) return false;
        layout = scr_tune_picker_get_instance_var(picker, "view_layout", undefined);
    }
    if (!is_struct(layout)) return false;

    var library = scr_tune_picker_get_library(picker);
    var tunes = scr_tune_library_get_tunes(library);
    if (!is_array(tunes)) return false;

    var filtered_indices = scr_tune_picker_get_instance_var(picker, "view_filtered_indices", undefined);
    if (!is_array(filtered_indices)) {
        scr_tune_picker_rebuild_view_model();
        filtered_indices = scr_tune_picker_get_instance_var(picker, "view_filtered_indices", []);
    }

    var filter_prev_rect = scr_tune_struct_get(layout, "filter_prev_rect", undefined);
    var filter_value_rect = scr_tune_struct_get(layout, "filter_value_rect", undefined);
    var filter_next_rect = scr_tune_struct_get(layout, "filter_next_rect", undefined);
    var sort_rect = scr_tune_struct_get(layout, "sort_rect", undefined);
    var reload_rect = scr_tune_struct_get(layout, "reload_rect", undefined);
    var info_rect = scr_tune_struct_get(layout, "info_rect", undefined);
    var rows_rect = scr_tune_struct_get(layout, "rows_rect", undefined);
    var scrollbar_rect = scr_tune_struct_get(layout, "scrollbar_rect", undefined);
    var right_pane_rect = scr_tune_struct_get(layout, "right_pane_rect", undefined);
    var row_height = real(scr_tune_struct_get(layout, "row_height", 56));
    var row_gap = real(scr_tune_struct_get(layout, "row_gap", 6));
    var layout_visible_rows = floor(real(scr_tune_struct_get(layout, "visible_rows", 1)));
    var search_rect = scr_tune_struct_get(layout, "search_rect", undefined);
    var category_rect = scr_tune_struct_get(layout, "category_rect", undefined);
    var meter_rect = scr_tune_struct_get(layout, "meter_rect", undefined);
    var sets_rect = scr_tune_struct_get(layout, "sets_rect", undefined);
    var import_rect = scr_tune_struct_get(layout, "import_rect", undefined);
    var candidate_rect = scr_tune_struct_get(layout, "candidate_rect", undefined);

    var gui_x = scr_tune_picker_get_mouse_gui_x();
    var gui_y = scr_tune_picker_get_mouse_gui_y();
    var view_mode = string(scr_tune_picker_get_instance_var(picker, "view_mode", "tunes"));
    var filter_key = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_filter_rhythm", "all"))));
    var category_key = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_filter_category", "all"))));
    var meter_key = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_filter_meter", "all"))));
    var search_text = string(scr_tune_picker_get_instance_var(picker, "view_search_text", ""));
    var sort_mode = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "view_sort_mode", "title_asc"))));
    var selected_id = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "selected_tune_id", ""))));
    var total_visible = array_length(filtered_indices);
    var total_tunes = array_length(tunes);
    var visible_rows = max(1, floor(real(scr_tune_picker_get_instance_var(picker, "view_visible_rows", layout_visible_rows))));
    var scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(picker, "view_scroll_offset", 0))));
    var control_scale = real(scr_tune_struct_get(layout, "control_scale", 0.58));
    var info_scale = real(scr_tune_struct_get(layout, "info_scale", 0.50));
    var title_scale = real(scr_tune_struct_get(layout, "title_scale", 0.87));
    var meta_scale = real(scr_tune_struct_get(layout, "meta_scale", 0.75));
    var row_pad_top = real(scr_tune_struct_get(layout, "row_pad_top", 7));
    var row_line_gap = real(scr_tune_struct_get(layout, "row_line_gap", 4));
    var row_pad_bottom = real(scr_tune_struct_get(layout, "row_pad_bottom", 7));
    var row_split_ratio = real(scr_tune_struct_get(layout, "row_split_ratio", 0.50));
    var meta_column_ratios = scr_tune_struct_get(layout, "meta_column_ratios", [0.25, 0.11, 0.12, 0.20, 0.17, 0.15]);

    // In sets mode: widen title, show only the rhythm column
    if (view_mode == "sets") {
        row_split_ratio = 0.75;
        meta_column_ratios = [1.0];
    } else {
        row_split_ratio = 0.64;
        meta_column_ratios = [1.0];
    }

    draw_set_halign(fa_left);
    draw_set_valign(fa_top);

    var filter_prev_hover = scr_tune_picker_rect_contains(filter_prev_rect, gui_x, gui_y);
    var filter_value_hover = scr_tune_picker_rect_contains(filter_value_rect, gui_x, gui_y);
    var filter_next_hover = scr_tune_picker_rect_contains(filter_next_rect, gui_x, gui_y);
    var search_hover = scr_tune_picker_rect_contains(search_rect, gui_x, gui_y);
    var category_hover = scr_tune_picker_rect_contains(category_rect, gui_x, gui_y);
    var meter_hover = scr_tune_picker_rect_contains(meter_rect, gui_x, gui_y);
    var sort_hover = scr_tune_picker_rect_contains(sort_rect, gui_x, gui_y);
    var sets_hover = scr_tune_picker_rect_contains(sets_rect, gui_x, gui_y);
    var reload_hover = scr_tune_picker_rect_contains(reload_rect, gui_x, gui_y);

    scr_tune_picker_draw_box(search_rect, spr_cell_dark, search_hover, scr_tune_picker_get_instance_var(picker, "view_search_focused", false));
    scr_tune_picker_draw_box(category_rect, spr_cell_dark, category_hover, category_key != "all");
    scr_tune_picker_draw_box(meter_rect, spr_cell_dark, meter_hover, meter_key != "all");
    scr_tune_picker_draw_box(filter_prev_rect, spr_cell_dark, filter_prev_hover, false);
    scr_tune_picker_draw_box(filter_next_rect, spr_cell_dark, filter_next_hover, false);
    scr_tune_picker_draw_box(sort_rect, spr_cell_dark, sort_hover, false);
    scr_tune_picker_draw_box(sets_rect, spr_cell_dark, sets_hover, view_mode == "sets");
    scr_tune_picker_draw_box(reload_rect, spr_cell_dark, reload_hover, false);

    scr_tune_picker_draw_center_text(filter_prev_rect, "<", fnt_button, c_white, control_scale);
    scr_tune_picker_draw_center_text(filter_next_rect, ">", fnt_button, c_white, control_scale);
    scr_tune_picker_draw_center_text(reload_rect, "R", fnt_button, reload_hover ? c_yellow : c_ltgray, control_scale);

    if (view_mode == "sets") {
        scr_tune_picker_draw_center_text(search_rect, "Search tunes", fnt_button, c_ltgray, control_scale);
        scr_tune_picker_draw_center_text(filter_value_rect, "Filters apply in tune browser", fnt_button, c_ltgray, control_scale);
        scr_tune_picker_draw_center_text(category_rect, "Category", fnt_button, c_ltgray, control_scale);
        scr_tune_picker_draw_center_text(meter_rect, "Meter", fnt_button, c_ltgray, control_scale);

        var slot_count = array_length(scr_tune_picker_get_instance_var(picker, "set_builder_slots", []));
        var slots_label = "Slots: " + string(slot_count) + "/" + string(scr_set_builder_get_max_slots());
        slots_label = scr_tune_picker_fit_text_scaled(slots_label, real(scr_tune_struct_get(sort_rect, "w", 0)) - 12, control_scale);
        scr_tune_picker_draw_center_text(sort_rect, slots_label, fnt_button, c_ltgray, control_scale);
        scr_tune_picker_draw_center_text(sets_rect, "Back to Tunes", fnt_button, c_white, control_scale);

        draw_set_font(fnt_button);
        draw_set_color(c_ltgray);
        var sets_info = "Tap a tune to add  |  " + string(total_visible) + " tunes";
        sets_info = scr_tune_picker_fit_text_scaled(sets_info, real(scr_tune_struct_get(info_rect, "w", 0)) - 4, info_scale);
        scr_tune_picker_draw_text_scaled(real(scr_tune_struct_get(info_rect, "x1", 0)) + 2, real(scr_tune_struct_get(info_rect, "y1", 0)) + 7, sets_info, info_scale, info_scale);
    } else {
        scr_tune_picker_draw_box(import_rect, spr_cell_dark, scr_tune_picker_rect_contains(import_rect, gui_x, gui_y), false);
        scr_tune_picker_draw_center_text(import_rect, "Import ABC", fnt_button, c_white, control_scale);
        // Search and metadata filters are applied to the derived index, never to tune sources at draw time.
        var search_label = "Search: " + ((search_text == "") ? "click to type" : search_text);
        search_label = scr_tune_picker_fit_text_scaled(search_label, real(search_rect.w) - 16, control_scale);
        draw_set_halign(fa_left);
        scr_tune_picker_draw_text_scaled(real(search_rect.x1) + 8, real(search_rect.y1) + 11, search_label, control_scale, control_scale);

        scr_tune_picker_draw_box(filter_value_rect, spr_cell_dark, filter_value_hover, filter_key != "all");
        var filter_label = "Rhythm: " + scr_tune_picker_get_rhythm_label(filter_key);
        draw_set_font(fnt_button);
        filter_label = scr_tune_picker_fit_text_scaled(filter_label, real(scr_tune_struct_get(filter_value_rect, "w", 0)) - 12, control_scale);
        scr_tune_picker_draw_center_text(filter_value_rect, filter_label, fnt_button, c_ltgray, control_scale);

        var category_label = "Category: " + scr_tune_picker_format_label(category_key == "all" ? "all" : category_key);
        var meter_label = "Meter: " + ((meter_key == "all") ? "All" : meter_key);
        scr_tune_picker_draw_center_text(category_rect, scr_tune_picker_fit_text_scaled(category_label, category_rect.w - 12, control_scale), fnt_button, c_ltgray, control_scale);
        scr_tune_picker_draw_center_text(meter_rect, scr_tune_picker_fit_text_scaled(meter_label, meter_rect.w - 12, control_scale), fnt_button, c_ltgray, control_scale);

        var sort_label = scr_tune_picker_fit_text_scaled("Title " + ((sort_mode == "title_desc") ? "Z-A" : "A-Z"), real(scr_tune_struct_get(sort_rect, "w", 0)) - 12, control_scale);
        scr_tune_picker_draw_center_text(sort_rect, sort_label, fnt_button, c_ltgray, control_scale);
        scr_tune_picker_draw_center_text(sets_rect, "Sets", fnt_button, c_ltgray, control_scale);

        var start_display = (total_visible > 0) ? (scroll_offset + 1) : 0;
        var end_display = min(scroll_offset + visible_rows, total_visible);
        var info_text = string(start_display) + "-" + string(end_display) + " of " + string(total_visible);
        if (total_visible != total_tunes) {
            info_text += " filtered";
        }

        var selected_entry = scr_tune_picker_get_selected_entry();
        if (bool(scr_tune_picker_get_instance_var(picker, "candidate_active", false))) {
            info_text += " | Reviewing candidate";
        } else if (is_struct(selected_entry)) {
            info_text += " | " + scr_tune_picker_get_tune_title(selected_entry);
            var selected_part_label = scr_tune_picker_get_part_label(selected_entry, scr_tune_picker_get_selected_part_channel());
            if (string_length(selected_part_label) > 0) {
                info_text += " | " + selected_part_label;
            }
        }

        draw_set_font(fnt_button);
        draw_set_color(c_ltgray);
        info_text = scr_tune_picker_fit_text_scaled(info_text, real(scr_tune_struct_get(info_rect, "w", 0)) - 4, info_scale);
        scr_tune_picker_draw_text_scaled(real(scr_tune_struct_get(info_rect, "x1", 0)) + 2, real(scr_tune_struct_get(info_rect, "y1", 0)) + 7, info_text, info_scale, info_scale);
        if (is_struct(candidate_rect)) {
            var candidate_entry = scr_tune_workbench_candidate_entry(scr_tune_picker_get_instance_var(picker, "candidate_data", {}));
            scr_tune_picker_draw_box(candidate_rect, noone, scr_tune_picker_rect_contains(candidate_rect, gui_x, gui_y),
                bool(scr_tune_picker_get_instance_var(picker, "candidate_active", false)));
            draw_set_font(fnt_setting);
            var candidate_label = "Candidate: " + scr_tune_picker_get_tune_title(candidate_entry);
            candidate_label = scr_tune_picker_fit_text_scaled(candidate_label, max(1, candidate_rect.w - 20), title_scale);
            scr_tune_picker_draw_center_text(candidate_rect, candidate_label, fnt_setting, c_white, title_scale);
        }
    }

    if (total_visible <= 0) {
        draw_set_font(fnt_setting);
        draw_set_color(c_ltgray);
        var empty_text = (total_tunes <= 0) ? "Tune library unavailable or empty."
            : "No tunes match the current search and filters.";
        var empty_scale = 0.40;
        var empty_w = string_width(empty_text) * empty_scale;
        var empty_h = string_height(empty_text) * empty_scale;
        var empty_x = real(scr_tune_struct_get(rows_rect, "x1", 0)) + max(8, floor((real(scr_tune_struct_get(rows_rect, "w", 0)) - empty_w) * 0.5));
        var empty_y = real(scr_tune_struct_get(rows_rect, "y1", 0)) + max(12, floor((real(scr_tune_struct_get(rows_rect, "h", 0)) - empty_h) * 0.5));
        scr_tune_picker_draw_text_scaled(empty_x, empty_y, empty_text, empty_scale, empty_scale);
        draw_set_color(c_white);
        if (is_struct(right_pane_rect)) {
            if (view_mode == "sets") {
                scr_set_builder_draw_right_pane(
                    real(scr_tune_struct_get(right_pane_rect, "x1", 0)),
                    real(scr_tune_struct_get(right_pane_rect, "y1", 0)),
                    real(scr_tune_struct_get(right_pane_rect, "x2", 0)),
                    real(scr_tune_struct_get(right_pane_rect, "y2", 0)),
                    layout
                );
            } else {
                scr_tune_workbench_draw_pane(right_pane_rect, gui_x, gui_y);
            }
        }
        return true;
    }

    var row_stride = row_height + row_gap;
    var row_x_pad = 10;

    for (var row = 0; row < visible_rows; row++) {
        var source_idx = scr_tune_picker_get_visible_source_index(row);
        if (source_idx < 0 || source_idx >= total_tunes) break;

        var rows_x1 = real(scr_tune_struct_get(rows_rect, "x1", 0));
        var rows_x2 = real(scr_tune_struct_get(rows_rect, "x2", 0));
        var rows_y1 = real(scr_tune_struct_get(rows_rect, "y1", 0));
        var row_y1 = rows_y1 + (row * row_stride);
        var row_rect = scr_tune_picker_make_rect(rows_x1, row_y1, rows_x2, row_y1 + row_height);
        var hovered = scr_tune_picker_rect_contains(row_rect, gui_x, gui_y);
        var entry = tunes[source_idx];
        var tune_id = scr_tune_picker_get_tune_id(entry);
        // In sets mode rows are clickable to append (not select); in tunes mode show selection highlight
        var is_selected = (view_mode == "tunes")
            && !bool(scr_tune_picker_get_instance_var(picker, "candidate_active", false))
            && (string_length(selected_id) > 0 && tune_id == selected_id);

        scr_tune_picker_draw_box(row_rect, noone, hovered, is_selected, true);

        if (is_selected) {
            draw_set_alpha(1);
            draw_set_color(make_color_rgb(124, 197, 118));
            draw_rectangle(row_rect.x1 + 4, row_rect.y1 + 4, row_rect.x1 + 8, row_rect.y2 - 4, false);
            draw_set_color(c_white);
        }

        // In sets mode, draw a small "+" badge to signal append behaviour
        if (view_mode == "sets" && hovered) {
            draw_set_alpha(0.80);
            draw_set_color(make_color_rgb(80, 160, 100));
            draw_rectangle(row_rect.x2 - 22, row_rect.y1 + 4, row_rect.x2 - 4, row_rect.y2 - 4, false);
            draw_set_alpha(1);
            scr_tune_picker_draw_center_text(
                scr_tune_picker_make_rect(row_rect.x2 - 22, row_rect.y1 + 4, row_rect.x2 - 4, row_rect.y2 - 4),
                "+", fnt_button, c_white, control_scale
            );
        }

        var inner_left = row_rect.x1 + row_x_pad;
        var inner_right = row_rect.x2 - row_x_pad;
        var split_x = inner_left + floor((inner_right - inner_left) * row_split_ratio);
        var title_left = inner_left;
        var title_right = max(title_left + 40, split_x - 8);
        var meta_left = min(inner_right - 40, split_x + 8);
        var meta_right = inner_right;

        var title_h = max(1, floor(string_height("Ag") * title_scale));
        var meta_h = max(1, floor(string_height("Ag") * meta_scale));
        var line_h = max(title_h, meta_h);
        var line_y = row_rect.y1 + max(row_pad_top, floor((row_rect.h - line_h) * 0.5));
        var title_line_y = line_y + floor((line_h - title_h) * 0.5);
        var meta_line_y = line_y + floor((line_h - meta_h) * 0.5);

        draw_set_font(fnt_setting);
        draw_set_color(c_white);
        var title_width = max(20, title_right - title_left);
        var title_text = scr_tune_picker_fit_text_scaled(scr_tune_picker_get_tune_title(entry), title_width, title_scale);
        scr_tune_picker_draw_text_scaled(title_left, title_line_y, title_text, title_scale, title_scale);

        // Right half reserves fixed columns for future tune stats fields.
        draw_set_font(fnt_measure);
        draw_set_color(make_color_rgb(162, 168, 178));

        var part_label = is_selected
            ? scr_tune_picker_get_part_label(entry, scr_tune_picker_get_selected_part_channel())
            : "";
        var meta_cells = (view_mode == "sets")
            ? scr_tune_picker_get_tune_meta_cells(entry, part_label)
            : [scr_tune_picker_get_tune_meta_line(entry) + "  |  "
                + string(scr_tune_struct_get(entry, "player_part_count", 1)) + " parts"];
        var col_x = meta_left;
        var divider_col = make_color_rgb(122, 125, 127);
        draw_set_alpha(160 / 255);
        for (var ci = 0; ci < array_length(meta_column_ratios) && ci < array_length(meta_cells); ci++) {
            var ratio = real(meta_column_ratios[ci]);
            var col_w = floor((meta_right - meta_left) * ratio);
            var col_x2 = (ci == array_length(meta_column_ratios) - 1) ? meta_right : min(meta_right, col_x + col_w);

            if (ci > 0) {
                draw_set_color(divider_col);
                draw_line(col_x, row_rect.y1 + 6, col_x, row_rect.y2 - 6);
            }

            draw_set_alpha(1);
            draw_set_color(make_color_rgb(162, 168, 178));
            var cell_pad = 4;
            var cell_text_max = max(10, (col_x2 - col_x) - (cell_pad * 2));
            var cell_text = scr_tune_picker_fit_text_scaled(meta_cells[ci], cell_text_max, meta_scale);
            scr_tune_picker_draw_text_scaled(col_x + cell_pad, meta_line_y, cell_text, meta_scale, meta_scale);

            draw_set_alpha(160 / 255);
            col_x = col_x2;
        }
        draw_set_alpha(1);
    }

    var max_scroll = max(total_visible - visible_rows, 0);
    if (max_scroll > 0) {
        var scrollbar_h = real(scr_tune_struct_get(scrollbar_rect, "h", 0));
        var scrollbar_y1 = real(scr_tune_struct_get(scrollbar_rect, "y1", 0));
        var scrollbar_x1 = real(scr_tune_struct_get(scrollbar_rect, "x1", 0));
        var scrollbar_x2 = real(scr_tune_struct_get(scrollbar_rect, "x2", 0));
        var _arrow_h = min(18, max(14, floor(scrollbar_h * 0.08)));
        var _up_rect = scr_tune_picker_make_rect(scrollbar_x1, scrollbar_y1, scrollbar_x2, scrollbar_y1 + _arrow_h);
        var _down_rect = scr_tune_picker_make_rect(scrollbar_x1, real(scr_tune_struct_get(scrollbar_rect, "y2", 0)) - _arrow_h, scrollbar_x2, real(scr_tune_struct_get(scrollbar_rect, "y2", 0)));
        scr_tune_picker_draw_box(scrollbar_rect, spr_cell_dark, scr_tune_picker_rect_contains(scrollbar_rect, gui_x, gui_y), false);
        scr_tune_picker_draw_box(_up_rect, spr_cell_dark, scr_tune_picker_rect_contains(_up_rect, gui_x, gui_y), false);
        scr_tune_picker_draw_box(_down_rect, spr_cell_dark, scr_tune_picker_rect_contains(_down_rect, gui_x, gui_y), false);
        scr_tune_picker_draw_center_text(_up_rect, "^", fnt_button, c_white, 0.36);
        scr_tune_picker_draw_center_text(_down_rect, "v", fnt_button, c_white, 0.36);

        var _track_y1 = real(_up_rect.y2) + 2;
        var _track_y2 = real(_down_rect.y1) - 2;
        var _track_h = max(1, _track_y2 - _track_y1);
        var handle_h = max(20, floor((_track_h * visible_rows) / total_visible));
        handle_h = min(handle_h, _track_h);
        var handle_y = _track_y1;
        if (_track_h > handle_h) {
            handle_y += floor((_track_h - handle_h) * (scroll_offset / max_scroll));
        }

        var handle_rect = scr_tune_picker_make_rect(scrollbar_x1 + 2, handle_y, scrollbar_x2 - 2, handle_y + handle_h);
        scr_tune_picker_draw_box(handle_rect, spr_cell_dark, scr_tune_picker_rect_contains(handle_rect, gui_x, gui_y), false, true);
    }

    draw_set_color(c_white);
    draw_set_alpha(1);
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);

    // Draw set builder right pane in sets mode
    if (view_mode == "sets" && is_struct(right_pane_rect)) {
        var _rp1 = right_pane_rect;
        scr_set_builder_draw_right_pane(real(scr_tune_struct_get(_rp1, "x1", 0)), real(scr_tune_struct_get(_rp1, "y1", 0)), real(scr_tune_struct_get(_rp1, "x2", 0)), real(scr_tune_struct_get(_rp1, "y2", 0)), layout);
    } else if (view_mode == "tunes" && is_struct(right_pane_rect)) {
        scr_tune_workbench_draw_pane(right_pane_rect, gui_x, gui_y);
    }

    return true;
}

/// @function scr_tune_picker_refresh_visible_rows()
/// @description Rebuild the view model and trigger a canvas redraw. Main entry point after any state change that affects the displayed list.
/// @returns {bool}  true on success
/// @reads   none
/// @writes  none (mutates picker view model vars)
/// @objects obj_tune_picker (write)
/// @callers scr_tune_picker_select_index, scr_tune_picker_set_filter_rhythm, scr_tune_picker_scroll_rows, scr_tune_picker_sync_selected_entry_ui
function scr_tune_picker_refresh_visible_rows()
{
    var picker = instance_find(obj_tune_picker, 0);
    if (picker == noone) return false;

    var library = scr_tune_picker_get_library(picker);
    var tunes = scr_tune_library_get_tunes(library);
    if (!is_array(tunes)) {
        return false;
    }

    var has_custom_canvas = scr_tune_picker_update_canvas_layout();
    scr_tune_picker_rebuild_view_model();

    if (has_custom_canvas) {
        return true;
    }

    // Find field and checkbox instances belonging to the tune window layer
    var fields = array_create(0);
    var checks = array_create(0);

    // Maps to pair fields and checkboxes: keyed by field_ID/button_ID (preferred), then ui_num (fallback)
    var field_map = {};
    var check_map = {};

    // Determine tune window layer index (if available)
    var tune_layer = -1;
    if (is_undefined(GetLayerIndexFromName) == false) tune_layer = GetLayerIndexFromName("tune_window_layer");

    // Collect fields
    var field_count = instance_number(obj_field_base);
    for (var fi = 0; fi < field_count; fi++) {
        var field_inst = instance_find(obj_field_base, fi);
        if (field_inst == noone) continue;

        var field_ui_name = string(scr_tune_instance_get(field_inst, "ui_name", ""));
        var field_ui_layer = real(scr_tune_instance_get(field_inst, "ui_layer_num", -1));
        if (field_ui_name != "" && string_pos("obj_tune_field_", field_ui_name) == 1) {
            if (tune_layer < 0 || field_ui_layer == tune_layer) {
                array_push(fields, field_inst);

                var field_id_raw = scr_tune_instance_get(field_inst, "field_ID", undefined);
                if (!is_undefined(field_id_raw)) {
                    var fk = string(field_id_raw);
                    if (is_undefined(field_map[$ fk])) {
                        field_map[$ fk] = field_inst;
                    } else {
                        show_debug_message("Warning: duplicate field_ID in tune picker: " + fk);
                    }
                }
                else {
                    var ui_num_raw = scr_tune_instance_get(field_inst, "ui_num", undefined);
                    if (!is_undefined(ui_num_raw)) {
                        var uk = string(ui_num_raw);
                        if (is_undefined(field_map[$ uk])) {
                            field_map[$ uk] = field_inst;
                        } else {
                            show_debug_message("Warning: duplicate ui_num for fields: " + uk);
                        }
                    }
                }
            }
        }
    }

    // Collect checkbox buttons
    var check_count = instance_number(obj_btn_check);
    for (var ci = 0; ci < check_count; ci++) {
        var check_inst = instance_find(obj_btn_check, ci);
        if (check_inst == noone) continue;

        var check_ui_name = string(scr_tune_instance_get(check_inst, "ui_name", ""));
        var check_ui_layer = real(scr_tune_instance_get(check_inst, "ui_layer_num", -1));
        if (check_ui_name != "" && string_pos("obj_tune_checkbox_", check_ui_name) == 1) {
            if (tune_layer < 0 || check_ui_layer == tune_layer) {
                array_push(checks, check_inst);

                var button_id_raw = scr_tune_instance_get(check_inst, "button_ID", undefined);
                if (!is_undefined(button_id_raw)) {
                    var bk = string(button_id_raw);
                    if (is_undefined(check_map[$ bk])) {
                        check_map[$ bk] = check_inst;
                    } else {
                        show_debug_message("Warning: duplicate button_ID in tune picker: " + bk);
                    }
                }
                else {
                    var ui_num_raw2 = scr_tune_instance_get(check_inst, "ui_num", undefined);
                    if (!is_undefined(ui_num_raw2)) {
                        var uk2 = string(ui_num_raw2);
                        if (is_undefined(check_map[$ uk2])) {
                            check_map[$ uk2] = check_inst;
                        } else {
                            show_debug_message("Warning: duplicate ui_num for checks: " + uk2);
                        }
                    }
                }
            }
        }
    }

    // Sort by y-position so row 1 is top (fallback for un-keyed rows)
    array_sort(fields, function(a, b) {
        return real(scr_tune_instance_get(a, "y", 0)) - real(scr_tune_instance_get(b, "y", 0));
    });
    array_sort(checks, function(a, b) {
        return real(scr_tune_instance_get(a, "y", 0)) - real(scr_tune_instance_get(b, "y", 0));
    });

    scr_tune_picker_set_instance_var(picker, "view_visible_rows", max(1, max(array_length(fields), array_length(checks))));
    scr_tune_picker_rebuild_view_model();

    var selected_tune_id = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "selected_tune_id", ""))));

    var filtered_indices = array_create(0);
    var scroll_offset = 0;
    var picker_filtered_indices = scr_tune_picker_get_instance_var(picker, "view_filtered_indices", undefined);
    if (is_array(picker_filtered_indices)) {
        filtered_indices = picker_filtered_indices;
        scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(picker, "view_scroll_offset", 0))));
    } else {
        for (var fi = 0; fi < array_length(tunes); fi++) {
            array_push(filtered_indices, fi);
        }
    }

    var max_rows = max(array_length(fields), array_length(checks));

    // Populate rows using explicit ui_num mapping when available; otherwise fallback to positional pairing
    for (var i = 0; i < max_rows; i++)
    {
        var row_key = string(i + 1); // ui_num expected to be 1-based
        var f = (!is_undefined(field_map[$ row_key])) ? field_map[$ row_key] : (i < array_length(fields) ? fields[i] : noone);
        var c = (!is_undefined(check_map[$ row_key])) ? check_map[$ row_key] : (i < array_length(checks) ? checks[i] : noone);

        var source_idx = -1;
        var source_pos = scroll_offset + i;
        if (source_pos >= 0 && source_pos < array_length(filtered_indices)) {
            source_idx = floor(real(filtered_indices[source_pos]));
        }

        if (source_idx >= 0 && source_idx < array_length(tunes))
        {
            var t = tunes[source_idx];
            var tune_id = scr_tune_picker_get_tune_id(t);
            var row_selected = (string_length(selected_tune_id) > 0 && tune_id == selected_tune_id);

            if (f != noone) {
                with (f) {
                    field_contents = scr_tune_picker_get_tune_title(t);
                    field_value = source_idx;
                    visible = true;
                }
            }

            if (c != noone) {
                with (c) {
                    tune_filename = variable_struct_exists(t, "filename") ? string(variable_struct_get(t, "filename")) : ""; // attach metadata for debugging
                    button_click_value = source_idx;
                    button_checked = row_selected ? 1 : 0;
                    image_index = row_selected ? 3 : 0;
                    visible = true;
                }
            }
        }
        else
        {
            if (f != noone) with (f) { visible = false; }
            if (c != noone) with (c) { button_checked = 0; image_index = 0; visible = false; }
        }
    }

    return true;
}

function scr_tune_picker_populate()
{
    var library = scr_load_tune_library();
    var library_tunes = scr_tune_library_get_tunes(library);

    // Store globally so OK button can access it
    global.tune_library = library;

    // Also attach the library to the picker instance and reset selection
    var picker = instance_find(obj_tune_picker, 0);
    var previous_selected_id = "";
    var previous_selected_part_channel = -1;
    if (picker != noone)
    {
        previous_selected_id = string_lower(string_trim(string(scr_tune_picker_get_instance_var(picker, "selected_tune_id", ""))));
        previous_selected_part_channel = floor(real(scr_tune_picker_get_instance_var(picker, "selected_part_channel", -1)));

        if (string_length(previous_selected_id) <= 0
            && is_array(scr_tune_library_get_tunes(scr_tune_picker_get_library(picker)))) {
            var old_tunes = scr_tune_library_get_tunes(scr_tune_picker_get_library(picker));
            var old_idx = floor(real(scr_tune_picker_get_instance_var(picker, "selected_index", -1)));
            if (old_idx >= 0 && old_idx < array_length(old_tunes)) {
                previous_selected_id = scr_tune_picker_get_tune_id(old_tunes[old_idx]);
            }
        }

        scr_tune_picker_set_instance_var(picker, "library", library);
        scr_tune_picker_set_instance_var(picker, "selected_index", -1);
        scr_tune_picker_set_instance_var(picker, "selected_tune_id", "");
        scr_tune_picker_set_instance_var(picker, "selected_tune_filename", "");
        scr_tune_picker_set_instance_var(picker, "selected_part_channel", -1);
        // Always open picker in tunes mode so the user can select a tune after playing a set
        scr_tune_picker_set_instance_var(picker, "view_mode", "tunes");
        scr_tune_picker_set_instance_var(picker, "view_layout", undefined); // force layout rebuild
    }

    if (picker != noone && string_length(previous_selected_id) > 0) {
        var restored = scr_tune_picker_set_selected_by_id(previous_selected_id);
        if (restored && previous_selected_part_channel >= 2) {
            var restored_entry = scr_tune_picker_get_selected_entry();
            if (is_struct(restored_entry)) {
                scr_tune_picker_set_selected_part_channel(restored_entry, previous_selected_part_channel);
            }
        }
    } else if (picker != noone && variable_global_exists("tune_selection") && global.tune_selection >= 0) {
        scr_tune_picker_set_selected_by_index(global.tune_selection);
    }

    if (picker != noone) {
        scr_tune_picker_sync_selected_entry_ui();
    }

    return scr_tune_picker_refresh_visible_rows();
}


// Helper: Recursively scan a folder and return an array of JSON file paths
function scr_tune_scan_dir(_folder)
{
    var found = array_create(0);
    if (string_copy(_folder, string_length(_folder), 1) != "/") _folder += "/";

    // A manifest-bearing folder is one tune; do not scan its artifacts as separate tunes.
    if (tune_manifest_exists(_folder)) {
        array_push(found, _folder + TUNE_MANIFEST_FILENAME);
        return found;
    }

    var search = _folder + "*";

    // Enumerate folders only. A tune is admitted above only when its manifest exists.
    // Collect all subdir paths BEFORE recursing — file_find_* uses a single global handle
    // and recursion would clobber it, causing the loop to stop after the first entry.
    var subdirs = array_create(0);
    var entry = file_find_first(search, fa_directory);
    if (entry != "") {
        while (entry != "") {
            if (string_copy(entry, 1, 1) != ".") {
                var fp = _folder + entry;
                if (directory_exists(fp)) array_push(subdirs, fp);
            }
            entry = file_find_next();
        }
        file_find_close();
    }
    for (var d = 0; d < array_length(subdirs); d++) {
		if (string_lower(subdirs[d] + "/") == string_lower(scr_path("tunes") + "_incoming/")) continue;
        show_debug_message("  found subdir: " + subdirs[d] + ", recursing");
        var sub = scr_tune_scan_dir(subdirs[d]);
        for (var k = 0; k < array_length(sub); k++) array_push(found, sub[k]);
    }

    return found;
}


// Build a tune library JSON file by scanning a folder (and subfolders) for tune JSONs
// Example: scr_build_tune_library("tunes/");
function scr_build_tune_library(_root_folder, _source = "workspace")
{
    if (is_undefined(_root_folder) || _root_folder == "") _root_folder = scr_path("tunes");
    // Normalize folder path
    if (string_copy(_root_folder, string_length(_root_folder), 1) != "/") _root_folder += "/";
    var files = scr_tune_scan_dir(_root_folder);
    var tunes = array_create(0);
	show_debug_message(string(files));
    for (var i = 0; i < array_length(files); i++) {
        var fp = files[i];

        var fp_lower = string_lower(string(fp));
        if (string_pos(TUNE_MANIFEST_FILENAME, fp_lower) > 0) {
            var manifest_dir = string_replace(fp, TUNE_MANIFEST_FILENAME, "");
            var manifest = tune_manifest_read(manifest_dir);
            if (!is_struct(manifest)) {
                show_debug_message("WARNING: Could not read tune manifest: " + string(fp));
                continue;
            }

            var manifest_artifacts = variable_struct_exists(manifest, "artifacts")
                ? variable_struct_get(manifest, "artifacts") : undefined;
            var compiled_name = is_struct(manifest_artifacts)
                ? string(scr_tune_struct_get(manifest_artifacts, "compiled", "")) : "";
            if (compiled_name == "") {
                show_debug_message("WARNING: Tune manifest has no compiled artifact: " + string(fp));
                continue;
            }

            var compiled_path = manifest_dir + compiled_name;
            var compiled = scr_tune_parse_json_file(compiled_path);
            if (!is_struct(compiled)) {
                show_debug_message("WARNING: Could not read compiled tune: " + compiled_path);
                continue;
            }

            var _structure = scr_tune_struct_get(compiled, "structure", {});
            var _measures = scr_tune_struct_get(_structure, "measures", []);
            var _events = scr_tune_struct_get(compiled, "events", {});
            var _voices = scr_tune_struct_get(compiled, "voices", []);
            var _has_pickup = false;
            for (var measure_index = 0; measure_index < array_length(_measures); measure_index++) {
                if (string(scr_tune_struct_get(_measures[measure_index], "pickup_role", "")) == "pickup_head") {
                    _has_pickup = true;
                    break;
                }
            }
            var _diagnostics = tune_compiled_validate(compiled);
            var _counts = scr_tune_struct_get(_diagnostics, "counts", {});
            var _diagnostic_counts = {
                error: real(scr_tune_struct_get(_counts, "error", 0)),
                warning: real(scr_tune_struct_get(_counts, "warning", 0)),
                info: real(scr_tune_struct_get(_counts, "info", 0))
            };
            var manifest_entry = {};
            var manifest_category = string(scr_tune_struct_get(manifest, "category", ""));
            if (string_trim(manifest_category) == "") {
                var manifest_source = scr_tune_struct_get(manifest, "source", {});
                var manifest_abc_name = string(scr_tune_struct_get(manifest_source, "abc", ""));
                if (manifest_abc_name != "" && file_exists(manifest_dir + manifest_abc_name)) {
                    var manifest_headers = abc_parse_headers(tune_shadow_read_text(manifest_dir + manifest_abc_name));
                    manifest_category = string(scr_tune_struct_get(manifest_headers, "g", ""));
                }
            }
            var score_status = scr_tune_library_score_image_status(manifest_dir);
            variable_struct_set(manifest_entry, "filename", string_replace(compiled_path, _root_folder, ""));
            variable_struct_set(manifest_entry, "source", string(_source));
            variable_struct_set(manifest_entry, "tune_uid", string(scr_tune_struct_get(manifest, "tune_uid", "")));
            variable_struct_set(manifest_entry, "title", scr_tune_struct_get(manifest, "title", ""));
            variable_struct_set(manifest_entry, "composer", scr_tune_struct_get(manifest, "composer", ""));
            variable_struct_set(manifest_entry, "rhythm_type", scr_tune_struct_get(manifest, "rhythm_type", ""));
            variable_struct_set(manifest_entry, "category", manifest_category);
            variable_struct_set(manifest_entry, "tempo_default", scr_tune_struct_get(manifest, "tempo_default", "120"));
            variable_struct_set(manifest_entry, "meter", scr_tune_struct_get(manifest, "meter", "4/4"));
            variable_struct_set(manifest_entry, "parts", scr_tune_struct_get(_structure, "parts", []));
            variable_struct_set(manifest_entry, "measures_total", array_length(_measures));
            variable_struct_set(manifest_entry, "voices", _voices);
            variable_struct_set(manifest_entry, "has_pickup", _has_pickup);
            variable_struct_set(manifest_entry, "tags", scr_tune_struct_get(manifest, "tags", []));
            variable_struct_set(manifest_entry, "last_played", "");
            variable_struct_set(manifest_entry, "best_score", "");
            variable_struct_set(manifest_entry, "compiled_ok", !tune_diagnostics_has_errors(_diagnostics));
            variable_struct_set(manifest_entry, "diagnostic_counts", _diagnostic_counts);
            variable_struct_set(manifest_entry, "score_status", score_status.status);
            variable_struct_set(manifest_entry, "score_available", score_status.available);
            variable_struct_set(manifest_entry, "score_image_count", score_status.image_count);
            variable_struct_set(manifest_entry, "manifest_backed", true);

            var manifest_channels = [];
            if (is_struct(_events)) {
                var compiled_voices = variable_struct_get_names(_events);
                for (var cv = 0; cv < array_length(compiled_voices); cv++) {
                    var channel = scr_tune_picker_voice_to_part_channel(compiled_voices[cv]);
                    if (channel >= 2 && channel <= 5) array_push(manifest_channels, channel);
                }
            }
            if (array_length(manifest_channels) <= 0) manifest_channels = [2];
            array_sort(manifest_channels, function(a, b) { return real(a) - real(b); });
            variable_struct_set(manifest_entry, "player_part_channels", manifest_channels);
            variable_struct_set(manifest_entry, "player_part_count", array_length(manifest_channels));

            array_push(tunes, manifest_entry);
            continue;
        }

        var f = file_text_open_read(fp);
        if (f < 0) {
            show_debug_message("WARNING: Could not open tune file: " + string(fp));
            continue;
        }

        var raw = "";
        while (!file_text_eof(f)) {
            raw += file_text_read_string(f);
            file_text_readln(f);
        }
        file_text_close(f);

        // Skip empty files
        if (raw == "" || string_trim(raw) == "") {
            show_debug_message("WARNING: Empty tune file: " + string(fp));
            continue;
        }

        var data = 0;
        try {
            data = json_parse(raw);
        } catch (e) {
            show_debug_message("WARNING: Invalid JSON in tune file: " + string(fp) + " - " + string(e));
            continue;
        }
        var meta = {};

        // Support multiple tune file formats:
        // - { "tune": { ... }, "events": [ ... ] }  (preferred)
        // - [ ... ]  (events array only)
        if (is_struct(data) && variable_struct_exists(data, "tune")) {
            meta = variable_struct_get(data, "tune");
        }
        else if (is_array(data)) {
            // Older / minimal files containing only events array: proceed with empty metadata
            meta = {};
        }
        else if (is_struct(data) && variable_struct_exists(data, "events")) {
            // Has events but no named tune object
            if (variable_struct_exists(data, "tune")) meta = variable_struct_get(data, "tune"); else meta = {};
        }
        else {
            show_debug_message("WARNING: Invalid tune JSON (not 'tune' or 'events'): " + string(fp));
            continue;
        }

        var entry = {};

        // Store filename relative to root folder (e.g. "ScotlandTheBrave.json" or "subdir/track.json")
        variable_struct_set(entry, "filename", string_replace(fp, _root_folder, ""));
        variable_struct_set(entry, "source", string(_source));
        variable_struct_set(entry, "tune_uid", "");

        // Preferred fields for display
        var entry_filename = string(scr_tune_struct_get(entry, "filename", ""));
        var meta_title = string(scr_tune_struct_get(meta, "title", ""));
        if (meta_title != "") variable_struct_set(entry, "title", meta_title); else variable_struct_set(entry, "title", string_replace(entry_filename, ".json", ""));
        variable_struct_set(entry, "composer", scr_tune_struct_get(meta, "composer", ""));
        variable_struct_set(entry, "rhythm_type", scr_tune_struct_get(meta, "rhythm_type", scr_tune_struct_get(meta, "rhythm", "")));
        variable_struct_set(entry, "category", scr_tune_struct_get(meta, "category", ""));
        var player_part_channels = scr_tune_picker_collect_player_part_channels(data);
        variable_struct_set(entry, "player_part_channels", player_part_channels);
        variable_struct_set(entry, "player_part_count", array_length(player_part_channels));
        
        // Add tempo and time signature for tune window
        variable_struct_set(entry, "tempo_default", scr_tune_struct_get(meta, "tempo_default", "120"));
        variable_struct_set(entry, "meter", scr_tune_struct_get(meta, "meter", "4/4"));
        variable_struct_set(entry, "parts", []);
        variable_struct_set(entry, "measures_total", 0);
        variable_struct_set(entry, "voices", []);
        variable_struct_set(entry, "has_pickup", false);
        variable_struct_set(entry, "tags", []);
        variable_struct_set(entry, "last_played", "");
        variable_struct_set(entry, "best_score", "");
        variable_struct_set(entry, "compiled_ok", false);
        variable_struct_set(entry, "diagnostic_counts", { error: 1, warning: 0, info: 0 });
        variable_struct_set(entry, "score_status", "missing_manifest");
        variable_struct_set(entry, "score_available", false);
        variable_struct_set(entry, "score_image_count", 0);

        array_push(tunes, entry);
    }

    // Sort by title (case-insensitive) — simple insertion sort for compatibility
    for (var i = 1; i < array_length(tunes); i++) {
        var key = tunes[i];
        var keyTitle = string_lower(string(scr_tune_struct_get(key, "title", "")));
        var j = i - 1;
        while (j >= 0 && string_lower(string(scr_tune_struct_get(tunes[j], "title", ""))) > keyTitle) {
            tunes[j + 1] = tunes[j];
            j -= 1;
        }
        tunes[j + 1] = key;
    }

    show_debug_message("scr_build_tune_library: scanned " + string(array_length(tunes))
        + " " + string(_source) + " tunes from " + _root_folder);
    return { tunes: tunes };
}

// =============================================================================
// Set Builder UI Functions
// =============================================================================

function scr_set_builder_get_picker()
{
    return instance_find(obj_tune_picker, 0);
}

/// Maximum number of slots in the set builder.
function scr_set_builder_get_max_slots()
{
    return 24;
}

/// Append a tune to the set builder slot list (max 24).
function scr_set_builder_append_tune(_filename, _bpm, _swing, _title)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    if (array_length(slots) >= scr_set_builder_get_max_slots()) return false;

    array_push(slots, {
        filename: string(_filename),
        bpm:      real(_bpm),
        swing:    real(_swing),
        title:    string(_title)
    });
    scr_tune_picker_set_instance_var(picker, "set_builder_slots", slots);
    return true;
}

/// Remove slot at the given index, clamping the selection.
function scr_set_builder_remove_slot(_index)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    var idx = floor(real(_index));
    if (idx < 0 || idx >= array_length(slots)) return false;

    array_delete(slots, idx, 1);
    scr_tune_picker_set_instance_var(picker, "set_builder_slots", slots);

    var sel = floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_sel_slot", -1)));
    if (sel >= array_length(slots)) sel = array_length(slots) - 1;
    scr_tune_picker_set_instance_var(picker, "set_builder_sel_slot", sel);

    var scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_scroll_offset", 0))));
    var visible_rows  = max(1, floor(real(scr_tune_picker_get_instance_var(picker, "_sb_slot_visible_rows", 1))));
    var max_scroll    = max(array_length(slots) - visible_rows, 0);
    if (scroll_offset > max_scroll) {
        scr_tune_picker_set_instance_var(picker, "set_builder_scroll_offset", max_scroll);
    }
    return true;
}

/// Swap a slot with its neighbour (delta = -1 for up, +1 for down), updating selection to new position.
function scr_set_builder_move_slot(_index, _delta)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    var idx    = floor(real(_index));
    var target = idx + floor(real(_delta));

    if (idx < 0 || idx >= array_length(slots)) return false;
    if (target < 0 || target >= array_length(slots)) return false;

    var tmp     = slots[idx];
    slots[idx]  = slots[target];
    slots[target] = tmp;

    scr_tune_picker_set_instance_var(picker, "set_builder_slots", slots);
    scr_tune_picker_set_instance_var(picker, "set_builder_sel_slot", target);
    return true;
}

/// @function scr_set_builder_scroll_rows(_delta_rows)
/// @description Scroll the retained set-builder slot list by a number of rows.
/// @param {real} _delta_rows Rows to scroll; positive values move down.
/// @returns {bool} True when the scroll offset changes.
/// @reads obj_tune_picker slot list and visible-row state.
/// @writes obj_tune_picker set_builder_scroll_offset.
/// @objects obj_tune_picker
/// @callers obj_tune_picker Step, scr_set_builder_handle_click_right
function scr_set_builder_scroll_rows(_delta_rows)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var delta = floor(real(_delta_rows));
    if (delta == 0) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    var total = array_length(slots);
    if (total <= 0) return false;

    var visible_rows = max(1, floor(real(scr_tune_picker_get_instance_var(picker, "_sb_slot_visible_rows", 1))));
    var max_scroll = max(total - visible_rows, 0);
    var current_scroll = max(0, floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_scroll_offset", 0))));
    var next_scroll = clamp(current_scroll + delta, 0, max_scroll);
    if (next_scroll == current_scroll) return false;

    scr_tune_picker_set_instance_var(picker, "set_builder_scroll_offset", next_scroll);
    return true;
}

/// Returns true when pointer is over the right-pane slot list or its scrollbar.
function scr_set_builder_is_pointer_over_slots(_gui_x, _gui_y)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;
    if (string(scr_tune_picker_get_instance_var(picker, "view_mode", "tunes")) != "sets") return false;

    var right_pane = scr_tune_struct_get(
        scr_tune_picker_get_instance_var(picker, "view_layout", {}),
        "right_pane_rect", undefined
    );
    if (!is_struct(right_pane)) return false;
    if (!scr_tune_picker_rect_contains(right_pane, _gui_x, _gui_y)) return false;

    var list_y1 = real(scr_tune_picker_get_instance_var(picker, "_sb_slot_list_y1", -1));
    var list_y2 = real(scr_tune_picker_get_instance_var(picker, "_sb_slot_list_y2", -1));
    if (list_y1 < 0 || list_y2 <= list_y1) return false;

    var list_rect = scr_tune_picker_make_rect(
        real(scr_tune_struct_get(right_pane, "x1", 0)),
        list_y1,
        real(scr_tune_struct_get(right_pane, "x2", 0)),
        list_y2
    );
    if (scr_tune_picker_rect_contains(list_rect, _gui_x, _gui_y)) return true;

    var sb_rect = scr_tune_picker_get_instance_var(picker, "_sb_slot_scrollbar_rect", undefined);
    return scr_tune_picker_rect_contains(sb_rect, _gui_x, _gui_y);
}

/// Write the current BPM/swing fields back into the given slot.
function scr_set_builder_sync_slot_from_fields(_slot_idx)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    var idx = floor(real(_slot_idx));
    if (idx < 0 || idx >= array_length(slots)) return false;

    var slot = slots[idx];

    var bpm_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_3");
    if (bpm_inst == noone) bpm_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "tune_BPM_field");
    if (instance_exists(bpm_inst)) {
        slot.bpm = real(scr_tune_instance_get(bpm_inst, "field_value", slot.bpm));
    }

    var swing_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_6");
    if (instance_exists(swing_inst)) {
        slot.swing = real(scr_tune_instance_get(swing_inst, "field_value", slot.swing));
    }

    var grace_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_7");
    if (instance_exists(grace_inst)) {
        var _grace_default = variable_struct_exists(slot, "gracenote_override_ms") ? slot.gracenote_override_ms : 0;
        slot.gracenote_override_ms = real(scr_tune_instance_get(grace_inst, "field_value", _grace_default));
    }

    slots[idx] = slot;
    scr_tune_picker_set_instance_var(picker, "set_builder_slots", slots);
    return true;
}

/// Push a slot's BPM/swing/gracenote into the metronome bar fields.
function scr_set_builder_sync_fields_from_slot(_slot_idx)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    var idx = floor(real(_slot_idx));
    if (idx < 0 || idx >= array_length(slots)) return false;

    var slot = slots[idx];

    var bpm_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_3");
    if (bpm_inst == noone) bpm_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "tune_BPM_field");
    if (instance_exists(bpm_inst)) {
        scr_tune_instance_set(bpm_inst, "field_value",   real(slot.bpm));
        scr_tune_instance_set(bpm_inst, "field_contents", string(slot.bpm));
    }

    var swing_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_6");
    if (instance_exists(swing_inst)) {
        scr_tune_instance_set(swing_inst, "field_value",   real(slot.swing));
        scr_tune_instance_set(swing_inst, "field_contents", string(slot.swing));
    }

    var grace_inst = scr_tune_picker_find_instance_by_ui_name(obj_field_base, "metro_field_7");
    if (instance_exists(grace_inst)) {
        var grace_ms = variable_struct_exists(slot, "gracenote_override_ms") ? real(slot.gracenote_override_ms) : 0;
        scr_tune_instance_set(grace_inst, "field_value",    grace_ms);
        scr_tune_instance_set(grace_inst, "field_contents", string(grace_ms));
    }

    return true;
}

/// When in sets mode with a slot selected, write a changed field value directly
/// into that slot.  Called from field-change handlers (BPM, swing, gracenote).
/// _field_ui_name should be "metro_field_3", "metro_field_6", or "metro_field_7".
/// _new_value is the numeric value that was just applied to the field.
function scr_set_builder_writeback_field_to_selected_slot(_field_ui_name, _new_value)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;
    if (string(scr_tune_picker_get_instance_var(picker, "view_mode", "tunes")) != "sets") return false;

    var sel = floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_sel_slot", -1)));
    if (sel < 0) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    if (sel >= array_length(slots)) return false;

    var slot = slots[sel];
    if (_field_ui_name == "metro_field_3" || _field_ui_name == "tune_BPM_field") {
        slot.bpm = real(_new_value);
    } else if (_field_ui_name == "metro_field_6") {
        slot.swing = real(_new_value);
    } else if (_field_ui_name == "metro_field_7") {
        if (!variable_struct_exists(slot, "gracenote_override_ms")) slot.gracenote_override_ms = 0;
        slot.gracenote_override_ms = real(_new_value);
    } else {
        return false;
    }
    slots[sel] = slot;
    scr_tune_picker_set_instance_var(picker, "set_builder_slots", slots);
    return true;
}

/// Save the current slot list as a set JSON under datafiles/sets/.
/// Returns the written filepath on success, "exists" if a file already exists and confirmation
/// is needed, or "" on failure/validation error.
function scr_set_builder_save(_name)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return "";

    var name = string_trim(string(_name));
    if (string_length(name) <= 0) return "";

    // Sync selected slot from current fields before saving
    var sel = floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_sel_slot", -1)));
    if (sel >= 0) scr_set_builder_sync_slot_from_fields(sel);

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    if (array_length(slots) <= 0) return "";

    var slug = scr_set_slugify(name);
    if (string_length(slug) <= 0) slug = "unnamed_set";

    var folder   = scr_path("sets");
    var filepath = folder + slug + ".json";

    // Check for existing file; require explicit confirm before overwriting
    var confirm = bool(scr_tune_picker_get_instance_var(picker, "set_confirm_overwrite", false));
    if (!confirm && file_exists(filepath)) {
        scr_tune_picker_set_instance_var(picker, "set_confirm_overwrite", true);
        return "exists";
    }
    scr_tune_picker_set_instance_var(picker, "set_confirm_overwrite", false);

    // Build JSON payload
    var tunes_out = [];
    for (var i = 0; i < array_length(slots); i++) {
        var s = slots[i];
        var save_entry = {
            filename:   string(s.filename),
            bpm:        real(s.bpm),
            swing:      string(s.swing),
            transition: { type: "direct" }
        };
        if (variable_struct_exists(s, "gracenote_override_ms") && !is_undefined(s.gracenote_override_ms)) {
            save_entry.gracenote_override_ms = real(s.gracenote_override_ms);
        }
        array_push(tunes_out, save_entry);
    }

    var _bpm_pct = real(scr_tune_picker_get_instance_var(picker, "_sb_set_bpm_percent", 1.0));
    var payload = {
        set:    { title: name, id: slug, description: "" },
        tunes:  tunes_out,
        ending: { type: "none" },
        playback_overrides: { bpm_percent: _bpm_pct }
    };

    if (!directory_exists(folder)) directory_create(folder);

    var f = file_text_open_write(filepath);
    if (f < 0) {
        show_debug_message("scr_set_builder_save: could not open " + filepath + " for writing");
        return "";
    }
    file_text_write_string(f, json_stringify(payload));
    file_text_close(f);

    show_debug_message("scr_set_builder_save: wrote " + filepath);
    return filepath;
}

/// @function scr_set_builder_draw_right_pane(_x1, _y1, _x2, _y2, _layout)
/// @description Draw the set-builder pane, including overflow controls for its slot list.
/// @param {real} _x1 Left pane edge in GUI coordinates.
/// @param {real} _y1 Top pane edge in GUI coordinates.
/// @param {real} _x2 Right pane edge in GUI coordinates.
/// @param {real} _y2 Bottom pane edge in GUI coordinates.
/// @param {struct} _layout Current picker canvas layout.
/// @returns {bool} True when the pane is drawn.
/// @reads obj_tune_picker set-builder state and current pointer position.
/// @writes obj_tune_picker slot-list layout and scrollbar hitboxes.
/// @objects obj_tune_picker
/// @callers scr_tune_picker_draw_canvas
function scr_set_builder_draw_right_pane(_x1, _y1, _x2, _y2, _layout)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return;

    var gui_x = scr_tune_picker_get_mouse_gui_x();
    var gui_y = scr_tune_picker_get_mouse_gui_y();

    var slots            = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    var sel_slot         = floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_sel_slot", -1)));
    var set_name         = string(scr_tune_picker_get_instance_var(picker, "set_name_text", "New Set"));
    var name_editing     = bool(scr_tune_picker_get_instance_var(picker, "set_name_editing", false));
    var confirm_overwrite = bool(scr_tune_picker_get_instance_var(picker, "set_confirm_overwrite", false));
    var slot_count       = array_length(slots);

    var control_scale = real(scr_tune_struct_get(_layout, "control_scale", 0.58));
    var title_scale   = real(scr_tune_struct_get(_layout, "title_scale", 0.87));
    var meta_scale    = real(scr_tune_struct_get(_layout, "meta_scale", 0.75));
    var pad = 8;

    // Pane background
    draw_set_alpha(0.70);
    draw_set_color(make_color_rgb(28, 32, 42));
    draw_rectangle(_x1, _y1, _x2, _y2, false);
    draw_set_alpha(160 / 255);
    draw_set_color(make_color_rgb(122, 125, 127));
    draw_rectangle(_x1, _y1, _x2, _y2, true);
    draw_set_alpha(1);

    // --- Tab bar: Build | Saved ---
    var tab_h      = 24;
    var pane_view  = string(scr_tune_picker_get_instance_var(picker, "_sb_pane_view", "build"));
    var tab_gap    = 4;
    var half_tab_w = floor((_x2 - _x1 - 2 * pad - tab_gap) * 0.5);
    var tab_build_rect = scr_tune_picker_make_rect(_x1 + pad, _y1 + pad, _x1 + pad + half_tab_w, _y1 + pad + tab_h);
    var tab_saved_rect = scr_tune_picker_make_rect(tab_build_rect.x2 + tab_gap, _y1 + pad, _x2 - pad, _y1 + pad + tab_h);
    scr_tune_picker_set_instance_var(picker, "_sb_tab_build_rect", tab_build_rect);
    scr_tune_picker_set_instance_var(picker, "_sb_tab_saved_rect", tab_saved_rect);
    scr_tune_picker_draw_box(tab_build_rect, spr_cell_dark, scr_tune_picker_rect_contains(tab_build_rect, gui_x, gui_y), pane_view == "build", true);
    scr_tune_picker_draw_box(tab_saved_rect, spr_cell_dark, scr_tune_picker_rect_contains(tab_saved_rect, gui_x, gui_y), pane_view == "saved", true);
    scr_tune_picker_draw_center_text(tab_build_rect, "Build", fnt_button, c_white, control_scale);
    scr_tune_picker_draw_center_text(tab_saved_rect, "Saved", fnt_button, c_white, control_scale);

    var content_y1 = _y1 + pad + tab_h + 6;

    if (pane_view == "saved") {
        scr_set_builder_draw_saved_pane(_x1, content_y1, _x2, _y2, _layout, picker, pad, gui_x, gui_y, control_scale, meta_scale);
        draw_set_color(c_white);
        draw_set_alpha(1);
        return;
    }

    // --- Name field ---
    var name_h    = 30;
    var name_rect = scr_tune_picker_make_rect(_x1 + pad, content_y1, _x2 - pad, content_y1 + name_h);
    var name_hover = scr_tune_picker_rect_contains(name_rect, gui_x, gui_y);
    scr_tune_picker_draw_box(name_rect, noone, name_hover, name_editing, true);

    draw_set_font(fnt_button);
    draw_set_color(name_editing ? c_white : c_ltgray);
    var name_display = "Name: " + set_name + (name_editing ? "|" : "");
    draw_set_font(fnt_button);
    var name_th = ceil(string_height("Ag") * control_scale);
    name_display = scr_tune_picker_fit_text_scaled(name_display, name_rect.w - 12, control_scale);
    scr_tune_picker_draw_text_scaled(name_rect.x1 + 6, name_rect.y1 + max(3, floor((name_rect.h - name_th) * 0.5)), name_display, control_scale, control_scale);
    draw_set_color(c_white);

    // --- Save button (anchor drawn first to compute slot_list_y2) ---
    var save_h    = 30;
    var save_rect = scr_tune_picker_make_rect(_x1 + pad, _y2 - pad - save_h, _x2 - pad, _y2 - pad);
    scr_tune_picker_set_instance_var(picker, "_sb_save_rect", save_rect);
    var save_hov    = scr_tune_picker_rect_contains(save_rect, gui_x, gui_y);
    var save_active = (slot_count > 0 && string_length(string_trim(set_name)) > 0);
    scr_tune_picker_draw_box(save_rect, spr_cell_dark, save_hov, save_active, true);
    var save_label = save_active ? "Save Set" : "Save Set (need name + tunes)";
    draw_set_font(fnt_button);
    var save_col = save_active ? c_white : make_color_rgb(90, 100, 115);
    scr_tune_picker_draw_center_text(save_rect, save_label, fnt_button, save_col, control_scale);

    // --- Set speed row ---
    var speed_pct    = real(scr_tune_picker_get_instance_var(picker, "_sb_set_bpm_percent", 1.0));
    var speed_row_h  = 26;
    var speed_row_y1 = name_rect.y2 + 6;
    var speed_row_y2 = speed_row_y1 + speed_row_h;
    var speed_btn_w  = 22;
    var speed_minus_rect = scr_tune_picker_make_rect(_x1 + pad, speed_row_y1 + 2, _x1 + pad + speed_btn_w, speed_row_y2 - 2);
    var speed_plus_rect  = scr_tune_picker_make_rect(_x2 - pad - speed_btn_w, speed_row_y1 + 2, _x2 - pad, speed_row_y2 - 2);
    var speed_label_rect = scr_tune_picker_make_rect(speed_minus_rect.x2 + 2, speed_row_y1, speed_plus_rect.x1 - 2, speed_row_y2);
    scr_tune_picker_set_instance_var(picker, "_sb_speed_minus_rect", speed_minus_rect);
    scr_tune_picker_set_instance_var(picker, "_sb_speed_plus_rect",  speed_plus_rect);

    var sm_hov = scr_tune_picker_rect_contains(speed_minus_rect, gui_x, gui_y);
    var sp_hov = scr_tune_picker_rect_contains(speed_plus_rect,  gui_x, gui_y);
    draw_set_alpha(0.9);
    draw_set_color(sm_hov ? make_color_rgb(80, 100, 130) : make_color_rgb(50, 60, 75));
    draw_rectangle(speed_minus_rect.x1, speed_minus_rect.y1, speed_minus_rect.x2, speed_minus_rect.y2, false);
    draw_set_color(sp_hov ? make_color_rgb(80, 100, 130) : make_color_rgb(50, 60, 75));
    draw_rectangle(speed_plus_rect.x1, speed_plus_rect.y1, speed_plus_rect.x2, speed_plus_rect.y2, false);
    draw_set_alpha(1);
    scr_tune_picker_draw_center_text(speed_minus_rect, "-", fnt_button, c_white, control_scale);
    scr_tune_picker_draw_center_text(speed_plus_rect,  "+", fnt_button, c_white, control_scale);
    var speed_col = (speed_pct == 1.0) ? c_ltgray : make_color_rgb(255, 210, 100);
    scr_tune_picker_draw_center_text(speed_label_rect, "Set speed: " + string(round(speed_pct * 100)) + "%", fnt_button, speed_col, control_scale);

    // --- Slot list ---
    var slot_row_h   = 36;
    var slot_row_gap = 4;
    var btn_w        = 18;
    var btn_gap      = 3;
    var slot_list_y1 = speed_row_y2 + 4;
    var slot_list_y2 = save_rect.y1 - 6;
    var slot_stride  = slot_row_h + slot_row_gap;
    var slot_visible_rows = max(1, floor((max(0, slot_list_y2 - slot_list_y1) + slot_row_gap) / slot_stride));
    var slot_scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_scroll_offset", 0))));
    var slot_max_scroll = max(slot_count - slot_visible_rows, 0);
    slot_scroll_offset = clamp(slot_scroll_offset, 0, slot_max_scroll);
    scr_tune_picker_set_instance_var(picker, "set_builder_scroll_offset", slot_scroll_offset);
    scr_tune_picker_set_instance_var(picker, "set_builder_scroll_max", slot_max_scroll);

    // Store layout info for click handler
    scr_tune_picker_set_instance_var(picker, "_sb_name_rect",      name_rect);
    scr_tune_picker_set_instance_var(picker, "_sb_slot_list_y1",   slot_list_y1);
    scr_tune_picker_set_instance_var(picker, "_sb_slot_list_y2",   slot_list_y2);
    scr_tune_picker_set_instance_var(picker, "_sb_slot_row_h",     slot_row_h);
    scr_tune_picker_set_instance_var(picker, "_sb_slot_row_gap",   slot_row_gap);
    scr_tune_picker_set_instance_var(picker, "_sb_btn_w",          btn_w);
    scr_tune_picker_set_instance_var(picker, "_sb_slot_visible_rows", slot_visible_rows);

    if (slot_count == 0) {
        draw_set_font(fnt_setting);
        var empty_scale = 0.55;
        var empty_text  = "Click a tune to add to set";
        draw_set_color(make_color_rgb(100, 110, 125));
        var etw = string_width(empty_text) * empty_scale;
        var ety = slot_list_y1 + 20;
        var etx = _x1 + max(0, floor(((_x2 - _x1) - etw) * 0.5));
        scr_tune_picker_draw_text_scaled(etx, ety, empty_text, empty_scale, empty_scale);
        draw_set_color(c_white);
    } else {
        for (var draw_i = 0; draw_i < slot_visible_rows; draw_i++) {
            var si = slot_scroll_offset + draw_i;
            if (si >= slot_count) break;

            var sy1 = slot_list_y1 + draw_i * slot_stride;
            var sy2 = sy1 + slot_row_h;
            if (sy1 >= slot_list_y2) break;

            var slot      = slots[si];
            var slot_rect = scr_tune_picker_make_rect(_x1 + pad, sy1, _x2 - pad - ((slot_max_scroll > 0) ? 18 : 0), sy2);
            var slot_hov  = scr_tune_picker_rect_contains(slot_rect, gui_x, gui_y);
            var slot_sel  = (si == sel_slot);
            scr_tune_picker_draw_box(slot_rect, noone, slot_hov, slot_sel, true);

            if (slot_sel) {
                draw_set_alpha(1);
                draw_set_color(make_color_rgb(124, 197, 118));
                draw_rectangle(slot_rect.x1 + 3, slot_rect.y1 + 3, slot_rect.x1 + 6, slot_rect.y2 - 3, false);
                draw_set_color(c_white);
            }

            // Buttons on right: ▲ ▼ ✕
            var bx2      = slot_rect.x2 - 4;
            var b_rem_x1 = bx2 - btn_w;
            var b_dn_x1  = b_rem_x1 - btn_gap - btn_w;
            var b_up_x1  = b_dn_x1  - btn_gap - btn_w;
            var b_cy     = floor(sy1 + (slot_row_h - btn_w) * 0.5);

            var up_rect  = scr_tune_picker_make_rect(b_up_x1,  b_cy, b_up_x1  + btn_w, b_cy + btn_w);
            var dn_rect  = scr_tune_picker_make_rect(b_dn_x1,  b_cy, b_dn_x1  + btn_w, b_cy + btn_w);
            var rem_rect = scr_tune_picker_make_rect(b_rem_x1, b_cy, b_rem_x1 + btn_w, b_cy + btn_w);

            var up_en  = (si > 0);
            var dn_en  = (si < slot_count - 1);

            var up_col  = up_en  ? (scr_tune_picker_rect_contains(up_rect, gui_x, gui_y)  ? make_color_rgb(80, 100, 130) : make_color_rgb(50, 60, 75)) : make_color_rgb(35, 38, 48);
            var dn_col  = dn_en  ? (scr_tune_picker_rect_contains(dn_rect, gui_x, gui_y)  ? make_color_rgb(80, 100, 130) : make_color_rgb(50, 60, 75)) : make_color_rgb(35, 38, 48);
            var rem_col = scr_tune_picker_rect_contains(rem_rect, gui_x, gui_y) ? make_color_rgb(150, 50, 50) : make_color_rgb(90, 35, 35);

            draw_set_alpha(0.9);
            draw_set_color(up_col);
            draw_rectangle(up_rect.x1,  up_rect.y1,  up_rect.x2,  up_rect.y2,  false);
            draw_set_color(dn_col);
            draw_rectangle(dn_rect.x1,  dn_rect.y1,  dn_rect.x2,  dn_rect.y2,  false);
            draw_set_color(rem_col);
            draw_rectangle(rem_rect.x1, rem_rect.y1, rem_rect.x2, rem_rect.y2, false);
            draw_set_alpha(1);

            var btn_lbl_scale = 0.55;
            scr_tune_picker_draw_center_text(up_rect,  chr(9650), fnt_measure, up_en ? c_white : make_color_rgb(55, 65, 85), btn_lbl_scale);
            scr_tune_picker_draw_center_text(dn_rect,  chr(9660), fnt_measure, dn_en ? c_white : make_color_rgb(55, 65, 85), btn_lbl_scale);
            scr_tune_picker_draw_center_text(rem_rect, "x",       fnt_measure, c_white, btn_lbl_scale);

            // Title (single line, vertically centred)
            var title_x1 = slot_rect.x1 + 10;
            var title_x2 = b_up_x1 - 6;
            draw_set_font(fnt_setting);
            draw_set_color(slot_sel ? c_white : c_ltgray);
            var title_th  = ceil(string_height("Ag") * title_scale);
            var content_y = floor(sy1 + (slot_row_h - title_th) * 0.5);
            var slot_title = scr_tune_picker_fit_text_scaled(string(slot.title), max(10, title_x2 - title_x1), title_scale);
            scr_tune_picker_draw_text_scaled(title_x1, content_y, slot_title, title_scale, title_scale);

            draw_set_color(c_white);
        }

        if (slot_max_scroll > 0) {
            var sb_w = 14;
            var sb_rect = scr_tune_picker_make_rect(_x2 - pad - sb_w, slot_list_y1, _x2 - pad, slot_list_y2);
            scr_tune_picker_set_instance_var(picker, "_sb_slot_scrollbar_rect", sb_rect);
            scr_tune_picker_draw_box(sb_rect, spr_cell_dark, scr_tune_picker_rect_contains(sb_rect, gui_x, gui_y), false, true);

            var sb_h = real(scr_tune_struct_get(sb_rect, "h", 0));
            var _arrow_h = min(18, max(14, floor(sb_h * 0.08)));
            var _sb_y1 = real(scr_tune_struct_get(sb_rect, "y1", 0));
            var _sb_y2 = real(scr_tune_struct_get(sb_rect, "y2", 0));
            var _sb_x1 = real(scr_tune_struct_get(sb_rect, "x1", 0));
            var _sb_x2 = real(scr_tune_struct_get(sb_rect, "x2", 0));
            var _up_rect = scr_tune_picker_make_rect(_sb_x1, _sb_y1, _sb_x2, _sb_y1 + _arrow_h);
            var _down_rect = scr_tune_picker_make_rect(_sb_x1, _sb_y2 - _arrow_h, _sb_x2, _sb_y2);
            scr_tune_picker_draw_box(_up_rect, spr_cell_dark, scr_tune_picker_rect_contains(_up_rect, gui_x, gui_y), false);
            scr_tune_picker_draw_box(_down_rect, spr_cell_dark, scr_tune_picker_rect_contains(_down_rect, gui_x, gui_y), false);
            scr_tune_picker_draw_center_text(_up_rect, "^", fnt_button, c_white, 0.34);
            scr_tune_picker_draw_center_text(_down_rect, "v", fnt_button, c_white, 0.34);

            var _track_y1 = real(_up_rect.y2) + 2;
            var _track_y2 = real(_down_rect.y1) - 2;
            var _track_h = max(1, _track_y2 - _track_y1);
            var handle_h = max(20, floor((_track_h * slot_visible_rows) / max(slot_count, 1)));
            handle_h = min(handle_h, _track_h);
            var handle_y = _track_y1;
            if (_track_h > handle_h) {
                handle_y += floor((_track_h - handle_h) * (slot_scroll_offset / slot_max_scroll));
            }

            var handle_rect = scr_tune_picker_make_rect(
                _sb_x1 + 1,
                handle_y,
                _sb_x2 - 1,
                handle_y + handle_h
            );
            scr_tune_picker_draw_box(handle_rect, noone, scr_tune_picker_rect_contains(handle_rect, gui_x, gui_y), true, true);
        } else {
            scr_tune_picker_set_instance_var(picker, "_sb_slot_scrollbar_rect", undefined);
            scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", false);
        }
    }

    // --- Overwrite confirm overlay ---
    if (confirm_overwrite) {
        var ov_h    = 58;
        var ov_rect = scr_tune_picker_make_rect(_x1 + pad, save_rect.y1 - ov_h - 4, _x2 - pad, save_rect.y1 - 4);
        scr_tune_picker_set_instance_var(picker, "_sb_confirm_rect", ov_rect);

        draw_set_alpha(0.94);
        draw_set_color(make_color_rgb(62, 28, 28));
        draw_rectangle(ov_rect.x1, ov_rect.y1, ov_rect.x2, ov_rect.y2, false);
        draw_set_alpha(1);
        draw_set_color(make_color_rgb(180, 80, 80));
        draw_rectangle(ov_rect.x1, ov_rect.y1, ov_rect.x2, ov_rect.y2, true);

        scr_tune_picker_draw_center_text(
            scr_tune_picker_make_rect(ov_rect.x1, ov_rect.y1 + 2, ov_rect.x2, ov_rect.y1 + 24),
            "File exists — overwrite?", fnt_button, c_white, control_scale
        );

        var btn_half = floor((ov_rect.w - 12) * 0.5);
        var yes_rect = scr_tune_picker_make_rect(ov_rect.x1 + 4, ov_rect.y1 + 28, ov_rect.x1 + 4 + btn_half, ov_rect.y2 - 4);
        var no_rect  = scr_tune_picker_make_rect(ov_rect.x1 + 4 + btn_half + 4, ov_rect.y1 + 28, ov_rect.x2 - 4, ov_rect.y2 - 4);
        scr_tune_picker_set_instance_var(picker, "_sb_confirm_yes_rect", yes_rect);
        scr_tune_picker_set_instance_var(picker, "_sb_confirm_no_rect",  no_rect);

        scr_tune_picker_draw_box(yes_rect, spr_cell_dark, scr_tune_picker_rect_contains(yes_rect, gui_x, gui_y), false, true);
        scr_tune_picker_draw_box(no_rect,  spr_cell_dark, scr_tune_picker_rect_contains(no_rect,  gui_x, gui_y), false, true);
        scr_tune_picker_draw_center_text(yes_rect, "Yes", fnt_button, c_white, control_scale);
        scr_tune_picker_draw_center_text(no_rect,  "No",  fnt_button, c_white, control_scale);
    }

    draw_set_color(c_white);
    draw_set_alpha(1);
}

/// Handle a click inside the right pane of the set builder.
/// @function scr_set_builder_handle_click_right(_gui_x, _gui_y)
/// @description Route right-pane clicks to set controls, slot actions, and the shared slot scroll state.
/// @param {real} _gui_x Pointer x in GUI coordinates.
/// @param {real} _gui_y Pointer y in GUI coordinates.
/// @returns {bool} True when the click is consumed.
/// @reads obj_tune_picker set-builder layout and slots.
/// @writes obj_tune_picker set-builder selection, scroll focus, and slot list.
/// @objects obj_tune_picker
/// @callers scr_tune_picker_handle_click
function scr_set_builder_handle_click_right(_gui_x, _gui_y)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var right_pane = scr_tune_struct_get(
        scr_tune_picker_get_instance_var(picker, "view_layout", {}),
        "right_pane_rect", undefined
    );
    if (!is_struct(right_pane)) return false;
    if (!scr_tune_picker_rect_contains(right_pane, _gui_x, _gui_y)) return false;

    // --- Overwrite confirm overlay takes priority ---
    var confirm = bool(scr_tune_picker_get_instance_var(picker, "set_confirm_overwrite", false));
    if (confirm) {
        var yes_rect = scr_tune_picker_get_instance_var(picker, "_sb_confirm_yes_rect", undefined);
        var no_rect  = scr_tune_picker_get_instance_var(picker, "_sb_confirm_no_rect",  undefined);

        if (scr_tune_picker_rect_contains(yes_rect, _gui_x, _gui_y)) {
            var saved = scr_set_builder_save(string(scr_tune_picker_get_instance_var(picker, "set_name_text", "")));
            if (string_length(saved) > 0 && saved != "exists") {
                show_debug_message("Set saved: " + saved);
            }
            return true;
        }
        if (scr_tune_picker_rect_contains(no_rect, _gui_x, _gui_y)) {
            scr_tune_picker_set_instance_var(picker, "set_confirm_overwrite", false);
            return true;
        }
        return true; // consume click while overlay is open
    }

    // --- Tab bar clicks ---
    var tab_build_rect_c = scr_tune_picker_get_instance_var(picker, "_sb_tab_build_rect", undefined);
    var tab_saved_rect_c = scr_tune_picker_get_instance_var(picker, "_sb_tab_saved_rect", undefined);
    if (scr_tune_picker_rect_contains(tab_build_rect_c, _gui_x, _gui_y)) {
        scr_tune_picker_set_instance_var(picker, "_sb_pane_view", "build");
        return true;
    }
    if (scr_tune_picker_rect_contains(tab_saved_rect_c, _gui_x, _gui_y)) {
        scr_tune_picker_set_instance_var(picker, "_sb_pane_view", "saved");
        scr_tune_picker_set_instance_var(picker, "_sb_saved_sets", undefined); // force rescan on next draw
        return true;
    }

    // --- Saved sets pane clicks ---
    var pane_view_c = string(scr_tune_picker_get_instance_var(picker, "_sb_pane_view", "build"));
    if (pane_view_c == "saved") {
        var saved_sets_c = scr_tune_picker_get_instance_var(picker, "_sb_saved_sets", undefined);
        if (is_array(saved_sets_c)) {
            var sc_row_h   = real(scr_tune_picker_get_instance_var(picker, "_sb_saved_sets_row_h",  32));
            var sc_row_gap = real(scr_tune_picker_get_instance_var(picker, "_sb_saved_sets_row_gap", 4));
            var sc_y1      = real(scr_tune_picker_get_instance_var(picker, "_sb_saved_sets_y1",      0));
            var sc_stride  = sc_row_h + sc_row_gap;
            var sc_x1 = real(scr_tune_struct_get(right_pane, "x1", 0));
            var sc_x2 = real(scr_tune_struct_get(right_pane, "x2", 0));
            var sc_pad = 8;
            var sc_load_w = 44;
            var sc_del_w = 44;
            var sc_gap_w = 4;
            var pending_delete = string(scr_tune_picker_get_instance_var(picker, "_sb_delete_confirm_filepath", ""));
            for (var sc_i = 0; sc_i < array_length(saved_sets_c); sc_i++) {
                var sc_sy1  = sc_y1 + sc_i * sc_stride;
                var sc_row  = scr_tune_picker_make_rect(sc_x1 + sc_pad, sc_sy1, sc_x2 - sc_pad, sc_sy1 + sc_row_h);
                if (!scr_tune_picker_rect_contains(sc_row, _gui_x, _gui_y)) continue;
                var sc_load = scr_tune_picker_make_rect(sc_row.x2 - sc_load_w - 2, sc_row.y1 + 4, sc_row.x2 - 2, sc_row.y2 - 4);
                var sc_del  = scr_tune_picker_make_rect(sc_load.x1 - sc_gap_w - sc_del_w, sc_row.y1 + 4, sc_load.x1 - sc_gap_w, sc_row.y2 - 4);
                var sc_file = string(scr_tune_struct_get(saved_sets_c[sc_i], "filepath", ""));
                var row_is_pending = (string_length(pending_delete) > 0 && pending_delete == sc_file);

                if (row_is_pending) {
                    var sc_yes = scr_tune_picker_make_rect(sc_del.x1, sc_del.y1, sc_del.x1 + floor((sc_del.w - sc_gap_w) * 0.5), sc_del.y2);
                    var sc_no  = scr_tune_picker_make_rect(sc_yes.x2 + sc_gap_w, sc_del.y1, sc_del.x2, sc_del.y2);
                    if (scr_tune_picker_rect_contains(sc_yes, _gui_x, _gui_y)) {
                        var deleted = scr_set_builder_delete_saved_file(sc_file);
                        scr_tune_picker_set_instance_var(picker, "_sb_delete_confirm_filepath", "");
                        if (deleted) {
                            scr_tune_picker_set_instance_var(picker, "_sb_saved_sets", undefined);
                        }
                        return true;
                    }
                    if (scr_tune_picker_rect_contains(sc_no, _gui_x, _gui_y)) {
                        scr_tune_picker_set_instance_var(picker, "_sb_delete_confirm_filepath", "");
                        return true;
                    }
                }

                if (scr_tune_picker_rect_contains(sc_load, _gui_x, _gui_y)) {
                    scr_set_builder_load_from_file(sc_file);
                    scr_tune_picker_set_instance_var(picker, "_sb_delete_confirm_filepath", "");
                    return true;
                }
                if (scr_tune_picker_rect_contains(sc_del, _gui_x, _gui_y)) {
                    if (row_is_pending) {
                        scr_tune_picker_set_instance_var(picker, "_sb_delete_confirm_filepath", "");
                    } else {
                        scr_tune_picker_set_instance_var(picker, "_sb_delete_confirm_filepath", sc_file);
                    }
                }
                return true;
            }
        }
        return true; // click consumed in saved pane
    }

    // --- Name field ---
    var name_rect = scr_tune_picker_get_instance_var(picker, "_sb_name_rect", undefined);
    if (scr_tune_picker_rect_contains(name_rect, _gui_x, _gui_y)) {
        scr_tune_picker_set_instance_var(picker, "set_name_editing", true);
        keyboard_string = "";
        return true;
    }
    // Click outside name field stops editing
    scr_tune_picker_set_instance_var(picker, "set_name_editing", false);

    // --- Set speed −/+ ---
    var speed_minus_r = scr_tune_picker_get_instance_var(picker, "_sb_speed_minus_rect", undefined);
    var speed_plus_r  = scr_tune_picker_get_instance_var(picker, "_sb_speed_plus_rect",  undefined);
    if (scr_tune_picker_rect_contains(speed_minus_r, _gui_x, _gui_y)) {
        var cur_sp = real(scr_tune_picker_get_instance_var(picker, "_sb_set_bpm_percent", 1.0));
        var new_sp = clamp(round((cur_sp - 0.05) * 100) / 100, 0.5, 2.0);
        scr_tune_picker_set_instance_var(picker, "_sb_set_bpm_percent", new_sp);
        global.player_set_bpm_percent = new_sp;
        var save_player_settings_script = asset_get_index("scoring_player_settings_save_for_player");
        if (script_exists(save_player_settings_script)) {
            script_execute(save_player_settings_script);
        }
        return true;
    }
    if (scr_tune_picker_rect_contains(speed_plus_r, _gui_x, _gui_y)) {
        var cur_sp = real(scr_tune_picker_get_instance_var(picker, "_sb_set_bpm_percent", 1.0));
        var new_sp = clamp(round((cur_sp + 0.05) * 100) / 100, 0.5, 2.0);
        scr_tune_picker_set_instance_var(picker, "_sb_set_bpm_percent", new_sp);
        global.player_set_bpm_percent = new_sp;
        var save_player_settings_script = asset_get_index("scoring_player_settings_save_for_player");
        if (script_exists(save_player_settings_script)) {
            script_execute(save_player_settings_script);
        }
        return true;
    }

    // --- Save button ---
    var save_rect = scr_tune_picker_get_instance_var(picker, "_sb_save_rect", undefined);
    if (scr_tune_picker_rect_contains(save_rect, _gui_x, _gui_y)) {
        var set_name_val  = string(scr_tune_picker_get_instance_var(picker, "set_name_text", ""));
        var slots_val = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
        if (string_length(string_trim(set_name_val)) > 0 && array_length(slots_val) > 0) {
            var result = scr_set_builder_save(set_name_val);
            if (result != "exists" && string_length(result) > 0) {
                show_debug_message("Set saved: " + result);
            }
        }
        return true;
    }

    // --- Slot rows ---
    var slot_list_y1 = real(scr_tune_picker_get_instance_var(picker, "_sb_slot_list_y1", 0));
    var slot_row_h   = real(scr_tune_picker_get_instance_var(picker, "_sb_slot_row_h", 44));
    var slot_row_gap = real(scr_tune_picker_get_instance_var(picker, "_sb_slot_row_gap", 4));
    var btn_w        = real(scr_tune_picker_get_instance_var(picker, "_sb_btn_w", 18));
    var slot_visible_rows = max(1, floor(real(scr_tune_picker_get_instance_var(picker, "_sb_slot_visible_rows", 1))));
    var slot_scroll_offset = max(0, floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_scroll_offset", 0))));
    var slots        = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    var slot_stride  = slot_row_h + slot_row_gap;
    var _x1 = real(scr_tune_struct_get(right_pane, "x1", 0));
    var _x2 = real(scr_tune_struct_get(right_pane, "x2", 0));
    var pad = 8;
    var btn_gap = 3;

    var sb_rect = scr_tune_picker_get_instance_var(picker, "_sb_slot_scrollbar_rect", undefined);
    if (scr_tune_picker_rect_contains(sb_rect, _gui_x, _gui_y)) {
        var total = array_length(slots);
        var max_scroll = max(total - slot_visible_rows, 0);
        if (max_scroll > 0) {
            var sb_h = real(scr_tune_struct_get(sb_rect, "h", 0));
            var sb_y1 = real(scr_tune_struct_get(sb_rect, "y1", 0));
            var sb_y2 = real(scr_tune_struct_get(sb_rect, "y2", 0));
            var _arrow_h = min(18, max(14, floor(sb_h * 0.08)));
            if (_gui_y < sb_y1 + _arrow_h) {
                scr_set_builder_scroll_rows(-1);
                scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", true);
                return true;
            }
            if (_gui_y > sb_y2 - _arrow_h) {
                scr_set_builder_scroll_rows(1);
                scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", true);
                return true;
            }

            var _track_y1 = sb_y1 + _arrow_h + 2;
            var _track_y2 = sb_y2 - _arrow_h - 2;
            var _track_h = max(1, _track_y2 - _track_y1);
            var handle_h = max(20, floor((_track_h * slot_visible_rows) / max(total, 1)));
            handle_h = min(handle_h, _track_h);
            var handle_y = _track_y1;
            if (_track_h > handle_h) {
                handle_y += floor((_track_h - handle_h) * (slot_scroll_offset / max_scroll));
            }

            if (_gui_y < handle_y) scr_set_builder_scroll_rows(-slot_visible_rows);
            else if (_gui_y > handle_y + handle_h) scr_set_builder_scroll_rows(slot_visible_rows);
            scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", true);
        }
        return true;
    }

    for (var draw_i = 0; draw_i < slot_visible_rows; draw_i++) {
        var si = slot_scroll_offset + draw_i;
        if (si >= array_length(slots)) break;

        var sy1       = slot_list_y1 + draw_i * slot_stride;
        var _scroll_max = floor(real(scr_tune_picker_get_instance_var(picker, "set_builder_scroll_max", 0)));
        var slot_rect = scr_tune_picker_make_rect(_x1 + pad, sy1, _x2 - pad - ((_scroll_max > 0) ? 18 : 0), sy1 + slot_row_h);
        if (!scr_tune_picker_rect_contains(slot_rect, _gui_x, _gui_y)) continue;

        var bx2      = slot_rect.x2 - 4;
        var b_rem_x1 = bx2 - btn_w;
        var b_dn_x1  = b_rem_x1 - btn_gap - btn_w;
        var b_up_x1  = b_dn_x1  - btn_gap - btn_w;
        var b_cy     = floor(sy1 + (slot_row_h - btn_w) * 0.5);
        var up_rect  = scr_tune_picker_make_rect(b_up_x1,  b_cy, b_up_x1  + btn_w, b_cy + btn_w);
        var dn_rect  = scr_tune_picker_make_rect(b_dn_x1,  b_cy, b_dn_x1  + btn_w, b_cy + btn_w);
        var rem_rect = scr_tune_picker_make_rect(b_rem_x1, b_cy, b_rem_x1 + btn_w, b_cy + btn_w);

        if (scr_tune_picker_rect_contains(up_rect, _gui_x, _gui_y) && si > 0) {
            scr_set_builder_move_slot(si, -1);
            return true;
        }
        if (scr_tune_picker_rect_contains(dn_rect, _gui_x, _gui_y) && si < array_length(slots) - 1) {
            scr_set_builder_move_slot(si, 1);
            return true;
        }
        if (scr_tune_picker_rect_contains(rem_rect, _gui_x, _gui_y)) {
            scr_set_builder_remove_slot(si);
            return true;
        }

        // Slot body click: select and sync fields
        scr_tune_picker_set_instance_var(picker, "set_builder_sel_slot", si);
        scr_tune_picker_set_instance_var(picker, "set_builder_scroll_focused", true);
        scr_set_builder_sync_fields_from_slot(si);
        return true;
    }

    return true; // click consumed (inside right pane)
}

/// Scan datafiles/sets/ for saved set JSON files.
/// Returns and stores an array of { filepath, name } structs on the picker instance.
function scr_set_builder_scan_saved_sets()
{
    var picker = scr_set_builder_get_picker();
    var folder = scr_path("sets");
    var result = [];

    if (directory_exists(folder)) {
        var fname = file_find_first(folder + "*.json", fa_none);
        while (fname != "") {
            var name_raw = fname;
            // strip .json extension
            if (string_length(name_raw) > 5 && string_copy(name_raw, string_length(name_raw) - 4, 5) == ".json") {
                name_raw = string_copy(name_raw, 1, string_length(name_raw) - 5);
            }
            // replace underscores/hyphens with spaces for display
            var display_name = "";
            for (var ci = 1; ci <= string_length(name_raw); ci++) {
                var ch = string_char_at(name_raw, ci);
                display_name += (ch == "_" || ch == "-") ? " " : ch;
            }
            array_push(result, { filepath: folder + fname, name: display_name });
            fname = file_find_next();
        }
        file_find_close();
    }

    if (picker != noone) {
        scr_tune_picker_set_instance_var(picker, "_sb_saved_sets", result);
    }
    return result;
}

/// Load a saved set JSON into the builder slot list.
/// Switches the right pane back to "build" view on success.
function scr_set_builder_load_from_file(_filepath)
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;
    if (!file_exists(_filepath)) return false;

    var f = file_text_open_read(_filepath);
    if (f < 0) return false;
    var raw = "";
    while (!file_text_eof(f)) {
        raw += file_text_readln(f);
    }
    file_text_close(f);

    var parsed = json_parse(raw);
    if (!is_struct(parsed)) return false;

    var set_meta  = scr_tune_struct_get(parsed, "set",   undefined);
    var tunes_arr = scr_tune_struct_get(parsed, "tunes", []);
    var new_slots = [];

    if (is_array(tunes_arr)) {
        for (var i = 0; i < array_length(tunes_arr); i++) {
            if (array_length(new_slots) >= scr_set_builder_get_max_slots()) break;
            var t = tunes_arr[i];
            array_push(new_slots, {
                filename:              string(scr_tune_struct_get(t, "filename", "")),
                bpm:                   real(scr_tune_struct_get(t, "bpm", 80)),
                swing:                 real(scr_tune_struct_get(t, "swing", 1.0)),
                gracenote_override_ms: real(scr_tune_struct_get(t, "gracenote_override_ms", 0)),
                title:                 string(scr_tune_struct_get(t, "filename", "")) // updated from library below
            });
        }
    }

    // Fill in display titles from the library
    var lib_picker = instance_find(obj_tune_picker, 0);
    if (lib_picker != noone) {
        var library = scr_tune_picker_get_library(lib_picker);
        var lib_tunes = scr_tune_library_get_tunes(library);
        if (is_array(lib_tunes)) {
            for (var si = 0; si < array_length(new_slots); si++) {
                var slot = new_slots[si];
                for (var li = 0; li < array_length(lib_tunes); li++) {
                    var le = lib_tunes[li];
                    if (string(scr_tune_struct_get(le, "filename", "")) == slot.filename) {
                        new_slots[si].title = scr_tune_picker_get_tune_title(le);
                        break;
                    }
                }
            }
        }
    }

    var set_title = is_struct(set_meta) ? string(scr_tune_struct_get(set_meta, "title", "Set")) : "Set";
    var _loaded_overrides = scr_tune_struct_get(parsed, "playback_overrides", undefined);
    var _loaded_bpm_pct   = is_struct(_loaded_overrides) ? real(scr_tune_struct_get(_loaded_overrides, "bpm_percent", 1.0)) : 1.0;
    scr_tune_picker_set_instance_var(picker, "set_builder_slots",    new_slots);
    scr_tune_picker_set_instance_var(picker, "set_name_text",        set_title);
    scr_tune_picker_set_instance_var(picker, "set_builder_sel_slot", -1);
    scr_tune_picker_set_instance_var(picker, "set_builder_scroll_offset", 0);
    scr_tune_picker_set_instance_var(picker, "set_confirm_overwrite", false);
    scr_tune_picker_set_instance_var(picker, "_sb_pane_view",        "build");
    scr_tune_picker_set_instance_var(picker, "_sb_set_bpm_percent",  _loaded_bpm_pct);
    return true;
}

/// Draw the saved-sets browser inside the right pane (called when pane_view == "saved").
function scr_set_builder_draw_saved_pane(_x1, _y1, _x2, _y2, _layout, _picker, _pad, _gui_x, _gui_y, _control_scale, _meta_scale)
{
    // Lazily scan on first show
    var saved_sets = scr_tune_picker_get_instance_var(_picker, "_sb_saved_sets", undefined);
    if (!is_array(saved_sets)) {
        saved_sets = scr_set_builder_scan_saved_sets();
    }

    var row_h     = 32;
    var row_gap   = 4;
    var load_btn_w = 46;
    var del_btn_w = 46;
    var btn_gap_w = 4;
    var stride    = row_h + row_gap;

    // Store for click handler
    scr_tune_picker_set_instance_var(_picker, "_sb_saved_sets_row_h",  row_h);
    scr_tune_picker_set_instance_var(_picker, "_sb_saved_sets_row_gap", row_gap);
    scr_tune_picker_set_instance_var(_picker, "_sb_saved_sets_y1",     _y1);

    var n = array_length(saved_sets);
    if (n == 0) {
        draw_set_font(fnt_setting);
        draw_set_color(make_color_rgb(100, 110, 125));
        var empty_scale = 0.52;
        var et  = "No saved sets found";
        var etw = string_width(et) * empty_scale;
        var et_th = ceil(string_height(et) * empty_scale);
        scr_tune_picker_draw_text_scaled(
            _x1 + max(0, floor((_x2 - _x1 - etw) * 0.5)),
            _y1 + 20, et, empty_scale, empty_scale
        );
        draw_set_color(c_white);
        return;
    }

    for (var si = 0; si < n; si++) {
        var sy1 = _y1 + si * stride;
        if (sy1 + row_h > _y2) break;

        var item     = saved_sets[si];
        var filepath = string(scr_tune_struct_get(item, "filepath", ""));
        var row_rect = scr_tune_picker_make_rect(_x1 + _pad, sy1, _x2 - _pad, sy1 + row_h);
        var hov      = scr_tune_picker_rect_contains(row_rect, _gui_x, _gui_y);
        scr_tune_picker_draw_box(row_rect, noone, hov, false, true);

        // Load button on right
        var load_rect = scr_tune_picker_make_rect(row_rect.x2 - load_btn_w - 2, row_rect.y1 + 4, row_rect.x2 - 2, row_rect.y2 - 4);
        var del_rect  = scr_tune_picker_make_rect(load_rect.x1 - btn_gap_w - del_btn_w, row_rect.y1 + 4, load_rect.x1 - btn_gap_w, row_rect.y2 - 4);
        var pending_delete = string(scr_tune_picker_get_instance_var(_picker, "_sb_delete_confirm_filepath", ""));
        var row_is_pending = (string_length(pending_delete) > 0 && pending_delete == filepath);

        var del_hov   = scr_tune_picker_rect_contains(del_rect, _gui_x, _gui_y);
        scr_tune_picker_draw_box(del_rect, spr_cell_dark, del_hov, false, true);
        if (row_is_pending) {
            var yes_rect = scr_tune_picker_make_rect(del_rect.x1, del_rect.y1, del_rect.x1 + floor((del_rect.w - btn_gap_w) * 0.5), del_rect.y2);
            var no_rect  = scr_tune_picker_make_rect(yes_rect.x2 + btn_gap_w, del_rect.y1, del_rect.x2, del_rect.y2);
            scr_tune_picker_draw_box(yes_rect, spr_cell_dark, scr_tune_picker_rect_contains(yes_rect, _gui_x, _gui_y), false, true);
            scr_tune_picker_draw_box(no_rect,  spr_cell_dark, scr_tune_picker_rect_contains(no_rect,  _gui_x, _gui_y), false, true);
            scr_tune_picker_draw_center_text(yes_rect, "Yes", fnt_button, c_white, _control_scale * 0.72);
            scr_tune_picker_draw_center_text(no_rect,  "No",  fnt_button, c_white, _control_scale * 0.72);
        } else {
            scr_tune_picker_draw_center_text(del_rect, "Del", fnt_button, c_white, _control_scale * 0.85);
        }

        var load_hov  = scr_tune_picker_rect_contains(load_rect, _gui_x, _gui_y);
        scr_tune_picker_draw_box(load_rect, spr_cell_dark, load_hov, false, true);
        scr_tune_picker_draw_center_text(load_rect, "Load", fnt_button, c_white, _control_scale * 0.85);

        // Set name label
        draw_set_font(fnt_setting);
        draw_set_color(c_ltgray);
        var name_x   = row_rect.x1 + 8;
        var name_max = max(10, del_rect.x1 - name_x - 6);
        var disp_name = scr_tune_picker_fit_text_scaled(string(scr_tune_struct_get(item, "name", "Set")), name_max, _control_scale);
        var name_th  = ceil(string_height("Ag") * _control_scale);
        scr_tune_picker_draw_text_scaled(name_x, floor(sy1 + (row_h - name_th) * 0.5), disp_name, _control_scale, _control_scale);
        draw_set_color(c_white);
    }
}

/// Delete a saved set file from disk.
function scr_set_builder_delete_saved_file(_filepath)
{
    if (string_length(string(_filepath)) <= 0) return false;
    if (!file_exists(_filepath)) return false;

    file_delete(_filepath);
    var deleted = !file_exists(_filepath);
    if (deleted) {
        show_debug_message("scr_set_builder_delete_saved_file: deleted " + string(_filepath));
    } else {
        show_debug_message("scr_set_builder_delete_saved_file: delete failed for " + string(_filepath));
    }
    return deleted;
}

/// Build global.active_set from the current builder slots so scr_goto_playroom
/// takes the full set preprocess path.  Also loads slot[0] into global.tune for
/// the main-menu screen.  Returns true if at least one slot was armed.
function scr_set_builder_arm_for_play()
{
    var picker = scr_set_builder_get_picker();
    if (picker == noone) return false;

    var slots = scr_tune_picker_get_instance_var(picker, "set_builder_slots", []);
    if (array_length(slots) <= 0) return false;

    var set_name = string_trim(string(scr_tune_picker_get_instance_var(picker, "set_name_text", "Set")));
    if (string_length(set_name) <= 0) set_name = "Set";
    var slug = scr_set_slugify(set_name);
    if (string_length(slug) <= 0) slug = "unnamed_set";

    // Initialise global.active_set (clears any previously-loaded set)
    scr_set_init_global();

    // Build tunes array in the same format as the set JSON.
    // Expand relative filenames to absolute using the library root so
    // scr_set_preprocess_and_build_playback can open them directly.
    var _lib_root = is_struct(global.tune_library) ? string(global.tune_library[$ "root"] ?? "") : "";
    var tunes_out = [];
    for (var si = 0; si < array_length(slots); si++) {
        var s = slots[si];
        var _slot_fname = string(s.filename);
        if (_lib_root != "" && string_pos(":/", _slot_fname) == 0 && string_copy(_slot_fname, 1, 1) != "/") {
            _slot_fname = _lib_root + _slot_fname;
        }
        var tune_entry = {
            filename:   _slot_fname,
            bpm:        real(s.bpm),
            swing:      string(s.swing),
            transition: { type: "direct" }
        };
        if (variable_struct_exists(s, "gracenote_override_ms") && !is_undefined(s.gracenote_override_ms)) {
            tune_entry.gracenote_override_ms = real(s.gracenote_override_ms);
        }
        array_push(tunes_out, tune_entry);
    }

    global.active_set.title           = set_name;
    global.active_set.id              = slug;
    global.active_set.tunes           = tunes_out;
    global.active_set.set_bpm_percent = real(scr_tune_picker_get_instance_var(picker, "_sb_set_bpm_percent", 1.0));
    // is_loaded stays false until scr_set_preprocess_and_build_playback succeeds

    // Apply first slot's BPM to the global so the main-menu UI shows a sensible value
    global.current_bpm = real(slots[0].bpm);

    return true;
}