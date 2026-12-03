# FlexNoC v0.3.0 — Second Independent M5 Architecture Review
## Network Interface (NI) Architecture & System-Level Integration

**Review Date:** 2026-12-03  
**Target Repository:** `C:\Users\User\Documents\Projects\FlexNoC`  
**Branch:** `planning/v0.3.0-implementation-readiness`  
**Reviewed HEAD Commit:** `e6fda9463855411be4b697f4d7e04d3265bcb96c`  
**Previous Independent Review Commit:** `92e1b7b7f2ed890f71962e758a037d9ff052f4aa`  
**Parent M4 Independent Approval Commit:** `5900b482a1476b075f980f709bad97ff03299fdf`  

---

### 1. Executive Summary

A second independent technical architecture review was performed on the remediated Milestone M5 documentation at frozen HEAD `e6fda9463855411be4b697f4d7e04d3265bcb96c`.

The remediation successfully resolved both blocking HIGH-severity findings from the first independent review:
- **F-01 (Receive Path Deadlock):** Resolved by replacing store-and-forward RX reassembly with pipelined cut-through RX streaming (`RX_DELIVER_HEAD`, `RX_STREAM_BODY`, `RX_STREAM_TAIL`), using the 4-flit `input_fifo` strictly as an elastic buffer.
- **F-02 (Global Quiescence vs. Initialization Readiness):** Resolved by splitting readiness into M4 `mesh_ready` (preserved), latched `system_init_done`, diagnostic `system_quiescent`, and local `tx_req_ready[n]`.

However, an adversarial audit of the newly introduced **Emergency `FLIT_TAIL` (F-03)** mechanism, the RX interface widths, and port-level boundaries identified **1 HIGH-severity defect** and **2 MEDIUM-severity defects**:
1. **F-R2-01 (HIGH):** The `TX_ERROR` emergency `FLIT_TAIL` mechanism (a) does not wait for `in_local_ready` handshake acceptance before returning to `TX_IDLE` in the timing specification, and (b) produces a framing-valid `FLIT_TAIL` with no abort/poison indicator when stalling in `TX_TAIL`, causing the destination NI to silently accept fabricated payload data as a valid packet (`rx_error = 0`).
2. **F-R2-02 (MEDIUM):** `FLIT_SINGLE` carries a 14-bit payload (`flexnoc_pkg::SINGLE_PAYLOAD_WIDTH = 14`), but `rx_head_payload` is only 10 bits wide and `rx_data` is unused in `RX_DELIVER_SINGLE`, leaving bits `[13:10]` unmapped on RX.
3. **F-R2-03 (MEDIUM):** `system_quiescent` is listed as an output port of individual `flexnoc_ni` instances in `M5_INTERFACE_CONTRACTS.md` §2.7, even though it is a system-wide aggregation signal; additionally, `ni_ready` must include `!skid_valid`.

### **FINAL VERDICT: CHANGES REQUIRED**

From an engineering perspective, M5 RTL implementation is **NOT AUTHORIZED** until **F-R2-01** (Emergency `FLIT_TAIL` backpressure handshake and silent-truncation/abort semantics) is resolved in the architecture specifications.

---

### 2. Reviewed HEAD & Preflight Verification

- **Active Branch:** `planning/v0.3.0-implementation-readiness` (Exact match).
- **Reviewed HEAD:** `e6fda9463855411be4b697f4d7e04d3265bcb96c` (Exact match).
- **Working Tree:** Clean (`git status --porcelain` empty).
- **Ancestry:** Both M4 approval (`5900b482`) and M5 first review (`92e1b7b7`) are verified ancestors of `HEAD`.
- **Immutable Release Tags:**
  - `v0.2.0^{commit}` = `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (Unchanged).
  - `v0.1.0^{commit}` = `8c6493b2c1b379ef39b078794e297e339b1717ea` (Unchanged).

---

### 3. Remediation Diff Audit

Inspected `git log --oneline 92e1b7b..HEAD` and `git diff --stat 92e1b7b..HEAD`:
1. `56aa822` — `docs(arch): remediate F-01 cut-through RX and F-02 system readiness architecture` (`M5_NI_ARCHITECTURE.md`, 455 lines changed).
2. `529422f` — `docs(arch): update interface contracts, endpoint watchdog and completion semantics` (`M5_INTERFACE_CONTRACTS.md`, 256 lines changed).
3. `e8669b5` — `docs(arch): expand verification plan for cut-through streaming and readiness signals` (`M5_VERIFICATION_PLAN.md`, 222 lines changed).
4. `e6fda94` — `docs(arch): update design review with cycle-level analysis and consistency audit` (`M5_DESIGN_REVIEW.md`, 234 lines changed).

No RTL, testbench, or M0–M4 files were modified. Original `FLEXNOC_V0.3.0_INDEPENDENT_M5_REVIEW.md` remains untouched.

---

### 4. F-01 through F-06 Reassessment

| Prior ID | Original Severity | Remediation Summary | Second Review Disposition |
|:---:|:---:|---|---|:---:|
| **F-01** | HIGH | Replaced store-and-forward RX with cut-through streaming (`RX_DELIVER_HEAD` / `RX_STREAM_BODY` / `RX_STREAM_TAIL`). | **RESOLVED** (minor diagram occupancy note F-R2-05, `FLIT_SINGLE` width note F-R2-02) |
| **F-02** | HIGH | Introduced latched `system_init_done`, diagnostic `system_quiescent`, and local `tx_req_ready[n]`. | **RESOLVED** (`system_quiescent` port placement note F-R2-03) |
| **F-03** | MEDIUM | Added `ENDPOINT_HANG_TIMEOUT = 500` and Emergency `FLIT_TAIL` injection in `TX_ERROR`. | **UNSAFE / REOPENED as F-R2-01 (HIGH)** |
| **F-04** | MEDIUM | Clarified `tx_done` as local router handoff completion; end-to-end requires application response. | **RESOLVED** |
| **F-05** | LOW | Replaced Depth-4 TX FIFO with 1-stage registered skid buffer. | **RESOLVED** (skid throughput/bypass tradeoff noted as F-R2-04) |
| **F-06** | INFO | Documented $L=2$ 32-bit word mapping ($10 + 22 = 32$ bits across 2 flits) and zero-padding. | **RESOLVED** |

---

### 5. Emergency TAIL Safety Analysis (F-03 Adversarial Audit)

Cross-checking `M5_NI_ARCHITECTURE.md` §3.3 and `M5_INTERFACE_CONTRACTS.md` §5.3 against `rtl/router/ingress_port_controller.sv` and `rtl/arbitration/output_reservation_controller.sv`:

1. **Router Local Input Not Ready (`in_local_ready == 0`):**
   `M5_INTERFACE_CONTRACTS.md` §5.3 shows `TX_ERROR` asserting `in_local_valid = 1` on Cycle 504 and returning to `TX_IDLE` on Cycle 505 unconditionally. If `in_local_ready == 0`, the emergency `FLIT_TAIL` is dropped, leaving downstream router ORCs permanently locked. `TX_ERROR` **must** hold `in_local_valid = 1` and `[EMERG_TAIL]` stable until `in_local_valid && in_local_ready` fires.
2. **ORC Lock Release:**
   Verified in `output_reservation_controller.sv` lines 190–193: ORC releases `output_locked <= 1'b0` strictly on `egress_handshake && (active_flit_type == FLIT_TAIL)`. Thus, once accepted, the emergency `FLIT_TAIL` does unlock the router fabric.
3. **Stall After `FLIT_HEAD` (Before `FLIT_BODY`):**
   In `ingress_port_controller.sv` lines 270–272, an early `FLIT_TAIL` triggers `ANOM-01` (`flit_count_plus1 < decoded_len`), latching sticky `status_framing_err <= 1'b1` across every intermediate router on the path until reset, while returning IPC to `IPC_IDLE`. At the destination NI, `ANOM-01` triggers `rx_error = 1`.
4. **Stall in `TX_TAIL` (After Final `FLIT_BODY`):**
   When $L-1$ flits have already been transmitted and the endpoint stalls before `FLIT_TAIL`, the emergency `FLIT_TAIL` arrives as the $L$-th flit with matching `pkt_id` and `flit_count_plus1 == decoded_len`. Because canonical `flexnoc_pkg.sv` `FLIT_TAIL` has **no abort or error bit**, neither intermediate routers nor the destination NI can distinguish it from a legitimate `FLIT_TAIL`. The destination NI asserts `rx_last = 1` with `rx_error = 0` and delivers fabricated payload data to the destination endpoint.
5. **Router Watchdog Interaction:**
   `DEFAULT_HANG_TIMEOUT_CYCLES = 10000` >> `ENDPOINT_HANG_TIMEOUT = 500`, so under default parameters the NI watchdog expires first. In `output_reservation_controller.sv` lines 201–212, `hang_alert` clears when `egress_handshake` fires.
6. **Conclusion:**
   Emergency `FLIT_TAIL` is **not application-level safe** as specified. To make it safe without breaking canonical framing, the architecture must either (a) reserve/define an explicit abort signaling mechanism (e.g., if `FLIT_TAIL` cannot carry an abort bit, the NI must **not** fabricate a framing-valid `FLIT_TAIL` when stalling in `TX_TAIL`, or must use a dedicated out-of-band/error convention—or explicitly document that `ENDPOINT_HANG_TIMEOUT` cannot guarantee silent-corruption-free recovery in `TX_TAIL` without a protocol-level abort bit) and (b) mandate that `TX_ERROR` holds `in_local_valid` until `in_local_ready == 1`.

---

### 6. RX Streaming and Backpressure Analysis (F-01)

- **Metadata Availability:** `RX_DELIVER_HEAD` asserts `rx_rsp_valid = 1` as soon as `FLIT_HEAD` reaches the head of the 4-flit `input_fifo` (FWFT), without waiting for `FLIT_TAIL`.
- **Independent Transfers:** `FLIT_BODY` and `FLIT_TAIL` transfer via `rx_data_valid && rx_data_ready` with `rx_last = 1` on `FLIT_TAIL`. Packet context (`latched_pid`, `decoded_len`, `flit_idx`) persists until `FLIT_TAIL` handshakes or reset/error occurs.
- **Backpressure Propagation:** `input_fifo.sv` drives `push_ready = !full` (`fifo_count < 4`). When the endpoint stalls (`rx_data_ready == 0`), up to 4 arriving flits are absorbed; at `fifo_count == 4`, `out_local_ready` deasserts to `0`, halting the router cleanly without flit loss or reordering.
- **16-Flit Deadlock Immunity:** Verified. Because flits are popped as the endpoint consumes them, the 4-flit FIFO never needs to hold all 16 flits simultaneously.
- **`FLIT_SINGLE` Width Gap (F-R2-02):** `RX_DELIVER_SINGLE` asserts `rx_rsp_valid = 1, rx_len = 1, rx_last = 1`, but `rx_head_payload` is only 10 bits while `FLIT_SINGLE` carries 14 bits (`flexnoc_pkg::SINGLE_PAYLOAD_WIDTH = 14`). Bits `[13:10]` are unmapped.

---

### 7. Readiness and Quiescence Analysis (F-02)

- **`mesh_ready`:** Preserved untouched as `rst_n && (&router_ready_all)`.
- **`system_init_done`:** Latched reset-completion indicator (`rst_n && (system_init_done || (mesh_ready && (&ni_init_ready_all)))`). Remains `1'b1` during active traffic; clears only on `rst_n == 0`. Safe, provided `ni_init_ready[n]` includes `!skid_valid[n]`.
- **Local `tx_req_ready[n]`:** `system_init_done && (tx_state[n] == TX_IDLE) && !skid_full[n]`. Independent of `system_quiescent` and other nodes, enabling concurrent multi-NI injection and simultaneous TX/RX.
- **`system_quiescent`:** Properly accounts for `mesh_ready` (all router FIFOs empty, ORCs unlocked, IPCs idle) and all NIs idle with empty FIFOs/skid buffers. However, `M5_INTERFACE_CONTRACTS.md` §2.7 erroneously places `system_quiescent` as an output port of `flexnoc_ni` rather than the top-level system wrapper (F-R2-03).

---

### 8. Completion Semantics (F-04) & 32-Bit Alignment (F-06)

- **Completion Semantics:** Request acceptance (`tx_req_valid && tx_req_ready`), local injection handoff (`tx_done`), destination reception (`rx_rsp_valid` through `rx_last`), and end-to-end application completion (via application-level response packet correlated by 8-bit `tx_pkt_id`) are clearly distinguished. One minor ambiguity: whether `tx_done` is suppressed when `tx_error` fires on watchdog expiry should be explicitly stated.
- **32-Bit Word Alignment (F-06):** For $L=2$, `FLIT_HEAD` carries 10 payload bits and `FLIT_TAIL` carries 22 payload bits across **two separate flits**, totaling 32 bits. The specification does not erroneously describe TAIL as a 22-bit field of the same word. Partial-word valid-byte/bit strobes are omitted (zero-padding by the endpoint is assumed).

---

### 9. Verification Coverage Assessment

The 25-scenario plan (`TC-NI-01` to `TC-NI-25`) covers long packets ($L=16$) in a 4-flit FIFO, RX stalls at HEAD/BODY/TAIL, full-duplex TX/RX, simultaneous multi-NI injection, `system_init_done` stability, `system_quiescent` transitions, invalid destination/length, and reset during TX/RX.

**Missing Scenarios Identified:**
1. Emergency `FLIT_TAIL` under downstream backpressure (`in_local_ready == 0` when `ENDPOINT_HANG_TIMEOUT` expires).
2. Endpoint stall specifically in `TX_TAIL` (after all `BODY` flits sent) vs. stall in `TX_BODY`.
3. Reset asserted during `TX_ERROR` cleanup.
4. TX skid buffer simultaneous push/pop stress under alternating `in_local_ready`.
5. Partial final payload with zero-padding verification.

---

### 10. Cycle-Level Timing Analysis

1. **16-Flit Cut-Through RX (Endpoint Continuously Ready):**
   - Cycle 1: `FLIT_HEAD` pushed into RX `input_fifo`.
   - Cycle 2: FWFT presents `FLIT_HEAD` (`count = 1`); `rx_rsp_valid && rx_rsp_ready` pops `FLIT_HEAD` while `FLIT_BODY_1` is pushed (`2'b11` simultaneous push/pop -> `count` stays `1`, correcting the `0, 1, 0, 1` diagram in `M5_INTERFACE_CONTRACTS.md` §5.1). Peak occupancy = **1 flit**.
   - Cycles 3–16: `BODY_1..BODY_14` stream at 1 flit/cycle (`count = 1`).
   - Cycle 17: `FLIT_TAIL` handshakes with `rx_last = 1` and pops (`count = 0`). Total = 17 cycles.
2. **16-Flit RX with Endpoint Stalls:**
   - Verified: 4-cycle stall fills `input_fifo` to `count = 4`, deasserts `out_local_ready = 0` to router, holds upstream flits without loss, and drains cleanly upon `rx_data_ready = 1`.
3. **Latency Formula `Latency_total(H, L) = H + L + 3`:**
   - Derived: 1 cycle (NI TX accept/skid) + 1 cycle (Router Local ingress FIFO) + $H$ cycles ($H$ inter-router hops) + 1 cycle (Router Local egress) + 1 cycle (NI RX FIFO FWFT presentation) + $(L - 1)$ cycles (remaining flits) $= H + L + 3$. Consistent under zero-load conditions with registered TX skid buffer (assuming combinational bypass or counting skid register as the 1 NI TX cycle).

---

### 11. Deadlock Argument

- **Router Level:** Acyclic Channel Dependency Graph (CDG) via XY routing (`route_compute.sv`), proven deadlock-free assuming bounded sink consumption.
- **NI Level:** Full-duplex separation of TX (`skid` -> `in_local`) and RX (`out_local` -> `RX FIFO` -> `rx_*`) eliminates TX-to-RX buffer dependency cycles within the NI. Cut-through RX streaming eliminates the $L > 4$ store-and-forward RX deadlock.
- **Endpoint Level (Precondition):** System-level deadlock freedom still **requires** that destination endpoints consume `rx_rsp_valid` / `rx_data_valid` in bounded time.

---

### 12. Resource Estimate Audit

Analytical estimates in `M5_DESIGN_REVIEW.md` §6:
- `134 (RX FIFO) + 33 (TX skid) + 28 (TX FSM/meta) + 28 (RX FSM/meta) + 9 (watchdog) = 232 FFs` per NI; `210 LUTs` per NI.
- `2x2` (4 NIs): `928 FFs`, `840 LUTs`; `4x4` (16 NIs): `3,712 FFs`, `3,360 LUTs`. Arithmetic is exact.
- **Audit Note (F-R2-06):** `input_fifo.sv` (`DEPTH=4`) uses `ADDR_WIDTH=2` (`wr_ptr`, `rd_ptr` = 4 FFs) + `COUNT_WIDTH=3` (`fifo_count` = 3 FFs) = 7 control FFs (`135` FFs total, vs `134`). Also, if a 2-entry TX skid buffer is used to avoid combinational `in_local_ready -> tx_data_ready` loops (F-R2-04), TX skid storage increases from 33 FFs to ~66 FFs. All numbers remain **analytical estimates** (no NI RTL synthesis exists).

---

### 13. Findings Register

| ID | Severity | Document & Section | Evidence & Technical Explanation | Implementation Impact | Required Remediation | Blocks M5 RTL? |
|:---:|:---:|---|---|---|---|---|
| **F-R2-01** | **HIGH** | `M5_NI_ARCHITECTURE.md` §3.1, §3.3; `M5_INTERFACE_CONTRACTS.md` §5.3 | **Emergency `FLIT_TAIL` Backpressure & Silent Corruption:** (1) `TX_ERROR` transitions to `TX_IDLE` without waiting for `in_local_ready` handshake, risking dropped TAIL and permanent ORC lock. (2) Emergency `FLIT_TAIL` in `TX_TAIL` matches `decoded_len` and `pkt_id` with no abort bit, causing destination NI to accept fabricated data as valid (`rx_error=0`). | Broken deadlock recovery under backpressure; silent data corruption on `TX_TAIL` timeout. | (1) Mandate `TX_ERROR` holds `in_local_valid` until `in_local_ready`. (2) Resolve abort semantics (either drop `TX_TAIL` emergency fabrication/add explicit abort protocol or document/confine watchdog behavior). | **YES** |
| **F-R2-02** | **MEDIUM** | `M5_NI_ARCHITECTURE.md` §4.2; `M5_INTERFACE_CONTRACTS.md` §2.4, §4.1 | **`FLIT_SINGLE` 14-Bit Payload Truncation on RX:** `flexnoc_pkg::SINGLE_PAYLOAD_WIDTH = 14`, but `rx_head_payload` is 10 bits and `rx_data` is unused in `RX_DELIVER_SINGLE`. | Upper 4 bits `[13:10]` of `FLIT_SINGLE` lost at RX endpoint. | Map all 14 bits on RX (e.g., present `flit[13:0]` on `rx_data[13:0]` during `RX_DELIVER_SINGLE` or widen `rx_head_payload`). | **NO** |
| **F-R2-03** | **MEDIUM** | `M5_INTERFACE_CONTRACTS.md` §2.7; `M5_NI_ARCHITECTURE.md` §5.2 | **`system_quiescent` Port Placement & `ni_ready`:** `system_quiescent` is listed as an `output` of `flexnoc_ni` rather than the top-level system wrapper; `ni_ready` omits `!skid_valid`. | Port mismatch in `flexnoc_ni` vs. system wrapper. | Move `system_quiescent` to system wrapper; include `!skid_valid` in `ni_ready`. | **NO** |
| **F-R2-04** | **LOW** | `M5_NI_ARCHITECTURE.md` §2.3, §3.2; `M5_DESIGN_REVIEW.md` §2.3 | **TX Skid Buffer Throughput vs. Combinational Path:** 1-entry skid without bypass halves throughput; with bypass creates `in_local_ready -> tx_data_ready` combinational path. | Either 50% TX bandwidth or combinational timing path. | Specify a 2-entry registered skid buffer (or explicitly accept/document the combinational ready path). | **NO** |
| **F-R2-05** | **LOW** | `M5_INTERFACE_CONTRACTS.md` §5.1; `M5_DESIGN_REVIEW.md` §3 | **RX FIFO Steady-State Count:** `input_fifo.sv` simultaneous push/pop keeps `fifo_count = 1` (not `0, 1, 0, 1`) during steady-state streaming. | Documentation inconsistency only; peak occupancy is still 1. | Correct timing diagram `RX FIFO Count` to `0, 1, 1, ..., 1, 0`. | **NO** |
| **F-R2-06** | **INFO** | `M5_DESIGN_REVIEW.md` §6 | **FIFO Control FF Count:** `input_fifo.sv` (`DEPTH=4`) uses 7 pointer/count FFs (135 FFs total, vs 134). | Negligible analytical difference. | Update analytical table if desired. | **NO** |

---

### 14. Final Recommendation

### **RECOMMENDATION: CHANGES REQUIRED**

Milestone M5 RTL implementation is **NOT AUTHORIZED** yet. While F-01 and F-02 are cleanly resolved, **F-R2-01 (HIGH)** must be remediated in the architecture and interface contracts (plus cleanup of F-R2-02 and F-R2-03) before RTL coding of `flexnoc_ni` begins.

---
*End of Second Independent M5 Architecture Review.*
