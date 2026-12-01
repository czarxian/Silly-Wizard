// Central filesystem layout for writable player data and read-only built-in tunes.

#macro SCR_PATH_TUNES "tunes"
#macro SCR_PATH_TUNES_BUILTIN "tunes_builtin"
#macro SCR_PATH_DATA "data"
#macro SCR_PATH_CONFIG "config"
#macro SCR_PATH_PLAYERS "players"
#macro SCR_PATH_SETS "sets"
#macro SCR_PATH_PERFORMANCES "performances"
#macro SCR_PATH_DEBUG "debug"
#macro SCR_PATH_EXPORTS "exports"
#macro SCR_PATH_CALIBRATION "calibration"
#macro SCR_PATH_LIBRARY "library"
#macro SCR_PATH_LIBRARY_SEED "library_seed"

/// @function scr_path_normalize_dir(_path)
/// @description Normalize a directory path to forward slashes with one trailing slash.
/// @param {string} _path Directory path.
/// @returns {string} Normalized directory path, or an empty string.
function scr_path_normalize_dir(_path) {
    var path = string_trim(string(_path ?? ""));
    if (path == "") return "";
    path = string_replace_all(path, "\\", "/");
    if (string_copy(path, string_length(path), 1) != "/") path += "/";
    return path;
}

/// @function scr_path_is_ide_runtime()
/// @description Return whether this process is the GameMaker IDE temporary VM runtime.
/// @returns {bool} True when working_directory contains the GMS2TEMP marker.
/// @reads working_directory
/// @writes none
/// @objects none
/// @callers scr_path
function scr_path_is_ide_runtime() {
    var working_dir = string_lower(string_replace_all(string(working_directory), "\\", "/"));
    return string_pos("/gamemakerstudio2/gms2temp/", working_dir) > 0;
}

/// @function scr_path(_category)
/// @description Return the canonical directory for one filesystem category.
/// @param {string} _category One of tunes, tunes_builtin, data, config, players, sets, performances, debug, exports, calibration, library, or library_seed.
/// @returns {string} Normalized absolute directory path ending with '/'.
/// @reads environment LOCALAPPDATA, program_directory, IDE runtime state
/// @writes none
/// @objects none
/// @callers all filesystem-owning systems
function scr_path(_category) {
    var category = string_lower(string_trim(string(_category ?? "")));
    var local_app_data = string(environment_get_variable("LOCALAPPDATA"));
    var app_root = scr_path_normalize_dir(local_app_data + "/Silly_Wizard/");

    if (category == SCR_PATH_TUNES) return app_root + "tunes/";
    if (category == SCR_PATH_DATA) return app_root + "data/";
    if (category == SCR_PATH_CONFIG) return app_root + "data/config/";
    if (category == SCR_PATH_PLAYERS) return app_root + "data/config/players/";
    if (category == SCR_PATH_SETS) return app_root + "data/sets/";
    if (category == SCR_PATH_PERFORMANCES) return app_root + "data/performances/";
    if (category == SCR_PATH_DEBUG) return app_root + "data/debug/";
    if (category == SCR_PATH_EXPORTS) return app_root + "data/exports/";
    if (category == SCR_PATH_CALIBRATION) return app_root + "data/calibration/";
    if (category == SCR_PATH_LIBRARY) return app_root + "data/library/";
    if (category == SCR_PATH_LIBRARY_SEED) {
        return scr_path_normalize_dir((scr_path_is_ide_runtime() ? working_directory : program_directory) + "data/library/");
    }

    if (category == SCR_PATH_TUNES_BUILTIN) {
        if (scr_path_is_ide_runtime()) {
            return "C:/Users/xian/GameMakerProjects/Silly-Wizard/datafiles/tunes_builtin/";
        }
        return scr_path_normalize_dir(program_directory + "tunes_builtin/");
    }

    show_debug_message("scr_path: unknown category '" + category + "'");
    return "";
}

/// @function scr_path_ensure_parent_dir(_filepath)
/// @description Ensure every parent directory of a file path exists.
/// @param {string} _filepath File path whose parent directories are required.
/// @returns {bool} True when the parent directory exists.
/// @writes filesystem directories
function scr_path_ensure_parent_dir(_filepath) {
    var path = string_replace_all(string(_filepath ?? ""), "\\", "/");
    var last_slash = 0;
    for (var index = 1; index <= string_length(path); index++) {
        if (string_copy(path, index, 1) == "/") last_slash = index;
    }
    if (last_slash <= 0) return false;

    var parent = string_copy(path, 1, last_slash);
    if (directory_exists(parent)) return true;

    var current = "";
    for (var char_index = 1; char_index <= string_length(parent); char_index++) {
        current += string_copy(parent, char_index, 1);
        if (string_copy(parent, char_index, 1) != "/") continue;
        if (string_length(current) == 3 && string_copy(current, 2, 2) == ":/") continue;
        if (!directory_exists(current)) directory_create(current);
    }
    return directory_exists(parent);
}

/// @function scr_path_ensure_dir(_category)
/// @description Create a canonical writable directory when needed.
/// @param {string} _category Writable scr_path category.
/// @returns {string} The ensured directory path, or an empty string on failure/read-only category.
/// @writes filesystem directories
function scr_path_ensure_dir(_category) {
    var category = string_lower(string_trim(string(_category ?? "")));
    if (category == SCR_PATH_TUNES_BUILTIN || category == SCR_PATH_LIBRARY_SEED) return "";

    var directory = scr_path(category);
    if (directory == "") return "";
    if (!scr_path_ensure_parent_dir(directory + ".keep")) return "";
    if (category == SCR_PATH_TUNES) {
        var incoming_dir = directory + "_incoming/";
        if (!scr_path_ensure_parent_dir(incoming_dir + ".keep")) return "";
    }
    return directory_exists(directory) ? directory : "";
}
