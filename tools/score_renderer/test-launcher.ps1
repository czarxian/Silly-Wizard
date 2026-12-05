param(
    [Parameter(Mandatory = $true)][string]$Bundle,
    [Parameter(Mandatory = $true)][string]$Launcher,
    [Parameter(Mandatory = $true)][string]$TestRoot,
    [switch]$ExitProbe
)

$ErrorActionPreference = 'Stop'
$repository = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$bundle = (Resolve-Path -LiteralPath $Bundle).Path
$dll = (Resolve-Path -LiteralPath $Launcher).Path
$source = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class ScoreRendererTest {
    [DllImport(@"DLLPATH", CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr score_renderer_attempt_create(byte[] root);
    [DllImport(@"DLLPATH", CallingConvention=CallingConvention.Cdecl)] public static extern double score_renderer_start(byte[] bundle, byte[] attempt, double width);
    [DllImport(@"DLLPATH", CallingConvention=CallingConvention.Cdecl)] public static extern double score_renderer_poll();
    [DllImport(@"DLLPATH", CallingConvention=CallingConvention.Cdecl)] public static extern double score_renderer_cancel();
    [DllImport(@"DLLPATH", CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr score_renderer_error();
    public static byte[] Bytes(string value) { return Encoding.UTF8.GetBytes(value + "\0"); }
    public static string Text(IntPtr value) {
        int length = 0;
        while (Marshal.ReadByte(value, length) != 0) length++;
        byte[] bytes = new byte[length];
        Marshal.Copy(value, bytes, 0, length);
        return Encoding.UTF8.GetString(bytes);
    }
}
'@.Replace('DLLPATH', $dll)
Add-Type -TypeDefinition $source

function Get-RendererError {
    return [ScoreRendererTest]::Text([ScoreRendererTest]::score_renderer_error())
}

function New-Attempt($root) {
    $result = [ScoreRendererTest]::Text([ScoreRendererTest]::score_renderer_attempt_create([ScoreRendererTest]::Bytes($root)))
    if (!$result) { throw (Get-RendererError) }
    return $result
}

function Copy-Fixture($attempt, $invalidSettings) {
    [IO.File]::WriteAllText((Join-Path $attempt 'prepared.abc'), "X:1`nT:Renderer Smoke`nM:4/4`nL:1/8`nK:HP`nV:pipes_melody`nP:A`n|A2|ABCDEFGa|a2g2e2d2|`n")
    if ($invalidSettings) {
        [IO.File]::WriteAllText((Join-Path $attempt 'settings.json'), '{ invalid')
    } else {
        [IO.File]::WriteAllText((Join-Path $attempt 'settings.json'), '{"part_voice":"pipes_melody","merge_split_bars":false}')
    }
}

function Invoke-Job($renderer, $attempt, $width = 900) {
    $rendererBytes = [ScoreRendererTest]::Bytes($renderer)
    $attemptBytes = [ScoreRendererTest]::Bytes($attempt)
    if ([ScoreRendererTest]::score_renderer_start($rendererBytes, $attemptBytes, $width) -ne 0) { throw (Get-RendererError) }
    if ([ScoreRendererTest]::score_renderer_start($rendererBytes, $attemptBytes, $width) -ne -1) { throw 'Duplicate launch was not rejected.' }
    $deadline = [DateTime]::UtcNow.AddSeconds(120)
    do {
        $status = [ScoreRendererTest]::score_renderer_poll()
        if ($status -ne -1) { return $status }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'Renderer timed out.'
}

function Wait-Tree($attempt) {
    $treePath = Join-Path $attempt 'tree.json'
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    while (!(Test-Path -LiteralPath $treePath)) {
        if ([DateTime]::UtcNow -ge $deadline) { throw 'Renderer descendants did not start.' }
        Start-Sleep -Milliseconds 50
    }
    return Get-Content -Raw -LiteralPath $treePath | ConvertFrom-Json
}

if ($ExitProbe) {
    $attempt = New-Attempt (Resolve-Path -LiteralPath $TestRoot).Path
    Copy-Fixture $attempt $false
    if ([ScoreRendererTest]::score_renderer_start([ScoreRendererTest]::Bytes($bundle), [ScoreRendererTest]::Bytes($attempt), 900) -ne 0) { throw (Get-RendererError) }
    $tree = Wait-Tree $attempt
    [IO.File]::WriteAllText((Join-Path $TestRoot 'exit-tree.json'), ($tree | ConvertTo-Json -Compress))
    exit 0
}

$parent = (Resolve-Path -LiteralPath $TestRoot).Path
$test = Join-Path $parent ('native-check-' + [Guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $test) { throw 'Test directory already exists.' }
New-Item -ItemType Directory -Path $test -Force | Out-Null
$safeToClean = $true
try {
    $root = Join-Path $test ('unicode-' + [char]0x97f3 + ' & space')
    New-Item -ItemType Directory -Path $root | Out-Null
    $first = New-Attempt $root
    $second = New-Attempt $root
    if ($first -eq $second) { throw 'Attempt paths are not unique.' }
    if ([ScoreRendererTest]::Text([ScoreRendererTest]::score_renderer_attempt_create([byte[]](255, 0))) -ne '') {
        throw 'Invalid UTF-8 was accepted.'
    }
    Copy-Fixture $first $false
    $env:PATH = ''
    $env:NODE_OPTIONS = '--require=definitely-not-a-real-module'
    if ((Invoke-Job $bundle $first) -ne 0) { throw (Get-Content -Raw -LiteralPath (Join-Path $first 'render.log')) }
    $manifest = Get-Content -Raw -LiteralPath (Join-Path $first 'score_images.json') | ConvertFrom-Json
    if (($manifest.images -join ',') -ne 'm000.png,m001.png,m002.png' -or
        $manifest.pickup_image_index -ne 0 -or $manifest.part_voice -ne 'pipes_melody' -or
        $manifest.image_meta.Count -ne 3 -or ($manifest.playback_to_image -join ',') -ne '1,2' -or
        ($manifest.measure_map -join ',') -ne '1,2') { throw 'Unexpected renderer smoke manifest.' }
    for ($i = 0; $i -lt 3; $i++) {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $first $manifest.images[$i]))
        if ($bytes.Length -lt 24 -or $bytes[0] -ne 137 -or $bytes[1] -ne 80 -or $bytes[2] -ne 78 -or $bytes[3] -ne 71) {
            throw 'Invalid PNG.'
        }
        $width = [BitConverter]::ToUInt32([byte[]]@($bytes[19], $bytes[18], $bytes[17], $bytes[16]), 0)
        $height = [BitConverter]::ToUInt32([byte[]]@($bytes[23], $bytes[22], $bytes[21], $bytes[20]), 0)
        if ($manifest.image_meta[$i].file -ne $manifest.images[$i] -or
            $width -ne $manifest.image_meta[$i].width_px -or $height -ne $manifest.image_meta[$i].height_px) {
            throw 'PNG dimensions do not match metadata.'
        }
    }
    $noPickup = New-Attempt $root
    [IO.File]::WriteAllText((Join-Path $noPickup 'prepared.abc'), "X:1`nT:Renderer Full Bars`nM:4/4`nL:1/8`nK:HP`nV:pipes_melody`nP:A`n|ABCDEFGa|a2g2e2d2|`n")
    [IO.File]::WriteAllText((Join-Path $noPickup 'settings.json'), '{"part_voice":"pipes_melody","merge_split_bars":false}')
    if ((Invoke-Job $bundle $noPickup) -ne 0) { throw (Get-Content -Raw -LiteralPath (Join-Path $noPickup 'render.log')) }
    $noPickupManifest = Get-Content -Raw -LiteralPath (Join-Path $noPickup 'score_images.json') | ConvertFrom-Json
    if ($noPickupManifest.has_pickup -or $noPickupManifest.pickup_image_index -ne -1 -or
        $noPickupManifest.bar_count -ne 2 -or ($noPickupManifest.images -join ',') -ne 'm001.png,m002.png' -or
        ($noPickupManifest.playback_to_image -join ',') -ne '0,1' -or ($noPickupManifest.measure_map -join ',') -ne '0,1') {
        throw 'Unexpected no-pickup score image numbering or mapping.'
    }
    $baseline = Join-Path $repository 'datafiles\tunes_builtin\A Hundred Pipers'
    $baselineScore = Join-Path $baseline 'score\pipes_melody'
    $regenerated = New-Attempt $root
    Copy-Item -LiteralPath (Join-Path $baseline 'prepared.abc') -Destination (Join-Path $regenerated 'prepared.abc')
    [IO.File]::WriteAllText((Join-Path $regenerated 'settings.json'), '{"merge_split_bars":false,"staff_width":300,"staff_width_reference_units":8,"staff_width_min":120,"staff_width_max":1200,"staff_width_per_measure":true,"part_voice":"pipes_melody"}')
    if ((Invoke-Job $bundle $regenerated 360) -ne 0) { throw (Get-Content -Raw -LiteralPath (Join-Path $regenerated 'render.log')) }
    $expectedManifest = Get-Content -Raw -LiteralPath (Join-Path $baselineScore 'score_images.json') | ConvertFrom-Json
    $actualManifest = Get-Content -Raw -LiteralPath (Join-Path $regenerated 'score_images.json') | ConvertFrom-Json
    if (($actualManifest | ConvertTo-Json -Depth 100 -Compress) -ne ($expectedManifest | ConvertTo-Json -Depth 100 -Compress)) {
        throw 'Regenerated score metadata or mapping differs from the baseline.'
    }
    foreach ($image in $expectedManifest.images) {
        if ((Get-FileHash -LiteralPath (Join-Path $baselineScore $image) -Algorithm SHA256).Hash -ne
            (Get-FileHash -LiteralPath (Join-Path $regenerated $image) -Algorithm SHA256).Hash) {
            throw "Regenerated image differs from the baseline: $image"
        }
    }
    Copy-Fixture $second $true
    if ((Invoke-Job $bundle $second) -eq 0 -or
        -not ((Get-Content -Raw -LiteralPath (Join-Path $second 'render.log')) -match 'Could not read settings file')) {
        throw 'Malformed settings were not rejected.'
    }
    $missing = New-Attempt $root
    Copy-Fixture $missing $false
    if ([ScoreRendererTest]::score_renderer_start([ScoreRendererTest]::Bytes((Join-Path $root 'missing-bundle')),
        [ScoreRendererTest]::Bytes($missing), 900) -ne -1) { throw 'Missing runtime was not rejected.' }
    $withoutResvg = Join-Path $test 'without-resvg'
    New-Item -ItemType Directory -Path $withoutResvg | Out-Null
    foreach ($name in @('node.exe', 'abc_to_png.js', 'node_modules')) {
        Copy-Item -LiteralPath (Join-Path $bundle $name) -Destination $withoutResvg -Recurse
    }
    $rasterizer = New-Attempt $root
    Copy-Fixture $rasterizer $false
    if ((Invoke-Job $withoutResvg $rasterizer) -eq 0 -or
        -not ((Get-Content -Raw -LiteralPath (Join-Path $rasterizer 'render.log')) -match 'rasterise error')) {
        throw 'Missing rasterizer was not rejected.'
    }
    if ([ScoreRendererTest]::score_renderer_poll() -ne -2) { throw 'Idle poll was not rejected.' }
    $cancelled = New-Attempt $root
    Copy-Fixture $cancelled $false
    if ([ScoreRendererTest]::score_renderer_start([ScoreRendererTest]::Bytes($bundle), [ScoreRendererTest]::Bytes($cancelled), 900) -ne 0) { throw (Get-RendererError) }
    if ([ScoreRendererTest]::score_renderer_cancel() -ne 0) { throw (Get-RendererError) }
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $status = [ScoreRendererTest]::score_renderer_poll()
        if ($status -ne -1) { break }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($status -ne -3) { throw "Cancelled job did not drain: $status $(Get-RendererError)" }
    $treeBundle = Join-Path $test 'tree-bundle'
    New-Item -ItemType Directory -Path $treeBundle | Out-Null
    Copy-Item -LiteralPath (Join-Path $bundle 'node.exe') -Destination $treeBundle
    $treeScript = @'
const fs = require('fs');
const cp = require('child_process');
const mode = process.argv[2];
const root = process.argv[3];
console.log('start', mode, process.pid, root);
process.on('exit', code => console.log('exit', mode, process.pid, code));
if (mode === '__grandchild') {
  fs.writeFileSync(root + '/tree.json', JSON.stringify({parent: +process.argv[4], child: +process.argv[5], grandchild: process.pid}));
} else if (mode === '__child') {
  cp.spawn(process.execPath, [__filename, '__grandchild', root, process.argv[4], String(process.pid)], {detached: true, stdio: ['ignore', 1, 2]});
} else {
  cp.spawn(process.execPath, [__filename, '__child', root, String(process.pid)], {detached: true, stdio: ['ignore', 1, 2]});
  setTimeout(() => process.exit(fs.existsSync(root + '/fail-parent') ? 7 : 0), 2000);
}
setInterval(() => {}, 1000);
'@
    [IO.File]::WriteAllText((Join-Path $treeBundle 'abc_to_png.js'), $treeScript)
    $treeAttempt = New-Attempt $root
    Copy-Fixture $treeAttempt $false
    if ([ScoreRendererTest]::score_renderer_start([ScoreRendererTest]::Bytes($treeBundle), [ScoreRendererTest]::Bytes($treeAttempt), 900) -ne 0) { throw (Get-RendererError) }
    $tree = Wait-Tree $treeAttempt
    $mainProcess = Get-Process -Id $tree.parent
    $child = Get-Process -Id $tree.child
    $grandchild = Get-Process -Id $tree.grandchild
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $mainProcess.Refresh()
        if ($mainProcess.HasExited) { break }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    $treeStatus = [ScoreRendererTest]::score_renderer_poll()
    $child.Refresh(); $grandchild.Refresh()
    if (!$mainProcess.HasExited -or $treeStatus -ne -1) {
        $treeLog = Get-Content -Raw -LiteralPath (Join-Path $treeAttempt 'render.log')
        throw "Job did not retain live descendants after the parent exited (parent=$($mainProcess.HasExited), child=$($child.HasExited), grandchild=$($grandchild.HasExited), status=$treeStatus, error=$(Get-RendererError)). Log: $treeLog"
    }
    if ([ScoreRendererTest]::score_renderer_cancel() -ne 0) { throw (Get-RendererError) }
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $status = [ScoreRendererTest]::score_renderer_poll()
        if ($status -ne -1) { break }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    $child.Refresh(); $grandchild.Refresh()
    if ($status -ne -3 -or !$child.HasExited -or !$grandchild.HasExited) { throw 'Cancellation did not drain the complete process tree.' }

    $failureAttempt = New-Attempt $root
    Copy-Fixture $failureAttempt $false
    [IO.File]::WriteAllText((Join-Path $failureAttempt 'fail-parent'), '')
    if ([ScoreRendererTest]::score_renderer_start([ScoreRendererTest]::Bytes($treeBundle), [ScoreRendererTest]::Bytes($failureAttempt), 900) -ne 0) { throw (Get-RendererError) }
    $failureTree = Wait-Tree $failureAttempt
    $failureChild = Get-Process -Id $failureTree.child
    $failureGrandchild = Get-Process -Id $failureTree.grandchild
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $status = [ScoreRendererTest]::score_renderer_poll()
        if ($status -ne -1) { break }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    $failureChild.Refresh(); $failureGrandchild.Refresh()
    if ($status -ne 7 -or !$failureChild.HasExited -or !$failureGrandchild.HasExited) {
        throw "Renderer failure did not drain its descendants: $status $(Get-RendererError)"
    }

    $probeRoot = Join-Path $test 'exit-probe'
    New-Item -ItemType Directory -Path $probeRoot | Out-Null
    $powershell = (Get-Process -Id $PID).Path
    $arguments = @('-NoProfile', '-File', ('"' + $PSCommandPath + '"'), '-Bundle', ('"' + $treeBundle + '"'),
        '-Launcher', ('"' + $dll + '"'), '-TestRoot', ('"' + $probeRoot + '"'), '-ExitProbe')
    $safeToClean = $false
    $probe = Start-Process -FilePath $powershell -ArgumentList $arguments -PassThru -Wait
    if ($probe.ExitCode -ne 0) { throw "Application-exit probe failed: $($probe.ExitCode)" }
    $exitTree = Get-Content -Raw -LiteralPath (Join-Path $probeRoot 'exit-tree.json') | ConvertFrom-Json
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $remaining = @(Get-Process -Id @($exitTree.parent, $exitTree.child, $exitTree.grandchild) -ErrorAction SilentlyContinue)
        if ($remaining.Count -eq 0) { break }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($remaining.Count -ne 0) { throw 'Application exit left renderer descendants running.' }
    $safeToClean = $true
    Write-Output 'PASS: launcher, Unicode/metacharacters, empty PATH, hostile NODE_OPTIONS, pickup/no-pickup numbering, physical PNG dimensions, 36 baseline images and metadata, malformed settings, missing runtime/rasterizer, failure/cancellation descendant cleanup and application-exit cleanup.'
} finally {
    $jobStatus = [ScoreRendererTest]::score_renderer_poll()
    if ($jobStatus -eq -1) {
        if ([ScoreRendererTest]::score_renderer_cancel() -ne 0) { throw (Get-RendererError) }
        $deadline = [DateTime]::UtcNow.AddSeconds(30)
        do {
            $jobStatus = [ScoreRendererTest]::score_renderer_poll()
            if ($jobStatus -ne -1) { break }
            Start-Sleep -Milliseconds 50
        } while ([DateTime]::UtcNow -lt $deadline)
        if ($jobStatus -ne -3) { throw "Cannot safely clean test files while renderer is active: $jobStatus" }
    } elseif ($jobStatus -eq -2 -and (Get-RendererError) -ne 'No renderer job is active.') {
        throw "Cannot determine renderer job status: $(Get-RendererError)"
    }
    if (!$safeToClean) { throw "Cannot safely clean application-exit probe files: $test" }
    if (Test-Path -LiteralPath $test) {
        $resolved = (Resolve-Path -LiteralPath $test).Path
        if ([IO.Path]::GetDirectoryName($resolved) -ne $parent) { throw 'Refusing to remove unexpected test directory.' }
        [IO.Directory]::Delete($resolved, $true)
    }
}
