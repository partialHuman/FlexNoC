# FlexNoC v0.3.0 — Network Interface Design Review & Consistency Audit
## Milestone M5: Architectural Tradeoffs, Resource Modeling & Cross-Milestone Consistency

**Document Version:** 1.2.0 (Second Remediation — F-R2-01 through F-R2-06)  
**Status:** Design Review & Remediation Audit  
**Date:** 2026-12-03  
**Target Milestone:** M5 Second Architecture Remediation  

---

### 1. Executive Summary & Remediation Objectives

This document provides the architectural tradeoff analysis, cycle-level timing derivation, analytical resource accounting, and cross-milestone consistency audit for the remediated **FlexNoC v0.3.0 Network Interface (`flexnoc_ni`)**, resolving all six findings from the second independent review (`F-R2-01` through `F-R2-06`):

1. **F-R2-01 (Store-and-Forward TX Admission & Local Abort):** Replaces unsafe emergency `FLIT_TAIL` injection with a 16-flit TX packet admission buffer (`TX_COLLECT` $\to$ `TX_INJECT`). Incomplete endpoint transactions abort locally (`TX_ABORT`, `tx_error = 1`) with **zero flits** ever entering the mesh.
2. **F-R2-02 (`FLIT_SINGLE` 14-Bit Symmetry):** Widens `tx_head_payload` and `rx_head_payload` to 14 bits (`[13:0]`), preserving all 14 bits of `SINGLE_PAYLOAD_WIDTH` while zero-padding bits `[13:10]` on multi-flit `FLIT_HEAD`.
3. **F-R2-03 (Readiness Ownership & `!skid_valid`):** Assigns `system_init_done` and `system_quiescent` exclusively to the system wrapper (`mesh_ni_top`), and includes `!skid_valid` in `ni_ready[n]` and `tx_req_ready[n]`.
4. **F-R2-04 (2-Entry Registered TX Skid Buffer):** Replaces the 1-entry skid buffer with a 2-entry registered skid buffer (`68` FFs analytical), achieving 1 flit/cycle sustained throughput with zero combinational `in_local_ready` path.
5. **F-R2-05 (RX FIFO Simultaneous Push/Pop Occupancy):** Aligns steady-state RX `input_fifo` occupancy diagrams (`fifo_count = 1` on `2'b11`) with `rtl/fifo/input_fifo.sv`.
6. **F-R2-06 (Resource Accounting Correction):** Corrects `input_fifo` (`DEPTH=4`) FF count to `135` FFs (`128` data + `7` pointer/count FFs) and accounts for the 2-entry skid buffer and 16-flit TX packet buffer as analytical estimates.

---

### 2. Architectural Tradeoffs & Remediation Decisions

#### 2.1 TX Admission & Abort Recovery: Store-and-Forward TX vs. Emergency `FLIT_TAIL` (F-R2-01)
- **Emergency `FLIT_TAIL` under VCT TX (REJECTED):** Canonical `flexnoc_pkg.sv` `FLIT_TAIL` has no abort bit. Injecting an emergency `FLIT_TAIL` after an endpoint stall in `TX_TAIL` produces a framing-valid packet that the destination NI accepts as valid (`rx_error = 0`), silently fabricating payload.
- **1-Bit `abort` Sideband in Router/Mesh (REJECTED):** Requires modifying frozen M1–M4 RTL (`input_fifo`, `crossbar_switch`, `ingress_port_controller`, `flexnoc_router`, `mesh_top`).
- **Store-and-Forward TX Admission + Local Abort (SELECTED):**
  - The NI buffers all $L$ flits in `TX_PKT_BUF` (`TX_COLLECT`) before injecting `FLIT_HEAD` (`TX_INJECT`).
  - Endpoint stalls during `TX_COLLECT` trigger `TX_ABORT` after `ENDPOINT_HANG_TIMEOUT = 500` cycles, flushing `TX_PKT_BUF` locally and asserting `tx_error = 1` with **zero mesh reservations acquired**.
  - Once in `TX_INJECT`, the NI streams the complete, verified packet autonomously; `in_local_valid` and `in_local_data` (including the real `FLIT_TAIL`) obey strict ready/valid stability under downstream backpressure.

#### 2.2 Egress Reassembly: Cut-Through RX Streaming (Preserved from F-01)
- Because `TX_INJECT` only injects complete, well-formed packets, the RX path continues to use **Pipelined Cut-Through Streaming** (`RX_DELIVER_HEAD` $\to$ `RX_STREAM_BODY` $\to$ `RX_STREAM_TAIL`) with a 4-flit `input_fifo.sv` elastic buffer.

#### 2.3 TX Injection Buffering: 2-Entry Registered Skid Buffer (F-R2-04)
- A 1-entry skid without combinational bypass halves throughput; with bypass it creates a combinational `in_local_ready -> tx_inject_ready` path.
- **Selected:** A **2-entry registered skid buffer** (`wr_ptr` 1 FF, `rd_ptr` 1 FF, `skid_count` 2 FFs, 2 × 32-bit registers). Simultaneous push and pop keeps `skid_count = 1`, delivering 1 flit/cycle with zero combinational ready loops.

---

### 3. Detailed Cycle-Level Analysis of Critical Scenarios

#### Scenario 1: 16-Flit Packet RX Streaming (Endpoint Continuously Ready — F-R2-05)
- **Cycle 1:** `FLIT_HEAD` pushed into RX `input_fifo.sv` (`fifo_count` becomes `1`).
- **Cycles 2–16:** Simultaneous pop of $F_{k-1}$ (`rx_rsp_fire` on Cycle 2, `rx_data_fire` on Cycles 3–16) and push of $F_k$ (`2'b11` in `input_fifo.sv`). `fifo_count` remains **`1`** throughout steady-state streaming (`0, 1, 1, ..., 1, 0`).
- **Cycle 17:** `FLIT_TAIL` popped with `rx_last = 1` and no push (`fifo_count` becomes `0`). Deadlock is structurally impossible.

#### Scenario 2: 16-Flit Packet RX with Endpoint Stalls
- Endpoint stalls (`rx_data_ready = 0`) for 4 cycles $\to$ `input_fifo` fills `1 -> 2 -> 3 -> 4` $\to$ `full = 1` drives `out_local_ready = 0` to router $\to$ upstream wormhole freezes without loss $\to$ endpoint resumes $\to$ FIFO drains cleanly.

#### Scenario 3: Endpoint Stall During `TX_COLLECT` & Local `TX_ABORT` (F-R2-01)
- Endpoint accepts `tx_req` and sends `BODY_1`, then stalls (`tx_data_valid = 0`) for `ENDPOINT_HANG_TIMEOUT = 500` cycles (even if `in_local_ready == 0`).
- Cycle 503: Watchdog trips $\to$ `TX_ABORT` flushes `TX_PKT_BUF`, pulses `tx_error = 1`, returns to `TX_IDLE` on Cycle 504. **Zero flits entered the router; zero ORCs locked; zero fabricated `FLIT_TAIL`.**

#### Scenario 4: Real `FLIT_TAIL` Under Downstream Backpressure
- Packet in `TX_INJECT` reaches real `FLIT_TAIL`. Router deasserts `in_local_ready = 0`.
- NI holds `in_local_valid = 1` and `in_local_data = FLIT_TAIL` strictly stable until `in_local_ready == 1`. `tx_done` pulses for 1 cycle only upon `in_local_valid && in_local_ready`.

#### Scenario 5: Zero-Load End-to-End Latency Derivation (Store-and-Forward TX + Cut-Through RX)
Under Store-and-Forward TX Admission and Cut-Through RX Streaming:
- **TX Collection (`TX_COLLECT`):** $L$ cycles to accept `tx_req` and all $L-1$ `tx_data` flits into `TX_PKT_BUF`.
- **TX Skid + Router Ingress:** $1$ cycle (skid enqueue) $+ 1$ cycle (router `u_fifo_local` / IPC).
- **Mesh Traversal:** $H$ cycles ($1$ cycle per inter-router hop).
- **Router Egress + RX FIFO:** $1$ cycle (router egress into RX `input_fifo` FWFT).
- **RX Header & Remaining Flits:** $1$ cycle (`rx_rsp_fire`) $+ (L - 1)$ cycles (`rx_data_fire` for remaining flits).
- **Total Zero-Load Latency:**
  $$\text{Latency}_{\text{total}}(H, L) = H + 2L + 3 \quad \text{clock cycles}$$
  *(Note: The $+L$ term relative to unbuffered VCT reflects the Store-and-Forward TX packet collection stage required for deadlock-free local abort.)*

---

### 4. Analytical Resource Estimation (Corrected — F-R2-06)

> [!NOTE]
> All resource figures below are **analytical engineering estimates** derived from register widths. They are **not** measured Yosys, FPGA, or ASIC synthesis PPA results.

#### 4.1 Per-NI Register Breakdown (`flexnoc_ni`)
1. **RX Elastic `input_fifo.sv` (`DEPTH = 4`, `DATA_WIDTH = 32`):**
   - Data storage: $4 \times 32 = 128\text{ FFs}$
   - `wr_ptr` (`ADDR_WIDTH = 2`): $2\text{ FFs}$
   - `rd_ptr` (`ADDR_WIDTH = 2`): $2\text{ FFs}$
   - `fifo_count` (`COUNT_WIDTH = 3`): $3\text{ FFs}$
   - **RX FIFO Subtotal:** **135 FFs** (corrected from 134 FFs).
2. **TX 2-Entry Registered Skid Buffer (`DEPTH = 2`, `DATA_WIDTH = 32`):**
   - Data storage: $2 \times 32 = 64\text{ FFs}$
   - Control (`wr_ptr` 1 + `rd_ptr` 1 + `skid_count` 2): $4\text{ FFs}$
   - **TX Skid Subtotal:** **68 FFs**.
3. **TX Packet Admission Buffer (`DEPTH = 16`, `DATA_WIDTH = 32`):**
   - Data storage: $16 \times 32 = 512\text{ FFs}$ (or `0 FFs` if mapped to FPGA LUTRAM/distributed RAM)
   - Control (`wr_ptr` 4 + `rd_ptr` 4 + `buf_count` 5): $13\text{ FFs}$
   - **TX Packet Buffer Subtotal:** **525 FFs** (register-based) / **13 FFs** (LUTRAM-based).
4. **TX FSM, Metadata & Watchdog:**
   - TX FSM (`3`) + metadata (`dx` 2, `dy` 2, `pid` 8, `len` 5, `idx` 5 = `22`) + `tx_done`/`tx_error` (`2`) + watchdog (`9`) = **36 FFs**.
5. **RX FSM & Metadata:**
   - RX FSM (`3`) + metadata (`sx` 2, `sy` 2, `pid` 8, `len` 5, `idx` 5 = `22`) + `rx_error`/`status_framing_err` (`5`) = **30 FFs**.

#### 4.2 System-Level Analytical Projections

| Configuration | NI Count | Estimated FFs (All-FF TX Buf) | Estimated FFs (LUTRAM TX Buf) | Estimated LUTs |
|---|:---:|:---:|:---:|:---:|
| **Single NI (`flexnoc_ni`)** | 1 | 794 FFs | 282 FFs | ~240 LUTs |
| **2×2 Mesh System** | 4 | 3,176 FFs | 1,128 FFs | ~960 LUTs |
| **4×4 Mesh System** | 16 | 12,704 FFs | 4,512 FFs | ~3,840 LUTs |

---

### 5. Cross-Milestone Consistency Confirmation

| Milestone | Approved Principle | Remediated M5 Alignment | Status |
|---|---|---|:---:|
| **M0** | Latency-insensitive ready/valid handshakes. | Strictly preserved on endpoint, skid, and router ports. | **COMPLIANT** |
| **M1** | 32-bit flits, canonical framing, `SINGLE_PAYLOAD_WIDTH = 14`. | Full 14-bit `FLIT_SINGLE` symmetry; zero stolen bits. | **COMPLIANT** |
| **M2** | ORC locks on `FLIT_HEAD`, unlocks on real `FLIT_TAIL`. | Only complete packets with real `FLIT_TAIL` enter mesh. | **COMPLIANT** |
| **M3** | IPC routes XY; detects ANOM-01..09. | Zero artificial `ANOM-01` triggered by NI timeouts. | **COMPLIANT** |
| **M4** | `mesh_ready` reset aggregation untouched. | Preserved as Tier 1; `system_init_done` & `system_quiescent` in `mesh_ni_top`. | **COMPLIANT** |

---

### 6. Final Recommendation

### **RECOMMENDATION: READY FOR THIRD INDEPENDENT M5 ARCHITECTURE REVIEW**

All findings from the second independent review (`F-R2-01` through `F-R2-06`) have been resolved with internally consistent specifications, cycle-level derivations, and a 30-scenario verification plan.
