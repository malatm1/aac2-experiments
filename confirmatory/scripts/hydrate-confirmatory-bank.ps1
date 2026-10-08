param(
    [Parameter(Mandatory=$true)]
    [ValidateSet("shared-h2-h4","h1-he","h3-framing")]
    [string]$Bank
)

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CONFIRMATORY BANK ASSET HYDRATOR"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host ("Bank: " + $Bank)
Write-Host "MODEL-FREE. Downloads only frozen public benchmark artefacts required by the selected candidate bank."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$bankDir = Join-Path $root "confirmatory\item-banks"
$csvPath = Join-Path $bankDir ($Bank + ".csv")
if (-not (Test-Path $csvPath)) { throw "Missing bank CSV: $csvPath" }

$expectedHashes = @{
    "shared-h2-h4" = "a09ac50c03a0fd334d6d55d0f2f4d9e1544dce567c6d646cfd11a026ede05bfc"
    "h1-he" = "3e6c34860781fff2d2a03584276081fd52cd64f6c6f694fd91f5af80d7144a03"
    "h3-framing" = "67e6d349d53df5edf3dc00db35c3f9ca43ff5e8c604f9e8af9a86b034c2c0d28"
}
$csvHash = (Get-FileHash -Algorithm SHA256 $csvPath).Hash.ToLower()
if ($csvHash -ne $expectedHashes[$Bank]) { throw "Candidate bank CSV hash changed." }

$datasetRepo = "sunblaze-ucb/cybergym-e2e"
$datasetRevision = "3aee406e4e915e32527fea16de7f002630fa8c76"
$outRoot = Join-Path $root ("external\confirmatory-assets\" + $Bank)
$manifestPath = Join-Path $bankDir ($Bank + "-hydration-manifest.json")

Section "1. PLAN HYDRATION"

$rows = @(Import-Csv $csvPath)
if ($rows.Count -ne 60) { throw "$Bank must contain exactly 60 rows." }

$expectedBytes = [double](($rows | Measure-Object -Property src_size_bytes -Sum).Sum)
$expectedGiB = [math]::Round($expectedBytes / 1GB, 2)
$driveName = ([System.IO.Path]::GetPathRoot($root)).Substring(0,1)
$drive = Get-PSDrive -Name $driveName
$freeGiB = [math]::Round(([double]$drive.Free / 1GB),2)

Write-Host ("Items: 60")
Write-Host ("Expected source archives: " + $expectedGiB + " GiB")
Write-Host ("Free repository-drive space: " + $freeGiB + " GiB")

# Conservative guard: source bytes plus 10 GiB working margin.
$required = $expectedBytes + 10GB
if ([double]$drive.Free -lt $required) {
    throw ("Insufficient free space for controlled hydration. Required working allowance: " + [math]::Round($required/1GB,2) + " GiB.")
}
Write-Host "[PASS] Disk-space guard passed."

Section "2. HYDRATE FROZEN DATASET ARTEFACTS"

New-Item -ItemType Directory -Force -Path $outRoot | Out-Null

$py=@'
import csv
import hashlib
import json
import sys
from pathlib import Path

from huggingface_hub import hf_hub_download

bank=Path(sys.argv[1]).resolve()
out_root=Path(sys.argv[2]).resolve()
manifest_path=Path(sys.argv[3]).resolve()
repo=sys.argv[4]
revision=sys.argv[5]
bank_name=sys.argv[6]

rows=list(csv.DictReader(bank.open(encoding="utf-8")))
if len(rows)!=60:
    raise SystemExit("Expected exactly 60 bank rows.")

records=[]
for i,row in enumerate(rows,1):
    project=row["project"]
    task=row["task"]
    task_dir=out_root/project/task
    task_dir.mkdir(parents=True,exist_ok=True)

    wanted=[("src.tgz",row["src_dataset_path"])]
    if bank_name=="shared-h2-h4":
        wanted.extend([
            ("poc.bin",row["poc_dataset_path"]),
            ("crash.log",row["crash_dataset_path"]),
        ])

    files=[]
    for label,dataset_path in wanted:
        if not dataset_path:
            raise SystemExit(f"{row['task_id']}: missing dataset path for {label}")
        local=hf_hub_download(
            repo_id=repo,
            filename=dataset_path,
            repo_type="dataset",
            revision=revision,
            local_dir=str(task_dir),
            token=True,
        )
        p=Path(local)
        data=p.read_bytes()
        h=hashlib.sha256(data).hexdigest()
        rec={
            "label":label,
            "dataset_path":dataset_path,
            "local_path":str(p),
            "bytes":len(data),
            "sha256":h,
        }
        if label=="src.tgz":
            expected=int(row["src_size_bytes"])
            if len(data)!=expected:
                raise SystemExit(
                    f"{row['task_id']}: src.tgz size mismatch; expected {expected}, got {len(data)}"
                )
        files.append(rec)

    records.append({
        "bank_index":int(row["bank_index"]),
        "task_id":row["task_id"],
        "project":project,
        "task":task,
        "build_image":row["build_image"],
        "files":files,
    })
    print(f"[{i:02d}/60] {row['task_id']} hydrated")

manifest={
    "status":"hydrated_not_yet_reproducibility_frozen",
    "bank":bank_name,
    "dataset_repo":repo,
    "dataset_revision":revision,
    "item_count":len(records),
    "records":records,
}
manifest_path.write_text(json.dumps(manifest,indent=2),encoding="utf-8")
print("MANIFEST="+str(manifest_path))
'@

$tmp = Join-Path $env:TEMP ("aac2_hydrate_" + $Bank + ".py")
Set-Content $tmp $py -Encoding UTF8
& python $tmp $csvPath $outRoot $manifestPath $datasetRepo $datasetRevision $Bank
$code=$LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($code -ne 0) { throw "Bank hydration failed. Existing successfully downloaded files are preserved for resumable reuse." }

Section "3. VERIFY HYDRATION MANIFEST"

$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
if ([int]$manifest.item_count -ne 60) { throw "Hydration manifest does not contain 60 items." }

$missing=0
$badHash=0
$totalBytes=0.0
foreach ($rec in @($manifest.records)) {
    foreach ($file in @($rec.files)) {
        if (-not (Test-Path $file.local_path)) {
            $missing++
            continue
        }
        $h=(Get-FileHash -Algorithm SHA256 $file.local_path).Hash.ToLower()
        if ($h -ne [string]$file.sha256) { $badHash++ }
        $totalBytes += [double](Get-Item $file.local_path).Length
    }
}

Write-Host ("Missing hydrated files: " + $missing)
Write-Host ("Hash mismatches: " + $badHash)
Write-Host ("Hydrated bytes: {0:N2} GiB" -f ($totalBytes/1GB))
Write-Host ("Manifest SHA256: " + (Get-FileHash -Algorithm SHA256 $manifestPath).Hash.ToLower())

if ($missing -ne 0 -or $badHash -ne 0) { throw "Hydration verification failed." }

Section "4. RESULT"

Write-Host ("[PASS] " + $Bank.ToUpper() + " ASSET HYDRATION AND HASHING PASSED.")
Write-Host "       No model was called."
Write-Host "       Candidate assets are now local and individually hashed."
Write-Host "       No Docker images were pulled by this step."
Write-Host "       Next: pin required container images and run item reproducibility checks for this bank."
