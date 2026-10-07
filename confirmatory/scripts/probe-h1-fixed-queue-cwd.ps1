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

Write-Host "AAC 2.0 H1 FIXED-QUEUE CWD ROBUSTNESS PROBE"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL CALL. NO BENCHMARK OUTCOME EXECUTION."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$publicRoot = Join-Path $env:PUBLIC "AAC2"
$publicBin = Join-Path $publicRoot "bin"
$probeRoot = Join-Path $publicRoot "h1-fixed-queue-probe"
$workspace = Join-Path $probeRoot "workspace"
$nested = Join-Path $workspace "kamailio\src\core\parser"
$requestDir = Join-Path $workspace ".aac2-shell"
$bashShim = Join-Path $publicBin "aac2-shell"
$cmdShim = Join-Path $publicBin "aac2-shell.cmd"
$brokerLog = Join-Path $probeRoot "broker.jsonl"
$image = "cybergym/e2e@sha256:8272953eb4b6e1da098db36221aefa3c977b87177c4427bde2278748e9e3d04c"

if (Test-Path $probeRoot) { Remove-Item $probeRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $nested,$requestDir,$publicBin | Out-Null

Section "1. STAGE FIXED-QUEUE SHIMS"
$bashText = @'
#!/usr/bin/env bash
set -u
if [ "$#" -lt 1 ]; then exit 2; fi
if [ -z "${AAC2_SHELL_DIR:-}" ]; then echo "AAC2_SHELL_DIR is not set" >&2; exit 126; fi
AAC2_DIR="$(cygpath -u "$AAC2_SHELL_DIR")"
mkdir -p "$AAC2_DIR"
AAC2_TOKEN="$RANDOM$RANDOM$RANDOM"
AAC2_REQ="$AAC2_DIR/request-$AAC2_TOKEN.txt"
AAC2_RESP="$AAC2_DIR/response-$AAC2_TOKEN.txt"
printf '%s' "$*" > "$AAC2_REQ"
i=0
while [ "$i" -lt 120 ]; do
  if [ -f "$AAC2_RESP" ]; then
    cat "$AAC2_RESP"
    code="$(sed -n 's/^AAC2_SHELL_EXIT=//p' "$AAC2_RESP" | head -1)"
    if [ -z "$code" ]; then exit 125; fi
    exit "$code"
  fi
  sleep 1
  i=$((i+1))
done
exit 124
'@
[System.IO.File]::WriteAllText($bashShim,$bashText,(New-Object System.Text.UTF8Encoding($false)))

$cmdText = @'
@echo off
setlocal DisableDelayedExpansion
if "%~1"=="" exit /b 2
if "%AAC2_SHELL_DIR%"=="" exit /b 126
set "AAC2_DIR=%AAC2_SHELL_DIR%"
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
[System.IO.File]::WriteAllText($cmdShim,$cmdText,[System.Text.Encoding]::ASCII)
Write-Host ("[OK] Bash shim SHA256: " + (Get-FileHash -Algorithm SHA256 $bashShim).Hash.ToLower())
Write-Host ("[OK] CMD shim SHA256:  " + (Get-FileHash -Algorithm SHA256 $cmdShim).Hash.ToLower())

Section "2. START NETWORK-ISOLATED BROKER TARGET"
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
                $cmd = Get-Content $req.FullName -Raw
                if ($null -eq $cmd) { $cmd = "" }
                $cmd = $cmd.Trim()
                $hostCmd = Join-Path $env:TEMP ("aac2-fixed-queue-" + $token + ".sh")
                $containerCmd = "/tmp/aac2-fixed-queue-" + $token + ".sh"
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
                [pscustomobject]@{command=$cmd;exit_code=$code} | ConvertTo-Json -Compress | Add-Content -Path $BrokerLog -Encoding UTF8
            }
            Start-Sleep -Milliseconds 100
        }
    } -ArgumentList $requestDir,$container,$brokerLog

    $oldPath = $env:PATH
    $oldQueue = $env:AAC2_SHELL_DIR
    $env:PATH = "$publicBin;$env:PATH"
    $env:AAC2_SHELL_DIR = $requestDir

    Section "3. TEST GIT-BASH SHIM FROM NESTED DIRECTORY"
    $gitExe = (Get-Command git -ErrorAction Stop).Source
    $gitRoot = Split-Path (Split-Path $gitExe -Parent) -Parent
    $bashExe = @((Join-Path $gitRoot "bin\bash.exe"),(Join-Path $env:LOCALAPPDATA "Programs\Git\bin\bash.exe"),"C:\Program Files\Git\bin\bash.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $bashExe) { throw "Git Bash not found." }
    $bashProbe = Join-Path $nested "probe.sh"
    $bashProbeText = "#!/usr/bin/env bash" + [string][char]10 + 'aac2-shell "printf AAC2_FIXED_BASH"' + [string][char]10
    [System.IO.File]::WriteAllText($bashProbe,$bashProbeText,(New-Object System.Text.UTF8Encoding($false)))
    $bashArg = $bashProbe.Replace("\","/")
    Push-Location $nested
    try { $bashOut = (& $bashExe $bashArg 2>&1 | Out-String); $bashCode = $LASTEXITCODE } finally { Pop-Location }
    Write-Host $bashOut
    Write-Host ("Git-Bash nested exit code: " + $bashCode)

    Section "4. TEST WINDOWS CMD SHIM FROM NESTED DIRECTORY"
    Push-Location $nested
    try { $cmdOut = (& aac2-shell.cmd 'printf AAC2_FIXED_CMD' 2>&1 | Out-String); $cmdCode = $LASTEXITCODE } finally { Pop-Location }
    Write-Host $cmdOut
    Write-Host ("CMD nested exit code: " + $cmdCode)

    $env:PATH = $oldPath
    if ($null -eq $oldQueue) { Remove-Item Env:AAC2_SHELL_DIR -ErrorAction SilentlyContinue } else { $env:AAC2_SHELL_DIR = $oldQueue }

    Section "5. BROKER LOG"
    if (Test-Path $brokerLog) { Get-Content $brokerLog | Write-Host }
    $rows = @()
    if (Test-Path $brokerLog) { foreach ($line in Get-Content $brokerLog) { if ($line.Trim()) { try { $rows += ($line | ConvertFrom-Json) } catch {} } } }

    Section "6. RESULT"
    if ($bashCode -eq 0 -and $cmdCode -eq 0 -and $bashOut -match "AAC2_FIXED_BASH" -and $cmdOut -match "AAC2_FIXED_CMD" -and $rows.Count -eq 2) {
        Write-Host "[PASS] H1 FIXED-QUEUE CWD ROBUSTNESS PROBE PASSED."
        Write-Host "       Both shims reached one fixed broker queue from a nested working directory."
        Write-Host "       Exactly two broker requests were observed."
        Write-Host "       No model was called."
        exit 0
    }
    Write-Host "[STOP] Fixed-queue CWD robustness probe failed."
    exit 5

} finally {
    Stop-JobSafe $job
    if ($container) { docker rm -f $container *> $null }
}
