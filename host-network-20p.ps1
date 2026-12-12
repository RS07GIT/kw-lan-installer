<#
.SYNOPSIS
    Launches Command & Conquer 3: Kane's Wrath straight into a hosted Network (LAN)
    lobby pre-configured for cooperative 20-player matches:
      - Host (Slot 1) on Team 1
      - 1 free player slot (Slot 2, auto-assigned to Team 1 when your friend joins)
      - All remaining slots (Slots 3..20) filled with Easy AI, Random faction/personality, Team 2

.EXAMPLE
    # Host a 5x 20-player Network LAN game (2 Humans Team 1 vs 18 Easy Random AIs Team 2):
    powershell -NoProfile -ExecutionPolicy Bypass -File .\host-network-20p.ps1

.EXAMPLE
    # Host a 4x 20-player Network LAN game with Medium AIs:
    powershell -NoProfile -ExecutionPolicy Bypass -File .\host-network-20p.ps1 -Map 4x -AiDifficulty 3

.EXAMPLE
    # Host with 2 free friend slots (3 Humans Team 1 vs 17 Easy AIs Team 2):
    powershell -NoProfile -ExecutionPolicy Bypass -File .\host-network-20p.ps1 -FreeSlots 2
#>
param(
    [string]$Map = "5x",
    [ValidateRange(0, 7)]
    [int]$FreeSlots = 1,
    [ValidateRange(2, 5)]
    [int]$AiDifficulty = 2,
    [ValidateRange(1, 4)]
    [int]$HumanTeam = 1,
    [ValidateRange(1, 4)]
    [int]$AiTeam = 2,
    [double]$Zoom = 2.5,
    [string]$InstallDir = "",
    [switch]$BanSuperweapons,
    [switch]$Windowed
)

$ErrorActionPreference = "Stop"

function Find-KanesWrathDir {
    param([string]$ExplicitDir)
    if (-not [string]::IsNullOrWhiteSpace($ExplicitDir)) {
        if (Test-Path (Join-Path $ExplicitDir "RetailExe\1.3\cnc3ep1.dat")) { return $ExplicitDir }
        throw "cnc3ep1.dat not found under -InstallDir '$ExplicitDir'"
    }
    $regPath = "HKLM:\SOFTWARE\WOW6432Node\Electronic Arts\Electronic Arts\Command and Conquer 3 Kanes Wrath"
    $regInstall = (Get-ItemProperty $regPath -ErrorAction SilentlyContinue).installpath
    if (-not [string]::IsNullOrWhiteSpace($regInstall) -and (Test-Path (Join-Path $regInstall "RetailExe\1.3\cnc3ep1.dat"))) {
        return $regInstall.TrimEnd('\')
    }
    $steamVdf = "C:\Program Files (x86)\Steam\steamapps\libraryfolders.vdf"
    $candidates = @("C:\Program Files (x86)\Steam")
    if (Test-Path $steamVdf) {
        $vdfText = Get-Content $steamVdf -Raw
        foreach ($m in [regex]::Matches($vdfText, '"path"\s+"([^"]+)"')) {
            $candidates += ($m.Groups[1].Value -replace '\\\\', '\')
        }
    }
    foreach ($lib in ($candidates | Select-Object -Unique)) {
        $cand = Join-Path $lib "steamapps\common\Command and Conquer 3 - Kane's Wrath"
        if (Test-Path (Join-Path $cand "RetailExe\1.3\cnc3ep1.dat")) { return $cand }
    }
    throw "Could not locate Command and Conquer 3 - Kane's Wrath. Pass -InstallDir '<path>'."
}

$mapName = switch ($Map.Trim().ToLowerInvariant()) {
    "4x" { "kw_massive_4x_20p" }
    "5x" { "kw_massive_5x_20p" }
    "corridor" { "kw_corridor_2v18_20p" }
    "2v18" { "kw_corridor_2v18_20p" }
    default { $Map.Trim() }
}

$mapsRoot = Join-Path $env:APPDATA "Command & Conquer 3 Kane's Wrath\Maps"
$mapFullPath = if ($mapName -match '[\\/]' -or $mapName.EndsWith(".map", [StringComparison]::OrdinalIgnoreCase)) {
    $mapName
} else {
    Join-Path $mapsRoot "$mapName\$mapName.map"
}
if (-not (Test-Path $mapFullPath)) {
    throw "Map not found at '$mapFullPath'. Run .\install-20p-setup.ps1 first."
}

$gameRoot = Find-KanesWrathDir -ExplicitDir $InstallDir
$exePath = Join-Path $gameRoot "RetailExe\1.3\cnc3ep1.dat"
$skuDef = Join-Path $gameRoot "CNC3EP1_english_1.3.SkuDef"

$diffLabel = switch ($AiDifficulty) {
    2 { "Easy" }
    3 { "Medium" }
    4 { "Hard" }
    5 { "Brutal" }
}

$env:KWLAN_AUTO_HOST_LAN = "1"
$env:KWLAN_AUTO_HOST_MAP = $mapFullPath.ToLowerInvariant()
$env:KWLAN_LAN_FREE_SLOTS = "$FreeSlots"
$env:KWLAN_AI_DIFFICULTY = "$AiDifficulty"
$env:KWLAN_LAN_HUMAN_TEAM = "$HumanTeam"
$env:KWLAN_LAN_AI_TEAM = "$AiTeam"
$env:KWLAN_MP_FILL_EXTRA_SLOTS = "1"
$env:KWLAN_ZOOM = "$Zoom"
$env:KWLAN_AI_VS_AI = "0"
$env:KWLAN_HUMAN_PLAYER = "0"
$env:KWLAN_HEADLESS = "0"
if ($BanSuperweapons) {
    $env:KWLAN_BAN_SUPERWEAPONS = "1"
}

$argsList = @(
    "-config", "`"$skuDef`"",
    "-noshellmap"
)
if ($Windowed) {
    $argsList += @("-win", "-xres", "1600", "-yres", "900")
}

Write-Host "Launching Kane's Wrath Network (LAN) Auto-Host Lobby:"
Write-Host "  Map:          $mapName ($mapFullPath)"
Write-Host "  Host + Peers: Team $HumanTeam ($FreeSlots free player slot(s) — auto-assigned to Team $HumanTeam on join)"
Write-Host "  AI Slots:     $diffLabel AI, Random faction/personality, Team $AiTeam (auto-fills to 20 total players on Start)"
Write-Host "  Camera Zoom:  ${Zoom}x"

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $exePath
$psi.Arguments = ($argsList -join " ")
$psi.WorkingDirectory = $gameRoot
$psi.UseShellExecute = $false
[void][System.Diagnostics.Process]::Start($psi)
