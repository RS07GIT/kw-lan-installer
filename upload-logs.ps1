<#
.SYNOPSIS
    Collects Kane's Wrath serverless LAN diagnostics and uploads them to the write-only S3 log bucket.

.DESCRIPTION
    Scrapes kwlan.log, kwlan.ini, installed winmm.dll SHA-256, Options.ini, display/GPU info,
    recent cnc3ep1.dat Windows crash events, and basic connectivity checks into a single text
    report (capped under 450 KiB) and POSTs it to the write-only log upload endpoint.

    No AWS credentials are needed or stored here; the endpoint only has s3:PutObject permission
    and cannot read, list, or delete uploaded logs.

.PARAMETER GameDir
    Optional override for the Kane's Wrath RetailExe\1.3 directory. Auto-detected if omitted.

.PARAMETER UploadUrl
    Optional override for the HTTPS log upload endpoint URL.

.PARAMETER Note
    Optional short description of the problem (e.g. "Could not see host in Network lobby").

.PARAMETER DryRun
    Collects the diagnostic report and writes it to a local file without uploading.
#>
[CmdletBinding()]
param(
    [string]$GameDir = "",
    [string]$UploadUrl = "https://erf33jqu4v5jvrettosjnqaluq0fqemk.lambda-url.eu-west-1.on.aws/",
    [string]$Note = "",
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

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
        Room       = "bobieses-kw-room"
        PlayerName = $env:USERNAME
        ServerUrl  = ""
        Raw        = ""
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
    }
    return $result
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

$resolvedGameDir = Find-GameDir -Override $GameDir
$iniPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan.ini" } else { "" }
$logPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "kwlan.log" } else { "" }
$dllPath = if ($resolvedGameDir) { Join-Path $resolvedGameDir "winmm.dll" } else { "" }
$iniInfo = Parse-KwlanIni -Path $iniPath

$sb = New-Object System.Text.StringBuilder
$null = $sb.AppendLine("=== KANE'S WRATH SERVERLESS LAN DIAGNOSTIC REPORT ===")
$null = $sb.AppendLine("GeneratedUtc: $((Get-Date).ToUniversalTime().ToString('o'))")
$null = $sb.AppendLine("PlayerName:   $($iniInfo.PlayerName)")
$null = $sb.AppendLine("Room:         $($iniInfo.Room)")
if ($Note) { $null = $sb.AppendLine("UserNote:     $Note") }
$null = $sb.AppendLine("OSVersion:    $([System.Environment]::OSVersion.VersionString)")
$null = $sb.AppendLine("PSVersion:    $($PSVersionTable.PSVersion)")
$null = $sb.AppendLine("GameDir:      $(if ($resolvedGameDir) { $resolvedGameDir } else { '<NOT FOUND>' })")

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== INSTALLED FILES ===")
if ($resolvedGameDir) {
    foreach ($fname in @("cnc3ep1.dat", "winmm.dll", "kwlan.ini", "kwlan.log")) {
        $fp = Join-Path $resolvedGameDir $fname
        if (Test-Path $fp) {
            $fi = Get-Item $fp
            $null = $sb.AppendLine(("{0,-15} {1,10} bytes  mtime={2}" -f $fi.Name, $fi.Length, $fi.LastWriteTimeUtc.ToString('o')))
        } else {
            $null = $sb.AppendLine(("{0,-15} <MISSING>" -f $fname))
        }
    }
    if (Test-Path $dllPath) {
        $sha = (Get-FileHash -Path $dllPath -Algorithm SHA256).Hash.ToLower()
        $null = $sb.AppendLine("Installed winmm.dll SHA256: $sha")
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
$null = $sb.AppendLine("=== kwlan.ini ===")
if ($iniInfo.Raw) {
    $null = $sb.AppendLine($iniInfo.Raw.Trim())
} else {
    $null = $sb.AppendLine("<MISSING>")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== DISPLAY & OPTIONS.INI ===")
try {
    $gpus = Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue
    foreach ($g in $gpus) {
        $null = $sb.AppendLine("GPU: $($g.Name)  Mode=$($g.CurrentHorizontalResolution)x$($g.CurrentVerticalResolution)@$($g.CurrentRefreshRate)Hz  Driver=$($g.DriverVersion)")
    }
} catch {
    $null = $sb.AppendLine("GPU query failed: $($_.Exception.Message)")
}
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
$null = $sb.AppendLine("=== PROCESS & NETWORK CHECK ===")
$procs = Get-Process -Name "cnc3*" -ErrorAction SilentlyContinue
if ($procs) {
    foreach ($p in $procs) {
        $null = $sb.AppendLine("Running: $($p.Name) (PID=$($p.Id))")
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
$null = $sb.AppendLine("=== RECENT WINDOWS APPLICATION CRASH EVENTS (cnc3ep1, last 24h) ===")
try {
    $events = Get-WinEvent -FilterHashtable @{
        LogName   = "Application"
        Level     = 2
        StartTime = (Get-Date).AddDays(-1)
    } -MaxEvents 100 -ErrorAction SilentlyContinue | Where-Object {
        $_.Message -match "cnc3ep1|CNC3EP1|winmm\.dll"
    } | Select-Object -First 5
    if ($events) {
        foreach ($ev in $events) {
            $null = $sb.AppendLine("[$($ev.TimeCreated.ToUniversalTime().ToString('o'))] Id=$($ev.Id) Provider=$($ev.ProviderName)")
            $null = $sb.AppendLine($ev.Message.Trim())
        }
    } else {
        $null = $sb.AppendLine("None")
    }
} catch {
    $null = $sb.AppendLine("Event query skipped: $($_.Exception.Message)")
}

$null = $sb.AppendLine("")
$null = $sb.AppendLine("=== kwlan.log ===")
$maxLogChars = 380000
if ($logPath -and (Test-Path $logPath)) {
    $logRaw = Get-Content -Path $logPath -Raw -ErrorAction SilentlyContinue
    if ($null -eq $logRaw) {
        $null = $sb.AppendLine("<EMPTY>")
    } elseif ($logRaw.Length -gt $maxLogChars) {
        $headLen = 40000
        $tailLen = $maxLogChars - $headLen
        $null = $sb.AppendLine("[TRUNCATED: original $($logRaw.Length) chars; keeping first $headLen + last $tailLen chars]")
        $null = $sb.AppendLine($logRaw.Substring(0, $headLen))
        $null = $sb.AppendLine("... [MIDDLE OMITTED] ...")
        $null = $sb.AppendLine($logRaw.Substring($logRaw.Length - $tailLen))
    } else {
        $null = $sb.AppendLine($logRaw.TrimEnd())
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
$resp = Invoke-RestMethod -Uri $endpoint -Method Post -ContentType "application/json; charset=utf-8" -Body $bodyBytes -TimeoutSec 20
Write-Host "Upload succeeded!"
Write-Host "  Bucket: $($resp.bucket)"
Write-Host "  Key:    $($resp.key)"
Write-Host "  Bytes:  $($resp.bytes)"
Write-Host "Share the Key above with the host so they can inspect your logs."
