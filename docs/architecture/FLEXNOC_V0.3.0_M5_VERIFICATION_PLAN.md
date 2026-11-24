# FlexNoC v0.3.0 — Network Interface Verification Plan
## Milestone M5: Comprehensive Verification Architecture & Test Matrix

**Document Version:** 1.0.0  
**Status:** Verification Plan (Planning Phase)  
**Date:** 2026-11-24  
**Target Milestone:** M5 Architecture Planning  

---

### 1. Executive Summary & Verification Strategy

The objective of the Milestone M5 verification program is to comprehensively validate the **Network Interface (`flexnoc_ni`)** at both the standalone unit level and when integrated with the 2×2 and 4×4 multi-flit mesh fabrics.

The verification strategy employs a layered, multi-tier methodology:
1. **Tier 1 (Unit Verification):** Isolates `flexnoc_ni` with cycle-accurate bus functional models (BFMs) emulating both an aggressive endpoint and an arbitrary router local port to verify protocol transformation, buffering, and anomaly rejection.
2. **Tier 2 (Dual-NI Loopback):** Couples two NIs back-to-back without intervening router crossbars to establish baseline end-to-end packet integrity and throughput bounds.
3. **Tier 3 (2×2 System Integration):** Instantiates a 4-node network where all 4 router Local ports are driven by dedicated NIs connected to autonomous endpoint traffic generators.
4. **Tier 4 (4×4 Scaled System & Stress):** Instantiates a 16-node network with 16 NIs to execute exhaustive all-pairs permutations, adversarial hotspot contention, deep pipeline backpressure, and concurrent orthogonal traffic flows.

```mermaid
graph TD
    subgraph "Layered Verification Architecture"
        L1["Tier 1: Unit Testbench (tb_flexnoc_ni)"]
        L2["Tier 2: Dual-NI Direct Loopback (tb_ni_loopback)"]
        L3["Tier 3: 2x2 Integrated System (tb_system_2x2_v03)"]
        L4["Tier 4: 4x4 Full-Scale System (tb_system_4x4_v03)"]
    end
    L1 --> L2 --> L3 --> L4
```

---

### 2. Comprehensive 23-Scenario Verification Matrix

The test matrix systematically addresses all 23 verification scenarios mandated for Milestone M5:

| Test ID | Scenario Description | Target Scope | Key Verification Checks & Pass Criteria |
|:---:|:---|:---:|:---|
| **TC-NI-01** | **NI Packet Construction** | Unit / TX | Endpoint commands $L=4$ packet. Verifies exact generation of `FLIT_HEAD`, two `FLIT_BODY`, and `FLIT_TAIL` with canonical bit fields. |
| **TC-NI-02** | **NI Packet Disassembly** | Unit / RX | Streams $L=4$ raw flits into router ejection port. Verifies clean extraction of $(sx, sy)$, $pid$, $L$, and payload stream. |
| **TC-NI-03** | **SINGLE Packet Transfer** | Unit / Dual | Transmits $L=1$ packet. Verifies autonomous `FLIT_SINGLE` injection, zero multi-flit lock, and single-cycle delivery. |
| **TC-NI-04** | **Minimum-Length Packet ($L=2$)** | Unit / Dual | Transmits $L=2$ multi-flit packet (`FLIT_HEAD` directly followed by `FLIT_TAIL`). Verifies zero body flits and proper lock/unlock. |
| **TC-NI-05** | **Maximum-Length Packet ($L=16$)** | Unit / System | Transmits $L=16$ packet (HEAD + 14 BODY + TAIL). Verifies flit counter reaching 16, wire encoding `4'b1111`, and full reassembly. |
| **TC-NI-06** | **Payload Boundary Cases** | Unit / Dual | Injects all-zeros (`'0`), all-ones (`'1`), alternating checkerboard (`22'h2AAAAA`, `22'h155555`). Verifies exact payload integrity. |
| **TC-NI-07** | **TX Backpressure** | Unit / TX | Deasserts `in_local_ready = 0` during active packet injection. Verifies TX FIFO absorbs flits, halts endpoint, and loses zero data. |
| **TC-NI-08** | **RX Backpressure** | Unit / RX | Deasserts `rx_rsp_ready = 0` during active packet ejection. Verifies NI asserts `out_local_ready = 0` backpressure into router. |
| **TC-NI-09** | **Endpoint Stalls (Bubbles)** | Unit / TX | Source endpoint injects bubbles (pauses `tx_data_valid` for 1–10 cycles). Verifies NI holds router lock without timeout. |
| **TC-NI-10** | **Router Stalls** | Unit / RX | Router ejects flits with random gaps between flits. Verifies RX reassembly engine waits indefinitely for subsequent flits. |
| **TC-NI-11** | **Multiple Consecutive Transactions** | Unit / System | Source endpoint injects 50 back-to-back packets with zero idle bubbles. Verifies clean inter-packet boundary arbitration. |
| **TC-NI-12** | **Multiple NIs (2×2 Grid)** | 2×2 System | 4 NIs operating concurrently across 2×2 mesh. Verifies independent concurrent transactions across distinct nodes. |
| **TC-NI-13** | **Simultaneous Injection** | 2×2 System | All 4 nodes inject packets simultaneously in the same clock cycle. Verifies mesh arbitration fairness and zero deadlock. |
| **TC-NI-14** | **Hotspot Destination** | 4×4 System | Nodes 0, 2, 8, 15 concurrently transmit to Node 5 $(1,1)$. Verifies serialized fair delivery, zero packet loss, and zero starvation. |
| **TC-NI-15** | **Invalid Destination** | Unit / TX | Endpoint requests `dest_x >= MESH_WIDTH` or `dest_y >= MESH_HEIGHT`. Verifies request rejection with `tx_error = 1` without injection. |
| **TC-NI-16** | **Invalid Packet Length** | Unit / TX | Endpoint requests $L=0$ or $L > 16$. Verifies immediate rejection with `tx_error = 1` and no flits generated. |
| **TC-NI-17** | **Malformed Framing Rejection** | Unit / RX | Injects orphan body (ANOM-04), early tail (ANOM-01), ID mismatch (ANOM-07). Verifies assertion of `rx_error` and proper error code. |
| **TC-NI-18** | **Reset During Active TX** | Unit / System | Asserts `rst_n = 0` while mid-packet in `TX_BODY`. Verifies immediate flush of TX FIFO, return to `TX_IDLE`, and clean re-readiness. |
| **TC-NI-19** | **Reset During Active RX** | Unit / System | Asserts `rst_n = 0` while mid-packet in `RX_STREAM`. Verifies partial reassembly state is purged and RX returns to `RX_IDLE`. |
| **TC-NI-20** | **End-to-End Packet Integrity** | 4×4 System | Streams 500 randomized packets across 4×4 grid. Verifies 100% bit-exact payload match between source and destination endpoints. |
| **TC-NI-21** | **Completion Semantics** | Unit / Dual | Verifies `tx_done` pulses strictly upon tail flit handshake fire, and `rx_rsp_valid` asserts only after complete verified reassembly. |
| **TC-NI-22** | **2×2 System Traffic Suite** | 2×2 System | Full all-pairs sweep (12 directed pairs) with variable lengths $L \in \{1, 2, 4, 8, 16\}$ through peripheral NIs. |
| **TC-NI-23** | **4×4 System Traffic Suite** | 4×4 System | Full all-pairs sweep (240 directed pairs) across 16 NIs, plus simultaneous diagonal corner-to-corner flows. |

---

### 3. Independent Scoreboard & Checker Architecture

The verification environment incorporates an automated, non-intrusive self-checking scoreboard (`flexnoc_ni_scoreboard`):

```mermaid
flowchart TD
    subgraph Scoreboard["Self-Checking Scoreboard Architecture"]
        EXP_Q["Expected Transaction Pool (Queue)"]
        ACT_Q["Received Transaction Pool (Queue)"]
        COMP["Integrity & Order Comparator"]
        INT_CHK["Interleaving Guard FSM"]
        PERF_TRACK["Latency & Throughput Tracker"]
    end

    EP_TX["Endpoint TX Monitor"] -->|Push Expected Tx| EXP_Q
    EP_RX["Endpoint RX Monitor"] -->|Push Received Rx| ACT_Q

    EXP_Q --> COMP
    ACT_Q --> COMP

    ROUTER_RX["Router Local Egress Monitor"] --> INT_CHK

    COMP -->|Match / Mismatch| RESULT["Verification Verdict"]
    INT_CHK -->|Violation Count| RESULT
    ACT_Q --> PERF_TRACK
```

#### 3.1 Autonomous Packet Tracking & Payload Comparison
- **Expected Queue (`expected_tx_queue[dest_node][$]`):**
  When a source endpoint successfully handshakes a transaction (`tx_req_valid && tx_req_ready`), the scoreboard constructs an `expected_pkt_t` record containing:
  - Source coordinates $(sx, sy)$
  - Target destination $(dx, dy)$
  - Packet ID ($pid$)
  - Packet length ($L$)
  - Full reconstructed payload bitvector ($10 + 22 \times (L - 1)$ bits)
  - Injection timestamp (clock cycle)
- **Egress Matching & Verification:**
  When the destination endpoint absorbs a transaction (`rx_rsp_valid && rx_rsp_ready`), the scoreboard pops the oldest matching record for that destination, verifying:
  1. $\text{Match}(sx, sy)$
  2. $\text{Match}(pid)$
  3. $\text{Match}(L)$
  4. Bit-for-bit exact equality of the entire payload stream.
  5. Absence of dropped, duplicated, or truncated flits.

#### 3.2 Anti-Interleaving Guard
An independent hardware assertion monitor attaches directly to `out_local_data/valid/ready`:
- Tracks active $pid$ for every destination router node.
- Enforces that no body, tail, or single flit from any other packet can interleave before the active packet's `FLIT_TAIL` fires.
- Any interleaving immediately halts simulation with a fatal error (`[INTERLEAVING FATAL]`).

---

### 4. SystemVerilog Assertions (SVA) Library

To guarantee formal protocol adherence, a library of concurrent SystemVerilog Assertions is integrated into the testbench harness:

#### 4.1 Endpoint TX Handshake Stability
```systemverilog
// Property: Once tx_req_valid asserts, it must remain high and metadata must remain stable until ready
property p_tx_req_stability;
    @(posedge clk) disable iff (!rst_n)
    (tx_req_valid && !tx_req_ready) |=> 
    (tx_req_valid && $stable(tx_dest_x) && $stable(tx_dest_y) && $stable(tx_pkt_id) && $stable(tx_len));
endproperty
assert property (p_tx_req_stability) else $error("[SVA FAIL] tx_req stability violated!");
```

#### 4.2 Single-Cycle Completion Token
```systemverilog
// Property: tx_done must pulse for exactly 1 cycle
property p_tx_done_single_pulse;
    @(posedge clk) disable iff (!rst_n)
    tx_done |=> !tx_done;
endproperty
assert property (p_tx_done_single_pulse) else $error("[SVA FAIL] tx_done did not pulse for exactly 1 cycle!");
```

#### 4.3 Zero Flit Generation on Rejection
```systemverilog
// Property: If an invalid length is commanded, in_local_valid must remain low
property p_invalid_len_no_inject;
    @(posedge clk) disable iff (!rst_n)
    (tx_req_valid && (tx_len == 0 || tx_len > 16)) |=> !in_local_valid;
endproperty
assert property (p_invalid_len_no_inject) else $error("[SVA FAIL] Injected flit on invalid packet length!");
```

#### 4.4 Non-Interleaved Egress Delivery
```systemverilog
// Property: FLIT_HEAD must not arrive while RX is active
property p_no_head_while_active;
    @(posedge clk) disable iff (!rst_n)
    (status_rx_busy && out_local_valid) |-> (out_local_data[31:30] != flexnoc_pkg::FLIT_HEAD);
endproperty
assert property (p_no_head_while_active) else $error("[SVA FAIL] Arrived FLIT_HEAD during active RX packet!");
```

---

### 5. Simulation vs. Formal Verification Scope

To optimize verification throughput while ensuring absolute mathematical confidence, verification duties are partitioned between dynamic simulation and formal methods:

```mermaid
flowchart TD
    subgraph "Verification Boundary"
        subgraph SIM["Dynamic Simulation (Icarus / Verilator)"]
            SIM1["All-Pairs Exhaustive Reachability (240 pairs)"]
            SIM2["Randomized Packet Workloads (1,000+ packets)"]
            SIM3["Multi-Hop Adversarial Hotspots & Bubbles"]
            SIM4["Full Grid Latency & Throughput Sweeps"]
        end
        subgraph FORMAL["Formal Model Checking (SymbiYosys / SVA)"]
            FORM1["FSM Reachability & Deadlock Freedom"]
            FORM2["FIFO Overflow & Underflow Impossibility"]
            FORM3["Exact Handshake Stability across All States"]
            FORM4["Bounded Response Guarantees under Fairness"]
        end
    end
```

#### 5.1 Dynamic Simulation Scope
- **Toolchain:** Icarus Verilog (`iverilog`) and Verilator.
- **Coverage:**
  - 100% of all 23 directed and randomized functional test scenarios.
  - Full-scale network simulations (16 NIs on 4×4 mesh).
  - Quantitative latency distributions and throughput saturation benchmarking.
  - Synthetic fault injection (inducing framing anomalies and verifying error responses).

#### 5.2 Formal Model Checking Scope
- **Toolchain:** SymbiYosys / Formal SVA engine.
- **Coverage:**
  - **FSM Exhaustion:** Formal proof that `tx_state` and `rx_state` contain zero deadlocks or unhandled transitions under arbitrary endpoint stalls.
  - **FIFO Integrity:** Formal proof that the internal pointers of the TX and RX input FIFOs can never overflow or underflow under any sequence of valid/ready combinations.
  - **Liveness:** Proof that if `rst_n` is released and the endpoint sinks data with bounded delay, every valid transaction request is guaranteed to reach completion in a finite number of clock cycles:
    $$\mathbf{G}(\text{tx\_req\_valid} \implies \mathbf{F}(\text{tx\_done}))$$
