scr_tune_workbench_preview_stop(id);
var _render = is_struct(candidate_data) ? candidate_data[$ "render"] : undefined;
if (is_struct(_render) && (_render.status == "rendering" || _render.status == "cancelling")) {
    if (score_renderer_cancel() != 0) show_debug_message("[SCORE-RENDER] Cleanup cancellation failed: " + score_renderer_error());
}
var _preview_sprites = variable_instance_exists(id, "detail_score_sprites") ? detail_score_sprites : [];
for (var _i = 0; _i < array_length(_preview_sprites); _i++) {
    if (sprite_exists(_preview_sprites[_i])) sprite_delete(_preview_sprites[_i]);
}
