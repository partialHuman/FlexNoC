# FlexNoC v0.3.0 — Network Interface (NI) Architecture Specification
## Milestone M5: Network Interface Architecture & System-Level Integration

**Document Version:** 1.1.0 (Remediated Architecture)  
**Status:** Architecture Specification  
**Date:** 2026-11-24  
**Target Milestone:** M5 Architecture Remediation (Resolving F-01 through F-06)  

---

### 1. Executive Overview & Architectural Scope

The FlexNoC v0.3.0 **Network Interface (NI)** (`flexnoc_ni.sv`) connects high-level client processing endpoints (such as CPU cores, DMA engines, hardware accelerators, or memory controllers) to the underlying wormhole NoC transport fabric.

In Milestone M5, the Network Interface fulfills six foundational architectural pillars:
1. **Transaction Decoupling:** Shields the client endpoint from the low-level 32-bit flit framing format, length encoding arithmetic, and multi-hop router credit protocols.
2. **Virtual Cut-Through (VCT) Injection (TX):** Accepts transaction commands, formats header flits with canonical source/destination metadata, and streams payload flits in cut-through fashion into the router Local ingress port.
3. **Pipelined Cut-Through Egress Streaming (RX — Remediating F-01):** Decodes arriving packets from the router Local egress port and streams them immediately to the endpoint as flits arrive, using the internal 4-flit RX FIFO strictly as an elastic rate-matching buffer. This guarantees that multi-flit packets up to the maximum 16-flit boundary ($L=16$) stream continuously without deadlock or buffer overflow.
4. **Independent Full-Duplex Concurrency:** Completely decouples transmit (TX) and receive (RX) data paths, ensuring that backpressure on an outgoing transfer cannot prevent the node from absorbing incoming traffic.
5. **Decoupled System Readiness Hierarchy (Remediating F-02):** Introduces a latched `system_init_done` signal for reset initialization, a diagnostic `system_quiescent` signal for idle monitoring, and independent per-node `tx_req_ready` handshakes for concurrent multi-node injection.
6. **Robustness & Anomaly Containment:** Detects canonical framing anomalies (ANOM-01 through ANOM-09), monitors endpoint transaction continuity with an Endpoint Ingress Watchdog (`ENDPOINT_HANG_TIMEOUT`), and cleanly confines faults.

```mermaid
flowchart LR
    subgraph Endpoint["Application Endpoint"]
        APP_TX["Endpoint TX Core"]
        APP_RX["Endpoint RX Core"]
    end

    subgraph NI["FlexNoC Network Interface (flexnoc_ni)"]
        subgraph TX_PATH["Transmit (TX) Engine"]
            TX_CTRL["TX Packetizer & FSM"]
            TX_WD["Endpoint TX Watchdog"]
            TX_BUF["TX Injection Buffer (Skid/FIFO)"]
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
    TX_CTRL --> TX_BUF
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

#### 2.3 Transmit Buffer & Router Injection Stage
- **Role:** Buffers and decouples packet flits driving `in_local_data/valid/ready`.
- **Architectural Tradeoff & Selection (Addressing F-05):**
  - Because the router Local ingress port already instantiates a 4-flit synchronous FIFO (`flexnoc_router.u_fifo_local`), instantiating an additional 4-flit FIFO inside the NI places two full FIFOs in series, adding an unnecessary clock cycle of latency.
  - **Selected Architecture:** The NI TX injection stage uses a lightweight **1-stage registered skid buffer** (or 2-flit ping-pong buffer). It provides 100% register isolation for timing closure and cut-through forwarding with zero added cycle delay when the router is ready.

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

### 3. Transmit (TX) Architecture & Flow Control

#### 3.1 TX State Machine Specification
The Transmit Engine operates as a 5-state finite state machine:

```mermaid
stateDiagram-v2
    [*] --> TX_IDLE
    
    TX_IDLE --> TX_SINGLE : tx_req_valid && (len == 1)
    TX_IDLE --> TX_HEAD   : tx_req_valid && (len > 1)
    
    TX_SINGLE --> TX_IDLE : handshake_fire (1 cycle)
    
    TX_HEAD --> TX_BODY   : handshake_fire && (len > 2)
    TX_HEAD --> TX_TAIL   : handshake_fire && (len == 2)
    
    TX_BODY --> TX_BODY   : data_fire && (flit_idx < len - 1)
    TX_BODY --> TX_TAIL   : data_fire && (flit_idx == len - 1)
    TX_BODY --> TX_ERROR  : watchdog_timeout
    
    TX_TAIL --> TX_IDLE   : data_fire (tx_done pulses)
    TX_TAIL --> TX_ERROR  : watchdog_timeout
    
    TX_ERROR --> TX_IDLE  : emergency_tail_dispatched
```

#### 3.2 State Transitions & Operation
1. **`TX_IDLE`:**
   - Awaits `tx_req_valid` from the endpoint.
   - Evaluates `tx_req_ready = system_init_done && !skid_full`.
   - Validates length $L \in [1, 16]$ and destination coordinates $(dx < MESH\_WIDTH, dy < MESH\_HEIGHT)$. If invalid, pulses `tx_error = 1` and remains in `TX_IDLE`.
   - Upon acceptance: latches metadata, formats `FLIT_SINGLE` ($L=1$) or `FLIT_HEAD` ($L \ge 2$), and moves to `TX_SINGLE` or `TX_HEAD`.
2. **`TX_SINGLE`:**
   - Injects `FLIT_SINGLE` into the injection stage. Upon handshake fire, pulses `tx_done = 1` and returns to `TX_IDLE`.
3. **`TX_HEAD`:**
   - Injects `FLIT_HEAD`. Upon handshake fire: moves to `TX_TAIL` if $L=2$, or `TX_BODY` if $L > 2$. Initializes `flit_idx = 2`.
4. **`TX_BODY`:**
   - Asserts `tx_data_ready = !skid_full` to the endpoint.
   - When the endpoint supplies `tx_data_valid`, formats `FLIT_BODY` with latched $pid$ and payload `tx_data[21:0]`.
   - Injects into the router. When accepted, increments `flit_idx`. When `flit_idx == L - 1`, transitions to `TX_TAIL`.
5. **`TX_TAIL`:**
   - Asserts `tx_data_ready = !skid_full`.
   - When the endpoint supplies final `tx_data_valid`, formats `FLIT_TAIL` with latched $pid$ and payload.
   - Upon injection handshake fire: pulses `tx_done = 1` for 1 clock cycle, resets flit counters, and returns to `TX_IDLE`.

#### 3.3 Endpoint Ingress Watchdog Timer (Resolving F-03)
To prevent an uncooperative or stalled endpoint from permanently locking an open wormhole path across the mesh:
- The NI incorporates an `ENDPOINT_HANG_TIMEOUT` counter (parameterizable, default 500 cycles).
- The counter increments every clock cycle the NI remains in `TX_BODY` or `TX_TAIL` while the endpoint fails to present payload (`tx_data_valid == 0`).
- If the endpoint stalls for more than `ENDPOINT_HANG_TIMEOUT` consecutive cycles:
  1. The NI asserts `tx_error = 1` to the endpoint.
  2. The NI transitions to `TX_ERROR` and synthesizes an **Emergency FLIT_TAIL** containing an error indicator payload.
  3. The emergency tail is injected into the router local ingress, safely releasing the locked Output Reservation Controllers (ORCs) in all intermediate routers along the wormhole path.
  4. The NI resets its flit counters and returns to `TX_IDLE`.

#### 3.4 Local Injection Completion vs. End-to-End Acknowledgment (Resolving F-04)
- **`tx_done` Scope:** The `tx_done` signal pulses for exactly 1 clock cycle when the packet's `FLIT_TAIL` (or `FLIT_SINGLE`) successfully handshakes across `in_local_data/valid/ready` into the router.
- **Contract Boundary:** `tx_done` strictly certifies **local injection handoff completion**. It informs the endpoint that the NI transmit engine has returned to `TX_IDLE` and is prepared to accept another transaction.
- **End-to-End Completion:** FlexNoC is a connectionless datagram fabric. If the application core requires confirmation of remote endpoint reception, the destination endpoint must generate an application-level response packet back to the source.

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
2. **`RX_DELIVER_SINGLE`:**
   - Asserts `rx_rsp_valid = 1`, `rx_len = 1`, `rx_last = 1`.
   - When endpoint accepts (`rx_rsp_ready == 1`), returns to `RX_IDLE`.
3. **`RX_DELIVER_HEAD`:**
   - Asserts `rx_rsp_valid = 1` with packet metadata (`rx_src_x`, `rx_src_y`, `rx_pkt_id`, `rx_len`, `rx_head_payload`).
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
  4. **Case A (Endpoint Ready):** The endpoint handshakes $F_1$ immediately. $F_1$ is popped. FIFO occupancy returns to 0. As subsequent body flits $F_k$ arrive, each flit is immediately handshaken and popped by the endpoint (`rx_data_valid && rx_data_ready`). Peak FIFO occupancy never exceeds 1 flit. All 16 flits flow through the FIFO with 1-cycle latency. Deadlock cannot occur.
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

1. **`mesh_ready` (Tier 1 — Unchanged M4 Contract):**
   $$\text{mesh\_ready} = \text{rst\_n} \land \left( \bigwedge_{n=0}^{M \times N - 1} \text{router\_ready}[n] \right)$$
   Guarantees that all routers in the 2D grid have exited reset, emptied their buffers, and unlocked their crossbars.
2. **`system_init_done` (Tier 2 — Latched System Initialization):**
   - Evaluated as:
     $$\text{system\_init\_done\_next} = \text{rst\_n} \land \left( \text{system\_init\_done} \lor (\text{mesh\_ready} \land \bigwedge_{n=0}^{M \times N - 1} \text{ni\_init\_ready}[n]) \right)$$
     Where $\text{ni\_init\_ready}[n] = (\text{tx\_state} == \text{TX\_IDLE}) \land (\text{rx\_state} == \text{RX\_IDLE}) \land \text{tx\_empty} \land \text{rx\_empty}$.
   - **Crucial Behavior:** Once asserted after reset, `system_init_done` **remains strictly asserted during normal active packet traffic**. It deasserts only when a hardware reset (`rst_n = 0`) occurs.
3. **Local Admission Readiness (`tx_req_ready[n]` — Tier 3):**
   - Each individual endpoint admits traffic based on its local NI readiness:
     $$\text{tx\_req\_ready}[n] = \text{system\_init\_done} \land (\text{tx\_state}[n] == \text{TX\_IDLE}) \land !\text{skid\_full}[n]$$
   - Node 0 transmitting a packet has **zero impact** on Node 1's `tx_req_ready`. Multiple nodes can initiate transactions simultaneously in the same clock cycle.
4. **`system_quiescent` (Diagnostic Status Only):**
   - A real-time diagnostic output indicating whether the entire network is currently 100% idle:
     $$\text{system\_quiescent} = \text{mesh\_ready} \land \left( \bigwedge_{n=0}^{M \times N - 1} (\text{tx\_state}[n] == \text{TX\_IDLE} \land \text{rx\_state}[n] == \text{RX\_IDLE} \land \text{all\_fifos\_empty}) \right)$$
   - Intended for power-down management, clock gating, and testbench completion detection. It is never used to gate traffic admission.

---

### 6. Endpoint Payload Adaptation (Addressing F-06)

To support conventional 32-bit microprocessor buses (such as RISC-V memory interfaces or AXI4-Stream) while strictly preserving canonical `flexnoc_pkg.sv` wire framing:
- **Canonical Payload Capacities:**
  - `FLIT_HEAD`: 10 payload bits (`[9:0]`).
  - `FLIT_BODY` / `FLIT_TAIL`: 22 payload bits (`[21:0]`).
  - `FLIT_SINGLE`: 14 payload bits (`[13:0]`).
- **Standard 32-Bit Alignment Mapping:**
  - For $L=2$ packets: $10\text{ bits (HEAD)} + 22\text{ bits (TAIL)} = \mathbf{32\text{ bits}}$! A 2-flit packet carries exactly one standard 32-bit data word.
  - For larger packets, the endpoint streaming interface accepts standard 22-bit slices (`tx_data[21:0]`).
  - **Zero-Padding Semantics:** If an application core presents fewer than 22 valid payload bits, the endpoint zeroes the unused upper bits. The NI transmits the full 22-bit slice across the network without changing the canonical wire format.

---

### 7. End-to-End Transaction Sequence Diagram

The complete cut-through transaction flow is illustrated below:

```mermaid
sequenceDiagram
    autonumber
    participant EP_Src as Source Endpoint
    participant NI_Src as Source NI
    participant Fabric as FlexNoC Mesh Fabric
    participant NI_Dst as Destination NI
    participant EP_Dst as Destination Endpoint

    Note over EP_Src,NI_Src: 1. Command Phase
    EP_Src->>NI_Src: tx_req_valid(dest_x, dest_y, pid, L=4, head_pld)
    NI_Src-->>EP_Src: tx_req_ready = 1 (Accepted)

    Note over NI_Src,Fabric: 2. VCT Injection
    NI_Src->>Fabric: FLIT_HEAD (Establishes wormhole path)
    
    Note over Fabric,NI_Dst: 3. Cut-Through Egress Trigger
    Fabric->>NI_Dst: FLIT_HEAD arrives at Local Egress
    NI_Dst->>EP_Dst: rx_rsp_valid(src_x, src_y, pid, L=4, head_pld)
    EP_Dst-->>NI_Dst: rx_rsp_ready = 1 (Accepted)

    Note over EP_Src,EP_Dst: 4. Cut-Through Streaming (BODY 1)
    EP_Src->>NI_Src: tx_data_valid(body1_pld)
    NI_Src->>Fabric: FLIT_BODY_1
    Fabric->>NI_Dst: FLIT_BODY_1
    NI_Dst->>EP_Dst: rx_data_valid(body1_pld, rx_last=0)
    EP_Dst-->>NI_Dst: rx_data_ready = 1

    Note over EP_Src,EP_Dst: 5. Cut-Through Streaming (BODY 2)
    EP_Src->>NI_Src: tx_data_valid(body2_pld)
    NI_Src->>Fabric: FLIT_BODY_2
    Fabric->>NI_Dst: FLIT_BODY_2
    NI_Dst->>EP_Dst: rx_data_valid(body2_pld, rx_last=0)
    EP_Dst-->>NI_Dst: rx_data_ready = 1

    Note over EP_Src,EP_Dst: 6. Tail & Completion
    EP_Src->>NI_Src: tx_data_valid(tail_pld)
    NI_Src->>Fabric: FLIT_TAIL
    NI_Src-->>EP_Src: tx_done = 1 (Local Injection Complete)
    Fabric->>NI_Dst: FLIT_TAIL (Releases mesh ORC locks)
    NI_Dst->>EP_Dst: rx_data_valid(tail_pld, rx_last=1)
    EP_Dst-->>NI_Dst: rx_data_ready = 1 (Packet Received Complete!)
```

---

### 8. Summary of Architectural Remediation

By adopting **Pipelined Cut-Through Egress Streaming** and **Tri-Tier Readiness Decoupling**, the remediated M5 architecture completely resolves the deadlock vulnerability of long packets ($L=16$) and eliminates the false global quiescence stall, establishing a clean, robust, and concurrent system architecture.
