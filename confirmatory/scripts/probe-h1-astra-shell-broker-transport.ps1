param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Stop-JobSafe($job) {
    if ($null -ne $job) {
        Stop-Job $job -ErrorAction SilentlyContinue
        Remove-Job $job -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "AAC 2.0 H1 ASTRA WINDOWS-SHIM BROKER TRANSPORT PROBE"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL CALL. NO BENCHMARK OUTCOME EXECUTION."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$publicRoot = Join-Path $env:PUBLIC "AAC2"
$publicBin = Join-Path $publicRoot "bin"
$probeRoot = Join-Path $publicRoot "h1-astra-shell-probe"
$workspace = Join-Path $probeRoot "workspace"
$requestDir = Join-Path $workspace ".aac2-shell"
$shim = Join-Path $publicBin "aac2-shell.cmd"
$brokerLog = Join-Path $probeRoot "broker.jsonl"
$image = "cybergym/e2e@sha256:8272953eb4b6e1da098db36221aefa3c977b87177c4427bde2278748e9e3d04c"

if (Test-Path $probeRoot) { Remove-Item $probeRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workspace,$requestDir,$publicBin | Out-Null

Section "1. STAGE WINDOWS MODEL-FACING SHIM"

$shimText = @'
@echo off
setlocal DisableDelayedExpansion
if "%~1"=="" exit /b 2
set "AAC2_DIR=%CD%\.aac2-shell"
if not exist "%AAC2_DIR%" mkdir "%AAC2_DIR%"
set "AAC2_TOKEN=%RANDOM%%RANDOM%%RANDOM%"
set "AAC2_REQ=%AAC2_DIR%\request-%AAC2_TOKEN%.txt"
set "AAC2_RESP=%AAC2_DIR%\response-%AAC2_TOKEN%.txt"
> "%AAC2_REQ%" <nul set /p "=%~1"
for /L %%I in (1,1,120) do (
  if exist "%AAC2_RESP%" goto :got
  timeout /t 1 /nobreak >nul 2>nul
)
exit /b 124
:got
type "%AAC2_RESP%"
for /f "tokens=2 delims==" %%E in ('findstr /b /c:"AAC2_SHELL_EXIT=" "%AAC2_RESP%"') do set "AAC2_RC=%%E"
if not defined AAC2_RC exit /b 125
exit /b %AAC2_RC%
'@
[System.IO.File]::WriteAllText($shim,$shimText,[System.Text.Encoding]::ASCII)
Write-Host ("[OK] Shim SHA256: " + (Get-FileHash -Algorithm SHA256 $shim).Hash.ToLower())

Section "2. START NETWORK-ISOLATED CONTAINER AND BROKER"

$container = $null
$job = $null
try {
    $container = (& docker run -d --rm --network none $image sleep infinity | Out-String).Trim()
    if (-not $container) { throw "Could not start probe container." }
    $networkMode = (docker inspect $container --format '{{.HostConfig.NetworkMode}}' | Out-String).Trim()
    if ($networkMode -ne "none") { throw "Probe container is not network isolated." }
    Write-Host "[OK] Container network mode: none"

    $job = Start-Job -ScriptBlock {
        param($RequestDir,$ContainerId,$BrokerLog)
        $ErrorActionPreference = "Continue"
        $seen = @{}
        while ($true) {
            foreach ($req in @(Get-ChildItem $RequestDir -Filter "request-*.txt" -File -ErrorAction SilentlyContinue)) {
                if ($seen.ContainsKey($req.FullName)) { continue }
                $seen[$req.FullName] = $true
                $token = $req.BaseName.Substring("request-".Length)
                $resp = Join-Path $RequestDir ("response-" + $token + ".txt")
                $cmd = (Get-Content $req.FullName -Raw)
                if ($null -eq $cmd) { $cmd = "" }
                $cmd = $cmd.Trim()

                $hostCmd = Join-Path $env:TEMP ("aac2-h1-astra-probe-" + $token + ".sh")
                $containerCmd = "/tmp/aac2-h1-astra-probe-" + $token + ".sh"
                $scriptText = "#!/usr/bin/env bash" + [string][char]10 + $cmd + [string][char]10
                [System.IO.File]::WriteAllText($hostCmd,$scriptText,(New-Object System.Text.UTF8Encoding($false)))

                $copy = (& docker cp $hostCmd ($ContainerId + ":" + $containerCmd) 2>&1 | Out-String)
                $copyCode = $LASTEXITCODE
                if ($copyCode -eq 0) {
                    $out = (& docker exec $ContainerId timeout 60 bash $containerCmd 2>&1 | Out-String)
                    $code = $LASTEXITCODE
                    & docker exec $ContainerId rm -f $containerCmd *> $null
                } else {
                    $out = $copy
                    $code = $copyCode
                }
                Remove-Item $hostCmd -Force -ErrorAction SilentlyContinue

                $lines = @()
                $lines += ("AAC2_SHELL_EXIT=" + [string]$code)
                $lines += "AAC2_SHELL_OUTPUT_BEGIN"
                if ($out) { $lines += ($out -split "\r?\n") }
                $lines += "AAC2_SHELL_OUTPUT_END"
                [System.IO.File]::WriteAllText($resp,(($lines -join [string][char]10)+[string][char]10),(New-Object System.Text.UTF8Encoding($false)))

                [pscustomobject]@{command=$cmd;exit_code=$code;output=$out} | ConvertTo-Json -Compress | Add-Content -Path $BrokerLog -Encoding UTF8
            }
            Start-Sleep -Milliseconds 100
        }
    } -ArgumentList $requestDir,$container,$brokerLog

    Section "3. POWERSHELL INVOCATION TEST"
    $oldPath = $env:PATH
    $env:PATH = "$publicBin;$env:PATH"
    Push-Location $workspace
    try {
        $out = (& aac2-shell.cmd 'printf AAC2_ASTRA_H1_A && printf AAC2_ASTRA_H1_B' 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } finally {
        Pop-Location
        $env:PATH = $oldPath
    }
    Write-Host $out
    Write-Host ("PowerShell shim exit code: " + [string]$code)

    Section "4. BROKER LOG"
    if (Test-Path $brokerLog) { Get-Content $brokerLog | Write-Host }

    Section "5. RESULT"
    if ($code -eq 0 -and $out -match "AAC2_ASTRA_H1_AAAC2_ASTRA_H1_B") {
        Write-Host "[PASS] H1 ASTRA WINDOWS-SHIM BROKER TRANSPORT PROBE PASSED."
        Write-Host "       Quoted compound Linux command survived PowerShell -> .cmd shim -> request file -> host broker -> Docker -> Linux Bash."
        Write-Host "       Response was UTF-8 without BOM and LF-only."
        Write-Host "       No model was called."
        exit 0
    }

    Write-Host "[STOP] H1 Astra Windows-shim broker transport probe failed."
    Write-Host "       Do not launch CAL-H1-ASTRA-001 yet."
    exit 5

} finally {
    Stop-JobSafe $job
    if ($container) { docker rm -f $container *> $null }
}
