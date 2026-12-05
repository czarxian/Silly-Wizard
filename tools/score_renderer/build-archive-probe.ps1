$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$repository = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$bundle = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'paused_bundle'))
$archive = Join-Path $repository 'extensions\ScoreRenderer\score_renderer.zip'
if (Test-Path -LiteralPath $archive) {
    throw "Archive already exists; preserve or remove it explicitly before rebuilding: $archive"
}

$pinned = Get-Content -Raw -LiteralPath (Join-Path $bundle 'component.json') | ConvertFrom-Json
foreach ($pair in @(
    @('node.exe', '58e74bf02fc5bbacc41dcb8bef089961cd5bddd37830b87784e4fc624d145d1f'),
    @('resvg.exe', '433a7c744cff561ed64fcf73c7c04e239d7a07ae5f0aadbf1ba8471d63707402')
)) {
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $bundle $pair[0])).Hash -ne $pair[1]) {
        throw "Component hash mismatch: $($pair[0])"
    }
}
foreach ($name in @('package-lock.json')) {
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $bundle $name)).Hash -ne
        (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $PSScriptRoot $name)).Hash) {
        throw "Bundle differs from source: $name"
    }
}
# PowerShell 5.1 cannot represent the lockfile's empty root-package key.
$lockText = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'package-lock.json')
$lock = ($lockText -replace '(?m)^    "": \{', '    "__root__": {') | ConvertFrom-Json
$packageCount = 0
foreach ($entry in $lock.packages.PSObject.Properties) {
    if ($entry.Name -eq '__root__') { continue }
    if (!$entry.Name.StartsWith('node_modules/', [StringComparison]::Ordinal)) {
        throw "Unexpected dependency path: $($entry.Name)"
    }
    $packagePath = Join-Path $bundle ($entry.Name.Replace('/', '\') + '\package.json')
    $package = Get-Content -Raw -LiteralPath $packagePath | ConvertFrom-Json
    if ($package.version -ne $entry.Value.version) {
        throw "Dependency version mismatch: $($entry.Name)"
    }
    $packageCount++
}
foreach ($name in @('node-24.14.1.txt', 'resvg-0.47.0-mit.txt', 'resvg-0.47.0-apache.txt', 'saxes-6.0.0.txt', 'resvg-crates')) {
    if (!(Test-Path -LiteralPath (Join-Path $bundle "licenses\$name"))) {
        throw "Missing license or notices: $name"
    }
}

$items = @(Get-ChildItem -LiteralPath $bundle -Recurse -Force)
if (@($items | Where-Object { ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 }).Count -ne 0) {
    throw 'The renderer bundle contains a link or reparse point.'
}
$excluded = @('abc_to_png.js', 'component.json', 'package-lock.json', 'smoke.abc', 'smoke_settings.json')
$files = @($items | Where-Object {
    !$_.PSIsContainer -and $_.Name -ne '.package-lock.json' -and
    !($_.DirectoryName -eq $bundle -and $excluded -contains $_.Name)
} | Sort-Object FullName)
if ($files.Count -eq 0) { throw 'Renderer bundle is empty.' }

$directories = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
$directories.Add('score_renderer/') | Out-Null
foreach ($file in $files) {
    $relative = $file.FullName.Substring($bundle.Length).TrimStart('\').Replace('\', '/')
    $name = 'score_renderer/' + $relative
    while ($name.LastIndexOf('/') -ge 0) {
        $name = $name.Substring(0, $name.LastIndexOf('/'))
        $directories.Add($name + '/') | Out-Null
    }
}

$component = [ordered]@{
    version = '1.0.0'
    node_version = $pinned.node_version
    node_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $bundle 'node.exe')).Hash.ToLowerInvariant()
    abcjs_version = $lock.packages.'node_modules/abcjs'.version
    jsdom_version = $lock.packages.'node_modules/jsdom'.version
    resvg_version = $pinned.resvg_version
    resvg_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $bundle 'resvg.exe')).Hash.ToLowerInvariant()
    renderer_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $PSScriptRoot 'abc_to_png.js')).Hash.ToLowerInvariant()
    npm_lock_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $PSScriptRoot 'package-lock.json')).Hash.ToLowerInvariant()
}
$created = $false
try {
    $stream = [IO.File]::Open($archive, [IO.FileMode]::CreateNew)
    $created = $true
    try {
        $zip = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create, $false)
        try {
            # GameMaker extraction needs explicit parent directories before file entries.
            foreach ($directory in ($directories | Sort-Object { $_.Length }, { $_ })) {
                $entry = $zip.CreateEntry($directory)
                $entry.ExternalAttributes = [int][IO.FileAttributes]::Directory
            }
            foreach ($file in $files) {
                $relative = $file.FullName.Substring($bundle.Length).TrimStart('\').Replace('\', '/')
                $entry = 'score_renderer/' + $relative
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $entry,
                    [IO.Compression.CompressionLevel]::Optimal) | Out-Null
            }
            foreach ($name in @('abc_to_png.js', 'package-lock.json')) {
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $PSScriptRoot $name),
                    ('score_renderer/' + $name), [IO.Compression.CompressionLevel]::Optimal) | Out-Null
            }
            $entry = $zip.CreateEntry('score_renderer/component.json')
            $writer = New-Object IO.StreamWriter($entry.Open(), (New-Object Text.UTF8Encoding($false)))
            try { $writer.WriteLine(($component | ConvertTo-Json)) }
            finally { $writer.Dispose() }
        } finally {
            $zip.Dispose()
        }
    } finally {
        $stream.Dispose()
    }
    & (Join-Path $PSScriptRoot 'verify-archive-probe.ps1') -ArchivePath $archive -StructureOnly
} catch {
    if ($created -and (Test-Path -LiteralPath $archive)) { [IO.File]::Delete($archive) }
    throw
}
Write-Output "Created $archive with $($files.Count + 3) files and $($directories.Count) explicit directories; verified $packageCount locked packages."
