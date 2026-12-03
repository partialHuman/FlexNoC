# FlexNoC v0.3.0 — Network Interface (NI) Architecture Specification
## Milestone M5: Network Interface Architecture & System-Level Integration

**Document Version:** 1.2.0 (Second Remediation — F-R2-01 through F-R2-06)  
**Status:** Architecture Specification  
**Date:** 2026-12-03  
**Target Milestone:** M5 Second Architecture Remediation  

---

### 1. Executive Overview & Architectural Scope

The FlexNoC v0.3.0 **Network Interface (NI)** (`flexnoc_ni.sv`) connects high-level client processing endpoints (such as CPU cores, DMA engines, hardware accelerators, or memory controllers) to the underlying wormhole NoC transport fabric.

In Milestone M5, the Network Interface fulfills six foundational architectural pillars:
1. **Transaction Decoupling:** Shields the client endpoint from the low-level 32-bit flit framing format, length encoding arithmetic, and multi-hop router credit protocols.
2. **Store-and-Forward TX Admission & Bounded Injection (TX — Remediating F-R2-01):** Collects and validates all $L \in [1, 16]$ flits of an endpoint transaction in a local 16-flit TX packet buffer before injecting `FLIT_HEAD` into the mesh. Once complete, the NI streams `HEAD -> BODY* -> TAIL` autonomously into the router Local ingress port without further endpoint stall dependency.
3. **Pipelined Cut-Through Egress Streaming (RX — Remediating F-01):** Decodes arriving packets from the router Local egress port and streams them immediately to the endpoint as flits arrive, using the internal 4-flit RX FIFO strictly as an elastic rate-matching buffer. This guarantees that multi-flit packets up to the maximum 16-flit boundary ($L=16$) stream continuously without deadlock or buffer overflow.
4. **Independent Full-Duplex Concurrency:** Completely decouples transmit (TX) and receive (RX) data paths, ensuring that backpressure on an outgoing transfer cannot prevent the node from absorbing incoming traffic.
5. **Decoupled System Readiness Hierarchy (Remediating F-02 & F-R2-03):** Uses M4 `mesh_ready` (preserved), a system-wrapper `system_init_done` latched initialization signal, a system-wrapper `system_quiescent` diagnostic signal, and independent local `tx_req_ready` handshakes for concurrent multi-node injection.
6. **Robustness & Anomaly Containment:** Detects canonical framing anomalies (ANOM-01 through ANOM-09), isolates endpoint stalls locally via `ENDPOINT_HANG_TIMEOUT` before any mesh reservation is acquired, and never fabricates emergency `FLIT_TAIL` flits.

```mermaid
flowchart LR
    subgraph Endpoint["Application Endpoint"]
        APP_TX["Endpoint TX Core"]
        APP_RX["Endpoint RX Core"]
    end

    subgraph NI["FlexNoC Network Interface (flexnoc_ni)"]
        subgraph TX_PATH["Transmit (TX) Engine"]
            TX_CTRL["TX Collector & Injector FSM"]
            TX_WD["Endpoint TX Watchdog"]
            TX_PKT_BUF["TX Packet Buffer (Depth=16)"]
            TX_BUF["TX Skid Buffer (2-Entry)"]
        end
        subgraph RX_PATH["Receive (RX) Engine"]
            RX_FIFO["RX Elastic FIFO (Depth=4)"]
            RX_CTRL["Cut-Through RX Streamer & Checker"]
        end
        NI_CFG["NI Control & Readiness Logic"]
    end

    subgraph Router["FlexNoC Router (Local Port)"]
        LOC_IN["in_local_data/valid/ready"]
        LOC_OUT["out_local_data/valid/ready"]
    end

    APP_TX -->|"tx_req / tx_data"| TX_CTRL
    TX_CTRL <--> TX_WD
    TX_CTRL --> TX_PKT_BUF
    TX_PKT_BUF --> TX_BUF
    TX_BUF --> LOC_IN

    LOC_OUT --> RX_FIFO
    RX_FIFO --> RX_CTRL
    RX_CTRL -->|"rx_rsp / rx_data"| APP_RX

    NI_CFG <--> TX_CTRL
    NI_CFG <--> RX_CTRL
```

---

### 2. Functional Decomposition & Module Responsibilities

The `flexnoc_ni` module comprises five internal sub-components:

#### 2.1 Endpoint Transaction Interface (ETI)
- **Role:** High-level transaction boundary facing the processing endpoint.
- **Responsibilities:**
  - Manages latency-insensitive ready/valid handshakes for transmit requests (`tx_req_*`), transmit data words (`tx_data_*`), receive packet headers (`rx_rsp_*`), and receive payload words (`rx_data_*`).
  - Distinguishes **local injection handoff completion** (`tx_done`) from **end-to-end receipt acknowledgment** (which requires an application-layer response packet).

#### 2.2 Packetizer & Header Generation Engine
- **Role:** Generates canonical FlexNoC flits from transaction commands.
- **Responsibilities:**
  - Encodes packet length: wire length $len\_enc = 4'(L - 1)$ for multi-flit ($L \in [2, 16]$); autonomous single-flit formatting for $L = 1$.
  - Injects physical source coordinates $(NI\_NODE\_X, NI\_NODE\_Y)$ into header flits.
  - Implements the canonical framing format from `flexnoc_pkg.sv`:
    - `FLIT_HEAD`: Injects 10-bit payload `[9:0]`.
    - `FLIT_BODY` / `FLIT_TAIL`: Injects 22-bit payload `[21:0]`.
    - `FLIT_SINGLE`: Injects 14-bit payload `[13:0]`.

#### 2.3 Transmit Buffer & Router Injection Stage (Addressing F-05 & F-R2-04)
- **Role:** Buffers and decouples packet flits driving `in_local_data/valid/ready`.
- **Architectural Tradeoff & Selection (2-Entry Registered Skid Buffer):**
  - Because the router Local ingress port already instantiates a 4-flit synchronous FIFO (`flexnoc_router.u_fifo_local`), instantiating a redundant 4-flit FIFO on the injection output adds unnecessary storage.
  - A 1-entry registered skid buffer without combinational bypass halves sustained throughput (1 flit / 2 cycles), while a 1-entry buffer with combinational bypass creates a combinational path from `in_local_ready` to internal `tx_inject_ready`.
  - **Selected Architecture:** A **2-entry registered skid buffer** (`skid_count[1:0]`, `wr_ptr`, `rd_ptr`, 2 × 32-bit registers; analytical estimate: 68 FFs).
    - **Push:** `push_fire = push_valid && (skid_count < 2'd2)`.
    - **Pop:** `pop_fire = (skid_count > 2'd0) && in_local_ready` (`in_local_valid = (skid_count > 2'd0)`).
    - **Simultaneous Push & Pop:** `skid_count` remains unchanged (`1 -> 1`), achieving **100% sustained 1 flit/cycle throughput** with **zero combinational `in_local_ready` path**.
    - **Empty / Full / Reset:** Empty when `skid_count == 0`; full when `skid_count == 2`; reset synchronously/asynchronously clears `skid_count <= 0`, `wr_ptr <= 0`, `rd_ptr <= 0`.

#### 2.4 Router Ejection Ingestion Stage
- **Role:** Ingests raw flits from `out_local_data/valid/ready`.
- **Responsibilities:**
  - Sinks flits into a dedicated 4-flit elastic FIFO (`input_fifo.sv`).
  - Asserts backpressure (`out_local_ready = 1'b0`) into the router local egress only when the elastic buffer is completely full ($count == 4$).

#### 2.5 Cut-Through RX Streamer & Reassembly Engine (Addressing F-01)
- **Role:** Pipelined packet decoding, framing validation, and cut-through streaming.
- **Responsibilities:**
  - Decodes `FLIT_HEAD` as soon as it reaches the head of the RX elastic FIFO and immediately presents `rx_rsp_valid = 1` and packet metadata to the endpoint.
  - Streams subsequent `FLIT_BODY` and `FLIT_TAIL` flits directly to the endpoint as they arrive from the network via `rx_data_valid && rx_data_ready`.
  - Performs real-time anomaly detection against rules ANOM-01 through ANOM-09.

---

### 3. Transmit (TX) Architecture, Abort Recovery & Flow Control (Remediating F-R2-01)

#### 3.1 Architectural Evaluation of Abort / Recovery Candidates
When an endpoint stalls mid-packet, an architectural mechanism is required to prevent permanent wormhole deadlock without silently delivering truncated or fabricated packets. Four candidates were evaluated:

1. **Candidate A — Emergency `FLIT_TAIL` Injection (Prior Design — REJECTED):**
   - *Mechanism:* Inject a synthesized `FLIT_TAIL` after `ENDPOINT_HANG_TIMEOUT` cycles.
   - *Rejection Reason:* Canonical `flexnoc_pkg.sv` `FLIT_TAIL` has no abort bit (all four 2-bit `flit_type_e` values are allocated). If the endpoint stalls in `TX_TAIL`, an emergency `FLIT_TAIL` matches `decoded_len` and `pkt_id`, causing the destination NI to accept fabricated payload data as a valid packet (`rx_error = 0`). Stalling earlier trips sticky `status_framing_err` (`ANOM-01`) across intermediate routers.
2. **Candidate B — 1-Bit `abort` Sideband Propagated Through Mesh (REJECTED):**
   - *Mechanism:* Add a 33rd `abort` bit to all router FIFOs, crossbars, IPCs, ORCs, and inter-router links.
   - *Rejection Reason:* Breaks compatibility with the frozen M1–M4 router and mesh RTL (`flexnoc_router.sv`, `mesh_top.sv`), requiring invasive RTL and verification rework across all prior milestones.
3. **Candidate C — Separate Abort Control Transaction (REJECTED):**
   - *Mechanism:* Inject an emergency `FLIT_TAIL` followed by a `FLIT_SINGLE` abort packet.
   - *Rejection Reason:* The destination NI already completes and delivers the truncated packet (`rx_last = 1`, `rx_error = 0`) upon `FLIT_TAIL` arrival before the abort control packet arrives, and intervening packets from other sources can interleave between them.
4. **Candidate D — Store-and-Forward TX Packet Admission with Local Abort (SELECTED):**
   - *Mechanism:* The NI collects and validates all $L$ flits of an endpoint transaction in a local 16-flit TX packet buffer (`TX_COLLECT`) **before** injecting `FLIT_HEAD` into the router Local ingress port (`TX_INJECT`).
   - *Satisfaction of All 9 Recovery Requirements:*
     - Zero flits enter the mesh until the entire packet (including the real `FLIT_TAIL`) is locally buffered.
     - If the endpoint stalls after `tx_req` acceptance (before first BODY, mid-BODY, or before final TAIL) and `ENDPOINT_HANG_TIMEOUT` expires, the NI asserts `tx_error = 1`, flushes the local TX packet buffer, and returns to `TX_IDLE`. **No router ORC reservation was ever acquired, no dummy `FLIT_TAIL` is fabricated, and no partial packet can ever reach a destination.**
     - Once all $L$ flits are buffered, the NI enters `TX_INJECT` and streams `HEAD -> BODY* -> TAIL` into the 2-entry TX skid buffer autonomously, obeying strict ready/valid stability under downstream backpressure (`in_local_ready == 0`) until the real `FLIT_TAIL` is accepted.
     - 100% compatible with existing M1–M4 `flexnoc_router` and `mesh_top` RTL without modifying any router or mesh signals.

#### 3.2 TX State Machine Specification
The Transmit Engine operates as a 4-state finite state machine:

```mermaid
stateDiagram-v2
    [*] --> TX_IDLE
    
    TX_IDLE --> TX_INJECT   : tx_req_fire && (len == 1)
    TX_IDLE --> TX_COLLECT  : tx_req_fire && (len > 1)
    
    TX_COLLECT --> TX_COLLECT : tx_data_fire && (collect_idx < len)
    TX_COLLECT --> TX_INJECT  : tx_data_fire && (collect_idx == len)
    TX_COLLECT --> TX_ABORT   : watchdog_timeout
    
    TX_ABORT --> TX_IDLE      : local_buf_flushed (tx_error=1)
    
    TX_INJECT --> TX_INJECT   : inject_idx < len (or skid not empty)
    TX_INJECT --> TX_IDLE     : real_tail_accepted_by_router (tx_done=1)
```

#### 3.3 State Transitions & Operation
1. **`TX_IDLE`:**
   - Awaits `tx_req_valid` from the endpoint (`tx_req_ready = system_init_done && tx_pkt_buf_empty && !skid_valid`).
   - Validates $L \in [1, 16]$ and $(dx < MESH\_WIDTH, dy < MESH\_HEIGHT)$. If invalid, pulses `tx_error = 1` and remains in `TX_IDLE`.
   - Upon acceptance (`tx_req_valid && tx_req_ready`):
     - If $L == 1$: formats `FLIT_SINGLE` into the TX packet buffer and transitions immediately to `TX_INJECT`.
     - If $L \ge 2$: formats `FLIT_HEAD` into entry 0 of the TX packet buffer, sets `collect_idx = 2`, and transitions to `TX_COLLECT`.
2. **`TX_COLLECT`:**
   - Asserts `tx_data_ready = 1'b1` (buffer has space for up to 16 flits).
   - Each `tx_data_valid && tx_data_ready` pushes `FLIT_BODY` (`collect_idx < L`) or the real `FLIT_TAIL` (`collect_idx == L`) into the TX packet buffer and resets the watchdog counter.
   - When `collect_idx == L` is accepted, transitions to `TX_INJECT` (with all $L$ flits guaranteed complete).
3. **`TX_ABORT`:**
   - Entered exclusively from `TX_COLLECT` if `tx_data_valid == 0` for `ENDPOINT_HANG_TIMEOUT` consecutive cycles.
   - Asserts `tx_error = 1` for 1 cycle, synchronously flushes the local TX packet buffer (`buf_count <= 0`), and returns to `TX_IDLE`. Zero flits are injected into the router.
4. **`TX_INJECT`:**
   - Autonomously drains all $L$ flits (`HEAD`, `BODY*`, real `TAIL`) from the TX packet buffer through the 2-entry TX skid buffer to `in_local_data/valid/ready`.
   - Endpoint stalls no longer affect this phase. Under router backpressure (`in_local_ready == 0`), `in_local_valid` and `in_local_data` (including the real `FLIT_TAIL`) remain strictly stable until accepted.
   - Once the real `FLIT_TAIL` (or `FLIT_SINGLE`) handshakes at `in_local_valid && in_local_ready` (or enters the skid buffer if `tx_done` is defined on router `in_local` handshake—specifically on `in_local_valid && in_local_ready` for the final flit), `tx_done` pulses high for 1 cycle and the FSM returns to `TX_IDLE`.

#### 3.4 Watchdog & Reset Interactions
- **Endpoint Watchdog (`ENDPOINT_HANG_TIMEOUT = 500`):** Monitors only `TX_COLLECT` while waiting for `tx_data_valid`. Never fires during `TX_INJECT` (downstream router backpressure is handled by ready/valid, not aborted).
- **Router Watchdog (`HANG_TIMEOUT_CYCLES = 10000`):** Because `TX_INJECT` streams complete packets without endpoint bubbles, router ORCs experience stalls only under genuine downstream network/endpoint backpressure.
- **Bounded Progress Assumption:** Recovery of an active `TX_INJECT` transfer is bounded provided downstream routers and destination endpoints sink flits in finite time (standard Dally-Seitz consumption assumption). Under permanent downstream backpressure, `TX_INJECT` holds `in_local_valid` stable until `rst_n = 0`.
- **Reset During `TX_COLLECT` / `TX_ABORT` / `TX_INJECT`:** `rst_n = 0` immediately clears `TX_PKT_BUF`, the 2-entry skid buffer, the watchdog counter, and returns the FSM to `TX_IDLE`.

#### 3.5 Local Injection Completion vs. End-to-End Acknowledgment (Resolving F-04)
- **`tx_done` Scope:** Pulses for 1 clock cycle strictly when the packet's real `FLIT_TAIL` (or `FLIT_SINGLE`) handshakes at `in_local_valid && in_local_ready`. Mutually exclusive with `tx_error`.
- **End-to-End Completion:** FlexNoC is a connectionless datagram fabric; end-to-end confirmation requires an application-level response packet from the destination endpoint correlated via `tx_pkt_id`.

---

### 4. Receive (RX) Architecture & Cut-Through Streaming (Resolving F-01)

#### 4.1 Root Cause of F-01 & Architectural Solution
- **Defect in Prior Text:** Describing the RX path as waiting for `FLIT_TAIL` before asserting `rx_rsp_valid` required the NI to accumulate all $L$ flits in its receive buffer. For $L > 4$, the 4-flit RX FIFO filled up, backpressured the router, and deadlocked the network because `FLIT_TAIL` could never be injected into the full FIFO.
- **Remediated Cut-Through Architecture:**
  - The 4-flit RX FIFO serves strictly as an **elastic decoupling buffer**, absorbing rate mismatches between the router egress and the endpoint.
  - The RX engine operates in **Pipelined Cut-Through mode**:
    1. `FLIT_HEAD` arrives $\to$ Immediately validates framing and asserts `rx_rsp_valid = 1` with metadata to the endpoint.
    2. Once the endpoint handshakes the header (`rx_rsp_valid && rx_rsp_ready`), subsequent `FLIT_BODY` flits are streamed to the endpoint via `rx_data_valid && rx_data_ready` **as they emerge from the RX FIFO**.
    3. `FLIT_TAIL` is streamed with `rx_last = 1` and `rx_data_valid = 1`. Handshake fire completes the transaction and returns the RX FSM to `RX_IDLE`.

```mermaid
stateDiagram-v2
    [*] --> RX_IDLE
    
    RX_IDLE --> RX_DELIVER_SINGLE : ftype == FLIT_SINGLE
    RX_IDLE --> RX_DELIVER_HEAD   : ftype == FLIT_HEAD
    RX_IDLE --> RX_ERROR          : ftype == FLIT_BODY || FLIT_TAIL (Orphan)
    
    RX_DELIVER_SINGLE --> RX_IDLE : rx_rsp_valid && rx_rsp_ready
    
    RX_DELIVER_HEAD --> RX_STREAM_BODY : (rx_rsp_fire) && (len > 2)
    RX_DELIVER_HEAD --> RX_STREAM_TAIL : (rx_rsp_fire) && (len == 2)
    
    RX_STREAM_BODY --> RX_STREAM_BODY : (data_fire) && (flit_idx < len - 1)
    RX_STREAM_BODY --> RX_STREAM_TAIL : (data_fire) && (flit_idx == len - 1)
    RX_STREAM_BODY --> RX_ERROR       : Framing Anomaly (ID Mismatch / Early Tail)
    
    RX_STREAM_TAIL --> RX_IDLE        : (data_fire && rx_last) -> Packet Done!
    RX_STREAM_TAIL --> RX_ERROR       : Framing Anomaly
    
    RX_ERROR --> RX_IDLE              : Error reported / Reset
```

#### 4.2 RX State Machine Definitions
1. **`RX_IDLE`:**
   - Awaits arriving flit at the head of the RX FIFO (`!rx_fifo_empty`).
   - If `FLIT_SINGLE`: Latches source $(sx, sy)$, $pid$, single payload. Moves to `RX_DELIVER_SINGLE`.
   - If `FLIT_HEAD`: Extracts $(sx, sy)$, $pid$, decodes $L = decode\_pkt\_len(len\_enc)$, latches `head_payload[9:0]`. Sets `flit_idx = 2`. Moves to `RX_DELIVER_HEAD`.
   - If `FLIT_BODY` or `FLIT_TAIL`: Flags ANOM-04 (Orphan Body) or ANOM-05 (Orphan Tail). Moves to `RX_ERROR`.
2. **`RX_DELIVER_SINGLE` (Resolving F-R2-02):**
   - Asserts `rx_rsp_valid = 1`, `rx_len = 1`, `rx_last = 1`, and `rx_head_payload[13:0] = flit[13:0]` (preserving all 14 bits of `SINGLE_PAYLOAD_WIDTH` defined in `flexnoc_pkg.sv`).
   - When endpoint accepts (`rx_rsp_ready == 1`), pops `FLIT_SINGLE` from RX FIFO and returns to `RX_IDLE`.
3. **`RX_DELIVER_HEAD`:**
   - Asserts `rx_rsp_valid = 1` with packet metadata (`rx_src_x`, `rx_src_y`, `rx_pkt_id`, `rx_len`, `rx_head_payload = {4'b0000, flit[9:0]}`).
   - When the endpoint handshakes (`rx_rsp_ready == 1`):
     - If $L == 2$: Transitions to `RX_STREAM_TAIL`.
     - If $L > 2$: Transitions to `RX_STREAM_BODY`.
4. **`RX_STREAM_BODY`:**
   - When a flit is available in the RX FIFO:
     - Verifies `ftype == FLIT_BODY` and `flit.pkt_id == latched_pid`. If mismatch, moves to `RX_ERROR`.
     - Asserts `rx_data_valid = 1`, `rx_data = flit[21:0]`, `rx_last = 0`.
     - When endpoint accepts (`rx_data_ready == 1`): pops flit from RX FIFO, increments `flit_idx <= flit_idx + 1`.
     - When `flit_idx == L - 1`: transitions to `RX_STREAM_TAIL`.
5. **`RX_STREAM_TAIL`:**
   - When a flit is available in the RX FIFO:
     - Verifies `ftype == FLIT_TAIL` and `flit.pkt_id == latched_pid`. If mismatch, moves to `RX_ERROR`.
     - Asserts `rx_data_valid = 1`, `rx_data = flit[21:0]`, `rx_last = 1`.
     - When endpoint accepts (`rx_data_ready == 1`): pops tail flit from RX FIFO, releases packet reservation context, and returns to `RX_IDLE`.
6. **`RX_ERROR`:**
   - Asserts `rx_error = 1` to the endpoint and logs anomaly code in `status_framing_err`.
   - Drains corrupted flits until a valid packet boundary is encountered, then returns to `RX_IDLE`.

#### 4.3 Architectural Proof: Zero Deadlock for 16-Flit Packets with Depth-4 FIFO
- **Theorem:** An $L=16$ packet will never deadlock in a 4-flit RX FIFO when cut-through streaming is used.
- **Proof:**
  1. Let the RX FIFO have capacity $C = 4$ flits.
  2. The packet consists of 16 flits: $F_1 = \text{HEAD}$, $F_2 \dots F_{15} = \text{BODY}$, $F_{16} = \text{TAIL}$.
  3. When $F_1$ arrives in the FIFO, `rx_rsp_valid` asserts to the endpoint in the same cycle (FWFT).
  4. **Case A (Endpoint Ready):** The endpoint handshakes $F_1$ immediately. $F_1$ is popped simultaneously as $F_2$ is pushed (`input_fifo.sv` `2'b11` simultaneous push/pop keeps `fifo_count` unchanged at `1`). Steady-state FIFO occupancy remains 1 flit until $F_{16}$ is popped (`fifo_count` returns to 0). Deadlock cannot occur.
  5. **Case B (Endpoint Stalls):** Suppose the endpoint stalls (`rx_data_ready = 0`) for $K$ cycles after accepting $F_1$. Arriving flits accumulate in the FIFO. If $K$ is large, occupancy reaches 4 flits. At occupancy 4, the FIFO deasserts `push_ready`, causing `out_local_ready = 0` to the router. The router cleanly holds remaining upstream flits in its internal crossbar buffers and inter-router links. The wormhole chain safely stalls. When the endpoint clears its stall (`rx_data_ready = 1`), the NI pops flits from the FIFO. Occupancy drops below 4, `out_local_ready` returns high, and the remaining upstream flits drain into the NI.
  6. In both cases, the FIFO never requires $C \ge L$ to complete a packet. Deadlock is impossible $\blacksquare$.

---

### 5. Readiness Hierarchy & Multi-Node Concurrency (Resolving F-02)

#### 5.1 The Concurrency Problem in Prior Text
In the original proposal, `system_ready` was an AND-reduction of `ni_ready` across all nodes, where `ni_ready` required `tx_state == TX_IDLE && rx_state == RX_IDLE`. Consequently, as soon as any single node began transmitting, global `system_ready` dropped to 0, falsely blocking all other nodes from injecting.

#### 5.2 Remediated Tri-Tier Readiness Architecture
The remediated architecture separates **System Reset Initialization**, **Runtime Quiescence Monitoring**, and **Local Admission Control**:

```mermaid
flowchart TD
    subgraph Tier1["Tier 1: Mesh Readiness (M4 Contract - Preserved)"]
        MR["mesh_ready = rst_n && (&router_ready_all)"]
    end

    subgraph Tier2["Tier 2: System Initialization Done (Latched)"]
        MR --> INIT_LATCH["system_init_done (Latches HIGH on first post-reset idle; clears ONLY on rst_n=0)"]
    end

    subgraph Tier3["Tier 3: Local Traffic Admission"]
        INIT_LATCH --> TX0["NI 0: tx_req_ready = system_init_done && (tx_state==IDLE)"]
        INIT_LATCH --> TX1["NI 1: tx_req_ready = system_init_done && (tx_state==IDLE)"]
        INIT_LATCH --> TXN["NI N: tx_req_ready = system_init_done && (tx_state==IDLE)"]
    end

    subgraph Diag["Diagnostic Monitoring (Independent)"]
        QUIESC["system_quiescent = mesh_quiescent && (&ni_idle_all)"]
    end
```

1. **`mesh_ready` (Tier 1 — Unchanged M4 Contract, Owned by `mesh_top`):**
   $$\text{mesh\_ready} = \text{rst\_n} \land \left( \bigwedge_{n=0}^{M \times N - 1} \text{router\_ready}[n] \right)$$
   Guarantees that all routers in the 2D grid have exited reset, emptied their buffers, and unlocked their crossbars.
2. **`ni_ready[n]` (Local NI Idle/Init Status, Owned by `flexnoc_ni[n]`):**
   $$\text{ni\_ready}[n] = \text{rst\_n} \land (\text{tx\_state}[n] == \text{TX\_IDLE}) \land (\text{rx\_state}[n] == \text{RX\_IDLE}) \land \text{tx\_pkt\_buf\_empty}[n] \land !\text{skid\_valid}[n] \land \text{rx\_fifo\_empty}[n]$$
3. **`system_init_done` (Tier 2 — Latched System Initialization, Owned by System Wrapper `mesh_ni_top`):**
   - Evaluated as:
     $$\text{system\_init\_done\_next} = \text{rst\_n} \land \left( \text{system\_init\_done} \lor (\text{mesh\_ready} \land \bigwedge_{n=0}^{M \times N - 1} \text{ni\_ready}[n]) \right)$$
   - **Crucial Behavior:** Once asserted after reset, `system_init_done` **remains strictly asserted during normal active packet traffic**. It deasserts only when a hardware reset (`rst_n = 0`) occurs.
4. **Local Admission Readiness (`tx_req_ready[n]` — Tier 3, Owned by `flexnoc_ni[n]`):**
   - Each individual endpoint admits traffic based solely on its local NI readiness:
     $$\text{tx\_req\_ready}[n] = \text{system\_init\_done} \land (\text{tx\_state}[n] == \text{TX\_IDLE}) \land \text{tx\_pkt\_buf\_empty}[n] \land !\text{skid\_valid}[n]$$
   - Node 0 transmitting a packet has **zero impact** on Node 1's `tx_req_ready`. Multiple nodes can initiate transactions simultaneously in the same clock cycle.
5. **`system_quiescent` (Diagnostic Status Only, Owned by System Wrapper `mesh_ni_top`):**
   - A real-time system-wrapper diagnostic output (not a per-NI port) indicating whether the entire network is currently 100% idle:
     $$\text{system\_quiescent} = \text{mesh\_ready} \land \left( \bigwedge_{n=0}^{M \times N - 1} \text{ni\_ready}[n] \right)$$
   - Intended for power-down management, clock gating, and testbench completion detection. It never gates `tx_req_ready[n]`.

| Signal | Owner Module | Category | Gated by Other Nodes' Traffic? |
|---|---|---|:---:|
| `mesh_ready` | `mesh_top` (M4) | Mesh Initialization / Quiescence | Yes (Router-level) |
| `ni_ready[n]` | `flexnoc_ni[n]` | Local NI Idle Status | No |
| `system_init_done` | `mesh_ni_top` (System Wrapper) | Latched Initialization Complete | No (Latched) |
| `system_quiescent` | `mesh_ni_top` (System Wrapper) | Global Quiescence Diagnostic | Yes (Diagnostic only) |
| `tx_req_ready[n]` | `flexnoc_ni[n]` | Local Transaction Admission | **No** |

---

### 6. Endpoint Payload Adaptation & `FLIT_SINGLE` Symmetry (Addressing F-06 & F-R2-02)

To support full 14-bit `FLIT_SINGLE` symmetry and 32-bit word alignment while strictly preserving canonical `flexnoc_pkg.sv` wire framing:
- **Canonical Payload Capacities:**
  - `FLIT_HEAD`: 10 payload bits (`[9:0]`).
  - `FLIT_BODY` / `FLIT_TAIL`: 22 payload bits (`[21:0]`).
  - `FLIT_SINGLE`: 14 payload bits (`[13:0]`).
- **Unified 14-Bit Header Payload Port (`tx_head_payload[13:0]` / `rx_head_payload[13:0]`):**
  - For $L=1$ (`FLIT_SINGLE`): All 14 bits `[13:0]` are carried symmetrically across `tx_head_payload[13:0]` $\to$ `flit[13:0]` $\to$ `rx_head_payload[13:0]`. Zero bits are discarded.
  - For $L \ge 2$ (`FLIT_HEAD`): Bits `[9:0]` carry the 10-bit `FLIT_HEAD` payload (`flit[9:0]`). On TX, bits `[13:10]` are ignored (zero-padded by endpoint); on RX, `rx_head_payload[13:10]` is zero-padded (`4'b0000`).
- **Standard 32-Bit Word Alignment Mapping:**
  - For $L=2$ packets: `FLIT_HEAD` carries 10 payload bits (`tx_head_payload[9:0]`) and `FLIT_TAIL` carries 22 payload bits (`tx_data[21:0]`) across **two separate flits**, totaling $10 + 22 = \mathbf{32\text{ bits}}$ (one 32-bit endpoint word).
  - For $L > 2$: Endpoints stream 22-bit slices (`tx_data[21:0]`). If an application core presents fewer than 22 valid payload bits in the final flit, the endpoint zeroes the unused upper bits.

---

### 7. End-to-End Transaction Sequence Diagram

The complete Store-and-Forward TX Admission + Cut-Through RX Streaming transaction flow is illustrated below:

```mermaid
sequenceDiagram
    autonumber
    participant EP_Src as Source Endpoint
    participant NI_Src as Source NI
    participant Fabric as FlexNoC Mesh Fabric
    participant NI_Dst as Destination NI
    participant EP_Dst as Destination Endpoint

    Note over EP_Src,NI_Src: 1. TX Collection Phase (TX_IDLE -> TX_COLLECT)
    EP_Src->>NI_Src: tx_req_valid(dest_x, dest_y, pid, L=4, head_pld)
    NI_Src-->>EP_Src: tx_req_ready = 1 (Accepted)
    EP_Src->>NI_Src: tx_data_valid(body1_pld)
    EP_Src->>NI_Src: tx_data_valid(body2_pld)
    EP_Src->>NI_Src: tx_data_valid(tail_pld)
    Note over NI_Src: All L=4 flits verified & buffered; enters TX_INJECT

    Note over NI_Src,NI_Dst: 2. Autonomous Injection & Cut-Through RX
    NI_Src->>Fabric: FLIT_HEAD (Establishes wormhole path)
    Fabric->>NI_Dst: FLIT_HEAD arrives at Local Egress
    NI_Dst->>EP_Dst: rx_rsp_valid(src_x, src_y, pid, L=4, head_pld)
    EP_Dst-->>NI_Dst: rx_rsp_ready = 1 (Accepted)

    NI_Src->>Fabric: FLIT_BODY_1
    Fabric->>NI_Dst: FLIT_BODY_1
    NI_Dst->>EP_Dst: rx_data_valid(body1_pld, rx_last=0)
    EP_Dst-->>NI_Dst: rx_data_ready = 1

    NI_Src->>Fabric: FLIT_BODY_2
    Fabric->>NI_Dst: FLIT_BODY_2
    NI_Dst->>EP_Dst: rx_data_valid(body2_pld, rx_last=0)
    EP_Dst-->>NI_Dst: rx_data_ready = 1

    NI_Src->>Fabric: FLIT_TAIL (Real TAIL)
    NI_Src-->>EP_Src: tx_done = 1 (Local Injection Complete)
    Fabric->>NI_Dst: FLIT_TAIL (Releases mesh ORC locks)
    NI_Dst->>EP_Dst: rx_data_valid(tail_pld, rx_last=1)
    EP_Dst-->>NI_Dst: rx_data_ready = 1 (Packet Received Complete!)
```

---

### 8. Summary of Architectural Remediation

By adopting **Pipelined Cut-Through Egress Streaming** and **Tri-Tier Readiness Decoupling**, the remediated M5 architecture completely resolves the deadlock vulnerability of long packets ($L=16$) and eliminates the false global quiescence stall, establishing a clean, robust, and concurrent system architecture.
