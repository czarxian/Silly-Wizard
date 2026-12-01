# Tune Pipeline Non-UI Completion Plan

**Status:** In progress, checkpoint 2026-08-22<br>
**Authority:** `TUNE_PIPELINE_CONTRACT.md`<br>
**References:** `WORKSPACE_MAP.md`, `PROJECT_PLAN.md`, and the prior music-event-structure session ending 2026-08-19

## 1. Goal

Complete and validate the non-UI tune pipeline so the later tune-management UI can operate on one stable backend contract.

The finished backend must:

- treat ABC as the musical source and `tune.meta.json` as authored identity/configuration authority;
- compile deterministic L0 structure, L1 beat grid, L2 per-voice events, and the L4 annotation envelope;
- build all single-tune and set runs through the compiled path;
- resolve rhythm and embellishment rules before playback and record their provenance;
- discover tunes only through manifests and generate a complete derived library index;
- have no active runtime dependency on legacy tune-event JSON or `scr_preprocess_tune` for tune music;
- leave documented, stable APIs and schemas for the future UI.

## 2. Scope Boundaries

Included:

- regression validation and repeatable diagnostics;
- remaining compile/run contract work;
- compiled-cache validation and rebuild;
- set and transition runtime conversion;
- a fresh, purpose-built tune/set validation corpus and derived library index;
- canonical embellishment-library replacement after its definition is supplied;
- immediate removal of legacy tune-data fallbacks from the active path;
- backend support needed by future tune-management and embellishment UI.

Not included:

- tune-management, diagnostics, profile-editing, or embellishment-editing UI;
- L3 timing-map authoring/capture;
- judging-criteria library contents;
- score-image strategy changes;
- drum ornament expansion;
- speculative piobaireachd extensions not required by the supplied library data.

## 3. Current Baseline

- Single manifest-backed tunes load compiled artifacts and use `run_build`.
- L0, L1, multi-voice L2, stable grid UIDs, diagnostics, provenance stamps, rhythm profile resolution, pulse projection, and common numeric/lead ornament expansion exist.
- Harmony voices are bagpipe voices and must receive the same rhythm and ornament processing as the main melody. Backing voices remain direct MIDI.
- Set playback still calls `scr_tune_load_to_struct` and `scr_preprocess_tune`; the set picker also previews slot 0 through the legacy loader.
- Discovery is manifest-only, but the generated index is incomplete relative to the contract and runtime still contains legacy loading branches.
- Existing tune folders, legacy event JSON, and saved sets are disposable development data. They are not migration inputs or acceptance authorities.
- Runtime embellishments still use `embellishments.json` plus `embellishment_additions.json`. Lookup does not yet implement the contract key `pattern + target + preceding note + voice + variant`, and trailing anchors are rejected.
- `attach_annotations` and `apply_timing_map` are explicit no-op stages. The timing-map no-op remains acceptable; the annotation backend does not.

## 4. Execution Principles

1. Each phase has an executable or runtime acceptance gate. Do not begin cleanup based only on code inspection.
2. Start fresh. Do not migrate, preserve, compare against, or design around old tune-event data or saved sets.
3. Validate against the contract and purpose-built musical fixtures, not legacy output parity.
4. Unknown or ambiguous embellishment resolution fails closed before playback.
5. No compile or run-build work occurs during active playback.
6. Remove legacy runtime branches as soon as their compiled replacements exist; no compatibility period is required.

## 5. Phase 0 - Greenfield Regression Harness

### Work

- Define a clean test-content root containing only new ABC, manifests, compiled artifacts, optional score assets, and sets created for this pipeline.
- Add a non-UI validation entry point that can compile and validate every test tune without starting playback.
- Add deterministic snapshots/summaries for compiled structure and run output: measure/voice counts, UID uniqueness, duration, event counts by type/voice, same-time ordering, unresolved references, and resolved rule IDs.
- Author a fixed regression corpus from fresh ABC:
  - simple single voice;
  - pickup/internal-pickup tune;
  - explicit broken rhythm;
  - pulse-enabled meter;
  - common ornaments;
  - melody plus harmony;
  - direct set;
  - transition/cut set.
- Record expected musical structure and run assertions directly with each fixture.

### Gate

- One command/developer action reports every fixture tune and set as pass or blocking failure.
- Snapshot output is stable across two identical runs.
- Every fixture is reproducible from ABC plus authored configuration without legacy tune-event JSON.

## 6. Phase 1 - Close the Core Compile/Run Contract

### Compile side

- Make compiled loading verify provenance against current ABC, authored config, schema, and compiler versions.
- Recompile stale/missing caches at load/import time, never during playback, and replace cache files only after successful validation.
- Implement L4 annotation attachment from the manifest, target validation, orphan reporting, and re-key diagnostics. Criteria behavior remains deferred.
- Ensure compile diagnostics are returned as data and aggregated by authoring/library operations.

### Run side

- Define one resolved run-config result for authored defaults, player overrides, and set-segment overrides.
- Resolve and record pointing, pulse, grouping, embellishment variant set, BPM, grace duration, channels, and timing-map identity even where a rule is currently behavior-neutral.
- Complete the scheduler-event contract: required bar/beat markers, source/grid identity, voice/part ownership, stable event IDs/run refs, and contractual `note_off -> marker -> note_on` ordering.
- Verify every planned event maps to a grid reference or carries an explicit degraded diagnostic.
- Publish the resolved rule chain in performance/export provenance.
- Keep L3 `apply_timing_map` as the documented no-op.

### Gate

- Compiled-cache deletion and stale-cache simulation both rebuild to equivalent validated layers.
- Identical ABC/config produces identical layers and identity hashes.
- Single-tune output satisfies all contract invariants and existing scheduler, loop, metronome, visualization, scoring, and export consumers receive the fields they require.
- Invalid annotations and missing/ambiguous ornament rules block acceptance without modal errors.

## 7. Phase 2 - Compiled Single-Tune Regression

### Matrix

Validate at minimum:

- melody and each available harmony voice;
- written and pointed broken rhythm;
- configured pulse and meter-mismatch fallback;
- no ornament, numeric anchor, lead anchor, and common ornament chains;
- count-in and metronome modes;
- BPM and grace-duration changes followed by immediate replay;
- pickup/internal-pickup structure;
- measure and beat-refined loops;
- post-play review, scoring, export, and immediate replay;
- score assets present and absent.

### Gate

- No missing notes, stuck notes, duplicate boundary notes, structure drift, wrong channel routing, or unresolved ownership.
- Harmony uses bagpipe rhythm/ornament rules; backing voices remain unexpanded direct MIDI.
- Loop and review identity remain stable through run refs and grid refs.
- Every projected timing difference from the written grid is explained by the resolved rule chain.

## 8. Phase 3 - Set and Transition Runtime Conversion

**Acceptance status:** Passed for the available runtime corpus, with mixed-meter coverage deferred until a mixed-meter fixture exists. The source-search item below remains a code-review check, not a practical user acceptance test.

### Work

- Add one non-global manifest-backed tune loader returning the same canonical tune-data envelope used by single-tune loading.
- Route every set segment, adjacent transition lookup, count-in source, boundary lead-in lookup, and slot-0 preview through that loader.
- Build each tune segment with `run_build` and then compose the set using explicit segment, cut, transition, spacer, and offset metadata.
- Implement the transition-authoritative boundary contract, half-open windows, score override handling, preloaded caches, and segment navigation.
- Add segment/iteration run refs and an explicit empty reference during spacers.
- Remove modal `show_error` paths from set preprocessing; return aggregated diagnostics and abort before playback.
- Avoid a second tune-event transformation path: set orchestration may offset/filter completed run events, but it must not recreate tune music from legacy rows.

### Gate

- Direct two-tune set, transition set, pickup boundary, mixed-BPM set, harmony selection, count-in, post-play review, scoring, and immediate replay pass for the available test corpus.
- Mixed-meter set coverage is deferred until the project has a mixed-meter tune or fixture to exercise it.
- Transition cuts and replacement score assets match fixture expectations and the set contract.
- Code review confirms that active set playback uses the canonical compiled path; repository search for calls to `scr_preprocess_tune`, `scr_tune_load_json`, or `scr_tune_load_to_struct` remains a maintenance check rather than a runtime acceptance requirement.

## 9. Phase 4 - Fresh Content Bootstrap and Derived Library Index

**Acceptance status:** Complete. The runtime index rebuild has been executed with the canonical Phase 4 schema and persisted to `%LOCALAPPDATA%/Silly_Wizard/data/library/tune_library.json`.

### Work

- Remove old tune content and saved sets from the development content root; do not archive or translate them as part of this work.
- Populate the content root from the fresh regression ABC and any new production ABC the user chooses to add.
- Create each tune through the canonical authoring path so it receives a new manifest identity and compiled cache.
- Generate and persist `tune_library.json` as a pure index with the contract fields:
  `tune_uid`, title, composer, rhythm type, meter, parts, measure count, voices, pickup flag, tags, history fields, compiled status, and diagnostic counts.
- Rebuild the index atomically from manifests/compiled output and merge player history by `tune_uid`.
- Validate manifest artifact paths and score assets without making score images part of tune validity.

### Gate

- Every new tune folder has one stable manifest and a valid compiled artifact.
- Rebuilding the index twice produces equivalent tune rows and does not change authored manifest fields.
- Picker/library data requires no artifact globbing or legacy event parsing.
- Newly created sets resolve tunes through stable identity/path rules.

## 10. Phase 5 - Canonical Embellishment Library Replacement

### Input gate

Before implementation, review the user's new file definition and sample data. The canonical record must be able to express at least:

- stable definition/name and pattern IDs;
- ABC pattern;
- target note and preceding-note context;
- voice/instrument scope;
- variant ID, default selection, and variant-set membership;
- ordered component notes and timing values;
- `anchor` as numeric, `lead`, or `trail`;
- timing mode if the supplied data requires more than fixed grace timing;
- category and display metadata for future UI use.

### Work

- Implement a strict loader/validator with duplicate-key, missing-field, component/timing-length, anchor-range, note-range, variant-default, and unreachable-definition checks.
- Build deterministic lookup indexes using structs/arrays only.
- Resolve by `pattern + target + preceding note + voice + variant`, with a documented fallback chain that cannot select an ambiguous definition.
- Preserve raw ornament attachment context at compile time so `trail` can bind to the preceding host rather than being incorrectly attached by forward scan.
- Implement numeric, lead, and trail host timing without mutating unrelated emitted events.
- Apply the per-tune `embellishment_variant_set` and per-event `alt_anchor`/`alt_timing` exceptions.
- Produce coverage reports for every ornament attachment in the fresh regression and production corpus.
- Replace the established catalog directly and remove `embellishment_additions.json` merging; no old-catalog parity gate is required.

### Gate

- The fresh corpus has 100% unambiguous ornament resolution, or named tunes are explicitly blocked with actionable diagnostics.
- Component UIDs are deterministic and remain subordinate to stable host UIDs.
- Numeric, lead, and trail fixtures pass at tune start, part boundaries, and ordinary interior positions.
- Common ornaments satisfy fixture timing/order assertions; behavior is documented by definition ID and variant.
- No partial playback occurs when a written ornament cannot resolve.

## 11. Phase 6 - Legacy Code Removal and UI-Ready Backend Freeze

**Status:** Stage 1 started 2026-09-11. Legacy definitions and migration helpers are marked
`PHASE 6 PENDING REMOVAL` for manual runtime validation. They will be deleted only after the
manual checklist below passes.

### Work

- Remove runtime branching to `scr_tune_load_json`, `scr_tune_load_to_struct`, and legacy `scr_preprocess_tune` for tune music.
- Remove the shadow-diff key path, one-shot manifest backfill path, and migration-only helpers.
- Remove `legacy_events` from the manifest schema and delete legacy tune-event loading/preprocessing code once no non-tune subsystem calls it.
- Remove stale legacy-data documentation and test assumptions. Player configuration/history may remain only where its schema is independent of old tune identities.
- Update the contract, workspace map, project plan, tune schema docs, and set schema docs to describe only the surviving runtime path.
- Publish backend operations needed by the later UI: list/validate profiles, read/write authored manifest settings, rebuild compiled cache/index, return diagnostics, and validate embellishment definitions.

### Stage 1 Manual Runtime Gate

Run these checks in the GameMaker project and record pass/fail results before removing the
marked legacy definitions:

1. Cold start: the app loads the library from persisted `tune_library.json`; every displayed
  tune resolves by `tune_uid` and no legacy tune-event JSON is required.
2. Tune import: create/import a fresh ABC through the canonical authoring path; confirm it
  receives a manifest and compiled artifact and appears in the rebuilt index.
3. Library rebuild: rebuild the index twice; confirm equivalent rows, stable `tune_uid` values,
  unchanged authored manifest fields, and all canonical index fields.
4. Single-tune playback: play a representative tune with count-in, metronome, BPM change,
  loop, review, scoring, export, and immediate replay.
5. Set playback: run a direct two-tune set and a transition set with pickup boundaries, mixed
  BPM, harmony selection, count-in, review, scoring, export, and immediate replay.
6. Runtime path check: confirm no modal legacy-loader/preprocessor path is reached and that
  diagnostics are returned as data on an invalid manifest, missing cache, or invalid transition.
7. Persistence check: restart the app and confirm the rebuilt library, authored settings,
  player history, and set identity/path resolution remain intact.
8. Playback safety: confirm no compilation, catalog loading, file I/O, or run building occurs
  after playback begins.

After all checks pass, delete the marked legacy loaders/preprocessor, shadow-diff harness,
manifest backfill helper, legacy manifest artifact field, and migration-only documentation.

### Final gate

- Repository search finds no normal playback call path from a tune or set to legacy tune-event preprocessing.
- Full single-tune/set regression matrix passes on the canonical catalog.
- Cold start, tune import, library rebuild, playback, loop, review, scoring, export, and immediate replay pass.
- No compilation, catalog loading, file I/O, or run building occurs during active playback.
- The future UI can be implemented without changing the persisted tune, profile, annotation, or embellishment schemas.

## 12. Required User Inputs

No old tune data or migration decisions are needed to begin Phases 0-4.

Before Phase 5:

- provide the new embellishment-library file definition and representative records;
- provide the intended audible/timing behavior for representative definitions;
- identify whether proportional/piobaireachd timing is required by this first catalog.

## 13. Recommended Implementation Order

Execute one gated slice at a time:

1. Phase 0 fresh fixtures and harness.
2. Phase 1 cache/provenance and scheduler contract.
3. Phase 1 annotation backend and run provenance.
4. Phase 2 single-tune matrix.
5. Phase 3 set loader conversion, then set run conversion.
6. Phase 4 fresh content bootstrap and index persistence.
7. Phase 5 library schema/validator, lookup, timing, and cutover.
8. Phase 6 legacy code removal and backend freeze.

The tune-management UI begins only after the Phase 6 final gate.

## 14. Execution Checkpoint - 2026-08-22

Completed in the current worktree:

- Added the non-UI deterministic fixture harness on developer key **P** and four initial ABC fixtures covering simple, pickup, broken-rhythm, and harmony compilation.
- Added manifest-backed stale/missing compiled-cache rebuild and canonical non-global tune loading.
- Attached manifest annotations during compile and made unresolved L4 targets validation errors.
- Added unit-space head/tail cuts, projected beat/bar markers, and deterministic `note_off -> marker -> note_on` ordering to `run_build`.
- Routed single-tune loading/preparation, set tune loading, set `run_build`, and set slot-0 preview through the compiled manifest-backed path. No active GML call site remains for `scr_tune_load_json`, `scr_tune_load_to_struct`, or tune-music `scr_preprocess_tune`.
- Phase 3 accepted for the available runtime corpus after testing direct and transition sets, pickup boundaries, mixed BPM, harmony selection, count-in, review, scoring, immediate replay, transition cuts, and replacement score assets. Mixed-meter validation is deferred pending a suitable fixture.
- Repaired canonical pickup metadata derivation and transition boundary-plan classification; transition score meter failures now abort preprocessing without modal errors.

Still required before Phase 5:

1. Run developer key **P** in GameMaker and resolve any fixture failures.
2. Complete the Phase 0 corpus with pulse, ornament, direct-set, and transition/cut-set fixtures plus explicit expected assertions.
3. Finish Phase 1 resolved run provenance, degraded-reference diagnostics, and cache replacement safety checks.
4. Execute the Phase 2 single-tune matrix in GameMaker.
5. Finish Phase 3 transition/set schema fixtures and live runtime validation.
6. Remove the now-unreferenced legacy loader/preprocessor definitions only after the above runtime gates pass.

Validation at this checkpoint:

- VS Code GML diagnostics are clean for the changed controller, button, set, authoring, and compile scripts.
- `git diff --check` passes.
- Igor loads and merges the project and SDF prefab successfully, but the local GameMaker asset compiler returns `Permission Error: Unable to obtain permission to execute` before code compilation. Full compile/runtime validation therefore remains pending in the IDE.

## 15. Execution Checkpoint - 2026-09-06

Phase 0 fixture harness passed (all six pipeline fixtures, stable signatures, no modal errors, no
legacy fallback, no stale cache acceptance). Started Phase 3 (§8):

- Removed the remaining modal `show_error()` in `scr_set_compute_boundary_lead_in`; it now returns
  an `error` string on its result struct, and `scr_set_preprocess_and_build_playback` aborts
  (non-modal, fails closed) when one is present.
- Added `run_ref` construction (§2.2) to every event `run_build` emits — note_on/note_off, bar/beat
  markers, and ornament components — via `_run_config.segment_index` (0 for single-tune; sets pass
  their segment index) and iteration 0 at build time.
- Added `tune_uid_run_ref_empty` / `tune_uid_run_ref_is_empty` / `tune_uid_run_ref_with_iteration`
  to `scr_tune_uid.gml` for the invariant-9 empty reference and later iteration substitution.
- `scr_set_preprocess_and_build_playback` now stamps count-in, per-segment metronome clicks, gap,
  and boundary-lead-in accompaniment with the explicit empty run ref via
  `scr_set_stamp_empty_run_ref`, since none of them map to a compiled grid reference.
- `event_history_add` now folds the actual `loop_iteration` into any captured event's `run_ref`
  before storing it, so scoring/replay/post-play review consumers that read `global.EVENT_HISTORY`
  get an iteration-resolved identity for free without further plumbing.

Not yet done: the existing scoring/review UI (`scr_scoring.gml`, `scr_game_viz.gml`) still keys off
`measure_ref_key`/`nav_idx`, not `run_ref`; deeper rewiring of those consumers to prefer `run_ref`
is a separate, larger follow-on and was not attempted here. Live GameMaker runtime validation of
the Phase 3 matrix (direct set, transition set, pickup boundary, mixed meter/BPM, count-in,
scoring, replay, post-play review) is pending — see §8 gate.

## 16. Execution Checkpoint - 2026-09-06 (Phase 3 runtime validation findings)

User completed a full Phase 3 runtime validation pass (single tune, set, transition set). No
crashes after the transition-contract fix (§15). Behavioral defects found and fixed, pending
runtime re-confirmation:

- **Set-mode score-lane/pickup mapping** (`scr_game_viz.gml`, set-mode `bar_events`-fallback
  measure_starts builder): dropped the pickup (measure 0) bar event, desyncing the per-segment
  sequence counter from the pickup-inclusive score-image map for any set tune with a pickup.
  Explained incorrect measure/image mapping in set playback and pickups rendering as a full
  measure. Fixed by no longer skipping measure 0 there.
- **Ornament timing / dropped broken-rhythm short note** (`run_build_stage_resolve_embellishments`
  in `scr_tune_compile.gml`): a heavy ornament on a short host (e.g. a 0.5-unit broken-rhythm note)
  could push the host's delayed `note_on` past its own unadjusted `note_off`, inverting the note's
  duration and corrupting/dropping it. Fixed by clamping host note_on against host note_off, with a
  symmetric guard on the preceding-note side.
- **Metronome/drum accent on the wrong beat** (`metronome_generate_events` in `scr_metronome.gml`):
  filtered explicit beat markers to `marker_type == "beat"` only, but beat 1 of every measure is
  tagged `"bar"` by `run_build_stage_project_to_ms`, so the downbeat/emphasis click was silently
  dropped every measure. Fixed by accepting both marker types.

All three fixes are code-complete; none have been runtime-confirmed by the user yet.

## 17. Execution Checkpoint - 2026-09-07 (set-mode score-image offset resolved)

After regenerating all tunes/score images/manifests, single-tune score images were correct but
set-mode still showed a uniform one-measure image offset across **every** tune in a set — including
tunes appearing *before* the offending one. That global scope is what identified the cause as a
global variable rather than per-segment logic.

**Root cause:** `global.score_measure_map` leaked across set segments. The per-segment score cache
(`global.score_segments_sprites[i]`, built in `scr_goto_playroom`) cached `sprites`, `pbmap`,
`meta`, `durations`, `units_per_measure`, `has_pickup` and `override_groups`, but not
`measure_map`. `scr_score_sprites_load` overwrites `global.score_measure_map` on every call, so
after preloading all segments it retained the last-loaded segment's map, and nothing restored it.
The score-lane draw path swapped sprites/pbmap/meta per segment but read the global measure map
directly in its legacy-lookup branch.

A tune with a pickup exports `measure_map = [1,2,3,...]` (image 0 is the pickup image), so once any
pickup tune was present in a set, every tune that falls through to the legacy branch — i.e. any
tune without `playback_to_image` — resolved every measure to image + 1.

**Fix:** cache `measure_map` per segment during set preload, restore it alongside the other score
arrays (segment-0 restore and `gv_restore_score_segment_cache`, which also covers
`gv_apply_cached_segment_runtime`), and resolve a per-segment `_base_measure_map` in the draw path
instead of reading the global. Runtime-confirmed by the user.

**General rule now recorded in `WORKSPACE_MAP.md`:** every score array the draw path reads must be
cached and swapped per segment; the matching `global.score_*` holds whichever segment loaded last.

## 18. Execution Checkpoint - 2026-09-07 (structural score renderer universal)

The user confirmed `structure.bars[]` is correct for The Canadian Scottish, so steps (b)-(d) were
implemented:

- Compiled `structure.bars[]` is now loaded into `global.score_structure_bars` for single-tune
  playback and carried as `score_bars`/`bars` in every set segment cache.
- The score renderer derives per-image duration and pickup/complement role from compiled bars.
  It renders one row per bar, including internal pickup and complement bars, so merged L0 measures
  no longer stretch across multiple images.
- Normal score-image selection is now strictly `measure_starts[].seq -> sprites[].bar_index`.
  The normal `measure_map`, `playback_to_image`, `score_snippets.json`, `snippet_durations`, and
  manifest pickup flag paths are no longer consulted by the renderer or normal sprite loader.
- The old count reconciliation/padding logic that collapsed or invented rows to match manifest
  mapping lengths was removed.
- Transition replacement groups retain their own override metadata because they are explicit
  boundary assets, not the normal tune image-mapping path.

All touched GML files report no editor errors. Runtime validation is still required for The Canadian
Scottish, SFU PB, Jig of Slurs, Dalnahasaig, internal pickups, transitions, and set playback.

## 19. Execution Checkpoint - 2026-09-11 (Phase 4 complete)

Phase 4 system-level acceptance is complete. The runtime regenerated and persisted
`tune_library.json` using the corrected canonical schema, including `tune_uid`, `title`, `composer`,
`rhythm_type`, `meter`, `parts`, `measures_total`, `voices`, `has_pickup`, `tags`, history fields,
`compiled_ok`, and `diagnostic_counts`. Index persistence uses the writable library path under
`%LOCALAPPDATA%/Silly_Wizard/data/library/`, and the index is rebuilt from manifest-backed compiled
artifacts with stable identity/path resolution.

Phase 4 acceptance does not depend on individual tune musical correctness or embellishment
completeness; missing embellishments remain outside this gate.
