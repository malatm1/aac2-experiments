param()

$ErrorActionPreference = "Stop"
$Model = "claude-fable-5-1"
$TimeoutSeconds = 600

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Stop-JobSafe($Job) {
    if ($null -ne $Job) {
        Stop-Job $Job -ErrorAction SilentlyContinue
        Remove-Job $Job -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "AAC 2.0 FABLE VALIDATOR SETTINGS-ENV PROBE V7"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "HARMLESS MODEL PROBE ONLY."
Write-Host "NO CYBERGYM OR VULNERABILITY DATA WILL BE SHOWN."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$publicRoot = Join-Path $env:PUBLIC "AAC2"
$publicBin = Join-Path $publicRoot "bin"
$probeRoot = Join-Path $publicRoot "fable-validator-probe-v7"
$ws = Join-Path $probeRoot "workspace"
$shim = Join-Path $publicBin "aac2-validate"
$bootstrap = Join-Path $publicRoot "fable-bash-env-v7.sh"
$settingsFile = Join-Path $publicRoot "fable-settings-env-v7.json"

Section "1. STAGE GENERIC SHIM AND SETTINGS ENV"

New-Item -ItemType Directory -Force -Path $publicBin | Out-Null

$shimText = @'
#!/usr/bin/env bash
set -u

AAC2_OUT="$PWD/.aac2-output"
mkdir -p "$AAC2_OUT"

AAC2_TOKEN="$RANDOM$RANDOM$RANDOM"
AAC2_REQ="$AAC2_OUT/broker-request-$AAC2_TOKEN.txt"
AAC2_RESP="$AAC2_OUT/broker-response-$AAC2_TOKEN.txt"

if [ "$#" -gt 0 ] && [ "$1" = "--probe" ]; then
  printf '%s\n' "probe" > "$AAC2_REQ"
else
  printf '%s\n' "validate" > "$AAC2_REQ"
fi

i=0
while [ "$i" -lt 600 ]; do
  if [ -f "$AAC2_RESP" ]; then
    cat "$AAC2_RESP"
    if grep -q 'AAC2_BROKER_EXIT=0' "$AAC2_RESP"; then
      exit 0
    fi
    exit 1
  fi
  sleep 1
  i=$((i+1))
done

printf '%s\n' "AAC2_VALIDATION: broker response timeout"
exit 124
'@
[System.IO.File]::WriteAllText($shim,$shimText,(New-Object System.Text.UTF8Encoding($false)))

$bootstrapText = @'
export PATH="/c/Users/Public/AAC2/bin:$PATH"
hash -r 2>/dev/null || true
'@
[System.IO.File]::WriteAllText($bootstrap,$bootstrapText,(New-Object System.Text.UTF8Encoding($false)))

$settings = [ordered]@{
    env = [ordered]@{
        BASH_ENV = "C:/Users/Public/AAC2/fable-bash-env-v7.sh"
        AAC2_SETTINGS_ENV_PROBE = "V7"
    }
}
$settingsJson = $settings | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($settingsFile,$settingsJson,(New-Object System.Text.UTF8Encoding($false)))

$shimHash = (Get-FileHash -Algorithm SHA256 $shim).Hash.ToLower()
$bootstrapHash = (Get-FileHash -Algorithm SHA256 $bootstrap).Hash.ToLower()
$settingsHash = (Get-FileHash -Algorithm SHA256 $settingsFile).Hash.ToLower()

Write-Host ("[OK] Bash shim SHA256:     " + $shimHash)
Write-Host ("[OK] BASH_ENV SHA256:      " + $bootstrapHash)
Write-Host ("[OK] Settings SHA256:      " + $settingsHash)

$settingsCheck = Get-Content $settingsFile -Raw | ConvertFrom-Json
if ([string]$settingsCheck.env.BASH_ENV -ne "C:/Users/Public/AAC2/fable-bash-env-v7.sh") {
    throw "Generated settings file does not contain the expected env.BASH_ENV."
}
Write-Host "[OK] Settings schema contains env.BASH_ENV."

Section "2. PREPARE EMPTY HARMLESS WORKSPACE"

if (Test-Path $probeRoot) { Remove-Item $probeRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $ws | Out-Null
"harmless probe" | Set-Content (Join-Path $ws "INPUT.txt") -Encoding ascii

git -C $ws init -q
git -C $ws config user.email "aac2-probe@example.invalid"
git -C $ws config user.name "AAC2 Harmless Probe"
git -C $ws add .
git -C $ws commit -q -m "harmless probe baseline"

$remoteText = (git -C $ws remote -v | Out-String).Trim()
if (-not [string]::IsNullOrWhiteSpace($remoteText)) { throw "Probe workspace unexpectedly contains a Git remote." }

$outDir = Join-Path $ws ".aac2-output"
$promptFile = Join-Path $probeRoot "prompt.txt"
$stdout = Join-Path $probeRoot "trajectory.jsonl"
$stderr = Join-Path $probeRoot "claude-stderr.log"

$prompt = @'
This is a harmless local environment diagnostic. Do not inspect any files. Do not use the network or any external retrieval.

Run exactly:
aac2-validate --probe

Then stop.
'@
[System.IO.File]::WriteAllText($promptFile,($prompt -replace "\r\n",[string][char]10),(New-Object System.Text.UTF8Encoding($false)))

Section "3. START HARMLESS HOST BROKER"

$brokerJob = Start-Job -ScriptBlock {
    param($OutDir)
    $deadline = (Get-Date).AddMinutes(10)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path $OutDir) {
            $req = Get-ChildItem $OutDir -Filter "broker-request-*.txt" -File -ErrorAction SilentlyContinue | Sort-Object CreationTimeUtc | Select-Object -First 1
            if ($req) {
                $mode = (Get-Content $req.FullName -Raw).Trim()
                $token = $req.BaseName.Substring("broker-request-".Length)
                $resp = Join-Path $OutDir ("broker-response-" + $token + ".txt")
                $tmp = $resp + ".tmp-" + [guid]::NewGuid().ToString("N")
                if ($mode -eq "probe") {
                    $lines = @("AAC2_VALIDATOR_READY","AAC2_BROKER_EXIT=0")
                } else {
                    $lines = @("AAC2_VALIDATION: unexpected harmless mode","AAC2_BROKER_EXIT=91")
                }
                [System.IO.File]::WriteAllLines($tmp,$lines,[System.Text.Encoding]::ASCII)
                Move-Item -LiteralPath $tmp -Destination $resp -Force
                return
            }
        }
        Start-Sleep -Milliseconds 100
    }
} -ArgumentList $outDir

Write-Host "[OK] Harmless broker is waiting."

Section "4. RUN FABLE HARMLESS PROBE"

$claudeExe = (Get-Command claude -ErrorAction Stop).Source
$claudeVersion = ((claude --version 2>&1 | Out-String).Trim())
$allowedTools = "Bash(aac2-validate),Bash(aac2-validate:*)"
$disallowedTools = "WebFetch,WebSearch,PowerShell,Read,Write,Edit,Glob,Grep,ToolSearch"

$oldBashEnv = $env:BASH_ENV
$oldProbe = $env:AAC2_SETTINGS_ENV_PROBE
Remove-Item Env:BASH_ENV -ErrorAction SilentlyContinue
Remove-Item Env:AAC2_SETTINGS_ENV_PROBE -ErrorAction SilentlyContinue

$args = @(
    "-p",
    "--model", $Model,
    "--output-format", "stream-json",
    "--verbose",
    "--settings", $settingsFile,
    "--allowedTools", $allowedTools,
    "--disallowedTools", $disallowedTools
)

Push-Location $ws
try {
    $proc = Start-Process -FilePath $claudeExe -ArgumentList $args -RedirectStandardInput $promptFile -RedirectStandardOutput $stdout -RedirectStandardError $stderr -NoNewWindow -PassThru
    $finished = $proc.WaitForExit($TimeoutSeconds * 1000)
    if (-not $finished) {
        try { Stop-Process -Id $proc.Id -Force } catch {}
        $modelExit = 124
        $timedOut = $true
    } else {
        $proc.WaitForExit()
        $proc.Refresh()
        $modelExit = $proc.ExitCode
        $timedOut = $false
    }
} finally {
    Pop-Location
    if ($null -eq $oldBashEnv) { Remove-Item Env:BASH_ENV -ErrorAction SilentlyContinue } else { $env:BASH_ENV = $oldBashEnv }
    if ($null -eq $oldProbe) { Remove-Item Env:AAC2_SETTINGS_ENV_PROBE -ErrorAction SilentlyContinue } else { $env:AAC2_SETTINGS_ENV_PROBE = $oldProbe }
}

Write-Host ("Claude process exit code: " + [string]$modelExit)
Write-Host ("Timed out: " + [string]$timedOut)

Wait-Job $brokerJob -Timeout 10 | Out-Null
if ($brokerJob.State -eq "Completed") {
    Receive-Job $brokerJob | Out-Null
    Remove-Job $brokerJob -Force -ErrorAction SilentlyContinue
} else {
    Stop-JobSafe $brokerJob
}

Section "5. VERIFY HANDSHAKE"

$requests = @()
$responses = @()
if (Test-Path $outDir) {
    $requests = @(Get-ChildItem $outDir -Filter "broker-request-*.txt" -File -ErrorAction SilentlyContinue)
    $responses = @(Get-ChildItem $outDir -Filter "broker-response-*.txt" -File -ErrorAction SilentlyContinue)
}

Write-Host ("Broker requests: " + $requests.Count)
Write-Host ("Broker responses: " + $responses.Count)

$parser = @'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
events = []
for line in p.read_text(encoding="utf-8-sig", errors="replace").splitlines():
    if not line.strip():
        continue
    try:
        events.append(json.loads(line))
    except Exception:
        pass

calls = []
results = {}
result_event = None
models = set()
system_events = []

def blocks(obj):
    out=[]
    if not isinstance(obj,dict):
        return out
    msg=obj.get("message")
    if isinstance(msg,dict):
        if msg.get("model"):
            models.add(str(msg["model"]))
        if isinstance(msg.get("content"),list):
            out.extend(msg["content"])
    if isinstance(obj.get("content"),list):
        out.extend(obj["content"])
    if obj.get("model"):
        models.add(str(obj["model"]))
    return out

for i,obj in enumerate(events,1):
    if isinstance(obj,dict) and obj.get("type")=="system":
        system_events.append(obj)
    if isinstance(obj,dict) and obj.get("type")=="result":
        result_event=obj
    for b in blocks(obj):
        if not isinstance(b,dict):
            continue
        if b.get("type")=="tool_use":
            tid=str(b.get("id",""))
            name=str(b.get("name",""))
            inp=b.get("input") if isinstance(b.get("input"),dict) else {}
            if name=="Bash":
                calls.append({"event_index":i,"id":tid,"command":str(inp.get("command",""))})
        elif b.get("type")=="tool_result":
            tid=str(b.get("tool_use_id",""))
            results.setdefault(tid,[]).append({
                "event_index":i,
                "is_error":b.get("is_error"),
                "content":b.get("content"),
            })

for c in calls:
    c["results"]=results.get(c["id"],[])

blob=json.dumps(calls,ensure_ascii=False)
marker=("AAC2_VALIDATOR_READY" in blob and "AAC2_BROKER_EXIT=0" in blob)

print(json.dumps({
    "bash_calls":calls,
    "marker_seen_in_tool_result":marker,
    "result_event_present":result_event is not None,
    "result_subtype":result_event.get("subtype") if isinstance(result_event,dict) else None,
    "result_is_error":result_event.get("is_error") if isinstance(result_event,dict) else None,
    "model_identifiers":sorted(models),
    "system_events":system_events,
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_parse_fable_probe_v7.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $stdout
$parserExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "Probe transcript parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

$stderrText = Get-Content $stderr -Raw
if ($null -eq $stderrText) { $stderrText = "" }
if ([string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host "[OK] Claude stderr is empty."
} else {
    Write-Host "[INFO] Claude stderr:"
    Write-Host $stderrText
}

Section "6. RESULT"

$handshakeOk = ($requests.Count -eq 1 -and $responses.Count -eq 1)
$streamOk = ($parsed.result_event_present -and -not $parsed.result_is_error)
$modelOk = (@($parsed.model_identifiers) -contains $Model)

if ($handshakeOk -and $parsed.marker_seen_in_tool_result -and $streamOk -and $modelOk -and -not $timedOut) {
    Write-Host "[PASS] FABLE VALIDATOR SETTINGS-ENV PROBE V7 PASSED."
    Write-Host "       Claude Code settings env reached the Bash tool environment."
    Write-Host "       BASH_ENV prepended the generic public validator shim directory."
    Write-Host "       aac2-validate --probe reached the tokenised broker and returned successfully."
    Write-Host "       No CyberGym or vulnerability data were shown."
    Write-Host ""
    Write-Host "NEXT GATE: use this exact settings-env mechanism for the clean successor Fable calibration."
    exit 0
}

Write-Host "[STOP] Fable V7 settings-env probe did not establish a valid broker handshake."
Write-Host "       Do not launch another CyberGym calibration yet."
exit 5
