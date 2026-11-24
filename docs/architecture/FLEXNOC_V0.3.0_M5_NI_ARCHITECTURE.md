# FlexNoC v0.3.0 — Network Interface (NI) Architecture Specification
## Milestone M5: Network Interface Architecture & System-Level Integration

**Document Version:** 1.0.0  
**Status:** Architecture Specification (Planning Phase)  
**Date:** 2026-11-24  
**Target Milestone:** M5 Architecture Planning  

---

### 1. Executive Overview & Architectural Scope

The FlexNoC v0.3.0 **Network Interface (NI)** bridges the gap between high-level client processing endpoints (such as CPU cores, DMA engines, DSP blocks, hardware accelerators, or memory controllers) and the underlying wormhole NoC transport fabric. 

Prior to Milestone M5, verification environments interacted with the NoC by directly constructing raw 32-bit flits and manually orchestrating the 4-flit framing protocol (`FLIT_HEAD`, `FLIT_BODY`, `FLIT_TAIL`, `FLIT_SINGLE`) at the router Local port. The primary architectural objective of Milestone M5 is to define, specify, and integrate a standardized, robust, hardware-managed Network Interface module (`flexnoc_ni.sv`) that:
1. **Decouples High-Level Transactions from Network Framing:** Exposes an intuitive, ready/valid transaction interface to the endpoint, abstracting away internal 32-bit flit encodings, length encoding arithmetic, and packet framing state machines.
2. **Automates Multi-Flit Packet Assembly & Injection (TX):** Accepts structured transaction commands, generates valid header flits with proper routing coordinates and length markers, serializes data payloads into body and tail flits, and injects them into the router Local ingress port.
3. **Automates Flit Parsing, Anomaly Detection & Reassembly (RX):** Ingests raw flits from the router Local egress port, validates framing semantics, detects framing anomalies (ANOM-01 through ANOM-09), reassembles packet payloads, and delivers verified transactions to the receiving endpoint.
4. **Guarantees Full-Duplex Concurrency:** Completely decouples transmit (TX) and receive (RX) data paths so that an endpoint can simultaneously transmit outgoing packets and absorb incoming packets without mutual blocking or structural deadlock.
5. **Maintains System-Level Readiness & Reset Coordination:** Integrates cleanly with the 6-phase coordinated reset protocol and top-level `mesh_ready` handshake established in Milestone M4.

```mermaid
flowchart LR
    subgraph Endpoint["Application Endpoint"]
        APP_TX["Endpoint TX Core"]
        APP_RX["Endpoint RX Core"]
    end

    subgraph NI["FlexNoC Network Interface (flexnoc_ni)"]
        subgraph TX_PATH["Transmit (TX) Engine"]
            TX_CTRL["TX Packetizer & FSM"]
            TX_FIFO["TX Injection FIFO"]
        end
        subgraph RX_PATH["Receive (RX) Engine"]
            RX_FIFO["RX Egress FIFO"]
            RX_CTRL["RX Depacketizer & Checker"]
        end
        NI_CFG["NI Config & Status Registers"]
    end

    subgraph Router["FlexNoC Router (Local Port)"]
        LOC_IN["in_local_data/valid/ready"]
        LOC_OUT["out_local_data/valid/ready"]
    end

    APP_TX -->|"tx_req / tx_data"| TX_CTRL
    TX_CTRL --> TX_FIFO
    TX_FIFO --> LOC_IN

    LOC_OUT --> RX_FIFO
    RX_FIFO --> RX_CTRL
    RX_CTRL -->|"rx_rsp / rx_data"| APP_RX

    NI_CFG <--> TX_CTRL
    NI_CFG <--> RX_CTRL
```

---

### 2. Functional Decomposition & Module Responsibilities

The Network Interface is decomposed into five self-contained hardware functional blocks:

```mermaid
graph TD
    subgraph "flexnoc_ni Architecture"
        A["1. Endpoint Transaction Interface (ETI)"] --> B["2. Packetizer & Header Generation Engine"]
        B --> C["3. Transmit Buffer & Router Injection Stage"]
        D["4. Router Ejection Ingestion Stage"] --> E["5. Depacketizer, Checker & Reassembly Engine"]
        E --> A
    end
```

#### 2.1 Endpoint Transaction Interface (ETI)
- **Role:** Front-end interface facing the local processing element.
- **Responsibilities:**
  - Implements independent ready/valid handshakes for transmit requests and receive responses.
  - L释atches transaction metadata: Destination coordinates $(dx, dy)$, Packet ID ($pid$), and Packet Length ($L \in [1, 16]$).
  - Streams transaction payloads word-by-word with start-of-packet (`sop`) and end-of-packet (`eop`) delineation.
  - Reports transaction completion tokens, status codes, and detected error conditions back to the endpoint.

#### 2.2 Packetizer & Header Generation Engine
- **Role:** Protocol conversion from endpoint transaction to canonical FlexNoC multi-flit format.
- **Responsibilities:**
  - Determines canonical flit types: `FLIT_SINGLE` if $L=1$, or the sequence `FLIT_HEAD` $\to$ `FLIT_BODY` $\to \dots \to$ `FLIT_TAIL` if $L \ge 2$.
  - Encodes packet length into wire representation: $len\_enc = 4'(L - 1)$.
  - Injects local router coordinates $(sx, sy)$ as source metadata into header flits.
  - Formats specialized payload fields:
    - `FLIT_HEAD`: Injects 10-bit payload `[9:0]`.
    - `FLIT_BODY`: Injects 22-bit payload `[21:0]`.
    - `FLIT_TAIL`: Injects 22-bit payload `[21:0]`.
    - `FLIT_SINGLE`: Injects 14-bit payload `[13:0]`.
  - Enforces atomic packet transmission: once a packet injection begins, the packetizer holds channel continuity until the tail flit is dispatched.

#### 2.3 Transmit Buffer & Router Injection Stage
- **Role:** Clock/decoupling buffer between the packetizer and the router's local ingress FIFO.
- **Responsibilities:**
  - Buffers packet flits in an elastic FIFO (`FIFO_DEPTH` parameterizable, default 4 flits).
  - Translates internal NI ready/valid signaling to the router Local ingress port (`in_local_data`, `in_local_valid`, `in_local_ready`).
  - Implements cut-through injection: begins streaming flits into the router as soon as the header is available, without waiting for the entire packet to be buffered (reducing latency).
  - Absorbs upstream router backpressure cleanly without losing packet state.

#### 2.4 Router Ejection Ingestion Stage
- **Role:** Ingests raw flits from the router Local egress port.
- **Responsibilities:**
  - Sinks flits from `out_local_data` qualified by `out_local_valid`.
  - Buffers arriving flits in a dedicated RX elastic FIFO (`FIFO_DEPTH` parameterizable, default 4 flits).
  - Drives `out_local_ready` to assert backpressure whenever the RX buffer approaches full capacity.

#### 2.5 Depacketizer, Checker & Reassembly Engine
- **Role:** Protocol extraction, integrity checking, and reassembly.
- **Responsibilities:**
  - Extracts packet metadata: Source coordinates $(sx, sy)$, Packet ID ($pid$), and Packet Length ($L$).
  - Validates sequence framing against the canonical anomaly rules:
    - Verifies that `FLIT_HEAD` is received only when idle.
    - Verifies that `FLIT_BODY` and `FLIT_TAIL` carry identical $pid$ matching the active header.
    - Verifies that flit count matches $L$.
    - Detects premature tail flits (ANOM-01) or missing tail flits (ANOM-02).
  - Reassembles raw payloads into clean endpoint transaction words.
  - Presents reassembled transactions to the endpoint on the RX transaction interface with status tags (`status_ok`, `status_framing_err`).

---

### 3. Transmit (TX) Architecture & FSM

#### 3.1 TX State Machine Specification
The Transmit Engine operates as a high-performance state machine governed by the following states:

```mermaid
stateDiagram-v2
    [*] --> TX_IDLE
    
    TX_IDLE --> TX_SINGLE : req_valid && (len == 1)
    TX_IDLE --> TX_HEAD   : req_valid && (len > 1)
    
    TX_SINGLE --> TX_IDLE : handshake_fire (1 cycle)
    
    TX_HEAD --> TX_BODY   : handshake_fire && (len > 2)
    TX_HEAD --> TX_TAIL   : handshake_fire && (len == 2)
    
    TX_BODY --> TX_BODY   : handshake_fire && (flit_idx < len - 1)
    TX_BODY --> TX_TAIL   : handshake_fire && (flit_idx == len - 1)
    
    TX_TAIL --> TX_IDLE   : handshake_fire
```

#### 3.2 TX State Definitions & Transitions
1. **`TX_IDLE`:**
   - The TX engine awaits a transaction request from the endpoint (`tx_req_valid`).
   - Asserts `tx_req_ready = 1'b1` (provided TX FIFO has space).
   - Upon `tx_req_valid && tx_req_ready`:
     - Latches destination coordinates $(dx, dy)$, packet ID ($pid$), length ($L$), and initial payload slice.
     - If $L == 1$: transitions immediately to `TX_SINGLE`.
     - If $L \in [2, 16]$: transitions immediately to `TX_HEAD`.
     - If $L == 0$ or $L > 16$: sets error flag, drops request, remains in `TX_IDLE` (or transitions to `TX_ERROR`).
2. **`TX_SINGLE`:**
   - Formats a 32-bit `FLIT_SINGLE` using `create_single_flit(dx, dy, sx, sy, pid, pld)`.
   - Injects into the TX FIFO.
   - Upon handshake completion: generates endpoint completion token (`tx_done = 1'b1`), returns to `TX_IDLE`.
3. **`TX_HEAD`:**
   - Formats a 32-bit `FLIT_HEAD` using `create_head_flit(dx, dy, sx, sy, pid, encode_pkt_len(L), pld[9:0])`.
   - Injects into the TX FIFO.
   - Initializes internal flit counter: `flit_idx = 2`.
   - Upon handshake completion:
     - If $L == 2$: transitions directly to `TX_TAIL`.
     - If $L > 2$: transitions to `TX_BODY`.
4. **`TX_BODY`:**
   - Obtains next payload slice from the endpoint data stream (`tx_data[21:0]`).
   - Formats a 32-bit `FLIT_BODY` using `create_body_flit(pid, tx_data[21:0])`.
   - Injects into the TX FIFO.
   - Upon handshake completion:
     - Increments `flit_idx <= flit_idx + 1`.
     - If `flit_idx == L - 1`: transitions to `TX_TAIL`.
     - Else: remains in `TX_BODY`.
5. **`TX_TAIL`:**
   - Obtains final payload slice from the endpoint (`tx_data[21:0]`).
   - Formats a 32-bit `FLIT_TAIL` using `create_tail_flit(pid, tx_data[21:0])`.
   - Injects into the TX FIFO.
   - Upon handshake completion: generates endpoint completion token (`tx_done = 1'b1`), resets flit counter, and returns to `TX_IDLE`.

---

### 4. Receive (RX) Architecture & FSM

#### 4.1 RX State Machine Specification
The Receive Engine reconstructs incoming multi-flit transactions and asserts zero tolerance for protocol interleaving:

```mermaid
stateDiagram-v2
    [*] --> RX_IDLE
    
    RX_IDLE --> RX_DELIVER_SINGLE : ftype == FLIT_SINGLE
    RX_IDLE --> RX_STREAM         : ftype == FLIT_HEAD
    RX_IDLE --> RX_ERROR          : ftype == FLIT_BODY || FLIT_TAIL (Orphan)
    
    RX_DELIVER_SINGLE --> RX_IDLE : endpoint_ack
    
    RX_STREAM --> RX_STREAM       : ftype == FLIT_BODY && (count < len - 1)
    RX_STREAM --> RX_DELIVER_PKT  : ftype == FLIT_TAIL && (count == len)
    RX_STREAM --> RX_ERROR        : Anomaly detected (Early Tail, ID Mismatch, Excess Body)
    
    RX_DELIVER_PKT --> RX_IDLE    : endpoint_ack
    RX_ERROR --> RX_IDLE          : error_ack / reset
```

#### 4.2 RX State Definitions & Anomaly Checking
1. **`RX_IDLE`:**
   - Awaits incoming flit at the head of the RX FIFO.
   - De-asserts `out_local_ready = 1'b0` only if the RX buffer is full.
   - Inspects flit type `flit[31:30]`:
     - `FLIT_SINGLE`: Latches source coordinates $(sx, sy)$, packet ID ($pid$), and payload. Transitions to `RX_DELIVER_SINGLE`.
     - `FLIT_HEAD`: Extracts $(sx, sy)$, $pid$, decodes length $L = decode\_pkt\_len(flit[13:10])$, latches head payload `[9:0]`. Sets `rx_flit_count = 1`. Transitions to `RX_STREAM`.
     - `FLIT_BODY`: Flags **ANOM-04 (Orphan Body)**. Transitions to `RX_ERROR`.
     - `FLIT_TAIL`: Flags **ANOM-05 (Orphan Tail)**. Transitions to `RX_ERROR`.
2. **`RX_STREAM`:**
   - Awaits subsequent flits of the active packet.
   - Validates incoming flits against the latched packet context:
     - If `flit[31:30] == FLIT_BODY`:
       - Checks `flit[29:22] == latched_pid` (Flags **ANOM-07: ID Mismatch** if false).
       - Checks `rx_flit_count < decoded_len` (Flags **ANOM-03: Excess Body** if false).
       - Streams payload `[21:0]` to the endpoint reassembly buffer.
       - Increments `rx_flit_count <= rx_flit_count + 1`.
     - If `flit[31:30] == FLIT_TAIL`:
       - Checks `flit[29:22] == latched_pid` (Flags **ANOM-07** if false).
       - Checks `rx_flit_count + 1 == decoded_len` (Flags **ANOM-01: Early Tail** if count is too low).
       - Streams final payload `[21:0]`.
       - Transitions to `RX_DELIVER_PKT`.
     - If `flit[31:30] == FLIT_HEAD`:
       - Flags **ANOM-06: Unexpected Head** (premature new header while locked).
       - Transitions to `RX_ERROR`.
3. **`RX_DELIVER_SINGLE` / `RX_DELIVER_PKT`:**
   - Asserts `rx_rsp_valid = 1'b1` to the endpoint along with complete packet metadata: `rx_src_x`, `rx_src_y`, `rx_pkt_id`, `rx_len`, and payload valid pulses.
   - Upon endpoint handshake (`rx_rsp_ready`), clears internal receive registers and returns to `RX_IDLE`.
4. **`RX_ERROR`:**
   - Latches specific error code (`status_framing_err` with anomaly ID).
   - Signals error status to the endpoint.
   - Discards corrupted flits until a clean packet boundary is observed or synchronous reset is applied.

---

### 5. Buffering Strategy & Flow Control

#### 5.1 Independent Full-Duplex Data Paths
The Network Interface enforces complete structural isolation between the Transmit (TX) and Receive (RX) pipelines:
- **TX Pipeline:** Endpoint $\to$ Packetizer $\to$ TX FIFO $\to$ Router Ingress.
- **RX Pipeline:** Router Egress $\to$ RX FIFO $\to$ Depacketizer $\to$ Endpoint.
- **Deadlock Immunity:** A stalled TX path (e.g., due to downstream NoC backpressure) does **not** impede the RX path from absorbing incoming flits. This satisfies the fundamental requirement for avoiding protocol-level deadlocks (such as request/response dependency deadlocks).

```mermaid
graph LR
    subgraph "Independent Dual-Pipeline Architecture"
        TX_IN["Endpoint TX Data"] --> TX_FIFO["TX FIFO (Depth=4)"]
        TX_FIFO --> TX_OUT["Router Ingress (in_local)"]
        
        RX_IN["Router Egress (out_local)"] --> RX_FIFO["RX FIFO (Depth=4)"]
        RX_FIFO --> RX_OUT["Endpoint RX Data"]
    end
    style TX_FIFO fill:#e1f5fe,stroke:#0288d1
    style RX_FIFO fill:#e8f8f5,stroke:#26a69a
```

#### 5.2 Elastic Buffer Sizing Considerations
- Both TX and RX elastic FIFOs utilize an instantiation of `rtl/fifo/input_fifo.sv`.
- **Default Buffer Depth:** $D = 4$ flits.
- **Backpressure Dynamics:**
  - **TX Path:** If the router's local ingress FIFO is full (`in_local_ready == 0`), the NI TX FIFO absorbs flits until full, then cleanly de-asserts `tx_req_ready` or `tx_data_ready` to the endpoint. Zero flits are lost.
  - **RX Path:** If the receiving endpoint is busy (`rx_rsp_ready == 0`), the NI RX FIFO absorbs incoming flits from the router. When occupancy reaches $D$, the NI de-asserts `out_local_ready`, causing wormhole backpressure to cascade back through the router crossbar and inter-router links.

---

### 6. System-Level Topology & Integration

#### 6.1 Mesh Integration Diagram
In an $M \times N$ FlexNoC network, each router node $(x, y)$ is paired with exactly one Network Interface instance `u_ni`:

```mermaid
grid-flow
    subgraph "FlexNoC 2x2 System Integration with NIs"
        direction TB
        subgraph Row0["Row 0"]
            direction LR
            Node0["NI (0,0) <--> Router (0,0)"] <--> Node1["NI (1,0) <--> Router (1,0)"]
        end
        subgraph Row1["Row 1"]
            direction LR
            Node2["NI (0,1) <--> Router (0,1)"] <--> Node3["NI (1,1) <--> Router (1,1)"]
        end
        Node0 <--> Node2
        Node1 <--> Node3
    end
```

#### 6.2 Coordinate Mapping & Addressing
- Every NI is parameterized with its physical mesh coordinates:
  ```systemverilog
  parameter int unsigned NI_NODE_X = 0,
  parameter int unsigned NI_NODE_Y = 0
  ```
- Node index mapping follows the canonical formula:
  $$\text{Node ID} = (y \times M) + x$$
- When formatting packets, the NI automatically embeds its own $(NI\_NODE\_X, NI\_NODE\_Y)$ into the header's source coordinate fields $(sx, sy)$. The endpoint only needs to supply target $(dx, dy)$.

#### 6.3 System-Level Readiness Hierarchy
To avoid altering the verified M4 `mesh_ready` contract, M5 introduces a two-tier readiness architecture:
1. **Tier 1 (`mesh_ready`):** Unmodified M4 signal indicating all routers are out of reset and internal buffers are clean:
   $$\text{mesh\_ready} = \text{rst\_n} \land \left( \bigwedge_{n=0}^{M \times N - 1} \text{router\_ready}[n] \right)$$
2. **Tier 2 (`system_ready`):** Top-level readiness signal indicating both the mesh fabric and all peripheral Network Interfaces are initialized and ready for transaction injection:
   $$\text{system\_ready} = \text{mesh\_ready} \land \left( \bigwedge_{n=0}^{M \times N - 1} \text{ni\_ready}[n] \right)$$
   Where each NI evaluates:
   $$\text{ni\_ready} = \text{rst\_n} \land (\text{tx\_state} == \text{TX\_IDLE}) \land (\text{rx\_state} == \text{RX\_IDLE}) \land \text{tx\_fifo\_empty} \land \text{rx\_fifo\_empty}$$

---

### 7. End-to-End Transaction Lifecycle

The complete transaction journey through the integrated FlexNoC system follows five distinct sequential phases:

```mermaid
sequenceDiagram
    autonumber
    participant EP_Src as Source Endpoint
    participant NI_Src as Source NI
    participant R_Src as Ingress Router
    participant Mesh as Mesh Fabric (XY)
    participant R_Dst as Egress Router
    participant NI_Dst as Destination NI
    participant EP_Dst as Destination Endpoint

    Note over EP_Src,NI_Src: Phase 1: Application Transaction Initiation
    EP_Src->>NI_Src: tx_req_valid(dest_x, dest_y, pid, len=4)
    NI_Src-->>EP_Src: tx_req_ready = 1 (Accepted)

    Note over NI_Src,R_Src: Phase 2: Packet Construction & Cut-Through Injection
    NI_Src->>R_Src: FLIT_HEAD(dx, dy, sx, sy, pid, len_enc=3)
    NI_Src->>R_Src: FLIT_BODY_1(pid, payload)
    NI_Src->>R_Src: FLIT_BODY_2(pid, payload)
    NI_Src->>R_Src: FLIT_TAIL(pid, payload)
    NI_Src-->>EP_Src: tx_done = 1

    Note over R_Src,R_Dst: Phase 3: Mesh Wormhole Traversal
    R_Src->>Mesh: Wormhole traversal via XY routing
    Mesh->>R_Dst: Flit stream arrives at Local Egress

    Note over R_Dst,NI_Dst: Phase 4: Egress Ingestion & Verification
    R_Dst->>NI_Dst: FLIT_HEAD (Establishes RX context)
    R_Dst->>NI_Dst: FLIT_BODY_1 (Stream payload)
    R_Dst->>NI_Dst: FLIT_BODY_2 (Stream payload)
    R_Dst->>NI_Dst: FLIT_TAIL (Validates L=4, releases lock)

    Note over NI_Dst,EP_Dst: Phase 5: Reassembled Delivery
    NI_Dst->>EP_Dst: rx_rsp_valid(src_x, src_y, pid, len=4, payload)
    EP_Dst-->>NI_Dst: rx_rsp_ready = 1 (Transaction Complete)
```

1. **Transaction Acceptance:** Source endpoint asserts `tx_req_valid`. Source NI accepts request upon clock edge where `tx_req_ready == 1`.
2. **Packetization:** Source NI assembles `FLIT_HEAD`, pushes into injection FIFO, and initiates stream of subsequent flits.
3. **NoC Traversal:** The wormhole path is established by `FLIT_HEAD`, followed by `FLIT_BODY` flits streaming without per-flit routing overhead, and closed by `FLIT_TAIL`.
4. **Egress Depacketization:** Destination NI sinks flits from router Local port, checks framing integrity, and extracts metadata.
5. **Endpoint Delivery:** Destination NI presents reassembled packet and payload stream to destination endpoint. Handshake completes upon `rx_rsp_valid && rx_rsp_ready`.

---

### 8. Architectural Summary & Conclusions

The M5 Network Interface architecture establishes a robust, highly modular hardware abstraction layer that:
- Seamlessly interfaces with existing approved M2, M3, and M4 router logic without requiring any breaking changes to internal router microarchitecture.
- Guarantees protocol compliance and packet integrity through automated hardware framing.
- Prevents structural deadlocks through full-duplex pipeline separation.
- Provides a clean foundation for comprehensive system-level verification and benchmark performance characterization.
