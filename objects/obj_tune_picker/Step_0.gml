// obj_tune_picker Step
// Allow mouse-wheel scrolling through the virtualized tune list while the tune window is open.

scr_tune_workbench_render_tick(id);
var tune_layer_id = layer_get_id("tune_window_layer");
if (tune_layer_id == -1) exit;
if (!layer_get_visible(tune_layer_id)) exit;
if (!ui_window_input_allowed(id)) exit;

// Capture keyboard input for set name editing
if (variable_instance_exists(id, "set_name_editing") && set_name_editing) {
    var _ks = keyboard_string;
    if (string_length(_ks) > 0) {
        set_name_text = set_name_text + _ks;
        keyboard_string = "";
    }
}

if (view_search_focused) {
    var _search_input = keyboard_string;
    keyboard_string = "";
    if (string_length(_search_input) > 0) {
        view_search_text += _search_input;
        view_scroll_offset = 0;
        scr_tune_picker_refresh_visible_rows();
    }
    if (keyboard_check_pressed(vk_backspace) && string_length(view_search_text) > 0) {
        view_search_text = string_delete(view_search_text, string_length(view_search_text), 1);
        view_scroll_offset = 0;
        scr_tune_picker_refresh_visible_rows();
    }
    if (keyboard_check_pressed(vk_return) || keyboard_check_pressed(vk_escape)) {
        view_search_focused = false;
        keyboard_string = "";
    }
}
if (set_name_editing) {
    if (keyboard_check_pressed(vk_backspace) && string_length(set_name_text) > 0) {
        set_name_text = string_delete(set_name_text, string_length(set_name_text), 1);
    }
    if (keyboard_check_pressed(vk_return) || keyboard_check_pressed(vk_escape)) {
        set_name_editing = false;
        keyboard_string = "";
    }
}

var gui_x = scr_tune_picker_get_mouse_gui_x();
var gui_y = scr_tune_picker_get_mouse_gui_y();

if (mouse_check_button_pressed(mb_left)) {
    scr_tune_picker_handle_click(gui_x, gui_y);
}

var scroll_delta = 0;
if (mouse_wheel_up()) scroll_delta -= 1;
if (mouse_wheel_down()) scroll_delta += 1;

var pointer_over_list = scr_tune_picker_is_pointer_over_list(gui_x, gui_y);
var pointer_over_set_slots = (view_mode == "sets") && scr_set_builder_is_pointer_over_slots(gui_x, gui_y);
var _layout = scr_tune_picker_get_instance_var(id, "view_layout", undefined);
var _right_pane = is_struct(_layout) ? scr_tune_struct_get(_layout, "right_pane_rect", undefined) : undefined;
var pointer_over_detail = (view_mode == "tunes") && scr_tune_picker_rect_contains(_right_pane, gui_x, gui_y);
var _pointer_over_set_pane = (view_mode == "sets") && scr_tune_picker_rect_contains(_right_pane, gui_x, gui_y);
if (pointer_over_detail) {
    scr_tune_picker_set_instance_var(id, "detail_scroll_focused", true);
    scr_tune_picker_set_instance_var(id, "view_list_scroll_focused", false);
    scr_tune_picker_set_instance_var(id, "set_builder_scroll_focused", false);
} else if (view_mode == "tunes" && pointer_over_list) {
    scr_tune_picker_set_instance_var(id, "view_list_scroll_focused", true);
    scr_tune_picker_set_instance_var(id, "detail_scroll_focused", false);
    scr_tune_picker_set_instance_var(id, "set_builder_scroll_focused", false);
} else if (_pointer_over_set_pane) {
    scr_tune_picker_set_instance_var(id, "set_builder_scroll_focused", true);
    scr_tune_picker_set_instance_var(id, "view_list_scroll_focused", false);
    scr_tune_picker_set_instance_var(id, "detail_scroll_focused", false);
}

var _detail_tab = string(scr_tune_picker_get_instance_var(id, "detail_tab", "Overview"));
var _detail_focus = bool(scr_tune_picker_get_instance_var(id, "detail_scroll_focused", false));
var _detail_nav = 0;
if (!view_search_focused && !set_name_editing
    && view_mode == "tunes"
    && (pointer_over_detail || (_detail_focus && !pointer_over_list))
    && real(scr_tune_picker_get_instance_var(id, "detail_scroll_max", 0)) > 0) {
    if (keyboard_check_pressed(vk_up)) _detail_nav = -1;
    else if (keyboard_check_pressed(vk_down)) _detail_nav = 1;
    else if (keyboard_check_pressed(vk_pageup)) _detail_nav = -max(1, floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_page", 1))));
    else if (keyboard_check_pressed(vk_pagedown)) _detail_nav = max(1, floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_page", 1))));
    if (gamepad_is_connected(0)) {
        if (gamepad_button_check_pressed(0, gp_padu)) _detail_nav = -1;
        else if (gamepad_button_check_pressed(0, gp_padd)) _detail_nav = 1;
        else if (gamepad_button_check_pressed(0, gp_padl)) _detail_nav = -max(1, floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_page", 1))));
        else if (gamepad_button_check_pressed(0, gp_padr)) _detail_nav = max(1, floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_page", 1))));
    }
}
if (_detail_nav != 0) {
    var _detail_offset = floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_offset", 0)));
    var _detail_max = floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_max", 0)));
    scr_tune_picker_set_instance_var(id, "detail_scroll_offset", clamp(_detail_offset + _detail_nav, 0, _detail_max));
}

var _list_nav = 0;
var _list_focus = bool(scr_tune_picker_get_instance_var(id, "view_list_scroll_focused", false));
if (!view_search_focused && !set_name_editing && view_mode == "tunes"
    && (pointer_over_list || (_list_focus && !pointer_over_detail))) {
    if (keyboard_check_pressed(vk_up)) _list_nav = -1;
    else if (keyboard_check_pressed(vk_down)) _list_nav = 1;
    else if (keyboard_check_pressed(vk_pageup)) _list_nav = -max(1, floor(real(scr_tune_picker_get_instance_var(id, "view_visible_rows", 1))));
    else if (keyboard_check_pressed(vk_pagedown)) _list_nav = max(1, floor(real(scr_tune_picker_get_instance_var(id, "view_visible_rows", 1))));
    if (gamepad_is_connected(0)) {
        if (gamepad_button_check_pressed(0, gp_padu)) _list_nav = -1;
        else if (gamepad_button_check_pressed(0, gp_padd)) _list_nav = 1;
        else if (gamepad_button_check_pressed(0, gp_padl)) _list_nav = -max(1, floor(real(scr_tune_picker_get_instance_var(id, "view_visible_rows", 1))));
        else if (gamepad_button_check_pressed(0, gp_padr)) _list_nav = max(1, floor(real(scr_tune_picker_get_instance_var(id, "view_visible_rows", 1))));
    }
}
if (_list_nav != 0) {
    scr_tune_picker_scroll_rows(_list_nav);
    scr_tune_picker_refresh_visible_rows();
}

var _set_nav = 0;
var _set_focus = bool(scr_tune_picker_get_instance_var(id, "set_builder_scroll_focused", false));
if (!view_search_focused && !set_name_editing && view_mode == "sets"
    && (_pointer_over_set_slots || _pointer_over_set_pane || _set_focus)
    && real(scr_tune_picker_get_instance_var(id, "set_builder_scroll_max", 0)) > 0) {
    if (keyboard_check_pressed(vk_up)) _set_nav = -1;
    else if (keyboard_check_pressed(vk_down)) _set_nav = 1;
    else if (keyboard_check_pressed(vk_pageup)) _set_nav = -max(1, floor(real(scr_tune_picker_get_instance_var(id, "_sb_slot_visible_rows", 1))));
    else if (keyboard_check_pressed(vk_pagedown)) _set_nav = max(1, floor(real(scr_tune_picker_get_instance_var(id, "_sb_slot_visible_rows", 1))));
    if (gamepad_is_connected(0)) {
        if (gamepad_button_check_pressed(0, gp_padu)) _set_nav = -1;
        else if (gamepad_button_check_pressed(0, gp_padd)) _set_nav = 1;
        else if (gamepad_button_check_pressed(0, gp_padl)) _set_nav = -max(1, floor(real(scr_tune_picker_get_instance_var(id, "_sb_slot_visible_rows", 1))));
        else if (gamepad_button_check_pressed(0, gp_padr)) _set_nav = max(1, floor(real(scr_tune_picker_get_instance_var(id, "_sb_slot_visible_rows", 1))));
    }
}
if (_set_nav != 0) scr_set_builder_scroll_rows(_set_nav);

if (scroll_delta != 0 && pointer_over_list) {
    scr_tune_picker_set_instance_var(id, "view_list_scroll_focused", true);
    scr_tune_picker_scroll_rows(scroll_delta);
    scr_tune_picker_refresh_visible_rows();
} else if (scroll_delta != 0 && pointer_over_set_slots) {
    scr_tune_picker_set_instance_var(id, "set_builder_scroll_focused", true);
    scr_set_builder_scroll_rows(scroll_delta);
} else if (scroll_delta != 0 && pointer_over_detail) {
    scr_tune_picker_set_instance_var(id, "detail_scroll_focused", true);
    if (_detail_tab == "ABC" || _detail_tab == "Score" || _detail_tab == "Structure" || _detail_tab == "Rhythm" || _detail_tab == "Diagnostics") {
        var _detail_scroll = floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_offset", 0)));
        var _step = (_detail_tab == "ABC")
            ? max(1, floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_page", 1)) / 2))
            : 1;
        var _max_detail_scroll = floor(real(scr_tune_picker_get_instance_var(id, "detail_scroll_max", 0)));
        scr_tune_picker_set_instance_var(id, "detail_scroll_offset", clamp(_detail_scroll + (scroll_delta * _step), 0, _max_detail_scroll));
    }
}
