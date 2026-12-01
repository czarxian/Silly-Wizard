scr_tune_workbench_preview_stop(id);
var _preview_sprites = variable_instance_exists(id, "detail_score_sprites") ? detail_score_sprites : [];
for (var _i = 0; _i < array_length(_preview_sprites); _i++) {
    if (sprite_exists(_preview_sprites[_i])) sprite_delete(_preview_sprites[_i]);
}
