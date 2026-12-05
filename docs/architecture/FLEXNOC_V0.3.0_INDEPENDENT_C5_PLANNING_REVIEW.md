# FlexNoC v0.3.0 — Independent C5 Integration Planning Review

**Document ID:** `FLEXNOC-V0.3.0-IND-C5-PLAN-REV`
**Reviewed Branch:** `planning/v0.3.0-implementation-readiness`
**Reviewed HEAD:** `23e1ed492c508a68aff1df5f428cf7738220bf7a`
**Planning Commits:** `f1416b3` (impl plan), `08ec740` (commit plan), `1fbb761` (traceability), `23e1ed4` (verif plan)
**Reviewer:** Independent NoC Architect & RTL Integration Reviewer
**Recommendation:** **APPROVED WITH CONDITIONS** (**C5-A RTL Implementation Authorized**)

---

## 1. Executive Summary

An independent, read-only review was conducted on the C5 System-Level NI Integration Readiness package (`mesh_ni_top.sv` planning). The proposed integration boundary, `PORT_LOCAL` connectivity, `NODE_ID` coordinate mapping, tri-tier readiness logic, per-node error observability, and staged commit sequence align with the approved M5 architecture and frozen M4 `mesh_top.sv`.

Two **LOW** conditions are recorded (none blocking C5-A RTL start):
- **F-C5P-01 (LOW):** Empirical 1×1 elaboration confirms `iverilog` and `yosys` pass, while Verilator `--lint-only -Wall` fails on frozen `mesh_top.sv` lines 55–72 (`UNUSEDSIGNAL` on `[0:-1]` arrays). C5-A must explicitly set `MESH_WIDTH >= 2 && MESH_HEIGHT >= 2` or scope Verilator lint to $\ge 2\times 2$.
- **F-C5P-02 (LOW):** `SYS-2X2-ERR` in `C5_SYSTEM_VERIFICATION_PLAN.md` should clarify that RX anomalies inside `mesh_ni_top` cannot arise from legal `flexnoc_ni` TX traffic and require explicit fault-injection (`force` on `out_local_data` or hierarchical test) if tested at system level.

---

## 2. Git Baseline Evidence

| Check | Verified Value | Status |
|---|---|---|
| Branch | `planning/v0.3.0-implementation-readiness` | PASS |
| Reviewed HEAD | `23e1ed492c508a68aff1df5f428cf7738220bf7a` | PASS |
| Working tree | Clean (`git status --porcelain` empty) | PASS |
| Ancestry | `f1416b3` $\to$ `08ec740` $\to$ `1fbb761` $\to$ `23e1ed4` on top of `c315ae5` (C4 review) | PASS |
| Stable tags | `v0.1.0` (`8c6493b2...`), `v0.2.0` (`1d0cb0a7...`) unchanged | PASS |

---

## 3. Documents & RTL Inspected

- C5 Planning Package: `FLEXNOC_V0.3.0_C5_IMPLEMENTATION_PLAN.md`, `FLEXNOC_V0.3.0_C5_IMPLEMENTATION_COMMIT_PLAN.md`, `FLEXNOC_V0.3.0_C5_IMPLEMENTATION_TRACEABILITY.md`, `FLEXNOC_V0.3.0_C5_SYSTEM_VERIFICATION_PLAN.md`.
- M5 Architecture & Reviews: `FLEXNOC_V0.3.0_M5_NI_ARCHITECTURE.md`, `FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md`, `FLEXNOC_V0.3.0_M5_IMPLEMENTATION_PLAN.md`, `FLEXNOC_V0.3.0_M5_IMPLEMENTATION_COMMIT_PLAN.md`, `FLEXNOC_V0.3.0_M5_IMPLEMENTATION_TRACEABILITY.md`, `FLEXNOC_V0.3.0_INDEPENDENT_C3_REVIEW.md`, `FLEXNOC_V0.3.0_C4_IMPLEMENTATION_REPORT.md`, `FLEXNOC_V0.3.0_INDEPENDENT_C4_REVIEW.md`.
- RTL: `rtl/network/mesh_top.sv`, `rtl/ni/flexnoc_ni.sv`, `rtl/router/flexnoc_router.sv`, `rtl/common/flexnoc_pkg.sv`.

---

## 4. Integration Boundary Assessment

- `mesh_top.sv` remains **100% unmodified**, instantiated inside `mesh_ni_top.sv` with `.MULTI_FLIT_ENABLE(1'b1)`.
- Parameter set (`DATA_WIDTH`, `X_WIDTH`, `Y_WIDTH`, `FIFO_DEPTH`, `PKT_BUF_DEPTH`, `MESH_WIDTH`, `MESH_HEIGHT`, `HANG_TIMEOUT_CYCLES`, `ENDPOINT_HANG_TIMEOUT`) matches `mesh_top` and `flexnoc_ni` cleanly.
- Rectangular meshes (`MESH_WIDTH != MESH_HEIGHT`) are supported provided `MESH_WIDTH <= (1 << X_WIDTH)` and `MESH_HEIGHT <= (1 << Y_WIDTH)`.

---

## 5. Signal Mapping & Coordinate Assessment

- `NUM_NODES = MESH_WIDTH * MESH_HEIGHT`, `NODE_ID = (y * MESH_WIDTH) + x`, `NI_NODE_X = x`, `NI_NODE_Y = y` matches `mesh_top.sv:91` (`NODE_ID = (y * MESH_WIDTH) + x`) and `mesh_top.sv:208-209` (`ROUTER_X(x), ROUTER_Y(y)`).
- `PORT_LOCAL` connections match `mesh_top.sv:219-225` and `flexnoc_ni.sv:69-77`:
  - `flexnoc_ni.in_local_data/valid` $\to$ `mesh_top.in_local_data/valid[NODE_ID]`
  - `mesh_top.in_local_ready[NODE_ID]` $\to$ `flexnoc_ni.in_local_ready`
  - `mesh_top.out_local_data/valid[NODE_ID]` $\to$ `flexnoc_ni.out_local_data/valid`
  - `flexnoc_ni.out_local_ready` $\to$ `mesh_top.out_local_ready[NODE_ID]`
- Zero cardinal-port swaps; N/S/E/W links remain internal to `mesh_top`.

---

## 6. Mandatory 1×1 Elaboration Investigation

Executed directly against frozen `rtl/network/mesh_top.sv` with `MESH_WIDTH=1, MESH_HEIGHT=1`:

| Tool | Command Summary | Exit Code | Observation |
|---|---|---|---|
| `iverilog` | `iverilog -g2012 -Irtl/common -PMESH_WIDTH=1 -PMESH_HEIGHT=1 -s mesh_top ...` | `0` | Elaborates cleanly |
| `yosys` | `read_verilog -sv ...; chparam -set MESH_WIDTH 1 -set MESH_HEIGHT 1 mesh_top; hierarchy -check -top mesh_top; proc; opt; check -assert` | `0` | Elaborates cleanly; 0 problems |
| `verilator_bin` | `verilator_bin --lint-only -Wall -Wno-DECLFILENAME -GMESH_WIDTH=1 -GMESH_HEIGHT=1 --top-module mesh_top ...` | `1` | Fails with 12 `%Warning-UNUSEDSIGNAL` errors on `mesh_top.sv:55-72` (`ew_*`, `we_*`, `sn_*`, `ns_*` `[0:-1]` arrays) |

**Conclusion:** M5 architecture targets 2×2 and 4×4 `mesh_ni_top` (`M5_IMPLEMENTATION_PLAN.md` §4–5). Because `mesh_top.sv` is frozen M4 RTL, C5-A should either validate `MESH_WIDTH >= 2 && MESH_HEIGHT >= 2` in `mesh_ni_top` or document that 1×1 is supported in `iverilog`/`yosys` only and excluded from Verilator `-Wall` lint.

---

## 7. Reset & Readiness Assessment

- Verified `rtl/router/flexnoc_router.sv:306-313`: `router_ready` asserts immediately after `rst_n == 1` when all 5 FIFOs are empty, all 5 ORCs unlocked, and all 5 IPCs in `IPC_IDLE`.
- Verified `mesh_top.sv:83`: `mesh_ready = rst_n && (&r_router_ready_all)`.
- Verified `flexnoc_ni.sv`: `ni_ready = rst_n && (tx_state == TX_IDLE) && (rx_state == RX_IDLE) && pkt_buf_empty && !skid_valid && rx_fifo_empty`.
- Cycle 1 post-reset: `mesh_ready == 1` and `&ni_ready == 1`. Cycle 2 post-reset (`posedge clk`): `system_init_done` latches `1'b1` and persists across active traffic until `rst_n == 0`.
- `system_quiescent = mesh_ready && (&ni_ready)` is diagnostic-only and never gates `tx_req_ready`.

---

## 8. Concurrency & Quiescence Assessment

Each NI's `tx_req_ready[n]` depends solely on `system_init_done` and local TX state (`TX_IDLE`, `pkt_buf_empty`, `!skid_valid`). RX operates independently of TX. Multi-node simultaneous injection, simultaneous reception, and per-packet link arbitration in `mesh_top` proceed without global serialization.

---

## 9. Error Propagation Assessment

All 7 per-node diagnostic/completion signals (`tx_done`, `tx_error`, `rx_error`, `ni_status_framing_err`, `status_err`, `status_framing_err`, `status_hang_alert`) are exposed per-node indexed by `NODE_ID` without collapsing distinct endpoints. `tx_done` retains its C3 local `in_local` handoff semantics.

---

## 10. Commit & Verification Plan Assessment

Stage ordering (`C5-A` `mesh_ni_top.sv` $\to$ `C5-B` `tb_system_2x2_v03.sv` $\to$ `C5-C` `tb_system_4x4_v03.sv` $\to$ `C5-D` report) is sound and aligns with `M5_IMPLEMENTATION_COMMIT_PLAN.md` Gates 5–8. Verification matrix covers all required topologies, routes, lengths (`1, 2, 16`), contention, backpressure, active reset, latency ($H + 2L + 3$), and randomized traffic with independent per-node scoreboards.

---

## 11. C4 Finding Disposition

- `F-C4-01` (LOW), `F-C4-02` (LOW), and `F-C4-03` (INFO) are accurately tracked in `C5_IMPLEMENTATION_PLAN.md` §6 and remain non-blocking for C5-A.

---

## 12. Findings

| ID | Severity | File / Line | Contract | Description & Required Action |
|---|---|---|---|---|
| **F-C5P-01** | **LOW** | `FLEXNOC_V0.3.0_C5_IMPLEMENTATION_PLAN.md:78` | `M5_IMPLEMENTATION_PLAN.md` §4 | 1×1 `mesh_top.sv:55-72` triggers 12 Verilator `UNUSEDSIGNAL` warnings (`[0:-1]` arrays) while `iverilog`/`yosys` pass. In `C5-A`, enforce `MESH_WIDTH >= 2 && MESH_HEIGHT >= 2` or scope Verilator lint to $\ge 2\times 2$ without modifying `mesh_top.sv`. |
| **F-C5P-02** | **LOW** | `FLEXNOC_V0.3.0_C5_SYSTEM_VERIFICATION_PLAN.md:32` | `M5_VERIFICATION_PLAN.md` | `SYS-2X2-ERR` references RX anomalies inside `mesh_ni_top`, which cannot arise from legal `flexnoc_ni` TX traffic. Clarify in `tb_system_2x2_v03.sv` that RX-side system error propagation uses explicit fault injection (`force` on `out_local_data`) or relies on C4 unit evidence. |

---

## 13. Final Recommendation & C5-A Authorization

**APPROVED WITH CONDITIONS** — Conditions `F-C5P-01` and `F-C5P-02` are non-blocking and resolved during `C5-A`/`C5-B` implementation.

**C5-A (`rtl/network/mesh_ni_top.sv`) RTL implementation is authorized to begin.**
