# FlexNoC v0.3.0 — Network Interface Interface Contracts
## Milestone M5: Endpoint & Router Port Interface Specifications

**Document Version:** 1.0.0  
**Status:** Interface Contract Specification (Planning Phase)  
**Date:** 2026-11-24  
**Target Milestone:** M5 Architecture Planning  

---

### 1. Scope & Protocol Boundaries

This specification defines the formal interface contracts for the FlexNoC v0.3.0 **Network Interface (`flexnoc_ni`)**. It formalizes the signal definitions, timing constraints, handshake invariants, packet construction mappings, and error signaling across two distinct physical boundaries:
1. **Endpoint-Facing Boundary (Application $\leftrightarrow$ NI):** A high-level, packet-oriented transaction interface.
2. **Router-Facing Boundary (NI $\leftrightarrow$ Router Local Port):** The low-level, 32-bit flit-based wormhole transport interface.

```mermaid
flowchart LR
    subgraph EP["Endpoint Domain"]
        EP_CORE["Application Core / DMA"]
    end

    subgraph NI["flexnoc_ni Boundary"]
        direction TB
        subgraph EP_IF["Endpoint Transaction Interface"]
            TX_CMD["TX Command Channel"]
            TX_DAT["TX Data Stream"]
            RX_CMD["RX Response Channel"]
            RX_DAT["RX Data Stream"]
        end
        subgraph ROUTER_IF["Router Local Interface"]
            R_ING["Ingress Injection (in_local)"]
            R_EGR["Egress Ejection (out_local)"]
        end
    end

    subgraph ROUTER["Router Domain"]
        ROUTER_CORE["flexnoc_router (Port Local)"]
    end

    EP_CORE <--> EP_IF
    ROUTER_IF <--> ROUTER_CORE
```

---

### 2. Complete Port Signal Definitions

#### 2.1 Parameter Definitions
| Parameter | Type | Default Value | Description |
|---|---|---|---|
| `DATA_WIDTH` | `int unsigned` | `32` | Flit data width in bits |
| `X_WIDTH` | `int unsigned` | `2` | Mesh X-coordinate width (supports up to $4 \times 4$) |
| `Y_WIDTH` | `int unsigned` | `2` | Mesh Y-coordinate width (supports up to $4 \times 4$) |
| `FIFO_DEPTH` | `int unsigned` | `4` | Depth of internal TX and RX elastic decoupling FIFOs |
| `NI_NODE_X` | `int unsigned` | `0` | Physical X-coordinate of this NI's router node |
| `NI_NODE_Y` | `int unsigned` | `0` | Physical Y-coordinate of this NI's router node |
| `MAX_PKT_LEN` | `int unsigned` | `16` | Maximum supported packet length in flits |

---

#### 2.2 Global Clock & Reset Interface
| Signal | Direction | Width | Description |
|---|---|---|---|
| `clk` | `input` | 1 | Primary system clock (rising-edge active) |
| `rst_n` | `input` | 1 | Synchronous active-low reset |

---

#### 2.3 Endpoint Transmit (TX) Interface
The Endpoint TX interface allows an external application core to command the transmission of a multi-flit or single-flit packet.

| Signal | Direction | Width | Description |
|---|---|---|---|
| `tx_req_valid` | `input` | 1 | **Command Valid:** Initiates a new transmission request |
| `tx_req_ready` | `output` | 1 | **Command Ready:** NI is ready to accept a new packet command |
| `tx_dest_x` | `input` | `X_WIDTH` | Target destination X-coordinate |
| `tx_dest_y` | `input` | `Y_WIDTH` | Target destination Y-coordinate |
| `tx_pkt_id` | `input` | `8` | Packet tracking identifier ($pid$) |
| `tx_len` | `input` | `5` | Packet length in flits ($L \in [1, 16]$) |
| `tx_head_payload`| `input` | `10` | Payload carried in `FLIT_HEAD` (or low 10 bits of `FLIT_SINGLE`) |
| `tx_data_valid` | `input` | 1 | **Payload Valid:** Endpoint presents subsequent body/tail payload |
| `tx_data_ready` | `output` | 1 | **Payload Ready:** NI is ready to ingest subsequent payload word |
| `tx_data` | `input` | `22` | Payload slice for `FLIT_BODY` or `FLIT_TAIL` (`[21:0]`) |
| `tx_done` | `output` | 1 | **TX Completion Token:** Pulses high 1 cycle when tail flit is dispatched |
| `tx_error` | `output` | 1 | **TX Error Flag:** Pulses high if request is rejected (e.g. invalid length) |

---

#### 2.4 Endpoint Receive (RX) Interface
The Endpoint RX interface delivers reassembled, verified packets and metadata to the application core.

| Signal | Direction | Width | Description |
|---|---|---|---|
| `rx_rsp_valid` | `output` | 1 | **Response Valid:** Informs endpoint that a verified packet is ready/arriving |
| `rx_rsp_ready` | `input` | 1 | **Response Ready:** Endpoint is ready to accept packet metadata |
| `rx_src_x` | `output` | `X_WIDTH` | Source router X-coordinate extracted from header |
| `rx_src_y` | `output` | `Y_WIDTH` | Source router Y-coordinate extracted from header |
| `rx_pkt_id` | `output` | `8` | Packet identifier of arriving packet |
| `rx_len` | `output` | `5` | Packet length in flits ($1..16$) |
| `rx_head_payload`| `output` | `10` | Extracted header payload slice |
| `rx_data_valid` | `output` | 1 | **Data Valid:** Validates subsequent body/tail payload words |
| `rx_data_ready` | `input` | 1 | **Data Ready:** Endpoint absorbs payload stream |
| `rx_data` | `output` | `22` | Arriving payload slice (`[21:0]`) |
| `rx_last` | `output` | 1 | **End of Packet:** Asserted concurrently with final payload word (TAIL) |
| `rx_error` | `output` | 1 | **RX Error Flag:** Pulses high if packet was corrupted or malformed |

---

#### 2.5 Router Local Port Ingress Interface (Injection: NI $\to$ Router)
Directly connects to `flexnoc_router.in_local_*` signals.

| Signal | Direction | Width | Description |
|---|---|---|---|
| `in_local_data` | `output` | `DATA_WIDTH` | 32-bit flit injected into Router Local Ingress port |
| `in_local_valid`| `output` | 1 | Valid handshake qualifier for injected flit |
| `in_local_ready`| `input` | 1 | Router Local Ingress ready backpressure signal |

---

#### 2.6 Router Local Port Egress Interface (Ejection: Router $\to$ NI)
Directly connects to `flexnoc_router.out_local_*` signals.

| Signal | Direction | Width | Description |
|---|---|---|---|
| `out_local_data` | `input` | `DATA_WIDTH` | 32-bit flit ejected from Router Local Egress port |
| `out_local_valid`| `input` | 1 | Valid handshake qualifier for ejected flit |
| `out_local_ready`| `output` | 1 | NI Egress ready backpressure signal into router |

---

#### 2.7 Diagnostics & Status Interface
| Signal | Direction | Width | Description |
|---|---|---|---|
| `ni_ready` | `output` | 1 | NI operational readiness (out of reset, all buffers empty, FSMs idle) |
| `status_framing_err`| `output`| 4 | Framing anomaly code (ANOM-01 to ANOM-09), zero if clean |
| `status_tx_busy` | `output` | 1 | High while TX packetizer is actively streaming an in-flight packet |
| `status_rx_busy` | `output` | 1 | High while RX depacketizer is actively absorbing an in-flight packet |

---

### 3. Formal Handshake Contracts & Stability Rules

#### 3.1 Ready/Valid Forward-Progress Invariants
Every channel in `flexnoc_ni` complies with strict latency-insensitive handshake semantics:
1. **Handshake Fire:** A transaction or flit transfer occurs on the rising clock edge if and only if:
   $$\text{Handshake} = \text{valid} \land \text{ready}$$
2. **Valid Assertion Stability:** Once an initiator asserts `valid`, it **must not** deassert `valid` until the handshake fires (`valid && ready`).
3. **Payload Stability:** All associated payload and metadata signals must remain strictly static while `valid` is asserted and waiting for `ready`.
4. **No Combinational Dependency Loop:** The assertion of `valid` must **never** combinationally depend on the state of `ready`. `ready` may depend combinationally on `valid`, but `valid` must be driven from registered state or independent logic to eliminate combinational ring oscillations.
5. **Backpressure Propagation:** An un-ready receiver (`ready = 0`) causes the transmitter to freeze pipeline state without loss or replication of data.

```mermaid
sequenceDiagram
    participant Tx as Transmitter
    participant Rx as Receiver
    Note over Tx,Rx: Cycle 1: Ready asserted; Valid asserted -> Fire!
    Tx->>Rx: valid = 1, data = D0
    Rx-->>Tx: ready = 1
    Note over Tx,Rx: Transfer D0 fires at posedge clk

    Note over Tx,Rx: Cycle 2: Rx stalls (ready = 0)
    Tx->>Rx: valid = 1, data = D1 (STABLE)
    Rx-->>Tx: ready = 0 (STALL)
    Note over Tx,Rx: Tx holds D1 static; no transfer

    Note over Tx,Rx: Cycle 3: Rx clears stall
    Tx->>Rx: valid = 1, data = D1 (STABLE)
    Rx-->>Tx: ready = 1
    Note over Tx,Rx: Transfer D1 fires at posedge clk
```

---

### 4. Packet Assembly & Bit-Mapping Specification

The Network Interface converts between endpoint words and canonical 32-bit FlexNoC flits. It strictly adheres to `flexnoc_pkg.sv` definitions without introducing new formats.

```
       31  30 29  28 27  26 25  24 23  22 21      14 13      10 9             0
HEAD: | 2'b00 |  dx  |  dy  |  sx  |  sy  |  pkt_id  | len_enc  |  head_payload  |
       (FLIT_HEAD)                                    4'(L - 1)      (10 bits)

       31  30 29              22 21                                           0
BODY: | 2'b01 |      pkt_id     |                stream_payload                 |
       (FLIT_BODY)   (8 bits)                      (22 bits)

       31  30 29              22 21                                           0
TAIL: | 2'b10 |      pkt_id     |                stream_payload                 |
       (FLIT_TAIL)   (8 bits)                      (22 bits)

       31  30 29  28 27  26 25  24 23  22 21      14 13                       0
SNGL: | 2'b11 |  dx  |  dy  |  sx  |  sy  |  pkt_id  |         single_payload         |
       (FLIT_SINGLE)                                           (14 bits)
```

#### 4.1 Detailed Bit-Slicing Table

| Flit Type | Binary `[31:30]` | Field Name | Bit Range | Width | Description / Value |
|---|---|---|---|---|---|
| **`FLIT_HEAD`** | `2'b00` | `dest_x` | `[29:28]` | 2 | Target router X coordinate |
| | | `dest_y` | `[27:26]` | 2 | Target router Y coordinate |
| | | `src_x` | `[25:24]` | 2 | Source router X coordinate (`NI_NODE_X`) |
| | | `src_y` | `[23:22]` | 2 | Source router Y coordinate (`NI_NODE_Y`) |
| | | `pkt_id` | `[21:14]` | 8 | Transaction tracking ID |
| | | `len_enc` | `[13:10]` | 4 | Encoded length: $4'(L - 1)$, range $1..15$ (representing $L=2..16$) |
| | | `payload` | `[9:0]` | 10 | Head payload slice |
| **`FLIT_BODY`** | `2'b01` | `pkt_id` | `[29:22]` | 8 | Transaction tracking ID (must match HEAD) |
| | | `payload` | `[21:0]` | 22 | Stream payload slice |
| **`FLIT_TAIL`** | `2'b10` | `pkt_id` | `[29:22]` | 8 | Transaction tracking ID (must match HEAD) |
| | | `payload` | `[21:0]` | 22 | Final stream payload slice |
| **`FLIT_SINGLE`**| `2'b11` | `dest_x` | `[29:28]` | 2 | Target router X coordinate |
| | | `dest_y` | `[27:26]` | 2 | Target router Y coordinate |
| | | `src_x` | `[25:24]` | 2 | Source router X coordinate (`NI_NODE_X`) |
| | | `src_y` | `[23:22]` | 2 | Source router Y coordinate (`NI_NODE_Y`) |
| | | `pkt_id` | `[21:14]` | 8 | Transaction tracking ID |
| | | `payload` | `[13:0]` | 14 | Autonomous single-flit payload |

---

### 5. Detailed Transaction Timing Diagrams

#### 5.1 Single-Flit Autonomous Packet Traversal ($L=1$)
Single-flit packets bypass multi-flit state retention in both the NI and router crossbars:

```text
Clock Cycle:       1     2     3     4     5
clk:             |~|_|~|_|~|_|~|_|~|_|~|_|
tx_req_valid:    __/~~~~~\_________________  (len = 1, dest = 1,1)
tx_req_ready:    ~~~~/~~~~\________________  (Accepted in cycle 2)
in_local_valid:  ______/~~~~~\_____________  (Single flit injected)
in_local_data:   ======[FLIT_SINGLE]=======
tx_done:         __________/~~~~~\_________  (Token pulsed)
```

#### 5.2 Multi-Flit Packet Traversal with Intermediate Bubble ($L=4$)
Illustrates an endpoint transmitting a 4-flit packet where the endpoint inserts a 1-cycle bubble between body flits:

```text
Clock Cycle:       1     2     3     4     5     6     7
clk:             |~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|
tx_req_valid:    __/~~~~~\_________________________________  (len = 4)
tx_req_ready:    ~~~~/~~~~\________________________________  (Accepted cycle 2)
in_local_valid:  ______/~~~~~\_____/~~~~~\_____/~~~~~\_____  (HEAD, BODY1, BODY2, TAIL)
in_local_data:   ======[HEAD]======[BODY1]=====[BODY2]=====[TAIL]
tx_data_valid:   ______/~~~~~\_____/~~~~~\_____/~~~~~\_____
tx_data_ready:   ~~~~~~/~~~~~\~~~~~/~~~~~\~~~~~/~~~~~\~~~~~
tx_done:         ____________________________________/~~~~~  (Done on TAIL fire)
```

#### 5.3 Downstream Backpressure Stall During Multi-Flit Stream
Illustrates router deasserting `in_local_ready` during BODY transmission:

```text
Clock Cycle:       1     2     3     4     5     6
clk:             |~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|
in_local_valid:  __/~~~~~~~~~~~~~~~~~~~~~~~~~~~~~  (Valid held high)
in_local_data:   ==[HEAD]==[BODY1]==============   (BODY1 held stable)
in_local_ready:  ~~~~~~~~~~/_____\~~~~~~~~~~~~~~~  (Router deasserts ready)
tx_data_ready:   ~~~~~~~~~~/_____\~~~~~~~~~~~~~~~  (NI halts endpoint stream)
Handshake Event:    FIRE      STALL       FIRE
```

---

### 6. Error Handling & Anomaly Code Definitions

The NI monitors and flags errors using canonical identifiers defined in `flexnoc_pkg::framing_anomaly_e`:

| Error Code | Name | Trigger Condition | NI Action |
|---|---|---|---|
| `4'd0` | `ANOM_NONE` | Normal clean execution | None |
| `4'd1` | `ANOM_01_EARLY_TAIL` | `FLIT_TAIL` arrives when `flit_count < decoded_len` | Assert `rx_error`, flag early termination, drain, clear lock |
| `4'd2` | `ANOM_02_MISSING_TAIL` | `flit_count >= decoded_len` and sender halts without tail | Flag timeout, alert host via `status_framing_err` |
| `4'd3` | `ANOM_03_EXCESS_BODY` | `FLIT_BODY` arrives when `flit_count >= decoded_len` | Assert `rx_error`, discard extra body flit |
| `4'd4` | `ANOM_04_ORPHAN_BODY` | `FLIT_BODY` received when NI RX is in `RX_IDLE` | Assert `rx_error`, drop flit, remain idle |
| `4'd5` | `ANOM_05_ORPHAN_TAIL` | `FLIT_TAIL` received when NI RX is in `RX_IDLE` | Assert `rx_error`, drop flit, remain idle |
| `4'd6` | `ANOM_06_UNEXPECTED_HEAD` | `FLIT_HEAD` arrives while mid-packet (`RX_STREAM`) | Assert `rx_error`, terminate prior packet, latch new head |
| `4'd7` | `ANOM_07_PKT_ID_MISMATCH` | `flit.pkt_id != latched_pkt_id` during body/tail | Assert `rx_error`, flag interleaving violation |
| `4'd8` | `ANOM_08_DEST_OUT_OF_BOUNDS`| `dest_x >= MESH_WIDTH` or `dest_y >= MESH_HEIGHT` | Reject TX request, assert `tx_error`, do not inject |
| `4'd9` | `ANOM_09_UNKNOWN_FLIT_TYPE` | Corrupted `flit[31:30]` bits | Assert `rx_error`, drop flit |

---

### 7. Reset Sequencing & Operational Initialization

The Network Interface adheres to the 6-phase coordinated reset sequence:
1. **Reset Assertion:** While `rst_n == 0`:
   - `tx_req_ready = 0`, `rx_rsp_valid = 0`.
   - `in_local_valid = 0`, `out_local_ready = 0`.
   - `ni_ready = 0`.
   - All internal FIFO read/write pointers and counters are synchronously cleared to 0.
   - FSMs forced into `TX_IDLE` and `RX_IDLE`.
2. **Reset Release:** Upon synchronous release of `rst_n == 1`:
   - In cycle 1 post-reset: internal FIFOs indicate empty (`empty == 1`).
   - `tx_req_ready` asserts high (ready to receive transactions).
   - `out_local_ready` asserts high (ready to receive flits from router).
   - `ni_ready` asserts high:
     $$\text{ni\_ready} = \text{rst\_n} \land (\text{tx\_state} == \text{TX\_IDLE}) \land (\text{rx\_state} == \text{RX\_IDLE}) \land \text{tx\_empty} \land \text{rx\_empty}$$
3. **Mid-Flight Reset:** If `rst_n` asserts while a transaction is in progress, all partial packet state, latched coordinates, and buffered flits are instantaneously purged without producing dangling handshakes.
