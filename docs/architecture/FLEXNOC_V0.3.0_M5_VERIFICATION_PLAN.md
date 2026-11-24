# FlexNoC v0.3.0 — Network Interface Verification Plan
## Milestone M5: Comprehensive Verification Architecture & Test Matrix

**Document Version:** 1.1.0 (Remediated Verification Plan)  
**Status:** Verification Plan  
**Date:** 2026-11-24  
**Target Milestone:** M5 Architecture Remediation (Resolving F-01 through F-06)  

---

### 1. Executive Summary & Strategy

The Milestone M5 verification program validates the **Network Interface (`flexnoc_ni.sv`)** across four progressive verification tiers:
1. **Tier 1 (Unit Verification):** Standalone NI testing with cycle-accurate Endpoint and Router BFMs.
2. **Tier 2 (Dual-NI Loopback):** Back-to-back NI coupling verifying cut-through streaming, full-duplex concurrency, and baseline latency.
3. **Tier 3 (2×2 Integrated System):** 4 NIs driving 4 mesh routers verifying simultaneous injection, concurrent flows, and readiness signal stability.
4. **Tier 4 (4×4 Full-Scale System):** 16 NIs driving a 16-router grid verifying 240-pair all-pairs reachability, hotspot contention, deep pipeline backpressure, and watchdog timeouts.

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

### 2. Expanded 25-Scenario Verification Matrix

The test matrix incorporates targeted scenarios specifically validating the remediated cut-through RX engine (F-01), tri-tier readiness hierarchy (F-02), endpoint watchdog (F-03), and injection completion semantics (F-04):

| Test ID | Scenario Description | Target Scope | Key Verification Checks & Pass Criteria |
|:---:|:---|:---:|:---|
| **TC-NI-01** | **NI Packet Construction** | Unit / TX | Endpoint commands $L=4$ packet. Verifies exact canonical generation of `FLIT_HEAD`, two `FLIT_BODY`, and `FLIT_TAIL`. |
| **TC-NI-02** | **NI Packet Disassembly (Cut-Through)** | Unit / RX | Streams $L=4$ flits into router ejection port. Verifies immediate presentation of `rx_rsp_valid` on HEAD and subsequent payload streaming. |
| **TC-NI-03** | **SINGLE Packet Transfer ($L=1$)** | Unit / Dual | Transmits $L=1$ packet. Verifies autonomous `FLIT_SINGLE` injection, zero multi-flit lock, and single-cycle delivery. |
| **TC-NI-04** | **Minimum-Length Packet ($L=2$)** | Unit / Dual | Transmits $L=2$ packet (`FLIT_HEAD` directly followed by `FLIT_TAIL`). Verifies 32-bit payload delivery and zero body flits. |
| **TC-NI-05** | **Maximum 16-Flit Cut-Through RX (F-01)** | Unit / Dual | Transmits $L=16$ packet into 4-flit RX FIFO. Verifies flits are streamed immediately to endpoint; peak FIFO count $\le 1$; **zero deadlock**. |
| **TC-NI-06** | **Payload Boundary Cases** | Unit / Dual | Injects all-zeros (`'0`), all-ones (`'1`), checkerboards (`22'h2AAAAA`, `22'h155555`). Verifies 100% bit-exact payload integrity. |
| **TC-NI-07** | **TX Router Backpressure** | Unit / TX | Deasserts `in_local_ready = 0` during active packet injection. Verifies TX skid buffer absorbs flits, halts endpoint, and drops zero data. |
| **TC-NI-08** | **RX Endpoint Backpressure at Every Phase (F-01)** | Unit / RX | Deasserts `rx_rsp_ready` on HEAD, `rx_data_ready` on BODY 1, mid-stream BODY, and TAIL. Verifies RX FIFO absorbs up to 4 flits, safely halts router, and resumes cleanly without corruption. |
| **TC-NI-09** | **Endpoint TX Bubbles** | Unit / TX | Source endpoint inserts 1–10 cycle bubbles on `tx_data_valid`. Verifies NI preserves router channel reservation. |
| **TC-NI-10** | **Router RX Bubbles** | Unit / RX | Router ejects flits with random multi-cycle gaps. Verifies RX cut-through engine waits indefinitely without losing context. |
| **TC-NI-11** | **Multiple Consecutive Transactions** | Unit / System | Source endpoint injects 50 back-to-back packets with zero idle bubbles. Verifies clean boundary transitions between packets. |
| **TC-NI-12** | **Simultaneous Full-Duplex TX and RX** | Unit / Dual | Same NI simultaneously transmits an outgoing packet while absorbing an incoming packet. Verifies zero cross-path interference. |
| **TC-NI-13** | **Simultaneous Multi-Node Injection (F-02)** | 2×2 System | All 4 nodes inject packets in the exact same clock cycle. Verifies all 4 `tx_req_ready` assert high concurrently; zero false stalls. |
| **TC-NI-14** | **`system_init_done` Stability (F-02)** | 2×2 System | Injects continuous heavy traffic across grid. Verifies `system_init_done` **remains strictly 1'b1** throughout entire simulation run. |
| **TC-NI-15** | **`system_quiescent` Transitions (F-02)** | 2×2 System | Injects packet bursts. Verifies `system_quiescent` drops to 0 during traffic and cleanly returns to 1 when all FIFOs drain. |
| **TC-NI-16** | **Hotspot Contention** | 4×4 System | Nodes 0, 2, 8, 15 concurrently transmit to Node 5 $(1,1)$. Verifies serialized fair delivery, zero packet loss, and zero starvation. |
| **TC-NI-17** | **Invalid Destination Rejection** | Unit / TX | Endpoint commands `dest_x >= MESH_WIDTH`. Verifies rejection with `tx_error = 1` and zero flits injected into router. |
| **TC-NI-18** | **Invalid Packet Length Rejection** | Unit / TX | Endpoint commands $L=0$ or $L > 16$. Verifies rejection with `tx_error = 1` and zero flits injected. |
| **TC-NI-19** | **Endpoint TX Watchdog Expiry (F-03)** | Unit / TX | Endpoint stalls mid-packet for > `ENDPOINT_HANG_TIMEOUT` cycles. Verifies `tx_error = 1`, emergency tail injection, and channel release. |
| **TC-NI-20** | **Malformed Framing Rejection** | Unit / RX | Injects orphan body (ANOM-04), early tail (ANOM-01), ID mismatch (ANOM-07). Verifies assertion of `rx_error` and anomaly code. |
| **TC-NI-21** | **Reset During Active Cut-Through RX** | Unit / System | Asserts `rst_n = 0` mid-stream during $L=16$ packet. Verifies immediate purge of partial state, FSM returns to `RX_IDLE`. |
| **TC-NI-22** | **Reset During Active TX** | Unit / System | Asserts `rst_n = 0` during active TX streaming. Verifies TX skid buffer cleared, FSM returns to `TX_IDLE`. |
| **TC-NI-23** | **Local Completion Token Scope (F-04)** | Unit / Dual | Verifies `tx_done` pulses strictly upon local router handoff, while destination reassembly completes independently. |
| **TC-NI-24** | **2×2 Full Grid All-Pairs Sweep** | 2×2 System | Exhaustive 12-pair sweep with $L \in \{1, 2, 4, 8, 16\}$ through NIs. Verifies 100% bit-exact end-to-end payload integrity. |
| **TC-NI-25** | **4×4 Full Grid All-Pairs Sweep** | 4×4 System | Exhaustive 240-pair sweep across 16 NIs. Verifies zero packet loss, zero interleaving, and verified latency scaling. |

---

### 3. Independent Scoreboard Architecture (Cut-Through Aware)

```mermaid
flowchart TD
    subgraph Scoreboard["Cut-Through Aware Scoreboard Architecture"]
        EXP_Q["Expected Packet Queue (Record: sx, sy, dx, dy, pid, L, Full Payload)"]
        RX_TRACK["Active RX Packet Tracker (per Node)"]
        COMP["Byte-by-Byte Payload & Latency Comparator"]
        INT_GUARD["Hardware Interleaving Monitor"]
    end

    EP_TX["Endpoint TX Monitor (tx_req_valid && tx_req_ready)"] -->|Enqueue Expected| EXP_Q
    
    EP_RX_HEAD["Endpoint RX Header Monitor (rx_rsp_valid && rx_rsp_ready)"] -->|Init Active Context| RX_TRACK
    EP_RX_DATA["Endpoint RX Data Monitor (rx_data_valid && rx_data_ready)"] -->|Append Streamed Word| RX_TRACK
    
    RX_TRACK -->|On rx_last| COMP
    EXP_Q --> COMP
    
    ROUTER_EGR["Router Local Egress (out_local_*)"] --> INT_GUARD
    
    COMP -->|Match / Mismatch| VERDICT["Pass / Fail Report"]
    INT_GUARD -->|Zero Violations Required| VERDICT
```

- **Cut-Through Streaming Reassembly:**
  The scoreboard captures the header on `rx_rsp_valid && rx_rsp_ready` and incrementally appends payload slices on each `rx_data_valid && rx_data_ready`.
- **Atomic Tail Completion:**
  When `rx_last == 1` handshakes, the scoreboard compares the fully reassembled payload against the expected queue for that destination, verifying bit-for-bit equality and zero truncation.
- **Interleaving Monitor:**
  Monitors router Local egress ports directly. If any flit from another packet appears before `rx_last` fires on the active stream, it triggers an immediate fatal assertion (`[INTERLEAVING FATAL]`).

---

### 4. SystemVerilog Assertions (SVA) Library

```systemverilog
// 1. SVA: system_init_done must remain stable HIGH during normal operation
property p_system_init_done_stability;
    @(posedge clk) disable iff (!rst_n)
    system_init_done |=> system_init_done;
endproperty
assert property (p_system_init_done_stability) else $error("[SVA FAIL] system_init_done dropped during active runtime!");

// 2. SVA: Cut-Through RX Header Delivery within 1 cycle of arrival
property p_cut_through_rx_immediate;
    @(posedge clk) disable iff (!rst_n)
    (out_local_valid && (out_local_data[31:30] == flexnoc_pkg::FLIT_HEAD) && (rx_state == RX_IDLE))
    |=> rx_rsp_valid;
endproperty
assert property (p_cut_through_rx_immediate) else $error("[SVA FAIL] rx_rsp_valid delayed beyond cut-through boundary!");

// 3. SVA: Endpoint Watchdog Emergency Tail Dispatch
property p_endpoint_watchdog_fire;
    @(posedge clk) disable iff (!rst_n)
    (watchdog_cnt == ENDPOINT_HANG_TIMEOUT) |=> (tx_error && (in_local_data[31:30] == flexnoc_pkg::FLIT_TAIL));
endproperty
assert property (p_endpoint_watchdog_fire) else $error("[SVA FAIL] Watchdog did not inject emergency tail on timeout!");

// 4. SVA: tx_done single-cycle pulse
property p_tx_done_pulse;
    @(posedge clk) disable iff (!rst_n)
    tx_done |=> !tx_done;
endproperty
assert property (p_tx_done_pulse) else $error("[SVA FAIL] tx_done did not pulse for exactly 1 cycle!");
```
