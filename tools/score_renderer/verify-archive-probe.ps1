param(
    [string]$DeployedBundle,
    [switch]$StructureOnly,
    [string]$ArchivePath = (Join-Path $PSScriptRoot '..\..\extensions\ScoreRenderer\score_renderer.zip')
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Path]::GetFullPath($ArchivePath)
$zip = [IO.Compression.ZipFile]::OpenRead($archive)
$sha = [Security.Cryptography.SHA256]::Create()
try {
    $prefix = 'score_renderer/'
    $directories = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $fileCount = 0
    foreach ($entry in $zip.Entries) {
        $name = $entry.FullName
        if (!$name.StartsWith($prefix, [StringComparison]::Ordinal) -or
            $name.Contains('\') -or $name.Contains(':') -or $name -match '(^|/)\.\.?(/|$)' -or
            $name.Contains('//')) {
            throw "Unexpected archive entry: $name"
        }
        $trimmed = $name.TrimEnd('/')
        if (!$names.Add($trimmed)) { throw "Duplicate or case-colliding archive entry: $name" }
        $parentIndex = $trimmed.LastIndexOf('/')
        if ($parentIndex -ge 0) {
            $parent = $trimmed.Substring(0, $parentIndex + 1)
            if (!$directories.Contains($parent)) {
                throw "Missing preceding explicit directory entry '$parent' for '$name'."
            }
        }
        if ($name.EndsWith('/')) {
            if ($entry.Length -ne 0 -or
                ($entry.ExternalAttributes -band [int][IO.FileAttributes]::Directory) -eq 0) {
                throw "Invalid explicit directory record: $name"
            }
            $directories.Add($name) | Out-Null
        } else {
            $fileCount++
        }
    }
    if (!$directories.Contains($prefix) -or $fileCount -eq 0) {
        throw 'Archive must contain the explicit score_renderer/ root and runtime files.'
    }
    Write-Output "PASS archive structure: $fileCount files; $($directories.Count) explicit directory records with directory attributes precede their children."
    if ($StructureOnly) { return }
    if ([string]::IsNullOrWhiteSpace($DeployedBundle)) {
        throw 'DeployedBundle is required unless StructureOnly is specified.'
    }
    $bundle = (Resolve-Path -LiteralPath $DeployedBundle).Path.TrimEnd('\')
    $actual = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    foreach ($file in Get-ChildItem -LiteralPath $bundle -Recurse -File -Force) {
        $relative = $file.FullName.Substring($bundle.Length).TrimStart('\').Replace('\', '/')
        $actual.Add($relative, $file.FullName)
    }
    $count = 0
    foreach ($entry in $zip.Entries) {
        if ($entry.FullName.EndsWith('/')) { continue }
        $relative = $entry.FullName.Substring($prefix.Length)
        if (!$actual.ContainsKey($relative)) { throw "Missing or renamed deployed file: $relative" }
        $stream = $entry.Open()
        try { $expectedHash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
        finally { $stream.Dispose() }
        $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $actual[$relative]).Hash
        if ($expectedHash -ne $actualHash) { throw "Deployed file differs: $relative" }
        $actual.Remove($relative) | Out-Null
        $count++
    }
    if ($actual.Count -ne 0) { throw "Unexpected deployed files: $($actual.Keys -join ', ')" }
    Write-Output "PASS: $count deployed files match the archive, including paths, case and SHA-256."
} finally {
    $sha.Dispose()
    $zip.Dispose()
}
