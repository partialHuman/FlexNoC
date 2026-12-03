# FlexNoC v0.3.0 — Network Interface Verification Plan
## Milestone M5: Comprehensive Verification Architecture & Test Matrix

**Document Version:** 1.2.0 (Second Remediation — F-R2-01 through F-R2-06)  
**Status:** Verification Plan (Architecture Planning Only — No Tests Executed Yet)  
**Date:** 2026-12-03  
**Target Milestone:** M5 Second Architecture Remediation  

---

### 1. Executive Summary & Strategy

The Milestone M5 verification program validates the **Network Interface (`flexnoc_ni.sv`)** and system wrapper (`mesh_ni_top.sv`) across four progressive verification tiers:
1. **Tier 1 (Unit Verification):** Standalone NI testing with cycle-accurate Endpoint and Router BFMs.
2. **Tier 2 (Dual-NI Loopback):** Back-to-back NI coupling verifying Store-and-Forward TX admission, Cut-Through RX streaming, full-duplex concurrency, and baseline latency.
3. **Tier 3 (2×2 Integrated System):** 4 NIs driving 4 mesh routers verifying simultaneous injection, concurrent flows, `system_init_done` stability, and `system_quiescent` transitions.
4. **Tier 4 (4×4 Full-Scale System):** 16 NIs driving a 16-router grid verifying 240-pair all-pairs reachability, hotspot contention, deep pipeline backpressure, and router watchdog interaction.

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

### 2. Expanded 30-Scenario Verification Matrix

Every scenario defines its setup, stimulus, expected result, and scoreboard/SVA checks:

| Test ID | Scenario Description | Target Scope | Setup, Stimulus, Expected Result & Assertions |
|:---:|:---|:---:|:---|
| **TC-NI-01** | **NI Packet Construction ($L=4$)** | Unit / TX | **Setup:** `system_init_done=1`. **Stimulus:** Command $L=4$ packet. **Expected:** Buffers all 4 flits in `TX_COLLECT`, then injects `FLIT_HEAD`, 2 `FLIT_BODY`, real `FLIT_TAIL`. **Check:** SVA/BFM verifies canonical bit fields. |
| **TC-NI-02** | **NI Packet Disassembly (Cut-Through)** | Unit / RX | **Setup:** `RX_IDLE`. **Stimulus:** Stream $L=4$ flits into `out_local_*`. **Expected:** `rx_rsp_valid=1` on HEAD; `rx_data_valid` streams BODY/TAIL. **Check:** Scoreboard matches metadata & payload. |
| **TC-NI-03** | **`FLIT_SINGLE` & Upper 4-Bit Payload (F-R2-02)** | Unit / Dual | **Setup:** `L=1`. **Stimulus:** Send `tx_head_payload = 14'h2AAA` and `14'h1555`. **Expected:** `FLIT_SINGLE` injected; `rx_head_payload[13:0]` matches all 14 bits. **Check:** Zero truncation of `[13:10]`. |
| **TC-NI-04** | **Minimum Multi-Flit Packet ($L=2$)** | Unit / Dual | **Setup:** `L=2`. **Stimulus:** 10-bit HEAD + 22-bit TAIL (32-bit word). **Expected:** Zero BODY flits; `rx_head_payload[9:0]` + `rx_data[21:0]` reconstruct 32-bit word. **Check:** Bit-exact scoreboard match. |
| **TC-NI-05** | **Maximum 16-Flit Cut-Through RX (F-01)** | Unit / Dual | **Setup:** 4-flit RX `input_fifo`, endpoint ready. **Stimulus:** Stream $L=16$ packet. **Expected:** Immediate cut-through delivery; zero deadlock. **Check:** Scoreboard verifies all 16 flits; SVA checks `fifo_count <= 1`. |
| **TC-NI-06** | **Payload Boundary & Partial Padding** | Unit / Dual | **Setup:** `L=3, 16`. **Stimulus:** All-zeros, all-ones, checkerboards, and zero-padded partial final word. **Expected:** Exact preservation of all bits. **Check:** Scoreboard bit-exact check. |
| **TC-NI-07** | **Real `FLIT_TAIL` Under TX Backpressure (F-R2-01)** | Unit / TX | **Setup:** `TX_INJECT` active. **Stimulus:** Deassert `in_local_ready=0` when real `FLIT_TAIL` is at `in_local`. **Expected:** `in_local_valid` & `in_local_data` held stable until `in_local_ready=1`. **Check:** `tx_done` pulses only on handshake. |
| **TC-NI-08** | **RX Endpoint Backpressure at All Phases (F-01)** | Unit / RX | **Setup:** $L=16$ packet arriving. **Stimulus:** Deassert `rx_rsp_ready` on HEAD, `rx_data_ready` on BODY 1, mid-BODY, and TAIL. **Expected:** RX FIFO absorbs up to 4 flits, deasserts `out_local_ready=0`, resumes cleanly. **Check:** Zero flit loss/corruption. |
| **TC-NI-09** | **Endpoint TX Bubbles During `TX_COLLECT`** | Unit / TX | **Setup:** `L=4`. **Stimulus:** Endpoint pauses `tx_data_valid` for 10 cycles (< `ENDPOINT_HANG_TIMEOUT`). **Expected:** NI waits in `TX_COLLECT` with zero mesh flits injected, then completes normally. **Check:** Zero `tx_error`. |
| **TC-NI-10** | **Router RX Bubbles During Cut-Through** | Unit / RX | **Setup:** $L=6$ arriving. **Stimulus:** Router pauses `out_local_valid` for 10 cycles between flits. **Expected:** RX NI holds context in `RX_STREAM_BODY` and completes on `FLIT_TAIL`. **Check:** Zero framing error. |
| **TC-NI-11** | **Consecutive Back-to-Back Transactions** | Unit / System | **Setup:** Continuous endpoint stream. **Stimulus:** 50 back-to-back packets. **Expected:** Clean `TX_IDLE` transitions; `tx_done` pulses once per packet. **Check:** 50/50 packets verified. |
| **TC-NI-12** | **Simultaneous Full-Duplex TX and RX at One NI** | Unit / Dual | **Setup:** Node 0 TX & RX active. **Stimulus:** Transmit $L=8$ while simultaneously receiving $L=8$ with TX backpressured. **Expected:** RX completes unaffected by TX stall. **Check:** Zero cross-path blocking. |
| **TC-NI-13** | **Independent Multi-NI Injection (F-02/F-R2-03)** | 2×2 System | **Setup:** `system_init_done=1`. **Stimulus:** All 4 NIs assert `tx_req_valid` on same cycle. **Expected:** All 4 `tx_req_ready` assert HIGH concurrently. **Check:** Zero false quiescence gating. |
| **TC-NI-14** | **`system_init_done` Stability During Traffic** | 2×2 System | **Setup:** Post-reset init complete. **Stimulus:** Heavy multi-node traffic. **Expected:** `system_init_done` stays `1'b1` continuously. **Check:** SVA `p_system_init_done_stability`. |
| **TC-NI-15** | **`system_quiescent` Active & Drain Transitions** | 2×2 System | **Setup:** System wrapper. **Stimulus:** Burst traffic through `TX_COLLECT`, `TX_INJECT`, skid, and `RX`, then drain. **Expected:** `system_quiescent=0` during active/buffered traffic; `1` only after full drain. **Check:** SVA/monitor check. |
| **TC-NI-16** | **4-Way Hotspot Contention** | 4×4 System | **Setup:** 4×4 mesh. **Stimulus:** Nodes 0, 2, 8, 15 send $L=4$ packets to Node 5 $(1,1)$. **Expected:** Fair round-robin delivery without deadlock or starvation. **Check:** 16/16 flits received cleanly. |
| **TC-NI-17** | **Invalid Destination Rejection** | Unit / TX | **Setup:** `TX_IDLE`. **Stimulus:** `tx_dest_x >= MESH_WIDTH`. **Expected:** `tx_error=1` pulse, `tx_done=0`, zero flits injected. **Check:** SVA `p_invalid_no_inject`. |
| **TC-NI-18** | **Invalid Packet Length Rejection** | Unit / TX | **Setup:** `TX_IDLE`. **Stimulus:** `tx_len == 0` and `tx_len == 17`. **Expected:** `tx_error=1` pulse, `tx_done=0`, zero flits injected. **Check:** SVA `p_invalid_no_inject`. |
| **TC-NI-19** | **Abort After HEAD Acceptance (`TX_COLLECT`) (F-R2-01)** | Unit / TX | **Setup:** `L=4`. **Stimulus:** Accept `tx_req`, then stall `tx_data_valid=0` before first BODY for `ENDPOINT_HANG_TIMEOUT` cycles. **Expected:** `TX_ABORT` flushes local buffer, pulses `tx_error=1`, injects **0 flits** into router. **Check:** `in_local_valid == 0`; no ORC lock. |
| **TC-NI-20** | **Abort During BODY & Before TAIL (F-R2-01)** | Unit / TX | **Setup:** `L=4`. **Stimulus:** (a) Stall mid-BODY; (b) Stall after final BODY (`collect_idx == L`) before TAIL for `ENDPOINT_HANG_TIMEOUT` cycles. **Expected:** Local `TX_ABORT` flushes buffer, pulses `tx_error=1`, injects **0 flits**; destination sees nothing. **Check:** Zero fabricated `FLIT_TAIL`. |
| **TC-NI-21** | **Abort Under Backpressure & Router Isolation (F-R2-01)** | 2×2 System | **Setup:** `in_local_ready=0` while endpoint stalls in `TX_COLLECT`. **Stimulus:** Expire `ENDPOINT_HANG_TIMEOUT`. **Expected:** Local `TX_ABORT` completes in 1 cycle independently of `in_local_ready`; 0 flits enter mesh; router `status_framing_err == 0`. **Check:** No path corruption. |
| **TC-NI-22** | **Abort Racing with Real `FLIT_TAIL` (F-R2-01)** | Unit / TX | **Setup:** `L=4`. **Stimulus:** Endpoint presents real `FLIT_TAIL` on cycle `ENDPOINT_HANG_TIMEOUT - 1`. **Expected:** `tx_data_fire` wins race; packet enters `TX_INJECT`, delivers valid packet, `tx_error=0`, `tx_done=1`. **Check:** Scoreboard receives valid packet. |
| **TC-NI-23** | **Malformed Framing Rejection at Destination** | Unit / RX | **Setup:** `RX_IDLE` / `RX_STREAM`. **Stimulus:** Inject ANOM-01, ANOM-04, ANOM-07 directly at router egress. **Expected:** Destination NI asserts `rx_error=1` and `status_framing_err != 0`; scoreboard flags invalid packet. **Check:** Corrupted packet rejected. |
| **TC-NI-24** | **Reset During `TX_COLLECT`, `TX_INJECT`, `TX_ABORT`, `RX`** | Unit / System | **Setup:** Active TX/RX/abort. **Stimulus:** Assert `rst_n=0` mid-transfer. **Expected:** All buffers (`TX_PKT_BUF`, skid, `RX_FIFO`) and FSMs clear immediately; `system_init_done` re-asserts post-reset. **Check:** Clean post-reset traffic. |
| **TC-NI-25** | **Router Watchdog Interaction (F-R2-01)** | 2×2 System | **Setup:** Packet in `TX_INJECT`, destination endpoint stalled past `HANG_TIMEOUT_CYCLES`. **Expected:** Router ORC asserts `hang_alert=1`, while NI `TX_INJECT` holds `in_local_valid` stable without dropping/aborting real TAIL; clears upon sink resume. **Check:** Ready/valid preserved. |
| **TC-NI-26** | **Local `tx_done` vs. End-to-End Completion (F-04)** | Dual / System | **Setup:** 2×2 mesh. **Stimulus:** Send request packet and wait for application response packet with matching `pkt_id`. **Expected:** `tx_done` pulses on local router handoff; end-to-end completion correlated on RX response. **Check:** Distinct timestamps verified. |
| **TC-NI-27** | **2-Entry Skid Simultaneous Push/Pop (F-R2-04)** | Unit / TX | **Setup:** `TX_INJECT` streaming $L=16$. **Stimulus:** `in_local_ready=1` continuously and alternating. **Expected:** 1 flit/cycle sustained throughput with simultaneous push/pop (`skid_count` stays `1`). **Check:** Zero drops/duplication; no combinational loop. |
| **TC-NI-28** | **Skid-Buffer Full & Empty Transitions (F-R2-04)** | Unit / TX | **Setup:** `TX_INJECT`. **Stimulus:** Hold `in_local_ready=0` until `skid_count == 2` (`full`), then release to `0` (`empty`). **Expected:** `skid_count` transitions `0 -> 1 -> 2 -> 1 -> 0` cleanly. **Check:** Exact flit order preserved. |
| **TC-NI-29** | **RX FIFO Simultaneous Push/Pop Occupancy (F-R2-05)** | Unit / RX | **Setup:** $L=16$ cut-through RX. **Stimulus:** Continuous push/pop. **Expected:** `fifo_count` transitions `0 -> 1 -> 1 ... -> 1 -> 0` (stays `1` on `2'b11`). **Check:** Matches `input_fifo.sv` RTL semantics. |
| **TC-NI-30** | **2×2 & 4×4 Full Grid All-Pairs Sweeps** | 2×2 & 4×4 | **Setup:** Full NI+Mesh system. **Stimulus:** 12-pair (2×2) and 240-pair (4×4) sweeps across $L \in \{1, 2, 4, 8, 16\}$. **Expected:** 100% bit-exact payload delivery, 0 interleaving violations. **Check:** Scoreboard 100% match. |

---

### 3. Independent Scoreboard Architecture (Cut-Through Aware)

```mermaid
flowchart TD
    subgraph Scoreboard["Cut-Through Aware Scoreboard Architecture"]
        EXP_Q["Expected Packet Queue (Record: sx, sy, dx, dy, pid, L, Full Payload)"]
        RX_TRACK["Active RX Packet Tracker (per Node)"]
        COMP["Bit-Exact Payload & Latency Comparator"]
        INT_GUARD["Hardware Interleaving Monitor"]
    end

    EP_TX["Endpoint TX Monitor (tx_req_valid && tx_req_ready; cancelled on tx_error)"] -->|Enqueue Complete Tx| EXP_Q
    
    EP_RX_HEAD["Endpoint RX Header Monitor (rx_rsp_valid && rx_rsp_ready)"] -->|Init Active Context| RX_TRACK
    EP_RX_DATA["Endpoint RX Data Monitor (rx_data_valid && rx_data_ready)"] -->|Append Streamed Word| RX_TRACK
    
    RX_TRACK -->|On rx_last && !rx_error| COMP
    EXP_Q --> COMP
    
    ROUTER_EGR["Router Local Egress (out_local_*)"] --> INT_GUARD
    
    COMP -->|Match / Mismatch| VERDICT["Pass / Fail Report"]
    INT_GUARD -->|Zero Violations Required| VERDICT
```

- **Aborted Transaction Accounting:** If an endpoint transaction aborts locally in `TX_COLLECT` (`tx_error == 1`), the scoreboard removes the pending expected entry and verifies that **zero** flits were injected into the router.
- **Cut-Through Reassembly:** Captures header (`rx_head_payload[13:0]`) on `rx_rsp_valid && rx_rsp_ready` and appends `rx_data[21:0]` on each `rx_data_valid && rx_data_ready` until `rx_last`.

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

// 3. SVA: Local TX Abort on Watchdog Expiry injects ZERO flits (F-R2-01)
property p_tx_abort_no_inject;
    @(posedge clk) disable iff (!rst_n)
    (tx_state == TX_ABORT) |-> (tx_error && !in_local_valid);
endproperty
assert property (p_tx_abort_no_inject) else $error("[SVA FAIL] TX_ABORT injected flit into router!");

// 4. SVA: tx_done and tx_error are mutually exclusive; tx_done pulses 1 cycle
property p_tx_done_mutex_pulse;
    @(posedge clk) disable iff (!rst_n)
    tx_done |-> (!tx_error ##1 !tx_done);
endproperty
assert property (p_tx_done_mutex_pulse) else $error("[SVA FAIL] tx_done pulse/mutex invariant violated!");
```
