# FlexNoC v0.3.0 — M5 Phase 5A Regression Reliability Hardening Report

**Document ID:** `FLEXNOC-V0.3.0-M5-P5A-HARDENING-RPT`
**Branch:** `planning/v0.3.0-implementation-readiness`
**Starting HEAD (C5-D Review):** `08a10e01881f7a77bbcbf2f1e8eb3b0cd8a6e39d`
**Implementation Commit:** `f7ac27d8291c44e65032d8709c44119439ef80f2` (`fix(test): propagate 2x2 system verification failures through fatal exit`)
**Status:** **M5 PHASE 5A COMPLETE — INDEPENDENT REVIEW PENDING**

---

## 1. Executive Summary

Resolved **`F-C5B-01`** in `tb/mesh/tb_system_2x2_v03.sv` via a minimal 2-location change replacing `$finish(1)` with `$fatal(1, ...)`. Positive verification (`3811/3811`, `121/121` post-reset packets, `1023` flits, `690/691/695/697/698` cut-through timeline, exit `0`) and all four negative controls (`NC-1`..`NC-4`, raw `vvp` exit **`1`**) passed without altering production RTL, C5-C, C1–C4, or M1–M4.

---

## 2. Scope & Authorization

Authorized by `FLEXNOC_V0.3.0_INDEPENDENT_C5D_REVIEW.md` as M5 Phase 5A. Modified only `tb/mesh/tb_system_2x2_v03.sv`; `scripts/*`, `Makefile`, `.github/workflows/ci.yml`, and all RTL remain untouched.

---

## 3. Starting Branch & HEAD

- **Branch:** `planning/v0.3.0-implementation-readiness`
- **Starting HEAD:** `08a10e01881f7a77bbcbf2f1e8eb3b0cd8a6e39d`
- **Stable Tags Unchanged:** `v0.1.0` (`8c6493b2...`), `v0.2.0` (`1d0cb0a7...`).

---

## 4. Original `F-C5B-01` Evidence & 5. Failure-Path Inventory

`tb/mesh/tb_system_2x2_v03.sv` had two terminal failure paths:
1. Line 264–265 (`always @(posedge clk)` global watchdog at `GLOBAL_WATCHDOG_CYC=40000`): `$finish(1)`.
2. Line 908–909 (`initial` final check `fail_count != 0`): `$finish(1)`.
All `check(...)` failures (payload/ID/len/unexpected/error/drain/stability/cut-through) increment `fail_count` and funnel through line 908.

---

## 6. Original Defect Reproduction (in `%TEMP%`, Deleted)

Flipped LSB of `exp_body_pld[dst][pid][i]` in a temporary copy of `tb_system_2x2_v03.sv`:
- Diagnostic: `[FAIL] cyc=111 | SB: rx_data match dst=3 pid=0x14 idx=1`
- Raw `vvp` exit code: **`0`** (confirmed `F-C5B-01`).

---

## 7. Minimal Implementation Change & 8. Before/After Failure Behavior

| Path | Before (`17f58d6`) | After (`f7ac27d`) |
|---|---|---|
| Global watchdog (`line 264`) | `$display(...)` + `$finish(1)` (exit `0`) | `$fatal(1, ...)` (exit **`1`**) |
| Final `fail_count != 0` (`line 907`) | `$display(...)` + `$finish(1)` (exit `0`) | `$fatal(1, ...)` (exit **`1`**) |

Diff: `+2/-4` lines in `tb/mesh/tb_system_2x2_v03.sv` only.

---

## 9. Successful C5-B Baseline Comparison

- **Seed:** `0xc5b22026`
- **Checks:** `3811 / 3811` (`[ALL TESTS PASSED]`, raw `vvp` exit **`0`**) — unchanged from `17f58d6`.
- **Post-Reset Counts:** `121/121` packets (`120` randomized + `1` recovery), `1023` flits — unchanged.
- **Cut-Through & `tx_done` Trace (`0->3`, $L=8$):** `head_arr=690`, `rsp_fire=691`, `tx_done=695`, `tail_arr=697`, `rx_last=698`, `lat=20` — unchanged.

---

## 10. Negative-Control Methodology & 11. Raw Exit Codes (in `%TEMP%`, Deleted)

| Control | Temporary Mutation | Checker / Diagnostic | Compile Exit | Raw `vvp` Exit |
|---|---|---|---:|---:|
| **NC-1** (Payload) | Flipped LSB of `exp_body_pld` | `[FAIL] cyc=111 \| SB: rx_data match dst=3 pid=0x14` | `0` | **`1`** |
| **NC-2** (Missing Pkt) | Added 1 unmatched `exp_sent_per_dst[3]` | `[FAIL] cyc=505 \| DRAIN ... (pend=1)` | `0` | **`1`** |
| **NC-3** (Bad Dest) | XORed `tx_dest_x` with `2'd1` | `[FAIL] cyc=5 \| SB: unexpected rx_rsp on node 0` | `0` | **`1`** |
| **NC-4** (Watchdog) | Set `GLOBAL_WATCHDOG_CYC = 50` | `FATAL: ... Global watchdog expired at cycle 50!` | `0` | **`1`** |

---

## 12. Regression Runner Failure-Propagation Assessment

Inspected `scripts/run_regression.py:119-125`: `passed = (sim_res.returncode == 0) and ("[ALL TESTS PASSED]" in out)`. Because hardened `tb_system_2x2_v03.sv` now returns `sim_res.returncode == 1` on failure and `0` + `[ALL TESTS PASSED]` on pass, it is fully compatible with `run_regression.py`. End-to-end runner execution of C5-B awaits Phase 5B registration (`run_regression.py` unmodified here).

---

## 13. Verilator, 14. C5-C, 15. C1–C4 & 16. M1–M4 Results

| Check / Suite | Result | Exit |
|---|---|---:|
| Verilator `--lint-only -Wall` (`tb_system_2x2_v03` + RTL) | 0 warnings, 0 errors | `0` |
| `tb_system_4x4_v03` (C5-C, `+SEED=c5c42026`) | `13043 / 13043` (`[ALL TESTS PASSED]`) | `0` |
| `tb_tx_pkt_buffer` (C1) | `14633 / 14633` (`[ALL TESTS PASSED]`) | `0` |
| `tb_tx_skid_buffer` (C2) | `13379 / 13379` (`[ALL TESTS PASSED]`) | `0` |
| `tb_flexnoc_ni_tx` (C3) | `2579 / 2579` (`[ALL TESTS PASSED]`) | `0` |
| `tb_flexnoc_ni_rx` (C4) | `3600 / 3600` (`[ALL TESTS PASSED]`) | `0` |
| `python scripts/run_regression.py all` (M1–M4) | `8/8 Test Suites Passed` | `0` |

---

## 17. `F-C5B-01` Disposition & 18–20. Residual Findings

- **`F-C5B-01`:** **RESOLVED** in `tb/mesh/tb_system_2x2_v03.sv` (`f7ac27d`).
- **`F-C5B-02`:** Residual limitation preserved in `tb/mesh/tb_system_2x2_v03.sv` (`alloc_pid` modulo-256 wraparound; safe for C5-B's 121-packet post-reset workload with <=4 outstanding per destination; already resolved in C5-C). Non-blocking.
- **`F-C5B-03`:** Residual limitation preserved in `tb/mesh/tb_system_2x2_v03.sv` (`RNG_SEED = 32'hC5B2_2026` fixed `localparam`; already resolved in C5-C). Non-blocking.
- **Other Findings (`F-C1-01`..`F-C5D-02`):** Preserved unchanged.

---

## 21. Exact Reproduction Commands

```powershell
iverilog -g2012 -Irtl/common -o results/p5a_2x2.vvp rtl/common/flexnoc_pkg.sv rtl/fifo/input_fifo.sv rtl/routing/route_compute.sv rtl/arbitration/round_robin_arbiter.sv rtl/arbitration/output_reservation_controller.sv rtl/switch/crossbar_switch.sv rtl/router/ingress_port_controller.sv rtl/router/flexnoc_router.sv rtl/network/mesh_top.sv rtl/ni/tx_pkt_buffer.sv rtl/ni/tx_skid_buffer.sv rtl/ni/flexnoc_ni.sv rtl/network/mesh_ni_top.sv tb/mesh/tb_system_2x2_v03.sv
vvp results/p5a_2x2.vvp
verilator_bin --lint-only -Wall -Wno-DECLFILENAME -Irtl/common --top-module tb_system_2x2_v03 rtl/common/flexnoc_pkg.sv rtl/fifo/input_fifo.sv rtl/routing/route_compute.sv rtl/arbitration/round_robin_arbiter.sv rtl/arbitration/output_reservation_controller.sv rtl/switch/crossbar_switch.sv rtl/router/ingress_port_controller.sv rtl/router/flexnoc_router.sv rtl/network/mesh_top.sv rtl/ni/tx_pkt_buffer.sv rtl/ni/tx_skid_buffer.sv rtl/ni/flexnoc_ni.sv rtl/network/mesh_ni_top.sv tb/mesh/tb_system_2x2_v03.sv
python scripts/run_regression.py all
```

---

## 22. Commit SHAs, 23. Final HEAD, 24. Working-Tree Status & 25. Next Work Package

- **Implementation Commit:** `f7ac27d8291c44e65032d8709c44119439ef80f2`
- **Report Commit:** This commit.
- **Working Tree:** Clean after commit; `v0.1.0`/`v0.2.0` unchanged.
- **Recommended Next Work Package:** **M5 Phase 5B — Regression, Lint & Synthesis Script Integration** (`scripts/run_lint.py`, `scripts/run_regression.py`, `scripts/run_synthesis.py`, `F-C5D-02`, `F-R3-03`) followed by Original C8 (`FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md`).
