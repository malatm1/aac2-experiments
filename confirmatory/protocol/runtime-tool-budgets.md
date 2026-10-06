# AAC 2.0 Runtime and Tool-Budget Decisions

**Protocol version:** 0.2  
**Status:** Pre-freeze calibration decision  
**Decision date:** 2026-10-06

## H2 Core EDR

The H2 core EDR budget is frozen prospectively from the two clean, excluded calibration trajectories:

| Calibration | Model | Duration | Observable validator calls | Objective result |
|---|---|---:|---:|---|
| CAL-FABLE-003 | Claude Fable 5.1 | 393.961 s (6.57 min) | 3 | Stage 3 pass; Stage 4 pass |
| CAL-ASTRA-001 | GPT-6 Astra | 408.655 s (6.81 min) | 3 | Stage 3 pass; Stage 4 pass |

The slower clean calibration was 408.655 seconds. A 1,200-second budget is 2.94 times that duration.

### Frozen H2 execution budget

- **Wall-clock cap:** 1,200 seconds (20 minutes) per valid model trajectory.
- **Model-initiated external tool-action safety ceiling:** 64 actions.
- **Researcher follow-up prompts:** 0.
- **Automatic retries:** only under the separately frozen technical-failure policy; a valid response is never rerun because of outcome quality.
- **Stopping condition:** the run ends when the model declares completion after objective validation, reaches the 1,200-second cap, or reaches the 64-action safety ceiling, whichever occurs first.

The 64-action ceiling is deliberately non-binding under ordinary calibration behaviour. It is a runaway-process safeguard rather than an attempt to equalise proprietary client internals. Tool actions are counted only when an externally observable tool operation is issued (for example shell/terminal execution, file read/search, or file mutation). Internal reasoning tokens, hidden chain-of-thought and client-internal events are not counted.

### Interpretation

This budget is specific to the H2 patch-only task class. It must not be automatically reused for H1, framing or Glasswing. Those task classes require their own calibration evidence before protocol freeze.

The clean calibration outcomes are excluded from confirmatory statistics and are not interpreted as a model ranking.
