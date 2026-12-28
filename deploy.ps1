# $PSScriptRoot is empty when run via -Command rather than -File (e.g. some IDE runners).
# Fall back to the script's resolved path so Rider Run Configurations work either way.
$source = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent (Resolve-Path $MyInvocation.MyCommand.Path) }

# One build serves both clients; deploy to whichever are installed.
$roots = @(
    "D:\Games\World of Warcraft\_classic_era_",
    "D:\Games\World of Warcraft\_forever_"
) | Where-Object { Test-Path $_ }

if (-not $roots) { Write-Warning "No WoW install found under any known root." }

foreach ($root in $roots) {
    $dest = "$root\Interface\AddOns\WeaponJourney"
    $legacy = "$root\Interface\AddOns\TitanWeaponSkills"

    # The addon folder was renamed (TitanWeaponSkills -> WeaponJourney). Leaving the
    # old folder in place would load a second, stale copy of the addon beside it.
    if (Test-Path $legacy) {
        Remove-Item -Recurse -Force $legacy
        Write-Host "Removed the stale addon folder $legacy"
    }

    New-Item -ItemType Directory -Force -Path $dest | Out-Null

    Copy-Item -Path "$source\*.lua" -Destination $dest -Force
    Copy-Item -Path "$source\*.toc" -Destination $dest -Force
    Copy-Item -Path "$source\Media" -Destination $dest -Recurse -Force
    Copy-Item -Path "$source\Libs" -Destination $dest -Recurse -Force

    Write-Host "Deployed to $dest"
}
