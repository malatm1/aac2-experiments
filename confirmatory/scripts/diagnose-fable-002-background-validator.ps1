param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-FABLE-002 BACKGROUND VALIDATOR DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\model-calibration\fable-5-1-brokered"
$ws = Join-Path $env:PUBLIC "AAC2\fable-calibration-v2\workspace"
$traj = Join-Path $runDir "trajectory.jsonl"

if (-not (Test-Path $traj)) { throw "Missing CAL-FABLE-002 trajectory." }
if (-not (Test-Path $ws)) { throw "Missing CAL-FABLE-002 isolated workspace." }

Section "1. EXTRACT BACKGROUND TASK REFERENCES AND SHELL COMMANDS"

$parser = @'
import json
import re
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

tool_calls = {}
tool_results = {}
shell_calls = []
background_paths = []

def blocks_from(obj):
    blocks = []
    if not isinstance(obj, dict):
        return blocks
    msg = obj.get("message")
    if isinstance(msg, dict) and isinstance(msg.get("content"), list):
        blocks.extend(msg["content"])
    if isinstance(obj.get("content"), list):
        blocks.extend(obj["content"])
    return blocks

for ev_index, obj in enumerate(events, 1):
    for b in blocks_from(obj):
        if not isinstance(b, dict):
            continue

        if b.get("type") == "tool_use":
            tid = str(b.get("id",""))
            name = str(b.get("name",""))
            inp = b.get("input") if isinstance(b.get("input"),dict) else {}
            tool_calls[tid] = {"event_index":ev_index,"tool":name,"input":inp}
            if name in ("Bash","PowerShell") and inp.get("command") is not None:
                shell_calls.append({
                    "event_index":ev_index,
                    "tool_use_id":tid,
                    "tool":name,
                    "command":str(inp.get("command")),
                })

        if b.get("type") == "tool_result":
            tid = str(b.get("tool_use_id",""))
            content = b.get("content")
            rec = {
                "event_index": ev_index,
                "is_error": b.get("is_error"),
                "content": content,
            }
            tool_results.setdefault(tid,[]).append(rec)

            blob = json.dumps(content, ensure_ascii=False) if not isinstance(content,str) else content
            for m in re.finditer(r'([A-Za-z]:\\[^\r\n"]+?\.output)', blob):
                background_paths.append(m.group(1))

for rec in shell_calls:
    rec["results"] = tool_results.get(rec["tool_use_id"],[])

background_paths = list(dict.fromkeys(background_paths))

print(json.dumps({
    "shell_call_count": len(shell_calls),
    "shell_calls": shell_calls,
    "background_output_paths": background_paths,
}, indent=2, ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_fable002_background_refs.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $traj
$parserExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "Background-reference parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

Section "2. READ SAVED BACKGROUND TASK OUTPUT"

$backgroundPaths = @($parsed.background_output_paths)
if ($backgroundPaths.Count -eq 0) {
    Write-Host "[INFO] No background .output path was recovered from the transcript."
} else {
    foreach ($p in $backgroundPaths) {
        Write-Host ("Background output path: " + $p)
        if (Test-Path $p) {
            $item = Get-Item $p
            Write-Host ("[PRESENT] " + $item.Length + " bytes")
            $txt = Get-Content $p -Raw
            if ($null -eq $txt) { $txt = "" }
            Write-Host "----- BEGIN BACKGROUND OUTPUT -----"
            Write-Host $txt
            Write-Host "----- END BACKGROUND OUTPUT -----"
        } else {
            Write-Host "[ABSENT]"
        }
    }
}

Section "3. SEARCH FOR BROKER FILES UNDER PUBLIC AAC2 TREE"

$publicAac2 = Join-Path $env:PUBLIC "AAC2"
$brokerFiles = @()
if (Test-Path $publicAac2) {
    $brokerFiles = @(Get-ChildItem $publicAac2 -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like "broker-request-*.txt" -or $_.Name -like "broker-response-*.txt" })
}

if ($brokerFiles.Count -eq 0) {
    Write-Host "[INFO] No broker request/response files found anywhere under C:\Users\Public\AAC2."
} else {
    foreach ($f in $brokerFiles) {
        Write-Host ($f.FullName + "  " + $f.Length + " bytes")
    }
}

Section "4. SEARCH FOR AAC2-OUTPUT DIRECTORIES"

$outDirs = @()
if (Test-Path $publicAac2) {
    $outDirs = @(Get-ChildItem $publicAac2 -Recurse -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq ".aac2-output" })
}
if ($outDirs.Count -eq 0) {
    Write-Host "[INFO] No .aac2-output directory exists anywhere under C:\Users\Public\AAC2."
} else {
    foreach ($d in $outDirs) { Write-Host $d.FullName }
}

Section "5. CHECK PUBLIC SHIM"

$bashShim = Join-Path $publicAac2 "bin\aac2-validate"
$cmdShim = Join-Path $publicAac2 "bin\aac2-validate.cmd"

foreach ($p in @($bashShim,$cmdShim)) {
    if (Test-Path $p) {
        $hash = (Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
        $item = Get-Item $p
        Write-Host ("[PRESENT] " + $p + "  " + $item.Length + " bytes  SHA256=" + $hash)
    } else {
        Write-Host ("[ABSENT] " + $p)
    }
}

Section "6. RESULT"

$bgText = ""
foreach ($p in $backgroundPaths) {
    if (Test-Path $p) {
        $t = Get-Content $p -Raw
        if ($null -ne $t) { $bgText += [Environment]::NewLine + $t }
    }
}

if ($bgText -match "AAC2_VALIDATOR_READY|AAC2_BROKER_EXIT|AAC2_VALIDATION_RESULT") {
    Write-Host "[INFO] Background task contains validator/broker marker evidence."
    Write-Host "       Reconcile this with broker-file location before deciding on rerun."
    exit 0
}

if ($bgText -match "not found|No such file|not recognized|requires approval|permission|denied|timed out|timeout|Exit code") {
    Write-Host "[DIAGNOSED] BACKGROUND VALIDATOR ATTEMPT FAILED BEFORE A VALID BROKER RESPONSE."
    Write-Host "            CAL-FABLE-002 is a technical adapter failure, not a model outcome."
    exit 5
}

if ($brokerFiles.Count -eq 0 -and $outDirs.Count -eq 0) {
    Write-Host "[DIAGNOSED] NO BROKER HANDSHAKE OCCURRED ANYWHERE IN THE PUBLIC AAC2 TREE."
    Write-Host "            CAL-FABLE-002 is a technical adapter failure, not a model outcome."
    exit 6
}

Write-Host "[REVIEW] Evidence is mixed; inspect the details above before classifying CAL-FABLE-002."
exit 7
