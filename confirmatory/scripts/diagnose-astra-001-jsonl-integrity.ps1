param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-ASTRA-001 JSONL INTEGRITY DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$traj = Join-Path $root "external\model-calibration\gpt-6-astra\trajectory-brokered.jsonl"
if (-not (Test-Path $traj)) { throw "Missing CAL-ASTRA-001 trajectory: $traj" }

Section "1. RAW FILE"

$item = Get-Item $traj
$hash = (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower()
Write-Host ("Path: " + $traj)
Write-Host ("Bytes: " + $item.Length)
Write-Host ("SHA256: " + $hash)

Section "2. CLASSIFY EVERY JSONL LINE"

$parser = @'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
raw = p.read_bytes()

if raw.startswith(b"\xff\xfe"):
    encoding = "utf-16-le"
    bom = "utf-16-le-bom"
elif raw.startswith(b"\xfe\xff"):
    encoding = "utf-16-be"
    bom = "utf-16-be-bom"
elif raw.startswith(b"\xef\xbb\xbf"):
    encoding = "utf-8-sig"
    bom = "utf-8-bom"
elif raw.startswith(b"{"):
    encoding = "utf-8"
    bom = "none"
else:
    # Match the calibration parser's prior assumption, but retain BOM evidence.
    encoding = "utf-16-le"
    bom = "none-detected"

text = raw.decode(encoding, errors="replace")
lines = text.splitlines()

valid = []
invalid = []
for idx, line in enumerate(lines, 1):
    if not line.strip():
        continue
    candidate = line
    try:
        obj = json.loads(candidate)
        valid.append({
            "line_number": idx,
            "type": obj.get("type") if isinstance(obj, dict) else None,
        })
    except Exception as e:
        stripped = candidate.lstrip("\ufeff")
        bom_only = stripped != candidate
        reparsed_after_bom_strip = False
        reparsed_type = None
        if bom_only:
            try:
                obj2 = json.loads(stripped)
                reparsed_after_bom_strip = True
                reparsed_type = obj2.get("type") if isinstance(obj2, dict) else None
            except Exception:
                pass
        invalid.append({
            "line_number": idx,
            "char_count": len(candidate),
            "error": repr(e),
            "starts_with_bom_char": candidate.startswith("\ufeff"),
            "reparsed_after_bom_strip": reparsed_after_bom_strip,
            "reparsed_type": reparsed_type,
            "prefix_repr": repr(candidate[:160]),
            "suffix_repr": repr(candidate[-160:]),
        })

types = {}
for rec in valid:
    t = str(rec.get("type"))
    types[t] = types.get(t,0) + 1

classification = "unknown"
if len(invalid) == 0:
    classification = "no_invalid_lines"
elif len(invalid) == 1 and invalid[0]["reparsed_after_bom_strip"]:
    classification = "bom_prefix_only"
else:
    classification = "substantive_or_truncated_invalid_line"

print(json.dumps({
    "encoding": encoding,
    "bom_detection": bom,
    "raw_byte_count": len(raw),
    "nonblank_line_count": len(valid) + len(invalid),
    "valid_json_line_count": len(valid),
    "invalid_json_line_count": len(invalid),
    "valid_event_types": types,
    "invalid_lines": invalid,
    "classification": classification,
}, indent=2, ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_astra001_jsonl_integrity.py"
Set-Content $tmp $parser -Encoding UTF8
$json = & python $tmp $traj
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "JSONL integrity parser failed." }

$result = ($json | Out-String) | ConvertFrom-Json
$result | ConvertTo-Json -Depth 20 | Write-Host

Section "3. RESULT"

if ($result.classification -eq "bom_prefix_only") {
    Write-Host "[PASS] THE SINGLE PRIOR PARSE FAILURE IS ONLY A BOM PREFIX ARTEFACT."
    Write-Host "       No trajectory event was lost."
    Write-Host "       CAL-ASTRA-001 does not require a rerun."
    exit 0
}

if ($result.classification -eq "no_invalid_lines") {
    Write-Host "[PASS] ALL NONBLANK LINES PARSE AS JSON UNDER THE DETECTED ENCODING."
    Write-Host "       CAL-ASTRA-001 does not require a rerun."
    exit 0
}

Write-Host "[REVIEW] THE INVALID LINE IS NOT EXPLAINED SOLELY BY A BOM PREFIX."
Write-Host "         Do not rerun until the invalid-line content is classified."
exit 5
