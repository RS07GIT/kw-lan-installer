<#
.SYNOPSIS
    Installs the Kane's Wrath Serverless LAN shim, 4GB Large Address Aware (LAA) patch,
    and the 20-player massive procedural map (kw_massive_4x_20p) for Steam v1.3.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install-20p-setup.ps1 -PlayerName "Alex"
#>
param(
    [string]$InstallDir = "",
    [string]$PlayerName = "",
    [switch]$NoDxvk,
    [switch]$NoNightSignal
)

$ErrorActionPreference = "Stop"
$repoRoot = $PSScriptRoot

function Find-KanesWrathDir {
    param([string]$ExplicitDir)
    if (-not [string]::IsNullOrWhiteSpace($ExplicitDir)) {
        if (Test-Path (Join-Path $ExplicitDir "RetailExe\1.3\cnc3ep1.dat")) {
            return $ExplicitDir
        }
        throw "cnc3ep1.dat not found under explicit -InstallDir '$ExplicitDir'"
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
        if (Test-Path (Join-Path $cand "RetailExe\1.3\cnc3ep1.dat")) {
            return $cand
        }
    }
    throw "Could not locate Command and Conquer 3 - Kane's Wrath. Re-run with -InstallDir '<path>'."
}

function Get-ExpectedHash {
    param([string]$SumsPath, [string]$RelName)
    foreach ($line in (Get-Content $SumsPath)) {
        $t = $line.Trim()
        if ($t -match '^([0-9a-fA-F]{64})\s+(.+)$') {
            if ($Matches[2].Trim() -ieq $RelName) {
                return $Matches[1].ToLowerInvariant()
            }
        }
    }
    throw "Checksum for '$RelName' not found in $SumsPath"
}

function Enable-LargeAddressAware {
    param([string]$ExePath)
    $bytes = [System.IO.File]::ReadAllBytes($ExePath)
    $peOff = [BitConverter]::ToInt32($bytes, 0x3C)
    if ($bytes[$peOff] -ne 0x50 -or $bytes[$peOff + 1] -ne 0x45 -or $bytes[$peOff + 2] -ne 0 -or $bytes[$peOff + 3] -ne 0) {
        throw "Invalid PE header in $ExePath"
    }
    $charsOff = $peOff + 22
    $chars = [BitConverter]::ToUInt16($bytes, $charsOff)
    if (($chars -band 0x0020) -ne 0) {
        Write-Host ("[OK] cnc3ep1.dat is already 4GB Large Address Aware (Characteristics=0x{0:X4})" -f $chars)
        return
    }

    $bakPath = "$ExePath.orig.bak"
    if (-not (Test-Path $bakPath)) {
        Copy-Item $ExePath $bakPath -Force
        Write-Host "[OK] Backed up original cnc3ep1.dat -> $bakPath"
    }

    $newChars = [uint16]($chars -bor 0x0020)
    $cb = [BitConverter]::GetBytes($newChars)
    $bytes[$charsOff] = $cb[0]
    $bytes[$charsOff + 1] = $cb[1]

    # Zero PE CheckSum field (standard for modified non-driver Win32 executables; avoids stale checksum mismatch).
    $optOff = $peOff + 24
    $csOff = $optOff + 64
    $bytes[$csOff] = 0; $bytes[$csOff + 1] = 0; $bytes[$csOff + 2] = 0; $bytes[$csOff + 3] = 0

    [System.IO.File]::WriteAllBytes($ExePath, $bytes)
    Write-Host ("[OK] Patched cnc3ep1.dat to 4GB Large Address Aware (0x{0:X4} -> 0x{1:X4})" -f $chars, $newChars)
}

function Escape-SageMapKey {
    param([string]$RawPath)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $RawPath.ToLowerInvariant().ToCharArray()) {
        if (($ch -ge 'a' -and $ch -le 'z') -or ($ch -ge '0' -and $ch -le '9')) {
            [void]$sb.Append($ch)
        } else {
            [void]$sb.AppendFormat("_{0:X2}", [int][char]$ch)
        }
    }
    return $sb.ToString()
}

function Register-20pMapCache {
    param(
        [string]$MapsRoot,
        [string]$MapFilePath,
        [string]$MapName = "kw_massive_4x_20p"
    )
    $cachePath = Join-Path $MapsRoot "MapCache.ini"
    $key = Escape-SageMapKey $MapFilePath
    $fileSize = (Get-Item $MapFilePath).Length

    if ($MapName -ieq "kw_massive_5x_20p") {
        $matchPat = '^MapCache\s+.*kw_5Fmassive_5F5x_5F20p'
        $entry = @"
MapCache $key
  fileSize = $fileSize
  fileCRC = 0
  timestampLo = 0
  timestampHi = 0
  isOfficial = no
  isMultiplayer = yes
  isScenarioMP = no
  numPlayers = 20
  extentMin = X:0.00 Y:0.00 Z:0.00
  extentMax = X:15000.00 Y:15000.00 Z:0.00
  displayName = k_00w_00_5F_00m_00a_00s_00s_00i_00v_00e_00_5F_005_00x_00_5F_002_000_00p_00
  description = 1_005_000_000_000_00x_001_005_000_000_000_00_20_002_000_00P_00_20_00p_00r_00o_00c_00e_00d_00u_00r_00a_00l_00
  Player_1_Start = X:9164.89 Y:1757.15 Z:0.00
  Player_2_Start = X:13283.83 Y:5413.96 Z:0.00
  Player_3_Start = X:13203.73 Y:9153.55 Z:0.00
  Player_4_Start = X:9600.00 Y:13322.54 Z:0.00
  Player_5_Start = X:5816.63 Y:13306.59 Z:0.00
  Player_6_Start = X:1619.80 Y:9620.80 Z:0.00
  Player_7_Start = X:1538.34 Y:5771.67 Z:0.00
  Player_8_Start = X:5374.58 Y:1606.99 Z:0.00
END
"@
    } elseif ($MapName -ieq "kw_corridor_2v18_20p") {
        $matchPat = '^MapCache\s+.*kw_5Fcorridor_5F2v18_5F20p'
        $entry = @"
MapCache $key
  fileSize = $fileSize
  fileCRC = 0
  timestampLo = 0
  timestampHi = 0
  isOfficial = no
  isMultiplayer = yes
  isScenarioMP = no
  numPlayers = 20
  extentMin = X:0.00 Y:0.00 Z:0.00
  extentMax = X:14000.00 Y:9000.00 Z:0.00
  displayName = k_00w_00_5F_00c_00o_00r_00r_00i_00d_00o_00r_00_5F_002_00v_001_008_00_5F_002_000_00p_00
  description = 1_004_000_000_00x_009_000_000_00_20_002_000_00P_00_20_00p_00r_00o_00c_00e_00d_00u_00r_00a_00l_00
  Player_1_Start = X:2250.00 Y:3450.00 Z:0.00
  Player_2_Start = X:2250.00 Y:5550.00 Z:0.00
  Player_3_Start = X:8829.62 Y:4048.51 Z:0.00
  Player_4_Start = X:10083.06 Y:2056.80 Z:0.00
  Player_5_Start = X:12003.44 Y:2508.28 Z:0.00
  Player_6_Start = X:12670.38 Y:4951.49 Z:0.00
  Player_7_Start = X:11416.94 Y:6943.20 Z:0.00
  Player_8_Start = X:9496.56 Y:6491.72 Z:0.00
  Player_9_Start = X:9061.25 Y:3200.00 Z:0.00
  Player_10_Start = X:9496.56 Y:2508.28 Z:0.00
  Player_11_Start = X:10750.00 Y:1900.00 Z:0.00
  Player_12_Start = X:11416.94 Y:2056.80 Z:0.00
  Player_13_Start = X:12438.75 Y:3200.00 Z:0.00
  Player_14_Start = X:12670.38 Y:4048.51 Z:0.00
  Player_15_Start = X:12438.75 Y:5800.00 Z:0.00
  Player_16_Start = X:12003.44 Y:6491.72 Z:0.00
  Player_17_Start = X:10750.00 Y:7100.00 Z:0.00
  Player_18_Start = X:10083.06 Y:6943.20 Z:0.00
  Player_19_Start = X:9061.25 Y:5800.00 Z:0.00
  Player_20_Start = X:8829.62 Y:4951.49 Z:0.00
END
"@
    } else {
        $matchPat = '^MapCache\s+.*kw_5Fmassive_5F4x_5F20p'
        $entry = @"
MapCache $key
  fileSize = $fileSize
  fileCRC = 0
  timestampLo = 0
  timestampHi = 0
  isOfficial = no
  isMultiplayer = yes
  isScenarioMP = no
  numPlayers = 20
  extentMin = X:0.00 Y:0.00 Z:0.00
  extentMax = X:12000.00 Y:12000.00 Z:0.00
  displayName = k_00w_00_5F_00m_00a_00s_00s_00i_00v_00e_00_5F_004_00x_00_5F_002_000_00p_00
  description = 1_002_000_000_00x_001_002_000_000_00_20_002_000_00P_00_20_00p_00r_00o_00c_00e_00d_00u_00r_00a_00l_00
  Player_1_Start = X:7192.95 Y:1885.07 Z:0.00
  Player_2_Start = X:8431.80 Y:2417.31 Z:0.00
  Player_3_Start = X:10096.35 Y:7187.56 Z:0.00
  Player_4_Start = X:9643.01 Y:8472.74 Z:0.00
  Player_5_Start = X:4798.28 Y:10145.19 Z:0.00
  Player_6_Start = X:3542.05 Y:9621.22 Z:0.00
  Player_7_Start = X:1781.19 Y:4776.94 Z:0.00
  Player_8_Start = X:2461.88 Y:3598.45 Z:0.00
  Player_9_Start = X:9387.27 Y:3369.46 Z:0.00
  Player_10_Start = X:10105.81 Y:4519.16 Z:0.00
  Player_11_Start = X:10310.60 Y:5862.07 Z:0.00
  Player_12_Start = X:8629.78 Y:9386.30 Z:0.00
  Player_13_Start = X:7487.46 Y:10124.19 Z:0.00
  Player_14_Start = X:6136.45 Y:10264.25 Z:0.00
  Player_15_Start = X:2618.44 Y:8626.10 Z:0.00
  Player_16_Start = X:1848.43 Y:7497.34 Z:0.00
  Player_17_Start = X:1661.52 Y:6138.82 Z:0.00
  Player_18_Start = X:3360.67 Y:2601.41 Z:0.00
  Player_19_Start = X:4500.47 Y:1842.35 Z:0.00
  Player_20_Start = X:5863.09 Y:1721.29 Z:0.00
END
"@
    }

    $kept = New-Object System.Collections.Generic.List[string]
    if (Test-Path $cachePath) {
        $skip = $false
        foreach ($line in (Get-Content $cachePath)) {
            if (-not $skip -and $line -match $matchPat) {
                $skip = $true
                continue
            }
            if ($skip) {
                if ($line.Trim() -eq 'END') { $skip = $false }
                continue
            }
            [void]$kept.Add($line)
        }
    } else {
        [void]$kept.Add("; FILE: $cachePath /////////////////////////////////////////////////////////////")
        [void]$kept.Add("; This INI file is auto-generated - do not modify")
        [void]$kept.Add("; /////////////////////////////////////////////////////////////////////////////")
        [void]$kept.Add("")
    }

    if ($kept.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($kept[$kept.Count - 1])) {
        [void]$kept.Add("")
    }
    $finalText = ($kept -join "`r`n") + "`r`n" + ($entry -replace "`r?`n", "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText($cachePath, $finalText, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "[OK] Registered $MapName (20 players) in $cachePath"
}

function Install-NightSignalMod {
    param(
        [string]$RepoRoot,
        [string]$GameRoot,
        [string]$SumsPath,
        [bool]$Disable
    )
    $skuDefPath = Join-Path $GameRoot "CNC3EP1_english_1.3.SkuDef"
    $skuDefBak = "$skuDefPath.orig.bak"
    $modDstDir = Join-Path $GameRoot "Mods\NightSignal"
    $modLine = "try-add-config Mods\NightSignal\NightSignal_1.0.skudef"

    if ($Disable) {
        if (Test-Path $skuDefPath) {
            $lines = Get-Content $skuDefPath | Where-Object { $_.Trim() -ine $modLine }
            [System.IO.File]::WriteAllText($skuDefPath, (($lines -join "`r`n") + "`r`n"), (New-Object System.Text.ASCIIEncoding))
        }
        Write-Host "[OK] -NoNightSignal specified; disabled Night Signal in CNC3EP1_english_1.3.SkuDef"
        return
    }

    $modSrcDir = Join-Path $RepoRoot "mods\NightSignal"
    $modFiles = @("NightSignal_1.0.skudef", "NightSignal_1.0_Streams.big", "NightSignal_1.0_Misc.big")
    New-Item -ItemType Directory -Force -Path $modDstDir | Out-Null

    foreach ($fname in $modFiles) {
        $src = Join-Path $modSrcDir $fname
        if (-not (Test-Path $src)) { throw "Missing Night Signal mod file: $src" }
        $rel = "mods/NightSignal/$fname"
        $exp = Get-ExpectedHash -SumsPath $SumsPath -RelName $rel
        $act = (Get-FileHash $src -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($act -ne $exp) { throw "$rel SHA-256 mismatch (got $act, expected $exp)" }
        $dst = Join-Path $modDstDir $fname
        Copy-Item $src $dst -Force
        $copied = (Get-FileHash $dst -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($copied -ne $exp) { throw "Installed $fname SHA-256 mismatch after copy" }
    }

    if (-not (Test-Path $skuDefPath)) {
        throw "CNC3EP1_english_1.3.SkuDef not found at $skuDefPath"
    }
    if (-not (Test-Path $skuDefBak)) {
        Copy-Item $skuDefPath $skuDefBak -Force
        Write-Host "[OK] Backed up original CNC3EP1_english_1.3.SkuDef -> $skuDefBak"
    }

    $origLines = Get-Content $skuDefPath
    $filtered = @($origLines | Where-Object { $_.Trim() -ine $modLine })
    $updated = New-Object System.Collections.Generic.List[string]
    $inserted = $false
    foreach ($line in $filtered) {
        [void]$updated.Add($line)
        if (-not $inserted -and $line.Trim() -imatch '^set-exe\s+') {
            [void]$updated.Add($modLine)
            $inserted = $true
        }
    }
    if (-not $inserted) {
        $updated.Insert(0, $modLine)
    }
    [System.IO.File]::WriteAllText($skuDefPath, (($updated -join "`r`n") + "`r`n"), (New-Object System.Text.ASCIIEncoding))
    Write-Host "[OK] Installed Night Signal mod (SHA-256 verified) and enabled in CNC3EP1_english_1.3.SkuDef (pass -NoNightSignal to disable)"
}

# --- Main ---
$gameRoot = Find-KanesWrathDir -ExplicitDir $InstallDir
$retailDir = Join-Path $gameRoot "RetailExe\1.3"
$exePath = Join-Path $retailDir "cnc3ep1.dat"
$sumsPath = Join-Path $repoRoot "SHA256SUMS.txt"
$dllSrc = Join-Path $repoRoot "winmm.dll"
$iniSrc = Join-Path $repoRoot "kwlan.ini"
$uploadSrc = Join-Path $repoRoot "upload-logs.ps1"
$dxvkDllSrc = Join-Path $repoRoot "dxvk\d3d9.dll"
$dxvkConfSrc = Join-Path $repoRoot "dxvk\dxvk.conf"
$mapZip4x = Join-Path $repoRoot "maps\kw_massive_4x_20p.zip"
$mapZip5x = Join-Path $repoRoot "maps\kw_massive_5x_20p.zip"
$mapZipCorridor = Join-Path $repoRoot "maps\kw_corridor_2v18_20p.zip"

Write-Host "Installing Kane's Wrath Serverless LAN + 20-Player Maps (4x, 5x & 2v18 Corridor) into:"
Write-Host "  Game: $retailDir"

# 1. Verify checksums
$expDll = Get-ExpectedHash -SumsPath $sumsPath -RelName "winmm.dll"
$actDll = (Get-FileHash $dllSrc -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actDll -ne $expDll) { throw "winmm.dll SHA-256 mismatch (got $actDll, expected $expDll)" }

$expZip4x = Get-ExpectedHash -SumsPath $sumsPath -RelName "maps/kw_massive_4x_20p.zip"
$actZip4x = (Get-FileHash $mapZip4x -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actZip4x -ne $expZip4x) { throw "maps/kw_massive_4x_20p.zip SHA-256 mismatch (got $actZip4x, expected $expZip4x)" }

if (Test-Path $mapZip5x) {
    $expZip5x = Get-ExpectedHash -SumsPath $sumsPath -RelName "maps/kw_massive_5x_20p.zip"
    $actZip5x = (Get-FileHash $mapZip5x -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actZip5x -ne $expZip5x) { throw "maps/kw_massive_5x_20p.zip SHA-256 mismatch (got $actZip5x, expected $expZip5x)" }
}

if (Test-Path $mapZipCorridor) {
    $expZipCorridor = Get-ExpectedHash -SumsPath $sumsPath -RelName "maps/kw_corridor_2v18_20p.zip"
    $actZipCorridor = (Get-FileHash $mapZipCorridor -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actZipCorridor -ne $expZipCorridor) { throw "maps/kw_corridor_2v18_20p.zip SHA-256 mismatch (got $actZipCorridor, expected $expZipCorridor)" }
}

# 2. Preserve existing PlayerName if already configured and not overridden
$iniDst = Join-Path $retailDir "kwlan.ini"
if ([string]::IsNullOrWhiteSpace($PlayerName) -and (Test-Path $iniDst)) {
    $m = Select-String -Path $iniDst -Pattern '^\s*PlayerName\s*=\s*(.+)$' | Select-Object -First 1
    if ($m) {
        $existingName = $m.Matches[0].Groups[1].Value.Trim()
        if (-not [string]::IsNullOrWhiteSpace($existingName)) {
            $PlayerName = $existingName
        }
    }
}

# 3. Copy winmm.dll and kwlan.ini
Copy-Item $dllSrc (Join-Path $retailDir "winmm.dll") -Force
$copiedHash = (Get-FileHash (Join-Path $retailDir "winmm.dll") -Algorithm SHA256).Hash.ToLowerInvariant()
if ($copiedHash -ne $expDll) { throw "Installed winmm.dll SHA-256 mismatch after copy" }
Write-Host "[OK] Installed winmm.dll (SHA-256 verified)"

$iniContent = Get-Content $iniSrc -Raw
if (-not [string]::IsNullOrWhiteSpace($PlayerName)) {
    $iniContent = [regex]::Replace($iniContent, '(?m)^\s*PlayerName\s*=.*$', "PlayerName=$PlayerName")
}
[System.IO.File]::WriteAllText($iniDst, $iniContent, (New-Object System.Text.UTF8Encoding($false)))
Write-Host ("[OK] Installed kwlan.ini (PlayerName={0})" -f $(if ($PlayerName) { $PlayerName } else { "Friend" }))

if (Test-Path $uploadSrc) {
    Copy-Item $uploadSrc (Join-Path $retailDir "upload-logs.ps1") -Force
    Write-Host "[OK] Installed upload-logs.ps1 (enables automatic crash/OOM/desync report uploads to S3)"
}

# 3b. Install 32-bit DXVK (D3D9 -> Vulkan) to cut 32-bit VA mirroring and draw-call CPU overhead
$dxvkDllDst = Join-Path $retailDir "d3d9.dll"
$dxvkConfDst = Join-Path $retailDir "dxvk.conf"
if ($NoDxvk) {
    foreach ($f in @($dxvkDllDst, $dxvkConfDst)) {
        if (Test-Path $f) { Remove-Item $f -Force }
    }
    Write-Host "[OK] -NoDxvk specified; using stock Windows Direct3D9"
} elseif ((Test-Path $dxvkDllSrc) -and (Test-Path "$env:WINDIR\SysWOW64\vulkan-1.dll")) {
    $expDxvk = Get-ExpectedHash -SumsPath $sumsPath -RelName "dxvk/d3d9.dll"
    $actDxvk = (Get-FileHash $dxvkDllSrc -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actDxvk -ne $expDxvk) { throw "dxvk/d3d9.dll SHA-256 mismatch (got $actDxvk, expected $expDxvk)" }
    Copy-Item $dxvkDllSrc $dxvkDllDst -Force
    if (Test-Path $dxvkConfSrc) { Copy-Item $dxvkConfSrc $dxvkConfDst -Force }
    Write-Host "[OK] Installed 32-bit DXVK (d3d9.dll -> Vulkan + dxvk.conf) for extra 32-bit VA headroom (pass -NoDxvk to disable)"
} else {
    Write-Host "[INFO] 32-bit Vulkan runtime not detected; skipping DXVK and keeping stock Direct3D9"
}

# 4. Enable 4GB Large Address Aware on cnc3ep1.dat (required for 20-player massive maps)
Enable-LargeAddressAware -ExePath $exePath

# 5. Extract kw_massive_4x_20p & kw_massive_5x_20p maps + register in MapCache.ini
$mapsRoot = Join-Path $env:APPDATA "Command & Conquer 3 Kane's Wrath\Maps"
$mapDestDir4x = Join-Path $mapsRoot "kw_massive_4x_20p"
New-Item -ItemType Directory -Force -Path $mapDestDir4x | Out-Null
Expand-Archive -Path $mapZip4x -DestinationPath $mapDestDir4x -Force
$mapFile4x = Join-Path $mapDestDir4x "kw_massive_4x_20p.map"
if (-not (Test-Path $mapFile4x)) { throw "Extraction failed: $mapFile4x not found" }
Write-Host ("[OK] Extracted kw_massive_4x_20p.map ({0} bytes)" -f (Get-Item $mapFile4x).Length)
Register-20pMapCache -MapsRoot $mapsRoot -MapFilePath $mapFile4x -MapName "kw_massive_4x_20p"

if (Test-Path $mapZip5x) {
    $mapDestDir5x = Join-Path $mapsRoot "kw_massive_5x_20p"
    New-Item -ItemType Directory -Force -Path $mapDestDir5x | Out-Null
    Expand-Archive -Path $mapZip5x -DestinationPath $mapDestDir5x -Force
    $mapFile5x = Join-Path $mapDestDir5x "kw_massive_5x_20p.map"
    if (-not (Test-Path $mapFile5x)) { throw "Extraction failed: $mapFile5x not found" }
    Write-Host ("[OK] Extracted kw_massive_5x_20p.map ({0} bytes)" -f (Get-Item $mapFile5x).Length)
    Register-20pMapCache -MapsRoot $mapsRoot -MapFilePath $mapFile5x -MapName "kw_massive_5x_20p"
}

if (Test-Path $mapZipCorridor) {
    $mapDestDirCorridor = Join-Path $mapsRoot "kw_corridor_2v18_20p"
    New-Item -ItemType Directory -Force -Path $mapDestDirCorridor | Out-Null
    Expand-Archive -Path $mapZipCorridor -DestinationPath $mapDestDirCorridor -Force
    $mapFileCorridor = Join-Path $mapDestDirCorridor "kw_corridor_2v18_20p.map"
    if (-not (Test-Path $mapFileCorridor)) { throw "Extraction failed: $mapFileCorridor not found" }
    Write-Host ("[OK] Extracted kw_corridor_2v18_20p.map ({0} bytes)" -f (Get-Item $mapFileCorridor).Length)
    Register-20pMapCache -MapsRoot $mapsRoot -MapFilePath $mapFileCorridor -MapName "kw_corridor_2v18_20p"
}

# 6. Install compiled Night Signal faction mod (Marked of Kane slot) + register in SkuDef
Install-NightSignalMod -RepoRoot $repoRoot -GameRoot $gameRoot -SumsPath $sumsPath -Disable:$NoNightSignal

Write-Host ""
Write-Host "Setup complete! Launch Kane's Wrath from Steam -> Multiplayer -> Network."
Write-Host "Night Signal replaces the Marked of Kane slot (identical compiled build required on both PCs)."
Write-Host "When the host selects 'kw_massive_4x_20p', slots 8..19 auto-fill deterministically to 20 total players."
