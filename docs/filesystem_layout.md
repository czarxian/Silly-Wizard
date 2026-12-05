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

Accept rejects an existing workspace or built-in identity and an occupied destination. It copies verified artifacts and any existing score assets to a new workspace folder and publishes the manifest last. Missing roots and unreadable or invalid discovered manifests block acceptance; GameMaker's directory enumeration cannot distinguish an inaccessible directory from an empty one, so identity checks cannot guarantee detection inside an unenumerable directory. The candidate-path score batch is not copied and rendering is not run automatically. A copy failure can leave an undiscoverable, manifest-less destination, whose path is reported in debug output for cleanup. The owner validated Accept/Cancel and both library collision checks in the IDE.

## scr_path API

`scr_path(category)` returns a normalized directory path ending with `/` for these categories: `tunes`, `tunes_builtin`, `data`, `config`, `players`, `sets`, `performances`, `debug`, `exports`, `calibration`, and `library`.

`scr_path_ensure_dir(category)` creates a writable category. `scr_path_ensure_parent_dir(filepath)` creates a file destination's parent directories. Both reject writes to `tunes_builtin`.

`scr_path_is_ide_runtime()` detects the IDE only by the existing `GMS2TEMP` marker in `working_directory`.

## Migration and Startup

Startup calls `scr_paths_migrate()`. It ensures every writable category, copies legacy LocalAppData `Silly_Wizard/datafiles/` categories into their fixed destinations once, and records completion in `data/config/layout_v2_migrated.json`. This migration is one-way; normal runtime lookup does not use the old layout.

## Settings and Packaging

The Settings UI displays the fixed Tune Workspace path and does not offer root selection or reset controls. There are no configurable root overrides or `runtime_paths.json` files.

Packaged builds include read-only `tunes_builtin/` and static library seeds. The writable Tune Workspace and `data/` directories are runtime-created under LocalAppData and are not included files.

## Packaged Score Renderer Foundation (Pending)

**Paused and unregistered:** the extension and smoke-test script are not active GameMaker resources, and their controller hooks are removed. Their files and the loose bundle are preserved outside GameMaker resource directories in `tools/score_renderer/paused_extension/`, `paused_smoke/` and `paused_bundle/`. The instructions below describe the earlier experiment, not an available feature; do not run them while this work is paused.

The Windows smoke-test foundation uses the existing `abc_to_png.js` renderer, not a replacement. Surviving VS Code creation history records its creation on 2026-04-13 for this project's measure-image export using abcjs, jsdom and resvg; subsequent project chat edits refined it. An earlier abc2svg experiment is distinct from this renderer. The owner has accepted this provenance.

The experimental archive contains a private Node.js 24.14.1 executable, the renderer and npm lockfile, abcjs 6.6.2, jsdom 29.0.2, resvg 0.47.0, fixture files and `component.json` with versions and hashes. The `ScoreRenderer` Windows extension starts only the fixed smoke command with `CreateProcessW`, without a shell or requesting elevation, and captures output and exit status. It removes inherited `PATH` and `NODE_*` variables; the renderer invokes its sibling `resvg.exe` directly. The child inherits the game's security context.

The renderer's project-specific code is distinct from its third-party dependencies. abcjs and jsdom are MIT-licensed; resvg is MIT/Apache-2.0; Node.js includes its own license and third-party notices. The bundle includes npm package license files, a separate saxes notice, Node/resvg texts and the collected resvg crate notices in `score_renderer/licenses/`. The lockfiles record dependency versions; redistribution must retain the applicable notices and licenses for all dependencies.

`tools/score_renderer/build-archive-probe.ps1` checks component hashes, dependency versions, fixtures and notices, then packages the existing bundle as `extensions/ScoreRenderer/score_renderer_probe.zip`. It refuses to overwrite an existing archive. The archive's root folder is `score_renderer_archive_probe/`, distinct from the loose `datafiles/score_renderer/` source, so a smoke pass cannot come from that source. The extension's archive entry enables **Uncompress on build** for Windows; this remains an experiment until GameMaker's IDE and Windows build behavior are verified. Do not use the older `register-bundle.js` for this probe; it registers individual Included Files.

`tools/score_renderer/test-launcher.ps1` exercises the native launcher without GameMaker, optionally against an extracted bundle via `-Bundle`. The native extension source is `tools/score_renderer/renderer_launcher.cpp`; rebuilding its Windows x64 DLL requires a C++17 Windows toolchain. Earlier bulk registrations did not persist, but the writer was not identified; a later single-entry monitored test observed no subsequent write.

### Manual archive probe

1. Run the project in the IDE with the Windows target. Outside live playback, press Ctrl+Shift+F9. Record the completion message and attempt folder. The output log reports the archive-probe bundle path; `running.json` and `result.json` record it as `bundle_path` once an attempt is created.
2. Before closing the IDE run, compare the deployed folder against the archive from a PowerShell prompt in the project root, substituting the recorded path:

   ```powershell
   .\tools\score_renderer\verify-archive-probe.ps1 -DeployedBundle "<bundle_path>"
   ```

   The verifier checks every archive entry against the deployed folder, including exact path case and SHA-256, and rejects missing or extra files. A smoke pass alone is not evidence that every file was deployed.
3. Build a Windows package and repeat the same smoke and folder comparison against its own `bundle_path`. Preserve the IDE and packaged results separately. If GameMaker rejects the archive, fails to extract it, or produces a different directory layout, report the build/output log and stop; do not assume the approach works.

Each smoke attempt is under `%LOCALAPPDATA%/Silly_Wizard/data/debug/renderer_smoke/` and should contain `result.json`, `render.log`, `score_images.json`, and `m000.png` through `m002.png`. A start record without a result indicates an interrupted attempt, not success. Run both tests without relying on system Node/resvg or PATH; the native launcher regression deliberately tests empty PATH and hostile `NODE_OPTIONS`. No candidate Score UI, audio preview or acceptance is provided by this probe.