/// @function scr_path_copy_tree(_source_dir, _destination_dir)
/// @description Recursively copy a directory tree, preserving relative paths for one-time migration.
/// @param {string} _source_dir Existing source directory.
/// @param {string} _destination_dir Writable destination directory.
/// @returns {bool} True when every enumerated item was copied.
/// @writes filesystem files and directories
function scr_path_copy_tree(_source_dir, _destination_dir) {
    var source_dir = scr_path_normalize_dir(_source_dir);
    var destination_dir = scr_path_normalize_dir(_destination_dir);
    if (source_dir == "" || destination_dir == "" || !directory_exists(source_dir)) return false;
    if (!scr_path_ensure_parent_dir(destination_dir + ".keep")) return false;

    var ok = true;
    var directories = [];
    var directory_name = file_find_first(source_dir + "*", fa_directory);
    while (directory_name != "") {
        if (directory_name != "." && directory_name != ".." && directory_exists(source_dir + directory_name)) {
            array_push(directories, directory_name);
        }
        directory_name = file_find_next();
    }
    file_find_close();

    for (var directory_index = 0; directory_index < array_length(directories); directory_index++) {
        if (!scr_path_copy_tree(source_dir + directories[directory_index], destination_dir + directories[directory_index])) ok = false;
    }

    var file_name = file_find_first(source_dir + "*", fa_none);
    while (file_name != "") {
        var source_path = source_dir + file_name;
        if (!directory_exists(source_path) && !file_copy(source_path, destination_dir + file_name)) ok = false;
        file_name = file_find_next();
    }
    file_find_close();
    return ok;
}

/// @function scr_paths_bootstrap_library_seeds()
/// @description Copy packaged static-library seed files into the writable runtime library only when absent.
/// @returns {bool} True when every missing seed was copied or was not packaged.
/// @reads packaged Included Files at scr_path("library_seed")
/// @writes scr_path("library")/rhythm_rules.json, scr_path("library")/Embellishment Library.csv
/// @objects none
/// @callers scr_paths_migrate
function scr_paths_bootstrap_library_seeds() {
    var seed_root = scr_path("library_seed");
    var runtime_root = scr_path("library");
    var seed_names = ["rhythm_rules.json", "Embellishment Library.csv"];
    var ok = true;

    for (var index = 0; index < array_length(seed_names); index++) {
        var name = seed_names[index];
        var destination = runtime_root + name;
        if (file_exists(destination)) continue;

        var source = seed_root + name;
        if (!file_exists(source)) {
            show_debug_message("[PATHS] library seed unavailable: " + source);
            ok = false;
            continue;
        }
        if (!file_copy(source, destination)) {
            show_debug_message("[PATHS] library seed copy failed: " + source + " -> " + destination);
            ok = false;
        }
    }
    return ok;
}

/// @function scr_paths_migrate()
/// @description Create the fixed layout and perform the one-time LocalAppData datafiles migration.
/// @returns {bool} True when the migration marker was written.
/// @reads legacy LocalAppData Silly_Wizard/datafiles tree
/// @writes Tune Workspace, data categories, layout_v2_migrated.json
/// @callers obj_game_controller Create_0
function scr_paths_migrate() {
    var writable_categories = ["tunes", "data", "config", "players", "sets", "performances",
        "debug", "exports", "calibration", "library"];
    for (var category_index = 0; category_index < array_length(writable_categories); category_index++) {
        if (scr_path_ensure_dir(writable_categories[category_index]) == "") return false;
    }

    // Always run this before the marker check so a newly installed build can supply a missing seed.
    var seeds_ok = scr_paths_bootstrap_library_seeds();

    var marker = scr_path("config") + "layout_v2_migrated.json";
    if (file_exists(marker)) return seeds_ok;

    var legacy_root = scr_path_normalize_dir(string(environment_get_variable("LOCALAPPDATA")) + "/Silly_Wizard/datafiles/");
    if (directory_exists(legacy_root)) {
        scr_path_copy_tree(legacy_root + "tunes", scr_path("tunes"));
        scr_path_copy_tree(legacy_root + "config", scr_path("config"));
        scr_path_copy_tree(legacy_root + "sets", scr_path("sets"));
        scr_path_copy_tree(legacy_root + "performances", scr_path("performances"));
        scr_path_copy_tree(legacy_root + "debug", scr_path("debug"));

        var legacy_rhythm = legacy_root + "config/rhythm_rules.json";
        var runtime_rhythm = scr_path("library") + "rhythm_rules.json";
        if (file_exists(legacy_rhythm) && !file_exists(runtime_rhythm)) file_copy(legacy_rhythm, runtime_rhythm);

        var legacy_embellishments = legacy_root + "source/Embellishment Library.csv";
        var runtime_embellishments = scr_path("library") + "Embellishment Library.csv";
        if (file_exists(legacy_embellishments) && !file_exists(runtime_embellishments)) {
            file_copy(legacy_embellishments, runtime_embellishments);
        }
    }

    var handle = file_text_open_write(marker);
    if (handle < 0) return false;
    file_text_write_string(handle, "{\"schema_version\":2,\"layout\":\"fixed\"}");
    file_text_close(handle);
    return true;
}