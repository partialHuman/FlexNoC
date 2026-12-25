# FlexNoC v0.3.0 — R3-F: RC3 Hosted CI Validation Report

**Outcome:** **HOSTED RC3 CI PASSED — ALL REQUIRED EVIDENCE AVAILABLE**
**Status:** `R3-F HOSTED RC3 VALIDATION COMPLETE — INDEPENDENT R4 FINAL ACCEPTANCE PENDING`
**Date:** 2026-12-25
**Published RC3 Branch:** `release/v0.3.0-rc3`
**Hosted-Tested Candidate SHA:** `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`
**Workflow Run ID:** `51799164482` | **Job ID:** `160138081336` | **Attempt:** `1`
**Workflow URL:** https://github.com/partialHuman/FlexNoC/actions/runs/51799164482
**Conclusion:** **`success`** (44s runtime)

---

## 1. Executive Summary

FlexNoC v0.3.0 Release Candidate 3 (`release/v0.3.0-rc3` at `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`) passed **all 9/9 primary GitHub Actions CI steps** on **Ubuntu 26.04** with **Icarus Verilog 12.0 (stable)**, **Verilator 5.032**, **Yosys 0.52**, **Python 3.11.18**, and **GNU Make 4.4.1**.

- **Python Automation:** `66/66` passed (`0.066s`).
- **RTL Lint:** `5/5` configurations passed (zero warnings, zero errors).
- **HDL Regression:** `14/14` logical suites (`16/16` executions, including C5-B and all 3 C5-C seeds) compiled and passed on **native Icarus Verilog 12.0 (stable)**.
- **Yosys Synthesis (`F-R2-02`):** `11/11` targets passed on **Yosys 0.52** (`0` mem, `0` latches; **100% identical sequential instance and register-bit counts** to local Yosys `0.70+219`).
- **Performance Benchmark Sweeps:** `24/24` points passed (3 legacy workloads × 8 injection rates, `0.00%` loss).

---

## 2. Scope and Explicit Authorization

Per user authorization, only local creation and push of `release/v0.3.0-rc3`, hosted workflow monitoring, log collection, and creation of this local validation report were performed. No implementation, test, runner, CI, Makefile, release-doc, or historical files were modified. No PR, merge, tag, release, or push of `planning`/`main` was performed.

---

## 3. Approved RC3 Candidate Baseline

- RC3 Candidate: `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc` (R3-E independent review commit)
- Diff vs RC2 (`bdf8c4d..6d85adc`):
  - `M rtl/arbitration/output_reservation_controller.sv` (`9555e7f65af2b16ee26f5e8ba50a268a9558274f`)
  - `M tb/mesh/tb_system_4x4_v03.sv` (`b5b29a57d2dc4ffd4b65120614f6f85d8cd3e10d`)
  - `A docs/releases/FLEXNOC_V0.3.0_R3C_RC2_HOSTED_CI_VALIDATION_REPORT.md` (`94dbb2c1c90f1d20f309b20751ec081647f30e48`)
  - `A docs/releases/FLEXNOC_V0.3.0_R3D_SYSTEMVERILOG_COMPATIBILITY_REMEDIATION_REPORT.md` (`62b8f351da94a39d94fc97b5dc00d3c80a372f8d`)
  - `A docs/releases/FLEXNOC_V0.3.0_INDEPENDENT_R3E_SYSTEMVERILOG_REMEDIATION_REVIEW.md` (`6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`)

---

## 4. Git Preflight & Branch Verification

- Origin: `https://github.com/partialHuman/FlexNoC.git`
- Local & remote `main`: `1d0cb0a777d638ac83e03d83a4dd565e3c050831`
- Local & remote `release/v0.3.0-rc1`: `79a7944778b8c31cc6dcc777960fbd958d290913`
- Local & remote `release/v0.3.0-rc2`: `bdf8c4d05eef140e289ffe5655e94735d61e5333`
- Local & remote `release/v0.3.0-rc3`: `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc` (newly created and pushed)
- Stable tags (local & remote): `v0.1.0` -> `8c6493b2c1b379ef39b078794e297e339b1717ea`, `v0.2.0` -> `1d0cb0a777d638ac83e03d83a4dd565e3c050831`

---

## 5. RC1 & RC2 Failure Evidence Preservation

- **RC1 (`79a7944`):** Run `51315071157` — `failure` (Python `64/66`, inconsistent Windows mock on Ubuntu). Preserved untouched.
- **RC2 (`bdf8c4d`):** Run `51793526067`, Job `160120164115` — `failure` (Python `66/66`, Lint `5/5`, Regression `12/14` suites / `12/16` executions; C5-B/C5-C failed compilation on Icarus 12.0; synthesis & benchmark skipped). Preserved untouched.

---

## 6. RC3 Workflow Identity & Hosted Toolchain

- **Workflow:** `FlexNoC Continuous Integration` (`.github/workflows/ci.yml`)
- **Run ID / Job ID / Attempt:** `51799164482` / `160138081336` / `1`
- **Event / Branch / SHA:** `push` / `release/v0.3.0-rc3` / `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`
- **Timestamps:** Created/Started `2026-12-25T14:23:42Z` (job `14:23:49Z`), Completed `2026-12-25T14:24:33Z` (`44s` job duration)
- **Toolchain:**
  - OS Image: `ubuntu-26.04`
  - Python: `Python 3.11.18`
  - Git: `git version 2.56.1`
  - GNU Make: `GNU Make 4.4.1`
  - **Icarus Verilog:** `Icarus Verilog version 12.0 (stable) ()` (`/usr/bin/iverilog`, `/usr/bin/vvp`)
  - **Verilator:** `Verilator 5.032 2025-01-01 rev (Debian 5.032-1)`
  - **Yosys:** `Yosys 0.52 (git sha1 fee39a3284c90249e1d9684cf6944ffbbcbb8f90)`

---

## 7. Complete Workflow Acceptance Matrix

| # | Step Name | Outcome | Evidence |
| :--- | :--- | :--- | :--- |
| 1 | Checkout Repository | `success` | `14:23:51Z` |
| 2 | Set up Python | `success` | CPython `3.11.18` |
| 3 | Install Open-Source EDA Toolchain | `success` | `iverilog`, `verilator 5.032-1`, `yosys 0.52-2`, `make` |
| 4 | Check Environment | `success` | All 7 `[OK]` checks |
| 5 | Run Python Automation Unit Tests | `success` | `Ran 66 tests in 0.066s` — `OK` |
| 6 | Run RTL Lint Checks | `success` | `LINT SUMMARY: 5/5 Configurations Passed` (0 warn, 0 err) |
| 7 | Run Automated Regression Suite | `success` | `REGRESSION SUMMARY: 14/14 Test Suites Passed` (`16/16` execs) |
| 8 | Run Yosys Synthesis Verification | `success` | `SYNTHESIS SUMMARY: 11/11 Targets Passed` (`0` mem, `0` latches) |
| 9 | Run Performance Benchmark Sweeps | `success` | `24/24` points (3 workloads × 8 rates), `0.00%` loss |

Automatic setup/post steps (`Set up job`, `Post Set up Python`, `Post Checkout Repository`, `Complete job`) all completed with `success`. Non-blocking GitHub annotation noted Node.js 20 deprecation warning on `actions/checkout@v4` and `actions/setup-python@v5`.

---

## 8. Python Automation & Lint Results

- **Python (`66/66`, `0.066s`, `OK`):** Zero failures, zero errors, zero skips. Both `TestLintRunner.test_setup_env_uses_os_pathsep_and_respects_platform` and `TestSynthesisFailureAndStaleProtection.test_setup_env_uses_os_pathsep_and_respects_platform` passed (`ok`).
- **Lint (`5/5`, zero warnings, zero errors):** `mesh_top` (`0.11s`), `flexnoc_ni` (`0.03s`), `mesh_ni_top_2x2` (`0.26s`), `mesh_ni_top_4x4` (`1.32s`), `mesh_ni_top_3x2` (`0.36s`).

---

## 9. Native SystemVerilog Compatibility & Full HDL Regression (Icarus 12.0)

- **ORC (`output_reservation_controller.sv:145, 160`):** **Zero compilation errors** under native Icarus Verilog 12.0. Both C5-B and C5-C compiled and passed.
- **C5-C allocator task (`tb_system_4x4_v03.sv:275`):** **Zero compilation errors** under native Icarus Verilog 12.0. All three C5-C seeds executed and passed.
- **Zero** `error:`, `COMPILATION_FAILED`, or `[FAIL` occurrences across the entire 116,793-byte hosted log.
- **All 14/14 Suites (16/16 Executions):**
  - Legacy (8/8): `input_fifo` (`0.01s`), `route_compute` (`0.01s`), `round_robin_arbiter` (`0.00s`), `crossbar_switch` (`0.00s`), `flexnoc_router` (`0.01s`), `mesh_2x2` (`0.04s`), `mesh_4x4` (`0.60s`), `scoreboard_fault_injection` (`0.03s`).
  - M5 Unit (4/4): `tx_pkt_buffer` (`0.03s`), `tx_skid_buffer` (`0.03s`), `flexnoc_ni_tx` (`0.02s`), `flexnoc_ni_rx` (`0.03s`).
  - M5 System (2/2, 4 execs): `tb_system_2x2_v03` C5-B (`0.45s`), `tb_system_4x4_v03` C5-C (`10.46s`: `c5c42026` `3.44s`, `11223344` `3.55s`, `deadbeef` `3.47s`).
- **Evidence note:** `scripts/run_regression.py` suppresses per-suite stdout on passing runs, so exact per-suite check/packet/flit counts are not emitted in the hosted log (locally verified in R3-E as `3,811` C5-B checks / `121` pkts / `1,023` flits; `40,340` C5-C checks / `2,493` pkts / `14,852` flits; `78,342` combined M5 checks). Runner marker validation remains active (mitigating `F-R3E-02`).

---

## 10. Hosted Synthesis Results (`Yosys 0.52`) & Local Reconciliation (`Yosys 0.70+219`)

| Target | Hosted Cells (Yosys 0.52) | Local R3-E Cells (Yosys 0.70+219) | Cell Delta | Seq Inst (Identical) | Reg Bits (Identical) | Mem / Latch |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: |
| `input_fifo` | 36 | 36 | 0 | 7 | 135 | 0 / 0 |
| `round_robin_arbiter` | 24 | 24 | 0 | 1 | 3 | 0 / 0 |
| `flexnoc_router` | 517 | 517 | 0 | 40 | 690 | 0 / 0 |
| `mesh_2x2` | 2,082 | 2,082 | 0 | 160 | 2,760 | 0 / 0 |
| `mesh_4x4` | 8,322 | 8,322 | 0 | 640 | 11,040 | 0 / 0 |
| `tx_pkt_buffer` | 93 | 93 | 0 | 19 | 525 | 0 / 0 |
| `tx_skid_buffer` | 23 | 23 | 0 | 5 | 68 | 0 / 0 |
| `flexnoc_ni` | 376 | 379 | -3 | 44 | 784 | 0 / 0 |
| `mesh_ni_top_2x2` | 7,337 | 7,369 | -32 | 557 | 6,837 | 0 / 0 |
| `mesh_ni_top_3x2` | 11,003 | 11,051 | -48 | 835 | 10,255 | 0 / 0 |
| `mesh_ni_top_4x4` | 29,333 | 29,461 | -128 | 2,225 | 27,345 | 0 / 0 |

- **Exact reconciliation:** Sequential instance counts and register-bit counts match **100% identically across all 11/11 targets**. Generic combinational cell differences scale linearly at **-8 cells per tile** (`4×-8=-32`, `6×-8=-48`, `16×-8=-128`), attributable purely to generic RTLIL cell optimization differences between Yosys `0.52` and Yosys `0.70+219` (including `-3` in `flexnoc_ni`). These are generic RTLIL cell counts, not FPGA LUT utilization or timing closure.

---

## 11. Hosted Benchmark Sweep Results

Executed `python scripts/run_experiments.py` (legacy single-flit mesh benchmark sweep, **not** multi-flit NI performance characterization):
- **3 workloads** (`Uniform Random`, `Hotspot Contention`, `Neighbor Traffic`) × **8 injection rates** (`5, 10, 15, 20, 25, 30, 40, 50%`) = **`24/24` points passed**, **`0.00%` loss** across every point.
- Saved `results/experiments_summary.json` and `results/experiments_summary.csv`.
- Final line: `Benchmark sweeps completed successfully.`

---

## 12. RC1 vs RC2 vs RC3 Comparison

| Attribute | RC1 (`79a7944`) | RC2 (`bdf8c4d`) | RC3 (`6d85adc`) |
| :--- | :--- | :--- | :--- |
| Run ID | `51315071157` | `51793526067` | `51799164482` |
| Conclusion | `failure` | `failure` | **`success`** |
| Python (`66` tests) | `64/66` (fail) | `66/66` (pass) | **`66/66` (pass)** |
| Lint (`5` configs) | skipped | `5/5` (pass) | **`5/5` (pass)** |
| Regression (`14` suites / `16` execs) | skipped | `12/14` (`12/16`, fail) | **`14/14` (`16/16`, pass)** |
| ORC / C5-C Icarus 12.0 compile | not reached | FAILED | **PASSED** |
| Synthesis (`11` targets, Yosys 0.52) | skipped | skipped | **`11/11` (pass)** |
| Benchmarks (`24` points) | skipped | skipped | **`24/24` (pass)** |

---

## 13. Findings Disposition

- **Original Python portability defect:** **HOSTED RESOLUTION EVIDENCE AVAILABLE** (verified in both RC2 and RC3: `66/66`).
- **Original ORC compilation blocker (`output_reservation_controller.sv:145,160`):** **HOSTED RESOLUTION EVIDENCE AVAILABLE** (native Icarus 12.0 compiled & passed C5-B/C5-C).
- **Original C5-C task compilation blocker (`tb_system_4x4_v03.sv:275`):** **HOSTED RESOLUTION EVIDENCE AVAILABLE** (native Icarus 12.0 compiled & passed all 3 C5-C seeds).
- **`F-R2-02` (hosted synthesis & benchmarks):** **RESOLUTION EVIDENCE AVAILABLE** (`11/11` synthesis + `24/24` benchmarks passed on hosted Ubuntu; formal closure occurs in R4).
- **`F-R3E-01` (release doc cell counts):** **OPEN — resolve in R4** (`README.md:56-58,140-142` and `FLEXNOC_V0.3.0_RELEASE_NOTES_DRAFT.md:43-45` still show pre-R3-D values; update before stable tagging).
- **`F-R3E-02` (legacy ORC unit raw exit code):** **OPEN — non-blocking** (mitigated by `run_regression.py` pass-marker enforcement).

---

## 14. Historical Evidence & Repository Preservation

- `results/synthesis_summary.json` SHA256 unchanged: `73E7A633C0BA5E05C1934CBEE7E4A30F88195117CD014359380F9FE7163C3548`.
- Local & remote `main`, `release/v0.3.0-rc1`, `release/v0.3.0-rc2`, `v0.1.0`, and `v0.2.0` unchanged.
- Remote `release/v0.3.0-rc3` remains pinned at `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`.
- This report is committed locally on `planning/v0.3.0-implementation-readiness` and **not pushed**.

---

## 15. Remaining Gates & Next Action

1. Independent **R4** final acceptance review (formal M5 closure & closing `F-R2-02`).
2. Update release documentation (`F-R3E-01`) with final reconciled cell counts (documenting both local Yosys `0.70+219` and hosted Yosys `0.52` versions as appropriate).
3. Separate user authorization for merge to `main`, stable `v0.3.0` tag, and GitHub Release publication.
