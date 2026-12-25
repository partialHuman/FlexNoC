# FlexNoC v0.3.0 — R3-D: Icarus Verilog 12.0 SystemVerilog Compatibility Remediation Report

**Status:** `R3-D SYSTEMVERILOG COMPATIBILITY REMEDIATION COMPLETE — INDEPENDENT R3-E REVIEW PENDING`  
**Date:** 2026-12-25  
**Branch:** `planning/v0.3.0-implementation-readiness`  
**Starting Baseline (RC2 Report):** `94dbb2c1c90f1d20f309b20751ec081647f30e48`  
**Failed RC1 Candidate:** `79a7944778b8c31cc6dcc777960fbd958d290913` (Run `51315071157`)  
**Failed RC2 Candidate:** `bdf8c4d05eef140e289ffe5655e94735d61e5333` (Run `51793526067`, Job `160120164115`)  
**Finding `F-R2-02`:** **OPEN** (hosted Yosys synthesis and performance benchmark steps remain skipped pending RC3)

---

## 1. Executive Summary

This report records the narrowly scoped, behavior-preserving SystemVerilog compatibility remediation (`R3-D`) addressing the two compilation blockers observed on hosted Ubuntu 26.04 with **Icarus Verilog 12.0 (stable)** during the RC2 GitHub Actions workflow (`51793526067`):

1. `rtl/arbitration/output_reservation_controller.sv:145, 160` — `error: This assignment requires an explicit cast.`
2. `tb/mesh/tb_system_4x4_v03.sv:275` — `error: Cannot "return" from tasks.`

Both blockers were resolved in separate, minimal commits with zero changes to other RTL, other testbenches, Python scripts/tests, `Makefile`, `.github/workflows/ci.yml`, release documentation, or historical results.

> **Important Limitation:** Local validation runs **Icarus Verilog 14.0 (devel) (`s20260301-664-g9cfecc9c9-dirty`)**, not native **Icarus Verilog 12.0 (stable)**. Both fixes follow constructs already proven to compile cleanly under hosted Icarus Verilog 12.0 in RC2, but **native Icarus Verilog 12.0 compatibility cannot be claimed as verified until re-executed in hosted CI (RC3)**.

---

## 2. Git Preflight & Scope Verification

Verified prior to editing:
- Branch: `planning/v0.3.0-implementation-readiness`
- Starting HEAD: `94dbb2c1c90f1d20f309b20751ec081647f30e48` (clean working tree)
- `main`: `1d0cb0a777d638ac83e03d83a4dd565e3c050831`
- `release/v0.3.0-rc1`: `79a7944778b8c31cc6dcc777960fbd958d290913`
- `release/v0.3.0-rc2`: `bdf8c4d05eef140e289ffe5655e94735d61e5333`
- Tags: `v0.1.0` (`26ccbdb281e7da1580a81356396d535eadca5bce` -> commit `8c6493b2c1b379ef39b078794e297e339b1717ea`), `v0.2.0` (`e2c67ed40ffc6ecbc14c8a3adf35910df40566e5` -> commit `1d0cb0a777d638ac83e03d83a4dd565e3c050831`)
- No remote operations (`fetch`, `push`, PR, merge, tag, release, retry) were performed.

### Remediation Commits

| Commit | Subject | Files Changed | Diff Stat |
| :--- | :--- | :--- | :--- |
| `9555e7f65af2b16ee26f5e8ba50a268a9558274f` | `fix(rtl): make output reservation assignments Icarus-compatible` | `rtl/arbitration/output_reservation_controller.sv` | `+29 / -21` |
| `b5b29a57d2dc4ffd4b65120614f6f85d8cd3e10d` | `fix(test): preserve system task early exit with portable control flow` | `tb/mesh/tb_system_4x4_v03.sv` | `+1 / -2` |

---

## 3. Root-Cause Analysis & Applied Fixes

### 3.1 `rtl/arbitration/output_reservation_controller.sv` (lines 145, 160)

- **Why RC2 failed only on C5-B and C5-C:** The 8 legacy suites and 4 C1–C4 standalone NI unit suites do not instantiate `output_reservation_controller.sv`. Only the integrated M5 system suites (`C5-B` and `C5-C`) compile it under hosted Icarus Verilog 12.0.
- **Root cause:** Lines 145 and 160 assigned `active_flit_type = flit_type_arr[comb_active_idx];`, performing a dynamically indexed read from an unpacked `flexnoc_pkg::flit_type_e` array and assigning it directly to an enum variable. Icarus Verilog 12.0 rejects this assignment without an explicit enum cast.
- **Fix:** Factored the `active_flit_type` assignment once after the unlocked/locked `if/else` block inside `else begin` (when `rst_n` is asserted), selecting `flexnoc_pkg::flit_type_e'(in_flit_type[(i * 2) +: 2])` inside a `for (int i = 0; i < int'(NUM_INPUTS); i++)` loop matching `i == int'(comb_active_idx)`, with a safe default of `flexnoc_pkg::FLIT_HEAD`. This reuses the exact explicit cast syntax already compiled cleanly by hosted Icarus Verilog 12.0 on line 71 (`flit_type_arr[i] = flexnoc_pkg::flit_type_e'(in_flit_type[(i * 2) +: 2]);`).

### 3.2 `tb/mesh/tb_system_4x4_v03.sv` (line 275)

- **Root cause:** Task `alloc_pid` used `return;` inside its `for (int k = 0; k < 256; k++)` loop to exit early after reserving the first free packet ID. Icarus Verilog 12.0 does not support `return` inside `task` blocks.
- **Audit:** Scanning both `tb/mesh/tb_system_4x4_v03.sv` and `tb/mesh/tb_system_2x2_v03.sv` confirmed line 275 was the **only** `return` inside a `task` (all other `return` statements are value-returning `function`s).
- **Fix:** Changed the loop header to `for (int k = 0; (k < 256) && !ok; k++)` and removed `return;`. Early exit, reservation semantics, wraparound order, and exhaustion return values (`ok = 1'b0`, `pid = 8'd0`) are preserved identically.

---

## 4. Verification Environment

| Tool | Version |
| :--- | :--- |
| Host OS | Windows |
| Icarus Verilog | `14.0 (devel) (s20260301-664-g9cfecc9c9-dirty)` (native 12.0 NOT available locally) |
| Verilator | `5.053 devel rev v5.052-567-g0041d207c (mod)` |
| Yosys | `0.70+219 (git sha1 5053d0e26)` |
| Python | `3.14.7` |
| GNU Make | `4.4.1` |

---

## 5. Verification, Equivalence & Negative-Control Evidence

### 5.1 Formal Equivalence Proof (`output_reservation_controller`)
Compared `94dbb2c:rtl/arbitration/output_reservation_controller.sv` (gold) vs `9555e7f:rtl/arbitration/output_reservation_controller.sv` (gate) using Yosys `hierarchy; proc; flatten; opt; memory -nomap; async2sync; opt_clean -purge; equiv_make gold gate equiv; prep -top equiv; opt_clean -purge; equiv_simple -undef; equiv_induct -undef; equiv_status -assert`:
- **Result:** `Found 69 $equiv cells in equiv: Of those cells 69 are proven and 0 are unproven. Equivalence successfully proven!` (`exit 0`).

### 5.2 Differential `alloc_pid` Verification & Edge-Case Controls
Tested gold (`return;`) vs new (`!ok` loop guard) side-by-side in a standalone harness (`tb_alloc_pid_equiv.sv`):
- Case 1: Full fill starting at `next_pid=254` (testing `254 -> 255 -> 0` wraparound) plus 257th exhaustion call (`ok=0`, `pid=0`, no overwrite).
- Case 2: Single mid-table release (`slot 127`) reallocated cleanly (`next_pid -> 128`).
- Case 3: Slot occupied by `exp_valid` only (`slot 254`) skipped cleanly (`slot 255` allocated, `next_pid -> 0`).
- **Result:** `ALLOC_PID_EQUIV: checks=259 fail=0` (`exit 0`).

### 5.3 Targeted Unit & System Simulation Check Counts
- `tb_output_reservation_controller`: `Total=306, Pass=306, Fail=0` (`[ALL TESTS PASSED]`, `exit 0`)
- `tb_ingress_port_controller`: `Total=87, Pass=87, Fail=0` (`[ALL TESTS PASSED]`, `exit 0`)
- `tb_system_2x2_v03` (C5-B): `Total=3811, Pass=3811, Fail=0` (`[ALL TESTS PASSED]`)
- `tb_system_4x4_v03` (C5-C):
  - `seed=c5c42026`: `Total=13043, Pass=13043, Fail=0` (`$finish at 37215000 (1ps)`)
  - `seed=11223344`: `Total=13847, Pass=13847, Fail=0` (`$finish at 38375000 (1ps)`)
  - `seed=deadbeef`: `Total=13450, Pass=13450, Fail=0` (`$finish at 37535000 (1ps)`)
  - Total C5-C: `40340 / 40340` (`Fail=0`)

### 5.4 Clean-Workspace `make validate` (Detached Worktree at `b5b29a5`)
Executed in an isolated `git worktree` at `b5b29a57d2dc4ffd4b65120614f6f85d8cd3e10d` (removed after validation):
- **Exit code:** `0`
- **Worktree status after run:** clean (`''`)
- **`results/synthesis_summary.json` SHA256:** `73E7A633C0BA5E05C1934CBEE7E4A30F88195117CD014359380F9FE7163C3548` (unchanged)
- **Lint (`scripts/run_lint.py`):** `5/5 Configurations Passed` (zero warnings, zero errors)
- **Python (`unittest`):** `Ran 66 tests in 0.141s` — `OK`
- **Regression (`scripts/run_regression.py`):** `14/14 Test Suites Passed` (`16/16` executions, including all 3 C5-C seeds)
- **Synthesis (`scripts/run_synthesis.py`):** `11/11 Targets Passed` (`0` mem, `0` latches across all targets)

### 5.5 Synthesis Resource Comparison vs Pre-R3-D Baseline

| Target | Pre-R3-D Cells | R3-D Cells | Delta Cells | Seq Cells (Unchanged) | Reg Bits (Unchanged) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `input_fifo` | 36 | 36 | 0 | 7 | 135 |
| `round_robin_arbiter` | 24 | 24 | 0 | 1 | 3 |
| `flexnoc_router` | 517 | 517 | 0 | 40 | 690 |
| `mesh_2x2` | 2,082 | 2,082 | 0 | 160 | 2,760 |
| `mesh_4x4` | 8,322 | 8,322 | 0 | 640 | 11,040 |
| `tx_pkt_buffer` | 93 | 93 | 0 | 19 | 525 |
| `tx_skid_buffer` | 23 | 23 | 0 | 5 | 68 |
| `flexnoc_ni` | 379 | 379 | 0 | 44 | 784 |
| `mesh_ni_top_2x2` | 7,389 | 7,369 | -20 | 557 | 6,837 |
| `mesh_ni_top_3x2` | 11,081 | 11,051 | -30 | 835 | 10,255 |
| `mesh_ni_top_4x4` | 29,541 | 29,461 | -80 | 2,225 | 27,345 |

The combinational cell reduction equals **-1 cell per ORC instance** (`-20` = 4 routers × 5 ORCs, `-30` = 6 routers × 5 ORCs, `-80` = 16 routers × 5 ORCs) due to removing the redundant dynamic read from `flit_type_arr`. Sequential cell counts and register bits are 100% unchanged, and formal equivalence is proven (`69/69`).

---

## 6. Known Warnings & Deferred Items

- Non-fatal `sorry: constant selects in always_* processes are not fully supported` warnings from `rtl/ni/flexnoc_ni.sv` remain untouched (outside R3-D scope).
- Non-fatal `System task ($error) cannot be synthesized` warnings inside `always_comb`/`always_ff` simulation assertions remain untouched.
- Hosted GitHub Actions revalidation on **Ubuntu 26.04 / Icarus Verilog 12.0 / Yosys 0.52** is **PENDING** and awaits independent R3-E review and separate user authorization for RC3.
- Finding `F-R2-02` remains **OPEN**.

---

## 7. Next Step

Independent **R3-E** review of commits `9555e7f65af2b16ee26f5e8ba50a268a9558274f`, `b5b29a57d2dc4ffd4b65120614f6f85d8cd3e10d`, and this report. Do not create RC3 or push until separately authorized.
