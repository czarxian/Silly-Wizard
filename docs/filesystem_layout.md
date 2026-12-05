# Filesystem Layout

Silly Wizard uses one fixed Windows filesystem layout. GML obtains category directories only through `scr_path(category)` in `scripts/scr_paths/scr_paths.gml`.

## Writable Tune Workspace

All player and generated tune artifacts live under:

```text
%LOCALAPPDATA%/Silly_Wizard/tunes/
  <Tune>/
    raw.abc
    prepared.abc
    compiled/<Tune>.compiled.json
    tune.meta.json
    score/
      score_images.json
      *.png
    images/
```

The workspace also contains `_incoming/` for developer ABC ingestion. Workbench candidate ingestion writes separately under `data/tune_candidates/`, outside this tree and library discovery.

## Built-in Tunes

Built-in examples are read-only under `working_directory/tunes_builtin/` in IDE and packaged runs. Their source files live under the project's `datafiles/tunes_builtin/` and must be registered as Included Files for staging. Built-in tune folders use the same internal artifact structure as workspace tunes, but loading them must not rebuild a missing compiled cache or rewrite a manifest. The owner validated staged IDE discovery and Accept, including built-in and writable collisions; packaged execution still requires runtime validation.

## Persistent Data

All non-tune persistent data lives under `%LOCALAPPDATA%/Silly_Wizard/data/`:

```text
data/
  config/
    players/<player-id>/
  tune_candidates/
    candidate_<n>/
      render/attempt_<unique>/
        prepared.abc
        settings.json
        render.log
        score_images.json
        *.png
      tune/
        raw.abc
        prepared.abc
        compiled/
        tune.meta.json
        score/
  sets/
  performances/
  debug/
  exports/
  calibration/
  library/
```

`library/` stores runtime copies of static library files such as `rhythm_rules.json` and `Embellishment Library.csv`.

Successful candidates use the normal tune layout inside `tune/`; the active candidate's identity and diagnostics live only in memory. Game startup has no active candidate, and old folders and legacy selection markers are never used to restore one. New imports use an unused numbered directory. Cancel, replacement and successful Accept remove the current slot; failures are reported, and older inactive folders are not automatically removed. Rejected candidates can lack a tune manifest.

Successful candidate ingestion starts asynchronous per-voice score rendering in isolated attempts.
Only after all manifests, mappings, written-image counts and physical PNG dimensions validate
are manifests and listed PNGs promoted to `tune/score/<voice>/`. Rendering failures are visible
but do not invalidate ingestion. Accept waits for rendering to drain; Cancel and replacement
cancel and drain it before deleting the slot. Accept copies only revalidated score manifests
and PNGs, not render attempts, settings, logs, SVGs or BATs. A failed score is omitted; an
incomplete destination score must be removed before the tune manifest can be published.

Accept rejects an existing workspace or built-in identity and an occupied destination, and
publishes the tune manifest last. Missing roots and unreadable or invalid discovered manifests
block acceptance; GameMaker's directory enumeration cannot distinguish an inaccessible directory
from an empty one. A copy failure can leave an undiscoverable, manifest-less destination, whose
path is reported in debug output for cleanup. The owner validated automatic rendering,
multipart Score, Preview, Accept, retained score assets, rediscovery after restart, and
failure followed by Accept without Score.

## scr_path API

`scr_path(category)` returns a normalized directory path ending with `/` for these categories: `tunes`, `tunes_builtin`, `data`, `config`, `players`, `sets`, `performances`, `debug`, `exports`, `calibration`, and `library`.

`scr_path_ensure_dir(category)` creates a writable category. `scr_path_ensure_parent_dir(filepath)` creates a file destination's parent directories. Both reject writes to `tunes_builtin`.

`scr_path_is_ide_runtime()` detects the IDE only by the existing `GMS2TEMP` marker in `working_directory`.

## Migration and Startup

Startup calls `scr_paths_migrate()`. It ensures every writable category, copies legacy LocalAppData `Silly_Wizard/datafiles/` categories into their fixed destinations once, and records completion in `data/config/layout_v2_migrated.json`. This migration is one-way; normal runtime lookup does not use the old layout.

## Settings and Packaging

The Settings UI displays the fixed Tune Workspace path and does not offer root selection or reset controls. There are no configurable root overrides or `runtime_paths.json` files.

Packaged builds include read-only `tunes_builtin/` and static library seeds. The writable Tune Workspace and `data/` directories are runtime-created under LocalAppData and are not included files.

## Bundled Score Renderer (Runtime Validated)

Automatic candidate rendering is complete. Phase 1 establishes
`tools/score_renderer/abc_to_png.js` as the authoritative exporter. It uses the existing
abcjs/jsdom engraving path and sibling `resvg.exe`, preserves image-generation semantics,
reports rasterization failures explicitly, and records physical PNG dimensions.

`tools/score_renderer/build-archive-probe.ps1` builds
`extensions/ScoreRenderer/score_renderer.zip` using the existing ignored `paused_bundle/`
as the executable/dependency supply, not as an independently maintained exporter source.
It checks pinned Node/resvg SHA-256 values and all 39 locked package versions, packages
the authoritative exporter/lockfile, and creates fresh component hashes. It refuses to
overwrite an existing archive. It emits explicit directory records with directory attributes,
parents before children, before any files. GameMaker's first extraction attempt failed on
the initial file because the original file-only ZIP omitted its parent directory records.
The internal `score_renderer/` layout is unchanged.
No installation or downloads are performed.

The archive contains:

```text
score_renderer/
  node.exe
  resvg.exe
  abc_to_png.js
  package-lock.json
  component.json
  node_modules/
  licenses/
```

Existing notices are retained unchanged. Launcher-test fixtures are embedded in the test;
they are not runtime bundle files. The renderer archive excludes old launcher binaries,
PDB/import-library files, BATs, paused smoke resources and the previous probe archive;
the extension registers none of them. Pre-existing tune Included Files edits are untouched.

The registered `ScoreRenderer` extension contains the Windows **Uncompress on build**
archive and the fixed-purpose launcher DLL. The DLL atomically assigns each renderer process
to a kill-on-close Windows job at creation; polling never waits for process exit. It terminates
remaining descendants on renderer failure or cancellation, and process exit closes the job.
The required deployed root is `working_directory/score_renderer/` in both IDE and packaged
execution, with no checkout, installed-Node or PATH fallback. Startup prints
`[SCORE RENDERER] deployment_root=...` so the owner can locate it in either run.

### Owner deployment validation

1. Open the project in GameMaker and run the Windows target in the IDE. Confirm the project
   still opens/runs, and record the startup `deployment_root`.
2. Before closing that run, compare its deployed folder against the archive from a PowerShell
   prompt in the project root:

   ```powershell
   .\tools\score_renderer\verify-archive-probe.ps1 -DeployedBundle "<deployment_root>"
   ```

   The verifier checks every archive entry against the deployed folder, including exact path case and SHA-256, and rejects missing or extra files. A smoke pass alone is not evidence that every file was deployed.
3. Build/run a Windows package and repeat the comparison against its own `deployment_root`.
   Preserve IDE and packaged results separately. If opening/building fails, the archive is
   not extracted, or its location differs, report the GameMaker logs and stop before changing
   the deployment strategy.

The verifier first checks the explicit root and parent directory records, directory attributes
and entry order, then checks every file's path, case and SHA-256 and rejects missing/extra
files. It can check archive structure alone:

```powershell
.\tools\score_renderer\verify-archive-probe.ps1 -StructureOnly
```

The owner reports the archive verifier passed in both the GameMaker IDE and a packaged
Windows EXE. The rebuilt archive has 261 directory records and the same 2,091 file paths/payload hashes.
Agent-side directory-driven extraction passed without implicitly creating any file's parent.
Structural regression checks reject the original file-only archive, missing and late parents,
an incorrect root and missing directory attributes. The extracted bundled renderer previously passed
empty-PATH/Unicode-path rendering, three smoke PNGs, byte-identical regeneration of all
36 A Hundred Pipers PNGs with unchanged corrected metadata/mappings, and explicit failure
tests. The owner separately verified archive deployment and automatic rendering in both
environments. Manual cancel-during-render was impractical because rendering completed too
quickly; isolated cancellation and process-tree tests passed without an artificial delay.