# FlexNoC v0.3.0 — R3-C RC2 Hosted CI Validation Report

**Outcome:** **`HOSTED RC2 CI FAILED`**
**Status:** **`R3-C HOSTED RC2 VALIDATION BLOCKED — TARGETED REMEDIATION REQUIRED`**
**Candidate Branch & Exact Tested SHA:** `release/v0.3.0-rc2` at `bdf8c4d05eef140e289ffe5655e94735d61e5333`
**Workflow Run ID & URL:** `51793526067` — `https://github.com/partialHuman/FlexNoC/actions/runs/51793526067` (Job `160120164115`, Attempt `1`, Event `push`, Conclusion `failure`)

---

## 1. Executive Summary & 2. Scope and Authorization

Under R3-C authorization, `release/v0.3.0-rc2` was created at the approved R3-B commit `bdf8c4d05eef140e289ffe5655e94735d61e5333` and pushed to `origin`, triggering `FlexNoC Continuous Integration` (`.github/workflows/ci.yml`).

- **RC1 Python portability fix CONFIRMED on hosted Ubuntu:** Step 6 (`Run Python Automation Unit Tests`) passed **`66/66`** (`0.045s`), including both previously failing `test_setup_env_uses_os_pathsep_and_respects_platform` methods.
- **Hosted Verilator `5.032` Lint PASSED:** Step 7 (`Run RTL Lint Checks`) passed **`5/5 Configurations Passed`**.
- **New Hosted Failure — Icarus Verilog `12.0` (stable) Compilation:** Step 8 (`Run Automated Regression Suite`) failed **`12/14` suites (`12/16` executions)**: all 8 legacy M1–M4 suites and all 4 M5 unit suites (C1–C4) passed, while `System: 2x2 NI+Mesh (C5-B)` and `System: 4x4 NI+Mesh (C5-C)` failed compilation on strict Icarus `12.0` syntax rules.
- **Downstream Steps Skipped:** Steps 9 (`Run Yosys Synthesis Verification`) and 10 (`Run Performance Benchmark Sweeps`) were skipped (`F-R2-02` **`REMAINS OPEN`**).

---

## 3–6. Baselines, Branch Verification, & RC1 Preservation

- **Planning Branch (`planning/v0.3.0-implementation-readiness`):** `bdf8c4d05eef140e289ffe5655e94735d61e5333`
- **Published RC2 (`release/v0.3.0-rc2` & `origin/release/v0.3.0-rc2`):** `bdf8c4d05eef140e289ffe5655e94735d61e5333`
- **Preserved RC1 (`release/v0.3.0-rc1` & `origin/release/v0.3.0-rc1`):** `79a7944778b8c31cc6dcc777960fbd958d290913` (Run `51315071157`, `failure`)
- **Stable `main` & `origin/main`:** `1d0cb0a777d638ac83e03d83a4dd565e3c050831`
- **Stable Tags:** `v0.1.0` (`8c6493b2...`) and `v0.2.0` (`1d0cb0a7...`) unchanged.

---

## 7–8. RC2 Workflow Metadata & Hosted Environment

- **Workflow:** `FlexNoC Continuous Integration` (`.github/workflows/ci.yml`), Run `51793526067`, Job `160120164115`
- **Timestamps:** Created `2026-12-25T13:37:33Z`, Completed `2026-12-25T13:37:56Z`
- **Runner Image:** `ubuntu-26.04`
- **Python:** `Python 3.11.18`
- **Make:** `GNU Make 4.4.1`
- **Icarus Verilog:** `Icarus Verilog version 12.0 (stable)`
- **Verilator:** `Verilator 5.032 2025-01-01 rev (Debian 5.032-1)`
- **Yosys:** `Yosys 0.52 (git sha1 fee39a3284c90249e1d9684cf6944ffbbcbb8f90)`

---

## 9–16. Step-by-Step Outcomes & First Substantive Failures

| # | Workflow Step | Outcome | Evidence / Notes |
|---:|---|---|---|
| 1 | `Checkout Repository` | `success` | Checked out `bdf8c4d` |
| 2 | `Set up Python` | `success` | `Python 3.11.18` |
| 3 | `Install Open-Source EDA Toolchain` | `success` | `iverilog 12.0`, `verilator 5.032`, `yosys 0.52`, `make 4.4.1` |
| 4 | `Check Environment` | `success` | All 7 tools `[OK]` |
| 5 | `Run Python Automation Unit Tests` | `success` | **`Ran 66 tests in 0.045s` (`66/66`, both `test_setup_env_uses_os_pathsep_and_respects_platform` `ok`)** |
| 6 | `Run RTL Lint Checks` | `success` | **`LINT SUMMARY: 5/5 Configurations Passed`** (`Verilator 5.032`) |
| 7 | `Run Automated Regression Suite` | **`failure`** | **`12/14` suites (`12/16` executions); 8/8 legacy + 4/4 C1–C4 PASS; C5-B & C5-C `COMPILATION_FAILED`** |
| 8 | `Run Yosys Synthesis Verification` | `skipped` | Skipped due to regression step failure |
| 9 | `Run Performance Benchmark Sweeps` | `skipped` | Skipped due to regression step failure |

### First Substantive Failures (Icarus Verilog `12.0` Stable Compatibility)
1. **`rtl/arbitration/output_reservation_controller.sv:145, 160`:** `error: This assignment requires an explicit cast.` (failed `System: 2x2 NI+Mesh (C5-B)` compilation).
2. **`tb/mesh/tb_system_4x4_v03.sv:275`:** `error: Cannot "return" from tasks.` (failed `System: 4x4 NI+Mesh (C5-C)` compilation alongside the `output_reservation_controller.sv` cast errors).

*(Note: `rtl/ni/flexnoc_ni.sv:172` also emitted `sorry: constant selects in always_* processes are not currently supported` warnings under Icarus 12.0, which did not block C1–C4 unit suites.)*

---

## 17–27. RC1 vs RC2 Comparison, Dispositions, Preservation, & Next Action

| Category | RC1 (`79a7944`) | RC2 (`bdf8c4d`) |
|---|---|---|
| Hosted Python tests | `64/66` (`failure`) | **`66/66` (`success`)** |
| Previously failing methods | Failed (`2`) | **Passed (`2/2`)** |
| Lint (`Verilator 5.032`) | Skipped | **`5/5` (`success`)** |
| HDL regression (`Icarus 12.0`) | Skipped | **`12/14` suites / `12/16` execs (`failure`)** |
| Synthesis (`Yosys 0.52`) | Skipped | Skipped |
| Benchmark sweep | Skipped | Skipped |
| Workflow conclusion | `failure` | `failure` |

- **Original Python Portability Defect Disposition:** **`HOSTED RESOLUTION EVIDENCE AVAILABLE`**
- **`F-R2-02` Disposition:** **`REMAINS OPEN`** (Yosys step skipped)
- **Historical Evidence Preservation:** `results/synthesis_summary.json` SHA256 `73e7a633c0ba5e05c1934cbee7e4a30f88195117cd014359380f9fe7163c3548` unchanged; RTL, testbenches, runners, Makefile, CI, README, CHANGELOG, and tags unchanged.
- **Recommended Next Action:** Request explicit authorization for targeted Icarus `12.0` compatibility fixes in `rtl/arbitration/output_reservation_controller.sv:145,160` (explicit enum/width cast) and `tb/mesh/tb_system_4x4_v03.sv:275` (replace `return;` in task with structured `if`/`else`), followed by independent review and a fresh `release/v0.3.0-rc3` hosted CI run.
