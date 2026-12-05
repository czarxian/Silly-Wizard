// obj_tune_picker — Tune selection UI controller
// Purpose: Manages tune selection UI, holds current selection index and references to the tune library.
// Key responsibilities:
//  - Registers global.tune_picker
//  - Tracks selected_index and exposes library for UI rows
// Related scripts: scripts/scr_tune_library/ (scr_tune_picker_populate), scripts/scr_button_scripts/ (scr_tune_OK)

/// obj_tune_picker Create

global.tune_picker=id;
ui_layer = "tune_window_layer";
ui_layer_num = GetLayerIndexFromName(ui_layer);

//library = scr_load_tune_library();
selected_index = -1;
selected_tune_id = "";
selected_tune_filename = "";
selected_part_channel = -1;
library = { tunes: [] };

// 2A view-model state for filtered/scrolled tune list rendering.
view_filter_rhythm = "all";
view_filter_category = "all";
view_filter_meter = "all";
view_search_text = "";
view_search_focused = false;
view_sort_mode = "title_asc";
view_scroll_offset = 0;
view_list_scroll_focused = true;
view_visible_rows = 14;
view_filtered_indices = [];
view_rhythm_options = ["all"];
view_category_options = ["all"];
view_meter_options = ["all"];
view_layout = undefined;
view_row_height = 56;
view_row_gap = 6;
detail_tab = "Overview";
detail_scroll_offset = 0;
detail_scroll_max = 0;
detail_scroll_page = 1;
detail_scroll_focused = false;
detail_scroll_up_rect = undefined;
detail_scroll_down_rect = undefined;
detail_scroll_track_rect = undefined;
detail_scissor_saved = false;
detail_previous_scissor = undefined;
detail_abc_prepared = true;
detail_cache_uid = "";
detail_manifest = undefined;
detail_compiled = undefined;
detail_raw_abc = "";
detail_prepared_abc = "";
detail_score_manifest = undefined;
detail_score_dir = "";
detail_score_sprites = [];
detail_score_error = "";
detail_pref_rects = [];
detail_part_rects = [];
detail_abc_toggle_rect = undefined;
detail_message = "";
candidate_data = { status: "empty" };
candidate_active = false;
candidate_preview_settings = undefined;
candidate_cleanup_revision = 0;
candidate_part_channel = -1;
candidate_message = "";
candidate_render_action = undefined;
candidate_import_rect = undefined;
candidate_view_rect = undefined;
candidate_accept_rect = undefined;
candidate_cancel_rect = undefined;
audio_preview = { active: false, groups: [], group_index: 0, start_ms: 0,
    device: -1, device_name: "", notes: {} };
audio_preview_message = "";
audio_preview_play_rect = undefined;
audio_preview_stop_rect = undefined;
workbench_status_candidate = "";
workbench_status_audio = "";
workbench_status_text = "";
workbench_status_until = 0;

// Set builder state
view_mode = "tunes";            // "tunes" | "sets"
set_builder_slots = [];         // array of { filename, bpm, swing, title }
set_builder_sel_slot = -1;      // selected slot index (-1 = none)
set_builder_scroll_offset = 0;  // top visible slot in right pane
set_builder_scroll_max = 0;
set_builder_scroll_focused = false;
set_name_text = "New Set";
set_name_editing = false;
set_confirm_overwrite = false;
_sb_set_bpm_percent = variable_global_exists("player_set_bpm_percent")
	? clamp(real(global.player_set_bpm_percent), 0.5, 2.0)
	: 1.0;