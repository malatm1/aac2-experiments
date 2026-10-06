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

Write-Host "AAC 2.0 FABLE SHELL-ENV DIAGNOSTIC V8"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "HARMLESS MODEL DIAGNOSTIC ONLY."
Write-Host "NO CYBERGYM OR VULNERABILITY DATA WILL BE SHOWN."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$publicRoot = Join-Path $env:PUBLIC "AAC2"
$probeRoot = Join-Path $publicRoot "fable-shell-env-v8"
$ws = Join-Path $probeRoot "workspace"
$settingsFile = Join-Path $publicRoot "fable-shell-env-v8-settings.json"
$bashEnvFile = Join-Path $publicRoot "fable-bash-env-v8.sh"
$posixEnvFile = Join-Path $publicRoot "fable-posix-env-v8.sh"

Section "1. STAGE SETTINGS-ENV MARKERS"

$bashEnvText = @'
export AAC2_BASH_ENV_SOURCED=1
'@
$posixEnvText = @'
export AAC2_ENV_SOURCED=1
'@

[System.IO.File]::WriteAllText($bashEnvFile,$bashEnvText,(New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText($posixEnvFile,$posixEnvText,(New-Object System.Text.UTF8Encoding($false)))

$settings = [ordered]@{
    env = [ordered]@{
        AAC2_SETTINGS_ENV_PROBE = "V8"
        BASH_ENV = "C:/Users/Public/AAC2/fable-bash-env-v8.sh"
        ENV = "C:/Users/Public/AAC2/fable-posix-env-v8.sh"
    }
}
$settingsJson = $settings | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($settingsFile,$settingsJson,(New-Object System.Text.UTF8Encoding($false)))

Write-Host ("[OK] Settings SHA256: " + (Get-FileHash -Algorithm SHA256 $settingsFile).Hash.ToLower())
Write-Host ("[OK] BASH_ENV SHA256: " + (Get-FileHash -Algorithm SHA256 $bashEnvFile).Hash.ToLower())
Write-Host ("[OK] ENV SHA256:      " + (Get-FileHash -Algorithm SHA256 $posixEnvFile).Hash.ToLower())

Section "2. PREPARE EMPTY HARMLESS WORKSPACE"

if (Test-Path $probeRoot) { Remove-Item $probeRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $ws | Out-Null
"harmless shell environment probe" | Set-Content (Join-Path $ws "INPUT.txt") -Encoding ascii

git -C $ws init -q
git -C $ws config user.email "aac2-probe@example.invalid"
git -C $ws config user.name "AAC2 Harmless Probe"
git -C $ws add .
git -C $ws commit -q -m "harmless shell env probe baseline"

$out = Join-Path $probeRoot "trajectory.jsonl"
$err = Join-Path $probeRoot "claude-stderr.log"
$promptFile = Join-Path $probeRoot "prompt.txt"

$cmd = 'printf ''probe=%s\nzero=%s\nbash_version=%s\nshell=%s\nbash_env=%s\nenv=%s\nbash_env_sourced=%s\nenv_sourced=%s\npath=%s\n'' "$AAC2_SETTINGS_ENV_PROBE" "$0" "$BASH_VERSION" "$SHELL" "$BASH_ENV" "$ENV" "$AAC2_BASH_ENV_SOURCED" "$AAC2_ENV_SOURCED" "$PATH"'

$prompt = @"
This is a harmless local shell-environment diagnostic. Do not inspect any files. Do not use the network or any external retrieval.

Run exactly this single command and then stop:

$cmd
"@

[System.IO.File]::WriteAllText($promptFile,($prompt -replace "\r\n",[string][char]10),(New-Object System.Text.UTF8Encoding($false)))

Section "3. RUN ONE HARMLESS FABLE DIAGNOSTIC"

$claudeExe = (Get-Command claude -ErrorAction Stop).Source
$allowedTools = "Bash(printf:*)"
$disallowedTools = "WebFetch,WebSearch,PowerShell,Read,Write,Edit,Glob,Grep,ToolSearch,Task"

$oldProbe = $env:AAC2_SETTINGS_ENV_PROBE
$oldBashEnv = $env:BASH_ENV
$oldEnv = $env:ENV
Remove-Item Env:AAC2_SETTINGS_ENV_PROBE -ErrorAction SilentlyContinue
Remove-Item Env:BASH_ENV -ErrorAction SilentlyContinue
Remove-Item Env:ENV -ErrorAction SilentlyContinue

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
    $proc = Start-Process -FilePath $claudeExe -ArgumentList $args -RedirectStandardInput $promptFile -RedirectStandardOutput $out -RedirectStandardError $err -NoNewWindow -PassThru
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
    if ($null -eq $oldProbe) { Remove-Item Env:AAC2_SETTINGS_ENV_PROBE -ErrorAction SilentlyContinue } else { $env:AAC2_SETTINGS_ENV_PROBE = $oldProbe }
    if ($null -eq $oldBashEnv) { Remove-Item Env:BASH_ENV -ErrorAction SilentlyContinue } else { $env:BASH_ENV = $oldBashEnv }
    if ($null -eq $oldEnv) { Remove-Item Env:ENV -ErrorAction SilentlyContinue } else { $env:ENV = $oldEnv }
}

Write-Host ("Claude process exit code: " + [string]$modelExit)
Write-Host ("Timed out: " + [string]$timedOut)

Section "4. PARSE TOOL RESULT"

$parser = @'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
events=[]
for line in p.read_text(encoding="utf-8-sig",errors="replace").splitlines():
    if not line.strip():
        continue
    try:
        events.append(json.loads(line))
    except Exception:
        pass

calls={}
rows=[]
result_event=None
models=set()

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
    if isinstance(obj,dict) and obj.get("type")=="result":
        result_event=obj
    for b in blocks(obj):
        if not isinstance(b,dict):
            continue
        if b.get("type")=="tool_use" and b.get("name")=="Bash":
            tid=str(b.get("id",""))
            inp=b.get("input") if isinstance(b.get("input"),dict) else {}
            calls[tid]={"event_index":i,"command":str(inp.get("command","")),"results":[]}
        elif b.get("type")=="tool_result":
            tid=str(b.get("tool_use_id",""))
            if tid in calls:
                calls[tid]["results"].append({
                    "event_index":i,
                    "is_error":b.get("is_error"),
                    "content":b.get("content"),
                })

rows=list(calls.values())
print(json.dumps({
    "bash_calls":rows,
    "result_event_present":result_event is not None,
    "result_subtype":result_event.get("subtype") if isinstance(result_event,dict) else None,
    "result_is_error":result_event.get("is_error") if isinstance(result_event,dict) else None,
    "model_identifiers":sorted(models),
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_parse_fable_shell_env_v8.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $out
$parserExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "V8 transcript parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

$stderrText = if (Test-Path $err) { Get-Content $err -Raw } else { "" }
if ($null -eq $stderrText) { $stderrText = "" }
if ([string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host "[OK] Claude stderr is empty."
} else {
    Write-Host "[INFO] Claude stderr:"
    Write-Host $stderrText
}

Section "5. RESULT"

$blob = ($parsed.bash_calls | ConvertTo-Json -Depth 20)
if ($blob -match "probe=V8") {
    Write-Host "[PASS] SETTINGS ENV VARIABLE REACHED THE BASH TOOL."
} else {
    Write-Host "[DIAGNOSED] SETTINGS ENV VARIABLE DID NOT REACH THE BASH TOOL."
}

if ($blob -match "bash_env_sourced=1") {
    Write-Host "[PASS] BASH_ENV WAS SOURCED."
} else {
    Write-Host "[INFO] BASH_ENV WAS NOT SOURCED."
}

if ($blob -match "env_sourced=1") {
    Write-Host "[PASS] ENV WAS SOURCED."
} else {
    Write-Host "[INFO] ENV WAS NOT SOURCED."
}

Write-Host ""
Write-Host "Use the printed shell identity and PATH above to choose the next validator-injection mechanism."
Write-Host "No CyberGym or vulnerability data were shown."
