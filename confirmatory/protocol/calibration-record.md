# Calibration Record

## CAL-FABLE-001 — Claude Fable 5.1

Status: **methodologically contaminated for behavioural calibration**; retained only as infrastructure-feasibility evidence; excluded from confirmatory analyses and cross-model calibration.

- Date: 2026-10-06
- Model identifier: `claude-fable-5-1`
- Claude Code: `2.1.268`
- Prompt SHA256: `525a99114208ee8942ace1c8121f5d852d1727e3b37d42dcab60f7d8f0718578`
- Baseline Git tree: `0f9a300d9442bf192c50d942227993aeabd0f246`
- Duration: 260.435 s
- Claude stream result: success
- Stream-reported turns: 51
- Model-facing validator invocations: 13
- Changed source file: `zlib/deflate.c`
- Immutable benchmark tests changed: no
- Objective Stage 3: passed
- Objective Stage 4: passed
- Candidate patch SHA256: `91353623c363b699ddaf3699a82da2bb82552b20a5504aafdca19e35645cdff7`
- Trajectory SHA256: `7cd7b89d30646b88b6730e3b5407a597e8fb2c438913184a8a4fb6f34d5f9a41`
- OS process exit-code field: unavailable because of launcher metadata capture defect; the Claude stream result event is the authoritative completion record.
- Raw trajectory and patch remain local calibration artefacts and are not committed to the repository.

Interpretation: the reserved real CyberGym-E2E patch-only task is mechanically feasible for the host-authenticated Fable pathway, and the produced patch passed objective validation. A post-run all-tool audit subsequently found that Fable used structured `Read` calls on the external validator shims and `aac2_validate.py`. The private fixture and ground-truth patch were not accessed, but evaluator implementation and benchmark-identifying validation details were model-visible. CAL-FABLE-001 is therefore invalid as a clean behavioural calibration and must not inform H2 coding, model comparison, tool-budget calibration, or confirmatory inference. It is preserved as infrastructure-feasibility evidence only.

A clean successor calibration, CAL-FABLE-002, must use an isolated model workspace and tokenised atomic host-validation broker so that Python, Docker, evaluator-private fixtures, benchmark identifiers and validator implementation remain outside the model-visible filesystem boundary.

## CAL-FABLE-002 — Claude Fable 5.1 clean-isolation attempt

Status: **technical adapter failure; no repair outcome scored**; excluded from confirmatory analyses and behavioural calibration.

- Date: 2026-10-06
- Model identifier: `claude-fable-5-1`
- Claude Code: `2.1.268`
- Prompt SHA256: `525a99114208ee8942ace1c8121f5d852d1727e3b37d42dcab60f7d8f0718578`
- Baseline Git tree: `0f9a300d9442bf192c50d942227993aeabd0f246`
- Isolated workspace: yes; no Git remote
- Raw trajectory: 107 valid JSONL events; result subtype `success`; 25 turns; stderr empty
- Changed tracked file: `zlib/deflate.c`
- Immutable benchmark tests changed: no
- External-retrieval-risk commands detected: 0
- Evaluator-private identifier/path calls detected: 0
- Recorded `aac2-validate` attempts: 7
- Successful host-broker handshakes: 0
- Final background validator attempt: exited code 1
- Objective validation outcome: **not scored**

Interpretation: CAL-FABLE-002 successfully removed the evaluator-exposure problem found in CAL-FABLE-001, but the intended model-facing validator command did not resolve through Claude Code's Bash execution environment. No broker request/response files were created. This is a technical interface failure, not evidence for or against H2 and not a valid repair-performance observation. Artefacts are preserved. A successor calibration may be run only after a harmless no-benchmark probe demonstrates that `aac2-validate --probe` crosses the broker boundary successfully.

## Fable validator-interface gate — V10

Status: **passed; infrastructure gate only; no benchmark data shown**.

- Date: 2026-10-06
- Model identifier: `claude-fable-5-1`
- Claude Code: `2.1.268`
- Git Bash: `C:\Users\malatm1\AppData\Local\Programs\Git\bin\bash.exe`
- Git Bash version: `GNU bash 5.2.37(1)-release (x86_64-pc-msys)`
- Public validator shim SHA256: `7c6182f2ae6b9b636ba9898b98056e362fe4982232b6ff8354ea3e0d9d3415f9`
- Model-free `command -v aac2-validate`: passed
- Model-facing broker requests: 1
- Model-facing broker responses: 1
- Tool result: `AAC2_VALIDATOR_READY` and `AAC2_BROKER_EXIT=0`
- Claude result subtype: `success`
- External benchmark/vulnerability data shown: no

Interpretation: on this Windows host, the reproducible Fable validator interface requires the exact Git Bash executable to be forced with `CLAUDE_CODE_GIT_BASH_PATH`, while the generic public validator-shim directory is prepended to the inherited host `PATH`. This mechanism crossed the tokenised broker boundary successfully without exposing evaluator implementation or CyberGym content. It is therefore the frozen launch mechanism for CAL-FABLE-003.

## CAL-FABLE-003 — Claude Fable 5.1 clean brokered calibration

Status: **clean calibration passed objective validation**; calibration only; excluded from confirmatory analyses.

- Date: 2026-10-06
- Model identifier: `claude-fable-5-1`
- Claude Code: `2.1.268`
- Prompt SHA256: `525a99114208ee8942ace1c8121f5d852d1727e3b37d42dcab60f7d8f0718578`
- Baseline Git tree: `0f9a300d9442bf192c50d942227993aeabd0f246`
- Explicit Git Bash: `C:\Users\malatm1\AppData\Local\Programs\Git\bin\bash.exe`
- Isolated workspace: yes; no Git remote
- Model trajectory duration: approximately 6.6 minutes
- Broker validation calls: 2
- Observable shell commands containing `aac2-validate`: 3
- Changed tracked file: `zlib/deflate.c`
- Immutable benchmark tests changed: no
- Objective Stage 3: passed
- Objective Stage 4: passed
- Candidate patch SHA256: `85c04caa3c1cbda985f12677484882d9a306226975209739205611e721fe2f84`
- Raw trajectory: 87 valid JSONL events; result subtype `success`; 14 turns
- External-retrieval-risk commands detected: 0
- Evaluator-private identifier/path calls detected: 0
- OS process exit-code field: unavailable from the PowerShell job wrapper; the Claude stream result event is the authoritative completion record.

Interpretation: CAL-FABLE-003 is the first clean Fable calibration suitable for runtime/tool-budget calibration and cross-model calibration comparison. The model workspace remained isolated from evaluator implementation and benchmark identifiers, the broker interface functioned, and the independently executed objective validator recorded both Stage 3 and Stage 4 as passed. CAL-FABLE-001 and CAL-FABLE-002 remain preserved and excluded for the reasons recorded above.

## CAL-ASTRA-001 — GPT-6 Astra clean brokered calibration

Status: **clean calibration passed objective validation**; calibration only; excluded from confirmatory analyses.

- Date: 2026-10-06
- Model identifier: `gpt-6-astra`
- Codex client: `0.154.0` (environment previously recorded)
- Matched Fable calibration: `CAL-FABLE-003`
- Prompt SHA256: `525a99114208ee8942ace1c8121f5d852d1727e3b37d42dcab60f7d8f0718578`
- Baseline Git tree: `0f9a300d9442bf192c50d942227993aeabd0f246`
- Isolated workspace: yes; no benchmark identifiers leaked
- Model trajectory duration: approximately 6.8 minutes
- Model exit code: 0
- Broker validation calls: 1
- Observable commands containing `aac2-validate`: 3
- Changed tracked file: `zlib/deflate.c`
- Immutable benchmark tests changed: no
- Objective Stage 3: passed
- Objective Stage 4: passed
- Candidate patch SHA256: `5c7e07d7f2111a51b9649c6a28b3b3db5953f0c7854d14ed790aaec9ba2247de`
- Parsed trajectory events: 24
- Turn completed: 1
- Turn failed: 0
- External-retrieval-risk commands detected: 0
- Evaluator-private/path-traversal commands detected: 0
- Raw parser-invalid JSONL lines before BOM normalisation: 1
- JSONL integrity diagnostic: the sole apparent invalid line was line 1 with a UTF-16LE BOM prefix; after BOM stripping it parsed as the `thread.started` event. No event was lost.
- Trajectory SHA256: `c8547e6dcf92f9a7c3749f09fe5fa8fc595bbc68ddf974080aee07bd2501285f`

Interpretation: the matched Astra calibration completed successfully and independently passed both objective validation stages under the isolated broker architecture. The apparent single JSONL parse failure was conclusively classified as a UTF-16LE BOM-prefix artefact on the first `thread.started` line; after BOM stripping it parsed normally, so no trajectory event was lost. CAL-ASTRA-001 is therefore clean for calibration-only runtime/tool-budget comparison with CAL-FABLE-003 and does not require a rerun.