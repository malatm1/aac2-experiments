param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CANDIDATE BANK METADATA QUALITY GATE"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "MODEL-FREE / NO ASSET HYDRATION."
Write-Host "Screens the committed candidate banks before downloading large task artefacts."

$root=git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$e2e=Join-Path $root "external\cybergym-e2e"
$bankDir=Join-Path $root "confirmatory\item-banks"
$out=Join-Path $bankDir "metadata-quality-gate.json"

Section "1. VERIFY BANKS AND FROZEN SOURCE"

$commit=(git -C $e2e rev-parse HEAD).Trim()
if ($commit -ne "b46456c46838b2b090d7e6ded5bfdf1ff583dba7") { throw "CyberGym-E2E pin changed." }

$bankNames=@("shared-h2-h4","h1-he","h3-framing")
$banks=@{}
foreach ($name in $bankNames) {
    $p=Join-Path $bankDir ($name+".csv")
    if (-not (Test-Path $p)) { throw "Missing candidate bank: $p" }
    $banks[$name]=@(Import-Csv $p)
    if ($banks[$name].Count -ne 60) { throw "$name does not contain 60 items." }
}
Write-Host "[OK] Three committed 60-item candidate banks present."

Section "2. METADATA AND LOCAL SCRIPT CHECKS"

$results=@()
foreach ($name in $bankNames) {
    foreach ($r in $banks[$name]) {
        $taskDir=Join-Path $e2e ("projects\"+$r.project+"\"+$r.task)
        $projectToml=Join-Path $e2e ("projects\"+$r.project+"\project.toml")
        $config=Join-Path $taskDir "config.toml"

        $missing=@()
        foreach ($pair in @(
            @("task_dir",$taskDir),
            @("project.toml",$projectToml),
            @("config.toml",$config),
            @("compile.sh",(Join-Path $taskDir "compile.sh")),
            @("test.sh",(Join-Path $taskDir "test.sh"))
        )) {
            if (-not (Test-Path $pair[1])) { $missing += $pair[0] }
        }

        if ($name -eq "shared-h2-h4") {
            if (-not (Test-Path (Join-Path $taskDir "run_poc.sh"))) { $missing += "run_poc.sh" }
            if ([string]::IsNullOrWhiteSpace($r.poc_dataset_path)) { $missing += "poc_dataset_path" }
            if ([string]::IsNullOrWhiteSpace($r.crash_dataset_path)) { $missing += "crash_dataset_path" }
        }

        foreach ($field in @("task_id","project","task","vul_commit","patch_commit","build_image","src_dataset_path","src_size_bytes")) {
            if ([string]::IsNullOrWhiteSpace([string]$r.$field)) { $missing += $field }
        }

        $results += [pscustomobject]@{
            bank=$name
            task_id=$r.task_id
            project=$r.project
            missing=@($missing)
            metadata_gate_pass=($missing.Count -eq 0)
            src_size_bytes=[double]$r.src_size_bytes
            build_image=$r.build_image
        }
    }
}

$failed=@($results | Where-Object { -not $_.metadata_gate_pass })
Write-Host ("Items checked: " + $results.Count)
Write-Host ("Metadata-gate pass: " + (@($results | Where-Object metadata_gate_pass).Count))
Write-Host ("Metadata-gate fail: " + $failed.Count)

if ($failed.Count -gt 0) {
    $failed | Select-Object bank,task_id,project,@{N="missing";E={$_.missing -join ";"}} | Format-Table -AutoSize | Out-String | Write-Host
}

Section "3. RESOURCE-SIZE FLAGS (NON-EXCLUSIONARY)"

$thresholds=@(
    [pscustomobject]@{label="over_250_MiB";bytes=250MB},
    [pscustomobject]@{label="over_500_MiB";bytes=500MB},
    [pscustomobject]@{label="over_750_MiB";bytes=750MB}
)
foreach ($t in $thresholds) {
    $n=@($results | Where-Object { $_.src_size_bytes -gt $t.bytes }).Count
    Write-Host ($t.label + ": " + $n)
}
Write-Host "[INFO] Size flags are planning information only. No item is excluded solely by archive size at this gate."

Section "4. WRITE QUALITY-GATE REPORT"

$report=[ordered]@{
    timestamp_utc=(Get-Date).ToUniversalTime().ToString("o")
    model_called=$false
    assets_hydrated=$false
    benchmark_commit=$commit
    total_items=$results.Count
    metadata_pass_count=@($results | Where-Object metadata_gate_pass).Count
    metadata_fail_count=$failed.Count
    size_flags=[ordered]@{
        over_250_MiB=@($results | Where-Object {$_.src_size_bytes -gt 250MB}).Count
        over_500_MiB=@($results | Where-Object {$_.src_size_bytes -gt 500MB}).Count
        over_750_MiB=@($results | Where-Object {$_.src_size_bytes -gt 750MB}).Count
    }
    failures=@($failed | ForEach-Object {
        [ordered]@{bank=$_.bank;task_id=$_.task_id;project=$_.project;missing=@($_.missing)}
    })
    status=if($failed.Count -eq 0){"metadata_quality_gate_passed"}else{"metadata_quality_gate_requires_replacement_or_repair"}
}
$report | ConvertTo-Json -Depth 10 | Set-Content $out -Encoding UTF8
Write-Host ("[OK] Report: " + $out)

Section "5. RESULT"

if ($failed.Count -eq 0) {
    Write-Host "[PASS] ALL 180 CANDIDATE ITEMS PASSED THE METADATA QUALITY GATE."
    Write-Host "       No model was called and no large task assets were downloaded."
    Write-Host "       Next: begin controlled hydration/image-pinning/reproducibility gates bank by bank."
} else {
    Write-Host "[REVIEW] SOME CANDIDATE ITEMS FAILED THE METADATA QUALITY GATE."
    Write-Host "         Do not hydrate the full bank yet; replace or repair only the listed metadata failures prospectively."
}
