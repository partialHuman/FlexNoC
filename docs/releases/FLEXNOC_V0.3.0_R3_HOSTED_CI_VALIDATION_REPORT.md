# FlexNoC v0.3.0 — R3 Hosted CI Validation Report

**Outcome:** **`HOSTED CI FAILED`**  
**Status:** **`R3 HOSTED CI VALIDATION BLOCKED — REMEDIATION REVIEW REQUIRED`**  
**Candidate Branch & Exact Tested SHA:** `release/v0.3.0-rc1` at `79a7944778b8c31cc6dcc777960fbd958d290913`  
**Workflow Run ID & URL:** `51315071157` — `https://github.com/partialHuman/FlexNoC/actions/runs/51315071157` (Attempt `1`, Event `push`, Conclusion `failure`)

---

## 1. Executive Summary & 2. Scope and Authorization

Under R3 authorization, local branch `release/v0.3.0-rc1` was created at the approved R2 commit `79a7944778b8c31cc6dcc777960fbd958d290913` and pushed to `origin`, triggering `FlexNoC Continuous Integration` (`.github/workflows/ci.yml`). The workflow failed at step 6 (`Run Python Automation Unit Tests`, exit code `1`) due to a **Linux-host mock bug in two Phase 5D Python unit tests** (`tests/test_run_regression_and_lint.py:259` and `tests/test_run_synthesis.py:314`), causing steps 7–10 (Lint, HDL Regression, Yosys Synthesis, and Benchmark Sweeps) to be skipped. No production RTL, SystemVerilog testbench, or runner script defect was observed.

---

## 3–5. Approved Baseline, Branch Verification, & Tested SHA

- **Planning Branch (`planning/v0.3.0-implementation-readiness`):** `79a7944778b8c31cc6dcc777960fbd958d290913`
- **Published Candidate (`release/v0.3.0-rc1` & `origin/release/v0.3.0-rc1`):** `79a7944778b8c31cc6dcc777960fbd958d290913`
- **Stable `main` & `origin/main`:** `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (unchanged)
- **Stable Tags:** `v0.1.0` (`8c6493b2...`) and `v0.2.0` (`1d0cb0a7...`) unchanged.

---

## 6–7. Workflow Metadata & Hosted Environment Details

- **Workflow:** `FlexNoC Continuous Integration` (`.github/workflows/ci.yml`)
- **Run ID / Job ID:** `51315071157` / `158523811936` (`Lint, Simulation Regression & Synthesis Check`)
- **Timestamps:** Created `2026-12-23T10:57:30Z`, Completed `2026-12-23T10:57:49Z`
- **Runner Image:** `ubuntu-26.04` (version `20261214.36.1`)
- **Python:** `Python 3.11.18`
- **Make:** `GNU Make 4.4.1`
- **Icarus Verilog:** `Icarus Verilog version 12.0 (stable)` (`iverilog_12.0-3`)
- **Verilator:** `Verilator 5.032 2025-01-01 rev (Debian 5.032-1)`
- **Yosys:** `Yosys 0.52 (git sha1 fee39a3284c90249e1d9684cf6944ffbbcbb8f90)` (`yosys_0.52-2`)

---

## 8–16. Step-by-Step Outcomes, Failure Root Cause, & `F-R2-02`

| Step | Outcome | Notes |
|---|---|---|
| 1–4. Setup, Checkout, Python, `apt-get` EDA Toolchain | `success` | All tools installed cleanly |
| 5. `Check Environment` | `success` | Python, Git, Make, Icarus, Verilator, Yosys `[OK]` |
| 6. `Run Python Automation Unit Tests` | **`failure`** (`exit 1`) | **`64/66` passed, `2` failed** (`0.040s`) |
| 7. `Run RTL Lint Checks` | `skipped` | Skipped due to step 6 failure |
| 8. `Run Automated Regression Suite` | `skipped` | Skipped due to step 6 failure |
| 9. `Run Yosys Synthesis Verification` | `skipped` | Skipped due to step 6 failure |
| 10. `Run Performance Benchmark Sweeps` | `skipped` | Skipped due to step 6 failure |

### First Substantive Failure & Root Cause
1. `tests/test_run_regression_and_lint.py` (`TestLintRunner.test_setup_env_uses_os_pathsep_and_respects_platform`)
2. `tests/test_run_synthesis.py:314` (`TestSynthesisFailureAndStaleProtection.test_setup_env_uses_os_pathsep_and_respects_platform`)
- **Diagnostic:** `AssertionError: '\\Windows' != 'C:\\Windows'`
- **Root Cause:** Both tests mocked `os.name = "nt"` and set `PATH = "C:\\Windows"`, then called `.split(os.pathsep)`. On Linux (`ubuntu-26.04`), `os.pathsep` remained `":"`, splitting `"C:\\Windows"` at the drive-letter colon.
- **Classification:** **Python unit-test cross-platform mock defect** (not an RTL, testbench, or runner production defect).
- **`F-R2-02` Disposition:** **`REMAINS OPEN`** — Ubuntu `Yosys 0.52` was installed cleanly, but step 9 (`Run Yosys Synthesis Verification`) was skipped due to step 6 failure.

---

## 17–23. Evidence Preservation, Acceptance Matrix, & Remediation Path

- **Historical Evidence:** `results/synthesis_summary.json` SHA256 `73e7a633c0ba5e05c1934cbee7e4a30f88195117cd014359380f9fe7163c3548` unchanged; RTL, testbenches, scripts, Makefile, CI, README, CHANGELOG, and tags unchanged.
- **R3 Acceptance Matrix:** Hosted CI conclusion = `failure`; Python tests = `64/66` (`FAILED`); Lint/Regression/Synthesis/Benchmark = `skipped` (incomplete).
- **Recommended Next Action:** Request separate authorization to fix the two `test_setup_env_uses_os_pathsep_and_respects_platform` unit tests (patching `os.pathsep` to `";"` when mocking `os.name = "nt"` or using a colon-free test path), independently review the fix, and re-run hosted CI on `release/**`.
