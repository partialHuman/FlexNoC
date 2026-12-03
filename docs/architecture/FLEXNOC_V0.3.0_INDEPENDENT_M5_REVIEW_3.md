# FlexNoC v0.3.0 — Third Independent M5 Architecture Review
## Network Interface (NI) Architecture & System-Level Integration

**Review Date:** 2026-12-03  
**Target Repository:** `C:\Users\User\Documents\Projects\FlexNoC`  
**Branch:** `planning/v0.3.0-implementation-readiness`  
**Reviewed HEAD Commit:** `70d916051dccef23223f07dd9f95d135e9501ea2`  
**Second Independent Review Commit:** `f6533c96dd6e81f6ab4eb8d97daba6969e9bfe2f`  

---

### 1. Executive Summary

A third, adversarial, read-only architecture review was conducted on the remediated Milestone M5 documentation at `70d916051dccef23223f07dd9f95d135e9501ea2`.

All six findings from the second independent review (`F-R2-01` through `F-R2-06`) have been cleanly and coherently resolved across all four M5 architecture documents:
- **F-R2-01** is resolved by adopting **Store-and-Forward TX Admission (`TX_COLLECT` $\to$ `TX_INJECT`) with Local `TX_ABORT`**, eliminating emergency `FLIT_TAIL` fabrication and ensuring zero incomplete packets or ORC locks enter the mesh.
- **F-R2-02** is resolved by widening `tx_head_payload` and `rx_head_payload` to 14 bits (`[13:0]`), preserving `SINGLE_PAYLOAD_WIDTH = 14` symmetrically.
- **F-R2-03** is resolved by assigning `system_init_done` and `system_quiescent` to the system wrapper (`mesh_ni_top`) and including `!skid_valid` in `ni_ready[n]` and `tx_req_ready[n]`.
- **F-R2-04**, **F-R2-05**, and **F-R2-06** are resolved with a 2-entry registered TX skid buffer (`68` FFs), corrected `input_fifo.sv` `2'b11` steady-state occupancy (`1` flit), and corrected `135`-FF RX FIFO accounting.

### **FINAL RECOMMENDATION: `APPROVED WITH CONDITIONS`**

From an engineering perspective, the M5 architecture is **READY FOR M5 RTL IMPLEMENTATION** (subject to separate user authorization and the three minor non-blocking implementation conditions in Section 14).

---

### 2. Git Preflight & Reviewed HEAD

- **Branch:** `planning/v0.3.0-implementation-readiness` (Verified).
- **Reviewed HEAD:** `70d916051dccef23223f07dd9f95d135e9501ea2` (Verified).
- **Working Tree:** Clean (`git status --porcelain` empty).
- **Remediation Commits (`f6533c9..HEAD`):** `19b3add`, `9d4ed3f`, `bdb4e39`, `95e3f94`, `70d9160`.
- **Immutable Tags:** `v0.2.0` (`1d0cb0a777d638ac83e03d83a4dd565e3c050831`) and `v0.1.0` (`8c6493b2c1b379ef39b078794e297e339b1717ea`) unchanged.

---

### 3. Scope & Methodology

Read-only inspection of:
- `FLEXNOC_V0.3.0_M5_NI_ARCHITECTURE.md` (v1.2.0)
- `FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md` (v1.2.0)
- `FLEXNOC_V0.3.0_M5_VERIFICATION_PLAN.md` (v1.2.0)
- `FLEXNOC_V0.3.0_M5_DESIGN_REVIEW.md` (v1.2.0)
- Existing RTL (`flexnoc_pkg.sv`, `input_fifo.sv`, `ingress_port_controller.sv`, `output_reservation_controller.sv`).

---

### 4. Finding-by-Finding Disposition (`F-R2-01` through `F-R2-06`)

| ID | Disposition | Verification Evidence |
|:---:|:---:|---|
| **F-R2-01** | **RESOLVED** | Store-and-Forward TX (`TX_COLLECT` -> `TX_INJECT`) + local `TX_ABORT`; zero emergency `FLIT_TAIL` fabrication. |
| **F-R2-02** | **RESOLVED** | `tx_head_payload[13:0]` / `rx_head_payload[13:0]` preserve all 14 bits of `SINGLE_PAYLOAD_WIDTH`. |
| **F-R2-03** | **RESOLVED** | `system_init_done` & `system_quiescent` owned by `mesh_ni_top`; `ni_ready[n]` & `tx_req_ready[n]` include `!skid_valid`. |
| **F-R2-04** | **RESOLVED** | 2-entry registered TX skid buffer (`wr_ptr` 1, `rd_ptr` 1, `skid_count` 2, 2×32 data = `68` FFs); zero combinational ready path. |
| **F-R2-05** | **RESOLVED** | Steady-state RX `input_fifo.sv` count corrected to `0, 1, 1, ..., 1, 0` matching `2'b11` simultaneous push/pop. |
| **F-R2-06** | **RESOLVED** | `input_fifo.sv` (`DEPTH=4`) FF count corrected to `135` FFs (`128 + 2 + 2 + 3`). |

---

### 5. Store-and-Forward Packet Admission Analysis

1. **Buffer Interface:** `TX_PKT_BUF` (`DEPTH = 16`, `DATA_WIDTH = 32`) is written exclusively in `TX_IDLE`/`TX_COLLECT` and read exclusively in `TX_INJECT`, preventing concurrent read/write hazards.
2. **Lifecycle ($L=1..16$):** $L=1$ writes `FLIT_SINGLE` and enters `TX_INJECT`; $L \in [2,16]$ writes `FLIT_HEAD` at index 0, collects $L-1$ words in `TX_COLLECT`, and enters `TX_INJECT` only after the real `FLIT_TAIL` is stored.
3. **Overflow/Overwrite Protection:** `tx_req_ready` is `0` whenever `tx_state != TX_IDLE || !tx_pkt_buf_empty || skid_valid`; `tx_data_ready` is `0` outside `TX_COLLECT`. An endpoint cannot exceed $L$ or overwrite a packet in `TX_INJECT`.

---

### 6. Abort & Reset Analysis (Adversarial Cases)

- **Stall before first BODY / mid-BODY / before TAIL:** All occur in `TX_COLLECT`. `ENDPOINT_HANG_TIMEOUT = 500` transitions to `TX_ABORT`, asserts `tx_error = 1`, flushes `TX_PKT_BUF`, and returns to `TX_IDLE` with **0 flits injected** and **0 ORC locks**.
- **Router backpressure / real `FLIT_TAIL` stalled in `TX_INJECT`:** `ENDPOINT_HANG_TIMEOUT` is inactive in `TX_INJECT`; `in_local_valid` and `in_local_data` (including real `FLIT_TAIL`) remain stable until `in_local_ready == 1`. `tx_done` pulses 1 cycle only on final handshake fire.
- **Reset during `TX_COLLECT` / `TX_ABORT` / `TX_INJECT`:** `rst_n = 0` clears `TX_PKT_BUF`, 2-entry skid, watchdog, and returns to `TX_IDLE`.
- **Timeout vs. final handshake race:** Covered in `TC-NI-22`; RTL must explicitly prioritize `tx_data_fire` over `watchdog_timeout` on the boundary cycle (noted as **F-R3-01**).

---

### 7. Payload Mapping Analysis (F-R2-02)

`flexnoc_pkg.sv` defines `SINGLE_PAYLOAD_WIDTH = 14`, `HEAD_PAYLOAD_WIDTH = 10`, `STREAM_PAYLOAD_WIDTH = 22`. Widening `tx_head_payload` and `rx_head_payload` to `[13:0]` preserves all 14 bits for $L=1$ symmetrically, while $L \ge 2$ uses `[9:0]` with `{4'b0000, flit[9:0]}` zero-padding on RX and exact 32-bit reconstruction ($10 + 22 = 32$) for $L=2$.

---

### 8. Readiness Analysis (F-R2-03)

- `mesh_ready` (`mesh_top`): untouched M4 contract.
- `ni_ready[n]` (`flexnoc_ni[n]`): `rst_n && (tx_state == TX_IDLE) && (rx_state == RX_IDLE) && tx_pkt_buf_empty && !skid_valid && rx_fifo_empty`.
- `system_init_done` (`mesh_ni_top`): latches HIGH post-reset; stays `1'b1` during active traffic.
- `system_quiescent` (`mesh_ni_top`): diagnostic only; never gates `tx_req_ready[n]`.
- `tx_req_ready[n]` (`flexnoc_ni[n]`): local only; zero circular dependencies; concurrent multi-NI injection preserved.

---

### 9. Skid-Buffer Analysis (F-R2-04)

2-entry registered skid (`2 × 32` data = `64` FFs, `wr_ptr` 1 FF, `rd_ptr` 1 FF, `skid_count` 2 FFs = `68` FFs):
- `push_ready = (skid_count < 2'd2)`, `in_local_valid = (skid_count > 2'd0)` (purely registered; zero combinational `in_local_ready` path).
- Simultaneous push/pop keeps `skid_count = 1`, sustaining 1 flit/cycle into `flexnoc_router.u_fifo_local`.

---

### 10. FIFO Analysis (F-R2-05)

Verified against `rtl/fifo/input_fifo.sv`:
- `ADDR_WIDTH = 2`, `COUNT_WIDTH = 3`, FWFT `pop_data = mem[rd_ptr]`.
- Simultaneous `push_fire && pop_fire` (`2'b11`) increments both pointers and holds `fifo_count` unchanged (`0 -> 1 -> 1 ... -> 1 -> 0` for $L=16$ cut-through RX).
- Full (`fifo_count == 4`) deasserts `push_ready` (`out_local_ready = 0`); if `pop_fire` occurs while full (`2'b01`), `fifo_count` drops to `3` on the next posedge.

---

### 11. Resource Arithmetic (F-R2-06)

All figures are **analytical estimates** (not Yosys/FPGA PPA):
- RX `input_fifo`: `128 + 2 + 2 + 3 = 135` FFs.
- TX 2-entry skid: `64 + 1 + 1 + 2 = 68` FFs.
- TX packet buffer (`16×32`): `512 + 4 + 4 + 5 = 525` FFs (register-based) or `13` FFs (FPGA LUTRAM).
- TX FSM/meta/watchdog: `3 + 22 + 2 + 9 = 36` FFs; RX FSM/meta: `3 + 22 + 5 = 30` FFs.
- **Per-NI Total:** `135 + 68 + 525 + 36 + 30 = 794` FFs (`282` FFs with LUTRAM).
- **2×2 (4 NIs):** `3,176` FFs / `1,128` FFs; **4×4 (16 NIs):** `12,704` FFs / `4,512` FFs. Exact arithmetic. No system-wrapper FFs misattributed per NI.

---

### 12. Latency Derivation

`Latency_total(H, L) = H + 2L + 3` cycles (complete-packet delivery from `tx_req_fire` to `rx_last` handshake, assuming continuous `tx_data_valid = 1`, `rx_rsp_ready = 1`, `rx_data_ready = 1`, zero contention):
- $L$ cycles (`TX_COLLECT`, or $L=1$ in `TX_IDLE`) + `1` (skid) + `1` (router ingress) + $H$ (hops) + `1` (router egress into RX FWFT) + `1` (`rx_rsp_fire`) + $(L-1)$ (`rx_data_fire`) = $H + 2L + 3$. Valid for all $L \in [1, 16]$.

---

### 13. Verification Coverage Assessment

The 30-scenario matrix (`TC-NI-01` through `TC-NI-30`) covers all 17 newly mandated abort, backpressure, watchdog-race, `FLIT_SINGLE`, 2-entry skid, FIFO `2'b11`, and quiescence cases with explicit setups, stimuli, expected results, and SVA/scoreboard checks. Architecture-only plan; no tests executed yet.

---

### 14. New Findings (Non-Blocking)

| ID | Severity | Document & Section | Evidence & Technical Explanation | Implementation Impact | Required Correction | Blocks M5 RTL? |
|:---:|:---:|---|---|---|---|---|
| **F-R3-01** | **LOW** | `M5_NI_ARCHITECTURE.md` §3.3; `M5_VERIFICATION_PLAN.md` `TC-NI-22` | **Watchdog vs. Final Handshake Priority:** Spec must explicitly require `tx_data_fire` priority over `watchdog_timeout` if both occur on cycle `ENDPOINT_HANG_TIMEOUT`. | Prevents spurious abort on valid boundary cycle. | Implement `if (tx_data_fire) ... else if (watchdog_cnt == ENDPOINT_HANG_TIMEOUT)` in `flexnoc_ni.sv`. | **NO** |
| **F-R3-02** | **LOW** | `M5_INTERFACE_CONTRACTS.md` §5.3 (line 228) | **Cosmetic Timing Header:** Cycle label `505` remains on line 228 while diagram ends at `504`. | Cosmetic only. | Trim `505` during next doc edit. | **NO** |
| **F-R3-03** | **INFO** | `M5_DESIGN_REVIEW.md` §4.2 | **LUT Estimate Granularity:** `~240 LUTs` is an aggregate analytical estimate; actual LUT/LUTRAM PPA will be measured during M5/M7 Yosys synthesis. | None on architecture. | Verify via Yosys synthesis in M5/M7. | **NO** |

---

### 15. Explicit Implementation-Readiness Recommendation

### **RECOMMENDATION: `APPROVED WITH CONDITIONS`**

All blocking architectural defects (`F-R2-01` through `F-R2-06`) are resolved. Milestone **M5 RTL implementation is AUTHORIZED from an engineering perspective** (subject to separate user authorization and observing non-blocking condition `F-R3-01` during RTL coding).

---
*End of Third Independent M5 Architecture Review.*
