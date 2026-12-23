# FlexNoC v0.3.0 — R3-A Hosted CI Cross-Platform Python Test Remediation Report

**Status:** `R3-A CROSS-PLATFORM TEST REMEDIATION COMPLETE — INDEPENDENT R3-B REVIEW PENDING`
**Branch:** `planning/v0.3.0-implementation-readiness`
**Starting HEAD:** `8b2ea5ded4f80186569b5025023d964254568bf1`
**Implementation Commit:** `bfea50ba1fb2b0b95c1344f067f92fd74ddbf5ab`

---

## 1. Executive Summary & 2. Scope and Authorization

R3-A applies a minimal, host-independent mock fix to the two Python unit tests that failed on Ubuntu 26.04 in hosted GitHub Actions run `51315071157` (`https://github.com/partialHuman/FlexNoC/actions/runs/51315071157`). Only `tests/test_run_regression_and_lint.py` and `tests/test_run_synthesis.py` were modified (`+13/-9`); production RTL, testbenches, runner scripts, Makefile, CI, README, CHANGELOG, draft release notes, `pyproject.toml`, `release/v0.3.0-rc1`, `main`, and stable tags remain unchanged.

---

## 3–6. Git Baseline, Failure Reference, & Verified Root Cause

- **Failed Hosted Candidate:** `release/v0.3.0-rc1` at `79a7944778b8c31cc6dcc777960fbd958d290913` (Run `51315071157`, `ubuntu-26.04`, `Python 3.11.18`, `Icarus 12.0`, `Verilator 5.032`, `Yosys 0.52`).
- **Failing Tests (`64/66` passed, `2` failed):**
  1. `tests/test_run_regression_and_lint.py` (`TestLintRunner.test_setup_env_uses_os_pathsep_and_respects_platform`)
  2. `tests/test_run_synthesis.py` (`TestSynthesisFailureAndStaleProtection.test_setup_env_uses_os_pathsep_and_respects_platform`)
- **Independently Verified Root Cause:** Both tests patched `os.name` to `"nt"` and set `PATH = "C:\\Windows"`, then called `.split(os.pathsep)` without patching `os.pathsep` to `";"`. Under POSIX (`os.pathsep == ":"`), `"C:\\Windows".split(":")` yielded `["C", "\\Windows"]`, causing `AssertionError: '\\Windows' != 'C:\\Windows'`.
- **Pre-Fix Reproduction (Simulated POSIX `os.pathsep=":"` on Windows):** Both original tests failed with the exact same `AssertionError: '\\Windows' != 'C:\\Windows'` (`Ran 2 tests in 0.015s, FAILED (failures=2)`).

---

## 7–10. Exact Test Changes & Test-Strength Preservation

- In both `tests/test_run_regression_and_lint.py` and `tests/test_run_synthesis.py`:
  - Simulated POSIX blocks now patch both `os.name = "posix"` and `os.pathsep = ":"`.
  - Simulated Windows blocks now patch both `os.name = "nt"` and `os.pathsep = ";"`.
- Representative Windows drive-letter fixture (`C:\Windows`), POSIX preservation check (`/usr/bin`), and empty-`PATH` check are all retained verbatim with zero weakened assertions or skips.

---

## 11. Negative-Control Results

- **`NC-R3A-01` (Inconsistent Windows `os.name="nt"` + POSIX `os.pathsep=":"`):** Reproduced `AssertionError: '\\Windows' != 'C:\\Windows'` on both original tests prior to fix.
- **`NC-R3A-02` (Wrong hardcoded separator `":"` inside `setup_env`):** Both corrected tests detected the failure (`DETECTED_FAILURE: True` for both `regression` and `synthesis`).
- **`NC-R3A-03` (Dropped existing `PATH` entry inside `setup_env`):** Both corrected tests detected the failure (`DETECTED_FAILURE: True` for both `regression` and `synthesis`).

---

## 12–15. Targeted, Full Python, & Clean-Workspace Validation

- **Corrected Tests Under Simulated POSIX (`os.pathsep=":"`):** `Ran 2 tests in 0.010s, OK` (`POSIX_SIM_PASS: True`, `fail=0`).
- **Targeted Modules (`test_run_regression_and_lint`, `test_run_synthesis`):** Passed (`TARGETED_EXIT: 0`).
- **Full Python Suite (`python -m unittest discover -s tests -q`):** `Ran 66 tests in 0.123s, OK` (`FULL_PY_EXIT: 0`).
- **Fresh Clean-Workspace `make validate` (`bfea50b`, isolated `git worktree`, `36s`):**
  - `R3A_BEFORE_EMPTY=True`, `R3A_MAKE_VALIDATE_EXIT=0`, `R3A_AFTER_EMPTY=True`
  - `R3A_HIST_MATCH=True` (`73e7a633c0ba5e05c1934cbee7e4a30f88195117cd014359380f9fe7163c3548`)
  - `R3A_LINT_5_5=True` (`5/5`), `R3A_PY_66=True` (`66/66`), `R3A_REG_14_16=True` (`14/14`, `16/16`), `R3A_SYNTH_11=True` (`11/11`, `Yosys 0.70+219`)

---

## 16–20. Preservation, Remaining Requirements, & R3-B Scope

- **Historical Evidence & Refs Preserved:** `results/synthesis_summary.json` SHA256 `73e7a633c0ba5e05c1934cbee7e4a30f88195117cd014359380f9fe7163c3548` unchanged; `main` / `origin/main` at `1d0cb0a7...`; `release/v0.3.0-rc1` / `origin/release/v0.3.0-rc1` at `79a79447...`; tags `v0.1.0` (`8c6493b2...`) and `v0.2.0` (`1d0cb0a7...`) unchanged.
- **Implementation Commit:** `bfea50ba1fb2b0b95c1344f067f92fd74ddbf5ab` (`fix(test): make simulated platform PATH tests host-independent`).
- **`F-R2-02` Status:** **REMAINS OPEN** (Ubuntu `Yosys 0.52` synthesis compatibility has not yet been exercised in hosted CI).
- **Remaining:** Independent R3-B review of `bfea50b`, followed by authorized hosted CI re-validation on a new candidate branch (`release/v0.3.0-rc2` or updated `release/**` after authorization).
