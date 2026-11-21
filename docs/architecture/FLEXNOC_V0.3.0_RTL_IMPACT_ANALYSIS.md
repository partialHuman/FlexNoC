# FlexNoC v0.3.0 — RTL Impact Analysis & Sub-Block Architectural Specification

- **Document Version**: 1.0 (Architecture Implementation Baseline)
- **Status**: **APPROVED SPECIFICATION**
- **Milestone**: M0 (Readiness Audit & Plan Freeze)
- **Target Release**: FlexNoC v0.3.0
- **Base Commit**: `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (v0.2.0 Baseline)
- **Branch**: `planning/v0.3.0-implementation-readiness`
- **Associated Documents**:
  - `docs/architecture/FLEXNOC_V0.3.0_MULTI_FLIT_SPEC.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md`
  - `docs/architecture/FLEXNOC_V0.3.0_ROUTER_STATE_MACHINE.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_READINESS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_ROADMAP.md`

---

## 1. Executive Summary

This document details the hardware impact of transitioning FlexNoC from single-flit switching (v0.2.0 baseline) to wormhole multi-flit packet switching (v0.3.0). It provides a module-by-module delta analysis across all existing RTL files, defines the architectural microarchitecture for newly introduced sub-blocks, maps signal interface modifications, analyzes critical timing paths, and projects resource overhead (LUTs, registers, gate counts) across router and mesh levels.

### Key Architectural Conclusions:
1. **Preserved Core Modules**: `input_fifo.sv` and `crossbar_switch.sv` require **zero functional modifications**. Their existing FWFT semantics, combinational isolation, and parameterizable multiplexer fabric directly support multi-flit wormhole streaming.
2. **Package & Framing Modernization**: `flexnoc_pkg.sv` expands to define the `flit_type_e` enumeration, structured bit-field layouts for `HEAD`, `BODY`, `TAIL`, and `SINGLE` flits, next-state counter structures, and packet helper functions.
3. **Decoupled Router Control**: `flexnoc_router.sv` is refactored from stateless combinational route forwarding into a decoupled dual-controller architecture:
   - **Ingress Port Controller (IPC)**: 5 instances per router tracking per-ingress state, latching packet routing context from `FLIT_HEAD`, calculating combinational next-state flit counts (`flit_count_next`), and detecting framing anomalies (`ANOM-01` to `ANOM-09`).
   - **Output Reservation Controller (ORC)**: 5 instances per router managing atomic output reservations, masking competing arbiters, locking crossbar paths, and updating priority pointers strictly upon tail departure.
4. **Coordinated Network Reset**: `mesh_top.sv` integrates coordinated reset aggregation logic to drive the `mesh_ready` handshake across all tiles.

---

## 2. Module-by-Module Impact Analysis

```
                              FLEXNOC V0.3.0 MODULE HIERARCHY
                              
                                      +-----------------+
                                      |   mesh_top.sv   |
                                      +--------+--------+
                                               |
                                      +--------v--------+
                                      |flexnoc_router.sv|
                                      +--------+--------+
                                               |
       +------------------+--------------------+--------------------+------------------+
       |                  |                    |                    |                  |
+------v------+   +-------v-------+   +--------v--------+   +-------v-------+   +------v------+
| flexnoc_pkg |   |  input_fifo   |   |  route_compute  |   |round_robin_arb|   |crossbar_sw  |
|  (UPDATED)  |   |  (UNCHANGED)  |   |  (CONTROLLED)   |   | (P-ADVANCE)   |   | (UNCHANGED) |
+-------------+   +---------------+   +-----------------+   +---------------+   +-------------+
```

### 2.1 `rtl/common/flexnoc_pkg.sv` (Package & Definitions)
- **Baseline v0.2.0 Role**: Declared global constants (`DEFAULT_FLIT_WIDTH=32`, `DEFAULT_X_WIDTH=2`, `DEFAULT_Y_WIDTH=2`, `DEFAULT_PKT_ID_WIDTH=8`), port enumerations (`port_id_e`), and single-flit packet construction/payload helpers.
- **v0.3.0 Impact**: **High Modification Required** (Milestone M1).
- **Required Changes**:
  1. **Flit Type Enumeration**:
     ```systemverilog
     typedef enum logic [1:0] {
         FLIT_HEAD   = 2'b00,
         FLIT_BODY   = 2'b01,
         FLIT_TAIL   = 2'b10,
         FLIT_SINGLE = 2'b11
     } flit_type_e;
     ```
  2. **Field Width Constants**:
     - `FLIT_TYPE_WIDTH = 2`
     - `PKT_LEN_WIDTH = 4` (wire length $L-1$, representing $L \in [1, 16]$)
     - `HEAD_PAYLOAD_WIDTH = 10` (bits `[9:0]` in `FLIT_HEAD`)
     - `STREAM_PAYLOAD_WIDTH = 22` (bits `[21:0]` in `FLIT_BODY` and `FLIT_TAIL`)
     - `SINGLE_PAYLOAD_WIDTH = 14` (bits `[13:0]` in `FLIT_SINGLE`)
     - `DECODED_LEN_WIDTH = 5` (register width for hardware length counter)
  3. **IPC FSM State Enumeration**:
     ```systemverilog
     typedef enum logic [2:0] {
         IPC_IDLE   = 3'b000,
         IPC_HEADER = 3'b001,
         IPC_BODY   = 3'b010,
         IPC_TAIL   = 3'b011,
         IPC_ERROR  = 3'b100
     } ipc_state_e;
     ```
  4. **Packet Construction & Extraction Functions**:
     - Update `create_flit` to support `flit_type`, `pkt_len`, and specialized payload widths.
     - Add dedicated constructors: `create_head_flit()`, `create_body_flit()`, `create_tail_flit()`, `create_single_flit()`.
     - Add field extraction functions: `get_flit_type()`, `get_pkt_id()`, `get_pkt_len()`.

### 2.2 `rtl/fifo/input_fifo.sv` (Ingress Buffer)
- **Baseline v0.2.0 Role**: Parameterizable First-Word Fall-Through (FWFT) FIFO with registered occupancy counters, independent ready flow control (`push_ready = !full`), and registered memory arrays.
- **v0.3.0 Impact**: **Zero Functional Change** (Preserved 100%).
- **Architectural Rationale**:
  - The v0.2.0 `input_fifo.sv` already provides strict combinational decoupling: `push_ready` reflects registered `!full`, preventing inter-router combinational loops.
  - The FWFT presentation allows the crossbar to sample the flit at the head of the FIFO combinational without an extra latency cycle.
  - Multi-flit wormhole switching operates correctly with shallow buffers (`DEPTH=4`), as the crossbar locks ensure uninterrupted transit once granted.

### 2.3 `rtl/routing/route_compute.sv` (Dimension-Order XY Routing)
- **Baseline v0.2.0 Role**: Purely combinational unit that compares destination coordinates (`dest_x`, `dest_y`) against current router coordinates (`curr_x`, `curr_y`) and asserts a one-hot request vector (`route_req[4:0]`).
- **v0.3.0 Impact**: **Preserved Core Logic / Controlled Invocation** (Milestone M3).
- **Architectural Rationale**:
  - The routing logic itself remains deterministic dimension-order XY routing.
  - In v0.3.0, route computation is invoked **exclusively during `FLIT_HEAD` (and `FLIT_SINGLE`)**.
  - During intermediate `FLIT_BODY` and `FLIT_TAIL` flits, the destination coordinates are not present in the flit payload. Instead, the Ingress Port Controller latches the computed `route_req` from the header flit and drives it persistently throughout the multi-flit transaction.

### 2.4 `rtl/arbitration/round_robin_arbiter.sv` (Egress Port Arbitration)
- **Baseline v0.2.0 Role**: Starvation-free two-tier round-robin arbiter granting at most one requesting client per cycle. Priority pointer advances upon `update_enable && grant_valid`.
- **v0.3.0 Impact**: **Preserved Core Module / Updated Control Hook** (Milestone M2).
- **Architectural Rationale**:
  - The internal arbiter logic is fully functional and starvation-free.
  - In v0.3.0, the signal driving `update_enable` changes from a per-flit handshake (`out_valid && out_ready`) to a **per-packet completion handshake**:
    $$\text{update\_enable}[o] = \text{egress\_handshake}[o] \land (\text{flit\_type} \in \{\text{FLIT\_TAIL}, \text{FLIT\_SINGLE}\} \lor \text{early\_tail\_err})$$
  - During `FLIT_HEAD` and `FLIT_BODY` handshakes, `update_enable` is held LOW, ensuring the priority pointer remains frozen at the current winner until the full packet is delivered.

### 2.5 `rtl/switch/crossbar_switch.sv` (5x5 Crossbar Switch)
- **Baseline v0.2.0 Role**: Parameterizable combinational multiplexer array mapping 5 input ports to 5 output ports based on an external `grant_matrix[(NUM_OUTPUTS*NUM_INPUTS)-1:0]`.
- **v0.3.0 Impact**: **Zero Functional Change** (Preserved 100%).
- **Architectural Rationale**:
  - The crossbar is purely combinational. Persistent multi-flit connections are enforced externally by holding the corresponding grant bit in `grant_matrix` asserted throughout the packet's duration.

### 2.6 `rtl/router/flexnoc_router.sv` (Top-Level Router)
- **Baseline v0.2.0 Role**: Integrated input FIFOs, route compute blocks, arbiters, and crossbar into a stateless single-flit router.
- **v0.3.0 Impact**: **Major Structural Refactoring** (Milestone M3).
- **Required Architectural Changes**:
  1. Instantiate 5 Ingress Port Controllers (IPCs) to latch header context and manage flit counters.
  2. Instantiate 5 Output Reservation Controllers (ORCs) to manage atomic crossbar locking.
  3. Decouple arbiter request generation:
     - When an output port is unlocked (`output_locked[o] == 0`), arbitrate among arriving headers.
     - When locked (`output_locked[o] == 1`), force grant strictly to `locked_owner[o]` and suppress competing requests.
  4. Integrate combinational `flit_count_next` evaluation for same-cycle tail length verification.
  5. Expand diagnostic outputs: `status_fifo_full`, `status_fifo_empty`, `status_route_err`, `status_framing_err`, `status_hang_alert`.

### 2.7 `rtl/network/mesh_top.sv` (2D Mesh Interconnect)
- **Baseline v0.2.0 Role**: Generated $M \times N$ 2D mesh grid of routers, inter-connecting East-West and North-South links, tying off boundary ports, and OR-reducing error flags into `status_err`.
- **v0.3.0 Impact**: **Moderate Modification** (Milestone M4).
- **Required Architectural Changes**:
  1. Add top-level `mesh_ready` output signal aggregating router readiness following reset.
  2. Aggregate multi-flit diagnostic signals (`status_framing_err`, `status_hang_alert`).
  3. Preserve parameterized $M \times N$ link bindings, boundary tie-offs, and clock/reset distributions.

---

## 3. Sub-Block Architectural Specifications

```
                       FLEXNOC V0.3.0 ROUTER SUB-BLOCKS
                       
  +-------------------------------------------------------------------------+
  |                           flexnoc_router                                |
  |                                                                         |
  |  INGRESS PORT i (x5)                              EGRESS PORT o (x5)    |
  |  +------------------+                             +------------------+  |
  |  |    input_fifo    |                             | round_robin_arb  |  |
  |  +--------+---------+                             +--------+---------+  |
  |           |                                                |            |
  |           v                                                v            |
  |  +------------------+    req[o][i]                +------------------+  |
  |  | Ingress Port     |---------------------------->| Output Reserv.   |  |
  |  | Controller (IPC) |                             | Controller (ORC) |  |
  |  | - route latch    |<----------------------------| - atomic lock    |  |
  |  | - flit counter   |    grant[o][i]              | - priority ptr   |  |
  |  | - anomaly check  |                             | - lock release   |  |
  |  +--------+---------+                             +--------+---------+  |
  |           |                                                |            |
  |           +-----------------------+                        |            |
  |                                   |                        |            |
  |                                   v                        v            |
  |                           +----------------------------------+          |
  |                           |         crossbar_switch          |          |
  |                           +----------------------------------+          |
  +-------------------------------------------------------------------------+
```

### 3.1 Ingress Port Controller (IPC)
One IPC is dedicated to each ingress port ($i \in [0, 4]$).

#### Internal State Machine (`ipc_state_e`):
- `IPC_IDLE`: FIFO is empty or router is awaiting a new packet header.
  - On valid `FLIT_HEAD`: Transition to `IPC_HEADER`. Latch `dest_x`, `dest_y`, `src_x`, `src_y`, `pkt_id`, and decode `decoded_len = {1'b0, pkt_len} + 5'd1`.
  - On valid `FLIT_SINGLE`: Latch packet ID and destination. Transition to `IPC_IDLE` upon egress handshake.
  - On orphan `FLIT_BODY` or `FLIT_TAIL`: Trap `ANOM-04`/`ANOM-05`. Assert `status_framing_err`. Transition to `IPC_ERROR`.
- `IPC_HEADER`: Header flit at FIFO head awaiting egress grant.
  - Assert route request `req[latched_out][i] = 1`.
  - Upon `egress_handshake[latched_out]`: Initialize `flit_count <= 5'd1`. Transition to `IPC_BODY`.
- `IPC_BODY`: Packet is locked through crossbar; intermediate flits streaming.
  - Flit counter advances on each `egress_handshake` using `flit_count_next`.
  - Detect early tail (`ANOM-01`): If flit at head is `FLIT_TAIL` and `flit_count_next < decoded_len`, latch error and transition to `IPC_IDLE` on handshake.
  - If flit at head is `FLIT_TAIL`: Transition to `IPC_TAIL`.
- `IPC_TAIL`: Final flit at head of FIFO awaiting egress transfer.
  - Upon `egress_handshake`: Verify `flit_count_next == decoded_len`. Release latched context. Transition to `IPC_IDLE`.
- `IPC_ERROR`: Framing violation latched. Hold pop enable LOW until reset or diagnostic intervention.

#### Register Storage per IPC:
- `state`: 3 bits (`ipc_state_e`)
- `latched_dest_x`, `latched_dest_y`: 4 bits ($2+2$)
- `latched_src_x`, `latched_src_y`: 4 bits ($2+2$)
- `latched_pkt_id`: 8 bits
- `decoded_len`: 5 bits ($1..16$)
- `flit_count`: 5 bits ($1..31$)
- `latched_route`: 5 bits (one-hot egress port select)
- `framing_err_sticky`: 1 bit
- **Total Flip-Flops per IPC**: ~35 FFs ($\times 5 = 175$ FFs per router).

---

### 3.2 Output Reservation Controller (ORC)
One ORC is dedicated to each egress port ($o \in [0, 4]$).

#### Functional Specification:
- **Lock Management**:
  - Register `output_locked[o]`: 1-bit flag indicating port is actively reserved by a multi-flit packet.
  - Register `locked_owner[o]`: 3-bit index ($0..4$) identifying the granted ingress port.
- **Lock Acquisition**:
  - Condition: `!output_locked[o] && egress_handshake[o] && (flit_type == FLIT_HEAD)`
  - Action at `posedge clk`:
    $$\text{output\_locked}[o] \le 1'b1; \quad \text{locked\_owner}[o] \le \text{winning\_arb\_idx};$$
- **Lock Holding**:
  - While `output_locked[o] == 1`:
    - Crossbar grant for output $o$ is hardwired: `grant[o] = (5'b1 << locked_owner[o])`.
    - Competing requests to output $o$ from other ingress ports are masked from the arbiter.
- **Lock Release**:
  - Condition: `output_locked[o] && egress_handshake[o] && ((flit_type == FLIT_TAIL) || early_tail_err)`
  - Action at `posedge clk`:
    $$\text{output\_locked}[o] \le 1'b0; \quad \text{locked\_owner}[o] \le 3'd0;$$
  - *Note on `early_tail_err` Ownership*: Premature packet termination (`ANOM_01_EARLY_TAIL`) arrives with `flit_type == FLIT_TAIL`, releasing the lock naturally via the `FLIT_TAIL` egress handshake. Flit counter validation and framing anomaly tracking are owned strictly by the Ingress Port Controller (IPC) in M3. The standalone ORC receives `in_flit_type` and does not define a separate stub port for `early_tail_err`.
- **Priority Pointer Advance**:
  - Advance arbiter pointer `priority_ptr` strictly when `egress_handshake[o]` occurs for `FLIT_TAIL` or `FLIT_SINGLE`. Gated during `FLIT_HEAD` and `FLIT_BODY`.
- **Hang Alert Watchdog**:
  - 14-bit saturation counter incrementing on each cycle `output_locked[o] == 1 && out_ready[o] == 0`.
  - If counter exceeds $T_{\text{hang}} = 10,000$ cycles, assert `status_hang_alert[o]`.
- **Total Flip-Flops per ORC**: 1 (lock) + 3 (owner) + 14 (watchdog) = 18 FFs ($\times 5 = 90$ FFs per router).

---

## 4. Signal Interface Changes

### 4.1 Router Diagnostic Ports (`flexnoc_router.sv`)
Baseline diagnostic interface:
```systemverilog
output wire [4:0] status_fifo_full,
output wire [4:0] status_fifo_empty,
output wire [4:0] status_route_err
```
v0.3.0 expanded diagnostic interface:
```systemverilog
output wire [4:0] status_fifo_full,
output wire [4:0] status_fifo_empty,
output wire [4:0] status_route_err,
output wire [4:0] status_framing_err, // Latched framing anomaly flags (1 per ingress)
output wire [4:0] status_hang_alert,   // Port reservation hang alert (1 per egress)
output wire       router_ready         // Router ready status (reset release handshake)
```

### 4.2 Top-Level Mesh Ports (`mesh_top.sv`)
v0.3.0 expanded mesh interface:
```systemverilog
// Flattened diagnostic error vectors
output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0] status_err,
output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0] status_framing_err,
output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0] status_hang_alert,
// Synchronous Coordinated Reset Handshake
output wire                                mesh_ready
```

---

## 5. Timing and Critical-Path Impact Analysis

### 5.1 Baseline v0.2.0 Critical Path
In v0.2.0, the primary critical path ran combinational from the Ingress FIFO read output through route compute, round-robin arbiter tier logic, crossbar multiplexer, to egress output valid:
$$\text{Path}_{\text{v0.2.0}}: T_{\text{FIFO\_out}} \rightarrow T_{\text{route\_compute}} \rightarrow T_{\text{arb\_priority}} \rightarrow T_{\text{xbar\_mux}} \rightarrow T_{\text{setup}}$$

### 5.2 v0.3.0 Multi-Flit Critical Path Analysis
In v0.3.0, the path splits between Header cycles and Body/Tail streaming cycles:

```
Cycle Phase                  Data / Control Path Elements                            Delay Profile
--------------------------------------------------------------------------------------------------
Header Cycle (Arb Path):     FIFO out -> Route Compute -> Arbiter Mux -> Xbar Mux    ~3.2 ns
Streaming Cycle (Locked):    FIFO out -> Crossbar Mux (select hardwired by lock)     ~1.4 ns
Counter Path:                Grant & Ready -> 5-bit Adder -> Next-State Mux -> FF    ~1.8 ns
```

1. **Header Evaluation Path**:
   - Because route computation and round-robin arbitration only occur during `FLIT_HEAD`, this path is identical to the baseline v0.2.0 single-flit delay.
   - The addition of the IPC request multiplexer introduces $\sim 1$ gate delay ($\sim 0.15\text{ ns}$), easily fitting within typical 100–200 MHz FPGA/ASIC envelopes.
2. **Body/Tail Streaming Path**:
   - During `FLIT_BODY` and `FLIT_TAIL` transmission, the crossbar select signals are driven directly from registered `locked_owner` bits.
   - The route compute and round-robin arbiter logic are completely bypassed!
   - **Result**: Data propagation delay during streaming is reduced by $\sim 56\%$, significantly opening timing margins on multi-flit transfers.
3. **Combinational Next-State Counter Path (`flit_count_next`)**:
   - Computes: `(fifo_valid && arb_grant && out_ready) ? (flit_count + 1) : flit_count`.
   - Involves a 5-bit adder and a 4-to-1 multiplexer ($\sim 6$ logic levels).
   - Operates in parallel with crossbar data transit, terminating in flip-flop setup at `posedge clk`.
   - **Timing Impact**: Slack is highly positive ($> 4.5\text{ ns}$ margin at 100 MHz in standard generic synthesis).

---

## 6. Resource Overhead & Area Estimates

Synthesizable gate and flip-flop estimates based on standard cell / Yosys generic gate models:

| Module / Component | Baseline v0.2.0 FFs | v0.3.0 FFs | $\Delta$ FFs | Baseline v0.2.0 LUTs/Gates | v0.3.0 LUTs/Gates | $\Delta$ Logic (%) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `input_fifo` (x5) | 680 | 680 | 0 | 450 | 450 | 0% |
| `route_compute` (x5) | 0 | 0 | 0 | 120 | 120 | 0% |
| `round_robin_arbiter` (x5) | 15 | 15 | 0 | 175 | 175 | 0% |
| `crossbar_switch` (1x) | 0 | 0 | 0 | 420 | 420 | 0% |
| **Ingress Port Controllers (x5)** | 0 | 175 | +175 | 0 | 280 | New Block |
| **Output Reservation Controllers (x5)** | 0 | 90 | +90 | 0 | 195 | New Block |
| **Router Glue & Diagnostics** | 0 | 10 | +10 | 45 | 85 | +88% |
| **Total per Router Tile** | **695** | **970** | **+275 (+39.5%)** | **1,210** | **1,725** | **+515 (+42.5%)** |
| **Total 2x2 Mesh (4 Routers)** | 2,780 | 3,880 | +1,100 | 4,840 | 6,900 | +42.5% |
| **Total 4x4 Mesh (16 Routers)** | 11,120 | 15,520 | +4,400 | 19,360 | 27,600 | +42.5% |

### Resource Scaling Summary:
- **Flip-Flops**: Increase by 275 FFs per router ($\sim 39.5\%$), dominated by packet header context latches (35 FFs per IPC) and hang-detection watchdog counters (14 FFs per ORC).
- **Combinational Logic**: Increases by $\sim 515$ equivalent gates per router ($\sim 42.5\%$), attributable to next-state counter logic, framing anomaly decoders, and arbiter lock multiplexing.
- **Buffer Storage**: Memory arrays inside `input_fifo.sv` remain unchanged (160 bits per port $\times 5 = 800$ bits per router), preserving minimal SRAM/register-file silicon area.
