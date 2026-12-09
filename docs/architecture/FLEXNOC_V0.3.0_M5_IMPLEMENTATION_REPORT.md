# FlexNoC v0.3.0 — Final M5 Network Interface Implementation & Completion Report (Original C8)

**Document ID:** `FLEXNOC-V0.3.0-M5-IMPL-RPT`  
**Branch:** `planning/v0.3.0-implementation-readiness`  
**Starting HEAD (Phase 5D Review):** `414d9e056dd2ad5daecf4bc27a934ba5bb1137bf`  
**Status:** `IMPLEMENTATION COMPLETE WITH EXPLICIT CONDITIONS — INDEPENDENT M5 REVIEW PENDING` *(Hosted GitHub Actions Ubuntu CI execution has not been run locally and remains a release-readiness / hosted-CI condition.)*

---

## 1. Executive Summary

Milestone M5 delivers the **FlexNoC v0.3.0 Network Interface (`flexnoc_ni`)**, the **System-Level NI+Mesh Wrapper (`mesh_ni_top`)**, end-to-end 2×2 and 4×4 system verification suites, and full regression, lint, synthesis, Python test, Makefile, and CI workflow integration on top of the frozen M1–M4 multi-flit router/mesh baseline:

- **Production RTL Delivered:** `tx_pkt_buffer.sv` (C1), `tx_skid_buffer.sv` (C2), `flexnoc_ni.sv` (C3/C4), and `mesh_ni_top.sv` (C5-A).
- **Approved Functional Configurations:** `2x2` (4 nodes, all 12 directed pairs + loopback) and `4x4` (16 nodes, 240 directed pairs + 16 loopback, 6-hop XY routing, 3 deterministic seeds); `3x2` is structurally elaborated, linted, and synthesized only.
- **Verification Evidence:** **78,342** combined M5 check evaluations (`34,191` C1–C4 unit + `3,811` C5-B 2×2 + `40,340` C5-C 4×4 across 3 distinct seeds), **8/8** M1–M4 legacy suites (`14/14` total logical suites, `16/16` simulation executions), **5/5** Verilator `--lint-only -Wall` configurations, **66/66** Python unit tests, and **11/11** Yosys synthesis targets (`0` latches, `0` errors).
- **Resource Evidence (`Yosys 0.70+219`, `proc; opt; check -assert`):** Standalone `flexnoc_ni` = `379` cells / `44` SeqInst / **`784`** register bits; `mesh_ni_top_2x2` = `7,389` cells / `557` SeqInst / **`6,837`** hierarchical register bits (`5,541` flattened); `mesh_ni_top_4x4` = `29,541` cells / `2,225` SeqInst / **`27,345`** hierarchical register bits (`24,753` flattened).
- **Gate Separation:** Implementation, local validation (`make validate` in clean worktree, exit `0`, `36s`), and all 13 stage-level independent reviews are complete. Final independent M5 completion review, hosted GitHub Actions execution, and `v0.3.0` release publication remain separate downstream gates.

---

## 2. Scope and Authorization & 3. Verified Git Baseline

- **Authorized Deliverable:** `docs/architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md` (Original C8).
- **Unmodified:** All production RTL (`rtl/`), SystemVerilog testbenches (`tb/`), Python runners (`scripts/`), Python tests (`tests/`), `Makefile`, `.github/workflows/ci.yml`, `.gitignore`, historical `results/synthesis_summary.json`, and all historical architecture/review reports.
- **Starting HEAD:** `414d9e056dd2ad5daecf4bc27a934ba5bb1137bf` (`planning/v0.3.0-implementation-readiness`).
- **Immutable Tags:** `v0.1.0` (`8c6493b2c1b379ef39b078794e297e339b1717ea`), `v0.2.0` (`1d0cb0a777d638ac83e03d83a4dd565e3c050831`).

---

## 4. Authoritative Document & Independent Approval Inventory

All 13 independent review commits are verified ancestors of `414d9e056dd2ad5daecf4bc27a934ba5bb1137bf`:

| Stage | Review Commit SHA | Original Verdict |
|---|---|---|
| C1 (`tx_pkt_buffer`) | `9cd3acaebb8c7abad7219fe6a5a96af587abdd81` | `APPROVED` |
| C2 (`tx_skid_buffer`) | `b63b46f4036e48ac452d904ab1b60d08b05bedd0` | `APPROVED` |
| C3 (`flexnoc_ni` TX) | `fb83b39decfdd0a2871a3ac46f005e4b670c81c7` | `APPROVED` |
| C4 (`flexnoc_ni` RX) | `c315ae5590b59837c67c6ff7785f1431d51b9f11` | `APPROVED` |
| C5 Planning | `e819d9c8fd16cffad21b052a4de5624d6bb24b33` | `APPROVED` |
| C5-A (`mesh_ni_top`) | `2522b72396d9e661fe098121c6b47bb83bf7e764` | `APPROVED` |
| C5-B (2×2 System TB) | `832d4be4d780657012b6797a019fe206671d5a23` | `APPROVED WITH CONDITIONS` (`F-C5B-01`–`03`) |
| C5-C (4×4 System TB) | `ae822dffaf11d41081f3a0451fe8ed3c68cacfc3` | `APPROVED` |
| C5-D (Consolidation) | `08a10e01881f7a77bbcbf2f1e8eb3b0cd8a6e39d` | `APPROVED` |
| Phase 5A (C5-B Exit) | `3829ad1a51277a6a0d4ff6ac0c4efb1fe8048bc5` | `APPROVED` (`F-C5B-01` resolved raw) |
| Phase 5B (Reg & Lint) | `9d4eaf4a3982f09974039e36a2c71ded51715382` | `APPROVED` |
| Phase 5C (Synthesis) | `7af50ca9c2f8ec3f050589c648641d7fbcb5561d` | `APPROVED` (`F-C5D-02`, `F-R3-03` resolved) |
| Phase 5D (Infra/CI) | `414d9e056dd2ad5daecf4bc27a934ba5bb1137bf` | `APPROVED` (`F-P5BR-01/02`, `F-P5CR-01/02` resolved) |

---

## 5. Original Milestone Reconciliation (C1–C8)

| Original Plan Stage | Mapped Work Package(s) | Impl Commit(s) | Review Commit(s) | Status & Residual Conditions |
|---|---|---|---|---|
| **Original C1** (`tx_pkt_buffer`) | C1 | `fa197bc` | `9cd3aca` | **COMPLETE** (`F-C1-01` non-blocking, `F-C1-02` info) |
| **Original C2** (`tx_skid_buffer`) | C2 | `541faed` | `b63b46f` | **COMPLETE** (`F-C2-01` info) |
| **Original C3/C4** (`flexnoc_ni` + unit/loopback) | Split into C3 TX + C4 RX | `c55a310`, `a9c4077` | `fb83b39`, `c315ae5` | **COMPLETE (Restructured)** (`F-C3-01`, `F-C4-01`, `F-C4-02` non-blocking) |
| **Original C5** (`mesh_ni_top`) | C5-A | `5fdfa51` | `2522b72` | **COMPLETE** (`F-C5A-01` 2-bit coords) |
| **Original C6** (2×2 system TB) | C5-B + Phase 5A | `17f58d6`, `f7ac27d` | `832d4be`, `3829ad1` | **COMPLETE** (`F-C5B-01` resolved; `F-C5B-02/03` non-blocking) |
| **Original C7** (4×4 system TB + regression/lint/synth/CI) | C5-C + C5-D + Phase 5B/5C/5D | `22d06f4`, `51e7eb5`, `6fd0521`, `9189f3e`, `0eb1ae0`, `8cc684d`, `2421d8c` | `ae822df`, `08a10e0`, `9d4eaf4`, `7af50ca`, `414d9e0` | **LOCALLY COMPLETE / CONDITIONALLY COMPLETE** (Local `make validate` 100% pass; hosted GitHub Actions Ubuntu CI run pending push/PR) |
| **Original C8** (Final M5 Report) | Original C8 | This commit | Pending | **IMPLEMENTATION COMPLETE — REVIEW PENDING** |

---

## 6. Final M5 Architecture

```text
Endpoint TX  --> [flexnoc_ni TX: TX_IDLE -> TX_COLLECT (tx_pkt_buffer[16]) -> TX_INJECT (tx_skid_buffer[2])]
                     | (in_local_valid/data registered; no comb path from in_local_ready)
                     v
             [mesh_top (MULTI_FLIT_ENABLE=1'b1): PORT_LOCAL -> input_fifo -> IPC -> X-first XY + ORC -> crossbar]
                     |
                     v
Endpoint RX  <-- [flexnoc_ni RX: cut-through input_fifo[4] -> RX_IDLE / RX_STREAM_BODY / RX_STREAM_TAIL]
```

M5 builds cleanly on frozen M1–M4 RTL (`flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv`, `ingress_port_controller.sv`, `crossbar_switch.sv`, `flexnoc_router.sv`, `mesh_top.sv`), connecting each endpoint's `flexnoc_ni` exclusively to `PORT_LOCAL` of router `NODE_ID = (y * MESH_WIDTH) + x`.

---

## 7. Packet Format & Interface Contracts

32-bit canonical wire format (`rtl/common/flexnoc_pkg.sv`):
- **`[31:30]` `flit_type`:** `2'b00` (`FLIT_HEAD`), `2'b01` (`FLIT_BODY`), `2'b10` (`FLIT_TAIL`), `2'b11` (`FLIT_SINGLE`).
- **`FLIT_HEAD` (`2'b00`):** `[29:28]` `dest_x`, `[27:26]` `dest_y`, `[25:24]` `src_x`, `[23:22]` `src_y`, `[21:14]` `pkt_id[7:0]`, `[13:10]` `pkt_len[3:0]` (4-bit wire encoding = `L - 1`, decoded to 5-bit `1..16`), `[9:0]` `head_payload[9:0]` (RX zero-padded to `{4'b0000, [9:0]}`).
- **`FLIT_SINGLE` (`2'b11`):** `[29:22]` coords, `[21:14]` `pkt_id[7:0]`, `[13:0]` `payload[13:0]` (full 14-bit symmetry).
- **`FLIT_BODY` (`2'b01`) / `FLIT_TAIL` (`2'b10`):** `[29:22]` `pkt_id[7:0]`, `[21:0]` `payload[21:0]`.
- **Coordinate Limitation (`F-C5A-01`):** Canonical 2-bit `x/y` wire fields restrict supported mesh coordinates to `0..3` ($\le 4\times 4$).

---

## 8. TX Implementation & 9. RX Implementation

- **TX (`tx_pkt_buffer.sv`, `tx_skid_buffer.sv`, `flexnoc_ni.sv`):**
  - Store-and-forward admission validates `tx_len in [1, 16]` and `tx_dest_x < MESH_WIDTH && tx_dest_y < MESH_HEIGHT`; invalid requests pulse `tx_error=1` with 0 flits injected.
  - `L=1` writes `FLIT_SINGLE` and enters `TX_INJECT`; `L in [2,16]` collects all `L-1` `tx_data` beats in `TX_COLLECT` before `TX_INJECT`.
  - **Watchdog Priority (`F-R3-01`):** `1) !rst_n` -> `2) tx_data_fire` -> `3) watchdog_cnt == ENDPOINT_HANG_TIMEOUT` -> `4) counter increment`. Timeout transitions to `TX_ABORT`, flushes `tx_pkt_buffer` in 1 cycle, pulses `tx_error=1`, and injects **0 flits** (no emergency `FLIT_TAIL` fabrication).
  - Registered 2-entry `tx_skid_buffer` sustains 1 flit/cycle with zero combinational `in_local_ready` path; `tx_done` pulses 1 cycle on local `in_local` handoff of `FLIT_SINGLE` or real `FLIT_TAIL` (local injection completion, not destination receipt).
- **RX (`flexnoc_ni.sv`, `input_fifo.sv`):**
  - Depth-4 FWFT `input_fifo` operates independently of TX, presenting `rx_rsp_valid` immediately on `FLIT_HEAD` or `FLIT_SINGLE` (`RX_IDLE`) and streaming `BODY`/`TAIL` (`RX_STREAM_BODY`, `RX_STREAM_TAIL`).
  - Detects framing anomalies (`ANOM_01`..`ANOM_07`) into `RX_ERROR` / `rx_error` / `status_framing_err` (residual `F-C4-01` `wire_len==0` on corrupted `FLIT_HEAD` and `F-C4-02` unit reset coverage documented).

---

## 10. Integrated Mesh NI Wrapper (`rtl/network/mesh_ni_top.sv`) & 11. Configuration Matrix

- Instantiates `mesh_top #(.MULTI_FLIT_ENABLE(1'b1))` and `MESH_WIDTH * MESH_HEIGHT` `flexnoc_ni` instances (`NODE_ID = y * MESH_WIDTH + x`), enforcing `MESH_WIDTH >= 2 && MESH_HEIGHT >= 2` (`F-C5P-01`).
- **Readiness Signals:** `mesh_ready = rst_n && (&r_router_ready_all)` (M4 quiescence); `system_quiescent = mesh_ready && (&ni_ready)` (diagnostic-only, never gates `tx_req_ready`); `system_init_done` latches `1` on cycle 2 post-reset and stays `1` during active traffic; `tx_req_ready[n]` admits local requests independently even when `system_quiescent == 0`.

| Configuration | Functional Verification | Multi-Seed | Elaboration & Lint | Synthesis | Independent Review |
|---|---|---|---|---|---|
| `2x2` | `tb_system_2x2_v03` (`3811/3811`) | Fixed `0xc5b22026` | `iverilog` + Verilator (`0` warn) | `7,389` cells / `6,837` reg bits | `2522b72`, `832d4be`, `3829ad1`, `7af50ca` |
| `4x4` | `tb_system_4x4_v03` (`40340/40340`) | 3 seeds (`c5c42026`, `11223344`, `deadbeef`) | `iverilog` + Verilator (`0` warn) | `29,541` cells / `27,345` reg bits | `2522b72`, `ae822df`, `7af50ca` |
| `3x2` | Not functionally verified | N/A | `iverilog` + Verilator (`0` warn) | `11,081` cells / `10,255` reg bits | `2522b72`, `7af50ca` (structural only) |

---

## 12. Production & 13. Verification / Automation Inventory

- **New Production RTL (4):** `rtl/ni/tx_pkt_buffer.sv` (`fa197bc`), `rtl/ni/tx_skid_buffer.sv` (`541faed`), `rtl/ni/flexnoc_ni.sv` (`c55a310`, `a9c4077`), `rtl/network/mesh_ni_top.sv` (`5fdfa51`).
- **Frozen M1–M4 RTL Dependencies (9):** `flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv`, `ingress_port_controller.sv`, `crossbar_switch.sv`, `flexnoc_router.sv`, `mesh_top.sv`.
- **M5 SystemVerilog Testbenches (6):** `tb_tx_pkt_buffer.sv`, `tb_tx_skid_buffer.sv`, `tb_flexnoc_ni_tx.sv`, `tb_flexnoc_ni_rx.sv`, `tb_system_2x2_v03.sv`, `tb_system_4x4_v03.sv`.
- **Automation & Config:** `scripts/run_regression.py`, `scripts/run_lint.py`, `scripts/run_synthesis.py`, `tests/test_run_experiments.py` (`34`), `tests/test_run_regression_and_lint.py` (`17`), `tests/test_run_synthesis.py` (`15`), `Makefile`, `.github/workflows/ci.yml`, `.gitignore` (`results/synthesis/` ignored; `results/synthesis_summary.json` historical preserved).

---

## 14. Final Requirement Traceability & 15. Verification-Plan Reconciliation

- **Core Architecture & Interface Requirements:** `F-01`/`TC-NI-02,05,08,10` (RX cut-through, `VERIFIED`), `F-02`/`F-R2-03`/`TC-NI-13..15` (tri-tier readiness, `VERIFIED`), `F-04`/`TC-NI-26` (local `tx_done` vs remote `rx_last`, `VERIFIED`), `F-R2-01`/`F-R3-01`/`TC-NI-01,07,19..22,31,33` (store-and-forward TX, watchdog priority, local `TX_ABORT`, `VERIFIED`), `F-R2-02`/`TC-NI-03` (14-bit `FLIT_SINGLE`, `VERIFIED`), `F-R2-04`/`TC-NI-27,28,32` (2-entry skid, `VERIFIED`), `F-R2-05`/`TC-NI-29` (RX FIFO `2'b11`, `VERIFIED`), `SYS-2X2`/`SYS-4X4`/`TC-NI-16,30,34` (`VERIFIED`), `F-R3-02` (clean Verilator/Yosys lint & structural checks, `VERIFIED`), `F-R3-03` (generic RTLIL + width-aware register-bit accounting, `VERIFIED` for generic RTLIL; physical FPGA PPA not in scope).
- **Coverage Caveats Preserved:** No formal equivalence/model-checking proofs or line/branch code-coverage percentages are claimed. Unit reset gaps (`F-C3-01` `TX_INJECT`, `F-C4-02` `RX_STREAM_TAIL`/`RX_ERROR`) and `F-C4-01` (`wire_len==0` corrupted HEAD) remain non-blocking `OPEN` items (`PARTIALLY VERIFIED` for those specific unit-level fault/reset sub-cases, while system-level reset is verified in C5-B/C5-C).

---

## 16–19. Unit, C5-B, C5-C, & Cumulative Verification Accounting

| Group / Suite | Seed | Passing Check Evaluations | Scope / Notes |
|---|---|---:|---|
| C1 (`tb_tx_pkt_buffer`) | `0xc1012026` | `14633` | Boundary, flush, overflow/underflow, random |
| C2 (`tb_tx_skid_buffer`) | `0xc2022026` | `13379` | 0->1->2->1->0, 1 flit/cyc push+pop, random |
| C3 (`tb_flexnoc_ni_tx`) | `0xc3012026` | `2579` | `T01`–`T14` including `F-R3-01` boundary race |
| C4 (`tb_flexnoc_ni_rx`) | `0xc4032026` | `3600` | Cut-through $L=1..16$, backpressure, anomalies |
| **C1–C4 Unit Subtotal** | — | **`34191`** | Independent reviews `9cd3aca`..`c315ae5` |
| **C5-B (`tb_system_2x2_v03`)** | `0xc5b22026` | **`3811`** | 12 directed pairs + loopback, $L=1..16$, XY, `121` post-reset pkts (`1,023` flits); trace `0->3` $L=8$: HEAD `690`, `rx_rsp` `691`, `tx_done` `695`, TAIL `697`, `rx_last` `698` |
| C5-C (`tb_system_4x4_v03`) | `0xc5c42026` | `13043` | `831` pkts (`318` dir + `1` rec + `512` rand), `4,804` flits |
| C5-C (`tb_system_4x4_v03`) | `0x11223344` | `13847` | `831` pkts (`318` dir + `1` rec + `512` rand), `5,031` flits |
| C5-C (`tb_system_4x4_v03`) | `0xdeadbeef` | `13450` | `831` pkts (`318` dir + `1` rec + `512` rand), `5,017` flits |
| **C5-C 3-Seed Subtotal** | — | **`40340`** | `2,493` delivered pkts (`954` dir + `3` rec + `1,536` rand), `14,852` flits |
| **Total M5 Check Evaluations** | — | **`78342`** | Separate from **M1–M4 legacy (`8/8` suites)** |

---

## 20–22. Reliability, Negative Controls, Regression, & Lint Infrastructure

- **Negative Controls:**
  - *Phase 5A (`tb_system_2x2_v03`):* Pre-hardening `$finish(1)` returned `vvp` exit `0`; hardened `$fatal(1, ...)` returned `vvp` exit `1` on `NC-1`..`NC-4` (payload, drain, dest, watchdog).
  - *Phase 5B (`run_regression.py`):* Hardened C5-B negative control returned runner exit `1` (`F-C5B-01` resolved); real C1 FWFT mismatch returned raw `vvp` exit `0` without `[ALL TESTS PASSED]`, causing runner to fail with exit `1` (`F-P5B-01` mitigated).
  - *C5-C:* `NC-1`..`NC-4` returned raw `vvp` exit `1`.
  - *Phase 5C (`run_synthesis.py`):* `NC-SYN-1`..`NC-SYN-5` verified hierarchy failure, JSON/width/latch rejection, `56`-bit / `48`-bit known-reference totals, and stale-artifact deletion.
- **Regression (`python scripts/run_regression.py all`):** **14/14 logical suites**, **16/16 simulation executions** (8 legacy + 5 single-seed M5 + 3 C5-C seeds), exit `0`.
- **Lint (`python scripts/run_lint.py`):** **5/5 configurations** (`mesh_top`, `flexnoc_ni`, `mesh_ni_top_2x2`, `mesh_ni_top_4x4`, `mesh_ni_top_3x2`), `--lint-only -Wall -Wno-DECLFILENAME -Irtl/common`, zero warnings/errors, exit `0`.

---

## 23–28. Synthesis Methodology, Measured Resources, Scaling, Flattened Observations, & Latency

- **Methodology (`Yosys 0.70+219`, `proc; opt; check -assert`):** `read_verilog -sv -defer -Irtl/common` -> `hierarchy -check -top <top> [-chparam ...]` -> `proc` -> `opt` -> `check -assert` -> `stat -json` + `write_json` recursive width-aware accounting (`F-C5D-02`, `F-R3-03` resolved). `num_memories=0` across all 11 targets because arrays lower to `$dffe` registers.

| Target | Generic Cells | SeqInst | Register Bits |
|---|---:|---:|---:|
| `input_fifo` | `36` | `7` | `135` |
| `round_robin_arbiter` | `24` | `1` | `3` |
| `flexnoc_router` | `517` | `40` | `690` |
| `mesh_2x2` | `2082` | `160` | `2760` |
| `mesh_4x4` | `8322` | `640` | `11040` |
| `tx_pkt_buffer` | `93` | `19` | `525` |
| `tx_skid_buffer` | `23` | `5` | `68` |
| `flexnoc_ni` | `379` | `44` | `784` |
| `mesh_ni_top_2x2` | `7389` | `557` | `6837` |
| `mesh_ni_top_4x4` | `29541` | `2225` | `27345` |
| `mesh_ni_top_3x2` | `11081` | `835` | `10255` |

- **Standalone NI Reconciliation:** `784` measured bits (`704 $dffe + 77 $adffe + 3 $adff`: `525` pkt buf + `68` skid + `135` RX FIFO + `56` top control) vs `794` analytical (`-10` bits / `-1.26%` from actual RTL control encoding).
- **Empirical Scaling (`N in {4, 6, 16}`):** `generic_cells = 1846*N + 5`, `sequential_instances = 139*N + 1`, `register_bits = 1709*N + 1` (`1,709 = 925` router + `784` NI, plus `1` `system_init_done` bit).
- **Independent Flattened Observations (`flatten; opt`):** `2x2` = `5,541` bits (`-1,296 = 8 * 162` perimeter-port bits pruned); `4x4` = `24,753` bits (`-2,592 = 16 * 162` perimeter-port bits pruned). Separate from canonical hierarchical baseline.
- **Latency Observations (Simulation Only, Non-PPA):** `2x2` (`0->3`, $H=2, L=8$) = `20` cycles (`avg 27`); `4x4` (`0->15`, $H=6, L=8$) = `31` cycles (`avg 44-47`). Hardware Fmax, timing closure, and power are unmeasured.

---

## 29–32. Python Automation, Makefile/CI, Clean-Workspace Reproducibility, & Historical Evidence

- **Python Tests (`python -m unittest discover -s tests -v`):** **`66/66`** (`34` `test_run_experiments.py` + `17` `test_run_regression_and_lint.py` + `15` `test_run_synthesis.py`).
- **Makefile:** `lint`, `test-python`, `test`, `synth`, `validate` (`lint test-python test synth`), `clean`, `benchmark`.
- **CI (`.github/workflows/ci.yml`, `timeout-minutes: 15`):** 9 steps including `Run Python Automation Unit Tests`, `Run RTL Lint Checks`, `Run Automated Regression Suite`, `Run Yosys Synthesis Verification`, and `Run Performance Benchmark Sweeps` (static YAML validated).
- **Fresh Clean-Workspace Validation (`414d9e0`, isolated `git worktree`, `36s`):** `BEFORE_STATUS_EMPTY=True`, `MAKE_VALIDATE_EXIT=0`, `AFTER_STATUS_EMPTY=True`, historical `results/synthesis_summary.json` SHA256 unchanged (`73e7a633c0ba5e05c1934cbee7e4a30f88195117cd014359380f9fe7163c3548`), current summary written to `results/synthesis/synthesis_summary.json` (`results/synthesis/` ignored).

---

## 33. Complete Findings Register

| ID | Origin | Sev | Disposition | Notes |
|---|---|---|---|---|
| `F-R3-01` | M5 Rev 3 | LOW | **RESOLVED** | `tx_data_fire` prioritized over watchdog in `flexnoc_ni.sv` |
| `F-R3-02` | M5 Rev 3 | LOW | **RESOLVED** | Verilator `--lint-only -Wall` + Yosys `check -assert` 0 errors |
| `F-R3-03` | M5 Rev 3 | LOW | **RESOLVED** | Generic RTLIL + width-aware register-bit accounting (`784`, `6837`, `27345`) |
| `F-C1-01` | C1 Rev | LOW | **OPEN** | Unit TB simultaneous `flush+push+pop` omitted (RTL handles it) |
| `F-C1-02` | C1 Rev | INFO | **ACCEPTED LIMITATION** | `initial` `$fatal` ignored by Yosys |
| `F-C2-01` | C2 Rev | INFO | **ACCEPTED LIMITATION** | `sb_active` gated during `apply_reset()` |
| `F-C3-01` | C3 Rev | LOW | **OPEN** | Unit `TX_INJECT` reset omitted (covered at sys level in C5-B/C) |
| `F-C3-02` | C3 Rev | INFO | **ACCEPTED LIMITATION** | `ENDPOINT_HANG_TIMEOUT + 1` idle posedges |
| `F-C4-01` | C4 Rev | LOW | **OPEN** | Corrupted `FLIT_HEAD` with `wire_len==0` RX guard |
| `F-C4-02` | C4 Rev | LOW | **OPEN** | Unit `RX_STREAM_TAIL`/`RX_ERROR` reset omitted |
| `F-C4-03` | C4 Rev | INFO | **ACCEPTED LIMITATION** | Direct bit-slicing for Yosys `AST_AUTOWIRE` |
| `F-C5P-01` | C5 Plan | LOW | **RESOLVED** | `MESH_WIDTH>=2 && MESH_HEIGHT>=2` in `mesh_ni_top.sv` |
| `F-C5P-02` | C5 Plan | LOW | **RESOLVED** | Controlled `force`/`release` in C5-B/C5-C |
| `F-C5A-01` | C5-A Rev | INFO | **ACCEPTED LIMITATION** | Canonical 2-bit coordinates ($\le 4\times 4$) |
| `F-C5B-01` | C5-B Rev | LOW | **RESOLVED** | `$fatal(1, ...)` in Phase 5A + registered runner in Phase 5B |
| `F-C5B-02` | C5-B Rev | LOW | **OPEN** | Modulo-256 wrap remains in `tb_system_2x2_v03.sv` (fixed in C5-C) |
| `F-C5B-03` | C5-B Rev | INFO | **OPEN** | Fixed seed in `tb_system_2x2_v03.sv` (fixed in C5-C) |
| `F-C5C-01` | C5-C Rev | INFO | **ACCEPTED LIMITATION** | `cov_conc_cycles` counts `act_cnt >= 2` |
| `F-C5D-01` | C5-D Rev | INFO | **RESOLVED** | Design-review traceability preserved |
| `F-C5D-02` | C5-D Rev | LOW | **RESOLVED** | Structured `stat -json` + `write_json` in Phase 5C |
| `F-P5B-01` | P5B Impl | INFO | **MITIGATED** | Legacy `$finish(1)`/`$finish(2)` mitigated via `[ALL TESTS PASSED]` |
| `F-P5BR-01` | P5B Rev | INFO | **RESOLVED** | `os.pathsep` in `run_regression.py` & `run_lint.py` (Phase 5D) |
| `F-P5BR-02` | P5B Rev | INFO | **RESOLVED** | `test_lint_timeout_propagates_nonzero` (Phase 5D) |
| `F-P5CR-01` | P5C Rev | LOW | **RESOLVED** | `results/synthesis/` isolation + `.gitignore` (Phase 5D) |
| `F-P5CR-02` | P5C Rev | INFO | **RESOLVED** | `os.pathsep` in `run_synthesis.py` (Phase 5D) |

---

## 34. Known Limitations & 35. Hosted CI / Release-Readiness Boundary

- **Non-Goals / Unmeasured:** No formal verification, no code-coverage percentages, no physical FPGA LUT/FF/BRAM or ASIC area/Fmax/power measurements, no `1x1` wrapper support, no `> 4x4` coordinate support, and `3x2` is structurally verified only.
- **Hosted CI Status:** Hosted GitHub Actions execution on `ubuntu-latest` (including `apt-get` Yosys version compatibility and the extra `run_experiments.py` CI step) has **not** been executed locally and remains an explicit **release-readiness / Original C7 hosted-CI condition** upon push/PR.

---

## 36. Final Reproducibility Guide

```powershell
python scripts/check_environment.py
python scripts/run_regression.py tx_pkt_buffer
python scripts/run_regression.py system_4x4_v03
python scripts/run_regression.py all
python scripts/run_lint.py
python scripts/run_synthesis.py
python -m unittest discover -s tests -v
make validate
```
Expected `make validate` exit code: `0` (nonzero on any failure); outputs written to `results/` and `results/synthesis/` without modifying tracked `results/synthesis_summary.json`.

---

## 37–40. Acceptance Assessment, Recommended Review Scope, & Evidence Index

- **Overall Implementation Status:** **`IMPLEMENTATION COMPLETE WITH EXPLICIT CONDITIONS — INDEPENDENT M5 REVIEW PENDING`** (all local M5 RTL, verification, synthesis, and automation gates pass 100%; hosted GitHub Actions CI execution remains pending push/PR).
- **Recommended Independent M5 Completion Review Scope:** Verify Git ancestry (`414d9e0`), reconcile Original C1–C8 + Phase 5A–5D evidence, confirm `78,342` checks / `14/14` suites / `5/5` lint / `11/11` synth / `66/66` Python tests / clean-worktree `make validate`, confirm findings register accuracy, and authorize v0.3.0 release-readiness gating (subject to hosted CI execution).
