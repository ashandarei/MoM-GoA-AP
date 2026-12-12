# Only return an Epic registration whose executable matches the selected folder.
[CmdletBinding()]
param(
    [string]$GameDir,
    [string]$ManifestRoot = "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests",
    [string]$PreviewIndex,
    [string]$LocalPreviewIndex = "$env:LOCALAPPDATA\com.epicgames.eglv2\installations.jsonl"
)

$ErrorActionPreference = 'Stop'
if ($GameDir) { $GameDir = (Resolve-Path -LiteralPath $GameDir).Path }

function Resolve-MoMRegistration($Location, $Launch, $AppName, [switch]$Legacy) {
    if ($Location -isnot [string] -or $Launch -isnot [string] -or $AppName -isnot [string] -or
        [string]::IsNullOrWhiteSpace($AppName)) { return }
    try {
        $relative = $Launch.Trim().Replace('/', '\')
        if ([IO.Path]::GetFileName($relative) -ne 'KINGDOM HEARTS Melody of Memory.exe' -or
            ![IO.Path]::IsPathRooted($Location) -or
            $relative.Split('\') -contains '..') { return }
        if ([IO.Path]::IsPathRooted($relative)) {
            if (!$Legacy) { return }
            $exe = $relative
        } else {
            $exe = Join-Path $Location.Trim() $relative
        }
        if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { return }
        $root = Split-Path -Parent (Resolve-Path -LiteralPath $exe).Path
        if ($GameDir -and $GameDir -ne $root) { return }
        $app = [Uri]::EscapeDataString($AppName.Trim())
        [pscustomobject]@{
            GameDir = $root
            LaunchUri = "com.epicgames.launcher://apps/$($app)?action=launch&silent=true"
        }
    } catch {
        Write-Verbose "Skipping invalid Epic installation path. $_"
    }
}

if (!$PSBoundParameters.ContainsKey('PreviewIndex')) {
    $key = 'HKCU:\Software\Epic Games\EpicGamesLauncher'
    $data = Get-ItemPropertyValue -LiteralPath $key -Name AppDataPath -ErrorAction SilentlyContinue
    if ($data) {
        $candidate = Join-Path ([Environment]::ExpandEnvironmentVariables($data)) 'installations.jsonl'
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $PreviewIndex = $candidate }
    }
}

# A registered Preview index supersedes old manifests, including removals.
if (!$PreviewIndex) {
    foreach ($item in Get-ChildItem -LiteralPath $ManifestRoot -Filter '*.item' -File -ErrorAction SilentlyContinue) {
        try { $row = Get-Content -LiteralPath $item.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
        catch { continue }
        if ($row.bIsIncompleteInstall) { continue }
        $match = Resolve-MoMRegistration $row.InstallLocation $row.LaunchExecutable $row.AppName -Legacy
        if ($match) { return $match }
    }
    $PreviewIndex = $LocalPreviewIndex
}
if (!$PreviewIndex -or !(Test-Path -LiteralPath $PreviewIndex -PathType Leaf)) { return }

$latest = [ordered]@{}
foreach ($line in [IO.File]::ReadLines($PreviewIndex)) {
    try { $row = ConvertFrom-Json -InputObject $line } catch { continue }
    if ($row.installationId -is [string] -and $row.installationId) {
        $latest[$row.installationId] = $row
    }
}
foreach ($row in $latest.Values) {
    if ($row.complete -isnot [bool] -or !$row.complete -or $row.platform -cne 'Windows') { continue }
    $parts = @($row.namespace, $row.itemId, $row.artifactId)
    if ($parts.Where({ $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) -or $_.Contains(':') }).Count) { continue }
    $match = Resolve-MoMRegistration $row.dir $row.launchExecutable ($parts.Trim() -join ':')
    if ($match) { return $match }
}
