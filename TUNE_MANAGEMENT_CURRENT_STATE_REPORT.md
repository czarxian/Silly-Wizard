# Tune Management UI: Current State and Development Plan

**Snapshot:** 2026-10-04<br>
**Scope:** Repository source plus the locally available runtime tune corpus. No GameMaker executable or runtime was searched for or launched.

## Executive Summary

The project has a working tune-selection window and a meaningful, integrated set builder. It also has substantial tune-pipeline, playback, timeline, score-image, notebeam, and tune-structure infrastructure. Those capabilities are primarily playback/review and developer-facing; they do not yet form a full tune-management or musical-authoring experience.

**Workbench implementation update:** the owner runtime-tested normal-artifact candidate ingestion, the manual score batch, session-only candidate replacement, Candidate Score review and bounded accepted/candidate Preview Play/Stop. Accept/Cancel and manifest-last new-tune publication passed runtime validation, including built-in and writable identity collisions. Restart abandons the candidate; older inactive folders are not restored. Shared device-0 MIDI initialization without a settling delay passed Preview, Calibration and gameplay regression testing. Existing-tune re-ingestion and set-workbench migration remain future work.

**Timing checkpoint (2026-12-05):** the owner validated explicit ABC `Q:` beat-unit interpretation in Preview and normal single-tune gameplay, including BPM controls and metronome/count-in alignment. The pipeline fixture suite passed **24/24**, including context event ownership and optional metadata. Shared set timing is implemented, but full set runtime/regression coverage remains a non-blocking follow-up: mixed units, BPM percentages/overrides, count-in, gaps, pickups/transitions and timeline/Score alignment. No claim of complete set validation is made.

The tune pipeline is implemented and operating against a runtime-managed content corpus outside the Git repository. Code inspection and the available LocalAppData data confirm the pipeline writes and loads raw/prepared ABC, manifests, compiled structure/beatgrid/events/provenance, and score-export inputs; the score renderer consumes the generated per-voice image manifests and PNGs when its external render batch has run. The UI gaps are in tune management/preview and authoring workflows, not in the existence of the tune pipeline.

The canonical user tune root is `%LOCALAPPDATA%/Silly_Wizard/tunes/`; the writable library index is `%LOCALAPPDATA%/Silly_Wizard/data/library/tune_library.json`. Runtime content is intentionally not checked into the repository. Dalnahasaig below is summarized from that runtime root. TM0.3 subsequently ran its existing external score-render batch successfully, producing 16 score images and a manifest for that tune; the render is a staged external pipeline output, not an in-process compiler step.

## A. Existing UI

### Tune selection

`obj_tune_picker` now hosts the workbench in its existing custom canvas and preserves the existing Sets pane. The browser uses the derived tune-library index and supports title search, rhythm/category/meter filters, title A–Z/Z–A sorting, reload, virtualized rows, and a selected-tune detail pane. A row click explicitly selects the tune; separate previous/next controls select a part. The prior rhythm-field mismatch is addressed by reading canonical `rhythm_type` with compatibility fallback, and category is populated from ABC `G:` metadata with fallback for older manifests.

The detail pane provides Overview, Structure, Score, Rhythm, and ABC tabs. Score images are previewed from the selected part’s score manifest when available; unavailable manifests, missing images, and empty page sets are represented in the pane. Raw and Prepared ABC are shown read-only. Player BPM, swing, and grace preferences can be adjusted and saved by tune UID (with legacy filename-key migration). These controls write player preference data only; they do not edit authored tune metadata or change active tune globals.

The owner runtime-validated the two-row browser and identity/compact Preview layout, with view tabs above Content, and the Score/Structure cleanup that removes healthy status rows while preserving warnings. A session candidate is accessible as a browser entry; its Overview shows diagnostics. Candidate Rhythm now presents staged ABC headers, compiled values and registry-resolved profiles without looking up player tune preferences; runtime validation is pending. The owner validated Accept/Cancel and built-in and writable identity collisions. Import/audio feedback is temporary rather than occupying permanent status rows.

**Audio preview:** shared controls above the detail tabs play all voices once from the beginning via `run_build` and the configured MIDI output. Accepted tunes use player preferences. Validated candidates use picker-owned session-only BPM/swing/grace settings, initialized from compiled tempo (120 BPM when missing/nonpositive), zero swing and automatic grace; lower controls adjust those values for the next Play without resolving or saving accepted-tune preferences. Candidate settings are not published on Accept. Picker-owned timing, cursor and sounding-note cleanup avoid gameplay/history/report state. Input is drained without capture while preview runs. Closing the Workbench, source/part changes and gameplay/calibration handoff stop it; cancelled ABC selection preserves the preview position. Normal loading can refresh writable caches and migrate legacy preference keys, while candidate artifacts are not regenerated. The owner validated Preview and shared MIDI readiness; candidate setting controls await runtime validation.

**Still not present:** count-in/metronome/seek/loop/pause or Score synchronization in preview, broader sorting/tag editing, automatic score engraving, beat-map/metronome audition, ABC editing, and existing-tune re-ingestion. Accepted gameplay handoff remains separate; candidate review blocks it.

### Set builder

The same picker switches to a Build/Saved set pane. Existing functionality includes:

- Add a tune from the library, with a 24-slot maximum.
- Select, reorder, and remove slots.
- Edit BPM, swing, and gracenote override through existing setting fields.
- Set-level BPM percentage, set naming, save/overwrite confirmation, saved-set load, and confirmed delete.
- Saved-set slot settings are written to JSON; loaded sets can be changed and saved back over an existing file.

This is a useful first version, not a complete set editor. The builder currently emits direct transitions; transition editing and richer per-run profile/part/performance choices are not exposed there. Verify the example set format against the active manifest-backed set loader before treating the committed example as a current-schema fixture.

### Canvases and draw scripts

- Tune workbench browser, retained set builder, and read-only detail pane: `scr_tune_picker_draw_canvas`, called from `obj_tune_picker` Draw GUI.
- Timeline/score lane: [`obj_field_base` Draw](objects/obj_field_base/Draw_0.gml) recognizes `timeline_canvas_anchor`; [`scr_game_viz.gml`](scripts/scr_game_viz/scr_game_viz.gml) draws the timeline, scrolling beat lane, playback overlay, and score images.
- Notebeam: `obj_game_viz` Draw GUI draws through `gv_draw_notebeam_canvas_core` / `gv_draw_notebeam_canvas`, with optional cached surfaces and a now-line/labels/popup overlay.
- Tune structure: the `tunestructure_canvas_anchor` routes to `gv_draw_tune_structure_panel`; it displays a clickable measure grid and supports pickup-row display, selection, and auto-follow during playback/review.
- Loop score overview: `loop_score_matrix_canvas_anchor` is present in RoomUI and has scoring/review draw and click handlers.

The workbench adds tune-detail browsing, score inspection and bounded audio preview. The timeline, notebeam, tune-structure review and loop matrix remain gameplay/review tools; preview does not drive them. An ABC editor, beat-pattern editor and complete score engraving remain absent.

### Buttons, sprites, fonts, and window/layout system

Reusable assets include `spr_window_with_title`, `spr_window_only`, `spr_window_close`, `spr_cell`, `spr_cell_dark`, `spr_cell_content`, `spr_button_long`, `spr_button_round`, `spr_button_plus`, `spr_button_minus`, `spr_arrow_left`, `spr_arrow_right`, and checkbox/settings sprites. Fonts include `fnt_button`, `fnt_setting`, `fnt_title`, and `fnt_measure`. UI controls use `obj_btn_*`, `obj_field_base`, and `obj_UI_parent`.

The UI is layer- and flex-panel-based rather than a general-purpose floating-window manager. [`obj_ui_controller`](objects/obj_ui_controller/Create_0.gml) registers named room layers; UI instances register against a layer and `ui_num`; `RoomUI.yy` contains root flex panels and anchored fields. [`UI_SETUP_HOWTO.md`](UI_SETUP_HOWTO.md) documents the required layer/index/instance wiring. [`obj_game_controller` Step](objects/obj_game_controller/Step_0.gml) applies pending layer visibility after room transitions. The existing coordinator provides a modal stack and layer input gating, but there is no docking/undocking behavior, shared tab system, generalized canvas zoom/scroll framework, or modal focus-return manager.

### Window System Architectural Assessment

**Decision: extend the current UI foundation; do not replace it.** The workbench is implemented inside the existing tune-picker layer and reuses its RoomUI root, custom canvas, selection model, and existing window-state coordinator. It does not add a parallel window manager or migrate the Sets pane. The reusable flex-panel and layer-based rendering remain suitable for the initial browser; lifecycle, modal input, and focus-return behavior still need manual GameMaker validation.

**What already works well**

- `RoomUI.yy` defines window roots as GameMaker flex-panel trees. The settings and calibration screens demonstrate composed title bars, close buttons, rows, field groups, clipping, and fixed/percentage/min/max sizing.
- `obj_ui_controller` provides stable layer-name/index lookup and per-layer asset registration. `obj_UI_parent` assigns a UI number, records the instance and layer, and `scr_ui_refresh` can relink stale instance IDs.
- `obj_btn_*` and `obj_field_base` provide a shared control and dispatcher pattern. `obj_field_base` anchors already route gameplay drawing to independent canvas functions.
- Existing named layers provide natural coarse lifecycle boundaries between menu, settings, tune selection, gameplay, judge/player popups, loop overview, and calibration.

**Current window behavior and limitations**

- The codebase now has a window descriptor/state coordinator with idempotent visibility operations, exclusive/coexisting groups, modal stack/input gating, room-mode visibility, and calibration lifecycle handling. Existing windows and selected popup/room-transition paths have been routed through it.
- Legacy open/hide helpers and some direct visibility fallbacks remain, so lifecycle parity and hidden-input behavior still need in-engine regression checks. Presence of the coordinator is code-complete, not runtime-verified.
- Root flex panels and canvases remain authored in RoomUI; the coordinator owns state/lifecycle, not layout or music-specific rendering.
- The workbench currently extends `tune_window_layer`; it does not need a new top-level layer for the approved read-only slice.

These are manageable follow-up validation and migration tasks, not reasons to discard the existing UI or add another window system.

**Recommended extension boundary**

1. Keep GameMaker RoomUI flex panels, `obj_UI_parent`, buttons/fields, and canvas draw scripts as the view/layout substrate.
2. Continue using the existing window coordinator for visibility and lifecycle; validate it in GameMaker and migrate any remaining direct visibility paths only as separately scoped work.
3. Keep the approved workbench inside the existing tune-picker layer with internal detail tabs. Preserve the current Sets pane; do not create a dedicated set-workbench in this pass.
4. Add future modal/import/diagnostic surfaces only when their workflows are implemented; the read-only workbench needs no transactional authoring surface.
5. Treat resize/layout, focus/keyboard routing, nested canvas scroll/zoom, and unsaved-edit state as separate capabilities. A window coordinator should not become a replacement flex/layout engine or own music-specific rendering.

**Manual validation still required:** explicit `show` must be idempotent; `hide` must deactivate and clean up consistently; opening one exclusive dialog must not leave hidden controls receiving input; modal overlays must block clicks behind them; room entry/exit must produce the same declared window state; feature callbacks must run once per actual open/close transition.

**Verdict by requirement:** current system and coordinator are suitable for extending the tune-management UI as one workbench while reusing layouts/controls/canvases. Runtime lifecycle and modality checks remain open. A wholesale new window manager or replacement UI framework is not warranted unless the product explicitly requires independently movable/resizable windows, arbitrary stacking, or docking, none of which is currently established as a requirement.

### UI Asset Suitability Assessment

**Overall assessment:** The project has enough UI assets and objects to build a functional workbench in the established visual language. The existing resources are mainly generic chrome, buttons, list cells, and gameplay canvases; they are not a complete authoring-tool kit. Reuse the stretchable primitives and control dispatch pattern, then add a small, purposeful set of semantic icons, editing states, and domain-specific display assets. Avoid a wholesale art/UI reset.

#### Existing assets

| Asset family | Existing resources | Suitability |
|---|---|---|
| Window chrome | `spr_window_with_title` (about 509x633, nine-slice with a title-bar region), `spr_window_only` (about 509x560, nine-slice), `spr_window_close` (about 30x45, three frames) | Good starting point for the workbench shell, dialogs, and close affordance. They are generic, dark, and visually quiet; use them for chrome rather than as content panels nested inside more panels. |
| Buttons and state backgrounds | `spr_button_long` (three frames, nine-slice), `spr_button_round` (three frames, nine-slice), `spr_button_settings` (two fixed-size frames), `spr_cell_dark` (nine-slice), `spr_cell` and `spr_cell_content` | Reusable for labeled commands, tabs/segmented controls, rows, and selection backgrounds. `spr_button_settings` and `spr_cell` are fixed-size/non-nine-slice resources, so do not stretch them arbitrarily. The custom picker already draws hover/selected/focus-like states with boxes and color accents. |
| Small action controls | `spr_arrow_left`, `spr_arrow_right`, `spr_button_plus`, `spr_button_minus`, `spr_button_check`, `spr_window_close` | Useful existing shapes for stepping, navigation, binary selection, and dismissal. Plus/minus and checkbox sprites have multiple frames; confirm each frame’s semantic mapping before assigning disabled/hover/checked meanings. No confirmed icons for search, file import, play/pause/stop, save, edit, duplicate, delete, undo/redo, or score zoom. |
| Fields and settings rows | `spr_field_item` (about 631x58, fixed-size), `spr_setting_item` (about 781x48, nine-slice) | Existing backplates for settings and value fields. `spr_field_item` is not nine-slice enabled; prefer draw primitives or `spr_setting_item` for variable-width workbench rows. |
| Backgrounds/branding | `spr_backgnd_grey_tartan`, `spr_backgnd_grey_swirl`, `spr_main_menu`, `spr_btn_main_menu`; also legacy/unclear `Sprite7` and `Sprite12` | Suitable for existing menu/game identity or restrained empty-state framing. They are not needed behind dense editing canvases; audit the two generically named sprites before depending on them. |
| Fonts | `fnt_button` (Calibri Light 26), `fnt_setting` (Calibri Light 24), `fnt_measure` (Calibri Light 20), `fnt_title` (Calibri Light 26) | Provides several size roles, but all are the same light typeface and there is no clear compact/monospace/editor face. Check contrast and legibility at the picker’s scaled text sizes and on lower-resolution targets. A dedicated monospace font is useful for raw/prepared ABC and unit/UID inspectors. A music-notation font is unnecessary while notation remains rendered through score images. |

The sampled window, field, and button textures are plain dark panels with thin borders or simple gray state fills. This is a reusable neutral base, not a broad iconography or semantic-state library. There is no evident centralized UI palette/asset token resource; custom draw code sets colors locally.

#### Existing UI objects and what they provide

| Objects | Existing responsibility | Reuse boundary |
|---|---|---|
| `obj_UI_parent`, `obj_ui_controller`, `obj_ui_label` | Layer/instance registration, UI names/numbers, layer registries, and text-label registration | Reuse for room-authored controls; the registry is not a semantic widget or window-state model. |
| `obj_btn_base`, `obj_btn_main`, `obj_btn_check`, `obj_btn_field`, `obj_btn_fieldL`, `obj_btn_fieldR`, `obj_btn_label`, `obj_btn_winClose` | Shared button dispatch, checkbox/group actions, main commands, field decrement/increment, labels, close button | Reuse command dispatch and existing actions. Add narrowly scoped icon/toolbar, tab, transport, and destructive-action variants or wrappers rather than overloading button IDs and sprites. `obj_btn_field` is a legacy compatibility object. |
| `obj_field_base` | Settings/value display and canvas-anchor host; its draw path routes named timeline, notebeam, structure, and game-viz anchors into specialized renderer functions | Reuse for anchored canvases and simple values. It is not a multiline ABC text editor, searchable text field, slider, tree/table, or generic scrollable document control. |
| `obj_tune_picker` | Custom workbench browser/detail input and draw, search/filter/sort/scroll, score-preview cache, and embedded set-builder state | The initial release intentionally reuses this object and preserves its Sets pane. Keep future authoring ownership scoped and avoid moving set state in this pass. |
| `obj_game_viz` and `obj_game_controller` | Gameplay/review rendering, canvas composition, and timeline/playback orchestration | Reuse proven score/notebeam/structure rendering as preview sources behind explicit view APIs. Avoid making these objects the owner of tune-authoring controls or management-window state. |

Text editing exists narrowly for the set name through `keyboard_string`; there is no reusable text-entry/editor object or ABC syntax editor. Picker and score-review controls draw their own row states, scrollbar handles, and hitboxes in GML. That is effective for current fixed views, but future editors should share small control primitives to avoid duplicating interaction geometry and state handling.

#### Reuse, extend, and add for the workbench

| Workbench area | Reuse now | Extend or add |
|---|---|---|
| Shell/navigation | Existing titled picker root, close button, flex panels, UI labels, layer registration; internal detail tabs and coordinator-based modal input gating are code-complete | No new layer or coordinator is needed for this slice. Focus-return management, generalized scroll/zoom primitives, and lifecycle validation remain future work. |
| Tune browser/set pane | Existing `obj_tune_picker` list and saved-set patterns; search, rhythm/category/meter filters, title sort, explicit part selector, and existing Sets pane | Runtime validation and later reusable text/list controls; preserve Sets as-is and defer its migration. |
| Score/audio preview | Existing written-order Score review plus isolated, all-voices Preview Play/Stop for accepted tunes and ingested candidates | Preview and shared device-0 MIDI initialization passed owner testing without the settling delay. Broader transport and full score navigation/zoom/engraving are deferred. Score images remain generated tune assets, not UI chrome. |
| ABC/source view | Read-only Raw/Prepared ABC toggle and isolated candidate import/diagnostics are implemented | Runtime validation, accepted-tune re-ingestion, editing, line diagnostics, and broader provenance tooling remain. |
| Structure/beat/rhythm | Basic compiled-bar/role inspection and runtime-resolved rhythm details are code-complete | Complete source/playback mapping, finalized pickup semantics, beat/subdivision visualization, profile assignment, and metronome audition remain future work. |
| Performance editor | Existing notebeam rendering and click/selection pattern | Event selection handles, onset/duration drag affordances, add/delete/undo/redo commands, take comparison/dirty/save states. Reuse renderer data, not gameplay-specific input ownership wholesale. |
| Embellishments | Existing plus/minus, cells, labels, catalog data and playback expansion | Variant/default/anchor icons and preview states; component/event timeline marks. Categories and anchors need text/shape labels as well as color so meanings remain clear. |
| Shared typography/states | Existing font size roles and frame-based button states | Add monospace ABC font; define centralized palette/spacing/state tokens; check contrast, focus ring, disabled and destructive states; audit available glyph coverage for ABC notation and symbols. |

#### Plan integration

| Plan phase | Asset work to include |
|---|---|
| Phase 1 — Stabilization | Inventory and name the current assets; map button/check sprite frames to semantic states; record fixed versus nine-slice dimensions; verify font glyph coverage and scaled readability. No broad new art set. |
| Phase 2 — UI Infrastructure | Define shared palette/spacing/type roles and focus/disabled/selected/error states. Add the icon-button and reusable text-entry/tab/list primitives needed by later phases; centralize lifecycle in the window coordinator. Reuse window/cell assets. |
| Phase 3 — Tune Browser + Preview | Add search/filter/sort and audio transport icons, reusable list/detail row states, score preview navigation/zoom, and empty/loading/missing-score states. |
| Phase 4 — Tune Management | Add monospace ABC display/edit support if editing is approved; structure-role markers, beat/subdivision/pulse display, metronome audition controls, and diagnostic severity markers. Keep rhythm grid rendering resolution-independent. |
| Phase 5 — Set Builder | Reuse list rows, reorder arrows, plus/minus, save/confirm patterns; add transition/profile/performance indicators only when those controls enter scope. |
| Phase 6 — Performance Editor | Add event selection/drag handles and explicit add/delete/undo/redo/save states; use existing notebeam drawing as the base renderer. |
| Phase 7 — Embellishment Management | Add anchor/component/variant visual states and preview transport; reuse catalog row and editor field primitives. |

**Asset decision:** do not build a large sprite pack before the UI interaction model is settled. First standardize the existing state frames and palette, then add the smallest icon set that maps to actual commands. Draw musical grids, beat weights, and event handles in GML for crisp scaling; use sprites for stable controls and symbols.

## B. Existing Pipeline Outputs

### Concrete runtime sample: Dalnahasaig

The sample is under `%LOCALAPPDATA%/Silly_Wizard/tunes/Dalnahasaig/`, outside the repository. Its directory contains `raw.abc`, `prepared.abc`, `tune.meta.json`, the compiled layer files, and `score/` export metadata.

- **Raw ABC:** title `Dalnahasaig`; `M:C`; `L:1/8`; `R:Strathspey`; composer `Arr. Hamish Moore`; `Q:106`; `K:HP`. The body contains two sections of pipe melody notation and embellishment literals.
- **Prepared ABC:** normalizes the voice to `V:pipes_melody`, adds `P:1`, preserves the musical body/line layout, and supplies the prepared source used by the score engraving command.
- **Manifest:** tune UID `Dalnahasaig`; one voice (`pipes_melody`); authored defaults currently `pointing_id: written`, empty pulse/grouping/variant IDs; tags empty. **Observed runtime value:** `source.abc` is `prepared.abc`, while the folder also contains `raw.abc`.
- **Structure (L0):** `compiled/Dalnahasaig.structure.json` describes one part (`part_id: 1`) with 17 playback measures, each four beats in this tune; no pickup is marked. `structure.bars[]` is the written-bar alignment layer used to map score snippets to structural measures.
- **Beatgrid (L1):** `compiled/Dalnahasaig.beatgrid.json` has 2 tune units per beat and 4 beats per measure, with stable beat UIDs and initial weight 1. The resulting grid has 68 beat positions for the 17 measures.
- **Events (L2):** `compiled/Dalnahasaig.events.json` contains the `pipes_melody` stream. Records have event/measure/beat UIDs, note letter, written/total units, and flags/attachments. The opening events include `{g}` ornament attachments and explicit long/short broken-rhythm pair metadata; ornament components are expanded later during `run_build`.
- **Provenance/cache:** `compiled/Dalnahasaig.compiled.json` combines the layers; `Dalnahasaig.provenance.json` records compiler/schema versions and ABC/config hashes. The sample provenance timestamp is 2026-09-22.
- **Score-image stage:** `score/render_score_images.bat`, `score/pipes_melody/abc_to_png_settings.json`, and `Dalnahasaig.score_groups.json` exist. TM0.3 ran the batch, which invoked `C:\tools\abc_to_png.js` on `prepared.abc` and emitted `score/pipes_melody/score_images.json` plus `m001.png`–`m016.png`; the manifest has 16 image metadata entries.

### Implemented artifact lifecycle

The authoring path is implemented in `tune_author_create_from_abc` / `tune_author_create_from_staged`. It writes to `scr_path("tunes")`, validates compile/library dependencies, stores raw and prepared ABC, compiles the canonical layers and provenance, writes the combined cache and `tune.meta.json`, creates score-render inputs, and returns a library index entry. Tune discovery scans the runtime tune root and treats `tune.meta.json` as the identity/discovery boundary. Loading checks provenance and validation, rebuilding a missing/stale workspace compiled cache from the manifest’s ABC when needed. `scr_load_tune_library` scans workspace and built-in roots, merges history, sorts, and persists the derived index under `scr_path("library")`.

The architecture is manifest-backed ABC compilation followed by per-run projection. `tune_compile` parses ABC directly into canonical unit-space layers; the prepared ABC is a separate normalized representation consumed by the score engraver. Score images are a derived external engraving output: authoring writes a deterministic `.bat` command/config/group bundle; running that batch produces per-voice `score_images.json` and PNGs, which the runtime score loader reads. Thus the tune pipeline is functional, while image rendering is an explicit external stage rather than an in-process compiler stage.

| Output | Current location/shape | Current status and limitations |
|---|---|---|
| Raw ABC | `<tune-folder>/raw.abc` from the current ingestion function | Source notation is stored separately. The runtime sample’s manifest currently identifies `prepared.abc` as `source.abc`, so the sample manifest does not follow the intended raw-source naming contract. |
| Prepared ABC | `<tune-folder>/prepared.abc` from `tune_author_write_prepared` | Canonicalized headers/voices and parts, with repeats/endings expanded and line breaks retained. Used as the score engraver input; compile layers are built from the ABC passed to `tune_compile`. The source-artifact detector excludes `.prepared.abc` suffixes, but this writer’s filename is `prepared.abc`; Dalnahasaig’s manifest confirms the resulting source selection must be corrected or explicitly defined. |
| Structure (L0) | `compiled/<uid>.structure.json`; combined in `<uid>.compiled.json` | Contains parts, playback-expanded measures, unit spans, expected/actual beats, pickup role, complement UID, and `structure.bars[]` with written bar spans/roles. Current compiler derives L0 from the first voice; part identity is fixed to `1`. It pairs an initial pickup with a matching short final measure. Internal partial bars are classified in `bars[]`, but not as a fully explicit general internal-pickup type in the measure model. |
| Beat map (L1) | `compiled/<uid>.beatgrid.json` | Unit-space beat UIDs, beat index, units-from-start, meter-derived counts, initial weight `1`. Pulse emphasis/warping is resolved at run build, not baked into this static map. |
| Event list (L2) | `compiled/<uid>.events.json` | Per-voice event arrays with stable event/measure/beat IDs, position, note letter/duration, broken-rhythm pair fields, and unexpanded embellishment attachments. It is not a full notation/event transcript: bar events and standalone ornament rows are not retained as such; rests do not have a distinct L2 rest record. |
| Combined cache/provenance | `compiled/<uid>.compiled.json` and `compiled/<uid>.provenance.json` | Combined envelope carries metadata, layers, annotations, and provenance. Cache is rebuildable when missing/stale. Provenance includes schema/compiler version and ABC/config hashes. |
| Score images | `score/<voice>/score_images.json` plus PNGs and sidecars | The authoring path writes a configured per-voice batch for external `abc_to_png.js`; the batch produces image manifests/PNGs, and runtime loads them as dynamic sprites. They are derived and not a critical playback dependency. Dalnahasaig has the batch/config/group metadata but no rendered image output in the inspected runtime snapshot. |

Relevant implementation: [`scr_tune_authoring.gml`](scripts/scr_tune_authoring/scr_tune_authoring.gml), [`scr_tune_compile.gml`](scripts/scr_tune_compile/scr_tune_compile.gml), [`scr_tune_manifest.gml`](scripts/scr_tune_manifest/scr_tune_manifest.gml), [`TUNE_PIPELINE_CONTRACT.md`](TUNE_PIPELINE_CONTRACT.md), and [`Tune Processing Reference.md`](Tune%20Processing%20Reference.md).

### Metadata and categories

The manifest already has identity, source/artifact paths, descriptive title/composer/rhythm/meter/default tempo, `authored`, `annotations`, and `tags`. Authored settings reserve `pointing_id`, `pulse_id`, `grouping_id`, and `embellishment_variant_set`. The pure tune-library index is intended to expose title/composer/rhythm/meter/parts/measure count/voices/pickup/tags/history/score/compile diagnostics.

Tags exist as a free-form string array, but a category taxonomy and tag editing workflow do not. The library index is derived and picker sorting/filtering changes should not rewrite tune source or manifests unintentionally.

## C. Existing GameMaker Objects and Data Flow

| Responsibility | Existing owner(s) | Notes |
|---|---|---|
| Playback/controller | `obj_game_controller`; `scr_tune_scripts.gml`; `scr_button_scripts.gml` | Controller Step pumps scheduler and timeline ticks. `script_tune_callback_batched` dispatches due event groups. `start_play` activates the prepared events and binds timeline state. |
| Timeline canvas | RoomUI `timeline_canvas_anchor` (`obj_field_base`) + `scr_game_viz.gml` | Base timeline plus scrolling overlay/score lane. Render-plan caching and optional surfaces exist. |
| Score renderer | `gv_draw_timeline_canvas_overlay`, score-plan helpers in `scr_game_viz.gml`; `scr_score_sprites_load` in `scr_tune_load.gml` | Uses per-voice manifests, score PNGs, structural bars, playback-to-image maps, and dynamic sprite caches. This is an in-play/review lane, not a full-page tune preview. |
| Tune structure | `gv_draw_tune_structure_panel` and structure model/helpers in `scr_game_viz.gml` | Playback-derived structure/navigation panel; not an ABC authoring view. |
| Event-list generation | `tune_compile_stage_build_events` and `run_build` in `scr_tune_compile.gml` | Compile builds L2; run build applies resolved settings and projects to scheduler events. These are separate layers and should stay so. |
| Tune/set loading | `scr_tune_load.gml`; `scr_set_scripts.gml`; `obj_tune` | Manifest-backed loader validates/rebuilds compiled cache; set path loads tune structs per segment. |
| Global/UI state | `obj_game_controller` Create; `obj_ui_controller` Create; `obj_tune_picker` Create; `obj_tune` | Controller owns broad playback/MIDI globals; UI controller initializes layer and selection state; picker owns list/set-builder state; tune instance holds selected loaded data. Global ownership is documented in `WORKSPACE_MAP.md`. |
| Room transitions | `scr_goto_playroom`, `scr_goto_mainmenu` in `scr_button_scripts.gml`; deferred layer switching in `obj_game_controller` Step | Play preprocesses before `room_goto`; pending layer mode is applied in the destination room after the transition. Main-menu return stops MIDI and resets playback/loop state. |

## D. Known Issues and Confidence

| Area | Finding | Status |
|---|---|---|
| Timeline animation on room entry | The 2026-09-24 plan says code now holds the timeline stationary until scheduler start and resets on re-entry/replay. | **Code done, unverified** in the plan; requires live GameMaker confirmation. |
| Crashes after playback | No unresolved generic post-play crash is identified in current plan notes. A loop-exit scoring crash was historically fixed; a 2026-09-06 runtime pass reported no crashes after a transition-contract fix, while several behavioral fixes still awaited re-confirmation. | **No current generic crash evidenced**, but not equivalent to a fresh full regression pass. |
| Missing structure maps | Missing/stale combined compiled cache can rebuild from the manifest ABC. The authoring compiler also emits separate structure/beatgrid/events/provenance files. Dalnahasaig has all these compiled outputs in the runtime corpus. | **Recovery exists.** Remaining work concerns source-faithful physical-bar mapping and validating the corpus broadly, not implementing the pipeline. |
| Score image flicker | No unresolved score-image flicker report was found in current notes. A 2026-06 A/B run reported no correctness regression or material in-play penalty; later notes focus on score-row mapping and render-plan behavior. | **Not evidenced as a current defect**. Current loop score-image mapping remains under validation. |
| Pickup handling | Initial pickup head/complement pairing is explicit but inferred from matching beat budgets. Written bars classify short spans as pickup/complement; internal pickups are not a fully stable explicit structural category everywhere. Historical set/loop image-offset defects were fixed in code and still require runtime matrix coverage. | **Known semantic and validation risk**; initial vs internal pickup rules need owner decision. |
| Rhythm filter | Manifest rows expose `rhythm_type`, but the picker helper checks existence of `rhythm` and then reads `rhythm_type`. | **Likely current bug**, directly visible in code; verify on a manifest-backed row. |
| Prepared/raw ABC detection | Prepared writer emits `prepared.abc`; manifest detector’s exclusion targets `.prepared.abc`. | **Potential artifact misclassification**; verify directory enumeration and repair naming/detection contract. |
| Loop score mapping | 2026-09-24 plan records fixes implemented but pending runtime coverage across starting row, jump, spacer, pickup, and repeat cases. | **In progress / runtime unverified**. |

Sources for outstanding runtime gates: [`PROJECT_PLAN.md`](PROJECT_PLAN.md), [`TUNE_PIPELINE_NON_UI_COMPLETION_PLAN_2026-08-22.md`](TUNE_PIPELINE_NON_UI_COMPLETION_PLAN_2026-08-22.md), and [`SCORE_IMAGE_PLAN.md`](SCORE_IMAGE_PLAN.md). Historical bugs in those logs should not be treated as current defects unless reproduced.

## Part 3: Gap Analysis and Requirements

### A. Missing or partial subsystems

**Tune browser and preview**

- Full-text search and robust filters for tags/categories/composer/meter/parts/availability.
- User-facing multi-field sorting and a clear selected-tune detail pane.
- Traditional score pages or a readable full-tune score view; current score images are playback-lane sprites.
- Audio preview independent of entering the gameplay room, plus preview transport/stop behavior.
- Preview display of tune metadata, structure, available voices/parts, profiles, and saved performances.
- Per-run selection for BPM, swing/pointing, grace timing, pulse/grouping, voice/part, and performance profile, with clear default/inheritance behavior.

**Tune management and musical structure**

- Paste/file import UI, raw ABC viewer/editor, prepared ABC viewer, ingestion progress, diagnostics, and safe re-ingest/identity handling.
- A structure viewer organized into score lines, with explicit standard/pickup/complement/donor semantics and part/repeat/source-to-playback mapping.
- A beat/subdivision viewer/editor, pulse-weight editor, pattern catalog/default resolution, and metronome audition.
- Rhythm profile browser/editor for pointing pairs, pulse profiles, grouping, and default gracenote timing.
- Tune-level embellishment inventory and explicit variant selection.

**Performance profiles**

- Browse saved performances and select a default performance per tune.
- Side-by-side/overlay preview using audio, notebeam, and structured data.
- Notebeam event selection and edit of start/duration, add/delete, save/undo, and validation. Current runtime capture/history is not a user-facing editable performance model.
- Stable performance identity, source run settings/provenance, and migration/retention rules.

**Embellishment management**

- Search/filter/catalog UI; metadata editor for ABC/events/durations/anchor/name/default/voice/variant; create/duplicate; preview; validation.
- A stable category taxonomy and rules for inheritance/overrides between library defaults, tune variants, and per-run choices.

**Data and rendering gaps**

- Resolve initial/internal pickup semantics and preserve physical source bars separately from repeat-expanded playback measures.
- Preserve ABC notation features needed for faithful display: accidentals, octave, chords, slurs, beams, parts, endings, and diagnostics for unsupported syntax.
- Align prepared ABC, parser structure, score images, and compiled bars to one explicit source/playback mapping.
- Add event-list/beat-map inspectors that expose units and stable UIDs without confusing static compile layers with run-time warped timing.
- Add reusable virtualized list/detail, scroll, zoom, selection, undo/redo, and preview controls where the current custom canvas code does not cover the authoring workflow.
- Add import/export atomicity, schema versioning, validation, backups, and cache invalidation for user edits.

### B. Questions for the project owner

1. Should windows be modal, docked, tabbed, or independently closable? Which screens must remain visible together, and should management work while playback is active?
2. What are the target minimum resolution and scaling/accessibility requirements? Which canvases need independent scroll, zoom, pan, keyboard navigation, or touch support?
3. Is score rendering a static page preview, continuous score, per-part score, or all three? Must repeat signs/endings display traditionally, or should playback-expanded notation be the default?
4. Is raw ABC strictly read-only, or may users edit it in-app? Which ABC syntax must be round-tripped losslessly, and should prepared ABC ever be editable?
5. Should ingestion compile on the UI thread, run as a cancellable staged job, or use an external exporter for score images? What is the failure/rollback behavior?
6. Which metadata are required and which are optional: composer, source, tags, difficulty, tune family, meter, tempo, parts, pickup type, last played, score, and availability? Are categories controlled vocabularies or free-form tags?
7. Do per-run BPM/swing/grace/pointing/pulse/grouping/voice settings inherit player → tune → set segment, and can each layer override independently? Which performance profile is part of this chain?
8. What exactly is a performance profile: a captured take, a teacher-authored target, or both? Which event fields can be edited, and what constitutes a minor correction versus a new performance?
9. What is the canonical score/timing relationship for recorded performances when a tune’s ABC or measure count changes? Should edits create a new version and preserve old scores?
10. How should embellishments be categorized (pattern, technique family, voice, anchor, difficulty, tune/rhythm style)? What is the precedence of library default, tune variant, event override, and run setting?
11. For pickups, are initial pickup heads and internal pickup bars one shared concept? How are donor bars identified, and may a pickup pair span parts, repeats, or endings?
12. Are saved sets expected to support transitions, per-tune performance/profile, voice/part, count-in, metronome pattern, and arbitrary order? Should set entries reference tune UID rather than a path/filename?
13. Which platforms and filesystem constraints must import/export support? Is the external score exporter a permanent dependency or should rendering move in-process?

### C. Technical risks

- **Pipeline disagreement:** compiler reads raw ABC while score export reads prepared ABC; repeated bars/source lines and score images can drift without a common physical-source map.
- **Pickup and repeat identity:** initial pickup is paired heuristically; internal pickups and donor bars lack one universal persisted role. Playback-expanded measures can lose physical source identity.
- **Metadata/index mismatch:** picker rhythm lookup appears to use the wrong presence key. Prepared ABC naming also appears inconsistent with artifact detection; Dalnahasaig’s manifest currently identifies `prepared.abc` as its source. The populated runtime index provides data to add a regression check for both cases.
- **Incomplete parser semantics:** the committed parser contract documents unsupported/approximated ABC cases; editing or engraving requires broader source fidelity than playback currently needs.
- **Schema/version churn:** UID re-keying after structural edits can orphan annotations, timings, and performances unless versioning and re-key diagnostics are first-class.
- **Large custom draw script:** `scr_game_viz.gml` owns significant timeline, structure, score, loop, review, and performance visualization behavior. Adding authoring UI there risks draw-time cost and behavioral coupling; new management canvases should have narrower ownership.
- **Surface/cache lifecycle:** existing canvases use dynamic sprites/surfaces and cadence caches. Preview navigation, room changes, resizing, and asset reload need explicit invalidation and resource cleanup.
- **Score-image cost/correctness:** image generation is external and per-voice; runtime has score map/group fallback paths. Missing/stale image manifests must not block tune browsing or playback.
- **User data safety:** tune editing, set changes, performance edits, and embellishment edits need atomic writes, backups, unsaved-change prompts, and distinction between source and derived cache.
- **Runtime gates:** timeline entry, pickup/set/loop score parity, and recent pipeline fixes have documented manual GameMaker validation pending. This report does not substitute for those checks.

## Part 4: Multi-Phase Development Plan

### Owner-Approved Initial Workbench Slice

The current authorized implementation is narrower than the full long-term Tune Management roadmap. Revised-plan Steps 1–4 are code-complete, with GameMaker runtime validation pending:

1. **Browser data contract:** derived index rows expose category and score availability/count; category is read from ABC `G:` when rebuilding manifests and falls back to source ABC for older manifests.
2. **Workbench shell and browser:** extend the existing tune-picker window/canvas with title search, rhythm/category/meter filters, title A–Z/Z–A sort, explicit selection, and a detail pane. Preserve the existing Sets pane; do not migrate it.
3. **Player preferences:** edit and persist BPM, swing, and grace per player by tune UID, with legacy filename-key migration. These are player preferences, not authored-tune edits; browser edits do not mutate active tune globals.
4. **Read-only inspection:** Overview, compiled Structure, selected-part Score pages, runtime-resolved Rhythm details, and Raw/Prepared ABC. Score images and missing/error states are shown without starting gameplay.

Bounded Audio Preview Play/Stop and shared MIDI readiness passed owner runtime validation. The candidate slice stages and reviews one selected ABC outside the library; manifest-last publication and Cancel passed owner runtime validation, including built-in and writable identity collisions. In-place re-ingestion and set-workbench migration remain future work. Basic compiled-bar inspection does not finalize source-to-playback mapping or internal-pickup/donor semantics.

**Status:** source-level implementation is code-complete for this slice, but the complete slice is not yet runtime-verified. The manual GameMaker validation checklist is the next gate. Do not mark a work item runtime-verified based on static inspection or project-file parsing.

### Roadmap Operating Rules

- Treat the manifest-backed pipeline and LocalAppData tune corpus as existing product infrastructure. UI reads validated tune data and requests owned write/ingestion APIs; it does not edit compiled caches or invent a parallel tune store.
- Keep source ABC, prepared ABC, compiled layers, rendered score images, and runtime events distinct. Every preview/editor must show which representation it is using and preserve provenance through source-to-playback mapping.
- Retain RoomUI flex panels, existing controls, and gameplay renderers. Add the small window-state coordinator and workbench shell from the Window System Assessment; do not build a second layout engine or put new authoring behavior in `scr_game_viz.gml`.
- Apply asset work incrementally: standardize existing palette/type/state tokens first, then add semantic icons and specialized editor controls when a phase needs them. Use GML drawing for scalable musical grids/handles and sprites for repeatable semantic controls.
- Make edits transactional: validate before write, preserve authored fields, atomically publish source/manifest/set/profile changes, record diagnostics, and rebuild only derived caches whose provenance changed.
- Separate code-complete from runtime-verified. Each phase has a source-level check and a manual GameMaker acceptance gate; no phase is called complete solely because code compiles.

### Entry Gate — Existing Pipeline and Runtime Baseline

The owner accepted the documented residual runtime caveats for the initial read-only browser/inspection slice. Broad authoring and release remain gated on the pending non-UI manual runtime gate in `TUNE_PIPELINE_NON_UI_COMPLETION_PLAN_2026-08-22.md` and the outstanding runtime follow-ups listed above.

**Tasks:** Verify the manifest source/raw ABC contract against the runtime corpus; fix the prepared-source selection and picker rhythm-field issues with regression cases; run the existing compile fixtures and cache rebuild checks; confirm no regressions in single tune, set, transition, replay, pickup, score, and loop paths; complete the preplay-timeline and score-row mapping manual checks; verify score-image batch success/failure reporting on one representative tune.

**Exit criteria:** the supported runtime loader still uses manifest-backed compiled data; source/provenance identity is deterministic; representative playback is accepted as stable by the project owner; artifact failures are diagnosable and do not silently misidentify a derived file as source. Known loop or internal-pickup score-image imperfections may be deferred when explicitly accepted and assigned to a later UI/structure checkpoint; they must not be represented as runtime-verified by the coding agent.

### Phase 1 — Stabilization and Data Contracts

**Goals:** Validate the existing runtime corpus and close targeted correctness gaps in tune discovery, ABC source identity, playback entry, and source/playback mapping. The pipeline and corpus already exist; this phase adds repeatable regression coverage. Final internal-pickup interpretation is deferred until the structure UI can expose the mapping and owner review it.

**New code:** Pipeline fixture corpus and headless/debug acceptance report; assertions for manifest artifact paths, deterministic source selection, structure/pickup roles, score-bar mapping, and picker metadata.

**Refactors:** Fix rhythm filter field access; reconcile prepared ABC writer/detector names; test Level-file creation and rejected-ingestion cleanup as one transaction; document physical-bar versus expanded-measure mapping; preserve current pickup/donor classification and explicitly label unresolved internal-pickup cases; finish or explicitly disposition pending timeline/loop validation.

**Assets:** Supplement the production runtime corpus with small fixture ABC files covering straightforward, pickup, internal partial, repeats/endings, broken rhythm, multiple voices, and missing score images. No polished UI assets required.

**Dependencies:** None. This phase gates broad authoring and release; the owner has allowed the initial read-only workbench under the documented residual-runtime caveat.

**Deliverables:** Regression fixtures and a repeatable acceptance summary; source-bar/playback identity contract with unresolved internal-pickup semantics recorded for TM4.4 review; verified tune index row contract; source/prepared artifact detection contract; explicit score render job status (queued/succeeded/failed/missing).

**Exit criteria:** fixture compile/index results are deterministic across repeat runs; manifest discovery identifies the intended raw source; rhythm filtering uses the canonical index field; no untriaged critical regression remains. Owner-accepted loop/internal-pickup score-image imperfections are documented and assigned to TM4.4, and do not block TM2/TM3 read-only work.

### Phase 2 — UI infrastructure

**Goals:** Support dense, reliable management workflows without duplicating picker-specific geometry and state logic. The initial workbench reuses the existing tune-picker window and canvas; it does not introduce a separate window manager or migrate Sets.

**New code:** The initial slice adds internal detail tabs and a list/detail canvas to the existing picker. Reusable text-input, unsaved-change, diagnostics, focus/accessibility, and generalized scroll/zoom primitives remain future UI-foundation work; this slice uses focused workbench-local input and scroll state.

**Refactors:** Clarify responsibilities among `obj_ui_controller`, `obj_UI_parent`, field/button objects, and custom canvas scripts. Keep `scr_game_viz.gml` focused on gameplay/review rendering; move new management draw/input code to owned scripts.

**Assets:** Reuse current window/cell/button assets initially; add clear transport, import, preview, and edit icons only where existing assets do not cover them.

**Dependencies:** Phase 1 schemas and validated UI requirements.

**Implementation order:** (1) define `ui_window_state` descriptors and idempotent show/hide/toggle APIs; (2) route current window and room-transition lifecycle through the coordinator; (3) define shared layout, type, palette, and interaction-state tokens; (4) validate coordinator modal blocking and build reusable focus-return/unsaved-change primitives; (5) extract generalized list/detail and scroll/zoom canvas behavior from the current workbench-local implementation; (6) establish management-owned controller/state and save/diagnostic APIs.

**Deliverables:** initial workbench shell in the existing picker layer, plus the remaining reusable UI primitives and lifecycle checks. Manual lifecycle/focus/resolution checks are still required.

**Exit criteria:** repeated show/hide calls are idempotent; hidden controls do not process input; overlays obey their declared modal/exclusive/coexisting role; every new view can be opened/closed/navigated without direct layer toggles; interaction remains usable at agreed target resolutions.

### Phase 3 — Tune browser and preview

**Goals:** Make tune discovery, comparison, read-only inspection, and per-player preferences usable from one screen.

**New code:** Browser/detail controls include title search, rhythm/category/meter filters, title sorting, explicit part selection, written Score images and BPM/swing/grace preferences. Bounded independent Preview Play/Stop now reuses the musical/MIDI pipeline without gameplay state. Category/tag editing, broader sorting, profile/performance selectors, full engraving and zoom remain deferred.

**Refactors:** Extend the derived tune-library index from manifest metadata without making it authoritative; correct filter/sort controls and avoid rescanning/recompiling on each view interaction; centralize settings resolution display with the existing runtime resolver.

**Assets:** Score page/image presentation and audio preview resources; reusable preview transport controls.

**Dependencies:** Phases 1–2; the existing runtime tune corpus and agreed metadata taxonomy.

**Implementation order:** validate the new bounded Play/Stop audio slice in GameMaker before expanding preview controls. Preview must not enter a gameplay run or mutate tune metadata.

**Deliverables:** initial searchable/filterable list, selected-tune summary, read-only score inspection, explicit part selection, and persistent per-player BPM/swing/grace preferences. Audio, richer sort, profile/performance settings, and expanded preview states are future work.

**Exit criteria:** initial code is complete, but runtime validation remains open for corpus responsiveness, filters/search, missing score states, preference persistence, and Play handoff. Audio transport and broad settings-preview criteria are deferred.

### Phase 4 — Tune management and structure/rhythm authoring

**Goals:** In the next authoring milestone, import/re-ingest ABC safely and expand compile-layer inspection/configuration. The initial release only exposes read-only compiled structure, resolved rhythm details, and raw/prepared ABC.

**New code:** Future work includes paste/file import, transactional ingestion/re-ingestion, authoring diagnostics, source/playback mapping, beat/subdivision visualization, pulse/metronome audition, rhythm-profile assignment, and tune embellishment variant selection.

**Refactors:** Make prepared ABC/source mapping a defined pipeline stage; preserve source bars, parts, repeat/ending provenance, and unsupported syntax diagnostics; add validated manifest edit APIs and cache/provenance invalidation; do not let UI write compiled cache directly.

**Assets:** ABC text/editor styling, structure line layout, beat/pulse glyphs, metronome preview states.

**Dependencies:** Phases 1–3; pickup/part mapping decision and score rendering contract.

**Implementation order:** next authoring milestone begins with import staging and transactional re-ingestion after workbench and preview; then extend read-only ABC/structure inspection into source-to-playback mapping, beat/rhythm authoring, and tune-level embellishment assignment. Keep source editing opt-in until round-trip requirements are settled.

**Deliverables:** future transactional ingestion flow with preview/diff and failure rollback; expanded source/prepared ABC provenance and diagnostics; source-to-playback structure mapping; beat/pulse visualization and audition; profile selection; tune-level embellishment summary and variant assignment. Initial read-only ABC and basic compiled-bar views are implemented separately.

**Exit criteria:** an imported fixture can be previewed, accepted, compiled, and rediscovered without corrupting the previous tune; structure/beat/event selections resolve to stable UIDs; source-to-prepared-to-image-to-playback mapping can be traced; pulse/pointing/grace preview uses the same resolver as playback; unsupported ABC constructs are surfaced rather than silently normalized away.

### Phase 5 — Set builder completion

**Goals:** Turn current set pane into a complete set editor with stable references and predictable settings inheritance.

**New code:** Set profile/voice/performance selectors, transition editor, richer per-entry settings, validation preview, reorder keyboard controls, broken-reference handling, duplicate/rename workflow.

**Refactors:** Store tune UID rather than relying on filenames where possible; version set schema; share the effective settings resolver with single-tune preview and gameplay; ensure saves are atomic.

**Assets:** Transition types and compact per-slot setting/profile indicators; likely reuse current set-pane visuals.

**Dependencies:** Phases 1–3; decision on tune/set/player override precedence. Can begin UI sketching during Phase 3 but should not finalize the data contract earlier.

**Implementation order:** agree set schema and inheritance; add tune-UID references and compatibility handling; complete transition/profile/per-run settings; provide validation and preview; only then replace direct/legacy set-edit flows. Keep the current saved-set pane usable during migration.

**Deliverables:** versioned set model, editor for create/duplicate/rename/delete, add/reorder/remove, transition and per-tune settings, settings inheritance display, validation/preview, safe save/load/migration behavior.

**Exit criteria:** saving and reloading preserves order, tune identity, transition, and overrides; removed/missing tunes are shown as errors and cannot silently resolve to a different tune; single-tune and set previews use identical effective-setting rules; existing set playback contracts pass.

### Phase 6 — Performance editor

**Goals:** Browse recorded takes and make auditable corrections to teacher/practice target performances.

**New code:** Performance index/browser, audio/notebeam/data preview, selection/edit tools for onset and duration, add/delete, undo/redo, save-as/version history, default performance assignment.

**Refactors:** Define a stable L5 performance schema and relation to tune UID/version/run configuration; separate raw capture from curated target; validate note ordering, overlap, voice, and duration after edits.

**Assets:** Selection handles, edit cursor states, take comparison/preview controls.

**Dependencies:** Phases 1–2 and 4; finalized performance semantics and tune versioning.

**Implementation order:** define capture-versus-curated target roles and schema; add performance index and default selection; build read-only audio/notebeam/data preview; add edit selection and onset/duration operations; add delete/add, undo/redo, save-as/version, and default assignment after edit validation exists.

**Deliverables:** performance browser, run-context/provenance display, preview, event edit tools, versioned save path, and tune-level default-performance selection.

**Exit criteria:** edits are reversible before commit, validate voice/time/duration/ordering, never overwrite the raw captured take without confirmation, and remain associated with the correct tune identity/version and source run settings; preview and scorer consume the same selected performance representation.

### Phase 7 — Embellishment management

**Goals:** Make the existing embellishment catalog discoverable, editable, duplicable, and previewable.

**New code:** Catalog search/category filters, metadata and component editor, duplicate-as-variant, default assignment, note-context preview, validation and audition.

**Refactors:** Version the library schema; define anchor/timing/voice/variant precedence; share compile/runtime validation; protect library changes with backups and missing-definition diagnostics.

**Assets:** Ornament notation/component timeline, anchor markers, preview transport.

**Dependencies:** Phases 1–2 and 4; category, anchor, and timing-mode decisions.

**Implementation order:** settle category/taxonomy and precedence; expose read-only catalog/search/preview; implement metadata editing and validation; add duplicate-as-variant and default selection; support note-context audition and transactional library publication.

**Deliverables:** catalog browser, metadata/component editor, variant duplication, default designation, contextual preview, and validation/diagnostics for unresolved patterns and anchors.

**Exit criteria:** library edits are versioned/backed up and validated; duplicate variants do not mutate their source record; chosen defaults resolve consistently in tune preview and runtime playback; invalid definitions fail visibly without crashing tune load.

### Delivery Roadmap

The phases above define subsystem scope. Deliver them in these user-visible increments so the team can ship a useful slice before all authoring tools are complete.

#### Increment 0 — Baseline and decisions

**Includes:** Entry Gate and Phase 1, plus owner decisions needed to prevent schema/UI rework.

**Accepted for the initial slice:** one read-only browser/detail workbench in the existing tune-picker window; explicit part selection; player-owned BPM/swing/grace preferences; per-bar score images arranged in musical lines when assets exist; and read-only Raw/Prepared ABC. Still open for later milestones: minimum supported resolution and keyboard/focus expectations, metadata/tag policy, broader settings inheritance, raw ABC editing, source-bar identity, performance capture-versus-curated meaning, and embellishment taxonomy/precedence.

**Deliver:** validated corpus baseline, regression fixtures, decision record, and explicit accepted runtime deferrals.

**Gate:** no unresolved source identity or playback regression that can invalidate browser previews or authoring writes. Unsettled product decisions get documented defaults and must not block a read-only prototype.

#### Increment 1 — Workbench shell and reusable UI primitives

**Includes:** Phase 2 foundation only, using existing RoomUI/flex/layout and asset primitives.

**Build:** The initial workbench shell/detail tabs are code-complete inside the existing picker. Continue with shared focus/modal behavior, generic text input, diagnostics/confirmation surfaces, and generalized canvas scroll/zoom interfaces as separate work.

**Gate:** Manual GameMaker open/close/reopen, room-transition, focus, and resolution checks pass; these checks remain pending for the initial slice.

#### Increment 2 — Tune browser vertical slice

**Includes:** Phase 3 initial read-only browser, score inspection, and per-player preference path. Audio preview is explicitly deferred and is not a condition of the initial browser/inspection release.

**Build:** Code-complete: manifest/index-backed title search, rhythm/category/meter filters, title sort, tune detail metadata/parts, selected-part per-bar score images in musical-line geometry with missing/error state, per-player BPM/swing/grace persistence, and read-only Rhythm/ABC/Structure views. Preserve the current set builder; do not migrate it.

**Gate:** Manual validation remains pending: a user can find a tune, inspect metadata/part and available score images, edit per-player preferences, and start ordinary gameplay without changing source files or loading every tune’s compiled cache into memory. Audio preview, tag editing, and the full settings resolver UI are future work.

#### Increment 3 — Safe tune ingestion and structural inspection

**Includes:** Next authoring milestone, after the initial workbench and preview work; transactional authoring is not part of the current implementation.

**Build:** paste/file ABC import, diagnostics and artifact-status view, pre-ingestion preview/diff, transactional accept/reject/re-ingest, and extension of the current basic Structure view into source-bar/playback/image mapping.

**Gate:** a fixture can be imported, inspected, accepted, compiled, and rediscovered; a rejected or cancelled operation leaves the prior valid tune intact; source-to-prepared-to-compiled-to-score mapping is inspectable; unsupported syntax and unavailable score rendering are explicit states.

#### Increment 4 — Tune settings, rhythm, and set editing

**Includes:** Phase 4C/4D and Phase 5. Set work may start after Increment 2’s settings/index contracts stabilize and can proceed alongside read-only structure work.

**Build:** beat/subdivision and pulse visualization, metronome audition, rhythm/pointing/grouping/grace profile assignment, tune embellishment variant choice, and future set features with UID-based references. Keep the existing Set pane usable; its migration to a dedicated set-workbench is deferred.

**Gate:** previews use the same effective-settings resolver as playback; structure/rhythm choices target stable musical IDs; set save/load round-trips identity/order/transitions/overrides and existing set playback passes.

#### Increment 5 — Performance and embellishment editors

**Includes:** Phase 6 and Phase 7 after their data contracts are approved; implementation can run as two tracks on shared editor primitives.

**Build:** browse/preview performance profiles; edit onset/duration and add/delete with undo, validation, save-as/versioning, and default assignment. Separately browse/edit/duplicate/preview embellishment definitions and variants with validated anchors, components, and precedence.

**Gate:** edits are reversible until commit, versioned after commit, retain tune/run provenance, cannot silently overwrite source records, and produce the same selected performance/embellishment behavior in preview and gameplay.

#### Increment 6 — Corpus-wide acceptance and release

Run the complete runtime tune corpus through browser filtering and selection; sample every meter/voice/pickup/repeat class through previews and structure views; validate import/re-ingest rollback; test set transitions; test performance and embellishment edit/version paths; exercise window lifecycle on room entry/exit and replay; run the existing single-tune/set/loop/scoring regression matrix. Record code-complete versus runtime-verified status separately and resolve all critical issues before release.

### Actionable Work Breakdown

Use these work packages to create implementation issues. Keep one issue per independently reviewable code/data change; split further if an issue spans more than one acceptance check. Dependencies refer to the TM milestones in `PROJECT_PLAN.md`. Read-only prototypes may proceed before write-contract decisions; persistent edits may not.

#### TM-0 — Runtime baseline

- **TM0.1 — Capture baseline corpus signatures.** Dependency: none. Record tune count and representative metadata/layer signatures from the runtime index for simple, pickup, repeat, multi-voice, and transition tunes. Done when the same corpus scan produces stable identities and counts.
- **TM0.2 — Run pending playback acceptance matrix.** Dependency: TM0.1. Validate single, set, transition, replay, pickup, score-image, loop, and room-entry behavior using existing runbooks. Done when results and deferred cases are logged with code-complete/runtime-verified status separated, or the project owner explicitly accepts named residual issues and assigns a revisit milestone.
- **TM0.3 — Verify score-render job lifecycle.** Dependency: TM0.1. Exercise the generated per-tune batch for one available tune and record success/failure/missing-image states. Done when the renderer output is loadable or the failure is visible without blocking tune loading/playback.

#### TM-1 — Data contracts

- **TM1.1 — Make raw ABC discovery deterministic.** Dependency: TM0.1. Correct the `raw.abc` versus `prepared.abc` manifest source contract. Done when ingestion, manifest rebuild, and stale-cache rebuild always hash and compile the intended raw source.
- **TM1.2 — Correct manifest index rhythm access.** Dependency: none. Canonical `rhythm_type` with compatibility fallback and category/score fields are implemented in the browser contract; GameMaker fixture/runtime validation remains pending.
- **TM1.3 — Add source/prepared/score mapping fixture.** Dependency: TM1.1. Assert written bar count, source-bar-to-expanded-measure mapping, score image sequence, and provenance across a repeat/pickup fixture. Done when repeat runs produce identical mapping results.
- **TM1.4 — Record provisional pickup/donor contract and fixtures.** Dependency: TM1.3. Preserve current classifications and create fixtures for opening pickup, internal short bar, complement, and no-complement cases without claiming final internal-pickup semantics. Finalize roles and score-image behavior after TM4.4 exposes the source/playback mapping in the tune-structure UI. Done when the UI can show current/ambiguous roles and the post-TM4.4 decision is captured with fixtures.

#### TM-2 — Window and UI foundation

- **TM2.1 — Define window descriptors and coordinator APIs.** Dependency: TM0.2. Specify IDs, layer, exclusive/coexisting group, modal status, activation, and lifecycle callbacks; implement idempotent show/hide/toggle and room-mode operations. Done when repeat open/close has no state drift.
- **TM2.2 — Route existing window lifecycle through coordinator.** Dependency: TM2.1. Migrate `scr_open_window`, close, popup cleanup, and room-transition visibility paths incrementally. Done when hidden layers cannot process input and old tune/settings/player/calibration workflows still work.
- **TM2.3 — Create workbench shell and navigation.** Dependency: TM2.1. Initial workbench shell and detail tabs are code-complete as an extension of the existing tune-picker layer; manual lifecycle/focus/resolution validation remains pending. This does not create a separate new window or migrate the Sets pane.
- **TM2.4 — Define shared visual tokens and state frames.** Dependency: none, may run alongside TM2.1. Map existing nine-slice, cell, button, close, arrow, plus/minus, and checkbox assets to semantic states; add only missing command icons. Done when the asset/state map covers normal, hover, selected, disabled, focused, error, and destructive confirmation.
- **TM2.5 — Add reusable input/list/canvas controls.** Dependency: TM2.3. Extract virtualized list/detail, text input, tabs, scroll/zoom, and confirmation patterns from picker/canvas implementations. Done when test views share hit-testing, focus, scroll bounds, and selected-state behavior without gameplay-specific ownership.
- **TM2.6 — Add UI lifecycle regression checklist.** Dependency: TM2.1–TM2.5. Cover resolution changes, room transitions, modal blocking, callbacks, keyboard focus, and hidden input. Done when the manual checklist passes in GameMaker.

#### TM-3 — Tune browser and preview

- **TM3.1 — Build browser view model.** Dependency: TM1.2, TM2.5. Initial title search, rhythm/category/meter filters, and title A–Z/Z–A sorting are code-complete; GameMaker corpus/resort validation remains pending. Additional sort keys and tag editing are deferred.
- **TM3.2 — Build tune detail and settings summary.** Dependency: TM3.1. Initial descriptive metadata, explicit part selection, and per-player BPM/swing/grace preferences by UID (including legacy-key migration) are code-complete; runtime persistence validation remains pending. Broader tags/history/diagnostics and profile/performance settings are deferred.
- **TM3.3 — Add independent score preview.** Dependency: TM2.5, TM0.3. Selected-part per-bar score images use musical-line geometry with visible mismatch and missing/error states without entering Room_play; broader runtime image lifecycle and rendering validation remains pending. Full engraving, page navigation, zoom, and source/playback identity mapping are deferred.
- **TM3.4 — Add independent audio preview transport.** Dependency: TM2.3. All-voices Play/Stop and shared MIDI readiness passed owner testing. Broader transport controls remain deferred.
- **TM3.5 — Add Play handoff regression.** Dependency: TM3.1–TM3.3. Preserve selected tune/part and preferences into the existing Play flow. Runtime validation remains pending; audio preview is not a prerequisite for this regression.

#### TM-4 — Tune authoring and structure/rhythm

- **TM4.1 — Implement import staging and review.** Dependency: TM1.1, TM2.5. Ingestion, manual Score rendering, session-only replacement, Candidate Score review, candidate Play/Stop, shared MIDI readiness and Accept/Cancel passed owner runtime validation, including both library collision checks. Candidate Rhythm validation remains pending.
- **TM4.2 — Implement transactional ingest/re-ingest.** Dependency: TM4.1. New-tune acceptance publishes verified files with the manifest last and passed owner runtime validation. Existing-tune re-ingestion remains deferred.
- **TM4.3 — Add raw/prepared ABC views.** Dependency: TM4.1 for later authoring extensions. Read-only Raw/Prepared ABC inspection supports accepted tunes and the latest candidate; runtime/source-path validation remains pending. Editing remains deferred.
- **TM4.4 — Build structure/source mapping view.** Dependency: TM1.3, TM3.3. Basic read-only compiled-bar/role inspection is code-complete. Written-bar-to-playback/image mapping and final pickup/complement/donor semantics remain deferred; do not silently encode an unapproved interpretation.
- **TM4.5 — Build beat and pulse inspector.** Dependency: TM1.4, TM2.5. Read-only runtime-resolved rhythm profiles, normalized pulse weights, grouping, and player preferences are code-complete; runtime validation remains pending. Beat visualization and metronome audition remain future work.
- **TM4.6 — Add rhythm profile assignment.** Dependency: TM4.5 and Gate B. Select/assign pointing, pulse, grouping, and grace defaults through validated APIs; do not write compiled cache. Done when changing profile preserves source and produces expected per-run events.
- **TM4.7 — Add tune embellishment variant selection.** Dependency: TM4.1, TM4.6, TM7 schema decision. Show attached patterns and select a valid variant set. Done when unknown variants are diagnosed before playback and selected variants match preview/runtime.

#### TM-5 — Set builder

- **TM5.1 — Version set model and UID references.** Dependency: TM1.1, TM3.1, Gate B. Add stable tune UID references with a controlled compatibility path for existing filename-based sets. Done when load handles legacy entries and reports unresolved identities without aliasing.
- **TM5.2 — Implement set CRUD and ordering.** Dependency: TM5.1, TM2.5. Create, duplicate, rename, delete, add, remove, and reorder entries. Done when save/load round-trips the exact tune order and destructive actions are confirmed.
- **TM5.3 — Add transition and per-entry settings.** Dependency: TM5.1, TM3.2, Gate B. Expose supported transition, tune/profile/part, BPM, swing, grace, pulse/pointing choices. Done when set preview and playback use the same effective-setting resolver.
- **TM5.4 — Add set validation and preview.** Dependency: TM5.2–TM5.3. Validate missing tunes, transitions, profiles, and boundary contracts before save/play. Done when invalid sets are actionable and valid direct/transition sets pass runtime checks.

#### TM-6 — Performance editor

- **TM6.1 — Specify versioned performance schema.** Dependency: TM1.1, Gate D. Separate original captured takes from curated targets and bind each to tune UID/version/run context. Done when source edits and tune revisions have defined compatibility behavior.
- **TM6.2 — Add performance browser/default selection.** Dependency: TM6.1, TM2.5. List saved takes/profiles with metadata and select the tune default. Done when selection persists and loads with matching provenance.
- **TM6.3 — Add read-only performance preview.** Dependency: TM6.2, TM3.3–TM3.4. Preview audio, notebeam, and event data without modifying the take. Done when all three views identify the same selected performance and timebase.
- **TM6.4 — Add reversible event editing.** Dependency: TM6.3. Support selection, onset/duration edits, add/delete, undo/redo, validation, save-as/version. Done when invalid edits are rejected and the original capture is preserved.

#### TM-7 — Embellishment manager

- **TM7.1 — Specify catalog taxonomy and precedence.** Dependency: TM4.6, Gate E. Define categories, variant/default IDs, voice, anchor, timing mode, and precedence across library/tune/event/run. Done when examples resolve unambiguously.
- **TM7.2 — Add catalog browser and contextual preview.** Dependency: TM2.5, TM7.1. Browse/filter records and audition against a host-note context. Done when voice, target, anchor, and variant are visible and match runtime lookup.
- **TM7.3 — Add validated edit/duplicate/default operations.** Dependency: TM7.2. Edit metadata/components, duplicate as variant, assign defaults, publish versioned library changes with backup. Done when invalid definitions fail before publication and the source variant remains unchanged.

#### TM-8 — Integrated acceptance

- **TM8.1 — Run corpus-level browser/import/preview matrix.** Dependency: TM3–TM4. Done when representative meters, voices, pickups, repeats, missing score images, and malformed ABC states are covered.
- **TM8.2 — Run set/performance/embellishment matrix.** Dependency: TM5–TM7. Done when schema round-trips, edit rollback/versioning, transition playback, and default selection pass.
- **TM8.3 — Run UI lifecycle and playback regression matrix.** Dependency: TM2–TM7. Done when room transitions, modal/focus behavior, preview-to-play, replay, loop, score, and scoring remain correct; publish unresolved risks and release decision.

### Starter Implementation Plans

These plans refine the first implementation-ready slices. They use the TM task IDs above and are the source for the task/status rows in `PROJECT_PLAN.md`.

#### TM-0 Validation Checklist

Run against `%LOCALAPPDATA%/Silly_Wizard/tunes/` and the current GameMaker build. Do not infer runtime pass/fail from repository artifact presence. Capture the build/content root, tune UID, selected part, settings, and outcome for every scenario.

1. **Content and identity:** choose one ordinary tune and Dalnahasaig; confirm `tune.meta.json` resolves a stable tune UID, raw ABC source, compiled cache, and per-layer artifact names. Confirm `prepared.abc` is treated as derived/render input, not accidentally substituted for raw source.
2. **Index and picker:** regenerate/reload the library; compare tune count and UIDs with manifest folders; verify rhythm, meter, tags, voice/part, pickup, and compile status on representative entries. Filter by known rhythm and `unknown`; verify selected tune/part survives scrolling and sorting.
3. **Cache rebuild:** on a disposable fixture, load with a valid cache, stale ABC hash, and absent cache. Confirm valid cache is reused, stale/missing workspace cache rebuilds from manifest source, provenance changes as expected, and built-in read-only content is not rewritten.
4. **Compile layers:** run deterministic fixtures for straight meter, opening pickup/complement, internal short bar, repeat/endings, broken rhythm, multiple voices, and unsupported syntax. Compare structure/bar mapping, beat UIDs/count, event UIDs/attachments, diagnostics, and output signatures over two compiles.
5. **Score export:** for one tune with images and one without, inspect generated batch/settings/group metadata; run the supported external render step; verify the manifest/PNGs load or the failure state is explicit. Confirm tune load/playback remains usable when images are absent.
6. **Single-tune runtime:** test short and long tunes, selected melody/harmony parts where available, score on/off, count-in/metronome, immediate replay, start/stop, and post-play review. No crash, stuck note, stale event, or incorrect selected-tune context.
7. **Set/transition runtime:** test direct and transition sets, differing BPM/meter, and missing referenced tune. Confirm segment identity/settings, audio, score, notebeam, and boundaries remain aligned; invalid references fail visibly before playback.
8. **Pickup/loop runtime:** test initial pickup, internal partial/pickup, loops starting at the first and a later measure, jump/spacer modes, and repeated passes. Record score-row/tune-structure/now-marker/audio parity. The currently accepted loop-mode and internal-pickup score-image imperfections are deferred to the post-TM4.4 structure-window review and are not a TM-0 blocker.
9. **Room entry/re-entry:** enter play room without starting; timeline remains stationary. Start, stop/return, replay, and re-enter; no prior timestamp or active overlay leaks into the new run.
10. **Evidence and disposition:** mark each case `pass`, `pass with accepted caveat`, `fail`, or `deferred`; attach tune UID/settings and relevant logs/artifact paths. Unaccepted critical failures block TM-2 integration; owner-accepted caveats must name their follow-up milestone and remain visible in the tracker.

**TM-0 execution update (2026-10-04):**

- **TM0.1 — PASS (runtime data audit):** two consecutive scans of `%LOCALAPPDATA%/Silly_Wizard/tunes/` each found 56 tune folders/manifests, 56 compiled caches, 56 library-index rows, and 29 compiled tunes with `pickup_head`; no tune was missing raw ABC, compiled cache, structure, beatgrid, or events. The canonical signature over sorted UID/title/meter/rhythm/source/cache/measure/voice/pickup fields matched both times: `014FD0BF274C85473AC021F06D412A6FFBC58DA1D832093FAC3A615ECFC736BF`. This is a filesystem/index baseline, not a playback test. All 56 manifests name `prepared.abc`, and all 56 folders contain both raw and prepared ABC, so the TM1.1 load-time repair is applicable across the current corpus.
- **TM0.2 — PASS WITH ACCEPTED CAVEAT (project-owner assessment, not independently rerun):** the project owner considers the runtime stable enough to proceed. Loop mode and internal-pickup score-image behavior remain imperfect and are accepted as non-blocking for TM-0; revisit the tune-structure window and internal-pickup mapping after TM4.4 is in place. The coding agent did not run GameMaker playback, so this is not an independent runtime verification. Other TM-0 checklist cases remain subject to the existing manual validation process.
- **TM0.3 — PASS (external render batch):** ran Dalnahasaig's existing `score/render_score_images.bat` (no GameMaker launched). It completed and wrote a score manifest with 16 images/metadata entries plus 16 PNGs. The current runtime corpus contains 12 `score_images.json` files and 369 score PNGs; manifest-file count may exceed tune count because bundles are per voice. This verifies one successful render path only, not all tune bundles or render-failure handling.

**TM-0 next step:** TM0.2 is owner-accepted with the loop/internal-pickup caveat below; it does not block the initial UI foundation/browser work. TM1.1/TM1.2 and the TM2 coordinator foundation are now implemented in code; their runtime harness/lifecycle validation remains pending.

**TM-1/TM-2 implementation update (2026-10-04):**

- **TM1.1 — code implemented, runtime fixture unverified:** `tune_manifest_select_abc_source` now deterministically prefers `raw.abc`, excludes `prepared.abc` and `*.prepared.abc`, and sorts other ABC candidates. `tune_manifest_detect_artifacts` uses it. The manifest-backed loader repairs legacy manifests that point to prepared ABC when any raw candidate exists, validates cache provenance against that source, rebuilds stale writable caches, persists the repaired source path for writable tunes, and leaves built-in manifests read-only. A failed manifest repair write is a warning, not a playback blocker. A follow-up runtime data scan confirms all 56 current prepared-source manifests have a sibling `raw.abc`, so all are repairable by the new load path.
- **TM1.2 — code implemented, fixture unverified:** picker rhythm resolution now reads canonical `rhythm_type` first and falls back to legacy `rhythm`.
- The existing developer-key **P** fixture harness now has focused raw/prepared-source and rhythm-key assertions in addition to its compile/run fixtures. It has not been executed in GameMaker in this session.
- **TM2.1/TM2.2 — coordinator foundation and main migration implemented, runtime unverified:** the persistent UI controller initializes descriptors for existing RoomUI layers; coordinator APIs handle idempotent set/toggle, explicit visibility, exclusive groups, group/all hiding, room modes, activation/visibility synchronization, calibration lifecycle, modal-stack/input eligibility, and close-top-modal. `scr_open_window`, `scr_hide_window`, room-mode transitions, judge/loop popup actions, post-tune close, and picker/field/button input paths now delegate to it. Legacy fallback visibility writes remain only for unregistered layers and the non-window button-label visibility action.
- **Still pending:** GameMaker lifecycle/focus/modal tests; a workbench layer/modal descriptor and modal Escape/focus-return wiring (TM2.3/TM2.6); broader direct input-path audit; TM1.3 mapping fixture; TM1.4 final internal-pickup semantics, intentionally deferred until TM4.4.

**Next implementation tasks:** (1) run developer-key **P** and verify TM1.1/TM1.2 assertions; (2) add and run TM1.3 source/prepared/score mapping fixtures; (3) add the TM2.1/TM2.2 in-engine lifecycle matrix for existing windows and room transitions; (4) continue TM2.3 workbench shell and TM2.4 asset-state inventory. Internal-pickup behavior remains assigned to the TM4.4 structure-window review.

#### TM-3 Kickoff — Browser view model

TM-1 and TM-2 are now verified at the code level; active work advances to TM-3. The existing tune picker and library model already provide the domain substrate for the browser: stable tune UID selection, filter/sort state, per-entry rhythm/meter metadata, and selected-part/channel handling. The first TM-3 task is to formalize that as a browser-focused view model and make it independent from gameplay selection state, while leaving edit actions read-only until the browser shell is in place.

- **TM3.1 — in progress:** reuse the picker/filter/sort implementation already in `scr_tune_library.gml`; separate browser state (`view_filtered_indices`, filter, sort, selection UID/part) from gameplay state (`global.tune_selection`, active runtime tune, selected part/channel), and preserve selection stability across reloads and resort events.
- **TM3.2 — next dependency:** flatten the selected tune’s metadata and settings summary into a reusable detail payload so the settings summary and preview panes can consume the same object without mutating source data.
- **TM3.3/TM3.4/TM3.5:** remain gated on the browser view-model and shell work, with preview and Play handoff regression landing after the detail/preview surfaces are available.

#### TM-2 Window Coordinator Migration Plan

**Target policy:** `obj_ui_controller` owns one window-state model; the workbench is one registered top-level view with internal navigation. Keep menu dialogs exclusive, allow declared gameplay overlays to coexist, and use modal overlays only for blocking decisions. Visibility and instance activation always move together.

1. **Inventory and characterization (TM2.1):** enumerate every `scr_open_window`, `scr_hide_window`, direct `layer_set_visible`, `instance_activate_layer`, and room-transition path. Record current policy for main/settings/tune/calibration/player/judge/loop-overview/gameplay layers and callbacks (MIDI refresh, calibration session, tune population).
2. **Descriptor/API (TM2.1):** define stable window ID, layer name, group (`menu_exclusive`, `gameplay_overlay`, `modal`), default visibility, activation policy, and optional `on_open`/`on_close`. Implement `show(id)`, `hide(id)`, `toggle(id)`, `hide_group(group)`, `close_top_modal()`, and `apply_room_mode(mode)` as idempotent operations. Track modal order/focus return; reject unknown IDs/layers safely.
3. **Coordinator tests before migration:** verify repeated show/hide/toggle; unknown layer; callback exactly once per state transition; hidden input disabled; modal blocks underlying clicks; coexisting overlays stay visible; exclusive group leaves exactly one member open; room-mode application is repeatable.
4. **Migrate existing menu windows:** adapt `scr_open_window` to delegate to the coordinator while preserving its tune/settings/calibration open callbacks. Fix explicit visibility semantics; migrate title close and `scr_hide_window` so activation/deactivation is consistent. Regression-test current tune picker, settings MIDI refresh, and calibration start/close/commit.
5. **Migrate gameplay overlays:** route judge settings, player popup, and loop-score overview open/close/reset paths through descriptors. Preserve intended coexistence; ensure player selection and judge save close the correct window without closing unrelated overlays.
6. **Migrate room transitions:** replace hard-coded destination visibility lists in `obj_game_controller` Step with `apply_room_mode`. Define menu/play/review state including current-note, gameplay, modal, and optional overlay policy. Keep deferred destination-room application semantics.
7. **Add workbench shell:** register one `tune_management` workbench descriptor and modal descriptor; use internal view IDs for Browser, ABC, Structure/Rhythm, Performance, and Embellishments, not one global layer per view. Preserve current picker route during staged rollout.
8. **Acceptance/migration cleanup:** search for direct visibility writes and either migrate them or document why they are low-level exceptions. Run TM0 room-entry and all TM2.6 lifecycle cases before removing compatibility wrappers.

**TM-2 done when:** no ordinary UI code changes window visibility directly; legacy windows retain their behavior; modal/focus/activation rules are deterministic; the workbench can open, navigate, close, and resume the prior context through one owner.

#### TM-3 Tune Browser Layout Plan

**Layout contract:** use one workbench shell. On desktop, present a compact header/toolbar above a two-pane browser: tune results on the left, selected-tune detail/preview on the right. Put detail subviews (Overview, Score, Audio, Settings) inside the detail pane rather than adding overlapping windows. At narrow sizes, collapse the detail pane into a navigable detail view with a persistent Back-to-results action. Final minimum dimensions are set at TM2.4; do not hard-code a resolution assumption into data logic.

1. **Header/toolbar:** search text entry; rhythm/category/tag filters; sort menu; refresh/rebuild action with progress/error state; result count. Keep filter and sort state explicit in the browser view model, not baked into the tune library index.
2. **Results list:** virtualized rows keyed by `tune_uid`; title first, then compact rhythm/meter/parts/voice and optional history/status columns. Provide selected, hover, keyboard-focus, disabled/unavailable, and compile-warning states. Preserve selection by UID across filters/sort/reload; report “no matches” and “library unavailable” separately.
3. **Detail header:** title, composer, rhythm, meter, parts/voices, pickup indicator, tags, compile diagnostics, and source/score availability. Do not imply score images exist merely because the score-render batch exists.
4. **Overview/score view:** default summary plus traditional score pages when the runtime score manifest/PNGs are available; show generating/missing/failed states and a user action to refresh/retry through the supported render workflow. Provide page navigation and fit/zoom without changing playback zoom state.
5. **Audio view:** independent preview transport and progress; preview stop/reset on selection change, tab change, close, and room transition. Keep preview session state separate from `start_play` and live MIDI scheduler globals.
6. **Settings view:** show effective BPM, swing/pointing, grace, pulse/grouping, voice/part, and performance with each value’s source (default/player/tune/set). Edits are staged until Apply; preview them through the same settings resolver, and do not mutate manifest fields from a browse-only action.
7. **Input and data behavior:** keyboard up/down changes selected UID, Enter opens/plays according to explicit command, Escape returns from detail/closes modal, search has focus ownership, mouse-wheel scroll applies only to the hovered list/canvas, and list virtualization avoids loading every tune payload.
8. **Acceptance:** verify narrow/wide layout, empty/error/loading states, keyboard/mouse navigation, index refresh, large-corpus responsiveness, selection stability, missing score/audio, preview stop behavior, settings resolver parity, and Play handoff parity.

**TM-3 done when:** users can locate a tune by text/metadata, inspect its context, preview available notation/audio, understand current effective settings, and deliberately enter gameplay without the browser mutating source data.

#### TM-4 Authoring View Plan

**Navigation and state:** authoring is a selected-tune workspace with a shared identity/provenance header and internal views `Import`, `ABC`, `Structure`, `Beat/Rhythm`, and `Embellishments`. Keep current selected source and dirty/diagnostic state when changing views. Initial delivery treats raw ABC as read-only; editing is enabled only after round-trip syntax requirements and save/version behavior are approved.

1. **Import view (TM4.1–TM4.2):** accept paste or file selection into staging; display parsed title/UID proposal, duplicate/replace decision, headers/voice list, dependency diagnostics, and artifact plan. Provide Validate, Accept, Cancel, and Revert. Accept calls the existing authoring API, not ad hoc file writes; preserve the prior manifest/source until validation succeeds, then publish atomically. Show compiled-layer status separately from external score-render status.
2. **ABC view (TM4.3):** provide Raw and Prepared subviews, source path/provenance, line navigation, and parser/preparation warnings. When editing is approved, raw source is the only editable authority; prepared ABC remains regenerated/derived and read-only. Save creates a staged revision, compiles it, shows a source/structure diff, then commits or rolls back.
3. **Structure view (TM4.4):** render a line-based measure/bar map grouped by part and source line, with repeat/ending annotations and semantic roles (full, pickup, complement, donor, unresolved partial). Show distinct physical bar, canonical measure UID, and repeat-expanded playback position. Selecting a bar highlights matching score image and compiled events; selecting an event maps back to ABC when source mapping is known. Ambiguous mapping is labeled, never guessed silently.
4. **Beat/Rhythm view (TM4.5–TM4.6):** choose a measure; show beats, subdivisions, note events/rest spans where supported, current pulse weights/warp, pointing-pair rules, and available metronome patterns. Separate static compiled beat positions from run-time timing projection. Profile edits preview with the runtime resolver and metronome audition, then save authored profile references through the manifest/config API.
5. **Embellishments view (TM4.7):** summarize attachments by pattern/voice/host/variant and unresolved definitions; allow tune-level variant-set selection only. Full catalog mutation remains TM-7. Selecting an attachment links to its event UID and source token when available.
6. **Diagnostics and recovery:** all views share severity, code, message, source location, and affected UID. Block commit on errors; allow warnings with explicit acknowledgement; offer retry for derived compile/render work; preserve the last valid source and compiled cache on failure.
7. **Acceptance:** test import cancel/reject/replace, invalid ABC, unknown embellishment, unsupported syntax, repeat/ending mapping, pickup/complement/internal partial, profile preview, failed score render, re-ingest rollback, and stable links among source bars, score images, measures, beats, and events.

**TM-4 done when:** a user can safely ingest and inspect a tune, understand source/prepared/compiled/rendered representations, navigate between ABC and musical structure, preview beat/rhythm settings, and assign a tune embellishment variant without corrupting source or compiled identity.

### Decision Gates and Parallel Work

- **Gate A, before persistent editing:** agree tune identity/versioning, raw-versus-prepared source authority, and atomic replacement/rollback. Browser/preview can proceed read-only before this gate.
- **Gate B, before settings persistence:** define player → tune → set override order and profile IDs. The browser can display inherited/default settings without allowing edits until agreed.
- **Gate C, before score/structure authoring:** define physical source bar, repeat-expanded playback measure, score-image sequence, and pickup/complement mapping. Score preview itself can proceed with current generated artifacts while this contract is finalized.
- **Gate D, before performance editing:** define captured take versus curated target, tune-version relationship, and which fields can be edited. Read-only performance browsing/preview may proceed first.
- **Gate E, before embellishment writes:** define taxonomy, variant identity, default precedence, anchor/timing semantics, and backup/version policy. Read-only catalog browsing and audition may precede it.

Once Increment 1 is stable, asset and UI primitive work can proceed in parallel with Phase 1 fixtures. After Increment 2, set-schema design can run alongside ABC/structure-view implementation, but persistent settings must share one resolver and one stable tune UID contract. Performance and embellishment editor implementation can proceed in parallel only after their schemas and shared save/undo/version primitives are agreed.

### Cross-Phase Validation and Release Gate

For each phase, record: schema/code changes, migrated or regenerated assets, automated fixture results, manual GameMaker scenarios, and unresolved risks. Add focused regression coverage for any change to source identity, UID mapping, window lifecycle, canvas hit-testing, or effective settings.

The workbench is ready for release when the full tune corpus can be searched and previewed; tune import and authored metadata changes are recoverable; score/structure/beat views agree with compiled identity; sets preserve tune references and effective settings; performance and embellishment edits have validation/version history; window focus/modality survives room transitions; and the existing playback/scoring/loop regression matrix remains green. Runtime QA and asset generation remain explicit gates, not assumptions inferred from repository state.

## Suggested GitHub Project Issues

1. Add manifest-backed tune fixtures and pipeline artifact acceptance tests.
2. Fix picker rhythm metadata/filter key and add index-row regression test.
3. Reconcile `prepared.abc` naming with manifest source detection; test raw source selection.
4. Decide and encode initial/internal pickup, complement, and donor semantics.
5. Complete manual timeline-entry and loop/score/pickup runtime validation matrix.
6. Specify tune metadata/tags/categories and versioned manifest edit contract.
7. Design reusable management window, navigation, list/detail, and canvas primitives.
8. Build tune browser search/filter/sort and detail preview.
9. Add independent audio and traditional score preview.
10. Add ABC import, viewer/editor decision, ingestion diagnostics, and re-ingest flow.
11. Add structure and beat/pulse inspection and audition tools.
12. Extend set schema/UI with profile, transition, and per-entry settings.
13. Define L5 saved-performance schema and editor workflow.
14. Define embellishment taxonomy/schema and library editor.

#### Workbench visual-review follow-up — code-complete, runtime-unverified

The requested layout/input pass is implemented in source, but has not been compiled or run in GameMaker. No runtime behaviors are claimed as verified.

- Tune Workbench input is gated through the existing window coordinator by marking its layer modal and assigning the picker its registered layer identity. No parallel input manager was added.
- Overview and Rhythm use compact aligned rows. Overview BPM, Swing, and Gracenote values are read-only to avoid duplicate editable settings; the existing lower controls remain unchanged.
- Structure and Score share written-ABC line grouping and a reserved leading-pickup column. Structure retains duration-proportional cells; Score joins actual image widths at a common scale, without independent cell fitting, padding, or card fills. Score assets preserve manifest indices, keep missing images in place as diagnostic slots, preserve image aspect ratios, and never use playback mappings to substitute written identity. Pickup/complement outlines remain visible. This Score sizing correction awaits runtime validation.
- Structure/Score, Rhythm, and ABC detail content is clipped to its viewport and vertically scrollable. ABC wrapping is display-only and preserves each encoded line’s characters and source line breaks. Browser and retained Sets slot lists also have visible overflow scrollbars. Wheel, arrows/track, keyboard, and controller paths are wired to the relevant shared offsets.
- Detail clipping uses GameMaker’s `gpu_set_scissor`/`gpu_get_scissor` API. GUI coordinates are scaled to the game-window back buffer, and the prior scissor region is restored after each viewport; the earlier call to nonexistent `gpu_set_scissor_test` caused a Draw error and has been removed.
- Text sizing uses the available width and wraps or visibly fits longer values; unrelated pre-existing UI overflow is untouched.

**Rhythm fields shown:** player-facing information is Tune rhythm, normalized Pulse weights, Grouping, Default BPM, Player Swing, and Player grace. These are currently informational rows, not new controls. Resolved pointing ID/mode and resolved pulse-profile ID are explicitly grouped as implementation/resolver diagnostics. Swing and Gracenote ownership between Overview, the lower controls, and Rhythm remains an owner decision; the permanent role of the lower panel also remains undecided.

**Mapping/data boundary:** Aros Park written-image mapping has passed initial runtime testing. Score sizing does not repair or reinterpret tune data: Structure remains unchanged, and distinct written spans remain separate even when they share a measure UID. Source-to-written-line association is inferred from prepared-ABC line breaks and bar tokens; ambiguous or mismatched counts remain diagnostic and need fixture/runtime confirmation, not semantic correction in this pass.

**Focused manual GameMaker validation checklist:**

1. Open Tune Workbench over a screen with clickable controls beneath it. Click both occupied and empty Workbench areas; confirm no lower-layer control activates, while Workbench controls still do.
2. At the project’s supported GUI scale/resolution, verify detail clipping stays inside Panel 2 and does not overlap tabs, the lower control panel, adjacent panes, or window chrome.
3. Use a long title, composer, metadata value, and multi-line Raw/Prepared ABC. Confirm text wraps/fits without losing ABC characters, actual ABC line breaks remain apparent, and all content can be reached.
4. On overflowing browser, Structure, Score, Rhythm, ABC, and Sets lists, verify proportional scrollbar state, up/down controls, track paging, wheel scrolling, keyboard scrolling, and controller navigation all update the same position. Verify scrollbars are absent when content fits.
5. Compare Aros Park Structure and Score. Confirm the first line contains the pickup slot plus four full measures, the score images preserve aspect ratio, and the known internal-pickup displacement remains visible rather than being hidden by a fallback.
6. Confirm Overview has no duplicate editable BPM/Swing/Gracenote controls and that existing lower settings behavior and the retained Sets CRUD remain intact.

## Report Boundary

This report combines source/documentation analysis with inspection of locally available runtime data; it is not a fresh GameMaker runtime test. The project instructions prohibit searching for or executing GameMaker/Igor/runtime binaries. Runtime findings should be updated after the owner runs the documented manual gates, including score-image batch output and representative pickup/loop cases.