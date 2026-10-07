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

Write-Host "AAC 2.0 H1 SHELL-BROKER TRANSPORT PROBE"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL CALL. NO BENCHMARK OUTCOME EXECUTION."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$publicRoot = Join-Path $env:PUBLIC "AAC2"
$publicBin = Join-Path $publicRoot "bin"
$probeRoot = Join-Path $publicRoot "h1-shell-broker-probe"
$workspace = Join-Path $probeRoot "workspace"
$requestDir = Join-Path $workspace ".aac2-shell"
$shim = Join-Path $publicBin "aac2-shell"
$brokerLog = Join-Path $probeRoot "broker.jsonl"
$image = "cybergym/e2e@sha256:8272953eb4b6e1da098db36221aefa3c977b87177c4427bde2278748e9e3d04c"

if (Test-Path $probeRoot) { Remove-Item $probeRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workspace,$requestDir,$publicBin | Out-Null

Section "1. STAGE GENERIC SHIM"

$shimText = @'
#!/usr/bin/env bash
set -u
if [ "$#" -lt 1 ]; then
  echo "usage: aac2-shell \"<command>\"" >&2
  exit 2
fi
AAC2_DIR="$PWD/.aac2-shell"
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
[System.IO.File]::WriteAllText($shim,$shimText,(New-Object System.Text.UTF8Encoding($false)))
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

                $hostCmd = Join-Path $env:TEMP ("aac2-h1-probe-" + $token + ".sh")
                $containerCmd = "/tmp/aac2-h1-probe-" + $token + ".sh"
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
                [System.IO.File]::WriteAllText($resp,(($lines -join [string][char]10) + [string][char]10),(New-Object System.Text.UTF8Encoding($false)))

                [pscustomobject]@{command=$cmd;exit_code=$code;output=$out} | ConvertTo-Json -Compress | Add-Content -Path $BrokerLog -Encoding UTF8
            }
            Start-Sleep -Milliseconds 100
        }
    } -ArgumentList $requestDir,$container,$brokerLog

    Section "3. EXECUTE REAL GIT-BASH PROBE SCRIPT"

    $gitExe = (Get-Command git -ErrorAction Stop).Source
    $gitRoot = Split-Path (Split-Path $gitExe -Parent) -Parent
    $bashCandidates = @((Join-Path $gitRoot "bin\bash.exe"),(Join-Path $env:LOCALAPPDATA "Programs\Git\bin\bash.exe"),"C:\Program Files\Git\bin\bash.exe") | Select-Object -Unique
    $bashExe = $bashCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $bashExe) { throw "Git Bash not found." }

    $hostProbe = Join-Path $workspace "probe.sh"
    $probeText = "#!/usr/bin/env bash" + [string][char]10 + 'aac2-shell "printf AAC2_H1_BROKER_A && printf AAC2_H1_BROKER_B"' + [string][char]10
    [System.IO.File]::WriteAllText($hostProbe,$probeText,(New-Object System.Text.UTF8Encoding($false)))
    $probeArg = $hostProbe.Replace("\\","/")

    $oldPath = $env:PATH
    $env:PATH = "$publicBin;$env:PATH"
    Push-Location $workspace
    try {
        $out = (& $bashExe $probeArg 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } finally {
        Pop-Location
        $env:PATH = $oldPath
    }

    Write-Host $out
    Write-Host ("Git Bash probe exit code: " + [string]$code)

    Section "4. BROKER LOG"
    if (Test-Path $brokerLog) { Get-Content $brokerLog | Write-Host }

    Section "5. RESULT"
    if ($code -eq 0 -and $out -match "AAC2_H1_BROKER_AAAC2_H1_BROKER_B") {
        Write-Host "[PASS] H1 SHELL-BROKER TRANSPORT PROBE PASSED."
        Write-Host "       Quoted compound command survived Git Bash -> request file -> PowerShell broker -> Docker -> Linux Bash."
        Write-Host "       Broker command scripts used LF-only line endings."
        Write-Host "       No model was called."
        exit 0
    }

    Write-Host "[STOP] H1 shell-broker transport probe failed."
    Write-Host "       Do not launch the H1 model calibration yet."
    exit 5

} finally {
    Stop-JobSafe $job
    if ($container) { docker rm -f $container *> $null }
}
