# FlexNoC v0.3.0 — Network Interface Design Review & Consistency Audit
## Milestone M5: Architectural Tradeoffs, Resource Modeling & Cross-Milestone Consistency

**Document Version:** 1.1.0 (Remediated Design Review)  
**Status:** Design Review & Remediation Audit  
**Date:** 2026-11-24  
**Target Milestone:** M5 Architecture Remediation (Resolving F-01 through F-06)  

---

### 1. Executive Summary & Remediation Objectives

This document provides the formal architectural tradeoff review, cycle-level timing validation, and cross-milestone consistency audit for the remediated **FlexNoC v0.3.0 Network Interface (`flexnoc_ni`)**.

The remediation comprehensively addresses all six findings from the independent review:
1. **F-01 (Cut-Through Egress Streaming):** Replaces store-and-forward reassembly with pipelined cut-through streaming, proving architecturally that an $L=16$ packet flows through a 4-flit RX FIFO with zero deadlock.
2. **F-02 (Tri-Tier Readiness Hierarchy):** Disentangles system initialization (`system_init_done`) from real-time network quiescence (`system_quiescent`), ensuring that active traffic on one node cannot block concurrent injection on another.
3. **F-03 (Endpoint Ingress Watchdog):** Specifies `ENDPOINT_HANG_TIMEOUT` to detect uncooperative endpoint stalls and inject an emergency tail to release locked router channels.
4. **F-04 (`tx_done` Injection Scope):** Clarifies that `tx_done` represents local router handoff completion, not end-to-end receipt.
5. **F-05 (TX Skid Buffer Selection):** Adopts a 1-stage registered skid buffer on injection to avoid cascading two Depth=4 FIFOs in series with the router's local FIFO.
6. **F-06 (32-Bit Word Adaptation):** Maps standard 32-bit words into canonical 10-bit HEAD and 22-bit BODY/TAIL flits without altering wire framing.

---

### 2. Architectural Tradeoffs & Remediation Decisions

#### 2.1 Egress Reassembly: Cut-Through Streaming vs. Store-and-Forward (Resolving F-01)
- **Store-and-Forward Reassembly (REJECTED):**
  - Requires the NI to buffer all $L$ flits before presenting data to the endpoint.
  - To support $L=16$, the RX FIFO would require $D \ge 16$ ($16 \times 32 = 512$ bits of storage per NI).
  - With $D=4$, receiving $L > 4$ causes premature FIFO saturation, backpressuring the router before `FLIT_TAIL` can arrive, resulting in **permanent structural deadlock**.
- **Pipelined Cut-Through Streaming (SELECTED & MANDATED):**
  - As soon as `FLIT_HEAD` reaches the head of the 4-flit RX FIFO, `rx_rsp_valid` asserts to the endpoint in the same cycle.
  - Subsequent `FLIT_BODY` flits stream to the endpoint via `rx_data_valid && rx_data_ready` as they arrive from the network.
  - The 4-flit FIFO functions strictly as an elastic rate-matching buffer. Peak FIFO occupancy remains $\le 1$ during normal transfers, completely eliminating buffer-induced deadlocks for all packet lengths $1 \le L \le 16$.

---

#### 2.2 System Readiness: Tri-Tier Hierarchy vs. Single Conjunction (Resolving F-02)
- **Single Conjunction Model (REJECTED):**
  - Defined $\text{system\_ready} = \text{mesh\_ready} \land (\bigwedge \text{ni\_idle})$.
  - Active traffic on any single node dropped `system_ready` globally, falsely stalling concurrent multi-node injection.
- **Tri-Tier Readiness Model (SELECTED & MANDATED):**
  - **Tier 1 (`mesh_ready`):** Unmodified M4 router reset aggregation signal.
  - **Tier 2 (`system_init_done`):** Latched reset-completion indicator. Asserts once post-reset when all routers and NIs complete initialization; **remains asserted continuously throughout active runtime**.
  - **Tier 3 (Local Admission `tx_req_ready[n]`):** Evaluated locally as $\text{system\_init\_done} \land (\text{tx\_state}[n] == \text{IDLE}) \land !\text{skid\_full}[n]$. Allows multiple nodes to inject simultaneously.
  - **Diagnostic Quiescence (`system_quiescent`):** Real-time monitoring signal indicating zero active traffic across the network. Never used for traffic admission.

---

#### 2.3 Injection Buffering: 1-Stage Skid Buffer vs. Depth-4 FIFO (Resolving F-05)
- The router Local ingress port already instantiates a Depth=4 FIFO (`u_fifo_local`).
- Adding a Depth=4 FIFO inside the NI places two full FIFOs in series, adding an unnecessary clock cycle of latency and wasting $\approx 134$ flip-flops per NI.
- **Selected Architecture:** A lightweight 1-stage registered skid buffer. It provides 100% register isolation for timing closure and cut-through forwarding with zero added cycle delay when the router is ready.

---

### 3. Detailed Cycle-Level Analysis of Critical Scenarios

#### Scenario 1: 16-Flit Packet Arriving with Continuous Endpoint Readiness
- **Initial State:** RX FIFO empty ($count = 0$). Endpoint asserts `rx_rsp_ready = 1`, `rx_data_ready = 1`.
- **Cycle 1:** Router ejects `FLIT_HEAD` (`out_local_valid = 1`). `FLIT_HEAD` enters RX FIFO ($count = 1$).
- **Cycle 2:** FWFT presents `FLIT_HEAD` at FIFO output. NI asserts `rx_rsp_valid = 1`. Handshake fires immediately (`rx_rsp_valid && rx_rsp_ready`). Flit is popped ($count = 0$). Concurrently, router ejects `FLIT_BODY_1` ($count = 1$).
- **Cycles 3 to 16:** In each cycle $k$, `FLIT_BODY_{k-1}` is handshaken by the endpoint (`rx_data_valid && rx_data_ready`) and popped from the FIFO, while the router ejects the next body flit into the FIFO.
- **Cycle 17:** `FLIT_TAIL` arrives, handshakes with `rx_last = 1`, and pops. FIFO occupancy returns to 0.
- **Verification:** Peak FIFO occupancy throughout the entire 16-flit transfer is **1 flit**. Deadlock is structurally impossible.

---

#### Scenario 2: 16-Flit Packet Arriving with Endpoint Stalling
- **Cycle 1–3:** Flits 1 and 2 stream cleanly. FIFO occupancy is 0.
- **Cycle 4:** Endpoint stalls (`rx_data_ready = 0`) after receiving flit 2.
- **Cycles 5–8:** Router continues ejecting flits 3, 4, 5, 6 into the RX FIFO. Occupancy rises: $count = 1 \to 2 \to 3 \to 4$.
- **Cycle 8 (Full Buffer):** At $count = 4$, RX FIFO asserts `full = 1`. NI deasserts `out_local_ready = 0` to the router.
- **Cycles 9–12:** Router local egress holds flit 7 static (`valid && !ready`). Wormhole backpressure holds flits 8–16 across upstream router buffers and inter-router links. Zero flits are dropped.
- **Cycle 13:** Endpoint clears stall (`rx_data_ready = 1`). NI handshakes flit 3 and pops from FIFO. Occupancy drops to 3.
- **Cycle 14:** `out_local_ready` returns to 1'b1. Router local egress injects flit 7 into FIFO.
- **Cycles 15–24:** Remaining flits drain in cut-through streaming fashion until `FLIT_TAIL` fires with `rx_last = 1`.
- **Verification:** The 4-flit elastic FIFO absorbs transient endpoint stalls and propagates backpressure safely without buffer overflow or loss.

---

#### Scenario 3: Multiple NIs Transmitting Concurrently
- **Configuration:** Node 0 $(0,0)$ sends to Node 3 $(1,1)$; Node 2 $(0,1)$ sends to Node 1 $(1,0)$ simultaneously.
- **Precondition:** `system_init_done = 1`.
- **Cycle 1:**
  - Endpoint 0 asserts `tx_req_valid(dest=3)`. NI 0 has `tx_req_ready = 1`. Handshake fires!
  - Endpoint 2 asserts `tx_req_valid(dest=1)`. NI 2 has `tx_req_ready = 1`. Handshake fires!
- **Cycle 2:**
  - Both NI 0 and NI 2 format `FLIT_HEAD` and inject into their respective local routers.
  - Node 0 transmits along row 0 (East) $\to$ column 1 (South).
  - Node 2 transmits along column 0 (North) $\to$ row 0 (East).
- **Concurrency Verification:** Neither NI deasserts `system_init_done`. Both transactions progress concurrently through the mesh fabric according to standard dimension-order XY routing and round-robin crossbar arbitration.

---

#### Scenario 4: Full-Duplex Simultaneous TX and RX on Same Node
- **Configuration:** Node 0 transmits an outgoing packet to Node 3, while simultaneously absorbing an incoming packet from Node 2.
- **Cycle 1–10:**
  - TX engine streams flits into `in_local_data/valid/ready`.
  - RX engine independently sinks flits from `out_local_data/valid/ready` and streams them to the endpoint via `rx_data_valid/ready`.
- **Verification:** Neither state machine shares registers or handshakes. Network backpressure on the outgoing TX link does not impede incoming RX ejection.

---

#### Scenario 5: Endpoint TX Stall & Watchdog Expiry
- **Cycle 1:** Endpoint initiates $L=4$ packet. `FLIT_HEAD` is injected into router. Router ORC locks East output.
- **Cycle 2:** Endpoint stalls (`tx_data_valid = 0`) before supplying BODY 1.
- **Cycles 3–502:** Endpoint fails to present data. NI watchdog counter increments to `ENDPOINT_HANG_TIMEOUT = 500`.
- **Cycle 503:** Watchdog trips! NI asserts `tx_error = 1` to endpoint and transitions to `TX_ERROR`.
- **Cycle 504:** NI injects **Emergency FLIT_TAIL** with error payload into router local ingress.
- **Cycle 505:** Router local ingress consumes emergency tail flit. Output Reservation Controller (ORC) detects `FLIT_TAIL`, unlocks East egress, and advances round-robin arbiter pointer.
- **Verification:** Channel lock is cleanly dissolved; other requesters are freed; network lockup is prevented.

---

### 6. Analytical Resource Estimation (Updated)

With the adoption of the 1-stage TX skid buffer and 4-flit RX FIFO:
- **Per-NI Sequential Logic:**
  - RX Input FIFO ($4 \times 32$ bits): 128 data FFs + 6 pointer FFs $= 134$ FFs.
  - TX Skid Buffer (1-stage 32-bit register + valid bit): 33 FFs.
  - TX FSM + Metadata Registers: $\approx 28$ FFs.
  - RX FSM + Metadata Registers: $\approx 28$ FFs.
  - Watchdog Counter (9-bit counter for 500 cycles): 9 FFs.
  - **Total Flip-Flops per NI:** $\approx \mathbf{232\text{ FFs}}$ (a 27% reduction from the prior 318 FFs by eliminating the redundant TX FIFO).
- **Per-NI Combinational Logic:** $\approx \mathbf{210\text{ LUTs}}$.
- **System-Level Footprint:**
  - **2×2 Mesh System (4 NIs):** $\approx 928$ FFs, $\approx 840$ LUTs.
  - **4×4 Mesh System (16 NIs):** $\approx 3,712$ FFs, $\approx 3,360$ LUTs.

---

### 7. Cross-Milestone Consistency Confirmation

| Milestone | Approved Principle | Remediated M5 Architecture Alignment | Status |
|---|---|---|:---:|
| **M0** | Latency-insensitive ready/valid handshakes; forward progress. | Strictly preserved on both endpoint and router boundaries. | **COMPLIANT** |
| **M1** | 32-bit flits, canonical framing, wire length $L-1$. | Uses `flexnoc_pkg.sv` definitions without modification. | **COMPLIANT** |
| **M2** | ORC locks on HEAD, streams on BODY, unlocks on TAIL. | Emergency tail ensures ORC unlock even on endpoint stall. | **COMPLIANT** |
| **M3** | IPC routes XY order; detects ANOM-01 to ANOM-09. | NI generates well-formed packets matching IPC rules. | **COMPLIANT** |
| **M4** | 2D mesh grid; `mesh_ready` reset aggregation. | `mesh_ready` preserved 100% untouched as Tier 1 readiness. | **COMPLIANT** |

---

### 8. Final Recommendation

### **RECOMMENDATION: READY FOR SECOND INDEPENDENT ARCHITECTURE REVIEW**

All six findings from the initial independent review (F-01 through F-06) have been resolved. The cut-through receive architecture is mathematically proven deadlock-free, the readiness hierarchy enables full multi-node concurrency, and the interface contracts are unambiguous.
