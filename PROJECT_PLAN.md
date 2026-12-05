## Repository Baseline (2026-11-30)

- `main` is the authoritative development branch. Baseline: `eaab2b51edb97318c82c308d62c8435163a21e9c` (`Establish canonical tune pipeline and Tune Workbench baseline`), runtime-validated in GameMaker after the repository migration. At establishment, local `main` and `origin/main` matched this commit.
- `coderabbitreview` is an obsolete historical branch retained temporarily for safety; do not use it for development.
- Normally: bounded change -> GameMaker runtime validation where applicable -> commit -> push to `main`.
- Built-in tune root: `scr_path` uses staged `working_directory/tunes_builtin/` in IDE and packaged runs instead of the checkout-specific branch. The owner validated IDE discovery and Accept, including built-in and workspace collisions; packaged execution still requires runtime validation.
- Do not perform environmental probes or download/install tools without prior approval. Propose the need, alternatives, scope and project-plan impact and obtain approval before adding native code, DLLs/extensions, external tooling or non-GameMaker infrastructure.

🎯 Vision (End State)
**1. Purpose — Why this exists**
This project is a music‑training tool designed to give bagpipers objective, data‑driven feedback on timing, embellishment execution, and overall musical accuracy. Traditional practice relies heavily on subjective listening and instructor feedback; this tool provides measurable, repeatable analysis similar to rhythm‑game systems, but grounded in real bagpipe technique and musical structure. The goal is to help pipers improve faster, practice more effectively, and understand their playing with unprecedented clarity.

**2. High‑Level Experience**
The finished system allows a player to:
• 	Select a tune from a rich, searchable library
• 	Configure tempo, metronome patterns, parts, and playback options
• 	Create multi tune sets, where each tune options (tempo, metronome, parts, ...) can be customized 
• 	Play along with the tune using a MIDI bagpipe chanter
• 	See real‑time visual feedback (piano‑roll bars, musical score, measure tracker)
• 	Hear synchronized playback of pipes, harmonies, drums, and metronome
• 	Receive detailed post‑play analysis of timing, embellishments, and technique
• 	Track performance trends over time
The experience should feel polished, musical, and intuitive — like a hybrid of a rhythm game and a professional practice tool.

**3. Musical Domain**
The system supports the full structure of pipe band music:
• 	Main bagpipe melody
• 	Additional bagpipe parts (harmonies, seconds, thirds)
• 	Drum corps parts (snare, tenor, bass)
• 	Configurable metronome patterns (beats, accents, subdivisions)
• 	Lead‑ins, pipe band drum rolls, initial E, and transitions
• 	Multi‑tune sets with seamless linking and customized transitions


**4. Tune Pipeline **
Tunes originate from ABC notation, are edited in Excel, and exported as JSON containing metadata and event lists. Embellishments are represented as events and expanded into detailed timing sequences according to user‑configurable rules, which can be customized.
• 	JSON includes metadata, parts, embellishments, and structural events
• 	Embellishments expand according to tune type, user preferences, and style rules
• 	Preprocessing converts musical durations into millisecond‑accurate timestamps
• 	All parts (pipes, drums, metronome, transitions) merge into a unified event stream
This ensures deterministic, real‑time playback with no per‑frame computation overhead.

**Tune management UI — active:** use [TUNE_MANAGEMENT_CURRENT_STATE_REPORT.md](TUNE_MANAGEMENT_CURRENT_STATE_REPORT.md) as the authoritative source for pipeline, window-system, asset, data-contract, and UI roadmap decisions. The milestone tracker below records execution status only; detailed architecture and acceptance criteria stay in the report.

**Workbench candidate slice:** the owner validated normal-artifact candidate ingestion, session-only replacement, Candidate Score review, Accept/Cancel, and built-in and workspace identity collisions. Automatic score rendering is complete and runtime-validated in the IDE and packaged EXE. Candidate Rhythm uses staged ABC, manifest and compiled data plus the general rhythm registry, without player tune preferences; its runtime validation is pending. Accept publishes a new workspace tune with its manifest last; Cancel deletes the current candidate staging slot. File-picker cancellation leaves the candidate unchanged, and restart does not restore it. In-app ABC editing, existing-tune refinement and bulk regeneration remain later work; the retained Sets pane is unchanged.

**Workbench audio preview:** the owner validated Play/Stop for accepted tunes and the ingested candidate. Shared MIDI readiness without a settling delay passed fresh-launch Preview and Calibration, repeated use, output change/reopen, and normal-gameplay regression tests. Preview and Calibration play on the configured output; normal gameplay retains its own initialization and prime. Preview reuses `run_build`, shared single-tune configuration, timestamp grouping and MIDI note dispatch, with a picker-owned clock/cursor and note cleanup; it does not enter gameplay or create history/performance runs. The owner runtime-validated the two-row Workbench layout, compact icon transport and Score/Structure content-space cleanup, including browsing, filters, candidate views and scrolling. Count-in, metronome, seek/loop/pause and Score synchronization are excluded.

Candidate preview BPM/swing/grace are now picker-owned session settings, isolated from accepted-tune preferences and applied on the next Play. Missing/nonpositive candidate tempo uses the existing 120 BPM playback fallback without changing authored metadata. Runtime validation is pending.

**ABC tempo timing — checkpoint validated (2026-12-05):** shared run projection, single-tune count-in, set timings and timeline measure durations use the compiled explicit `Q:` beat unit, with meter inference only when absent. The owner validated Preview and normal single-tune gameplay, including BPM controls and metronome/count-in alignment; the pipeline fixture suite passed **24/24**. Displayed/saved BPM and scoring semantics are unchanged; reingest older tunes rather than migrating compiled artifacts.

**P-harness setup correction — validated by the 24/24 suite:** single-tune playback context takes its prepared events explicitly; the tempo fixture supplies its real `run_build` output and checks context markers/end time without requiring ambient gameplay events. Optional filename and metadata fields use guarded struct access; required data/metadata structs and event-array inputs are validated explicitly. Missing file fixtures still report failure and reach the final summary.

**Non-blocking follow-up:** full set runtime/regression testing remains outstanding: mixed Q: units, entry BPM overrides/set percentages, initial count-in, gaps, pickup/boundary transitions and timeline/Score alignment. Fixture coverage does not replace end-to-end set testing. This follow-up does not block the bounded Workbench/timing checkpoint; packaged built-in-library execution also remains unvalidated.

**Score dimension metadata follow-up - corrected and validated (2026-12-05):** with task-specific owner authorization, the existing external `C:\tools\abc_to_png.js` exporter now reads actual PNG dimensions from the IHDR header after rasterization in both ABC and snippet export paths, rather than recording requested dimensions. An isolated A Hundred Pipers regeneration produced 36/36 dimension entries matching the physical PNGs and 36/36 byte-identical images compared with the committed bundle; all non-dimension metadata and mappings were unchanged. Only its corrected `score_images.json` was copied back. Exporter syntax and five focused dimension/header checks passed. Cropping, rasterization and runtime consumers are unchanged; no tooling was introduced or replaced. The exporter remains outside this Git repository.

- [x] **Shared Preview/Calibration MIDI initialization:** runtime-validated with the immediate device-0 prime and no settling delay.

**MIDI initialization observation:** fresh-launch Preview failed without the shared prime, although the Giavapps documentation does not describe priming as required. The owner reports that the silent immediate constructed note-on `[144, 65, 110]` and note-off `[128, 65, 0]` sent to device 0 suffice even when it is not the configured open output. Device 0 is not opened separately; the code warns if it is closed. The mechanism and whether device 0 actually received the messages remain unverified; Giavapps documents that only open devices receive messages. The earlier audible configured-output prime showed no perceptible change when nominal duration and velocity were reduced, and its immediate constructed note-off did not release reliably.

**Playback performance follow-up:** diagnostic file gating is implemented; manual verification is pending. Next, compare matched Score-visible and markers-only runs using the existing Perf report before considering Score rendering changes.

**Score/Marker control repair:** prepared timelines no longer disable the score-visibility toggle; live playback remains locked and other control gates are unchanged. GameMaker validation is pending.

**Automatic candidate score rendering - complete (2026-12-05):**
the owner approved bundling the existing renderer/dependencies and adapting the fixed-purpose
Windows launcher. Phase 1 establishes `tools/score_renderer/abc_to_png.js` as the authoritative
component source; its portable process/error boundary preserves engraving/rasterization and
actual PNG dimensions. The existing ignored dependency bundle supplies the pinned executables
and locked module closure without downloads. The archive builder verifies all 39 package
versions and writes fresh source/component hashes.

Phase 2 initially used an archive-only `ScoreRenderer` extension, before the launcher and
candidate integration were added. Its archive deploys
`score_renderer/` beneath `working_directory`; startup logs the expected deployment root.
Automated validation passed all 2,091 archive files by path/case/SHA-256, empty-PATH and
Unicode-path rendering, 3/3 smoke image dimensions, 36/36 byte-identical A Hundred Pipers
images with unchanged corrected metadata/mappings, explicit invalid-settings/missing-input/
missing-rasterizer failures, and 6/6 PNG header/dimension checks.

**Phase 2 owner gate (passed):** the owner was asked to open/run the project in GameMaker and verify extraction in
both IDE and Windows packaged execution using `tools/score_renderer/verify-archive-probe.ps1`.
The first IDE attempt failed while reading the extension definition: the preserved older
schema included `order` where the current reader expected `origname`. Registration now
matches the current valid GiavappsMIDI extension's field names/types, including `ProxyFiles`
and `usesRunnerInterface`. The next owner run successfully loaded/compiled the project but
failed during `WriteExtensions` ZIP extraction, before launching the game. The archive had
zero explicit directory records; its first file required the absent `score_renderer/licenses/`
parent. Packaging now emits 261 explicit directory records, with directory attributes and
parents preceding children, before the same 2,091 runtime files. The structural verifier runs
during archive creation and before deployed-file checks. It rejects the original file-only
archive plus missing-parent, late-parent, wrong-root and missing-directory-attribute fixtures.
Directory-driven extraction passed without implicitly creating file parents; every file
path/SHA-256 remains unchanged. The layout and extension registration are unchanged.
The owner reports that both the GameMaker IDE and packaged Windows EXE deployment passed
the archive verifier. The fixed-purpose launcher atomically assigns the process to a kill-on-close
Windows job at creation, eliminating the suspended-process failure path and its blocking
wait. It polls without waiting, cancels descendants, and cleans up remaining descendants on
renderer failure. Candidate-owned attempts render sequentially and are promoted only after
all voices validate. Accept waits for drain and copies only revalidated manifests and PNGs;
Cancel and replacement cancel and drain first. Failed rendering does not block Accept.
Candidate ingestion no longer requires a BAT; developer manual ingestion remains separate.

Isolated native tests passed the deployed DLL with empty PATH, hostile NODE_OPTIONS,
Unicode/metacharacter paths, missing runtime/rasterizer, malformed settings, PNG dimensions,
pickup/no-pickup image numbering and mappings, process-tree failure/cancellation and
host-exit cleanup. A Hundred Pipers regenerated with 36/36 byte-identical images and
unchanged metadata. The owner validated automatic rendering in the IDE and packaged EXE,
multipart rendering, Preview, Score, Accept, retained score assets and rediscovery after
restart. Renderer failure was visible and Accept succeeded without Score assets. Manual
cancel-during-render was impractical because rendering completed too quickly; the passing
isolated cancellation and process-tree tests cover that path without an artificial delay.

### Tune Pipeline Checkpoint (2026-08-19)

**Current working state:** manifest-backed tunes compile ABC into L0 structure, L1 beat grid, per-voice L2 written events, and validated L4 annotations. Missing/stale compiled caches rebuild before playback. Single tunes and sets now load through the canonical manifest path and build tune music through `run_build`, including unit-space cuts, beat/bar markers, meter-safe pulse profiles, written/default pointing, and common numeric/lead ornament expansion. No active GML call site remains to legacy tune-event loading or preprocessing. The **V** developer inspector dumps L0/L1/L2; the **P** developer harness runs deterministic greenfield fixtures.

**Phase 5 embellishment library replacement:** runtime now loads and validates `datafiles/source/Embellishment Library.csv` directly. Records are normalized for the existing expansion API, and lookup includes pattern, target, preceding-note context, voice, and variant selection. Trail placement is implemented for compiled runs. Timing-mode refinements, coverage reporting, and the user-facing library editor remain deferred.

**Phase 6 legacy removal:** staged on 2026-09-11. The canonical compiled path has no active
legacy tune-loader/preprocessor callers. Legacy definitions and migration helpers are marked
`PHASE 6 PENDING REMOVAL` and remain only until the manual runtime gate is completed.

### Runtime Follow-up Plan (2026-09-24)

1. **Loop score-image correctness — in progress, first fix implemented.** Trace canonical score-row
  identity through loop selection, runtime cache construction, render-plan creation, and draw-time
  projection. Keep `structure.bars[].seq` as image identity and loop timing as placement only.
  The first pass anchors iteration-1 placement to the first selected canonical row rather than the
  first tune row, and applies Phase-6 `playback_to_image` during loop draw so pickup image 0 does
  not shift every playable row. Validate loops starting at measure 1 and later measures, jump on/off, spacer
  on/off, pickup/internal-pickup tunes, and repeated passes. Acceptance: every visible loop row
  keeps the same image as non-loop playback and no selected row disappears.
2. **Preplay timeline movement — code done, unverified.** Trace room-entry reset, `gv_bind_from_loaded_tune`,
  `timeline_state.active/playhead_ms`, scheduler start state, and cached overlay refresh. Separate
  prepared/static timeline state from actively advancing playback state. Acceptance: entering the
  play room renders a stationary timeline until `tune_start` succeeds; replay and room re-entry do
  not inherit prior timestamps.
3. **Optional tune history index creation — code done, unverified.** Locate the optional read path, define the
  empty index schema at its owner, guard the read with `file_exists`, and atomically create the file
  when absent. Acceptance: first run creates `tune_history_index.json` without an error log and
  subsequent reads preserve existing history.
4. **Loop-compare export gating — code done, unverified.** Trace every snapshot/export caller and the owner/default
  of `LOOP_COMPARE_DUMP_ENABLED`. Require an explicit developer/debug opt-in and keep parity checks
  independent from CSV emission. Acceptance: normal loop playback writes no compare files; enabling
  the flag writes one base/active pair for the requested run.

**Next implementation steps:** The complete backend sequence is defined in
`TUNE_PIPELINE_NON_UI_COMPLETION_PLAN_2026-08-22.md`. It closes remaining compile/run contracts,
validates compiled single-tune playback, completes set/transition validation, bootstraps a fresh tune corpus and derived
index, replaces the embellishment library after its new definition is supplied, and removes legacy
definitions without migrating or preserving old tune data. The current execution checkpoint and
remaining pre-Phase-5 gates are recorded in section 14 of that plan. Per the TM0.2 owner decision,
TM2/TM3 work may proceed while unrelated backend/runtime gates continue. Loop-mode and
internal-pickup score-image imperfections are accepted for TM-0 and are explicitly revisited in
TM4.4; remaining backend gates still apply to release and to any feature that depends on them.

### Tune Management UI — Milestone Tracker

**Authority:** [`TUNE_MANAGEMENT_CURRENT_STATE_REPORT.md`](TUNE_MANAGEMENT_CURRENT_STATE_REPORT.md). This tracker is intentionally a short execution index, not a duplicate of its architecture or detailed phase plan. The owner has accepted the documented residual runtime caveats for this narrow read-only workbench slice; this does not clear the gate for broad authoring or release.

- [x] **TM0.1 — Capture baseline corpus signatures** (no dependency). Runtime audit: 56 manifests/index rows/compiled caches, 29 pickup tunes, zero missing required compile layers; repeated signature matched. Evidence and signature are recorded in the report.
- [x] **TM0.2 — Runtime baseline accepted with caveat** (after TM0.1). Owner considers runtime stable enough to proceed; loop-mode and internal-pickup score-image imperfections are accepted for TM-0 and assigned for review after TM4.4. Not independently rerun agent-side under the repository runtime rule.
- [x] **TM0.3 — Verify score-render job lifecycle** (after TM0.1). Dalnahasaig external batch succeeded: 16 score PNGs and 16 manifest entries; one tune path verified, full-corpus/failure-path coverage remains open.
- [ ] **TM1.1 — Make raw ABC discovery deterministic** (after TM0.1). Selector and load-time writable-manifest repair implemented; runtime audit confirms all 56 current prepared-source manifests have `raw.abc`; run the P harness/load verification next.
- [ ] **TM1.2 — Correct manifest index rhythm access** (independent). Canonical `rhythm_type` read with legacy fallback implemented; run the P harness next.
- [ ] **TM1.3 — Add source/prepared/score mapping fixture** (after TM1.1).
- [ ] **TM1.4 — Record provisional pickup/donor contract and fixtures** (after TM1.3; finalize internal-pickup semantics after TM4.4).
- [ ] **TM2.1 — Define window descriptors and coordinator APIs** (after TM0.2). Registry, idempotent visibility, groups, room modes, modal stack/input gate, and calibration lifecycle implemented; GameMaker lifecycle/focus tests pending; workbench modal/focus-return wiring is still future shell work.
- [ ] **TM2.2 — Route existing window lifecycle through coordinator** (after TM2.1). Main windows, room transitions, tune-load close, judge/loop popup paths, and custom picker/field input gates migrated; verify existing workflows and remaining legacy fallbacks in-engine.
- [ ] **TM2.3 — Create workbench shell and navigation** (after TM2.1). The initial shell is code-complete as an extension of the existing tune-picker layer; manual lifecycle, focus, and resolution validation is pending. Do not infer that a dedicated new window or set-workbench migration was built.
- [ ] **TM2.4 — Define visual tokens and semantic asset states** (can run alongside TM2.1).
- [ ] **TM2.5 — Add reusable input/list/canvas controls** (after TM2.3).
- [ ] **TM2.6 — Add UI lifecycle regression checklist** (after TM2.1–TM2.5).
- [ ] **TM3.1 — Build browser view model** (after TM1.2 and TM2.5). Code-complete for title search, rhythm/category/meter filters, title A–Z/Z–A sort, and stable selected-tune identity; runtime validation pending. Additional sort keys and tag editing remain future work.
- [ ] **TM3.2 — Build tune detail and settings summary** (after TM3.1). Code-complete for descriptive metadata, explicit part selection, and per-player BPM/swing/grace preferences keyed by UID with legacy-key migration; runtime validation pending. Broader profile/performance summaries remain future work.
- [ ] **TM3.3 — Add independent score preview** (after TM2.5 and TM0.3). Selected-part per-bar score images retain Structure's written order and ABC line groups, with image-dimension sizing at a common scale and visible mismatch/missing/error states. Aros Park written-image mapping passed initial runtime testing; the Score sizing correction and broader validation remain pending. Full score engraving, page navigation, and zoom are not included.
- [ ] **TM3.4 — Add independent audio preview transport** (after TM2.3). All-voices Play/Stop and shared MIDI readiness passed owner testing. Broader transport controls remain deferred.
- [ ] **TM3.5 — Add Play handoff regression** (after TM3.1–TM3.3). Runtime validation remains pending; audio preview is not a prerequisite.
- [ ] **TM4.1 — Implement import staging and review** (after TM1.1 and TM2.5). Normal-artifact import, automatic score rendering, session-only replacement and Diagnostics/Structure/Score/ABC review passed owner runtime validation. Candidate Play/Stop, shared MIDI readiness and Accept/Cancel passed owner testing, including built-in and writable identity collisions. Candidate Rhythm validation remains pending.
- [ ] **TM4.2 — Implement transactional ingest/re-ingest** (after TM4.1). New-tune acceptance uses verified copies and manifest-last publication and passed owner runtime validation. Existing-tune re-ingestion is deferred.
- [ ] **TM4.3 — Add raw/prepared ABC views** (after TM4.1). Read-only Raw/Prepared ABC inspection is code-complete in the initial workbench; runtime validation pending. Import, editing, and transactional regeneration remain deferred.
- [ ] **TM4.4 — Build structure/source mapping view and review internal pickups** (after TM1.3 and TM3.3; owner design input required before final mapping). A basic read-only compiled-bar/role view is code-complete; complete written-bar/playback/image mapping and internal-pickup semantics remain deferred and runtime-unverified.
- [ ] **TM4.5 — Build beat and pulse inspector** (after provisional TM1.4 and TM2.5). A read-only Rhythm view now displays runtime-resolved profiles, pulse weights, grouping, and player preferences; runtime validation pending. Beat visualization and metronome audition remain future work.
- [ ] **TM4.6 — Add rhythm profile assignment** (after TM4.5 and settings-inheritance decision).
- [ ] **TM4.7 — Add tune embellishment variant selection** (after TM4.1/TM4.6 and TM7 schema decision).
- The existing Sets pane remains available in the Tune Workbench. Migration to a dedicated set-workbench is deferred and is not part of the initial browser/inspection release.
- [ ] **TM5.1 — Version set model and UID references** (after TM1.1/TM3.1 and settings-inheritance decision).
- [ ] **TM5.2 — Implement set CRUD and ordering** (after TM5.1 and TM2.5).
- [ ] **TM5.3 — Add transition and per-entry settings** (after TM5.1/TM3.2 and settings-inheritance decision).
- [ ] **TM5.4 — Add set validation and preview** (after TM5.2/TM5.3).
- [ ] **TM6.1 — Specify versioned performance schema** (after TM1.1 and performance semantics decision).
- [ ] **TM6.2 — Add performance browser/default selection** (after TM6.1 and TM2.5).
- [ ] **TM6.3 — Add read-only performance preview** (after TM6.2/TM3.3/TM3.4).
- [ ] **TM6.4 — Add reversible event editing** (after TM6.3).
- [ ] **TM7.1 — Specify embellishment taxonomy and precedence** (after TM4.6 and owner decision).
- [ ] **TM7.2 — Add catalog browser and contextual preview** (after TM2.5/TM7.1).
- [ ] **TM7.3 — Add validated edit/duplicate/default operations** (after TM7.2).
- [ ] **TM8.1 — Run corpus-level browser/import/preview matrix** (after TM3/TM4).
- [ ] **TM8.2 — Run set/performance/embellishment matrix** (after TM5–TM7).
- [ ] **TM8.3 — Run UI lifecycle and playback regression matrix** (after TM2–TM7).

**Status rule:** detailed task scope and acceptance live under “Actionable Work Breakdown” and “Starter Implementation Plans” in the report. Check a task only when its report-defined completion check passes; code-complete work awaiting GameMaker validation remains unchecked and marked runtime-unverified. Task dependencies may be parallelized only where the report explicitly allows it.

## Post-Play Runtime Reporting Implementation

Code-complete, pending live GameMaker validation:

- Added one schema-v3 report owner with fixed overall, per-tune, and transition ring buffers plus whole-run dispatch histograms.
- Reset report/legacy sampling once per accepted playback and publish an explicit play ID.
- Added centralized `N/A` / `OK` / `CAUTION` / `WARN` classification and persisted reasons.
- Added controller duration, scheduler callback, MIDI send/process, deferred work, and instrumented render-total sampling.
- Publish the completed report to runtime memory at the final event group; persist JSONL after stale-cleanup validation.
- Updated the compact tile and existing detail popup; set Tune scope follows `playback_context.active_segment`, with Set Overall available independently.
- Runtime report persistence and UI now accept schema v3 only; the compact JSONL ledger retains the newest 200 reports.
- Added dry-run-first `cleanup_runtime_history.ps1` for explicit LocalAppData performance/debug cleanup without touching tune content, configuration, or player settings.
- Disabled detailed event-history auto-export by default; runtime capture/scoring and manual export are unchanged.
- Set playback now preloads transition override sprites and per-segment nav/canonical-model caches before Play; live boundaries swap cached references, defer title UI refresh, and persist component timings/cache misses while remaining in normal Step/cadence accounting.
- Schema v3 now records complete-run signed/absolute dispatch histograms, exact 0.5/1/2/5/10/20 ms bands, exact maximum, bounded worst incidents, startup/segment-boundary categories, and player-input workload profile.

Validation still required: long and short single tunes, direct and transition sets, set review navigation, score on/off, loops, immediate replay, report persistence, and matched instrumentation-overhead runs.

## Loop Completion Runbook (2026-08-02)

Objective for today:
- Finish loop behavior end-to-end so next-week work can branch from a stable loop baseline.

Execution states:
- Done = implemented and runtime-verified.
- Code done, unverified = implemented but not yet validated in live/post-play.
- In progress = active fix or active validation.
- Not started = queued for today.

Current status snapshot:
1. Time -> musical identity contract (`part`, `measure`, `beat`, `iteration`, ownership): Code done, unverified end-to-end.
2. Loop selection + endpoint refinement flow in play window: Code done, partially verified.
3. Loop boundary semantics (start inclusive, end exclusive cutoff at selected boundary): Done in live runtime for tested cases.
4. Live loop parity (audio/notebeam/score/current marker agree): Partially verified. Audio, score lane, and notebeam are correct in tested cases; tune-structure panel and current marker remain mismatched to pickup-aware structure.
5. Post-play loop parity (audio history/notebeam/score/current marker in review): Not started.
6. Loop judge iteration click-through sync (iteration -> structure + score + notebeam projection): Not started.
7. Tune-structure panel / current-marker alignment with pickup-aware canonical model: In progress.

### Acceptance Criteria (must all pass)

A. Measure-only selection semantics
- Selecting M1-M8 may display as `M1 B1 - M9 B1`.
- Actual payload must include all of M8 and exclude M9 B1 content.
- Audio, score lane, notebeam, and current marker must agree on the same cutoff.

B. Beat-refined selection semantics
- Start boundary: include content at and after selected start beat.
- End boundary: exclude content at and after the selected end boundary timestamp.
- No duplicate or dropped boundary notes.

C. Iteration integrity
- Loop passes 2+ must preserve per-measure ownership labels (no collapse to one terminal measure).
- Timeline/tune-structure labels remain musician-facing and stable during loop iterations.

### Test Matrix (today)

Primary tune: Jig of Slurs

Live tests:
1. Case L1: M1-M8, no beat refinement.
2. Case L2: M1-M8, end beat adjusted at boundary UI.
3. Case L3: Internal range sample (M17-M24).
4. Case L4: Second-part sample selected from tune-structure panel (M17-M25 in current display, validating pickup-aware offset behavior).

For each live case, verify all of:
- L-audio: audible loop cutoff.
- L-score: score lane cutoff frame.
- L-notebeam: note stream cutoff.
- L-marker: current measure/label behavior.

Post-play tests:
4. Case P1: Review mode projection for selected loop range.
5. Case P2: Loop judge iteration list present and accurate.
6. Case P3: Clicking iteration N reprojects tune structure + score + notebeam to iteration N.

### Work Sequence (today)

1. Boundary correctness first (blocker for everything else). Status: live pass in Jig of Slurs measure-only tests.
2. Live parity validation (all channels must agree). Status: payload/score/notebeam/audio mostly green; tune-structure panel + current marker still failing.
3. Align tune-structure panel selection/display with pickup-aware canonical model.
4. Align live current-measure marker with the same panel/display model.
5. Post-play projection fixes.
6. Loop judge iteration click-through fixes.
7. Final regression pass on one additional straightforward tune and one pickup/partial-structure tune.

### Stop/Go Gate

Do not proceed to post-play and loop-judge fixes until Case L1-L4 are green for live runtime, including tune-structure panel and current-marker agreement.

### Confirmed Requirements Lock (2026-08-02)

These requirements are now locked for implementation unless explicitly changed:

1. Canonical identity
- Add/keep one stable canonical segment identity key for every structural segment (including pickups/partials).
- Existing part/measure/nav fields remain usable as attributes, but canonical identity is authoritative for mapping and selection.

2. fp_tune_structure layout
- Keep fixed-size tiles.
- Keep 4 tiles per row, 2 rows per group line.
- For pickup/partial-only rows, only the first tile is occupied; remaining tiles in that row are spacer/unused.

3. Labels
- Keep existing musician-facing label style for non-pickup rows.
- Pickup/partial tiles are unlabeled.
- In Jig of Slurs, major labels remain musician-style (`1`, `9`, `17`, `25`).

4. Single labeling strategy across views
- Use one shared mapping strategy for panel labels, timeline labels, current marker, review, and judge.
- Preferred strategy: musician-friendly labels for non-pickup tiles, no labels on pickup/partial tiles.
- Canonical index values stay internal unless a future explicit UX decision changes this.

5. Range selection behavior
- Range selection is canonical-contiguous between clicked start and end tiles.
- Mixed full/pickup selection is valid.
- Example target behavior: selecting displayed `9` then pickup tile before `17` captures the full intended 48-beat span in Jig of Slurs second pass through part 1.

6. Review/judge projection rule
- Loop iteration selection in review/judge must project through the same canonical->display mapping contract used by live play.
- No separate interpretation path in review mode.

### Implementation Update (2026-08-02, fp_tune_structure mapping pass 1)

- Added canonical tile identity metadata to panel projection/hitboxes (`segment_id`, `display_row`, `display_col`, `display_kind`) in `scr_game_viz`.
- Updated pickup-row projection to fixed-grid behavior: pickup rows render as one occupied tile plus spacer tiles in the remaining 3 columns.
- Updated panel current-tile highlighting and overlay matching to prefer canonical `segment_id` first, then fall back to nav index/measure matching.
- Updated hit-test return payload to include canonical segment/display metadata for downstream click and review routing.
- Next validation target: Jig of Slurs live cases L3/L4 to confirm panel selection and current-marker parity with already-correct payload/audio/notebeam/score behavior.

### Implementation Update (2026-08-03, fp_tune_structure authority reset)

- Replaced single-tune snippet-authoritative segmentation in `gv_build_measure_nav_map` with event-bar boundary authority (`marker` bar anchors / beat-1 boundary fallback).
- Canonical structural ordering is now explicit and monotonic via `struct_idx` on `measure_nav.entries` (including loop-runtime entries).
- Canonical model build now propagates `struct_idx` (`canonical_measure_idx = struct_idx`) and treats `partial` segments as pickup-row display kind to render internal short bars as single-tile rows.
- Resolver/hit-test payloads now carry `struct_idx` (`gv_tune_structure_model_resolve_context_at_time`, `gv_resolve_measure_context`, `gv_measure_nav_hit_test`) so downstream selection/jump logic can consume canonical segment identity.

### Validation Notes (2026-08-02 runtime)

- Jig of Slurs, Case L1 (`M1-M8`): live runtime passed. Loop covered all of measures 1-8 and excluded measure 9 content.
- Jig of Slurs, internal range selected from tune-structure (`M17-M24` display): actual payload covered source measures 17-23 and excluded 24, indicating panel/display mismatch rather than loop payload regression.
- Jig of Slurs, panel-selected `M17-M25`: audio, score image, and notebeams matched the intended first 8 measures of part 2 under pickup-aware structure assumptions; remaining disconnect was tune-structure panel and current measure.
- Working conclusion: live loop payload semantics are currently correct; remaining issue is that `fp_tune_structure` / current-measure UI have not yet been updated to the new pickup-aware canonical structure presentation.

### Structure-Time Unification Review (2026-07-30)

Goal:
- Keep millisecond-accurate playback/scoring as execution authority while making musical structure identity fully interoperable with time mapping.

Review deliverables:
- `STRUCTURE_TIME_UNIFICATION_REVIEW_2026-07-30.md`
- `STRUCTURE_TIME_UNIFICATION_MIGRATION_CHECKLIST_2026-07-30.md`

Key findings (confirmed in code review):
- Part identity is dropped in key preprocess/span transforms.
- Some score/review lookups are keyed by measure only, causing ambiguity when measure numbers repeat by part.
- Loop/time ownership model is strong, but identity must be carried end-to-end to remove ambiguity.

Next implementation slice:
1. Preserve `part` on all preprocess-emitted planned events.
2. Preserve `part` on planned spans and add key-seed (`part:measure`).
3. Return `part` + `nav_idx` in tune-structure tile hit-test results.
4. Begin dual-write scoring maps (legacy measure key + canonical key) before read-path cutover.

Implementation update (2026-07-30, later):
- Completed 1-3 above and started 4.
- Added canonical score key helpers (`part:measure[:nav]`) and dual-write score maps in scoring runtime state:
  - legacy: `score_measure_maps`
  - canonical: `score_measure_maps_by_key`
- Updated measure visual style lookup to resolve key-based map first, with legacy fallback.
- Updated review selection state to carry `score_popup_measure_key` alongside legacy `score_popup_measure`.

Implementation update (2026-07-30, later still):
- Threaded key context through scoring panel read paths (judge rows, panel focus, detail popup, popup fallback wrapper) using optional args: `_part_num`, `_nav_idx`, `_measure_key`.
- Added `score_popup_nav_idx` to selection state so review-click and sync maintain stable local identity in repeated-measure layouts.
- Updated runtime/reset paths to clear canonical scoring selection/map state (`score_measure_maps_by_key`, `score_popup_measure_key`, `score_popup_nav_idx`).

Implementation update (2026-07-30, Phase D start):
- Added canonical mapper helpers in gameviz:
  - `map_time_to_context(_time_ms)`
  - `map_context_to_window(_measure_ref_key)`
- Migrated now-line score popup sync to mapper output (measure/part/nav/key) with legacy fallback retained.
- Migrated tune-structure current-measure selection to mapper-first resolution with fallback to `gv_get_current_planned_measure`.

Implementation update (2026-07-30, Phase D continuation):
- Migrated review click jump targeting to canonical window resolution (`map_context_to_window`) keyed by clicked part/measure/nav identity, with local measure-nav fallback retained as safety.
- Consumed measure-tile clicks directly in `gv_review_handle_click` after canonical jump resolution to avoid legacy measure-only jump override.

Implementation update (2026-07-30, Phase D continuation 2):
- Updated `gv_review_jump_to_measure` to accept canonical context (`part`, `nav_idx`, `measure_key`) and resolve jump targets mapper-first before local fallback.
- Updated `gv_measure_nav_handle_click` review-mode jumps to pass canonical click context into `gv_review_jump_to_measure`.
- Migrated additional live read paths to mapper-first context (`segment transition reseed`, `world overlay current highlight`, `score-lane debug probe expected measure`) with legacy fallback retained.

Implementation update (2026-07-30, Phase D continuation 3):
- Added `gv_resolve_measure_context(_time_ms)` to centralize mapper-first + legacy-fallback measure resolution in one helper.
- Replaced repeated ad-hoc mapper/fallback blocks with the new helper in key read paths:
  - tune-structure panel current measure
  - world-space tune-structure current overlay
  - segment-transition current-measure reseed
  - score-lane debug expected-measure probe

Implementation update (2026-07-30, Phase D continuation 4):
- Migrated `gv_sync_now_line_display` score-popup context sync to consume `gv_resolve_measure_context(_time_ms)` directly.
- `scr_game_viz.gml` now has no remaining direct runtime `map_time_to_context()` consumers outside mapper/helper internals.

Implementation update (2026-07-30, Phase D continuation 5):
- Deduplicated review click jump resolution by routing `gv_review_handle_click` measure-tile selection jumps through `gv_review_jump_to_measure`.
- Canonical-window resolution and legacy nav fallback now live in one jump path only (no duplicated inline mapping block in click handler).

Implementation update (2026-07-30, Phase D continuation 6):
- Made score measure selection identity nav-aware in gameviz review/tile paths.
- `score_popup_measure_key` now stores `part:measure:nav` when nav context exists, with fallback-compatible matching for legacy `part:measure` keys.
- Updated tile selection/highlight and click-toggle logic to compare canonical nav-aware identity first, reducing repeated-measure ambiguity.

Implementation update (2026-07-30, Phase D continuation 7):
- Updated `gv_scoring_get_selected_measure_context()` key parsing to recover `nav_idx` from `score_popup_measure_key` when encoded as `part:measure:nav`.
- Keeps explicit `score_popup_nav_idx` authoritative when present while improving key-only recovery paths.

Implementation update (2026-07-30, runtime follow-up):
- Hardened `scoring_score_measure_ms_overlap` and `scoring_score_measure_ms_overlap_emb_window` against missing `nav_idx`/timing fields on `_measure_entry` to prevent loop-exit scoring crashes.
- Added score-lane playback-map fallback in loop runtime: when seq lookup is out of range, fallback to measure-based playback-map index (`measure-1`) before skipping image draw.

Implementation update (2026-07-30, runtime follow-up 2):
- Adjusted score-lane measure-start source in single-tune loop runtime: build starts from active event stream first, then use loop runtime cache only as fallback.
- This prevents selection-scoped loop cache starts from hiding pre-loop score images when loop mode is active.

Acceptance focus:
- No timing/order regression in planned event stream.
- Correct part-aware score/tile/popup resolution on repeated-measure multi-part tunes.
- No regressions in loop spacer/pass behavior and set segment transitions.

### Handoff Checkpoint (2026-07-30 end-of-day)

Current validated status:
- Single tune, no loop: user rerun (`Dalnahasaig`) reported normal behavior.
- Loop runtime crash on loop exit (Strathan Reel, loop 9-12): resolved via scoring measure-entry field guards.
- Loop-mode score image visibility regression (pre-loop measures hidden): resolved by switching loop score-lane start sourcing to event-derived first, with loop-cache fallback only when event-derived starts are empty.

Known baseline:
- Editor diagnostics still contain a large pre-existing baseline in `scr_game_viz.gml` / `scr_scoring.gml` (existing analyzer noise not introduced by this slice).
- Canonical mapper migration remains in staged compatibility mode (helper-first, fallbacks still present).

Tomorrow plan (Phase E):
1. Phase E1: Remove redundant direct fallback branches now superseded by canonical helpers (`gv_resolve_measure_context`, `gv_review_jump_to_measure`) while preserving minimal safety fallback inside helpers.
2. Phase E2: Consolidate score-lane mapping precedence across non-loop, loop, and set paths (single ordering contract for seq/nav/measure fallback).
3. Phase E3: Add one compact diagnostic toggle for score-lane source selection (`event`, `loop_cache_fallback`, `set_segment`) to speed future regressions.
4. Phase E4: Re-run targeted acceptance matrix:
  - single tune (no loop),
  - set mode (no loop),
  - single tune loop (internal range),
  - verify score tile/popup selection stability for repeated measures.

After Phase E (follow-on):
1. Phase F: retire transitional state paths that are no longer read (legacy measure-only selectors/maps).
2. Phase G: finalize docs (`WORKSPACE_MAP.md` script-registry callers and state inventory) and freeze the canonical key contract (`part:measure[:nav]`).
3. Phase H: optional focused analyzer cleanup pass (separate from runtime behavior work).

Implementation update (2026-07-31, Phase E1 start):
- Removed ambiguous measure-only review jump fallback in `gv_review_jump_to_measure`; local fallback now remains constrained to canonical/part/nav-consistent nav entries.
- Updated review/nav click callers to pass nav-aware keys (`part:measure:nav`) into `gv_review_jump_to_measure` when nav identity is available.
- Goal: keep fallback safety while preventing cross-occurrence jumps in repeated-measure layouts.

Implementation update (2026-07-31, Phase E2):
- Consolidated score-lane sprite index precedence to a single candidate chain before map lookup:
  - primary structural candidate (loop nav-aware when available),
  - seq candidate,
  - measure candidate (`measure-1`).
- Applied the same ordered contract to both `playback_to_image` and legacy `score_measure_map` lookup paths.

Implementation update (2026-07-31, Phase E3):
- Added compact score-lane source diagnostics toggle via `timeline_cfg.score_lane_debug_show_source`.
- When enabled alongside score debug logs, each sampled view now records mapping source (`override`, `pbmap_primary`, `pbmap_seq`, `pbmap_measure`, `map_primary`, `map_seq`, `map_measure`, `map_pickup`, `raw`).

Validation update (2026-07-31, Phase E2/E3 acceptance):
- User runtime verification passed in all targeted paths:
  - single tune mode,
  - set mode,
  - Strathan Reel loop scenario.
- Outcome: unified mapping precedence and optional source diagnostics are behaving as intended in active runtime checks.

Implementation update (2026-07-31, Phase F start):
- Retired legacy runtime score map storage (`timeline_state.score_measure_maps`) from scoring apply/merge paths and from per-segment score payload writes.
- Score style resolution is now canonical-map-only (`score_measure_maps_by_key`) with key-first then seed fallback.
- Updated gameviz selected-judge restore guard to key-map availability and removed legacy map reset writes from timeline reset paths.
- Updated summary export scoring snapshot to source canonical maps and publish `measure_map_by_key_by_judge`.

Implementation update (2026-07-31, Phase F pass 2):
- Removed remaining measure-only review/tile selection fallbacks in gameviz:
  - score tile selected-highlight now requires canonical key match (`part:measure[:nav]`),
  - review click deselect-toggle now compares canonical key identity only.
- Outcome: selection behavior now consistently follows structural identity instead of raw measure number.

Implementation update (2026-07-31, Phase F completion):
- Option 1 complete: summary export scoring payload now publishes canonical score maps only (`measure_map_by_key_by_judge`); compatibility mirror field (`measure_map_by_judge`) removed.
- Option 2 complete: gameviz score selection now treats `score_popup_measure_key` as the authoritative selection source; numeric `score_popup_measure` remains derived compatibility state written from key parsing.

Phase F closed checkpoint (2026-07-31):
- Runtime validation status: pass in single tune mode, set mode, and Strathan Reel loop scenario.
- Migration status: structure-time Phase F cleanup complete; canonical key identity and canonical score-map contract are now the active model.

Side issues queue (post-Phase F):
1. Issue #1 (Dreams reprise score part routing): implemented (Options B+C runtime path); pending runtime validation in melody-part and harmony-part selections.
2. Minor remaining behavior issue (reported during post-Phase-F validation) — pending exact repro notes.
3. Next action: validate issue #1 fix in runtime, then capture precise repro for issue #2 and patch with focused regression check.

Implementation update (2026-07-31, Side issue #1 — Dreams reprise score part routing):
- Implemented centralized score source resolver in `scr_tune_load.gml` (`scr_score_manifest_resolve_source`) and routed score sprite loading through it.
- New resolution order supports explicit schema defaults and robust fallback:
  1. exact group-part channel match,
  2. explicit `default_group`,
  3. explicit `default_part_channel`/`default_channel`,
  4. group-level default marker (`is_default`/`default`),
  5. base-manifest fallback when no group matches.
- Updated `.score_groups.json` merge/read path to ingest explicit default fields from sidecar manifest.
- Added explicit default metadata to `Dreams (Reprise).score_groups.json` (`default_part_channel: 2`) and kept harmony group mapped to channel 3.

Implementation update (2026-07-31, Side issue #1 residual tail visuals — option 1 runtime guard):
- Added selected-part runtime cap for single-tune non-loop structural score-lane rendering in `scr_game_viz.gml`.
- New helper `gv_count_selected_channel_score_measures(_events)` counts distinct playable measures on the active tune channel from planned event ownership labels.
- Structural duration path now clamps rendered snippet count to selected-part playable measure extent (pickup-aware), preventing non-playing trailing images when base manifests contain extra part material.
- Updated single-tune score render-plan and layout-cache keys to include selected channel context, preventing stale cross-part plan reuse after part switching.

Deferred schema note (not implementing now):
- Keep future option for explicit per-part score schema (`score_groups` completeness or slice metadata such as start/count mapping) in backlog, but defer while planning self-contained in-GameMaker content generation workflow (no immediate VBA-side schema expansion work).

Loop boundary model decision (2026-07-31):
- Keep measure selection as the default/initial loop UI for speed and clarity.
- Move loop engine authority to canonical timeline boundaries (`start_ms`, `end_ms`) with beat-aware boundary metadata.
- Add optional beat-level refinement for edge cases (alternate endings, internal pickups, borrowed-time phrase joins) while preserving measure-only workflow as default.

Planned implementation slice (loop robustness across idioms/time signatures):
1. Canonical boundary contract (engine)
  - Introduce loop boundary endpoints as first-class state: `loop_start_boundary` and `loop_end_boundary` with fields:
    - `part`, `measure`, `beat`, `beat_fraction`, `nav_idx`, `time_ms`, `source`.
  - Keep loop selection tiles as source UI state, but derive runtime `[loop_start_ms, loop_end_ms)` strictly from boundary endpoints.
  - Retain closure-note-off rule at exact end boundary.

2. Measure-first mapping (default UX unchanged)
  - Measure range selection maps to boundaries automatically:
    - start boundary = selected first measure at beat 1
    - end boundary = first boundary after selected last measure
  - This preserves existing user behavior for normal tunes.

3. Optional beat refinement (advanced mode)
  - Allow endpoint refinement to beat precision:
    - start: `measure + beat + optional fraction`
    - end: `measure + beat + optional fraction`
  - Use half-open semantics everywhere: include events where `time >= start` and `time < end`.
  - Validate endpoint ordering and snap to nearest canonical boundary event when exact beat timestamp is absent.

4. Time-signature and idiom robustness rules
  - Derive beats-per-measure from tune meter metadata per segment (not hard-coded to 4/4 or 6/8).
  - Preserve pickup/internal-pickup representation without relabel heuristics in loop window selection.
  - Keep owner identity (`owner_nav_idx`, `owner_measure`) as inclusion filter, but avoid measure-label fallback when canonical boundary refs are present.
  - Support alternate endings by boundary windows rather than measure-number assumptions.

5. UI evolution path
  - Phase A: no visible UI change; boundary fields populated from measure selection only.
  - Phase B: add "Refine endpoints" toggle in loop controls.
  - Phase C: endpoint editors show meter-aware beat pickers (e.g., 6 beats in 6/8, 3 beats in 3/4), with reset-to-measure-default action.
  - Phase D: optional visual boundary markers on tune structure panel for advanced mode.

6. Acceptance targets
  - Jig of Slurs: support musically coherent loops such as `16:beat6 -> 24:beat5` without dropping/duplicating boundary material.
  - Existing measure-only loops unchanged.
  - Non-loop playback unaffected.
  - Set mode and single tune mode both preserve deterministic boundary behavior.

Implementation update (2026-07-31, Loop boundary Phase A backend):
- Added canonical boundary endpoint resolver `gv_loop_resolve_boundary_endpoints(_selected_refs)` in `scr_game_viz.gml`.
- `scr_button_loop_build_playback_events` now prefers boundary-derived loop window (`start_ms`/`end_ms`) from that resolver, with prior timeline-window scan retained as fallback.
- Loop runtime session now stores explicit boundary metadata fields:
  - `timeline_state.loop_session.loop_start_boundary`
  - `timeline_state.loop_session.loop_end_boundary`
- Reset/bind defaults were updated so loop_session always carries the new boundary fields.
- No UI changes in this phase; measure selection remains the default front-end selection path.

Implementation update (2026-07-31, Loop boundary Phase B backend wiring):
- Added backend-only optional boundary refinement state on timeline:
  - `timeline_state.loop_boundary_refinement = {enabled, start_part, start_measure, start_beat, start_beat_fraction, end_part, end_measure, end_beat, end_beat_fraction}`.
- Extended `gv_loop_resolve_boundary_endpoints(_selected_refs)` to apply beat-level refinement when `enabled=true`, by snapping endpoints to canonical marker events in `global.playback_events`.
- Added validation fallback: if refined endpoints produce invalid ordering (`end <= start`), resolver reverts to the baseline measure-derived window.
- Loop runtime session now captures the refinement payload in `timeline_state.loop_session.boundary_refinement` for observability.
- Existing measure click/range selection now auto-seeds refinement defaults (`start` = first selected boundary, `end` = following boundary after last selected span) via `gv_loop_sync_boundary_refinement_from_selection()`, with no new UI controls.
- No UI/editor work in this phase; existing measure selection flow remains default behavior when refinement is unset/disabled.

Implementation update (2026-07-31, Loop boundary UI placement swap):
- Moved timeline score visibility toggle (`Score` / `Marker`) from game-info body into the existing `fp_gameviz_controls` top-left button slot (replacing legacy player/all-events-style toggle behavior).
- Repurposed `gameinfo_timeline_visibility_anchor` rendering/click handling to show compact loop boundary text in loop mode:
  - format: `M# B# - M# B#`
  - beat tokens are clickable controls
  - start beat click cycles forward
  - end beat click cycles backward
- Beat click updates `timeline_state.loop_boundary_refinement` and validates through boundary resolver; invalid endpoint ordering reverts automatically.

Implementation update (2026-07-31, internal-pickup loop refinement fix):
- Adjusted start-beat implied-final mapping for internal-pickup bars: when UI requests `max_seen_beat + 1` and no explicit marker exists, start boundary now maps to the last in-measure marker time (pickup-inclusive) instead of next-measure downbeat.
- Clipped loop-session selected refs and pass-0 timeline segments to resolved loop boundaries during loop build, so partial-beat starts/ends do not render as compressed full measures in score lane.

Implementation update (2026-07-31, strict window loop payload + sequence-first loop score mapping):
- Enforced strict loop event contract in `scr_button_loop_build_playback_events`: selected payload now uses exact half-open time window inclusion (`start_ms <= t < end_ms`) without post-slice structural pruning by `owner_nav_idx`/measure keys; only explicit loop-end closure note_off behavior remains as intentional delta.
- Updated single-tune loop score image lookup in `gv_draw_timeline_canvas_overlay` to keep primary `playback_to_image` lookup sequence-aligned with non-loop path (removed loop-only nav-index override as primary remap), reducing loop/non-loop sprite identity drift.

Implementation update (2026-07-31, Loop V3 minimal foundation):
- Added new script module `scr_loop_manifest` with `loop_build_manifest(start_ref, end_ref, options)` that returns a canonical Loop V3 manifest containing strict `[start_ms,end_ms)` payload events, explicit boundary cleanup note_off events, minimal loop-time spans/segments metadata, and pass-1 note_on parity assertions against the base-window event slice.
- Wired `scr_button_loop_build_playback_events` to use manifest-driven payload/cleanup generation as the only loop payload path (legacy fallback removed). If manifest is unavailable/invalid, loop payload build aborts instead of executing old loop logic; prefix/spacer/session wiring remains intact for low-churn migration.

### Tune Structure Canonical Model Plan (2026-08-01)

Decision:
- Proceed with a single canonical tune-structure model as shared authority for structure identity, loop boundary ownership, tune-structure tiles, and timeline measure labels.
- Implement on an isolated branch/save first, with feature flags and parity logging before behavior cutover.

Assessment of proposed tweaks:
1. `musical_measure_idx` (musician-friendly numbering)
  - Recommendation: include.
  - Why: separate canonical structural identity from user-facing numbering so UI can remain musical while runtime identity stays stable.
  - Contract: do not use `musical_measure_idx` as a join key for runtime ownership/mapping.

2. Rule: segment-beat-count classification
  - Recommendation: include.
  - Why: this is the minimum explainable rule layer needed to classify edge cases consistently (`full`, `pickup`, `partial`, `rest_only`).
  - Placement: central rule registry/helper module, not in draw or click handlers.

3. `display_row_kind` for tune-structure panel (`full_row`, `pickup_row`)
  - Recommendation: include as a display hint field.
  - Why: keeps display grouping explicit and tweakable without mutating canonical segment identity.
  - Scope: UI/layout only; never a boundary/ownership key.

Model schema v1 (proposed core + display fields):
- `segment_id` (stable canonical id)
- `part`
- `source_measure`
- `canonical_measure_idx` (strict structural progression)
- `musical_measure_idx` (player-facing label index)
- `start_ms`, `end_ms` (half-open)
- `start_beat`, `end_beat`
- `beat_count`
- `classification` (`full`, `pickup`, `partial`, `rest_only`, `transition`)
- `boundary_role` (`normal`, `loop_start_candidate`, `loop_end_candidate`)
- `display_row_kind` (`full_row`, `pickup_row`)
- `display_part_group`, `display_line_group`, `display_col`

Inference rules plan (human-readable + tweakable):
1. Host location:
  - Add a dedicated tune-structure model/rules script pair (builder + rules) so rules are centralized and greppable.
2. Rule format:
  - One rule per function with plain-language header comment and deterministic input/output fields.
  - Rules run in fixed order with explicit priority.
3. Initial rule set:
  - Rule A: derive beat span/count from canonical marker stream and meter fallback.
  - Rule B: classify segment by beat coverage (`pickup`/`partial`/`full`) and content.
  - Rule C: mark `rest_only` when no playable note_on exists in segment channel scope.
  - Rule D: derive `musical_measure_idx` from display policy (preserve musician-friendly numbering).
  - Rule E: derive `display_row_kind` and row/column grouping hints from classification + part/line context.
4. Observability:
  - Add debug export fields: `segment_id`, `classification`, `musical_measure_idx`, `display_row_kind`, rule reason tags.

Staged rollout (isolated branch/save):
1. Stage 0: Safety + instrumentation
  - Create isolated branch/save snapshot.
  - Add feature flag: `timeline_cfg.use_canonical_tune_structure_model` (default false).
  - Add parity logger comparing legacy nav rows vs model rows.

2. Stage 1: Build model only (no UI/runtime behavior changes)
  - Build and cache model in tune bind/preprocess flow.
  - Emit model diagnostics to debug exports.

3. Stage 2: Tune-structure window cutover
  - `gv_draw_tune_structure_panel` reads model-derived display rows.
  - Keep existing visual grouping intent; replace identity source with `segment_id` and model fields.

4. Stage 3: Timeline measure numbering cutover
  - Timeline labels read `musical_measure_idx` from active model context.
  - Runtime ownership remains keyed by canonical fields (`segment_id`, canonical index, time bounds).

5. Stage 4: Validation + default flip
  - Run targeted regressions (including Jig of Slurs boundary cases and repeated pass label stability).
  - Flip feature flag default only after parity and behavior acceptance.

Implementation update (2026-08-01, Stage 0/1 scaffold):
- Added config flags in `gv_ensure_timeline_cfg_defaults()`:
  - `use_canonical_tune_structure_model` (default `false`)
  - `tune_structure_model_build_enabled` (default `true`)
  - `tune_structure_model_parity_log` (default `false`)
- Added additive canonical model builder + rule helpers in `scr_game_viz.gml`:
  - `gv_build_tune_structure_model_from_measure_nav(_measure_nav)`
  - `gv_tune_structure_rule_classify_segment(...)`
  - `gv_tune_structure_rule_musical_measure_idx(...)`
  - `gv_tune_structure_rule_display_row_kind(...)`
- Added parity summary helper + refresh wiring:
  - `gv_tune_structure_build_parity(_measure_nav, _model)`
  - `gv_tune_structure_refresh_model_from_measure_nav(_measure_nav, _reason)`
  - invoked from `gv_measure_nav_apply_to_timeline_state(...)`.
- Added Stage-3 bridge (flag-gated, fallback-safe):
  - `gv_tune_structure_model_resolve_musical_measure_at_time(_time_ms, _fallback_measure)`
  - `gv_draw_structure_row(...)` now uses model-based `musical_measure_idx` only when `use_canonical_tune_structure_model=true`; legacy labels remain default path.
- Added tune-structure panel label bridge (flag-gated):
  - `gv_tune_structure_model_resolve_musical_measure_for_nav_idx(_source_nav_idx, _fallback_measure)`
  - `gv_draw_tune_structure_panel(...)` section labels use model-derived display index when enabled, with legacy fallback.
 - Added Stage-2 tune-structure panel source bridge (flag-gated):
  - `gv_tune_structure_model_build_panel_entries(_fallback_entries)`
  - `gv_draw_tune_structure_panel(...)` now sources tile rows from canonical model segments when enabled, preserving legacy fallback and source nav identity mapping.
 - Activated `display_row_kind` consumption in panel row policy:
  - new cfg `timeline_cfg.tune_structure_show_pickup_rows` (default now `true` in current direction)
  - pickup rows (`display_row_kind=pickup_row` or measure<1) are now shown by default so panel display matches the pickup-aware canonical model.
 - Branch-testing switch: `timeline_cfg.use_canonical_tune_structure_model` default changed to `true` because there is currently no UI control for toggling; fallback-safe read paths remain in place.
 - Highlight consistency update (loop/repeat-safe):
  - tune-structure current-tile detection now prefers source-nav identity by normalized panel time window (with measure fallback), instead of measure-number-only matching.
  - current context resolution in panel now uses `nav_display_ms` normalization path for loop/live-review consistency.
 - Canonical context rollout:
  - added `gv_tune_structure_model_resolve_context_at_time(_time_ms)` to resolve structural context directly from canonical model windows.
  - `gv_resolve_measure_context(_time_ms)` now prefers canonical model context when enabled, then falls back to existing mapper and legacy measure resolution.
 - Canonical window/boundary rollout:
  - added canonical model segment lookup helpers for exact/current and next-segment resolution by structural identity.
  - `map_context_to_window(_measure_ref_key)` now prefers canonical model windows after active loop-session refs and before legacy measure-nav fallback.
  - `gv_loop_resolve_boundary_endpoints(_selected_refs)` now prefers canonical-model next-segment metadata for loop end-boundary identity before raw nav adjacency fallback.
 - Canonical segment window rule upgrade:
  - canonical model segments are no longer plain copies of `measure_nav_entries`; they now carry both timeline windows and ownership windows sourced from `scr_button_build_measure_nav_map_for_ownership(global.playback_events)` when available.
  - canonical window lookup now returns those richer ownership/timeline fields from model segments instead of mirroring `start_ms/end_ms` into every window slot.
 - Internal-pickup loop boundary fix:
  - selected loop refs now treat `start_ms/end_ms` as the envelope of timeline and ownership windows when both exist.
  - loop boundary endpoint resolution now expands first/last selected bounds to include ownership windows when those extend beyond display timeline windows, preventing selected leading/trailing material from being silently dropped.
 - Current cutover status: timeline and tune-structure read bridges are implemented behind `use_canonical_tune_structure_model`; default behavior remains unchanged while model/parity data is populated.

Implementation notes:
- Keep all joining/matching logic canonical (`segment_id`, canonical/time fields).
- Treat `musical_measure_idx` and `display_row_kind` as view-layer metadata.
- This plan is intentionally additive and rollback-safe.

### Canonical Matcher Upgrade (2026-07-03 — in progress)
**Goal**: Replace ad-hoc per-judge matching with a single authoritative event-to-note matcher whose output is consumed by all judges. Motivated by note-by-note walkthrough analysis showing grace-anchor ownership conflicts, strict-window misses on musically correct notes, and red/green contradictions between judges.

**2026-07-04 architectural pivot**: the canonical slot model stays, but the primary matcher is moving away from one whole-tune DP pass. The new target behavior is measure-windowed and target-first: each committed measure is solved with carry-in/carry-out context, note targets are reserved before embellishment-unit assignment, and local crossing/grace-split artifacts are handled before residual DP matching.

**2026-07-04 judge reset decision**: keep only `ms_overlap` and `ms_overlap_uncal` as active production judges. Remove `ms_overlap_emb_window` from active selection, and temporarily blank-slate all other non-overlap judges (`event_match_core`, `note_match`, `on_beat*`) so requirements can be redefined before rebuilding them on top of canonical matcher output.

**Phases**:
1. **Phase 1 — Output schema** *(started)*: Add `confidence`, `pitch_plausible`, `duration_plausible`, `is_noise`, `is_unassigned`, `assignment_margin`, `window_drift_ms`, `pitch_delta`, `envelope_class` to every assignment struct returned by `scoring_event_match_assign_targets`. Additive-only, no behavior change.
2. **Phase 2 — Gesture units**: Add `gesture_id` / `gesture_role` (`"standalone"` | `"embellishment_unit"` | `"target_melody_note"`) to target collection in `scoring_event_match_collect_targets`. Link each embellishment unit to its target melody note by shared expected time and gesture id. Introduce `grace_order_penalty` (default 0, backwards-safe) in `scoring_event_match_pair_cost` to discourage early-onset → target-melody direct assignment when an embellishment slot exists.
3. **Phase 3 — Plausibility checks**: Populate `pitch_plausible`, `duration_plausible`, `is_noise`, `envelope_class`, and `pitch_delta` via shared pair classification and feed plausibility penalties into `scoring_event_match_pair_cost` (`pitch_implausible_penalty`, `duration_implausible_penalty`, `noise_pair_penalty`). Keep `noise_floor_ms` configurable (default 25 ms).
4. **Phase 4 — Observability**: `assignment_margin` (second-best minus best cost per player column), `window_drift_ms` alias, `pitch_delta`. Reassignment reason and state snapshot debug-only behind toggle.
5. **Phase 5 — Judge isolation**: Block judge-side rematching. Wire On Beat and other judges to read canonical assignment output only.
6. **Phase 6 — Validation**: Run acceptance tests A1–E2 using match dump export. Gate on: no grace-anchor swaps in common motifs, stable assignments under small timing drift, no red/green contradictions on musically correct notes.

**Next execution slice**:
1. Add measure-window settings and per-measure ownership/commit model to `scoring_event_match_assign_targets`.
2. Reserve note / target-melody anchors before embellishment assignment, strongly preferring exact-lane anchors over mismatch cascades.
3. Keep residual embellishment matching on local DP inside the measure window.
4. Re-check the Jig of Slurs m3→m4 case: one extra note should be isolated, while the downstream melody targets re-lock instead of chaining mismatches.

**Acceptance test shortlist**: A1 grace-anchor no-swap, A2 early grace stable, B2 correct-pitch early onset still assigned, C1 noise spike flagged, D1 many-to-one handled, E1 judges do not re-run DP.

**Key files**: `scripts/scr_scoring/scr_scoring.gml` (all phases), `scripts/scr_game_viz/scr_game_viz.gml` (judge display reads), `WORKSPACE_MAP.md` (registry updates per function changed).

### Post-Play Judge Assessment and De-scope Proposal (2026-07-23)

Decision intent (requested):
- Keep `ms_overlap` and `ms_overlap_uncal`.
- Keep the modular/extensible judge framework (registry + dispatch + per-judge settings).
- Remove played-to-planned event matching as a runtime/post-play dependency.

Current state assessment:
- Runtime judge execution is already framework-driven (`gv_on_tune_playback_finished` loops enabled registry rows and calls `scoring_run_judge_summary`).
- Dispatch is currently effectively overlap-only for production scoring: `scoring_run_judge_summary` sends `ms_overlap_uncal` to uncal overlap and everything else to calibrated overlap, except `note_match` which still executes event-match internals.
- Event matching code remains large and active in codebase (`scoring_event_match_*`, `scoring_build_event_match_summary`, `scoring_build_note_match_summary`, and On Beat path using event-match assignment).
- Registry still exposes `note_match` as enabled by default; this keeps played-to-planned assignment alive in post-play flows.
- Notebeam review click-focus and match-debug export still depend on assignment maps (`assignment_by_player_span_index`) populated by note/event matching raw payloads.

What removing played-to-planned matching means in practice:
- Remove `note_match` from active registry output (and any production default selection).
- Keep overlap judges as the only executed/visible judges (`ms_overlap`, `ms_overlap_uncal`).
- Preserve framework primitives:
  - judge registry rows with `id/name/enabled/settings`
  - judge normalization and selected-judge persistence
  - `scoring_run_judge_summary` dispatch pattern
  - judge table/detail popup infrastructure
- Gate or remove event-match-only review features:
  - notebeam pair-focus overlay behavior tied to `note_match`
  - selected match debug packet export path
  - popup branches that attempt event-match assignment lookup

Estimated implementation scope:
1. Batch A (low risk, small): registry + settings cleanup
  - Remove `note_match` from `scoring_judge_settings_get_registry` descriptors.
  - Keep compatibility load behavior so persisted `selected_judge_id=note_match` normalizes/falls back to `ms_overlap`.
  - Restrict `scoring_judge_get_setting_defs` to overlap-relevant settings for active judges.
2. Batch B (medium risk): scoring dispatch hardening
  - Ensure `scoring_run_judge_summary` never routes to event-match/note-match/on-beat paths in production mode.
  - Keep functions in file (for future re-introduction) but unreachable from runtime judge loop.
3. Batch C (medium risk): post-play UI behavior cleanup
  - Disable note-match-specific focus mode in notebeam overlay.
  - Make note popup scoring path always use overlap/measure logic for active judges.
  - Hide or disable match-debug export affordance when no event-match raw payload exists.
4. Batch D (optional, later): code archive/delete pass
  - Either keep event-match functions dormant (safer rollback) or move/remove after stability window.

Primary files impacted:
- `scripts/scr_scoring/scr_scoring.gml`
- `scripts/scr_game_viz/scr_game_viz.gml`
- `WORKSPACE_MAP.md` (script-registry rows should reflect active system state after changes)

Risk notes:
- Main regression risk is UI paths expecting assignment maps when selected judge is stale from old settings payloads.
- Secondary risk is hidden coupling in debug/export buttons that assume match payloads exist.
- Scoring correctness risk is low if only overlap judges remain active, because they are already independent of event-match assignment.

Acceptance checks for this de-scope:
- End-of-play runs execute only `ms_overlap` and `ms_overlap_uncal`.
- Judge table shows only these two judges.
- Clicking notes in review still shows stable popup score/details with no assignment-map dependency errors.
- No calls to `scoring_build_event_match_summary` / `scoring_build_note_match_summary` during normal playback-finish scoring path.

Effort estimate:
- Assessment confirms this is a contained de-scope, not a full scoring rewrite.
- Expected effort: ~0.5 to 1.5 implementation sessions, depending on whether Batch D (hard removal) is included.

Implementation update (2026-07-23):
- Batch A complete: active registry now exposes only `ms_overlap` and `ms_overlap_uncal`.
- Batch B complete: runtime judge dispatch is overlap-only; legacy `note_match` / `event_match*` / `on_beat*` ids normalize to overlap.
- Runtime UI hooks complete for de-scope: match-dump button and key-trigger export path are removed from overlap-only mode.
- Documentation sync complete in `WORKSPACE_MAP.md` for updated judge normalization, registry behavior, dispatch behavior, and legacy matcher debug status.
- Legacy matcher functions remain in codebase as dormant helpers for potential future redesign, but are not in the active playback-finish scoring path.

Batch D implementation update (2026-07-23, later):
- Removed dormant gameviz matcher-focused helpers and state paths:
  - deleted `gv_match_debug_get_selected_player_span_index`
  - deleted `gv_get_event_match_raw_for_debug`
  - deleted `gv_export_selected_match_debug_packet`
  - deleted `gv_resolve_event_match_focus_for_player`
  - deleted now-unused `gv_find_planned_span_by_event_id`
- Simplified post-play note click resolution to overlap-based planned-span overlap fallback only.
- Archived non-overlap scorer entry points by converting them to compatibility wrappers that delegate to overlap scoring:
  - `scoring_build_event_match_summary`
  - `scoring_build_note_match_summary`
  - `scoring_build_on_beat_summary`
  - `scoring_build_on_beat_rollup_summary`
- Pruned active scoring metadata surface so settings/profile/display paths are overlap-focused.
- Updated `WORKSPACE_MAP.md` script registry rows to remove deleted helper references and document archive-wrapper behavior.

Loop robustness update (2026-07-24):
- Hardened single-tune loop measure/highlight/image alignment to use loop phase-aware normalization (`phase_start_ms` + steady-state cycle preference) so pickup and spacer settings do not drift the current-measure highlight or score image projection.
- Upgraded tune-structure loop selection identity to part-aware keys (`part:measure`) and nav-index range selection, reducing ambiguity when measure numbering is reused across parts.
- Updated loop playback event windowing/filtering to honor part-aware selected references with backward compatibility for legacy measure-only selections.

Loop behavior contract lock (2026-07-24):
- Loop count semantics: configured count is total passes through the selected loop window (`10` means exactly `10` passes, not `1 + 9`).
- Spacer behavior: when enabled, insert exactly one spacer measure between every pass (never before the first pass and never after the last pass).
- Spacer highlight policy: hide current-measure highlight during spacer windows.
- No-jump behavior: tune plays from start normally, then enters loop window at selected start without beat discontinuity.

Loop architecture phase 1 implementation (2026-07-25):
- Added authoritative `global.timeline_state.loop_session` lifecycle wiring across build, bind/reset, and runtime callback paths.
- `scr_button_loop_build_playback_events` now writes session descriptor fields from normalized part-aware selection refs and resolved loop boundary/duration values.
- `scr_button_reset_loop_state` and `gv_bind_timeline_on_tune_start` now clear/reinitialize `loop_session` so non-loop runs cannot inherit stale loop phase/pass state.
- `script_tune_callback_batched` now advances session runtime state from grouped playback metadata (`loop_iteration`, spacer detection) and marks completion deterministically at tune end.
- Added grouped event metadata (`loop_is_spacer`) in scheduler preprocessing so phase updates are derived from the dispatch stream instead of inferred from UI state.
- Hotfix follow-up: loop payload selection is now strictly time-window based (not re-filtered by measure label) to prevent last-measure truncation on pickup/label-boundary tunes.
- Hotfix follow-up: `gv_get_current_planned_measure` and score-lane loop projection now normalize against `loop_session` pass/spacer cycle semantics (with spacer=no-highlight) instead of relying solely on legacy loop runtime cache.
- Phase 3 slice started: loop score-image fragment lookup now prefers `loop_session.selected_refs[].nav_idx` as canonical fragment identity in single-tune loop mode, replacing pickup/measure-number heuristics in the loop path.

Ownership metadata rollout (2026-07-26, phase 0/1 slice):
- Added event ownership annotation pass (`scr_button_apply_event_ownership_metadata`) during single-tune playback rebuild and loop expansion outputs.
- Ownership fields now include `owner_nav_idx`, owner part/measure/start/end, `boundary_role`, and `exec_rank`.
- Loop payload assembly now uses selected `nav_idx` ownership gating when available: out-of-range structure/note_on events are pruned while note_off events are preserved for release safety.
- Added ownership annotation counters to debug output (`[OWNERSHIP] base ...`, `[OWNERSHIP] loop ...`) for mismatch/fallback auditing.
- Follow-up wiring: `gv_loop_get_selected_measure_refs()` now resolves and returns `nav_idx` from `measure_nav_entries`, enabling the ownership-gated loop filter path during loop build.
- Follow-up wiring: when selected refs include canonical nav bounds (`start_ms`/`end_ms`), loop window start/end now clamp directly to those bounds and disable legacy pre-start selected-measure carry-in, preventing unintended extra-measure duration inflation on non-pickup loops.
- Refinement: canonical loops now re-allow short pre-start carry-in only for ownership-validated selected-nav events near loop start (bounded pickup window), restoring internal-pickup phrasing (e.g., Jig) without reintroducing full extra-measure inflation.
- Follow-up refinement: canonical loops now append a bounded post-end support-tail slice (`support_tail_ms`, matched to pickup lead) for pickup-shaped phrasing, while loop-session exposes `core_pass_duration_ms` so highlight/score projection stays pinned to selected measures during the support tail.
- Root-cause correction: ownership annotation now uses marker-derived measure nav entries with time-window-first owner resolution (measure-label lookup is fallback only). This replaces the temporary last-selected-measure exception and addresses whole-measure misownership under internal pickup structures.
- Namespace alignment fix: `gv_loop_get_selected_measure_refs()` now resolves `nav_idx/start_ms/end_ms` from the same ownership nav map used by loop event ownership annotation, removing cross-namespace index mismatches that could drop full selected measures in loop mode.
- Added deterministic compare tooling: with `global.LOOP_COMPARE_DUMP_ENABLED=true`, `start_play` now exports base and active planned-event snapshots plus per-measure summaries (`loop_compare_events_*.csv`, `loop_compare_summary_*.csv`) for side-by-side loop vs non-loop analysis.

### Loop Architecture Spec (Single-Tune, Robust Baseline)

Objective:
- Replace ad hoc loop-time derivations with one authoritative loop session model consumed by playback, measure highlighting, notebeam, and score-image mapping.

Scope:
- Single-tune mode only (set mode unchanged in this phase).
- Must support all tune meters/time signatures and tunes with both initial and internal pickups.

Authoritative data model (`timeline_state.loop_session`):
- `active: bool`
- `selected_refs: array` ordered by nav sequence: `[{part, measure, nav_idx, start_ms, end_ms}]`
- `start_ms: real` (loop window start)
- `end_ms: real` (loop window end, exclusive)
- `pass_duration_ms: real` (`end_ms - start_ms`)
- `passes_total: real` (configured count)
- `passes_completed: real`
- `spacer_enabled: bool`
- `spacer_duration_ms: real` (exactly one measure duration for loop context)
- `jump_enabled: bool`
- `phase: string` in `{prelude, pass, spacer, complete}`
- `current_pass_index: real` (1-based during pass phase)
- `phase_start_ms: real`
- `phase_end_ms: real`
- `pickup_mode: string` in `{none, initial, internal, mixed}`
- `degraded: bool` (true only if fallback boundary inference was required)

Boundary source-of-truth order:
1. Explicit part+measure boundary markers from playback events.
2. Beat-1 markers if bar markers missing.
3. Existing measure-nav entries.
4. Structural snippet-derived boundaries.

Hard requirements:
- Do not infer loop end from last selected note tail.
- Loop end is boundary of measure immediately after last selected ref in same part context.
- If next-boundary missing, synthesize using resolved measure duration and mark `degraded=true`.
- During active loop runtime, all measure/highlight/image decisions must read from `loop_session`; no parallel recomputation paths.

Boundary ownership semantics (contract):
- Measure ownership is half-open: `[measure_start_ms, next_measure_start_ms)`.
- Loop payload ownership is half-open: `[loop_start_ms, loop_end_ms)`.
- Structure markers are measure-start events and belong to the measure that begins at that timestamp.
- Loop start includes structure + note_on events at `loop_start_ms`.
- Loop end excludes structure/note_on at `loop_end_ms` (those belong to the next pass).
- Loop end may include boundary note_off cleanup at `loop_end_ms` for notes started inside the loop payload, to prevent sustained carry into the next pass.
- Same-timestamp dispatch precedence is: `note_off -> structure(marker) -> note_on`.

Phase semantics:
- `jump=false`: playback starts at tune start (`prelude`), then enters first loop pass at `start_ms`.
- `jump=true`: playback starts directly at first loop pass.
- Pass count is total passes through selected loop window (`passes_total`).
- Spacer (if enabled) occurs between every pass, never before first pass and never after last pass.
- Spacer phase has no active measure highlight and no active score image measure identity.

Rendering/measurement invariants:
- At any runtime instant, expected active measure, tune-structure highlight, and score-image measure id must agree.
- During spacer, expected measure is `-1` (or `0` internal marker), highlight hidden.
- Notebeam, score images, and measure labels must not advance to next pass before selected last measure boundary completes.

Compatibility policy:
- Legacy measure-only loop selections are normalized once to part-aware refs at session build.
- Runtime loop logic uses part-aware refs only.

Instrumentation policy:
- Keep concise debug overlays and logs behind existing logs toggle.
- Required runtime fields in debug output: `phase`, `current_pass_index`, `expected_measure`, `rendered_measure`, `start_ms`, `end_ms`, `spacer_window`.

### Loop Acceptance Matrix (Single-Tune)

Primary reference case:
- Jig of Slurs, select M17-M24, `jump=false`, `spacer=false`.
- Must audibly and visually include measure 24 before every wrap.

Acceptance tests:
1. Selection UX:
- Two-click range selection (start then end) and shift-range both select contiguous loop range correctly.

2. No-jump, no-spacer:
- Prelude plays normally from tune start.
- Loop enters selected first measure at exact boundary.
- Loop wraps only after selected last measure completes.

3. No-jump, spacer-on:
- One spacer measure inserted between every pass.
- Highlight hidden and score image inactive during spacer.
- Next pass starts at selected first measure without tempo/beat discontinuity.

4. Jump, no-spacer:
- Playback begins at first selected measure.
- Pass count still equals configured total passes.

5. Jump, spacer-on:
- Same as above with spacer between every pass.

6. Time-signature coverage:
- Validate at least one tune each from simple meter and compound meter (e.g., 2/4 or 4/4 and 6/8 or 9/8).

7. Pickup coverage:
- Tune with initial pickup only.
- Tune with internal pickup(s) only.
- Tune with both initial and internal pickups.

### Loop Rebuild Plan v2 (2026-07-26, approved direction)

Decision summary (locked):
- Selection source of truth is UI-selected part-aware measure refs (future extension may allow beat-range targeting).
- Loop window is half-open: include events where `time >= start_ms` and `time < end_ms`.
- Closure rule: include all `note_off` events at `time == end_ms` as loop-closure events for the finishing pass (do not gate by label/owner_measure at boundary).
- Spacer mode is metronome-only.
- Scoring/review target is per-pass, per-measure planned-vs-played analysis.
- Schema bump is allowed.
- Rollout mode is immediate replacement with cleanup (no long-lived legacy fork).
- Scope lock: measure-only selection for this rebuild; beat-range targeting is deferred.
- Boundary safety invariant: at each loop wrap, emit note-off cleanup for any still-active non-metronome notes before next-pass note_on at the same timestamp.

Rebuild objective:
- Make single-tune loop playback use the same canonical logic path as non-loop tune play and set play.
- Eliminate loop-only reinterpretation of measure ownership and pickup behavior.
- Produce an explicit repeated planned-event array for loop runtime and downstream review/judge features.

Authoritative architecture:
1. Canonical source:
- Base planned events from existing preprocess+tune pipeline remain authoritative musical truth.
- Canonical measure/nav map used by non-loop and set modes is reused without relabel/reindex in loop build.

2. Loop transform (new):
- Build loop output by deterministic expansion of canonical in-window events across passes.
- Do not recompute measure identity from labels during expansion.
- Preserve canonical identity fields on every expanded event.

3. Runtime products (single source):
- `global.playback_events_active`: repeated loop-planned event array (actual dispatch input).
- `global.timeline_state.loop_session`: loop runtime state descriptor.
- `global.timeline_state.loop_pass_manifest`: one row per pass with expected counts/times.

4. Review/judge readiness:
- Keep per-event canonical and loop-projection identity so each played event can be evaluated by pass and measure.
- Planned-vs-played views can page by pass and then by measure without re-deriving ownership.

New/updated schema fields:
- Event identity:
  - `canonical_event_id`
  - `canonical_time_ms`
  - `canonical_part`
  - `canonical_measure`
- Loop projection:
  - `loop_pass_index`
  - `loop_pass_time_ms`
  - `loop_cycle_time_ms`
  - `loop_phase` (`pass` or `spacer`)
  - `loop_is_closure_boundary` (for explicit `time == end_ms` note_off inclusion)
- Session/manifest:
  - `loop_pass_manifest[] = {pass_index, pass_start_ms, pass_end_ms, selected_start_ms, selected_end_ms, expected_note_on, expected_note_off, expected_marker}`

Implementation phases:
1. Phase A - Feature freeze and cleanup boundary:
- Stop adding behavioral tweaks to legacy loop builder.
- Keep compare exports as acceptance instrumentation only.

2. Phase B - Canonical loop transform builder:
- Add a new loop expansion function that consumes canonical selected refs + base events and emits repeated planned events.
- Apply half-open inclusion + explicit closure-note_off rule exactly once in this builder.
- Spacer injection is metronome-only and explicit in event metadata.

3. Phase C - Runtime binding replacement:
- Route single-tune loop playback to the new expanded array.
- Keep scheduler/callback engine unchanged aside from data source binding.

4. Phase D - Measure/UI unification:
- Current-measure indicator, structure highlight, and score projection all read the same pass-local measure identity from the expanded event/nav model.
- Remove legacy parallel recomputation branches in loop visualization path.

5. Phase E - Review/judge enablement:
- Add pass/measure indexed planned slices for post-play analysis.
- Keep per-pass/per-measure hooks for future loop judging.

Acceptance gates (must pass before completion):
1. Pass-1 parity:
- Loop pass 1 selected-window content must match canonical selected window (counts, ordering, timing) except allowed closure-note_off at `end_ms`.

2. No full-measure loss:
- Selected terminal measure (e.g., Jig m24 case) must never disappear in audio or metronome output.

3. Measure identity consistency:
- Scheduler expected measure, current-measure indicator, and score fragment identity agree at runtime.

4. Spacer correctness:
- Spacer contains only metronome events and no false measure highlight.

5. Cross-mode consistency:
- Internal pickup behavior in loop mode matches the canonical behavior observed in non-loop and set modes.

Code removal policy after switchover:
- Delete legacy loop-only ownership/pruning branches once gates pass.
- Keep compare tooling and pass manifest export for ongoing regression detection.

8. Boundary coverage:
- Selection fully within a part.
- Selection crossing phrase boundaries.
- Selection ending near tune end.

9. Post-play integrity:
- Loop score window available after loop completion.
- Iteration rows match configured pass semantics.
- Post-play timeline/notebeam reflects final pass state.

Pass/fail gate:
- No off-by-one warnings in accepted runs.
- No selected-last-measure truncation.
- No skipped measure labels within selected range.
- Beat continuity preserved across all wraps and spacer transitions.

### Runtime Paths Simplification (2026-05-30)
- Added split-root path model in `scr_tune_library`:
  - `scr_data_paths_get_user_data_root()` now defines writable runtime root (sets/config/debug/performances).
  - `scr_data_paths_get_content_root()` resolves tune content root (override + AUTO candidates).
- `scr_data_paths_get_category_root("tunes")` now routes to content root; other categories route to user-data root.
- Runtime path config now prefers canonical runtime file first (`working_directory + datafiles/config/runtime_paths.json`) with legacy files as fallback-only reads.
- Saving runtime path config now writes canonical runtime file only.
- Settings UI labels/messages were updated so "data root" controls tune content root semantics.
- Goal: keep compiler testing and packaged exe behavior aligned while preserving writable runtime data paths.

### Compact Performance Run Summaries (2026-05-30)
- Added automatic post-run summary append at cleanup (`tune_cleanup_after_finish`) after jitter snapshot capture.
- New output file: `datafiles/performances/run_summaries.jsonl` (one JSON object per run).
- Summary fields include: `play_id`, mode/title, elapsed, groups/events totals, scheduler spike count, and jitter summaries (`scheduler_late_ms`, `controller_step_interval_ms`, `midi_process_ms`, `draw_ms`).
- Purpose: remove routine dependency on manual PowerShell parsing for quick performance validation.
- UI refinement: performance detail popup now replaces the notebeam judge panel while open (single panel at a time), giving expanded room for full metric lines and reducing overlap with judge/detail views.

### Score Image A/B Checkpoint (2026-06-01)
- Verified the authoritative runtime artifacts live under the user AppData path, not the project-local `datafiles` tree:
  - `C:\Users\xian\AppData\Local\Silly_Wizard\datafiles\performances`
  - `C:\Users\xian\AppData\Local\Silly_Wizard\datafiles\debug\perf_benchmark.log`
- Completed a matched `Jig of Slurs` A/B check at `90 BPM`, `grace 30 ms`:
  - score image off: `JigofSlurs_20260601-223349_90_0_30`
  - score image on: `JigofSlurs_20260601-223737_90_0_30`
- Result: no correctness regression with score image enabled.
  - Both runs exported complete game/player streams and produced populated summary/scoring data.
  - Off run: `624` player rows, `627` game rows, `297` player spans, score `74.760`.
  - On run: `634` player rows, `627` game rows, `304` player spans, score `76.369`.
- Runtime interpretation:
  - In-play `draw_ms`, `midi_process_ms`, and scheduler metrics stayed in the same general range with score image on vs off.
  - Repeated post-stop controller interval spikes still occur in both modes (roughly `603-609 ms` max), so the remaining measurable issue appears to be cleanup/export/stop-path work rather than score-image draw cost during active playback.
- Resume-next plan:
  - Start with three more score-image A/B pairs on different tune types.
  - Keep settings matched within each pair and compare AppData summaries plus perf log slices after each pair.
  - Suggested tune-type coverage:
    - a march
    - a strathspey or reel
    - a tune with more structural complexity (pickup/repeats/transition-heavy if available)

### Priority Update (2026-06-02)
- Based on additional A/B runs (Jig of Slurs, Strathann Reel, Simon Fraser medley), score-image ON remains correctness-safe but tends to show worse in-play controller/scheduler cadence than score-image OFF.
- Re-prioritize work toward active-playback responsiveness first.
- Treat post-play spike reduction as secondary quality work (nice-to-have), not a release-blocking optimization target.
- Next implementation focus:
  - reduce in-play score-image update work while preserving visual continuity;
  - keep draw cost low and narrow ON-vs-OFF controller/scheduler gaps;

### Viewport Window Constraint Simplification (2026-06-22)
- Finalized notebeam window design: lookback (`time_behind_ms`) is now **internally locked to exactly 0.5 × lookahead** (`time_ahead_ms`).
- User-facing control simplified to single ahead-adjustable value (two button rows: ±50 ms, ±500 ms).
- Behind button handler, UI row, and room wiring removed; behind value computed on-demand in:
  - `scr_button_scripts::scr_viewport_ahead_change()` (config updates)
  - `scr_game_viz::gv_notebeam_sync_window_from_cfg()` (runtime sync)
- Rationale: reduces UI cognitive load, ensures visually stable window layout during playback.
- Status: working and validated; commit 4378db2 saved checkpoint.
  - keep export/scoring correctness checks in place after each change.
- Implementation started (2026-06-02): reduced score-off hot-path overhead by caching calibration script indices/existence checks and frame-stable flags in `obj_game_controller` Begin Step and `MIDI_process_messages()` (removed repeated per-frame/per-message `asset_get_index`/`script_exists` calls).

### Score Lane Prepwork Slice (2026-06-06)
- Applied a safe first implementation slice toward score-lane precompute architecture.
- Zoom lock during active playback:
  - `gv_notebeam_zoom_by_steps()` now rejects zoom changes while live playback is active.
  - `scr_notebeam_zoom_change()` now also guards at button-handler level and logs the lock decision.
- Render-plan scaffolding added at bind time:
  - `gv_bind_timeline_on_tune_start()` now initializes `timeline_state.score_render_plan` with pending status metadata.
  - Added `timeline_state.score_render_plan_needs_rebuild` and `timeline_state.score_render_plan_pending_reason` flags.
- Segment-change invalidation hooks added:
  - `gv_timeline_step_tick()` marks score render plan pending on set active-segment transitions.
  - `gv_sync_now_line_display()` mirrors the same invalidation on sync-path segment jumps.
- Loop toggle integration:
  - `scr_loop_mode_toggle()` now marks score render plan pending on ON/OFF transitions.
  - Loop toggle also primes `timeline_state.loop_runtime_cache` from `playback_events_active` when available.
- No draw-path behavior swap yet: runtime still uses existing score rendering path; this slice is scaffolding/invalidation only to reduce regression risk before plan-consumption refactor.

### Score Lane Plan Consumption Slice (2026-06-06 follow-up)
- Added guarded score-plan consumption in `gv_draw_timeline_canvas_overlay`:
  - when `timeline_state.score_render_plan.valid` is true and mode/loop/event-count checks match, score lane now reuses precomputed `items` + `fallback_measure_ms` instead of rebuilding measure starts.
  - preserves full fallback to existing runtime construction logic when plan is missing/stale.
- Added draw-time persistence of rebuilt plan:
  - after a fallback rebuild succeeds (`_nm > 0`), overlay now stores plan payload back to `timeline_state.score_render_plan` and clears pending rebuild flags.
- Added zoom-change invalidation:
  - successful `gv_notebeam_zoom_by_steps` changes now mark score render plan pending (`reason="zoom_change"`) and clear single-tune score layout cache.
- Scope intentionally unchanged:
  - sprite selection/mapping rules, transition override handling, loop projection math, and score draw primitives remain unchanged in this slice.

### Score Plan Instrumentation Slice (2026-06-06)
- Added score-render-plan debug config defaults in `gv_ensure_timeline_cfg_defaults`:
  - `score_render_plan_debug_log` (default `false`)
  - `score_render_plan_debug_log_interval_ms` (default `2000`)
- Added per-run plan stats struct initialized at bind:
  - `timeline_state.score_render_plan_stats = {hits, misses, builds, invalidations, last_log_ms, last_reason}`
- Wired invalidation counters/reason updates into current invalidation points:
  - segment transition invalidations (`gv_timeline_step_tick`, `gv_sync_now_line_display`)
  - zoom-change invalidation (`gv_notebeam_zoom_by_steps`)
  - loop-mode toggle invalidation (`scr_loop_mode_toggle`)
- Added runtime counters in score overlay:
  - increment `hits` on guarded plan reuse
  - increment `misses` when overlay falls back to rebuild path
  - increment `builds` when fallback path persists a fresh plan
- Added optional periodic debug log line when enabled:
  - `[SCORE_PLAN] hit=.. miss=.. build=.. inval=.. plan_hit=.. layout_hit=.. pending=.. reason=.. mode=.. loop=..`
  - intended for quick A/B verification that plan reuse is active and stable.

### Score Plan File-Backed Diagnostics (2026-06-06)
- Updated score-plan instrumentation in `gv_draw_timeline_canvas_overlay` to append `[SCORE_PLAN]` lines through `diag_log_append_line(..., "perf_benchmark.log", ...)`.
- Result: score-plan reuse/build counters are now persisted in the same runtime JSONL perf stream used for normal log pulls, instead of Output-only visibility.
- Logging cadence remains throttled by `score_render_plan_debug_log_interval_ms` and gated by `score_render_plan_debug_log` to avoid hot-path overhead.

### Score Plan Bind-Time Prebuild (2026-06-06)
- Added `gv_score_plan_prebuild_single_tune(_planned_events)` in `scr_game_viz.gml` and invoke it from `gv_bind_timeline_on_tune_start` for single-tune, non-loop runs.
- Prebuild path now computes and persists `timeline_state.score_render_plan` (`valid=true`, `reason="bind_prebuild"`) before first overlay draw, while leaving draw-time fallback rebuild unchanged for safety.
- Expected runtime effect: reduce first-frame score-plan miss/build churn in tune mode; SCORE_PLAN logs should now typically start with ready-state reuse after bind.

### Score Draw Sub-Phase Instrumentation (2026-06-06)
- Added throttled sampled `[SCORE_DRAW_PHASE]` diagnostics in `gv_draw_timeline_canvas_overlay` (guarded by `score_render_plan_debug_log` and same debug interval).
- Each sampled line appends to `perf_benchmark.log` via `perf_diag_emit` and reports:
  - `prep_ms` (pre-loop setup work)
  - `filter_ms` (loop/map/filter work excluding draw calls)
  - `draw_ms` (sprite/anchor draw work)
  - `loop_ms`, `views`, `nm`, mode/loop context
- Purpose: isolate where score-image ON overhead is coming from before deciding between runtime loop optimization vs upstream image regeneration changes.

### Score Lane Debug Prep-Path Throttle (2026-06-06)
- Reduced per-frame prep overhead in `gv_draw_timeline_canvas_overlay` by evaluating score-lane debug string/file setup only on its 1s emit cadence.
- `score_lane_debug` run-key/file-reset checks and per-view debug string assembly now execute only when `_score_debug_collect` is true, instead of every frame.
- Intent: lower ON-mode overhead while preserving existing debug visibility and file logging semantics.

### Score-Off Optimization Plan (2026-06-02 evening)
- Current reading from the clean score-off medley runs: draw cost is already negligible, so further gains are more likely to come from controller-step work than from score rendering.
- Optimization target order for score-image OFF runs:
  1. `MIDI_process_messages()` in `scr_MIDI.gml`
  2. `script_tune_callback_batched()` in `scr_tune_scripts.gml`
  3. `tune_scheduler_process_deferred()` and `obj_game_controller` Step housekeeping

- Hypothesis:
  - Remaining in-play cadence cost is coming from repeated per-message field extraction / branching on the player-input path and repeated per-event struct/global work on the scheduler callback path.
  - In score-off mode, any measurable controller gain now needs to come from reducing CPU work in those paths, not from further draw changes.

- Proposed next pass:
  1. Baseline by controller phase, not just whole-frame summaries.
    - Use existing `controller_phase_ms` logs (`scheduler_tick`, `timeline_tick`, `deferred_tick`) on one clean score-off run to confirm which phase still dominates when score images are off.
    - Treat this as the gate before editing so the next change lands on the controlling slice.
  2. Tighten `MIDI_process_messages()` hot path.
    - Add an immediate fast exit when `midi_input_message_count(...) <= 0`.
    - Hoist remaining stable globals/flags so they are resolved once per frame, not inside the message loop.
    - Collapse repeated `midi_input_message_byte(...)` calls so each byte is fetched once.
    - Re-check whether current-note UI, MIDI thru, and calibration hooks can be skipped earlier for the common non-calibration path.
  3. Reduce callback-loop overhead in `script_tune_callback_batched()`.
    - Hoist stable values (`METRONOME_CONFIG.channel`, runtime-capture enabled, legacy-history fallback, timeline offsets) outside the per-event loop.
    - Replace repeated `struct_exists` / `variable_struct_exists` probes inside the event loop where a single precomputed local or normalized event shape would do.
    - Check whether note/panel deferred payloads can be made smaller or emitted only for the UI features that are actually enabled.
  4. Trim deferred-queue/controller maintenance cost.
    - Review whether `tune_scheduler_process_deferred()` queue compaction is causing avoidable array-copy churn during active playback.
    - If so, switch to a cheaper queue discipline before doing any broader scheduler rewrite.
    - Re-check `gv_timeline_step_tick()` cost in score-off mode; if it is still non-trivial, look for cadence throttling or cheaper no-score-image behavior there.
  5. Validate after each small edit.
    - Prefer one focused change at a time, then one clean score-off medley rerun.
    - Compare `controller_step_interval_ms`, `scheduler_late_ms`, `midi_process_ms`, and `controller_phase_ms` rather than relying on filename config labels.

- Practical edit order for tomorrow:
  - First inspect a clean score-off run for `controller_phase_ms` dominance.
  - If `midi_process_ms` or input-heavy controller work still stands out, do the `MIDI_process_messages()` pass first.
  - If scheduler group processing is the larger contributor, do the `script_tune_callback_batched()` hoist/normalization pass first.
  - Leave post-play cleanup spikes for later unless they begin to affect active-playback cadence.

### Scheduler/Controller Optimization Kickoff (2026-06-04)
- Scope reviewed:
  - controller Step owner path in `obj_game_controller/Step_0.gml` (`scheduler_tick`, `timeline_tick`, `deferred_tick`)
  - Begin Step MIDI polling path in `obj_game_controller/Step_1.gml`
  - scheduler pump / callback path in `scr_tune_scripts.gml`
  - timeline tick ownership in `scr_game_viz.gml`
  - additional Step events (`obj_field_base`, `obj_tune_picker`) for structural overhead

- Immediate structural findings:
  - Timeline tick had two call sites (controller Step owner + draw fallback), with de-dup guard via `TIMELINE_STEP_LAST_MS` but still avoidable fallback call overhead.
  - Deferred queue compaction copied arrays once `head >= 64`, which can create avoidable copy churn under heavy deferred workloads.
  - Controller Step still carries dev-only keyboard shortcuts and layer lookups each frame; this is a secondary cleanup candidate.
  - Recent perf tail did not include `controller_phase_ms` lines, so detailed phase logging appears disabled in those sampled runs.

- Changes applied in this kickoff:
  1. `scr_game_viz.gml`: `gv_draw_timeline_canvas` fallback tick now runs only when controller owner is unavailable (`global.ID_game_handler` missing/non-instance).
  2. `scr_tune_scripts.gml`: deferred compaction threshold changed from `head >= 64` to `head >= 256 && head * 2 >= qn` to reduce array-copy frequency while keeping queue growth bounded.

- Next pass targets:
  1. Re-enable/confirm `controller_phase_ms` diagnostics for one clean score-off run, then pick dominant slice first.
  2. Hoist invariants in `script_tune_callback_batched()` (metronome channel, capture flags, offset reads) out of per-event loop.
  3. Tighten `MIDI_process_messages()` fast-path branching and per-message byte fetch overhead.
  4. Optionally gate dev hotkeys in controller Step behind explicit dev flag to remove always-on per-step checks.

- Architecture note for future MIDI -> audio-event migration:
  - Keep scheduler dispatch source-agnostic: one due-group scheduler, pluggable output sinks (MIDI send sink, audio event sink).
  - Minimize sink-side side effects in scheduler loop (UI/deferred/logging should remain optional/lightweight).

### Checkpoint Save (2026-06-05)
- User request context:
  - Several `Jig of Slurs` runs were executed with score image ON.
  - The most recent run was `G4 Medley` with score image OFF.

- Current assessment snapshot:
  - Latest medley score-off summary: `SimonFraserUniversityPipeBand_20260604-211327_75_2_30`.
  - Run looked mostly clean for scheduler/controller cadence (`scheduler_late_ms p95` and `controller_step_interval_ms p95` in expected low range), with one notable outlier area in `midi_process_ms` (elevated p95/max relative to other slices).
  - Score image relationship clarification:
    - score-image rendering runs in draw/overlay (`gv_draw_timeline_canvas_overlay`) and not directly inside controller scheduler step functions.
    - controller still pays timeline maintenance every frame via `gv_timeline_step_tick` (`timeline_tick` phase), so score-image ON can still affect controller/scheduler indirectly via overall frame contention.

- Pathing/runtime incident captured during this thread:
  - Symptom: sets listed but tunes missing; set preprocess failed to open tune JSON paths.
  - Root cause pattern: empty AppData `tune_library.json` overshadowed project content root after runtime/runner behavior drift, plus legacy set tune filename forms needed stronger canonicalization.
  - Fixes landed:
    - content root selection now prefers roots with actual tune content before fallback.
    - set tune path resolver now normalizes legacy `datafiles/tunes/...` / `tunes/...` paths to canonical `scr_data_paths_get_category_root("tunes")`.

- Next steps when resuming this thread:
  1. Add timeline-step sub-phase diagnostics (playhead core vs pan/input vs segment/nav sync) to quantify controller `timeline_tick` cost independent of draw.
  2. Run one matched medley pair (score ON then OFF) with sub-phase diagnostics enabled to separate indirect frame contention from true step-path cost.
  3. Execute the next hot-path pass in `MIDI_process_messages()` (fast exit + per-message byte/branch reductions), then re-run medley OFF.
  4. If `timeline_tick` remains non-trivial, gate non-essential review/pan input work while live playback is active.

### During-Play Stream/Logging Restructure Plan (2026-06-01)
Goal:
- Reduce active-playback work on the player MIDI path, planned-event path, and timeline/time-event path without losing existing judge behavior.
- Keep performance logging available, but make it easy to disable and cheap when enabled.
- Remove unnecessary during-play payload construction and file I/O before making broader scheduler/timeline changes.

Constraints:
- Preserve existing judge/export behavior during the transition.
- Do not add a new lightweight checkpoint system in this pass; streamline existing runtime work first.
- Prefer compatibility layers over judge rewrites.
- Keep the default runtime posture lightweight for active playback: preserve in-memory summary sampling for post-play score/benchmark exports, but keep longform perf logging disabled by default unless a manual run specifically needs file/output traces.

Observed current-state issues:
- Runtime perf logging is not post-play only; multiple `[RT_BUDGET]` and `[SCHED_SPIKE]` writes happen during playback.
- `perf_diag_emit()` and `diag_log_append_line()` write JSONL records immediately, and rollover checks currently read the log file on append.
- Player MIDI currently builds rich `EVENT_HISTORY` structs directly in `MIDI_process_messages()`.
- Planned events enqueue deferred `history_event` items, and the deferred queue later builds another rich `EVENT_HISTORY` struct during play.
- Existing exports and some scoring/history paths still expect the legacy unified `EVENT_HISTORY` shape.

Phased implementation plan:
1. Runtime logging controls and hot-path I/O reduction
  - Introduce a single explicit runtime logging mode/config that separates:
    - perf diagnostics on/off
    - event-history capture on/off
    - auto-export on/off
  - Move log rollover work out of the append hot path.
  - Keep default behavior equivalent to current behavior until validation is complete.

2. Preserve judge compatibility with a reconstruction layer
  - Keep legacy `EVENT_HISTORY` available to current judges/exports.
  - Stop treating rich legacy structs as the primary runtime storage format.
  - Build the legacy shape from minimal runtime stores when export/scoring/judge entry points need it.

3. Minimize player runtime records
  - During play, keep only fields that cannot be reconstructed later:
    - event_type
    - timestamp_ms
    - note_midi
    - channel
    - velocity
    - loop_iteration
  - Defer canonical note text, offsets, target times, and other export-only fields until reconstruction/export.

4. Minimize planned-event runtime records
  - During play, keep only:
    - event_id
    - actual_time_ms
    - loop_iteration
  - Reconstruct planned/expected timing from the already-prepared playback event table for that run, not from raw tune source files.

5. Remove planned-event history work from the deferred queue
  - Keep deferred queue responsibility limited to UI-facing work:
    - note panel updates
    - beat markers
    - current-note display
  - Remove `history_event` as a normal deferred workload once the minimal planned-event store exists.

6. Consolidate runtime performance diagnostics
  - Replace many per-window perf log lines with one consolidated runtime summary line per interval.
  - Replace repeated spike lines with an aggregated spike summary for the same interval.
  - Keep compact post-play summaries (`run_summaries.jsonl`) because they are already low-cost and useful.

7. Re-benchmark after logging reduction
  - Re-measure player responsiveness and scheduler/timeline behavior after runtime logging and payload costs are reduced.
  - Only then decide how much of the remaining issue is true timeline/controller work versus instrumentation overhead.

Execution order:
- Phase 1: unify runtime logging controls and remove hot-path rollover/file-churn.
- Phase 2: add minimal runtime player/planned stores plus compatibility builder for legacy `EVENT_HISTORY`.
- Phase 3: switch exports/judges to consume the compatibility builder.
- Phase 4: stop rich in-play `event_history_add()` writes on player/planned hot paths once compatibility consumers are switched.

Implementation progress:
- Phase 1 started: `diag_log_rotate_if_needed()` now throttles rollover checks, `perf_diag_emit()` respects `global.RT_BUDGET_DIAG_ENABLED`, and the Logs toggle now drives runtime perf diagnostics.
- Phase 2 started: added minimal runtime sidecar stores for player/planned events in `scr_event_log.gml`, wired capture from `MIDI_process_messages()` and planned deferred `history_event` handling, and added `event_history_build_from_runtime()` as the compatibility reconstruction entry point.
- Phase 3 started: export CSV, summary export, loop-session export, tune-history indexing, and loop-iteration scoring now read from `event_history_get_effective_events()` instead of the live legacy history array.
- Phase 4 started: rich in-play `event_history_add()` writes on the player/planned hot paths now only run as a fallback when `global.EVENT_RUNTIME_CAPTURE_ENABLED` is false.
- Phase 5 started: planned-event history capture now happens inline in `script_tune_callback_batched()` and `history_event` is no longer a normal deferred-queue workload; deferred queue responsibility is back to UI-facing work only.
- Phase 4: remove rich in-play `event_history_add()` usage from player and planned streams.
- Phase 5: consolidate perf diagnostics.
- Phase 6: rerun benchmarks with timeline on/off and judge validation.

Validation requirements:
- Judge outputs must remain unchanged for the same run data.
- Exported summary/CSV behavior must remain functionally equivalent after reconstruction.
- Player note responsiveness must not regress during the transition.
- Benchmark runs should compare logging-on vs logging-off overhead explicitly.

Implementation kickoff (2026-06-01):
- Phase 1 started with a hot-path logging fix in `diag_log_rotate_if_needed()`: rollover checks are now throttled per log path instead of counting file lines on every append.
- Intent: reduce runtime file I/O overhead during active playback while preserving the existing logging format and rollover behavior.

### Calibration Phase 1 Rollback & Stabilization (2026-05-17)
**Status**: ✅ Complete — Game fully playable with multi-tune sets.

**What was removed:**
- All Phase 1 dual-probe timing calibration logic (click/visual/balanced modes)
- Calibration workflow UI elements and measurement windows
- MIDI tap logging for calibration probes
- Post-playback calibration probes (`timing_calibration_probe_from_current_run()`)
- Draft offset preparation and session acceptance flows

**What was fixed:**
- Removed dead code reading `prof.mode` from saved profiles (caused crash on load)
  - Old profiles still load correctly; `mode` field ignored since calibration disabled
  - Applied principle: **fix root cause (don't need mode), not fallback masking**

**Current state:**
- Timing offsets (audio/visual/input/scoring) persist and load correctly
- Per-device profile storage works (without mode tracking)
- Baseline stable for single-tune and multi-tune set playback
- Ready for manual offset UI or redesigned calibration (Phase 2)

**Process lesson learned:**
- Isolated experimental code was **not** isolated — calibration touched core timing paths
- Need feature-flagging / separate branches for risky rewrites
- All changes must compile cleanly before commit (avoid "works on my machine" dead code)
- See "Development Workflow Hardening" section below for future guidelines

### Loop Runtime Precompute Pass (2026-05-12)
- Added one-time loop runtime cache build in `scr_game_viz` (`gv_build_loop_runtime_cache`) to precompute:
  - loop iteration anchors (`iter1_start_ms`, `iter2_start_ms`, `loop_cycle_ms`)
  - pickup-aligned per-measure starts for a single loop cycle
  - fallback measure duration for score-lane span closure
- Wired cache creation into timeline bind (`gv_bind_timeline_on_tune_start`) for single-tune loop runtime.
- Replaced per-frame loop cycle scans in:
  - current-measure resolver (`gv_get_current_planned_measure`)
  - score-lane draw playhead normalization (`gv_draw_timeline_canvas_overlay`)
- In score-lane draw, use precomputed measure starts when loop cache is valid; keep legacy runtime scan as fallback only.
- Loop reset now clears cached loop runtime data (`scr_button_reset_loop_state`) to avoid stale cross-run timing.

Validation targets:
- Aros Park loop with internal pickup at loop start: no stretched pickup image and stable playhead wrap.
- No behavior change to repeat count, blank measure insertion, or jump-to-selection semantics.

### Working Plan: Scheduler/Controller Jitter + Score Image Layout (2026-05-28)

Goal:
- Reduce `scheduler_late_ms` and `controller_step_interval_ms` by removing avoidable live timeline work.
- Treat score image stretch/placement as the primary rendering hotspot in that path.

Plan:
1. Confirm the cost split
  - Recheck active-playback timing for scheduler, controller step, and timeline draw.
  - Keep cleanup/export spikes separate from the playback baseline.

2. Precompute score image layout
  - Move stable score-image placement math out of the frame loop.
  - Cache per-segment measure positions, widths, and clip bounds where possible.

3. Snap zoom to presets
  - Limit notebeam zoom to a fixed set of levels instead of a continuous range.
  - Use each zoom preset as a cache key for layout and placement tables.

4. Keep live work minimal
  - Leave playhead-relative offsets and current segment selection live.
  - Preserve pickup handling, measure numbering, and set-mode behavior.

5. Validate against playback metrics
  - Compare before/after active-playback runs for `scheduler_late_ms` and `controller_step_interval_ms`.
  - Accept the change only if layout simplification improves timing without visual regressions.

Success criteria:
- Score-image layout uses cached geometry whenever the preset zoom and segment are unchanged.
- Active playback remains visually correct for pickups, transitions, and set segments.
- Scheduler/controller jitter improves or stays flat under the same tune and driver conditions.

Progress update (2026-05-28, continued):
- Implemented single-tune score-lane layout caching in `gv_draw_timeline_canvas_overlay` keyed by zoom/window/event/map/duration state to avoid rebuilding measure-start layout every frame.
- Added cache reset on timeline bind (`gv_bind_timeline_on_tune_start`) to prevent cross-run stale layout reuse.
- Follow-up visual stabilization: added render-only score-lane monotonic playhead clamp (configurable) so tiny backward timing corrections do not produce 1px reverse image jumps.
- Tightened the monotonic clamp after QA feedback: default backstep hold window increased to 250 ms (reset 250 ms) so moderate scheduler corrections are also visually held.
- Log comparison (play_id 30923 -> 27389) showed no improvement in visual symptom and worse scheduler/controller envelope in the latest run, indicating the artifact is likely not just tiny playhead backsteps.
- Adjusted score-lane draw to disable pixel snapping by default (`score_lane_snap_pixels=false`) so clip rounding does not introduce 1px back-forth jitter at measure boundaries.
- Latest rerun (same issue reported) confirms the symptom persists even with subpixel snapping and monotonic clamp changes.
- Added targeted score-lane jitter diagnostics that emit `[SCORE_JITTER]` entries when playhead advances but sampled score image X moves backward beyond threshold; writes to `score_lane_jitter.log` for direct correlation with visual artifacts.
- Rerouted `[SCORE_JITTER]` diagnostics to `perf_diag_emit(...)` so events are guaranteed to land in `perf_benchmark.log` (same channel as RT_BUDGET), avoiding path ambiguity from runtime working directory differences.
- Fixed jitter detector direction check: it was incorrectly looking for forward X movement (`dx > threshold`) instead of backward movement (`dx < -threshold`), which explains missing events despite visible backsteps.
- New run captured `[SCORE_JITTER]`, but it fired continuously during normal lane drift; refined detector to learn baseline drift direction after warmup and only emit on sign reversals above threshold.
- Reversal-only run produced no events; applied direct render stabilization by snapping near-boundary clip edges with a small epsilon and clamping near-zero/near-full source part bounds to reduce seam toggle backsteps (symptom cadence matched boundary crossings).
- Latest run still showed no reversal events; added seam continuity snapping between adjacent measures (per projection band `k`) so `_px1` inherits prior measure `_px2` when boundary times are contiguous and pixel delta is tiny, eliminating 1px boundary oscillation sources.
- User clarified jitter magnitude is uncertain (not necessarily 1px). Expanded diagnostics to emit `[SCORE_JUMP]` for abrupt per-frame delta changes (`ddx`) with boundary proximity context (`near_boundary`, `dist_start`, `dist_end`) so seam-vs-nonseam cause can be determined from logs without fixed-pixel assumptions.
- Latest run showed `[SCORE_JUMP]` only during startup and not near boundaries, indicating left-edge proxy sampling noise. Added now-line-relative telemetry `[SCORE_NOW_JUMP]` (source-space dx/ddx at the fixed now-line intersection) to directly measure the visual stream the player perceives, with backward/same-sprite and boundary context.
- User reported visuals looked worse after instrumentation phase. Set `score_lane_jitter_diag_enabled`, `score_lane_jump_diag_enabled`, and `score_lane_now_jump_diag_enabled` defaults to `false` and disabled seam-snap experiment by default to restore a low-overhead baseline before further visual tuning.
- Applied score-lane-only forward spike limiter on render playhead: keep monotonic backstep hold, but cap large forward `playhead_ms` jumps per draw using elapsed wall-clock (`current_time`) budget. This should hide scheduler/step burst jitter in score image motion without changing beat lane timing.
- Root-cause fix confirmed by playback test: map score-lane timing to exported per-image content window (`content_left_px`/`content_right_px`) instead of the full sprite width. This removed the apparent traveling jump and improved image presentation, indicating variable whitespace/content bounds across measures were causing the discontinuity.
- Cleanup pass removed the temporary jitter diagnostics, seam snapping, and score-lane playhead smoothing experiments from runtime flow so the fix is now minimal: keep cached layout + content-window mapping, drop the failed mitigations.
- End-of-day perf assessment after the smooth build: latest complete playback windows (Jig of Slurs 106, play_id 19939 at 10:01 and play_id 15230 at 10:09) show only noise-scale movement versus each other, not a meaningful runtime win. Latest playback-only window landed around `controller_step_interval_ms p50=4 p95=5 p99=9 avg=4.176`, `scheduler_late_ms p50=2.336 p95=3.415 p99=8.525`, `anchor_draw_ms kind=timeline avg=2.620`, `draw_ms avg=0.001`, `midi_process_ms avg=0.085`.
- Conclusion: the score-lane issue was a correctness problem, not the main performance bottleneck. Active-playback cost is still dominated by the timeline/controller path, and current playback remains materially above the older 2-3 ms controller baseline captured below.
- Next restart target: instrument controller step and timeline update/draw phases one level deeper, then evaluate timeline/tune-structure caching or partial redraw opportunities. Do not reopen score-lane content-window work unless new evidence points back there.
- Implemented deeper controller-step instrumentation: new `[RT_BUDGET] controller_phase_ms kind=...` metrics for `scheduler_tick`, `timeline_tick`, and `deferred_tick` sampled in `obj_game_controller` Step via `tune_rt_budget_diag_record_controller_phase_ms(...)`.
- Removed redundant fallback `gv_timeline_step_tick()` call from timeline-anchor draw suppression path (`obj_field_base` Draw); controller step is now the sole tick owner in all runtime paths.
- Latest complete rerun after restart (5/29 19:45, lines 1591-2052) confirms cadence jitter remains (`controller_step_interval_ms p99=21 max=47`, `scheduler_late_ms p95=12.151 p99=30.528`) while controller phase work is tiny (`controller_phase_ms timeline_tick avg=0.075 max=0.114`, scheduler/deferred near zero). This points to frame/scheduling stalls outside controller step work.
- Added timeline anchor subphase diagnostics in `obj_field_base` Draw: `anchor_draw_ms kind=timeline_base`, `timeline_base_refresh`, and `timeline_overlay`, while preserving existing total `kind=timeline`, to isolate whether residual cost/jitter is base render vs per-frame overlay.
- Added draw pacing telemetry: `obj_game_viz` Draw now records draw-to-draw cadence via `tune_rt_budget_diag_record_draw_interval_ms(...)` and emits `[RT_BUDGET] draw_interval_ms` so frame jitter can be compared directly against `controller_step_interval_ms` and scheduler lateness.
- Replaced legacy ad-hoc parser with reusable `parse_stats.ps1` run-pair summarizer (defaults to `datafiles/debug/perf_benchmark.log`) that prints the last N complete runs and key RT metrics including controller phases and new timeline subphase keys.
- Follow-up after 5/30 jitter report: switched diagnostics to lightweight defaults in `obj_game_viz` Create (`notebeam_diag_enabled=false`, `RT_BUDGET_DIAG_LOG_INTERVAL_MS=2000`, and heavy channels off by default: `RT_BUDGET_DIAG_INCLUDE_ANCHOR_DRAW=false`, `RT_BUDGET_DIAG_INCLUDE_DRAW_INTERVAL=false`, `RT_BUDGET_DIAG_INCLUDE_CONTROLLER_PHASES=false`). Added function-level guards so anchor/draw-interval metrics only run when explicitly enabled.
- Added targeted scheduler spike tracing in `script_tune_callback_batched`: when lateness crosses threshold, emit cooldown-limited `[SCHED_SPIKE]` with contextual fields (`group_idx`, `deferred_pending`, `max_groups_step`, `step_budget_us`, `lookahead_ms`, `active_seg`, `measure`) so scheduler-tail moments can be correlated to queue pressure and segment transitions without full heavy profiling.
- Stage A runtime decimation pass: timeline overlay in `obj_field_base` now redraws into a cached overlay surface at configurable cadence (`GV_TIMELINE_OVERLAY_REFRESH_MS`, default 11 ms) and blits every frame, reducing per-frame overlay rebuild cost while preserving smooth presentation.
- Stage A input gating: `gv_timeline_step_tick()` now skips review click handling during active playback (wheel pan remains review-only), reducing unnecessary per-step input work in live play.
- Stage A diagnostics safety: scheduler-focus mode no longer force-enables notebeam diagnostics in `obj_game_viz` Create, preventing instrumentation overhead from re-entering normal perf runs.
- Stage B scheduler resilience tuning (conservative defaults): `PLAYBACK_SCHEDULER_STEP_LOOKAHEAD_MS=1.0`, `PLAYBACK_SCHEDULER_MAX_GROUPS_PER_STEP=12`, `PLAYBACK_SCHEDULER_STEP_MAX_PUMP_US=1500`, `PLAYBACK_DEFERRED_MAX_ITEMS_PER_STEP=192`, `PLAYBACK_DEFERRED_MAX_BUDGET_US=1800`. Goal: reduce scheduler tail spikes under transient frame stalls while preserving timing fidelity.
- Stage C startup drain: `PLAYBACK_SCHEDULER_STARTUP_DRAIN_MS=4.0` and an inline first-callback catch-up in timesource mode when the first group is already within startup slack. Goal: remove the recurring first-group late burst without changing steady-state pump behavior.
- Stage D startup-only controls: added `PLAYBACK_SCHEDULER_STARTUP_ARM_DELAY_MS=40.0` (timesource first-arm delay with re-anchored `tune_start_real`) and `PLAYBACK_SCHEDULER_STARTUP_SPIKE_GRACE_MS=200.0` (ignore startup spike traces near tune start). Goal: reduce startup first-group stalls and keep diagnostics focused on steady-state issues.
- Next capture target: run the same Jig of Slurs 106 playback and compare `anchor_draw_ms kind=timeline_overlay` vs `timeline_base_refresh` and total `timeline`; if overlay dominates, optimize overlay path first (incremental/quantized now-line tick draws before broader timeline refactors).

Immediate validation target:
- Replay the same Jig of Slurs 106/0 run and confirm whether the twice-per-measure micro backward image step is gone or materially reduced.
- If micro-jitter remains, instrument score-lane draw logs for frame-to-frame playhead delta and per-measure x delta to isolate whether the artifact is timing backstep vs clip-rounding seam.



## ⚡ 1-Minute UI Pre-Run Checklist

Before pressing **Run**:

- [ ] `obj_ui_controller` layer registration includes all active UI layers (exact names/case).
- [ ] No UI instance has `ui_layer_num = -1`.
- [ ] Every new UI instance has a unique `ui_num` (within its layer).
- [ ] Every UI element has a stable unique `ui_name` (recommended globally unique).
- [ ] Any renamed layer references in scripts were updated (e.g., old `gameinfo_UI_layer` names removed).
- [ ] New buttons have valid `button_script_index` and required `button_click_value`.
- [ ] New fields have expected defaults (`field_contents`, IDs/targets if used).
- [ ] Launch once and confirm no UI registration errors on Create.


## Refactor Baseline Snapshot (2026-03-23)

Captured from a full playthrough and post-play review run in Room_play.

### Playback baseline (stable window)
- controller_step_interval_ms: p50=2.000, p95=2.000, p99=2.000, max typically 2-4
- draw_ms: p50=0.001, p95=0.002, p99=0.002
- midi_process_ms: p50=0.004-0.005, p95=0.008-0.011
- anchor_draw_ms kind=notebeam: p50 around 0.008-0.011, p95 around 0.65-1.16
- anchor_draw_ms kind=tunestructure: p50 around 0.006-0.008, p95 around 0.009-0.017
- scheduler_late_ms: p50=2.000, p95=2.000, p99=2.000 during active playback

### Post-play / cleanup behavior (expected spikes)
- timeline anchor draw can spike to ~9-12 ms while review history/export cleanup is running
- controller_step_interval_ms can spike into ~12-16 ms during cleanup and export windows
- rare isolated outliers were observed (for example one notebeam anchor max near 57 ms)

### Refactor guardrails
- Treat playback-window metrics as the non-regression baseline for refactor check-ins.
- Cleanup/export spikes are acceptable if they do not bleed into active playback responsiveness.
- Any sustained rise in playback p95 for draw_ms or controller_step_interval_ms above 10 percent triggers rollback/rework of the current batch.

### Check-in Update (2026-03-23, after Batch 2)
- Status: pass (no playback-window regression detected)

Playback window summary:
- controller_step_interval_ms: p50=2.000, p95=2.000-3.000, p99=3.000, max typically 3-4
- draw_ms: p50=0.001, p95=0.001-0.002, p99=0.002-0.003
- midi_process_ms: p50=0.004-0.005, p95=0.006-0.014
- anchor_draw_ms kind=notebeam: p50 around 0.007-0.011, p95 around 0.63-1.00
- anchor_draw_ms kind=tunestructure: p50 around 0.005-0.007, p95 around 0.008-0.014
- scheduler_late_ms: p50=2.000, p95=2.000, p99=2.000-3.000

Post-play / cleanup window summary:
- timeline anchor draw still spikes around 10-12 ms (expected cleanup/export behavior)
- controller_step_interval_ms spikes around 13-16 ms during cleanup windows (expected)
- rare isolated outliers remain possible during cleanup (for example one tunestructure max around 95.9 ms)

Conclusion:
- Active playback remains stable and within guardrails.
- Observed spikes are still concentrated in post-play cleanup/export phases.

### Check-in Update (2026-03-23, after helper consolidations)
- Status: pass (no playback-window regression detected)

Playback window summary:
- controller_step_interval_ms: p50=2.000, p95=2.000-3.000, p99=3.000, max typically 3-4
- draw_ms: p50=0.001, p95=0.001-0.002, p99=0.002-0.003
- midi_process_ms: p50=0.004-0.005, p95=0.007-0.012
- anchor_draw_ms kind=notebeam: p50 around 0.008-0.013, p95 around 0.53-1.09
- anchor_draw_ms kind=tunestructure: p50 around 0.006-0.009, p95 around 0.010-0.022
- scheduler_late_ms: p50 around 2.000, p95 around 2.000-3.000

Post-play / cleanup window summary:
- export and cleanup complete successfully (CSV + summary JSON exported)
- no sustained playback-window regression observed before cleanup transition
- calibration recommendation remained in expected range for this run (11 ms)

Conclusion:
- Refactor helper extractions remain stable under gameplay load.
- Performance profile stays within the same envelope as prior baseline runs.

### Hotfix Update (2026-03-24, back button crash)
- Status: pass (runtime blocker removed)

Fix summary:
- Removed stale `timing_calibration_cancel(...)` call from `scr_goto_mainmenu()` in `scr_button_scripts`.
- Back navigation now safely deactivates calibration state via `global.timing_calibration` when present.

Validation:
- Static error check on `scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 1)
- Status: pass (low-risk obsolete code removed)

Change summary:
- Removed dead legacy toggle initialization `LEGACY_NOTEBEAM_NOWLINE_IN_ANCHOR` from `obj_game_viz` Create.
- Verified symbol usage first: it was defined once and never read anywhere in project scripts/objects.

Validation:
- Static error check on `objects/obj_game_viz/Create_0.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 2)
- Status: pass (low-risk redundant fallback removed)

Change summary:
- In `obj_tune_picker` Step, removed the fallback branch that repopulated the tune list when `scr_tune_picker_refresh_visible_rows()` was unavailable.
- The helper exists in `scr_tune_library` and is part of the active tune picker path, so the fallback was redundant.

Validation:
- Static error check on `objects/obj_tune_picker/Step_0.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 3)
- Status: pass (redundant helper-availability branches removed)

Change summary:
- In `obj_tune_picker` Step, removed defensive `is_undefined(...)` branches around tune-picker helper calls.
- Step now directly uses `scr_tune_picker_get_mouse_gui_x/y`, `scr_tune_picker_handle_click`, `scr_tune_picker_is_pointer_over_list`, `scr_tune_picker_scroll_rows`, and `scr_tune_picker_refresh_visible_rows`.
- Verified helper definitions in `scr_tune_library` before simplification.

Validation:
- Static error check on `objects/obj_tune_picker/Step_0.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 4)
- Status: pass (redundant draw-event helper guard removed)

Change summary:
- In `obj_tune_picker` Draw GUI event, removed the `is_undefined(scr_tune_picker_draw_canvas)` guard and now call `scr_tune_picker_draw_canvas()` directly.
- Verified helper definition exists in `scr_tune_library` before the change.

Validation:
- Static error check on `objects/obj_tune_picker/Draw_64.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 5)
- Status: pass (redundant checkbox compatibility chain removed)

Change summary:
- In `scr_checkbox_click` (`scr_button_scripts`), replaced multi-branch `is_undefined(...)` selection/clear fallbacks with direct calls to the canonical tune-picker helpers:
  - `scr_tune_picker_select_index`
  - `scr_tune_picker_sync_selected_entry_ui`
  - `scr_tune_picker_clear_selection`
  - `scr_tune_picker_refresh_visible_rows`
- Kept existing `picker != noone` guards unchanged.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 6)
- Status: pass (additional tune-picker compatibility branches removed)

Change summary:
- In `scr_button_scripts`, removed redundant `is_undefined(...)` branches for tune-picker helper access in:
  - tune selection/load path (`scr_tune_picker_get_selected_entry`, `scr_tune_picker_get_library`, `scr_tune_picker_get_instance_var`)
  - part-channel detection (`scr_tune_picker_collect_player_part_channels`)
  - library regeneration path (`scr_tune_picker_set_instance_var`)
- Replaced with direct calls to canonical helper functions already defined in `scr_tune_library`.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 7)
- Status: pass (redundant rebuild helper guard removed)

Change summary:
- In `scr_load_tune_library` (`scr_tune_library`), removed `is_undefined(scr_build_tune_library)` check before rebuild.
- `scr_build_tune_library` is defined in the same script file and is part of the active library rebuild flow.

Validation:
- Static error check on `scripts/scr_tune_library/scr_tune_library.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 8)
- Status: pass (obsolete commented legacy block removed)

Change summary:
- Removed a stale commented-out legacy playback start block from `scr_button_scripts`.
- Active runtime path and diagnostics remain unchanged; this is source-clarity cleanup only.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 9)
- Status: pass (temporary debug logging pruned)

Change summary:
- Removed temporary timeline debug block in play-start flow from `scr_button_scripts` (`planned_spans` length probe + log).
- Kept behavior and error handling unchanged (`tune_start` success/fail flow is intact).

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 10)
- Status: pass (debug log noise reduced)

Change summary:
- Removed one DEBUG-tagged informational line from `scr_button_scripts` in tune start path:
  - `"DEBUG: Before preprocessing - tune.events length ..."`
- Left non-debug status/error logging in place.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 11)
- Status: pass (redundant playback-ready log removed)

Change summary:
- In `scr_goto_playroom` (`scr_button_scripts`), removed duplicate success logging after merge.
- Kept the detailed merged-count log and all warning/error logs.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 12)
- Status: pass (commented debug scaffolding removed)

Change summary:
- In `scr_uncheck_all` (`scr_button_scripts`), removed obsolete commented debug loops/branches that no longer affected behavior.
- Kept active checkbox uncheck and re-link logic unchanged.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 13)
- Status: pass (checkbox log noise reduced)

Change summary:
- In `scr_checkbox_click` (`scr_button_scripts`), removed two non-essential informational logs:
  - `input: ...`
  - `tune selection: ...`
- Selection behavior and UI sync calls are unchanged.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 14)
- Status: pass (regeneration log output simplified)

Change summary:
- In `scr_regenerate_tune_library` (`scr_button_scripts`), removed decorative start/end banner logs.
- Kept functional behavior and retained useful tune-count completion log.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Runtime Checkpoint (2026-03-24, user validation after batches 1-14)
- Status: pass (functional + perf envelope stable)

Observed behavior:
- Full flow completed successfully: play room start, tune run, post-play export, cleanup, back to main menu, reopen UI layers, tune reload.
- Prior runtime blocker remains resolved: back-to-main-menu path completed without crash.

Playback-window perf snapshot:
- controller_step_interval_ms remained centered at ~2.000 ms (p95 usually 2.000, occasional 3.000-4.000 max outliers).
- draw_ms remained very low (p50 around 0.001, p95 around 0.001-0.002).
- midi_process_ms remained low (p50 around 0.004, p95 usually around 0.007-0.012, with occasional isolated higher maxima).
- anchor_draw_ms stayed in expected ranges for notebeam/gameviz/tunestructure/timeline during active playback.

Post-play/cleanup window notes:
- Expected review/export/cleanup spikes observed (for example timeline anchor draw p95 around ~5.7 ms and step-interval spikes during cleanup windows).
- Spikes stayed concentrated in post-play phases and did not present as sustained active-playback regression.

Follow-up note:
- `switch 0` / `tune_library_canvas_anchor: No button action set` log spam is still present and can be cleaned in a future low-risk logging pass.

### Cleanup Update (2026-03-24, post-hotfix batch 15)
- Status: pass (expected no-action anchor log spam suppressed)

Change summary:
- In `scr_script_not_set` (`scr_button_scripts`), added an early return for `ui_name == "tune_library_canvas_anchor"`.
- This keeps diagnostics for genuinely unconfigured buttons while suppressing known passive-anchor noise.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 16)
- Status: pass (button dispatcher log noise reduced)

Change summary:
- In `scr_handle_button_click` (`scr_button_scripts`), removed per-case entry logs for known button actions.
- Preserved diagnostic logging for unexpected IDs via default case (`Unknown button script index: ...`).
- Functional dispatch behavior is unchanged.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 17)
- Status: pass (micro-consolidation in checkbox picker flow)

Change summary:
- In `scr_checkbox_click` (`scr_button_scripts`), merged two adjacent `picker != noone` checks into a single block.
- Behavior unchanged; selection and UI sync still run only when the picker instance exists.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 18)
- Status: pass (helper extraction in tune OK flow)

Change summary:
- In `scr_button_scripts`, extracted tune-picker selection resolution into `scr_button_resolve_picker_selection()`.
- `scr_tune_OK` now calls the helper for picker/library/entry lookup and fallback-by-index resolution.
- Behavior unchanged; this is structural simplification for maintainability.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 19)
- Status: pass (candidate-path helper extraction in tune OK flow)

Change summary:
- In `scr_button_scripts`, extracted tune load candidate assembly into `scr_button_build_tune_load_candidates(_library, _filename)`.
- `scr_tune_OK` now delegates candidate-path creation to the helper.
- Behavior unchanged; path preference/order remains the same.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 20)
- Status: pass (UI-field mapping helper extraction in tune OK flow)

Change summary:
- In `scr_button_scripts`, extracted set-item override mapping from UI fields into `scr_button_apply_set_item_from_ui_fields(_item)`.
- `scr_tune_OK` now delegates field-to-override mapping to the helper.
- Behavior unchanged; same field names and target set-item keys are applied.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 21)
- Status: pass (global-assignment helper extraction in tune OK flow)

Change summary:
- In `scr_button_scripts`, extracted set-item-to-global assignment into `scr_button_apply_globals_from_set_item(_item)`.
- `scr_tune_OK` now delegates global playback/metronome/count-in/swing/gracenote assignment to the helper.
- Behavior unchanged; same keys/defaults are applied.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 22)
- Status: pass (post-load UI helper extraction in tune OK flow)

Change summary:
- In `scr_button_scripts`, extracted post-load UI updates into `scr_button_apply_post_tune_load_ui(_button_label, _entry)`.
- `scr_tune_OK` now delegates post-load window/title updates to the helper.
- Behavior unchanged; existing window hide and game-info title update path preserved.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 23)
- Status: pass (set-item summary log helper extraction)

Change summary:
- In `scr_button_scripts`, extracted created-set-item summary logging into `scr_button_log_created_set_item(_tryfile, _item)`.
- `scr_tune_OK` now delegates summary log formatting to the helper.
- Behavior unchanged; message content remains equivalent.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Runtime Checkpoint (2026-03-24, user validation after batch 23)
- Status: pass (functional flow intact; active-playback envelope stable)

Observed behavior:
- Tune startup/play/export/cleanup path completed successfully with no functional regressions reported.
- Back/menu flow remained stable; no recurrence of prior runtime crash path.

Playback-window perf snapshot:
- `controller_step_interval_ms` stayed centered around ~2 ms during active playback (mostly 2-3 ms, occasional 4 ms).
- `draw_ms` remained low (p50 ~0.001, p95 ~0.001-0.002).
- `midi_process_ms` remained low with occasional isolated high maxima.
- Anchor draw metrics for notebeam/gameviz/tunestructure/timeline stayed within expected active-play ranges.

Post-play/cleanup and tail-window notes:
- Expected review/export/cleanup spikes appeared again.
- A heavier transient burst was observed in tail windows (`anchor_draw_ms` notebeam peaks into ~70+ ms and elevated step-interval spikes), then metrics recovered back toward baseline.
- Treat this as a separate profiling target from the current structural cleanup track.

### Runtime Checkpoint (2026-03-24, Jig of Slurs control run)
- Status: pass (no clear active-playback regression)

Observed behavior:
- Same-tune control run completed end-to-end (playback, review/export, cleanup) with no functional failures.
- Playback scheduler remained stable through active tune windows.

Active-playback envelope (control-run summary):
- `controller_step_interval_ms`: p50 near 2.000 ms, p95 mostly 3.000 ms.
- `draw_ms`: p50 near 0.001 ms, p95 around 0.001-0.002 ms.
- `midi_process_ms`: low medians with intermittent isolated spikes.
- `anchor_draw_ms` (notebeam/gameviz/tunestructure/timeline): stayed in expected live-play ranges for this tune size.

### Planning Update (2026-04-12, transition authoring standard)
- Status: complete (template added for repeatable transition creation)

Change summary:
- Added `TRANSITION_TUNE_TEMPLATE.md` to standardize transition-tune authoring.
- Document covers:
  - behavior model (`tail_cut_beats` trims previous tune, `head_cut_beats` trims next tune),
  - required metadata fields,
  - set ordering rule (`Tune A -> Transition -> Tune B`),
  - ABC writing patterns (`e2e2`, `e4`, `e2-e2`) and common pitfalls,
  - quick verification and troubleshooting checklist.

Expected impact:
- Faster creation of new transition tunes.
- Lower risk of repeating earlier cut/stitching authoring mistakes.

Post-play/cleanup notes:
- Cleanup window still shows heavier spikes (for example timeline p95 around ~9-11 ms and elevated step-interval p95 into low teens).
- Pattern remains phase-scoped to post-play/tail windows, not sustained across active playback.

Interpretation:
- Current cleanup/refactor batches continue to appear performance-safe for active play.
- Tail-window spike behavior remains an optimization target, but evidence does not currently indicate a broad regression in core playback cadence.

### Cleanup Update (2026-03-24, post-hotfix batch 24)
- Status: pass (candidate load-attempt helper extraction)

Change summary:
- In `scr_button_scripts`, extracted per-candidate tune-load attempt body into `scr_button_try_load_tune_candidate(_tryfile, _entry, _button_label)`.
- `scr_tune_OK` loop now delegates candidate attempt handling to the helper.
- Behavior unchanged; load/apply/log/post-load flow remains equivalent.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 25)
- Status: pass (stale commented legacy block removed)

Change summary:
- Removed obsolete commented legacy tune-load scaffold at the end of `scr_tune_OK` in `scr_button_scripts`.
- Active code path unchanged.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 26)
- Status: pass (restore/exit pattern consolidated in tune OK flow)

Change summary:
- In `scr_tune_OK` (`scr_button_scripts`), consolidated repeated button-label restore calls into one final restore point.
- Kept existing messages and load/hide behavior unchanged.

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Cleanup Update (2026-03-24, post-hotfix batch 27)
- Status: pass (final low-value informational tune-load logs removed)

Change summary:
- In `scr_button_scripts`, removed low-value informational logs in the tune OK candidate-load path:
  - `Tune selected: ...`
  - `Attempting to load tune: ...`
  - `Loaded tune: ...`
  - created-set-item summary logging helper + call
- Kept warning/failure diagnostics in place (`No tune selected`, `No tune filename selected`, `Failed to load tune from candidates`, hide-layer warning).

Validation:
- Static error check on `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.

### Freeze Checkpoint (2026-03-24, post-hotfix cleanup wave)
- Status: ready for runtime gate

Checkpoint summary:
- Planned cleanup wave completed through batch 27.
- All touched files in the final batches are static-clean.
- Next gate is one runtime validation pass to reconfirm active-playback envelope remains stable.

### Runtime Gate (2026-03-24, no audio interface / slower MIDI driver)
- Status: pass (cleanup wave remains functionally and performance safe under slower driver)

Observed behavior:
- End-to-end flow succeeded (playback, review export, summary export, scheduled cleanup, all-notes-off, cleanup complete).
- No functional regressions observed in tune start/play/cleanup paths.

Active-playback profile (driver-constrained run):
- `controller_step_interval_ms`: p50 mostly around 3 ms, p95 around 4-6 ms, p99 around 6-7 ms, occasional peaks up to ~9 ms.
- `scheduler_late_ms`: improved during run windows (typically p95 around 3-4 ms late, p99 around 4-5 ms).
- `scheduler_group_proc_ms` and `midi_send_ms`: elevated versus prior audio-interface runs, with p50 around ~1.0 ms and p95 around ~1.9-2.0 ms in later windows.
- `draw_ms` remained very low (p50 around 0.002 ms), and anchor draw metrics stayed within expected notebeam/tunestructure/gameviz envelopes.

Interpretation:
- The dominant shift is consistent with slower MIDI output path overhead rather than rendering or recent cleanup regressions.
- Cleanup/refactor batches continue to look safe; active-play cadence remains stable enough for this driver class.

Follow-up note:
- If needed, keep a separate baseline profile for "slow MIDI driver / no interface" so future regressions are compared within the same driver class.

### Gameplay Controls Update (2026-03-24, notebeam zoom/pan controls wired)
- Status: pass (UI wiring + script handlers connected)

Change summary:
- Verified the six new notebeam controls exist in RoomUI and are mapped to new handlers:
  - zoom: script index `22`
  - pan: script index `23`
- Corrected two minus-button setup mistakes in RoomUI:
  - `ui_name` fixed to `notebeam_zoom_minus`
  - `button_click_value` fixed to `-1`
- Added explicit `ui_layer_num=3` to new controls that were missing it (`notebeam_pan_far_left`, `notebeam_zoom_plus`, `notebeam_zoom_minus`).
- Added button dispatcher cases and handlers in `scr_button_scripts` for indices `22` and `23`.
- Implemented notebeam zoom/pan timeline helpers in `scr_game_viz` and wired mouse wheel pan over the notebeam anchor.
- Pan now applies smooth visual offset in time-domain; zoom updates notebeam time window (`measures_ahead` / `measures_behind`).

Validation:
- `roomui/RoomUI/RoomUI.yy`: no errors found.
- `scripts/scr_button_scripts/scr_button_scripts.gml`: no errors found.
- `scripts/scr_game_viz/scr_game_viz.gml`: pre-existing diagnostics still present; no new diagnostics introduced by this change.

### Gameplay Controls Follow-up (2026-03-24, left-of-now zoom consistency)
- Status: pass (cache invalidation adjusted)

Change summary:
- Fixed asymmetry where historical player spans (left of now-line) could appear unscaled after zoom changes.
- Root cause was live player-surface cache not invalidating on window changes.
- Live player cache now invalidates when any of these change:
  - `ms_behind`
  - `ms_ahead`
  - `now_ratio`

Expected result:
- Zoom now rescales both past (left) and future (right) regions consistently during playback.



**5. Gameplay Loop**
1. 	Select tune from a scrollable, sortable, filterable library
2. 	Configure tune options (tempo, metronome, parts, embellishment rules, transitions)
3. 	Preprocess into a unified play array
4. 	Enter Play Room
5. 	Play along with real‑time visual and audio feedback
6. 	Log MIDI input from player for scoring and analysis
7. 	Review results in a post‑play analysis window
8. 	Track progress over time

**6. Key Gameplay Data and Visualization Workflow** (in development)

**6.1 Play Event Workflow (during playback)**
During playback, runtime behavior is driven by two primary data sources:
1. Tune data (planned and played)
  a. Tune as planned: the expanded event list after preprocessing (main part, harmonies, drums, and backing notes).
  b. Tune as played: runtime execution of planned events; usually the same, but may vary slightly due to timing/output lag.
2. MIDI input (player)
  a. Live MIDI-in events from the player chanter (currently assumed to be one player).


Visual elements using tune data:
1. Score display (Panel B) uses tune as planned to show recent, current, and upcoming measures.
2. Note beams / piano roll (Panel F) use tune as planned for upcoming notes.
3. Text display in Panel B (note names, canntaireachd, lyrics, tips) also uses tune as planned when content exists.
4. At the moment of play, planned visuals can transition to played-state visuals where needed.

Event-driven outputs during runtime (tune as played + player MIDI in):
1. MIDI out is driven by event processing.
2. Basic event log captures tune-as-played events, metronome events, and player MIDI-in events.
3. Log expansion and heavy transforms are deferred to post-processing to minimize live-play lag risk.
4. Played-notes display is updated from both tune-as-played and player MIDI-in events.
5. Live performance effects are derived from tune-as-played vs player MIDI-in data, including calculated cues (for example crossing-noise detection from short MIDI-in durations, e.g., <15 ms or configured threshold).

**6.2 Panel Layout and Responsibilities**
1. Tune info window (Panel A)
2. Score window showing current and upcoming measures (Panel B)
3. Section in Panel B showing selectable text:
  a. note and embellishment names
  b. canntaireachd
  c. lyrics
  d. playing advice
4. Narrow header showing measure and beat information (Panel C)
5. Tune structure window with one box per measure for navigation, feedback color-coding, and practice-loop selection (Panel D)
6. Small settings window for runtime-safe settings (no preprocessing-impact changes) (Panel E)
7. Main performance area (Panel F) showing piano-roll style upcoming notes, play axis, tune/player played notes, and error color-coding cues.

**6.3 Panel Motion and Update Rules**
1. Panels B, C, and F scroll in sync with playback time (right-to-left, faster at higher BPM).
2. Display range is configurable (for example, prior + current + next measure, or wider look-ahead).
3. Other panels (for example Panel D) update during playback but do not time-scroll in sync with tune timing.

**6.4 Canonical Note Normalization (implemented)**
1. Runtime note identity is now split into three fields:
  a. `note_midi_raw`: raw MIDI value received from device input.
  b. `note_canonical`: shared musical note identity used across chanter types (for example G, A, B, =c, c, d, e, =f, f, g, a).
  c. `note_midi`: normalized/output MIDI value resolved from the active chanter profile.
2. Each chanter profile defines:
  a. Canonical-to-MIDI map (used for playback/output mapping).
  b. MIDI-in alias map (used to normalize incoming device-specific note values to canonical identity).
3. Normalization happens at MIDI ingest time to keep downstream systems simple.
4. Canonical data is propagated to timeline/event history so post-play comparison can use canonical identity later without rewriting ingest.

**6.5 Supporting Multiple Chanter Profiles (next steps)**
1. Add one profile entry per chanter in the profile registry:
  a. Profile name.
  b. Canonical-to-MIDI map.
  c. MIDI-in alias map (including any alternate device note numbers).
2. Add profile option to runtime settings (`global.MIDI_chanter_options`) and selection UI.
3. Verify round-trip mapping per profile:
  a. Device MIDI in -> canonical note.
  b. Canonical note -> playback/output MIDI.
4. Track unknown incoming notes during testing and add missing aliases to the relevant profile.
5. Keep scoring/judging logic profile-agnostic by comparing `note_canonical` first, with timing handled separately.

---

**6.6 Notebeam Visual Rendering System (implemented)**

The notebeam panel (Panel F) renders a piano-roll style view of planned and player note spans as horizontal beams. The rendering pipeline lives entirely in `scripts/scr_game_viz/scr_game_viz.gml` (~2200 lines). Configuration lives in `objects/obj_game_viz/Create_0.gml` inside `global.timeline_cfg`.

**6.6.1 Rendering Pipeline Overview**

1. On tune start, `gv_bind_timeline_on_tune_start(_planned_events, _bpm, _meter_text)` is called:
   - Calls `gv_build_planned_spans(_events)` to convert the preprocessed event list into `global.timeline_state.planned_spans[]` — an array of structs with `{start_ms, end_ms, note, channel, is_embellishment}`.
   - Calls `gv_build_emb_groups(_planned_spans)` to precompute embellishment groups into `global.timeline_state.emb_groups[]`. Each group covers a sequence of grace notes + a target note and includes a `note_set{}` struct for O(1) membership testing.
   - Stores BPM and meter for beat-guide and structure-row drawing.

2. Each draw frame, `gv_draw_notebeam_canvas(_x1, _y1, _x2, _y2)` is called:
   - Reads config from `global.timeline_cfg`.
   - Determines the visible time window from playhead position, `measures_ahead`, and `measures_behind`.
   - Draws background, beat guides, and the structure row.
   - Draws planned note beams (grey/blue by default).
   - Draws player note beams from `global.timeline_state.player_in[]` (completed spans) and `global.timeline_state.pending_player{}` (currently held notes).
   - Player beam color and style depend on the active **compare version** (see 6.6.2).

3. Time-to-pixel conversion is done by `gv_time_to_x(_ms, _now_x, _now_ms, _px_per_ms)` — a simple linear mapping.

4. Lane positions come from `gv_lane_y_for_note(_note, _cfg)` which maps canonical note names to vertical pixel positions.

**6.6.2 Compare Versions (notebeam_compare_version)**

The key that controls rendering mode is `notebeam_compare_version` in `global.timeline_cfg`. Set it to 1, 2, or 3.

**Version 1 — Basic overlay (default)**
- Planned spans draw in their planned color.
- Player spans draw on top in a single solid player color.
- No overlap analysis. Simple and reliable baseline.
- Use this to confirm the basic pipeline is working before testing v2/v3.

**Version 2 — Segmented overlap coloring**
- For each player span, `gv_collect_lane_overlap_segments()` is called to find all time segments where the player span overlaps any planned span on the same note lane.
- `gv_draw_split_normal_player_beam()` then draws the player span in two colors:
  - **Green** (configurable: `notebeam_player_segment_match_color`) for portions that overlap a planned span.
  - **Semi-transparent red** (configurable: `notebeam_player_miss_color`, alpha = `notebeam_player_alpha * 0.72`) for portions that fall outside any planned span (started early, held late, or wrong timing).
- Unmatched planned spans remain in their planned color (grey/blue) — notifying the player they missed those notes.
- This mode applies to all notes including those belonging to embellishment groups. In v2, embellishment notes are treated the same as melody notes.

**Version 3 — Segmented + embellishment grace overlay**
- Everything from v2, plus embellishment-aware grace note coloring.
- `gv_classify_player_spans_for_emb()` is called to classify each player span against the precomputed embellishment groups.
- Grace notes (all notes in an embellishment group except the final target note) that were played in the correct order within the embellishment timing window get a special **transparent green overlay** drawn on top of the v2 coloring.
  - Transparency alpha: `notebeam_player_emb_overlay_alpha` (default 0.55).
  - Color: `notebeam_player_emb_match_color`.
- The target note of the embellishment group follows v2 coloring (green overlap / red overhang).
- Only notes that belong to a `note_set{}` of an embellishment group are considered by the emb classifier; all other notes fall through to v2 split-rendering.

**6.6.3 Key Functions and Locations**

All functions are in `scripts/scr_game_viz/scr_game_viz.gml`.

| Function | Approx. Line | Purpose |
|---|---|---|
| `gv_build_planned_spans(_events)` | ~38 | Converts event list → `planned_spans[]` structs |
| `gv_bind_timeline_on_tune_start(...)` | ~119 | Entry point at tune start; builds spans + emb groups |
| `gv_build_emb_groups(_planned_spans)` | ~230 | Builds `emb_groups[]` with grace sequences + `note_set{}` |
| `gv_time_to_x(...)` | ~590 | Linear ms → pixel mapping |
| `gv_player_span_timing_state(...)` | ~595 | Returns 0/1/2 for miss / bleed / exact timing |
| `gv_collect_lane_overlap_segments(...)` | ~645 | Returns sorted merged overlap segments between a player span and all planned spans on the same lane |
| `gv_draw_split_normal_player_beam(...)` | ~709 | Draws a player beam split into green (overlap) + semi-transparent red (overhang) segments |
| `gv_classify_player_spans_for_emb(...)` | ~1030 | Classifies player spans against emb groups; returns `player_states[]`, `pending_states{}`, `player_grace_overlay[]`, `pending_grace_overlay{}` |
| `gv_draw_notebeam_canvas(...)` | ~1720 | Main per-frame draw function |

**Key lines inside `gv_draw_notebeam_canvas`:**
- Mode variables (`compare_version`, `use_segmented_compare`, `use_embellishment_mode`): ~lines 1848–1852
- Overlap gate + emb classify call: ~lines 1894–1920
- Planned spans draw loop: ~lines 1930–1960
- `player_in` draw loop with mode branches: ~lines 1970–2040
- `pending_player` draw loop with mode branches: ~lines 2060–2130

**6.6.4 Embellishment Group Structure**

`global.timeline_state.emb_groups[]` is an array of structs built by `gv_build_emb_groups`. Each struct has:
```
{
  note_set: {},          // struct used as a set — keys are note names; O(1) membership test
  spans: [],             // array of planned_span structs in group order (grace notes first, target last)
  window_start_ms: real, // start of allowable timing window (start of first grace note span)
  window_end_ms: real    // end of allowable timing window (end of target note span)
}
```
The last span in `spans[]` is always the target note; all preceding spans are grace notes.

**6.6.5 Config Keys Reference**

All keys live in `global.timeline_cfg` set in `objects/obj_game_viz/Create_0.gml`.

| Key | Default | Description |
|---|---|---|
| `notebeam_compare_version` | `1` | Rendering mode: 1=basic overlay, 2=segmented green/red, 3=+embellishment grace overlay |
| `notebeam_player_overlap_colorize` | `true` | Master enable for any player-vs-planned color comparison (v2/v3 require this true) |
| `notebeam_player_segment_match_color` | green (60,155,70) | Color for overlapping portion of player beam in v2/v3 |
| `notebeam_player_miss_color` | dark red (112,46,46) | Color for non-overlapping (early/late) portion of player beam |
| `notebeam_player_alpha` | `0.88` | Base alpha for player beams (red overhang drawn at `* 0.72`) |
| `notebeam_player_emb_match_color` | green (60,155,70) | Color for v3 embellishment grace overlay tint |
| `notebeam_player_emb_overlay_alpha` | `0.55` | Alpha for v3 embellishment grace overlay |
| `notebeam_player_timing_slack_ms` | `50` | Ms tolerance at note boundaries for overlap detection |
| `notebeam_player_color` | light grey | Fallback player beam color (used in v1, or when overlap colorize is off) |
| `notebeam_planned_color` | blue-grey | Planned span beam color |
| `notebeam_planned_alpha` | `0.75` | Planned span alpha |
| `notebeam_player_bleed_alpha` | `0.38` | Alpha for player spans that slightly miss planned timing (v1 timing state "bleed") |
| `notebeam_line_width` | `42` | Beam height in pixels |
| `notebeam_lane_row_height_px` | `42` | Height of each note lane row |
| `notebeam_lane_row_gap_px` | `20` | Vertical gap between note lane rows |

**6.6.6 How to Modify or Extend**

- **Change the overlap color or transparency:** Edit `notebeam_player_segment_match_color`, `notebeam_player_miss_color`, and `notebeam_player_alpha` (red overhang will auto-adjust as `_alpha * 0.72`) in `Create_0.gml`.
- **Add a new rendering version (e.g., v4):** Follow the pattern in `gv_draw_notebeam_canvas` — add a new `use_X_mode` boolean derived from `compare_version`, then add a new branch in the `player_in` and `pending_player` draw loops.
- **Change what counts as a grace note in v3:** Edit `gv_classify_player_spans_for_emb` — the line `var is_grace_overlay = (matched_at >= 0) && (matched_at < (n_exp - 1)) && (state == 2);` controls this. `n_exp - 1` means "all notes except the last (target) note in the group".
- **Adjust embellishment window tolerance:** Modify `window_start_ms` / `window_end_ms` logic in `gv_build_emb_groups`, or add a configurable slack key similar to `notebeam_player_timing_slack_ms`.
- **Debug emb groups at runtime:** After `gv_bind_timeline_on_tune_start`, add `show_debug_message(string(array_length(global.timeline_state.emb_groups)))` to confirm groups are being built.
- **Debug split segments:** Trace `gv_collect_lane_overlap_segments` output for a specific player span to verify overlap ranges are correct.

**6.6.7 Post-Play Alternating Beat Bands (implemented)**

To improve readability over busy background art, the notebeam canvas now supports alternating translucent beat bands in review mode.

Behavior:
- Bands are drawn between consecutive beat markers (one band per beat interval).
- Bands alternate even/odd styling by global beat index.
- Bands render behind planned/player beams so note content remains readable.
- Bands are only drawn when playback is complete (`global.timeline_state.playback_complete == true`).
- During live playback, this feature does not draw and adds no runtime visual cost.

Runtime draw function:
- `gv_draw_notebeam_beat_boxes(...)` in `scripts/scr_game_viz/scr_game_viz.gml`
- Called from `gv_draw_notebeam_canvas(...)` only when `review_split_beams` is enabled.

Config keys (source of truth):
- `notebeam_beat_box_even_color`
- `notebeam_beat_box_odd_color`
- `notebeam_beat_box_even_alpha`
- `notebeam_beat_box_odd_alpha`

These values are defined in `global.timeline_cfg` in `objects/obj_game_viz/Create_0.gml`.
Important: values in `gv_draw_notebeam_beat_boxes` are fallback defaults only and are ignored whenever the config keys above exist.

Current tuned defaults:
- `notebeam_beat_box_even_color: make_color_rgb(245, 245, 245)`
- `notebeam_beat_box_odd_color: make_color_rgb(35, 35, 35)`
- `notebeam_beat_box_even_alpha: 0.12`
- `notebeam_beat_box_odd_alpha: 0.28`

Contrast tuning guidance:
- Increase distinction by widening both color and alpha separation (light even band + dark odd band works best on tartan).
- If bands look washed out by history overlays, lower `notebeam_history_band_alpha` in the same config block.

Master toggle globals:
- `global.show_review_beat_bands` enables/disables the alternating post-play beat bands.
- `global.show_review_emb_boxes` enables/disables the embellishment window highlight boxes.
- These globals are initialized in `objects/obj_game_controller/Create_0.gml`.
- These are master on/off switches intended for future UI wiring.
- Visual style and color tuning still live in `global.timeline_cfg` in `objects/obj_game_viz/Create_0.gml`.

**6.6.8 Post-Play Embellishment Window Boxes (implemented)**

To make planned embellishment groups easier to read, the notebeam canvas now supports a boxed highlight for each full embellishment window.

Behavior:
- Each box covers the full embellishment time window: grace-note start through target-note end.
- Each box expands vertically to include all note lanes used by that embellishment plus its target note.
- Boxes render over beat bands but under planned/player note beams.
- Boxes only render for groups with a confirmed target note.
- Boxes can be limited to review mode and can also be master-toggled off globally.

Runtime draw function:
- `gv_draw_notebeam_emb_group_boxes(...)` in `scripts/scr_game_viz/scr_game_viz.gml`

Config keys:
- `notebeam_emb_box_enabled`
- `notebeam_emb_box_review_only`
- `notebeam_emb_box_fill_color`
- `notebeam_emb_box_fill_alpha`
- `notebeam_emb_box_border_color`
- `notebeam_emb_box_border_alpha`
- `notebeam_emb_box_lane_padding_px`
- `notebeam_emb_box_time_padding_ms`

**6.6.9 Centralized Visual Tuning Controls (implemented)**

Visual tuning for both notebeam history markers and tune-structure measure boxes is now centralized in one place:
- `objects/obj_game_viz/Create_0.gml` (inside `global.timeline_cfg`)

This means color/alpha adjustments no longer require editing draw logic in multiple functions.

Notebeam prior run marker controls (start/end yellow markers):
- `notebeam_history_start_color`
- `notebeam_history_end_color`
- `notebeam_history_start_alpha`
- `notebeam_history_end_alpha`

Current tuned defaults:
- `notebeam_history_start_color: make_color_rgb(255, 235, 70)`
- `notebeam_history_end_color: make_color_rgb(255, 218, 40)`
- `notebeam_history_start_alpha: 0.52`
- `notebeam_history_end_alpha: 0.95`

Tune-structure panel controls (measure boxes + separator line):
- `tune_structure_current_base_color`
- `tune_structure_current_base_alpha`
- `tune_structure_current_overlay_color`
- `tune_structure_current_overlay_alpha`
- `tune_structure_played_fill_color`
- `tune_structure_played_fill_alpha`
- `tune_structure_border_color`
- `tune_structure_border_alpha`
- `tune_structure_current_border_color`
- `tune_structure_current_border_alpha`
- `tune_structure_part_separator_color`
- `tune_structure_part_separator_alpha`

Current tuned defaults:
- `tune_structure_played_fill_alpha: 0.72` (played dark boxes more visible)
- `tune_structure_border_alpha: 0.58`
- `tune_structure_current_base_alpha: 0.55`
- `tune_structure_current_overlay_alpha: 0.35`

Implementation note:
- `scripts/scr_game_viz/scr_game_viz.gml` now reads these values from `global.timeline_cfg` inside `gv_draw_tune_structure_panel(...)`.
- Hardcoded visual constants were replaced with config lookups + fallback defaults.
- Result: one-stop runtime tuning for gameviz appearance.

---

**7. Post Gameplay Analytics**
1. After playback, the player can scroll forward/back in time or select a measure in Panel D to jump to that point.
2. Review mode shows tune-as-played and player performance (MIDI in), impacting note beams, score, and event log views.
3. Events and performance include additional cues, such as color coding.
4. Post-processing expands runtime events into a performance log exported as JSON.
5. Additional analysis is currently done in Excel as a prototype for future in-game analysis.
6. Future state: show current performance against prior performances and averages.

**8. Final Architecture Overview**
Core Systems
• 	Tune ingestion pipeline (ABC → Excel → JSON)
• 	Tune loader + metadata manager
• 	Preprocessing engine (play array builder)


⚠️ **Important architectural constraint:** Do NOT use ds_maps, ds_lists, or other GameMaker data structures. Use arrays and structs only. This keeps the code simpler, avoids memory management complexity, and makes the code more predictable.
• 	Playback engine (time‑source driven)
• 	MIDI input manager
• 	MIDI output manager
• 	Canonical note normalization + chanter profile mapping (see Sections 6.4 and 6.5)
• 	Scoring engine (real‑time + post‑play judges)
• 	Analysis engine (trend tracking, detailed breakdowns)
• 	Data persistence (settings, history, preferences)
UI Architecture
• 	Modular window system using GameMaker UI layers
• 	Flex‑panel layout engine for dynamic UI
• 	Windows for:
• 	Main menu
• 	Tune picker
• 	Settings
• 	Metronome
• 	Parts selection
• 	Play Room
• 	Analysis
Controllers
• 	 — tune data model
• 	 — playback engine
• 	 — MIDI I/O
• 	 — window + layout controller
• 	 — scoring + judge orchestration

**9. Scoring & Analysis Vision**
Real‑Time Scoring
• 	Basic correctness (right note near the right time)
• 	Immediate feedback indicators
Post‑Play Judges
Each judge focuses on a single musical dimension:
• 	Phantom notes / false fingering
• 	Embellishment timing accuracy
• 	Millisecond‑level note correctness
• 	Beat‑level timing consistency
• 	Phrase‑level rhythmic shape
• 	Overall tune accuracy score
Long‑Term Tracking
• 	Store play logs
• 	Track trends across sessions
• 	Identify strengths and weaknesses
• 	Provide practice recommendations (future)

10. Long‑Term Extensibility
The system is designed to support future enhancements:
• 	Additional instruments
• 	Custom scoring profiles
• 	Cloud sync of player history
• 	Exportable analysis reports
• 	Multiplayer / ensemble mode
• 	Backing tracks with other instruments
• 	AI‑assisted practice suggestions

11. Definition of Done
The project is “complete” when a player can:
• 	Load any tune from the library
• 	Configure all relevant musical and playback options
• 	Play along with synchronized audio and visual feedback
• 	Receive detailed, accurate scoring and analysis
• 	Track improvement over time
• 	Use the tool as a reliable, enjoyable part of their practice routine

## Active Calibration Plan

This is the active plan for the current thread. If work gets interrupted, resume here first.

1) Timing architecture and instrumentation
- Define canonical timeline ownership.
- Log timestamp points for schedule, play, render, capture, and score.
- Compute P50, P95, and jitter per path.

2) Separate calibration domains
- Keep audio alignment, visual alignment, and input/scoring as separate offsets.
- Do not re-bundle them into one shared number.

3) Reference-mode calibration UX
- Offer calibrate-to-click, calibrate-to-visual, or balanced modes.
- Save per-player profiles and per-device baselines.

4) Audio scheduling upgrade
- Implement lookahead scheduling for metronome and backing track first.
- Validate stability under load.

5) Runtime jitter management
- Detect transient frame/audio jitter.
- Apply guarded mitigations for visual smoothing, scoring tolerance, and quality warnings.

6) Evaluate audio-stem migration
- Pilot one tune or set with stem playback.
- Compare latency stability and CPU load before any wider migration.

Success criteria
- Players who calibrate to click score correctly when following click.
- Players who calibrate to visual score correctly when following visual line.
- Stable P95 timing error at target BPM range.
- Minimal drift over a full tune or set.
- Clear diagnostics when environment quality degrades.

📋 Roadmap
This roadmap is divided into Backlog, In Progress, and Done.
Move items between sections as development progresses.

Near-Term Priority Queue (2026-04-23)
Ordered to reduce integration risk and unblock downstream features.

1) Tune data + score image pipeline + synced score scrolling
- Scope: tighten ABC -> Excel -> JSON export for score-image references and re-enable beat-synced score-image scrolling in timeline canvas.
- Why first: this is a foundational visual truth source for later text lanes and timing validation.
- Done when:
  - score image assets resolve deterministically from exported tune metadata,
  - timeline score image scrolls in sync with playback beat/time source,
  - no active-playback regression against the refactor baseline envelope.

2) Tune customization workflow verification (including custom timing from Excel)
- Scope: validate and harden per-tune/per-set overrides (tempo, meter, swing, grace timing, custom timing columns).
- Why second: playback/metronome/calibration work depends on reliable tune-level timing inputs.
- Done when:
  - custom timing authored in Excel survives JSON export/load/preprocess,
  - runtime overrides apply in the intended precedence order,
  - at least one verification tune demonstrates end-to-end expected timing behavior.

3) Playback timing calibration expansion + usable calibration UI
- Scope: extend timing calibration beyond current baseline and expose it in a user-facing UI flow.
- Why third: needs stable tune timing inputs and synchronized visual anchors from items 1-2.
- Done when:
  - calibration can be started, adjusted, saved, canceled, and applied from UI,
  - calibration offsets affect both playback and comparison views consistently,
  - calibration state is persisted and restored safely.

4) Time signature coverage expansion
- Scope: expand/verify time-signature handling for likely tune meters and ensure quarter-BPM normalization behaves correctly.
- Why fourth: this formalizes assumptions needed for metronome pattern expansion.
- Done when:
  - preprocess, metronome, beat guides, and scroll math agree for supported signatures,
  - unsupported signatures fail safely with clear diagnostics.

5) Metronome rebuild: sound sets, pattern expansion, and cycle crash fix
- Scope: add differentiated click sounds, broaden drum/click pattern options, and fix the known crash when cycling patterns/options.
- Why fifth: depends on validated timing, meter normalization, and calibration paths.
- Done when:
  - users can select distinct click/accent/optional subdivision sounds,
  - pattern set includes practical defaults per common meter/tune type,
  - cycle interaction no longer crashes in stress testing.

6) Embellishment system scale-up (bulk, data-driven)
- Status: **paused/deferred as of 2026-08-19.** Common ornament expansion exists in `run_build`, but catalog replacement and editing UI are not active work. Runtime uses `datafiles/embellishments.json` plus targeted validated additions.
- Scope when resumed: move from one-by-one additions to a canonical, grouped/data-driven catalog. Treat `datafiles/source/Embellishment Library.csv` as reference material only until pattern, target, preceding-note context, voice, variant/default, timing, and anchor fields validate cleanly.
- Why sixth: best done after timing and metronome baselines are stabilized to avoid confounded debugging.
- Restart checklist:
  - finalize one-row schema and validation rules,
  - resolve duplicate lookup keys through aliases or explicit variants/defaults,
  - add preceding-note context for taps and similar movements,
  - compare all current-tune attachments against both catalogs,
  - generate canonical JSON without changing the reference CSV,
  - switch runtime only after playback parity and import-gate coverage pass.
- Done when:
  - one authoritative, user-editable library format (JSON or CSV) and validation contract are chosen,
  - all current definitions and every sufficiently defined new definition migrate without changing existing tune playback,
  - embellishment families can be added/adjusted through shared rules,
  - an in-game library UI supports add, duplicate, revise, and delete operations,
  - preprocess expansion remains deterministic across supported tune types,
  - notebeam/analysis views stay aligned with expanded events.

7) Timeline text lanes: canntaireachd, lyrics, advice
- Scope: add/restore synchronized text lanes in timeline canvas sourced from tune metadata/content.
- Why seventh: depends on stable scroll/sync mechanics from item 1 and validated timing from items 2-4.
- Done when:
  - each lane can be toggled and rendered without harming frame stability,
  - lane content tracks current playback position and measure context,
  - missing content fails gracefully (blank lane, no crashes/noise logs).

Coverage map for requested features
- Covered by queue item 1: ABC->score image refinement + beat-synced timeline score scrolling.
- Covered by queue item 6: embellishment build-out at scale.
- Covered by queue item 2: tune customization workflow vetting (including custom timing in Excel).
- Covered by queue item 3: playback timing refinement via expanded calibration + UI.
- Covered by queue item 4: time signature support expansion.
- Covered by queue item 5: metronome sound/pattern work + cycle crash fix.
- Covered by queue item 7: canntaireachd/lyrics/advice timeline lanes.

### Implementation Update (2026-05-03, score beat-anchor runtime wiring)
- Added `scr_score_manifest_normalize_image_meta(_image_meta, _beats_per_measure)` in `scr_tune_load.gml` and applied it in both base manifest load and transition override bundle load so `image_meta.beat_anchors` arrays are normalized to fixed beat-length per measure.
- Extended score-lane draw in `scr_game_viz.gml` to optionally render beat-anchor guide lines from `image_meta.beat_anchors` (scaled to current score-sprite draw transform).
- Added `global.timeline_cfg` defaults in `gv_ensure_timeline_cfg_defaults()` for anchor guides:
  - `score_lane_anchor_guides_enabled` (bool)
  - `score_lane_anchor_guide_color` (color)
  - `score_lane_anchor_guide_alpha` (real 0..1)
  - `score_lane_anchor_guide_width` (real)
- Data/export validation completed:
  - Re-exported representative tune score manifests with the abcjs pipeline and verified `score_images.json` includes populated `image_meta[*].beat_anchors` arrays.
- Runtime gate status:
  - In-engine single-vs-set parity validation for internal pickups and highlight/measure-label continuity is still pending manual playthrough in Room_play.

### Implementation Update (set-mode pickup measure detection fix)
- Root cause: `gv_build_measure_nav_map` had a `!_set_mode` guard that prevented it from using `global.score_snippet_durations` in set mode, causing the event-scan fallback path to run which cannot detect opening pickup measures.
- Fixes applied in `scr_game_viz.gml`:
  1. Removed `!_set_mode` guard from `_durations` assignment in `gv_build_measure_nav_map` so set mode also uses snippet durations for authoritative measure/pickup detection.
  2. Added per-segment snippet-duration restore to `gv_rebuild_measure_nav_for_segment`: before calling `gv_build_measure_nav_map`, it now restores `global.score_snippet_durations` and `global.score_units_per_measure` from `global.score_segments_sprites[_seg_idx]`. This fixes all three segment-transition call sites (playhead advance, manual seg_prev/seg_next, and playhead jump) in one place.
  3. Kept the score-canvas structural-duration path in set mode on marker-timing (the attempted set-mode structural override was reverted after it regressed pre-roll visibility and stretched image spans).
- Note: `score_segments_sprites[i].durations` is already populated during set preload in `scr_button_scripts` (was present before this fix). User smoke test on Simon Fraser -> Jig of Slurs indicates the reverted canvas path plus retained nav fixes restored expected behavior.

### Implementation Update (set segment cache restore hardening)
- Refactored duplicated segment-switch cache restore code in `scr_game_viz.gml` into a single helper: `gv_restore_score_segment_cache(_seg_idx, _restore_media)`.
- The helper restores structural metadata (`score_snippet_durations`, `score_units_per_measure`) and optionally draw-time arrays (`score_lane_sprites`, `score_playback_map`, `score_lane_meta`).
- Updated all set segment-switch paths to call the helper (auto-advance, now-line sync jump, and manual seg_prev/seg_next navigation), reducing drift risk between call sites without changing intended behavior.

### Implementation Update (pickup flag architecture — single-tune and set-mode fix)
**Context:** Tunes with an opening pickup bar (e.g. Wings, Rowan Tree) were displaying the pickup as M1 in single-tune mode and throughout sets.

**Root cause chain (in order discovered):**
1. `_measure_starts` builder in `gv_build_measure_nav_map` single-tune path used `_em < 0` to exclude pickup markers — but pickup markers have `measure = 0`, not `< 0`, so they were admitted. This caused `_marker_measure_ms` to be calculated from the tiny pickup duration (~250 ms) instead of a full bar (~2000 ms), producing a wildly wrong `_ms_per_unit` and corrupting the entire structural-duration path.
2. `gv_build_measure_nav_map` snippet path anchored `_t` to the M1 event time without stepping back for the pickup duration — so the pickup snippet was assigned M1's timestamp.
3. `global.score_snippet_durations` was always empty because `scr_score_sprites_load` checked `manifest.snippet_durations` (a flat field that never existed in the JSON) instead of `manifest.snippets[]`.
4. **Root cause:** `scr_score_manifest_read` read only `score/score_images.json`, which has no `has_pickup` or `snippets` fields. The sibling `<TuneName>.score_snippets.json` (which contains both) was never loaded anywhere in GML.

**Fixes applied:**
- **VBA (`Excel - Parse_ABC.txt`):** Both export paths (`ExportEventsToJSON`, `ExportEventsToJSON_ToFile`) now write `has_pickup`, `pickup_offset_units`, `units_per_measure`, `beats_per_measure` into the tune JSON `"tune"` block. `BuildSnippetBundleJSON` writes `has_pickup` at the bundle level.
- **`scr_tune_load.gml` — `scr_score_manifest_read`:** After reading `score/score_images.json`, now opens the sibling `<TuneName>.score_snippets.json`, parses it, and merges `has_pickup`, `snippets[]`, and `units_per_measure` onto the manifest struct. This is the definitive fix.
- **`scr_tune_load.gml` — `scr_score_sprites_load`:** Now reads `manifest.snippets[]` (not `manifest.snippet_durations`) to populate `global.score_snippet_durations` from `snippets[i].duration_units`. Also sets `global.score_has_pickup = bool(manifest.has_pickup) ?? false`.
- **`scr_game_viz.gml` — `gv_build_measure_nav_map` (single-tune path):** Changed `_em < 0` to `_em <= 0` in the `_measure_starts` builder so pickup bar markers (`measure=0`) are excluded.
- **`scr_game_viz.gml` — `gv_build_measure_nav_map` (snippet path):** Pickup detection now reads `global.score_has_pickup` (was a duration heuristic). Time offset applied: when `score_has_pickup` and `_observed_first_measure >= 1`, steps `_t` back by the pickup snippet duration before the loop.
- **`scr_game_viz.gml` — `gv_restore_score_segment_cache`:** Now restores `global.score_has_pickup` from the segment cache struct.
- **`scr_game_viz.gml` — `gv_build_set_measure_nav_all`:** Snapshots and per-segment restores `global.score_has_pickup` from `cache[$ "has_pickup"]`.
- **`scr_game_viz.gml` — score-lane single-tune path:** `_first_is_pickup` reads `global.score_has_pickup`.
- **`scr_game_viz.gml` — score-lane set-mode path:** `_first_is_pickup` reads `_seg_cache_for_dur[$ "has_pickup"]` directly from segment cache struct.
- **`scr_button_scripts.gml`:** Segment cache struct now includes `has_pickup: global.score_has_pickup`. Segment 0 restore also restores `global.score_has_pickup`.

**New global added:** `global.score_has_pickup` (bool) — owner: `scr_tune_load / scr_score_sprites_load`. Documented in WORKSPACE_MAP.md Global State Inventory.

**Confirmed working (smoke tested):**
- Scotland the Brave / Wings / Rowan Tree set of 3 — correct measure numbering throughout.
- Wings single-tune — correct pickup and full-bar numbering.
- Rowan Tree single-tune — correct pickup and full-bar numbering.

**Still pending:**
- Transition tunes (`Dalnahasaig to Strathan Reel` etc.) — `has_pickup` interaction with prior_replace/bridge/follow_replace snippet groups not yet validated.
- Pickup tunes that are not the first tune in a set — `score_segments_sprites[si].has_pickup` must be confirmed correct for each segment; mid-set restore path (`gv_restore_score_segment_cache`) must be exercised.

### Implementation Update (2026-05-26, Dreams Reprise grouped score export + picker sidecar filtering) — COMPLETE

**Root issues addressed:**
- Grouped score-image sidecar export for harmony parts was coupled to `V:` header presence in combined ABC, so some tunes did not emit per-part score bundles.
- Tune library scanner treated generated score sidecars as playable tune JSONs, producing duplicate picker entries with incorrect metadata/part controls.

**Fixes applied:**
- **VBA (`scripts/Excel - Parse_ABC.txt`):** `BuildScoreImageGroupsJSON` now builds per-part score bundles directly from parts-table rows instead of requiring `V:` headers in merged ABC content.
- **VBA (`scripts/Excel - Parse_ABC.txt`):** Added `ResolveScoreGroupPartChannel` mapping `melody -> 2`, `harmony1 -> 3`, `harmony2 -> 4`, `harmony3 -> 5` for deterministic per-part export routing.
- **GML (`scripts/scr_tune_library/scr_tune_library.gml`):** `scr_tune_scan_dir` now excludes score sidecar files `*.score_groups.json` and `*.score_part*.json` in addition to existing `*.score_snippets.json` exclusion.
- **Index cleanup:** Removed stale sidecar entries from `datafiles/tunes/tune_library.json` so existing duplicate picker rows disappear immediately.

**Verification status:**
- Export artifacts for Dreams Reprise are present as expected (`.score_groups.json` plus per-part score subfolders/manifests).
- Tune picker now resolves Dreams Reprise as a single canonical entry (no extra sidecar-derived rows).
- Visual check passed: score images look correct after re-export.
- Scoring behavior remains a runtime playthrough validation item.

**Next-session QA focus:**
- Playthrough sweep for scoring regressions (single tunes + sets).
- Existing pending pickup validations above remain in scope.

### Implementation Update (2026-05-28, timeline score-lane visibility toggle in game info window) — COMPLETE

**Goal:**
- Add a game-info-window control to hide timeline score images while keeping beat/measure marker lanes active.
- Keep control non-interactive during live playback to avoid runtime input overhead and accidental state changes.

**Changes applied:**
- **GML (`scripts/scr_game_viz/scr_game_viz.gml`):** Added `global.timeline_cfg.timeline_score_visibility_mode` default (`0=score+markers`, `1=markers-only`) in `gv_ensure_timeline_cfg_defaults()`.
- **GML (`scripts/scr_game_viz/scr_game_viz.gml`):** Added helper/getter/cycle functions and new UI handlers:
  - `gv_get_timeline_score_visibility_mode()`
  - `gv_should_draw_timeline_score_images()`
  - `gv_cycle_timeline_score_visibility_mode()`
  - `gv_draw_gameinfo_timeline_visibility_panel(...)`
  - `gv_handle_gameinfo_timeline_visibility_click(...)`
- **GML (`scripts/scr_game_viz/scr_game_viz.gml`):** Gated score-image rendering in `gv_draw_timeline_canvas_overlay(...)` using `gv_should_draw_timeline_score_images()`, preserving beat-lane guides/markers and now-line behavior.
- **RoomUI (`roomui/RoomUI/RoomUI.yy`):** Added `gameinfo_timeline_visibility_anchor` instance under `fp_gameinfo_window -> fp_window_body`.
- **Input/draw routing (`objects/obj_field_base/Draw_0.gml`, `objects/obj_field_base/Mouse_7.gml`):** Wired draw and click handling for the new anchor.

**Behavior contract:**
- Button is enabled before playback and in post-play review mode.
- Button is disabled during live playback.
- Score images can be hidden without affecting beat/measure marker rendering.

### Implementation Update (2026-05-28, Phase 1 per-player per-tune notebeam zoom persistence) — COMPLETE

**Goal:**
- Persist and restore notebeam zoom per player per tune for single-tune mode, reusing existing `tune_overrides.json` flow.
- Explicitly leave set mode unchanged in Phase 1.

**Changes applied:**
- **GML (`scripts/scr_scoring/scr_scoring.gml`):** Extended tune override payload read/write to include:
  - `notebeam_measures_ahead`
  - `notebeam_measures_behind`
- **GML (`scripts/scr_scoring/scr_scoring.gml`):** `scoring_tune_override_apply_current(...)` now applies notebeam zoom fields into `global.timeline_cfg` and syncs timeline window via `gv_notebeam_sync_window_from_cfg()`.
- **GML (`scripts/scr_scoring/scr_scoring.gml`):** `scoring_tune_override_save_current(...)` now captures current `global.timeline_cfg.measures_ahead/measures_behind` into tune overrides.
- **GML (`scripts/scr_button_scripts/scr_button_scripts.gml`):** `scr_notebeam_zoom_change(...)` now saves tune overrides after zoom changes when not in set mode.

**Behavior contract:**
- Single tune mode:
  - Zoom changes are saved per tune for the active player.
  - Loading the same tune for that player restores last saved zoom.
- Set mode:
  - No new per-tune zoom save/apply behavior added in this phase.

### Implementation Plan (2026-05-28, beta EXE readiness for zipped-folder distribution)

**Distribution decision:**
- Beta will be distributed as a zipped Windows build folder (Steam-compatible packaging workflow).

**Primary release blocker identified:**
- Runtime path handling still contains developer-machine absolute paths in startup/rebuild/load/log call sites.

**Plan of record:**
- Added dedicated execution doc: `BETA_RELEASE_PLAN.md`.
- Execute in this order:
  1. Path hardening (remove hardcoded dev absolute paths; keep resolver/fallback behavior)
  2. Packaging validation from zipped build on a clean machine/profile
  3. QA gate pass (pending scoring/pickup/transition validations)
  4. RC metadata polish + beta packaging notes

**Start-now task list:**
- Replace startup hardcoded tune root with resolver path.
- Replace manual regenerate hardcoded tune root with resolver path.
- Remove hardcoded absolute tune_library candidate in loader.
- Replace hardcoded absolute `bpm_trace.log` location with resolver path.
- Run zipped-folder smoke test end-to-end.

**Status update (2026-05-28):**
- Completed: first four path-hardening items above (startup, regenerate, loader candidate, bpm trace path).
- Next gate: build + zipped-folder smoke test on clean profile/machine.

**Follow-up fix (2026-05-28):**
- Added `global.tune_library_root_override` (default blank) as a single explicit path override knob for dev/compiler runs.
- Updated `scr_tune_library_get_runtime_root()` to auto-select the first usable root from override + runtime candidates (`datafiles`, `program_directory`, `working_directory`, `tunes`).
- Purpose: preserve machine-agnostic beta behavior while restoring tune visibility when runtime-relative roots are empty in IDE runs.

**Superseded by split-root refactor (2026-05-30):**
- Path resolution now separates content root (`tunes`) from runtime-writable user-data root (`sets/config/debug/performances`).
- Canonical runtime config is now `working_directory + datafiles/config/runtime_paths.json` (legacy files are fallback read-only).

### Implementation Update (2026-05-04, Option 2 fallback boundary lead-in) — COMPLETE

**Phase 1 & 2 (Cases 1 & 3) DONE:**
- Case 1: T2 no pickup → direct handoff (BPM/meter change on beat 1, no lead-in)
- Case 3: T2 has pickup, T1 ends at measure boundary → hold 1 full T2 measure (T2 tempo/meter)
- Authored transition tune always overrides fallback
- Explicit `gap` transition in set JSON overrides fallback

**Phase 3 (Cases 2 & 4) DONE:**
- Case 2: T2 no pickup, T1 ends mid-measure → direct handoff (T1 may already have been deferred; no case currently in tunes)
- Case 4: T2 has pickup, T1 ends mid-measure → hold T1's note to complete T1's measure (at T1's tempo), then T2's pickup aligns to next measure boundary

**Implementation details:**
- `scr_set_compute_boundary_lead_in()` — detects if T1 ends mid-measure; computes hold duration for Cases 2 & 4; generates appropriate countin (or none for Case 4).
- Metronome: Case 3 generates 1-measure count-in at T2's tempo; Case 4 generates no count-in (partial hold in T1 tempo).
- Score image capping: uses `content_end_ms` (tune end before hold) so images don't stretch into the hold window.

**VBA change (`scripts/Excel - Parse_ABC.txt`):**
- Added `measure_count` (= `DownbeatBarCount`) to `tune{}` in both export paths (not actively used yet in GML, but data is present).

**GML changes (`scripts/scr_set_scripts/scr_set_scripts.gml`):**
- `scr_set_compute_boundary_lead_in(_t1_struct, _t1_events, _t2_struct, _t1_bpm, _t2_entry)` — cases 1–4 implemented: detects mid-measure boundaries, returns case-specific hold durations and metronome settings.
- `scr_set_extend_last_note_off(_events, _ms)` — extends last note_off event by _ms.
- `scr_set_preprocess_and_build_playback()` — computes boundary lead-in for all non-transition tune boundaries; extends notes; generates metronome; updates segments with `content_end_ms`.
- `scr_playback_context_build_for_set()` — forwards `content_end_ms` through segment struct copying.

**GML changes (`scripts/scr_game_viz/scr_game_viz.gml`):**
- Duration-based score image layout: uses `content_end_ms` instead of `end_ms` so images cap at tune content boundary, not hold boundary.
- Marker-derived path: adds `seg_content_end_ms` to measure_starts entries.
- Draw loop: caps last image's `_t_end` to `seg_content_end_ms` instead of `seg_end_ms`.

**Bug fixes applied after initial implementation:**
- Case 3 was a separate early-return that inserted a full T2 measure without subtracting the pickup. Removed; Cases 3 & 4 now share the unified formula `hold = remaining - pickup`.
- Pickup phase correction: Scotland the Brave ends at unit 128 (= 16 × 8), which naively modded to 0 (boundary). Added `t1_pickup_ms` subtraction before modulo so the phase is relative to the first downbeat. Result: Scotland→Wings correctly computes hold = 0 (direct handoff).
- Guard added: `max(0, t1_tune_end_ms - t1_pickup_ms)` prevents negative modulo on malformed data.

**Validation scenarios confirmed:**
- Set of 3: tune 1 (no pickup) → tune 2 (no pickup) — Case 1, no lead-in ✓
- Set of 3: tune 1 (no pickup) → tune 2 (has pickup) — Case 3, 1-measure hold ✓
- Scotland → Wings: pickup phase correction → Case 3, hold = 0, direct handoff ✓
- Set with authored gap — fallback should NOT fire ✓
- Set with transition tune — fallback should NOT fire ✓
- 4/4 March set: metronome/score/music aligned across all tunes ✓

### Implementation Update (2026-05-10, latency model kickoff) - IN PROGRESS

Problem statement:
- A single offset is currently carrying multiple latency domains (audio output, visual alignment, input capture, and scoring comparison), which makes calibration drift between play-to-click, play-to-visual, and scoring views.

Architecture rule:
- Keep one canonical timeline for tune events.
- Apply domain offsets only at domain boundaries.

Offset taxonomy (runtime fields):
- `audio_output_offset_ms`: shifts scheduled audio target time.
- `visual_alignment_offset_ms`: shifts visual target time for timeline/notebeam presentation.
- `input_capture_offset_ms`: aligns player input timestamps into canonical timeline time.
- `scoring_compare_offset_ms`: analysis-only comparison offset.

Phase 1 changes completed in code:
- `timing_calibration_ensure_state()` in `scr_tune_scripts.gml` now initializes split offsets and a `jitter_summary` struct.
- `gv_ensure_timeline_cfg_defaults()` in `scr_game_viz.gml` now provides defaults for all split offsets with legacy `player_time_offset_ms` compatibility.
- Event history payloads now carry domain timing fields in both paths:
  - game event path (`tune_scheduler_process_deferred`)
  - player input path (`MIDI_process_messages`)
- End-of-tune cleanup now snapshots RT diagnostics into `global.timing_calibration.jitter_summary` via `timing_calibration_capture_jitter_summary()`.

Phase 1 validation targets (next):
- Confirm no regressions in playback behavior with all offsets at 0.
- Verify event exports include split offset fields for both `source=game` and `source=player`. ✅ Done (2026-05-10)
  - Validated on fresh single-tune and set-mode runs via newest exported CSV + summary JSON artifacts.
  - Confirmed CSV fields: canonical_time_ms, audio_target_time_ms, visual_target_time_ms, input_aligned_time_ms, audio_offset_ms, visual_offset_ms, input_offset_ms, score_offset_ms.
  - Confirmed summary keys: audio_offset_ms, visual_offset_ms, input_offset_ms, score_offset_ms, timing_sample_game, timing_sample_player, has_timing_sample_game, has_timing_sample_player.

Implementation update (2026-05-10, no-legacy policy):
- Team decision: remove legacy offset compatibility and run new split-offset model only.
- Removed `player_time_offset_ms` dependency from runtime calibration/input paths.
- Added `timing_calibration_apply_offsets(...)` as the single apply entrypoint for split offsets.
- Player app settings now persist and restore:
  - `audio_output_offset_ms`
  - `visual_alignment_offset_ms`
  - `input_capture_offset_ms`
  - `scoring_compare_offset_ms`

Implementation update (2026-05-10, calibration bones before UI):
- Added calibration mode/session APIs in `scr_tune_scripts.gml`:
  - `timing_calibration_start_session(...)`
  - `timing_calibration_prepare_draft_from_probe(...)`
  - `timing_calibration_accept_session()`
  - `timing_calibration_cancel_session()`
- Added per-device calibration profile support in state/settings:
  - `timing_calibration_get_device_key()`
  - `timing_calibration_store_current_device_profile(...)`
  - `timing_calibration_apply_profile_for_current_device()`
  - `timing_calibration_build_settings_payload()` / `timing_calibration_hydrate_from_settings(...)`
- `scoring_player_settings_build_payload/load_for_player` now saves/loads `settings.timing_calibration` for per-player persistence.
- Audio scheduling now applies `audio_output_offset_ms` in scheduler due-time computation (timesource + step modes).

Resume checkpoint (2026-05-23, calibration UI prototype wired)
- Settings window now includes a calibration entrypoint button (`obj_settings_calibration_button`) opening `calibration_window_layer`.
- `calibration_window_layer` is present in `RoomUI.yy` with mode/audio/visual rows and summary/status fields:
  - `calibration_mode_field`
  - `setting_field_cal_audio`
  - `setting_field_cal_visual`
  - `calibration_summary_field`
  - `calibration_status_field`
- Calibration dispatcher cases are now active in `scr_button_scripts.gml` for IDs 31/33/34/35/36, and calibration field refresh runs when the calibration layer opens.

Immediate next tasks (Step 3 UI completion + validation)
1. Add and wire remaining calibration action buttons in the calibration window UI:
  - Test preview (`case 33`)
  - Reset defaults (`case 34`)
  - Save profile (`case 35`)
  - Toggle advanced (`case 36`)
  - Apply current-device profile (`case 37`)
2. Do first manual runtime validation pass in Room_play:
  - Open/close calibration window from settings.
  - Verify mode cycling updates text.
  - Verify audio/visual +/- rows update offsets and persist.
3. Verify per-player reload applies saved device profile after restart.

Backlog (Planned but Not Started)
Tune & Data Pipeline
• 	Full metadata support in JSON
• 	Ornament expansion rules (default + tune‑type + user preferences)
• 	Multi‑tune set support
• 	Transition events (rolls, initial E, tune linking)
UI
• 	Scrollable tune picker
• 	Tune filtering, sorting, and tabs
• 	Parts selection window
• 	Metronome configuration window
• 	Analysis window
• 	UI theme system
• 	Dynamic flex‑panel improvements (scrolling, resizing)
Playback & Audio
• 	Multi‑part playback (pipes, harmonies, drums)
• 	Backing tracks
• 	Per‑part mute/solo controls
Scoring & Analysis
• 	Phantom note judge
• 	Embellishment timing judge
• 	Millisecond correctness judge
• 	Phrase‑level rhythm judge
• 	Trend tracking
• 	Exportable analysis reports
Persistence
• 	Save/load user settings
• 	Save play logs
• 	Save scoring history

In Progress
• 	JSON loader rewrite
• 	Play array design
• 	UI flex panel improvements
• 	Tune picker refactor
• 	Controller architecture cleanup

Done
• 	Git workflow fixed
• 	Workspace map created
• 	Controller architecture documented
• 	Basic tune loader working
• 	Project plan vision drafted

🔗 Integration Notes
These notes ensure new systems integrate cleanly with the existing architecture.
Tune Loader
• 	Must normalize events before preprocessing
• 	Must support metadata wrapper in future
• 	Must validate event structure
Preprocessing
• 	Must output a stable  schema
• 	Must handle all parts (pipes, drums, metronome, transitions)
• 	Must precompute all timing and note‑off events
Playback Engine
• 	Must be decoupled from UI
• 	Must use a deterministic time‑source
• 	Must support multiple tracks
UI
• 	All windows must use flex panels
• 	UI logic must be centralized in button scripts or a UI manager
• 	Windows should be modular and independent
Scoring
• 	Judges must operate on logged events, not raw MIDI
• 	Judges must be modular and pluggable
• 	Scoring output must be structured for visualization

🧱 Guiding Principles
• 	Data‑driven: tunes, embellishments, and scoring rules live in external data
• 	Modular controllers: tune, player, UI, MIDI, scoring are separate
• 	Deterministic playback: preprocessing ensures millisecond‑accurate timing
• 	Extensible: new tune types, embellishments, or judges can be added easily
• 	UI consistency: all windows use flex panels and shared components
• 	Maintainability: scripts and objects follow clear naming and separation

🎉 End of Project Plan
This document defines the destination, the architecture, and the path forward.
Your  now becomes the “current state,” while this plan becomes the “future state.”

## Scoring Implementation Checkpoints (2026-03-29)

Checkpoint 1 (complete)
- Added script: scripts/scr_scoring/scr_scoring.gml
- Added objective judge: ms overlap by measure and overall score (0-100)
- Added player_id support (default: "default")
- Added context keying (tune_id + player_id + bpm + swing + part_key)
- Added summary export block: performance_summary.scoring
- Added tune-structure completed tile tint from selected judge measure scores

Checkpoint 2 (complete)
- Added UI helper functions for overview and popup rows:
- scoring_get_ui_overview_rows()
- scoring_get_measure_popup_rows(measure_num)

Checkpoint 3 (next)
- Build scoring panel container adjacent to fp_gameviz_controls + fp_tune_structure
- Top 20 percent = judge overview and selected judge score
- Bottom 80 percent = scrollable judge list with columns: score, best, average
- Click row to expand component metrics and show popup text from scoring helpers

UI Wiring Instructions (next session)
- Panel overview source: scoring_get_ui_overview_rows()
- Measure popup source: scoring_get_measure_popup_rows(measure_num)
- Use selected judge id in timeline_state.score_selected_judge (currently ms_overlap)
- For tune-structure popups: on measure tile click, read measure number from measure_nav_tile_hitboxes and query popup rows
- For judge list rows:
- score = current run score
- best = from tune_history_index contexts[] where context id matches selected run context
- average = running average over matching contexts[] plays
- Keep panel read-only in first pass (no editing controls)

Validation Steps After UI Hookup
- Play one tune fully, wait for review mode, confirm completed tiles are color-tinted by score
- Export history and verify summary JSON includes scoring and player_id fields
- Re-run same tune/context and verify history index context plays_count increments
- Click at least 3 measures and verify popup strings are stable and non-empty

---

## Set System Spec (2026-04-05)

### What is a Set
A set combines multiple tunes into a continuous playback session. Sets are used both for game variety and to practice competition sets as played on bagpipes. Duration is typically 3–8 minutes. Each tune may have individual settings (BPM, swing, gracenote timing). Tunes flow smoothly from one to the next.

### JSON Format
Sets live in `datafiles/sets/`, one JSON per set, filename = set slug. Sets are shared across all players (not per-player). Current schema:

```json
{
  "set": {
    "title": "March Strathspey Reel",
    "id": "example_msr",
    "description": "...",
    "playback_overrides": { "bpm_percent": 1.0, "gracenote_override_ms": null }
  },
  "tunes": [
    {
      "filename": "Scotland_The_Brave.json",
      "bpm": 88,
      "swing": "1.0",
      "transition": { "type": "gap", "beats": 4 }
    },
    ...
  ],
  "ending": { "type": "none" }
}
```

### Repeats
No dedicated `repeats` field. To repeat a tune, add it multiple times in the `tunes` array.

### Player BPM/Swing/Gracenote Overrides
Sets define defaults per tune. At runtime the player can override BPM, swing, and gracenote timing per tune before starting. These overrides are applied on top of the set defaults but are not saved back to the set JSON.

### Preprocessing Strategy
Preprocess all tunes and transitions before play starts (Strategy A — offset-and-stitch). Each tune is preprocessed independently at 0-based time; timestamps are then shifted by `previous_tune_end_ms + transition_duration_ms` and merged into a single event stream stored at `global.playback_events`. This happens at set-load time, before entering the playroom, with a loading indicator if needed.

### Transition Types
Each tune entry carries a `transition` field controlling what happens after that tune ends:

| Type | Description |
|---|---|
| `direct` | Next tune starts immediately |
| `gap` | Empty metronome gap of N beats at the next tune's BPM/meter |
| `mini_tune` | A short clip (external JSON fragment, same format as tune events) is inserted; has its own BPM/meter |
| `alt_ending` | Replace the last measure(s) of the current tune before the transition |

`alt_ending` works by: loading the alt-ending JSON fragment, locating the `last_measure_marker` / last measure with bagpipe notes in the main tune event array, and splicing the replacement events in before stitching. If a tune has trailing blank measures/beats (no bagpipe notes) those are stripped first.

A transition may combine options, e.g. alt_ending + gap + mini_tune.

### Ending
The `ending` field controls what happens after the last tune. `"type": "none"` means nothing. Future types: `gap`, `mini_tune`, `alt_ending`.

### Beat Continuity
When BPM and meter are identical across a `direct` transition, the metronome beat count continues without reset. No beat-1 accent or visual flicker at the boundary. The transition gap (when present) communicates rhythm changes via the metronome during that space.

### Performance History
- Individual tune summaries are written as normal (keyed per tune + player + BPM + swing).
- A `set_summary.json` is written to `datafiles/config/players/{player_id}/sets/` after a **full** set completion, aggregating per-tune scores.
- Each tune summary written during a set includes a `set_id` field so all performances of a set can be filtered from history.
- Mid-set abandon: completed tunes score independently; the set-level summary is **not** written unless the full set is completed.

---

## Set System — Implementation Status (2026-04-05)

### Done
- Set JSON format (`datafiles/sets/`, `example_msr.json`)
- `scr_set_preprocess_and_build_playback()` — offset-and-stitch preprocessing at load time
- `scr_playback_context_build_for_set()` — populates `global.playback_context` with segment data; all `bar_events` shifted to absolute time with all time fields (`time`, `time_ms`, `timestamp_ms`, `expected_ms`) synced
- `global.playback_context` architecture (`mode`, `segments[]`, `active_segment`) — single tune = set of 1
- Transition types: `direct` and `gap` implemented
- Tune structure panel: shows one segment at a time with title strip and prev/next arrows
- Segment auto-advance during playback
- Segment-aware scoring: `scoring_build_ms_overlap_summary` scores each segment independently, stores `score_by_segment[]` in `timeline_state`
- Segment-aware tile colours (`scoring_get_measure_visual_style`)
- Segment-aware judge panel / popup (`scoring_get_panel_focus`, `scoring_find_measure_result`, `scoring_get_detail_popup_rows`)
- Measure gap fix: `seg_bar_events` now includes all events with `measure >= 1`, not just bar/beat markers

### Done (updated 2026-05-03)
- `gv_get_current_planned_measure` — Priority 1 path uses `measure_nav_entries` (set-aware); fallback full-scan only triggers when nav entries are absent. Acceptable.
- `gv_review_jump_to_measure` — uses `measure_nav_entries` for target lookup (set-aware); `measure_ms` only used for scroll-offset math, acceptable for single-tempo sets.
- **Set picker UI** — `view_mode = "sets"` toggle live in `scr_tune_library`; left pane = filtered tune list, right pane = set builder slots; "Sets →" button switches modes. Set builder in `scr_set_scripts` handles add/remove/reorder.
- **Set name / current tune name in gameinfo window** — `scr_gameinfo_update_title(_seg_index)` in `scr_set_scripts` formats "Set Title — Tune Title" in set mode and pushes to `global.gameinfo_title[0]`. Called on segment auto-advance and now-line sync.

### In Progress / Deferred
- **Score canvas set-mode measure-count reconciliation** — The "too many / too few starts" adjustment pass runs only in `!_set_mode`. Per-segment snippet-duration primary path produces exact count when cache is populated; fallback (event-marker scan, no reconciliation) still possible for segments missing duration data — pickup miscount on canvas possible in that case.
- **Beat-anchor guide line validation** — `score_lane_anchor_guides_enabled` draw path implemented in `scr_game_viz` and normalized in `scr_tune_load`; not yet validated in-engine (runtime rendering not smoke-tested).
- **`gv_review_jump_to_measure` offset for mixed-tempo sets** — scroll-offset calc uses single-tune `measure_ms`; view may land slightly off-center for wide tempo-spread sets. Low priority.

### Not Yet Started

**Per-tune runtime overrides UI**
- When a set is selected, player can adjust BPM %, swing, gracenote per tune before pressing Play.
- These are applied at preprocess time and not persisted to the set JSON.

**Transition types: `mini_tune`, `alt_ending`**
- `mini_tune`: load a small event JSON, preprocess it, offset-and-stitch between tunes.
- `alt_ending`: strip trailing blank measures from main tune events, splice in alt-ending events.
- Both require external authoring of the event fragments (ABC/Excel export pipeline) for now; in-game authoring is future scope.

**Judge scope toggle (set overall vs per-tune)**
- The judge panel shows per-segment scores when switching segments.
- Need an explicit toggle: "Set overall" vs "Tune N" so the player can compare aggregate vs per-tune performance without navigating the structure panel.

**Performance history — set-level summary**
- Write `set_summary.json` on full-set completion.
- Tag individual tune summaries with `set_id`.
- Mid-set abandon: write completed tune summaries without set summary.

**Set library index**
- Analogous to `tune_library.json` — a `set_library.json` index scanned at startup from `datafiles/sets/`.
- Enables filtering, sorting, and display in the picker without re-reading every set JSON at runtime.



## Cleanup Backlog

Observations collected during full-codebase annotation (annotation pass, 2025).

1. **Duplicate thin wrappers � metronome:** metronome_normalize_time_sig and metronome_get_effective_quarter_bpm in scr_metronome.gml are direct passthroughs to identically-named functions in scr_timing_utils.gml. Consolidation candidate � consider inlining or removing the wrapper layer.

2. **Another wrapper chain:** 	une_get_effective_quarter_bpm in scr_preprocess_tune.gml delegates directly to 	iming_get_effective_quarter_bpm. Same consolidation candidate.

3. **Empty stub file:** ~~scr_tune_preprocess.gml contains no functions.~~ **RESOLVED:** `scripts/scr_tune_preprocess/` deleted (April 2026).

4. **Dead code block in scr_tune_scripts.gml:** ~~tune_metronome_build_pattern, tune_get_total_ms, and tune_build_events inside a /* */ block comment.~~ **RESOLVED:** Entire unclosed block comment (lines 1615–1743) removed (April 2026). All three were dead — inside an unclosed `/*` with no callers outside the comment.

5. **old_scr_tune_library:** ~~The file holds hardcoded tune data predating the JSON library.~~ **RESOLVED:** `scripts/old_scr_tune_library/` deleted; removed from .yyp and resource_order (April 2026).

### Loop Pickup Timing Update (2026-05-12)

- Fixed single-tune loop template construction in `scr_button_loop_build_playback_events` so pre-bar pickup events attached to selected measures are repeated inside each loop iteration (not only in the one-time prefix).
- Loop cycle timing is now pickup-aware: iteration window starts at pickup time when present, so the loop naturally includes required spacer time before the next downbeat when needed.
- Added debug field `pickup_lead_ms` in the loop build log line for quick verification during regression runs.
- Validation target for next QA pass:
  - Initial pickup loops: pickup should repeat every iteration with no visual/audio stretch.
  - Internal pickup loops: if a selected measure has pre-bar pickup content, it should repeat per cycle with stable measure alignment.

### Loop Score-Lane Pickup Alignment (2026-05-12)

- Updated single-tune loop-runtime score-lane timing in `scr_game_viz` so each rendered measure can start at the earliest pre-boundary event tagged to that same measure.
- This keeps loop visual lead-ins attached to their intended measure image without changing event scheduling, marker generation, or playback callbacks.
- Scope is intentionally narrow for runtime cost control:
  - runs only in single-tune loop runtime (`!set_mode && loop_runtime_active`),
  - uses existing in-memory planned events,
  - no new globals, caches, file IO, or per-frame allocations outside existing arrays.
- Validation target for next QA pass:
  - Loop subset not starting at measure 1 (e.g. Aros Park 9-12): opening lead-in should render as part of loop entry instead of disappearing/stretching.
  - In-loop pre-bar lead-ins should render with their attached measure image.

---

## Calibration/Latency: Future Consideration (2026-05-13)
- Current calibration probe measures total round-trip latency (audio output, visual, input capture, human delay).
- Scheduler compensates for audio output latency using `audio_output_offset_ms` as measured by the probe.
- If human delay is inconsistent, an independent audio output latency measurement (e.g., by routing audio out to audio in and logging trigger/detect delta) could provide a strong, stable baseline for prescheduling.
- For now, continue with probe-based approach, but revisit the value of separate audio latency measurement after further user testing.
- If implemented, set `audio_output_offset_ms` directly from measured value, and use probe to focus on visual/input lag only.
- Add a project review item: **Reconsider separate audio latency measurement for improved baseline and compensation accuracy.**

---

## Development Workflow Hardening (Lesson from Phase 1 Calibration)

**Problem**: Phase 1 calibration refactor touched core timing/offset paths and accumulated dead code that wasn't fully rolled back, causing a crash on fresh save load.

### Guidelines for Future Major Refactors

#### 1. **Feature-flag risky changes, don't merge to main until proven**
- Use a dedicated \eature/\ branch for experiments that rewire core systems
- Require explicit feature flag to activate  
- All code paths must compile cleanly and pass tests
- Do not commit dead code (commented-out sections, unreachable paths)

#### 2. **Version checkpoints frequently**
- After every 2�3 working hours on a risky refactor, create a temporary commit and test end-to-end
- Test: launch game, play a tune, close cleanly
- Never let uncommitted work pile up

#### 3. **Separate concerns**
- Timing offsets are **core** � touch only in isolation
- Calibration logic is **experimental** � keep in separate functions
- Do not weave calibration into scoring/MIDI/event paths
- Make calibration-aware behavior optional via parameters, not embedded

#### 4. **Compilation validation before every commit**
- Run full project compile
- Zero errors before committing � fix warnings about unreachable code immediately
- Use documentation tags (\@reads\, \@writes\, \@callers\) to make dependencies explicit

#### 5. **Rollback checkpoints**
- Tag stable releases: \_stable_precompile\, \_before_calibration_experiment\, etc.
- If refactor fails (>2 hours rework), revert to the last tag
- Document the reset in PROJECT_PLAN.md

#### 6. **Per-feature testing checklist**
Before declaring a refactor done:
- [ ] Game launches (main menu visible)
- [ ] Single-tune playback (load, play, stop, review)
- [ ] Multi-tune set playback
- [ ] Settings persist across restart
- [ ] Event export works (CSV/JSON in datafiles/performances/)
- [ ] No stale profiles break new profiles

#### 7. **Code review before merge**
- For changes >100 lines touching core systems, require second review
- Check for dead code, proper documentation, redundancy

---

## Next Steps (Phase 2: Calibration Redesign)

**Current state**: Timing offsets work, profiles persist, baseline stable (2026-05-17).

**Option A: Manual Offset Editing** (faster, lower risk)
- Add +/- buttons for audio/visual/input offsets in settings
- User tweaks by ear while playing reference tune
- Persist immediately

**Option B: Flash/Click Subtraction** (higher complexity, better UX)
- Visual test: tap when you see flash (V+I+R)
- Audio test: tap when you hear click (A+I+R)
- Derive audio offset via subtraction (reaction cancels out)
- Requires MIDI loopback or external hardware

**Recommendation**: Start with **Option A**, move to **Option B** if needed.

---

## Experimental Branch Plan - Minimal Live Processing (2026-05-28)

**Branch:** `experiment/minimal-live-processing-phase1`

### Goal
- Reduce live-play processing load while preserving timing accuracy and score correctness.
- Keep planned tune events available for scoring until loop-iteration dependencies are replaced.
- Provide objective, repeatable benchmark evidence before any live-ingest suppression.

### Phase Gates

#### Phase 1 (implemented on branch)
- Add export-time filter only:
  - `global.EVENT_HISTORY_EXPORT_INCLUDE_GAME_EVENTS` (default `true`)
  - When `false`, CSV export excludes `source="game"` rows.
- Keep live `EVENT_HISTORY` ingestion unchanged (no scoring risk).
- Add benchmark context metadata to export summaries via `event_history_get_export_info()`:
  - MIDI input/output device names
  - scheduler mode and game step fps
  - manual labels for power mode and MIDI activity level

#### Phase 2 (blocked by dependency)
- Optional future suppression of live planned-event writes (`source="game"`) only after loop scoring no longer derives iteration windows from `EVENT_HISTORY` game rows.
- Must replace iteration window derivation with scheduler-native/segment timeline windows first.

### Objective Benchmark Protocol (2x2x2 matrix)

Run each condition with same tune/tempo profile and collect p50/p95/p99/max metrics.

Factors:
- Audio interface: `onboard` vs `external`
- Power mode: `balanced` vs `high_performance`
- MIDI activity: `idle` vs `active_input`

Metrics:
- scheduler lateness (`scheduler_late_ms`)
- controller step interval (`controller_step_interval_ms`)
- MIDI process time (`midi_process_ms`)
- MIDI poll skew/delay diagnostics (`raw_skew_ms`, poll delay)

Run tagging fields:
- `global.PERF_BENCHMARK_POWER_MODE_LABEL`
- `global.PERF_BENCHMARK_MIDI_ACTIVITY_LABEL`
- `global.PERF_BENCHMARK_NOTES`

Acceptance guidance for Phase 1->2 decision:
- No regression in p95/p99 scheduler lateness under matched conditions.
- No regression in score output consistency across repeated runs.
- Export payloads include sufficient run context for cross-condition comparison.

### Live-Work Migration Map (what moved where)

- Planned-event visibility for external analysis:
  - Before: always exported in CSV.
  - Phase 1: export-selectable via `EVENT_HISTORY_EXPORT_INCLUDE_GAME_EVENTS`.
  - Live logging remains on for correctness.

- Environmental test context:
  - Before: implicit/manual notes outside files.
  - Phase 1: captured in summary `benchmark_context` metadata.

- Live-path removal policy:
  - Do not remove a live-path item until there is a pre-play or post-play replacement with equivalent correctness guarantees.

### Audio Backend Migration Kickoff (2026-06-05)

Objective:
- Introduce a safe, source-agnostic output scaffold without regressing current MIDI-first behavior.
- Start with metronome-only sample routing while keeping all other channels on MIDI.

Phase 0 (completed in this checkpoint):
- Added backend mode globals in `obj_game_controller` Create with MIDI-safe defaults:
  - `global.PLAYBACK_AUDIO_BACKEND_OPTIONS = ["midi", "hybrid_metronome_sample"]`
  - `global.PLAYBACK_AUDIO_BACKEND = "midi"` (default)
- Added metronome sample config globals (safe placeholders):
  - `global.METRONOME_SAMPLE_SOUND_EMPHASIS = -1`
  - `global.METRONOME_SAMPLE_SOUND_NORMAL = -1`
  - `global.METRONOME_SAMPLE_PRIORITY = 5`
- Added playback start diagnostics to include selected `audio_backend` in PLAY_START perf marker.

Phase 1 (metronome sample pilot, started):
- Added output routing helpers in `scr_tune_scripts`:
  - `playback_audio_backend_get()`
  - `playback_should_use_metronome_sample_sink()`
  - `playback_emit_metronome_sample(_velocity)`
- Updated `script_tune_callback_batched()` dispatch path:
  - metronome channel note events can route to sample sink when backend is `hybrid_metronome_sample`
  - if sample asset is missing/invalid, event falls back to MIDI send
  - non-metronome channel behavior remains unchanged (MIDI)
  - marker/deferred/history capture behavior remains unchanged

Current safety model:
- Default build behavior remains identical (`PLAYBACK_AUDIO_BACKEND = "midi"`).
- Hybrid mode is opt-in and fail-safe: missing sample assets do not break playback and do not suppress MIDI for non-metronome channels.

Remaining Phase 1 tasks:
1. Wire concrete metronome sample resources (`sounds/*`) and set valid sound asset IDs in globals.
2. Add optional settings UI surface to switch backend mode and sample IDs safely.
3. Run matched validation passes (single tune + set mode):
   - MIDI mode baseline
   - hybrid mode with valid samples
   - hybrid mode with sample intentionally missing (confirm MIDI fallback)

Audio branch pause / pickup cue:
- Safe stop point reached: backend scaffold, hybrid metronome routing, docs, and fallback behavior are in place.
- Resume cue for the next audio session: "Return to audio path development. Start by wiring path/resource-backed metronome sample assets into `METRONOME_SAMPLE_SOUND_NORMAL` and `METRONOME_SAMPLE_SOUND_EMPHASIS`, add a UI/backend toggle, then validate MIDI baseline vs hybrid sample mode."
- Until sample assets exist, treat further audio-path work as secondary infrastructure only; primary execution focus returns to scheduler/controller/MIDI hot-path optimization.

Optimization resume (2026-06-06):
- Next concrete pass resumes on `MIDI_process_messages()` in `scr_MIDI.gml`.
- Narrow hypothesis: remaining easy win is reducing empty-frame work plus repeated per-message byte fetch/branch overhead before moving back to scheduler callback work.

Post-pass verification snapshot (2026-06-06):
- User confirmed set playback remained behavior-safe after the MIDI hot-path pass.
- Recent `testset` runs (2 segments) remained in a strong envelope:
  - `controller_step_interval_ms p95` around `2-3`
  - `scheduler_late_ms p95` around `2`
  - `midi_process_ms p95` around `0.099-0.130`
- Recent `G4 Medley` snapshot also shows low controller p95 (`2`) with occasional scheduler spike bursts (`spike_count` elevated on some runs).
- Perf-log context indicates repeated `SCHED_SPIKE` bursts with `deferred_pending=0`, suggesting the next optimization target should shift from MIDI parsing to scheduler lateness resilience / dispatch timing behavior.

Next concrete target after this checkpoint:
1. Focus on `script_tune_callback_batched()` lateness handling in `scr_tune_scripts.gml` (timesource path), not further `MIDI_process_messages()` parsing changes.
2. Keep changes narrow and measurable, then re-run one matched set capture and compare `scheduler_late_ms`/`spike_count` against this snapshot.

Set-zoom motion stabilization checkpoint (2026-06-06):
- Implemented stable set-mode notebeam ms window in `gv_notebeam_sync_window_from_cfg()`.
- Behavior:
  - in set mode, lock `ms_ahead/ms_behind` from the first resolved segment window and keep that constant across segment transitions;
  - if source zoom inputs (`measures_ahead/measures_behind`) change, refresh the lock;
  - outside set mode (or when disabled), preserve existing measure-based behavior as fallback.
- Added cfg default `timeline_cfg.notebeam_set_stable_ms_window = true` and reset lock fields on new timeline bind (`gv_bind_timeline_on_tune_start`) to avoid stale carry-over between runs.
