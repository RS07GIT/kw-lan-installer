<#
.SYNOPSIS
    Collects Kane's Wrath serverless LAN & crash/OOM diagnostics and uploads them to the write-only S3 log bucket.

.DESCRIPTION
    Scrapes kwlan-crash-report.txt, Windows Error Reporting (WER) Report.wer crash files,
    Windows Event Logs (Application Event IDs 1000/1001 + System OOM Event ID 2004),
    cnc3ep1.dat 4GB Large Address Aware (LAA) status, System RAM / Pagefile / GPU VRAM,
    Options.ini, installed custom maps + MapCache.ini, kwlan.ini, installed winmm.dll SHA-256,
    and kwlan.log into a single text report (capped under 430 KiB) and POSTs it to the
    write-only S3 log upload endpoint.

    Also invoked automatically in the background by winmm.dll whenever cnc3ep1.dat hits
    a fatal crash or Out-of-Memory error.

    No AWS credentials are needed or stored here; the endpoint only has s3:PutObject permission
    and cannot read, list, or delete uploaded logs.

.PARAMETER GameDir
    Optional override for the Kane's Wrath RetailExe\1.3 directory. Auto-detected if omitted.

.PARAMETER UploadUrl
    Optional override for the HTTPS log upload endpoint URL.

.PARAMETER Note
    Optional short description of the problem (e.g. "Out of memory 10 minutes into match").

.PARAMETER DelaySeconds
    Optional delay before collecting diagnostics (used by automatic crash hooks so Windows
    finishes writing WER and Event Log entries).

.PARAMETER AutoCrash
    Marks this upload as automatically triggered by winmm.dll on crash/OOM.

.PARAMETER DryRun
    Collects the diagnostic report and writes it to a local file without uploading.
#>
[CmdletBinding()]
param(
    [string]$GameDir = "",
    [string]$UploadUrl = "https://erf33jqu4v5jvrettosjnqaluq0fqemk.lambda-url.eu-west-1.on.aws/",
    [string]$Note = "",
    [int]$DelaySeconds = 0,
    [switch]$AutoCrash,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($DelaySeconds -gt 0) {
    Start-Sleep -Seconds ([Math]::Min($DelaySeconds, 30))
}

# Ensure TLS 1.2+ on Windows PowerShell 5.1
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
    # Ignore on newer PowerShell / .NET where OS defaults already enforce TLS 1.2+
}

function Find-GameDir {
    param([string]$Override)
    if ($Override -and (Test-Path $Override)) {
        return (Resolve-Path $Override).Path
    }

    if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot "cnc3ep1.dat"))) {
        return $PSScriptRoot
    }

    $regPaths = @(
        "HKLM:\SOFTWARE\WOW6432Node\Electronic Arts\Electronic Arts\Command and Conquer 3 Kanes Wrath",
        "HKLM:\SOFTWARE\Electronic Arts\Electronic Arts\Command and Conquer 3 Kanes Wrath"
    )
    foreach ($rp in $regPaths) {
        $prop = Get-ItemProperty -Path $rp -ErrorAction SilentlyContinue
        if ($prop -and $prop.PSObject.Properties["installpath"] -and $prop.installpath) {
            $candidate = Join-Path $prop.installpath "RetailExe\1.3"
            if (Test-Path $candidate) { return $candidate }
        }
    }

    $vdfCandidates = @(
        "C:\Program Files (x86)\Steam\steamapps\libraryfolders.vdf",
        "C:\Program Files\Steam\steamapps\libraryfolders.vdf"
    )
    foreach ($vdf in $vdfCandidates) {
        if (-not (Test-Path $vdf)) { continue }
        $lines = Get-Content -Path $vdf -ErrorAction SilentlyContinue
        foreach ($line in $lines) {
            if ($line -match '"path"\s+"([^"]+)"') {
                $libPath = $Matches[1] -replace '\\\\', '\'
                $candidate = Join-Path $libPath "steamapps\common\Command and Conquer 3 - Kane's Wrath\RetailExe\1.3"
                if (Test-Path $candidate) { return $candidate }
            }
        }
    }

    $defaultPath = "C:\Program Files (x86)\Steam\steamapps\common\Command and Conquer 3 - Kane's Wrath\RetailExe\1.3"
    if (Test-Path $defaultPath) { return $defaultPath }
    return ""
}

function Parse-KwlanIni {
    param([string]$Path)
    $result = @{
        Room           = "bobieses-kw-room"
        PlayerName     = $env:USERNAME
        ServerUrl      = ""
        CrashUploadUrl = ""
        Raw            = ""
    }
    if (-not (Test-Path $Path)) { return $result }
    $raw = Get-Content -Path $Path -Raw -ErrorAction SilentlyContinue
    if ($null -eq $raw) { return $result }
    $result.Raw = $raw
    foreach ($line in ($raw -split "`r?`n")) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^Room\s*=\s*(.+)$') { $result.Room = $Matches[1].Trim() }
        elseif ($trimmed -match '^PlayerName\s*=\s*(.+)$') { $result.PlayerName = $Matches[1].Trim() }
        elseif ($trimmed -match '^ServerUrl\s*=\s*(.+)$') { $result.ServerUrl = $Matches[1].Trim() }
        elseif ($trimmed -match '^CrashUploadUrl\s*=\s*(.+)$') { $result.CrashUploadUrl = $Matches[1].Trim() }
    }
    return $result
}

function Get-PeLaaInfo {
    param([string]$ExePath)
    if (-not (Test-Path $ExePath)) { return "<MISSING>" }
    try {
        $fs = [System.IO.File]::Open($ExePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $hdr = New-Object byte[] 4096
            $read = $fs.Read($hdr, 0, $hdr.Length)
            if ($read -lt 0x40) { return "UNREADABLE (short file)" }
            $peOff = [BitConverter]::ToInt32($hdr, 0x3C)
            if ($peOff -lt 0 -or ($peOff + 24) -gt $read) { return "UNREADABLE (peOff=$peOff)" }
            if ($hdr[$peOff] -ne 0x50 -or $hdr[$peOff + 1] -ne 0x45) { return "INVALID PE SIGNATURE" }
            $chars = [BitConverter]::ToUInt16($hdr, $peOff + 22)
            $laa = (($chars -band 0x0020) -ne 0)
            return ("LargeAddressAware4GB={0} (PE Characteristics=0x{1:X4})" -f $laa, $chars)
        } finally {
            $fs.Dispose()
        }
    } catch {
        return "ERROR: $($_.Exception.Message)"
    }
}

function Test-TcpPort {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 3000)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $client.BeginConnect($HostName, $Port, $null, $null)
        $ok = $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if (-not $ok) { return "TIMEOUT (${TimeoutMs}ms)" }
        $client.EndConnect($ar)
        return "OK"
    } catch {
        return "ERROR: $($_.Exception.Message)"
    } finally {
        $client.Close()
    }
}

function Read-TextShared {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) { return $null }
    try {
        $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true)
            try {
                return $sr.ReadToEnd()
            } finally {
                $sr.Dispose()
            }
        } finally {
            $fs.Dispose()
        }
    } catch {
        return $null
    }
}

$resolvedGameDir = Find-GameDir -Override $GameDir
$iniPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan.ini" } else { "" }
$logPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan.log" } else { "" }
$dllPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "winmm.dll" } else { "" }
$exePath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "cnc3ep1.dat" } else { "" }
$crashSnapPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan-crash-report.txt" } else { "" }
$crashUploadedPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan-crash-report.uploaded.txt" } else { "" }
$desyncSnapPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan-desync-report.txt" } else { "" }
$desyncUploadedPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan-desync-report.uploaded.txt" } else { "" }
$iniInfo = Parse-KwlanIni -Path $iniPath
if ($iniInfo.CrashUploadUrl -and -not $PSBoundParameters.ContainsKey("UploadUrl")) {
    $UploadUrl = $iniInfo.CrashUploadUrl
}

$sb = New-Object System.Text.StringBuilder
$null = $sb.AppendLine("=== KANE'S WRATH SERVERLESS LAN CRASH & DIAGNOSTIC REPORT ===")
$null = $sb.AppendLine("GeneratedUtc: $((Get-Date).ToUniversalTime().ToString('o'))")
$null = $sb.AppendLine("TriggerMode:  $(if ($AutoCrash) { 'AUTO-CRASH' } else { 'MANUAL' })")
$null = $sb.AppendLine("PlayerName:   $($iniInfo.PlayerName)")
$null = $sb.AppendLine("Room:         $($iniInfo.Room)")
if ($Note) { $null = $sb.AppendLine("UserNote:     $Note") }
$null = $sb.AppendLine("OSVersion:    $([System.Environment]::OSVersion.VersionString) (64BitOS=$([System.Environment]::Is64BitOperatingSystem))")
$null = $sb.AppendLine("PSVersion:    $($PSVersionTable.PSVersion)")
$null = $sb.AppendLine("GameDir:      $(if ($resolvedGameDir) { $resolvedGameDir } else { '<NOT FOUND>' })")

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== INSTALLED FILES & 4GB LAA CHECK ===")
if ($resolvedGameDir) {
    foreach ($fname in @("cnc3ep1.dat", "cnc3ep1.dat.orig.bak", "winmm.dll", "d3d9.dll", "dxvk.conf", "kwlan.ini", "kwlan.log", "upload-logs.ps1")) {
        $fp = Join-Path $resolvedGameDir $fname
        if (Test-Path $fp) {
            $fi = Get-Item $fp
            $null = $sb.AppendLine(("{0,-22} {1,10} bytes  mtime={2}" -f $fi.Name, $fi.Length, $fi.LastWriteTimeUtc.ToString('o')))
        } else {
            $null = $sb.AppendLine(("{0,-22} <MISSING>" -f $fname))
        }
    }
    $null = $sb.AppendLine("cnc3ep1.dat PE LAA: $(Get-PeLaaInfo -ExePath $exePath)")
    if (Test-Path $exePath) {
        try {
            $exeSha = (Get-FileHash -Path $exePath -Algorithm SHA256).Hash.ToLower()
            $null = $sb.AppendLine("Installed cnc3ep1.dat SHA256: $exeSha")
        } catch {
            $null = $sb.AppendLine("Installed cnc3ep1.dat SHA256: <READ ERROR: $($_.Exception.Message)>")
        }
    }
    if (Test-Path $dllPath) {
        $sha = (Get-FileHash -Path $dllPath -Algorithm SHA256).Hash.ToLower()
        $null = $sb.AppendLine("Installed winmm.dll SHA256:   $sha")
    }
} else {
    $null = $sb.AppendLine("Could not locate RetailExe\1.3 directory.")
}

$repoSums = Join-Path $PSScriptRoot "SHA256SUMS.txt"
if (Test-Path $repoSums) {
    $null = $sb.AppendLine("")
    $null = $sb.AppendLine("=== REPO SHA256SUMS.txt ===")
    $null = $sb.AppendLine((Get-Content -Path $repoSums -Raw).Trim())
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== SYSTEM MEMORY, PAGEFILE & GPU ===")
try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($os) {
        $totPhys = [Math]::Round($os.TotalVisibleMemorySize / 1024.0, 1)
        $freePhys = [Math]::Round($os.FreePhysicalMemory / 1024.0, 1)
        $totVirt = [Math]::Round($os.TotalVirtualMemorySize / 1024.0, 1)
        $freeVirt = [Math]::Round($os.FreeVirtualMemory / 1024.0, 1)
        $null = $sb.AppendLine("RAM:      Total=${totPhys}MB Free=${freePhys}MB")
        $null = $sb.AppendLine("Commit:   Total=${totVirt}MB Free=${freeVirt}MB")
    }
    $pfs = Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction SilentlyContinue
    foreach ($pf in $pfs) {
        $null = $sb.AppendLine("Pagefile: $($pf.Name) Allocated=$($pf.AllocatedBaseSize)MB CurrentUsage=$($pf.CurrentUsage)MB PeakUsage=$($pf.PeakUsage)MB")
    }
} catch {
    $null = $sb.AppendLine("Memory query failed: $($_.Exception.Message)")
}
try {
    $gpus = Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue
    foreach ($g in $gpus) {
        $vramMb = if ($g.AdapterRAM) { [Math]::Round([double]$g.AdapterRAM / 1048576.0, 0) } else { 0 }
        $null = $sb.AppendLine("GPU: $($g.Name)  VRAM~=${vramMb}MB  Mode=$($g.CurrentHorizontalResolution)x$($g.CurrentVerticalResolution)@$($g.CurrentRefreshRate)Hz  Driver=$($g.DriverVersion)")
    }
} catch {
    $null = $sb.AppendLine("GPU query failed: $($_.Exception.Message)")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== IN-PROCESS CRASH SNAPSHOT (kwlan-crash-report.txt) ===")
$snapText = Read-TextShared -Path $crashSnapPath
if (-not $snapText) {
    $snapText = Read-TextShared -Path $crashUploadedPath
    if ($snapText) {
        $null = $sb.AppendLine("[from kwlan-crash-report.uploaded.txt]")
    }
}
if ($snapText) {
    $null = $sb.AppendLine($snapText.Trim())
} else {
    $null = $sb.AppendLine("<NONE>")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== IN-PROCESS DESYNC SNAPSHOT (kwlan-desync-report.txt) ===")
$desyncText = Read-TextShared -Path $desyncSnapPath
if (-not $desyncText) {
    $desyncText = Read-TextShared -Path $desyncUploadedPath
    if ($desyncText) {
        $null = $sb.AppendLine("[from kwlan-desync-report.uploaded.txt]")
    }
}
if ($desyncText) {
    $null = $sb.AppendLine($desyncText.Trim())
} else {
    $null = $sb.AppendLine("<NONE>")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== WINDOWS ERROR REPORTING (WER) CRASH REPORTS ===")
try {
    $werRoots = @(
        "C:\ProgramData\Microsoft\Windows\WER\ReportArchive",
        "C:\ProgramData\Microsoft\Windows\WER\ReportQueue",
        (Join-Path $env:LOCALAPPDATA "Microsoft\Windows\WER\ReportArchive"),
        (Join-Path $env:LOCALAPPDATA "Microsoft\Windows\WER\ReportQueue")
    )
    $werDirs = @()
    foreach ($root in $werRoots) {
        if (Test-Path $root) {
            $werDirs += Get-ChildItem -Path $root -Directory -Filter "*cnc3ep1*" -ErrorAction SilentlyContinue
        }
    }
    $werDirs = $werDirs | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 3
    if ($werDirs) {
        foreach ($d in $werDirs) {
            $werFile = Join-Path $d.FullName "Report.wer"
            $null = $sb.AppendLine("--- WER: $($d.Name) (mtime=$($d.LastWriteTimeUtc.ToString('o'))) ---")
            try {
                if (Test-Path $werFile) {
                    $werRaw = Get-Content -Path $werFile -ErrorAction Stop
                    # Keep the most useful diagnostic keys (skip long LoadedModule[N] lists past 15 entries)
                    $keptWer = New-Object System.Collections.Generic.List[string]
                    $modCount = 0
                    foreach ($wl in $werRaw) {
                        if ($wl -match '^LoadedModule\[') {
                            $modCount++
                            if ($modCount -le 12 -or $wl -match 'winmm|d3d9|cnc3|nvd3d|aticfx|igd|dxgi') {
                                [void]$keptWer.Add($wl)
                            }
                        } else {
                            [void]$keptWer.Add($wl)
                        }
                    }
                    if ($modCount -gt 12) {
                        [void]$keptWer.Add("(Total LoadedModule entries: $modCount)")
                    }
                    $werJoined = ($keptWer -join "`n")
                    if ($werJoined.Length -gt 8000) { $werJoined = $werJoined.Substring(0, 8000) + "`n...[WER TRUNCATED]" }
                    $null = $sb.AppendLine($werJoined)
                } else {
                    $null = $sb.AppendLine("<Report.wer missing>")
                }
            } catch {
                $null = $sb.AppendLine("<unreadable: $($_.Exception.Message)>")
            }
        }
    } else {
        $null = $sb.AppendLine("None found")
    }
} catch {
    $null = $sb.AppendLine("WER query skipped: $($_.Exception.Message)")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== RECENT WINDOWS CRASH & OOM EVENTS (last 48h) ===")
try {
    $appEvents = Get-WinEvent -FilterHashtable @{
        LogName   = "Application"
        Id        = @(1000, 1001)
        StartTime = (Get-Date).AddDays(-2)
    } -MaxEvents 150 -ErrorAction SilentlyContinue | Where-Object {
        $_.Message -match "cnc3ep1|CNC3EP1|winmm\.dll"
    } | Select-Object -First 8
    if ($appEvents) {
        foreach ($ev in $appEvents) {
            $null = $sb.AppendLine("[$($ev.TimeCreated.ToUniversalTime().ToString('o'))] Application Id=$($ev.Id) Provider=$($ev.ProviderName)")
            $null = $sb.AppendLine($ev.Message.Trim())
        }
    } else {
        $null = $sb.AppendLine("Application 1000/1001: None")
    }

    $oomEvents = Get-WinEvent -FilterHashtable @{
        LogName   = "System"
        Id        = 2004
        StartTime = (Get-Date).AddDays(-2)
    } -MaxEvents 10 -ErrorAction SilentlyContinue | Select-Object -First 5
    if ($oomEvents) {
        foreach ($ev in $oomEvents) {
            $null = $sb.AppendLine("[$($ev.TimeCreated.ToUniversalTime().ToString('o'))] System OOM Id=$($ev.Id) Provider=$($ev.ProviderName)")
            $null = $sb.AppendLine($ev.Message.Trim())
        }
    } else {
        $null = $sb.AppendLine("System OOM 2004: None")
    }
} catch {
    $null = $sb.AppendLine("Event query skipped: $($_.Exception.Message)")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== kwlan.ini ===")
if ($iniInfo.Raw) {
    $null = $sb.AppendLine($iniInfo.Raw.Trim())
} else {
    $null = $sb.AppendLine("<MISSING>")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== OPTIONS.INI ===")
$profilesRoot = Join-Path $env:APPDATA "Command & Conquer 3 Kane's Wrath\Profiles"
if (Test-Path $profilesRoot) {
    $optFiles = Get-ChildItem -Path $profilesRoot -Filter "Options.ini" -Recurse -ErrorAction SilentlyContinue
    foreach ($of in $optFiles) {
        $null = $sb.AppendLine("--- $($of.FullName) ---")
        $null = $sb.AppendLine(((Get-Content -Path $of.FullName -Raw -ErrorAction SilentlyContinue) -replace "`0", "").Trim())
    }
} else {
    $null = $sb.AppendLine("Profiles folder not found at $profilesRoot")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== INSTALLED CUSTOM MAPS & MAPCACHE.INI ===")
$mapsRoot = Join-Path $env:APPDATA "Command & Conquer 3 Kane's Wrath\Maps"
if (Test-Path $mapsRoot) {
    $mapFiles = Get-ChildItem -Path $mapsRoot -Recurse -File -ErrorAction SilentlyContinue
    foreach ($mf in $mapFiles) {
        $rel = $mf.FullName.Substring($mapsRoot.Length).TrimStart('\')
        $null = $sb.AppendLine(("{0,-48} {1,10} bytes  mtime={2}" -f $rel, $mf.Length, $mf.LastWriteTimeUtc.ToString('o')))
    }
    $m4x = Join-Path $mapsRoot "kw_massive_4x_20p\kw_massive_4x_20p.map"
    if (Test-Path $m4x) {
        $msha = (Get-FileHash -Path $m4x -Algorithm SHA256).Hash.ToLower()
        $null = $sb.AppendLine("kw_massive_4x_20p.map SHA256: $msha")
    }
    $mcPath = Join-Path $mapsRoot "MapCache.ini"
    if (Test-Path $mcPath) {
        $mcRaw = Get-Content -Path $mcPath -Raw -ErrorAction SilentlyContinue
        if ($mcRaw) {
            if ($mcRaw.Length -gt 8000) { $mcRaw = $mcRaw.Substring(0, 8000) + "`n...[MapCache.ini TRUNCATED]" }
            $null = $sb.AppendLine("--- MapCache.ini ---")
            $null = $sb.AppendLine($mcRaw.Trim())
        }
    }
} else {
    $null = $sb.AppendLine("Maps folder not found at $mapsRoot")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== PROCESS & NETWORK CHECK ===")
$procs = Get-Process -Name "cnc3*" -ErrorAction SilentlyContinue
if ($procs) {
    foreach ($p in $procs) {
        $wsMb = [Math]::Round($p.WorkingSet64 / 1048576.0, 1)
        $pmMb = [Math]::Round($p.PrivateMemorySize64 / 1048576.0, 1)
        $vmMb = [Math]::Round($p.VirtualMemorySize64 / 1048576.0, 1)
        $null = $sb.AppendLine("Running: $($p.Name) (PID=$($p.Id) WS=${wsMb}MB Private=${pmMb}MB Virtual=${vmMb}MB)")
    }
} else {
    $null = $sb.AppendLine("Running: none (game currently closed)")
}
if ($iniInfo.ServerUrl -match '^wss?://([^/:]+)(?::(\d+))?') {
    $wsHost = $Matches[1]
    $wsPort = if ($Matches[2]) { [int]$Matches[2] } elseif ($iniInfo.ServerUrl -like "wss://*") { 443 } else { 80 }
    $tcpRes = Test-TcpPort -HostName $wsHost -Port $wsPort
    $null = $sb.AppendLine("TCP check ${wsHost}:${wsPort} => $tcpRes")
}
try {
    $fwProfiles = Get-NetFirewallProfile -ErrorAction SilentlyContinue
    foreach ($fw in $fwProfiles) {
        $null = $sb.AppendLine("Firewall $($fw.Name): Enabled=$($fw.Enabled) DefaultInbound=$($fw.DefaultInboundAction) DefaultOutbound=$($fw.DefaultOutboundAction)")
    }
} catch {
    $null = $sb.AppendLine("Firewall query skipped: $($_.Exception.Message)")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== kwlan.log ===")
$maxTotalChars = 390000
$remainingBudget = [Math]::Max(40000, $maxTotalChars - $sb.Length)
$logRaw = Read-TextShared -Path $logPath
if ($null -ne $logRaw) {
    # Strip legacy KERNEL32.DLL IsBadReadPtr VEH spam if present in older logs
    $filteredLines = ($logRaw -split "`r?`n") | Where-Object { $_ -notmatch "KERNEL32\.DLL rva=0x1ca9e" }
    $logClean = $filteredLines -join "`n"
    if ($logClean.Length -gt $remainingBudget) {
        $headLen = [Math]::Min(35000, [int]($remainingBudget / 6))
        $tailLen = $remainingBudget - $headLen
        $null = $sb.AppendLine("[TRUNCATED: original $($logClean.Length) chars; keeping first $headLen + last $tailLen chars]")
        $null = $sb.AppendLine($logClean.Substring(0, $headLen))
        $null = $sb.AppendLine("... [MIDDLE OMITTED] ...")
        $null = $sb.AppendLine($logClean.Substring($logClean.Length - $tailLen))
    } else {
        $null = $sb.AppendLine($logClean.TrimEnd())
    }
} else {
    $null = $sb.AppendLine("<MISSING>")
}

$reportText = $sb.ToString()

if ($DryRun) {
    $outFile = Join-Path $env:TEMP ("kwlan-diag-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".log")
    Set-Content -Path $outFile -Value $reportText -Encoding UTF8
    Write-Host "DryRun complete. Report saved to: $outFile ($($reportText.Length) chars)"
    exit 0
}

$endpoint = $UploadUrl.TrimEnd("/") + "/logs"
$payloadObj = @{
    room    = $iniInfo.Room
    player  = $iniInfo.PlayerName
    content = $reportText
}
$jsonBody = $payloadObj | ConvertTo-Json -Depth 3 -Compress
$bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($jsonBody)

Write-Host "Uploading diagnostic report ($($bodyBytes.Length) bytes) to write-only S3 endpoint..."
$resp = Invoke-RestMethod -Uri $endpoint -Method Post -ContentType "application/json; charset=utf-8" -Body $bodyBytes -TimeoutSec 25

# Record last upload key & mark pending crash snapshot as uploaded so next launch won't duplicate it
if ($resolvedGameDir) {
    try {
        $receipt = @(
            "UploadedUtc: $((Get-Date).ToUniversalTime().ToString('o'))"
            "TriggerMode: $(if ($AutoCrash) { 'AUTO-CRASH' } else { 'MANUAL' })"
            "Bucket:      $($resp.bucket)"
            "Key:         $($resp.key)"
            "Bytes:       $($resp.bytes)"
        )
        Set-Content -Path (Join-Path $resolvedGameDir "kwlan-last-upload.txt") -Value $receipt -Encoding UTF8
        if (Test-Path $crashSnapPath) {
            Move-Item -Path $crashSnapPath -Destination $crashUploadedPath -Force
        }
        if (Test-Path $desyncSnapPath) {
            Move-Item -Path $desyncSnapPath -Destination $desyncUploadedPath -Force
        }
    } catch {
        # Non-fatal receipt write failure
    }
}

Write-Host "Upload succeeded!"
Write-Host "  Bucket: $($resp.bucket)"
Write-Host "  Key:    $($resp.key)"
Write-Host "  Bytes:  $($resp.bytes)"
Write-Host "Share the Key above with the host so they can inspect your logs."
