# Links the walking-map addons (QuestLineage_Nav, _EK, _Kalimdor; GPL-3.0, see QuestLineage_Nav/NOTICE.md) from the
# repo into the game's AddOns folder as junctions: the game loads only top-level addon folders, and the repo itself is
# the QuestLineage folder. The release zip puts the three folders next to QuestLineage (tools/package.py).
# Usage: powershell -File tools/link_nav_addons.ps1 [-AddOns "<path to Interface\AddOns>"]
param([string]$AddOns = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns")
$repo = Split-Path -Parent $PSScriptRoot
foreach ($name in @("QuestLineage_Nav", "QuestLineage_Nav_EK", "QuestLineage_Nav_Kalimdor")) {
    $target = Join-Path $repo $name
    $link = Join-Path $AddOns $name
    if (Test-Path $link) { Write-Output "exists: $link"; continue }
    New-Item -ItemType Junction -Path $link -Target $target | Out-Null
    Write-Output "linked: $link -> $target"
}
