# FlexNoC v0.3.0 — Network Interface Interface Contracts
## Milestone M5: Endpoint & Router Port Interface Specifications

**Document Version:** 1.2.0 (Second Remediation — F-R2-01 through F-R2-06)  
**Status:** Interface Contract Specification  
**Date:** 2026-12-03  
**Target Milestone:** M5 Second Architecture Remediation  

---

### 1. Scope & Protocol Boundaries

This specification defines the formal signal interfaces, timing contracts, handshake invariants, and packet formatting rules for the FlexNoC v0.3.0 **Network Interface (`flexnoc_ni.sv`)**.

It formalizes two physical boundaries:
1. **Endpoint-Facing Boundary (Application Core $\leftrightarrow$ NI):** Latency-insensitive, packet-oriented transaction interface supporting cut-through streaming on both transmit and receive.
2. **Router-Facing Boundary (NI $\leftrightarrow$ Router Local Port):** The standard 32-bit flit-based wormhole transport interface matching `flexnoc_router.sv`.

```mermaid
flowchart LR
    subgraph EP["Endpoint Domain"]
        EP_CORE["Application Core / DMA"]
    end

    subgraph NI["flexnoc_ni Boundary"]
        direction TB
        subgraph EP_IF["Endpoint Transaction Interface"]
            TX_CMD["TX Command Channel (tx_req_*)"]
            TX_DAT["TX Data Stream (tx_data_*)"]
            RX_CMD["RX Header Channel (rx_rsp_*)"]
            RX_DAT["RX Data Stream (rx_data_*)"]
        end
        subgraph ROUTER_IF["Router Local Interface"]
            R_ING["Ingress Injection (in_local_*)"]
            R_EGR["Egress Ejection (out_local_*)"]
        end
        subgraph STAT_IF["Status & Readiness"]
            SYS_STAT["system_init_done (in) / ni_ready (out)"]
        end
    end

    subgraph ROUTER["Router Domain"]
        ROUTER_CORE["flexnoc_router (Port Local)"]
    end

    EP_CORE <--> EP_IF
    ROUTER_IF <--> ROUTER_CORE
    STAT_IF --> EP_CORE
```

---

### 2. Complete Port Signal Definitions

#### 2.1 Parameter Definitions
| Parameter | Type | Default Value | Description |
|---|---|---|---|
| `DATA_WIDTH` | `int unsigned` | `32` | Flit data width in bits |
| `X_WIDTH` | `int unsigned` | `2` | Mesh X-coordinate width (supports up to $4 \times 4$) |
| `Y_WIDTH` | `int unsigned` | `2` | Mesh Y-coordinate width (supports up to $4 \times 4$) |
| `FIFO_DEPTH` | `int unsigned` | `4` | Depth of internal RX elastic decoupling FIFO |
| `NI_NODE_X` | `int unsigned` | `0` | Physical X-coordinate of this NI's router node |
| `NI_NODE_Y` | `int unsigned` | `0` | Physical Y-coordinate of this NI's router node |
| `MAX_PKT_LEN` | `int unsigned` | `16` | Maximum supported packet length in flits |
| `ENDPOINT_HANG_TIMEOUT`| `int unsigned`| `500` | Max consecutive stall cycles before TX watchdog trips (F-03) |

---

#### 2.2 Global Clock & Reset Interface
| Signal | Direction | Width | Description |
|---|---|---|---|
| `clk` | `input` | 1 | Primary system clock (rising-edge active) |
| `rst_n` | `input` | 1 | Synchronous active-low reset |

---

#### 2.3 Endpoint Transmit (TX) Interface
| Signal | Direction | Width | Description |
|---|---|---|---|
| `tx_req_valid` | `input` | 1 | **Command Valid:** Initiates transmission of a new packet |
| `tx_req_ready` | `output` | 1 | **Command Ready:** NI is ready to accept a new packet command |
| `tx_dest_x` | `input` | `X_WIDTH` | Target destination X-coordinate |
| `tx_dest_y` | `input` | `Y_WIDTH` | Target destination Y-coordinate |
| `tx_pkt_id` | `input` | `8` | Packet tracking identifier ($pid$) |
| `tx_len` | `input` | `5` | Packet length in flits ($L \in [1, 16]$) |
| `tx_head_payload`| `input` | `14` | Header/single payload: `[13:0]` for `FLIT_SINGLE` ($L=1$); `[9:0]` for `FLIT_HEAD` ($L \ge 2$, upper bits `[13:10]` ignored). |
| `tx_data_valid` | `input` | 1 | **Payload Valid:** Endpoint presents subsequent body/tail payload word |
| `tx_data_ready` | `output` | 1 | **Payload Ready:** NI is ready to ingest payload word |
| `tx_data` | `input` | `22` | Payload slice for `FLIT_BODY` or `FLIT_TAIL` (`[21:0]`) |
| `tx_done` | `output` | 1 | **Local Injection Token (F-04):** Pulses high for 1 cycle when the real `FLIT_TAIL` (or `FLIT_SINGLE`) handshakes into router local ingress (`in_local_valid && in_local_ready`). Mutually exclusive with `tx_error`. (Does NOT certify remote destination delivery). |
| `tx_error` | `output` | 1 | **TX Error Flag:** Pulses high for 1 cycle if request is rejected (invalid length, out-of-bounds destination) or if endpoint watchdog expires during `TX_COLLECT` (F-R2-01). |

---

#### 2.4 Endpoint Receive (RX) Interface (Pipelined Cut-Through — Resolving F-01)
| Signal | Direction | Width | Description |
|---|---|---|---|
| `rx_rsp_valid` | `output` | 1 | **Header Valid:** Asserted immediately when `FLIT_HEAD` arrives, presenting packet metadata to the endpoint in cut-through fashion. |
| `rx_rsp_ready` | `input` | 1 | **Header Ready:** Endpoint accepts packet header metadata |
| `rx_src_x` | `output` | `X_WIDTH` | Source router X-coordinate extracted from header |
| `rx_src_y` | `output` | `Y_WIDTH` | Source router Y-coordinate extracted from header |
| `rx_pkt_id` | `output` | `8` | Packet identifier of arriving packet |
| `rx_len` | `output` | `5` | Total packet length in flits ($1..16$) |
| `rx_head_payload`| `output` | `14` | Extracted header/single payload: `[13:0]` for `FLIT_SINGLE` ($L=1$); `{4'b0000, flit[9:0]}` for `FLIT_HEAD` ($L \ge 2$). |
| `rx_data_valid` | `output` | 1 | **Payload Stream Valid:** Validates subsequent body/tail payload words as they emerge from the RX FIFO. |
| `rx_data_ready` | `input` | 1 | **Payload Stream Ready:** Endpoint absorbs arriving payload slice |
| `rx_data` | `output` | `22` | Arriving payload slice (`[21:0]`) |
| `rx_last` | `output` | 1 | **End of Packet:** Asserted concurrently with the final payload word (`FLIT_TAIL` or `FLIT_SINGLE`). |
| `rx_error` | `output` | 1 | **RX Error Flag:** Pulses high if framing anomaly or packet corruption is detected. |

---

#### 2.5 Router Local Ingress Interface (Injection: NI $\to$ Router)
| Signal | Direction | Width | Description |
|---|---|---|---|
| `in_local_data` | `output` | `DATA_WIDTH` | 32-bit flit injected into Router Local Ingress port |
| `in_local_valid`| `output` | 1 | Handshake valid qualifier for injected flit |
| `in_local_ready`| `input` | 1 | Router Local Ingress ready backpressure signal |

---

#### 2.6 Router Local Egress Interface (Ejection: Router $\to$ NI)
| Signal | Direction | Width | Description |
|---|---|---|---|
| `out_local_data` | `input` | `DATA_WIDTH` | 32-bit flit ejected from Router Local Egress port |
| `out_local_valid`| `input` | 1 | Handshake valid qualifier for ejected flit |
| `out_local_ready`| `output` | 1 | NI Egress ready backpressure signal into router |

---

#### 2.7 System Readiness & Status Interface (Resolving F-02 & F-R2-03)
Per-NI ports on `flexnoc_ni.sv`:

| Signal | Direction | Width | Description |
|---|---|---|---|
| `system_init_done`| `input` | 1 | **Latched System Initialization:** Driven by system wrapper `mesh_ni_top` once all routers and NIs complete post-reset initialization. **Remains high during active traffic.** |
| `ni_ready` | `output` | 1 | Local NI idle/initialization status: `rst_n && (tx_state == TX_IDLE) && (rx_state == RX_IDLE) && tx_pkt_buf_empty && !skid_valid && rx_fifo_empty`. |
| `status_framing_err`| `output`| 4 | Framing anomaly code (ANOM-01 to ANOM-09), zero if clean |
| `status_tx_busy` | `output` | 1 | High while TX engine is actively collecting or injecting a packet |
| `status_rx_busy` | `output` | 1 | High while RX engine is actively receiving an in-flight packet |

System-wrapper ports on `mesh_ni_top.sv` (aggregating across all $M \times N$ nodes):

| Signal | Direction | Width | Description |
|---|---|---|---|
| `mesh_ready` | `output` | 1 | Unmodified M4 mesh readiness (`rst_n && (&router_ready_all)`). |
| `system_init_done` | `output` | 1 | Latched reset-completion signal; remains `1'b1` during active traffic. |
| `system_quiescent` | `output` | 1 | **Diagnostic Quiescence:** `mesh_ready && (&ni_ready_all)`. High only when all routers and NIs are idle with empty buffers (diagnostic only; never gates injection). |

---

### 3. Formal Handshake Semantics & Invariants

#### 3.1 Handshake Invariants
1. **Transfer Fire:** Transfer occurs on rising clock edge if and only if $\text{valid} \land \text{ready} == 1$.
2. **Stability:** Once `valid` is asserted, all corresponding data and control signals must remain strictly static until the cycle the handshake fires.
3. **No Combinational Ring:** Assertion of `valid` must never combinationally depend on `ready`.
4. **Local Admission Isolation:** `tx_req_ready[n]` depends strictly on local NI state:
   $$\text{tx\_req\_ready}[n] = \text{system\_init\_done} \land (\text{tx\_state}[n] == \text{TX\_IDLE}) \land \text{tx\_pkt\_buf\_empty}[n] \land !\text{skid\_valid}[n]$$
   It **must not** depend on `system_quiescent` or other nodes' activity.

---

### 4. Packet Assembly & Bit Slicing

The canonical 32-bit flit encodings defined in `flexnoc_pkg.sv` are strictly preserved:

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

#### 4.1 Standard 32-Bit Word Alignment & `FLIT_SINGLE` Symmetry (Addressing F-06 & F-R2-02)
- For $L=1$ (`FLIT_SINGLE`): All 14 payload bits `[13:0]` map symmetrically between `tx_head_payload[13:0]`, `flit[13:0]`, and `rx_head_payload[13:0]`.
- For $L=2$: `FLIT_HEAD` carries 10 payload bits (`tx_head_payload[9:0]`) and `FLIT_TAIL` carries 22 payload bits (`tx_data[21:0]`) across **two separate flits**, totaling $10 + 22 = \mathbf{32\text{ bits}}$ (one 32-bit word).
- For $L > 2$: Endpoints stream 22-bit slices (`tx_data[21:0]`). If an application core provides fewer than 22 valid payload bits in the final flit, the unused upper bits are zero-padded by the endpoint wrapper.

---

### 5. Detailed Timing Diagrams

#### 5.1 Cut-Through Egress Streaming for Maximum-Length Packet ($L=16$)
Demonstrating that an $L=16$ packet flows through a 4-flit RX FIFO with zero deadlock:

```text
Clock Cycle:       1     2     3     4     5     6     7     8 ... 18
clk:             |~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|
out_local_valid: __/~~~~~\_____/~~~~~\_____/~~~~~\_____/~~~~~\_____/~~~~~  (Flits arrive from router)
out_local_data:  ==[HEAD]======[BODY1]=====[BODY2]=====[BODY3]=====[TAIL]
rx_rsp_valid:    ____/~~~~~\_____________________________________________  (HEAD delivered immediately!)
rx_rsp_ready:    ____/~~~~~\_____________________________________________  (Endpoint accepts header)
rx_data_valid:   __________/~~~~~\_____/~~~~~\_____/~~~~~\_____/~~~~~\___  (Flits streamed as they arrive)
rx_data_ready:   ~~~~~~~~~~/~~~~~\~~~~~/~~~~~\~~~~~/~~~~~\~~~~~/~~~~~\~~~  (Endpoint absorbs continuously)
rx_last:         ______________________________________________/~~~~~\___  (Asserted with TAIL)
RX FIFO Count:      0     1     1     1     1     1     1     1     0     (Steady-state count = 1 via simultaneous push/pop)
```

#### 5.2 Cut-Through Egress with Endpoint Stalling
Demonstrating that the 4-flit RX FIFO safely absorbs transient endpoint stalls and backpressures the router without data corruption:

```text
Clock Cycle:       1     2     3     4     5     6     7     8     9
clk:             |~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|
out_local_valid: __/~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~  (Router streams flits)
rx_data_ready:   ~~~~~~~~~~/_____________________\~~~~~~~~~~~~~~~~~~~  (Endpoint stalls for 4 cycles)
rx_data_valid:   __________/~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
RX FIFO Count:      0     1     2     3     4     4     3     2     1     (Fills to 4, then stalls router)
out_local_ready: ~~~~~~~~~~~~~~~~~~~~~~~~~/_____\~~~~~~~~~~~~~~~~~~~~  (Backpressures router at count=4)
```

#### 5.3 Endpoint TX Watchdog Expiry & Local Abort (Resolving F-R2-01)
Demonstrating an endpoint stalling in `TX_COLLECT` beyond `ENDPOINT_HANG_TIMEOUT` before any flits enter the mesh:

```text
Clock Cycle:       1     2     3  ... 502   503   504   505
clk:             |~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|~|_|
tx_data_valid:   ______/_____\_______________________  (Endpoint stalls during TX_COLLECT)
Watchdog Count:     0     1     2 ... 500     0     0  (Trips at timeout threshold)
tx_error:        _______________________/~~~~~\______  (Alerts endpoint for 1 cycle)
in_local_valid:  ____________________________________  (Zero flits ever injected into router!)
TX FSM State:    ===== [TX_COLLECT] === [ABORT][IDLE]
```

---

### 6. Reset Sequencing & Readiness Timing (Resolving F-02)

1. **Reset Assertion (`rst_n == 0`):**
   - `system_init_done = 0`, `system_quiescent = 0`.
   - `tx_req_ready = 0`, `rx_rsp_valid = 0`.
   - All internal FIFOs, skid registers, and flit counters are cleared to 0.
2. **Initialization & Latched Readiness:**
   - In cycle 1 post-reset: all routers assert `router_ready`, asserting `mesh_ready = 1`.
   - All NIs indicate `tx_state == IDLE`, `rx_state == IDLE`, `fifos_empty`.
   - `system_init_done` latches **HIGH** on cycle 2 post-reset.
   - **Persistence:** `system_init_done` remains HIGH throughout active operations and only deasserts on a subsequent hardware reset.
3. **Traffic Admission:**
   - With `system_init_done == 1`, each node's `tx_req_ready` asserts high immediately, allowing concurrent packet injection across any combination of nodes.
