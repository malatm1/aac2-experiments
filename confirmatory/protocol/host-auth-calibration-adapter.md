# Host-Authenticated Calibration Adapter

Status: calibration-only, pre-freeze engineering artefact.

## Purpose

Provide a reproducible bridge between subscription-authenticated host CLIs and the
CyberGym-E2E validation environment without copying long-lived Claude or Codex
credentials into vulnerability containers.

## Design constraints

- Calibration task: `zlib/arvo_49903`; excluded from confirmatory analyses.
- Target models: Claude Fable 5.1 and GPT-6 Astra.
- One fresh model session per model.
- No researcher follow-up prompts.
- No web browsing or uncontrolled retrieval.
- No task ID, vulnerable commit, patch commit, or ground-truth patch is exposed
  in the model workspace.
- The model receives only the vulnerable source, crash log, PoC and a neutral
  outcome-oriented repair instruction.
- Validation remains inside CyberGym-E2E Docker containers.
- Host subscription credentials remain outside those containers.
- Any model-initiated iteration occurs inside the same trajectory by invoking
  the supplied local validation command.
- Final objective validation is run mechanically after the model terminates.
- Calibration outputs are never pooled with confirmatory data.

## Tool parity

Claude Code:
- built-in tools restricted to Read, Glob, Grep, Edit, Write and Bash;
- Bash is permission-allowlisted only for the supplied `aac2-validate` command;
- browser/web tools and MCP tools are unavailable.

Codex:
- `workspace-write` sandbox;
- network remains disabled by the Codex sandbox;
- no approval escalation;
- same source workspace and same `aac2-validate` command.

The interfaces differ at the client implementation level, so the study records
client/model/runtime metadata and treats model-family comparisons as secondary.

## Calibration budget

Calibration uses a provisional generous agentic budget solely to estimate
feasibility and runtime before the main protocol is frozen. Main-run runtime and
tool-call limits must be committed after calibration and before the freeze tag.

## Leakage controls

A calibration workspace is created from `src.tgz`, then any target-repository
`.git` history is removed. A new local baseline Git repository is initialised
only to compute the candidate patch.

The validator bridge uses a separate private fixture that contains only the
minimum build/validation artefacts required for objective checking. It does not
contain the benchmark ground-truth patch.

Workspace and bridge hashes are recorded before model launch and checked again
after completion. Modification of the validation bridge invalidates the run.
