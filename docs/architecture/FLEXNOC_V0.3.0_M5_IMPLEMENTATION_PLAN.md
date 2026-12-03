# FlexNoC v0.3.0 — M5 RTL Implementation Plan
## Network Interface (`flexnoc_ni`) & System-Level Integration (`mesh_ni_top`)

**Document Version:** 1.0.0  
**Status:** Implementation Plan (Pre-RTL Gate)  
**Date:** 2026-12-03  
**Approved Architecture Baseline:** `025605f06a47b22d5a2a56f31c1e82a4c772bea8` (`APPROVED WITH CONDITIONS`)  
**Target Branch:** `planning/v0.3.0-implementation-readiness`  

---

### 1. Executive Summary & Planning Scope

This implementation plan translates the approved Milestone M5 architecture into a staged, verification-gated RTL engineering roadmap for the FlexNoC Network Interface (`rtl/ni/flexnoc_ni.sv`) and the integrated system wrapper (`rtl/network/mesh_ni_top.sv`).

**Strict Scope Boundaries:**
- Reuses approved M1–M4 RTL (`flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv`, `crossbar_switch.sv`, `flexnoc_router.sv`, `mesh_top.sv`) **without modification**.
- Enforces `always_ff @(posedge clk or negedge rst_n)` across all sequential blocks to match `input_fifo.sv` and `flexnoc_router.sv` reset polarity and sensitivity identically (reconciling the prose description in `FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md` §2.2).
- Satisfies all three non-blocking review conditions (`F-R3-01`, `F-R3-02`, `F-R3-03`).

---

### 2. Module Decomposition & Dependency Graph

To keep each RTL module small, single-purpose, and independently unit-testable while avoiding unnecessary hierarchy:
1. `rtl/ni/tx_pkt_buffer.sv`: Parameterizable 16-entry flushable packet admission buffer (supports Store-and-Forward TX collection and 1-cycle synchronous flush on `TX_ABORT`).
2. `rtl/ni/tx_skid_buffer.sv`: Parameterizable 2-entry registered TX skid buffer driving `in_local_*` with 1 flit/cycle throughput and zero combinational `in_local_ready` path.
3. `rtl/fifo/input_fifo.sv`: Reused unchanged (`DEPTH=4`, `DATA_WIDTH=32`) as the NI RX elastic FIFO.
4. `rtl/ni/flexnoc_ni.sv`: Integrates TX collection/abort/injection FSMs, endpoint watchdog, RX cut-through streaming/anomaly FSM, `tx_pkt_buffer`, `tx_skid_buffer`, and `input_fifo`.
5. `rtl/network/mesh_ni_top.sv`: Top-level system wrapper instantiating `mesh_top` (`.MULTI_FLIT_ENABLE(1'b1)`) and $M \times N$ `flexnoc_ni` instances, computing `system_init_done` and `system_quiescent`.

```mermaid
flowchart TD
    PKG["flexnoc_pkg.sv (M1 - Unchanged)"]
    FIFO["input_fifo.sv (Baseline - Unchanged)"]
    ROUTER["flexnoc_router.sv (M3 - Unchanged)"]
    MESH["mesh_top.sv (M4 - Unchanged)"]

    PKTBUF["rtl/ni/tx_pkt_buffer.sv (New)"]
    SKID["rtl/ni/tx_skid_buffer.sv (New)"]
    NI["rtl/ni/flexnoc_ni.sv (New)"]
    SYS["rtl/network/mesh_ni_top.sv (New)"]

    PKG --> PKTBUF
    PKG --> NI
    PKTBUF --> NI
    SKID --> NI
    FIFO --> NI
    ROUTER --> MESH
    MESH --> SYS
    NI --> SYS
```

---

### 3. Detailed RTL Module Specifications

#### 3.1 `flexnoc_ni` (`rtl/ni/flexnoc_ni.sv`)

##### Parameters
- `DATA_WIDTH = flexnoc_pkg::DEFAULT_FLIT_WIDTH` (32)
- `X_WIDTH = flexnoc_pkg::DEFAULT_X_WIDTH` (2)
- `Y_WIDTH = flexnoc_pkg::DEFAULT_Y_WIDTH` (2)
- `FIFO_DEPTH = flexnoc_pkg::DEFAULT_FIFO_DEPTH` (4)
- `PKT_BUF_DEPTH = flexnoc_pkg::MAX_PKT_LEN` (16)
- `NI_NODE_X = 0`, `NI_NODE_Y = 0`
- `MESH_WIDTH = 2`, `MESH_HEIGHT = 2`
- `ENDPOINT_HANG_TIMEOUT = 500`

##### Complete Port Table

| Signal | Dir | Width | Reset Value | Handshake / Semantics | Stable-Under-Backpressure |
|---|---|:---:|:---:|---|---|
| `clk` | `input` | 1 | — | Rising-edge system clock | N/A |
| `rst_n` | `input` | 1 | — | Active-low async assert / sync deassert reset | N/A |
| `tx_req_valid` | `input` | 1 | `0` | TX packet command valid | Endpoint holds stable while `!tx_req_ready` |
| `tx_req_ready` | `output` | 1 | `0` | `system_init_done && (tx_state==TX_IDLE) && pkt_buf_empty && !skid_valid` | Registered/static gating |
| `tx_dest_x` | `input` | `X_WIDTH` | `0` | Target destination X (`< MESH_WIDTH`) | Endpoint holds stable while `tx_req_valid && !tx_req_ready` |
| `tx_dest_y` | `input` | `Y_WIDTH` | `0` | Target destination Y (`< MESH_HEIGHT`) | Endpoint holds stable while `tx_req_valid && !tx_req_ready` |
| `tx_pkt_id` | `input` | `8` | `0` | Packet identifier `pid` | Endpoint holds stable while `tx_req_valid && !tx_req_ready` |
| `tx_len` | `input` | `5` | `0` | Packet length `L` in flits (`1..16`) | Endpoint holds stable while `tx_req_valid && !tx_req_ready` |
| `tx_head_payload` | `input` | `14` | `0` | `[13:0]` for `FLIT_SINGLE`; `[9:0]` for `FLIT_HEAD` | Endpoint holds stable while `tx_req_valid && !tx_req_ready` |
| `tx_data_valid` | `input` | 1 | `0` | Subsequent BODY/TAIL payload valid | Endpoint holds stable while `!tx_data_ready` |
| `tx_data_ready` | `output` | 1 | `0` | `(tx_state == TX_COLLECT)` | Asserted throughout `TX_COLLECT` |
| `tx_data` | `input` | `22` | `0` | 22-bit payload slice for BODY/TAIL | Endpoint holds stable while `tx_data_valid && !tx_data_ready` |
| `tx_done` | `output` | 1 | `0` | 1-cycle pulse on `in_local` handshake of real TAIL/SINGLE (mutex with `tx_error`) | Pulses only on accepted fire |
| `tx_error` | `output` | 1 | `0` | 1-cycle pulse on invalid `tx_req` (`L==0 || L>16 || OOB`) or `TX_ABORT` | Local diagnostic |
| `rx_rsp_valid` | `output` | 1 | `0` | `(rx_state == RX_IDLE) && !rx_fifo_empty && (HEAD || SINGLE)` | Held `1` until `rx_rsp_ready` |
| `rx_rsp_ready` | `input` | 1 | `0` | Endpoint header/SINGLE accept | Endpoint-driven |
| `rx_src_x` | `output` | `X_WIDTH` | `0` | Source X sliced from `rx_fifo_data` | Stable via FWFT `mem[rd_ptr]` until `rx_rsp_fire` |
| `rx_src_y` | `output` | `Y_WIDTH` | `0` | Source Y sliced from `rx_fifo_data` | Stable via FWFT `mem[rd_ptr]` until `rx_rsp_fire` |
| `rx_pkt_id` | `output` | `8` | `0` | Packet ID sliced from `rx_fifo_data` | Stable via FWFT `mem[rd_ptr]` until `rx_rsp_fire` |
| `rx_len` | `output` | `5` | `0` | `5'd1` for `SINGLE`; `decode_pkt_len(flit[13:10])` for `HEAD` | Stable via FWFT `mem[rd_ptr]` until `rx_rsp_fire` |
| `rx_head_payload` | `output` | `14` | `0` | `flit[13:0]` for `SINGLE`; `{4'b0000, flit[9:0]}` for `HEAD` | Stable via FWFT `mem[rd_ptr]` until `rx_rsp_fire` |
| `rx_data_valid` | `output` | 1 | `0` | `((rx_state == RX_STREAM_BODY || rx_state == RX_STREAM_TAIL) && !rx_fifo_empty && valid_stream_flit)` | Held `1` until `rx_data_ready` |
| `rx_data_ready` | `input` | 1 | `0` | Endpoint BODY/TAIL payload accept | Endpoint-driven |
| `rx_data` | `output` | `22` | `0` | `rx_fifo_data[21:0]` | Stable via FWFT `mem[rd_ptr]` until `rx_data_fire` |
| `rx_last` | `output` | 1 | `0` | `1` on `FLIT_SINGLE` (`rx_rsp_valid`) or `FLIT_TAIL` (`rx_data_valid`) | Held stable with valid |
| `rx_error` | `output` | 1 | `0` | Asserted upon framing anomaly (`RX_ERROR`) | Latched / pulse per §3.6 |
| `in_local_data` | `output` | `32` | `0` | Driven by `tx_skid_buffer` head entry | Registered; held stable until `in_local_ready` |
| `in_local_valid` | `output` | 1 | `0` | `!skid_empty` (`skid_count > 0`) | Held `1` until `in_local_ready` |
| `in_local_ready` | `input` | 1 | `0` | Router local ingress ready | Zero combinational path to `skid_push_ready` |
| `out_local_data` | `input` | `32` | `0` | Driven by router local egress | Captured into `u_rx_fifo` |
| `out_local_valid` | `input` | 1 | `0` | Router local egress valid | Handshakes with `out_local_ready` |
| `out_local_ready` | `output` | 1 | `0` | `!rx_fifo_full` (`rx_fifo_count < 4`) | Strictly registered status |
| `system_init_done` | `input` | 1 | `0` | From `mesh_ni_top`; enables `tx_req_ready` | Persistent once latched HIGH |
| `ni_ready` | `output` | 1 | `0` | `rst_n && (tx_state==TX_IDLE) && (rx_state==RX_IDLE) && pkt_buf_empty && !skid_valid && rx_fifo_empty` | Used by `mesh_ni_top` |
| `status_framing_err` | `output` | `4` | `ANOM_NONE` | `flexnoc_pkg::framing_anomaly_e` error code | Sticky until reset or packet boundary |
| `status_tx_busy` | `output` | 1 | `0` | `(tx_state != TX_IDLE) || !pkt_buf_empty || skid_valid` | Active TX status |
| `status_rx_busy` | `output` | 1 | `0` | `(rx_state != RX_IDLE) || !rx_fifo_empty` | Active RX status |

---

#### 3.2 TX Packet Buffer (`rtl/ni/tx_pkt_buffer.sv`) & Admission FSM
- **Storage & Pointers:** `DEPTH = 16`, `DATA_WIDTH = 32`, `ADDR_WIDTH = $clog2(16) = 4` (`wr_ptr[3:0]`, `rd_ptr[3:0]`), `COUNT_WIDTH = $clog2(17) = 5` (`buf_count[4:0]`, range `0..16`).
- **Flush Control:** Synchronous `flush` input (asserted in `TX_ABORT`) resets `wr_ptr <= 0`, `rd_ptr <= 0`, `buf_count <= 0` in 1 cycle with zero flit leakage.
- **Overflow / Underflow Guards:** `push_fire = push_valid && !full` (`!full` when `buf_count < 16`); `pop_fire = pop_valid && !empty` (`!empty` when `buf_count > 0`). Because writes occur solely in `TX_IDLE`/`TX_COLLECT` and reads occur solely in `TX_INJECT`, `push_fire` and `pop_fire` are structurally mutually exclusive.
- **TX Collection Rules:**
  - Invalid request (`tx_len == 0 || tx_len > 16 || tx_dest_x >= MESH_WIDTH || tx_dest_y >= MESH_HEIGHT`): reject in `TX_IDLE`, assert `tx_error <= 1'b1` for 1 cycle, write 0 entries, stay in `TX_IDLE`.
  - $L = 1$: `create_single_flit(tx_dest_x, tx_dest_y, NI_NODE_X, NI_NODE_Y, tx_pkt_id, tx_head_payload[13:0])` written to buffer; transitions directly `TX_IDLE -> TX_INJECT`.
  - $L \in [2, 16]$: `create_head_flit(tx_dest_x, tx_dest_y, NI_NODE_X, NI_NODE_Y, tx_pkt_id, encode_pkt_len(tx_len), tx_head_payload[9:0])` written to entry 0; `collect_idx <= 5'd2`; transitions `TX_IDLE -> TX_COLLECT`.
  - In `TX_COLLECT`: `collect_idx < tx_len_latched` writes `create_body_flit(pid, tx_data)`; `collect_idx == tx_len_latched` writes `create_tail_flit(pid, tx_data)` and transitions to `TX_INJECT`.
  - Early/Excess endpoint data: No `tx_last` input exists on TX, preventing early tail framing injection; `tx_data_ready = 0` outside `TX_COLLECT`, preventing length overrun.

---

#### 3.3 Critical F-R3-01 Priority Implementation Requirement

To eliminate any timeout-boundary race during `TX_COLLECT`, RTL must implement an explicit `if / else if` priority hierarchy rather than relying on statement ordering:

```systemverilog
localparam int unsigned WD_WIDTH = $clog2(ENDPOINT_HANG_TIMEOUT + 1);

wire tx_req_fire  = tx_req_valid  && tx_req_ready;
wire tx_data_fire = tx_data_valid && tx_data_ready;
wire watchdog_hit = (tx_state == TX_COLLECT) && (watchdog_cnt == WD_WIDTH'(ENDPOINT_HANG_TIMEOUT));
```

**Exact Priority Tree inside `always_ff @(posedge clk or negedge rst_n)` (`TX_COLLECT`):**
1. **Priority 1 (`!rst_n`):** Reset overrides everything: `tx_state <= TX_IDLE; watchdog_cnt <= '0; tx_error <= 1'b0;`
2. **Priority 2 (`tx_data_fire`):** Strictly beats `watchdog_hit`!
   - Always resets `watchdog_cnt <= '0`.
   - If `collect_idx == tx_len_latched` (final-data handshake simultaneous with boundary): buffers real `FLIT_TAIL`, transitions `tx_state <= TX_INJECT`, keeps `tx_error <= 1'b0`.
   - If `collect_idx < tx_len_latched` (non-final handshake simultaneous with boundary): buffers `FLIT_BODY`, increments `collect_idx <= collect_idx + 5'd1`, stays in `TX_COLLECT`.
3. **Priority 3 (`!tx_data_fire && watchdog_hit`):** No handshake on boundary cycle -> transitions `tx_state <= TX_ABORT`, `watchdog_cnt <= '0`, triggers 1-cycle `buf_flush` and `tx_error <= 1'b1`.
4. **Priority 4 (`!tx_data_fire && !watchdog_hit`):** Increments `watchdog_cnt <= watchdog_cnt + 1'b1`.

---

#### 3.4 TX Injection & Two-Entry TX Skid Buffer (`rtl/ni/tx_skid_buffer.sv`)
- **`tx_skid_buffer.sv`:**
  - Storage: `logic [DATA_WIDTH-1:0] mem [0:1]`; `wr_ptr` (1 bit), `rd_ptr` (1 bit), `skid_count[1:0]` (`0..2`).
  - Equations: `empty = (skid_count == 2'd0)`, `full = (skid_count == 2'd2)`, `skid_valid = !empty`.
  - Push (`!pkt_buf_empty && !skid_full`) and Pop (`!skid_empty && in_local_ready`):
    - `{push_fire, pop_fire} == 2'b10`: `skid_count <= skid_count + 2'd1`.
    - `{push_fire, pop_fire} == 2'b01`: `skid_count <= skid_count - 2'd1`.
    - `{push_fire, pop_fire} == 2'b11`: `wr_ptr <= ~wr_ptr; rd_ptr <= ~rd_ptr; skid_count <= skid_count;` (**1 flit/cycle sustained throughput**).
  - `in_local_valid = !empty` and `in_local_data = mem[rd_ptr]` are **purely registered** with **zero combinational path from `in_local_ready`**.
- **Completion (`TX_INJECT -> TX_IDLE`):**
  - Real `FLIT_TAIL` (or `FLIT_SINGLE`) holds `in_local_valid = 1` and `in_local_data` static until `in_local_ready == 1`.
  - Transition to `TX_IDLE` and 1-cycle `tx_done <= 1'b1` occur **exclusively** on `pkt_buf_empty && (skid_count == 2'd1) && in_local_valid && in_local_ready`.

---

#### 3.5 RX Cut-Through Engine
- Uses `rtl/fifo/input_fifo.sv` (`DEPTH = 4`, `DATA_WIDTH = 32`, FWFT `pop_data = mem[rd_ptr]`).
- **States:** `RX_IDLE`, `RX_STREAM_BODY`, `RX_STREAM_TAIL`, `RX_ERROR`.
- **Single-Cycle Cut-Through Presentation (Zero Combinational Loop):**
  - In `RX_IDLE`, when `!rx_fifo_empty`:
    - If `FLIT_SINGLE` (`flit[31:30] == FLIT_SINGLE`): asserts `rx_rsp_valid = 1`, `rx_last = 1`, `rx_len = 5'd1`, `rx_head_payload = flit[13:0]`. On `rx_rsp_fire`, pops `u_rx_fifo` and stays in `RX_IDLE`.
    - If `FLIT_HEAD`: asserts `rx_rsp_valid = 1`, `rx_last = 0`, `rx_len = decode_pkt_len(flit[13:10])`, `rx_head_payload = {4'b0000, flit[9:0]}`. On `rx_rsp_fire`, pops `u_rx_fifo`, latches `rx_latched_pid`, `rx_decoded_len`, `rx_flit_idx <= 5'd2`, moves to `RX_STREAM_TAIL` ($L=2$) or `RX_STREAM_BODY` ($L>2$).
    - If orphan `FLIT_BODY` (`ANOM-04`) or `FLIT_TAIL` (`ANOM-05`): latches `status_framing_err`, asserts `rx_error <= 1'b1`, transitions to `RX_ERROR`.
  - In `RX_STREAM_BODY` / `RX_STREAM_TAIL`:
    - Checks `ftype == FLIT_BODY` (in `RX_STREAM_BODY`) or `FLIT_TAIL` (in `RX_STREAM_TAIL`), `get_flit_pkt_id(rx_fifo_data) == rx_latched_pid`, and absence of early `FLIT_TAIL` (`ANOM-01`) or unexpected `FLIT_HEAD` (`ANOM-06`).
    - If valid: presents `rx_data_valid = 1`, `rx_data = rx_fifo_data[21:0]`, `rx_last = (rx_state == RX_STREAM_TAIL)`. On `rx_data_fire`, pops `u_rx_fifo` and advances `rx_flit_idx` or returns to `RX_IDLE`.
    - If anomaly detected: does not forward corrupted data (`rx_data_valid = 0`), sets `rx_error <= 1'b1` and specific `status_framing_err`, drains corrupted flit(s) in `RX_ERROR` until clean boundary or `rst_n == 0`.
  - **100% Backpressure Isolation:** `out_local_ready = !rx_fifo_full` depends strictly on registered `fifo_count < 4` in `input_fifo.sv`. Endpoint `rx_rsp_ready` / `rx_data_ready` cannot create any combinational loop to `out_local_ready`.

---

#### 3.6 `mesh_ni_top` (`rtl/network/mesh_ni_top.sv`)
- Instantiates unchanged `mesh_top #(.MULTI_FLIT_ENABLE(1'b1), ...)` and $M \times N$ `flexnoc_ni #(.NI_NODE_X(x), .NI_NODE_Y(y), ...)` blocks indexed by `NODE_ID = (y * MESH_WIDTH) + x`.
- Connects `flexnoc_ni[NODE_ID].in_local_*` $\to$ `mesh_top.in_local_*[NODE_ID]` and `mesh_top.out_local_*[NODE_ID]` $\to$ `flexnoc_ni[NODE_ID].out_local_*`.
- Evaluates readiness hierarchy:
  - `ni_init_all = &ni_ready`
  - `system_init_done` (FF, async active-low `rst_n`): `if (!rst_n) system_init_done <= 1'b0; else if (mesh_ready && ni_init_all) system_init_done <= 1'b1;`
  - `system_quiescent = mesh_ready && ni_init_all` (combinational diagnostic status; never gates `tx_req_ready`).
- Exposes per-node endpoint TX/RX buses, `mesh_ready`, `system_init_done`, `system_quiescent`, `status_err`, `status_framing_err`, `status_hang_alert`, `ni_status_framing_err`.

---

### 4. Staged Implementation Order & Acceptance Criteria

1. **Phase 1 — TX Packet Buffer (`rtl/ni/tx_pkt_buffer.sv` + `tb/unit/tb_tx_pkt_buffer.sv`):**
   - Frozen interface: `push/pop/flush/full/empty/count`.
   - Acceptance: 100% pass on depth 16, boundary `0..16`, pointer wraparound, synchronous flush, reset.
2. **Phase 2 — Two-Entry TX Skid Buffer (`rtl/ni/tx_skid_buffer.sv` + `tb/unit/tb_tx_skid_buffer.sv`):**
   - Frozen interface: `push/pop/full/empty/skid_valid/count`.
   - Acceptance: Simultaneous push/pop at 1 flit/cycle, stall recovery, Verilator `-Wall` clean.
3. **Phase 3 — `flexnoc_ni` Complete Integration (`rtl/ni/flexnoc_ni.sv` + `tb/unit/tb_flexnoc_ni.sv`):**
   - Implements TX collection/abort/F-R3-01 priority/injection + RX cut-through + watchdog/readiness.
   - Rollback: Revert unmerged branch commit cleanly; M1–M4 RTL untouched.
   - Acceptance: All unit-level TC-NI scenarios pass; 0 interleaving violations; Verilator clean.
4. **Phase 4 — Dual-NI Loopback & 2×2/4×4 `mesh_ni_top` (`rtl/network/mesh_ni_top.sv` + `tb/mesh/tb_system_2x2_v03.sv`, `tb/mesh/tb_system_4x4_v03.sv`):**
   - Acceptance: All 30 TC-NI scenarios + additional implementation tests pass; 240-pair sweep 100% bit-exact.
5. **Phase 5 — Lint, Structural Yosys Synthesis & Baseline Regression:**
   - Re-verify untouched 8/8 v0.2 regression + M1–M4 tests + Verilator `-Wall` + Yosys `proc; opt; check -assert; stat`.

---

### 5. Build, Validation & Measurement Strategy

#### 5.1 Preserved Baseline Commands (Unmodified Scripts)
- `python scripts/run_regression.py all` (must remain 8/8 PASS)
- `python scripts/run_lint.py` & `python scripts/run_synthesis.py`

#### 5.2 M5 Verification & Synthesis Commands
```powershell
$env:PATH = "$env:USERPROFILE\scoop\apps\oss-cad-suite-nightly\current\bin;$env:USERPROFILE\scoop\apps\oss-cad-suite-nightly\current\lib;$env:PATH"
$env:VERILATOR_ROOT = "$env:USERPROFILE\scoop\apps\oss-cad-suite-nightly\current\share\verilator"

# Full RTL Lint (M1-M5)
verilator_bin --lint-only -Wall -Wno-DECLFILENAME -Irtl/common `
    rtl/common/flexnoc_pkg.sv rtl/fifo/input_fifo.sv rtl/routing/route_compute.sv `
    rtl/arbitration/round_robin_arbiter.sv rtl/arbitration/output_reservation_controller.sv `
    rtl/switch/crossbar_switch.sv rtl/router/ingress_port_controller.sv `
    rtl/router/flexnoc_router.sv rtl/network/mesh_top.sv `
    rtl/ni/tx_pkt_buffer.sv rtl/ni/tx_skid_buffer.sv rtl/ni/flexnoc_ni.sv rtl/network/mesh_ni_top.sv

# Yosys Structural Check & Synthesis Statistics (NI + 2x2/4x4 Mesh)
yosys -p "read_verilog -sv -Irtl/common rtl/common/flexnoc_pkg.sv rtl/fifo/input_fifo.sv rtl/ni/tx_pkt_buffer.sv rtl/ni/tx_skid_buffer.sv rtl/ni/flexnoc_ni.sv; hierarchy -check -top flexnoc_ni; proc; opt; memory; opt; check -assert; stat"
```
*(Structural Yosys checks verify 0 latches and report exact synthesized cell/FF/`$mem` counts; physical FPGA/ASIC timing closure and routed PPA belong to M7.)*

#### 5.3 Resource & Latency Acceptance Targets
- **Analytical Resource Baselines (Non-PPA):** `794 FFs`/NI (all-FF TX buffer) or `282 FFs`/NI (LUTRAM TX buffer), `~240 LUTs`/NI; 2×2 (`3,176` / `1,128` FFs), 4×4 (`12,704` / `4,512` FFs). Yosys `stat` will record actual synthesized `$dff*`, `$lut`/`$_MUX_`, and `$mem` bits/RAM inference.
- **Latency Measurement:** Testbench tracks:
  1. *Endpoint Handshake Latency:* Cycles from `tx_req_fire` to final `tx_data_fire` ($= L$).
  2. *First-Flit Arrival Latency:* Cycles from `tx_req_fire` to destination `rx_rsp_valid` ($= H + L + 3$).
  3. *Complete-Packet Latency:* Cycles from `tx_req_fire` to destination `rx_last` fire ($= H + 2L + 3$, valid for all $L \in [1, 16]$ under continuous ready/valid).

---

### 6. Non-Blocking Review Conditions Disposition
- **F-R3-01:** Explicitly mandated via 4-tier priority equations in §3.3 and dedicated boundary test `TC-NI-22` / `TC-NI-31`.
- **F-R3-02:** Resolved in `FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md` line 228 (`504` aligned, committed separately).
- **F-R3-03:** Explicitly scheduled in Phase 5 Yosys `stat` capture for `flexnoc_ni` and `mesh_ni_top`.
