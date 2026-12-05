# FlexNoC v0.3.0 — C5 System-Level NI Integration Implementation Plan

**Document ID:** `FLEXNOC-V0.3.0-C5-IMPL-PLAN`
**Branch:** `planning/v0.3.0-implementation-readiness`
**Baseline HEAD:** `c315ae5590b59837c67c6ff7785f1431d51b9f11` (`FLEXNOC_V0.3.0_INDEPENDENT_C4_REVIEW.md`)
**Target Module:** `rtl/network/mesh_ni_top.sv` (New Wrapper; `mesh_top.sv` Unmodified)

---

## 1. Executive Scope & Architectural Decision

**C5** integrates the independently approved `flexnoc_ni` (C3 TX + C4 RX) with the frozen M4 `mesh_top` (`MULTI_FLIT_ENABLE = 1'b1`) via a new top-level system wrapper `rtl/network/mesh_ni_top.sv`.

- **No modification to `rtl/network/mesh_top.sv`:** Per `FLEXNOC_V0.3.0_M5_IMPLEMENTATION_PLAN.md` §3.6 and `FLEXNOC_V0.3.0_M5_IMPLEMENTATION_COMMIT_PLAN.md` §1, `mesh_top.sv` and all M1–M4 RTL remain untouched.
- **No modification to `rtl/ni/flexnoc_ni.sv`, `tx_pkt_buffer.sv`, or `tx_skid_buffer.sv`:** C1–C4 RTL is preserved as-is.

---

## 2. Exact `mesh_ni_top` Module Interface & Parameterization

```systemverilog
module mesh_ni_top #(
    parameter int unsigned DATA_WIDTH            = flexnoc_pkg::DEFAULT_FLIT_WIDTH,
    parameter int unsigned X_WIDTH               = flexnoc_pkg::DEFAULT_X_WIDTH,
    parameter int unsigned Y_WIDTH               = flexnoc_pkg::DEFAULT_Y_WIDTH,
    parameter int unsigned FIFO_DEPTH            = flexnoc_pkg::DEFAULT_FIFO_DEPTH,
    parameter int unsigned PKT_BUF_DEPTH         = flexnoc_pkg::MAX_PKT_LEN,
    parameter int unsigned MESH_WIDTH            = 2,
    parameter int unsigned MESH_HEIGHT           = 2,
    parameter int unsigned HANG_TIMEOUT_CYCLES   = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES,
    parameter int unsigned ENDPOINT_HANG_TIMEOUT = 500
)( ... );
```

Let `NUM_NODES = MESH_WIDTH * MESH_HEIGHT`. Flattened per-endpoint ports (indexed by `NODE_ID = (y * MESH_WIDTH) + x`):

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk`, `rst_n` | `input` | 1 | Global clock and active-low async reset |
| `tx_req_valid` / `tx_req_ready` | `in`/`out` | `NUM_NODES` | Per-NI TX request handshake |
| `tx_dest_x` / `tx_dest_y` | `input` | `NUM_NODES * X_WIDTH` / `Y_WIDTH` | Destination mesh coordinates |
| `tx_pkt_id` | `input` | `NUM_NODES * 8` | 8-bit packet identifier |
| `tx_len` | `input` | `NUM_NODES * 5` | Packet length `1..16` |
| `tx_head_payload` | `input` | `NUM_NODES * 14` | `[13:0]` for SINGLE, `[9:0]` for HEAD |
| `tx_data_valid` / `tx_data_ready` | `in`/`out` | `NUM_NODES` | Per-NI TX BODY/TAIL stream handshake |
| `tx_data` | `input` | `NUM_NODES * 22` | 22-bit TX stream payload |
| `tx_done` / `tx_error` | `output` | `NUM_NODES` | 1-cycle local injection pulse / TX error pulse |
| `rx_rsp_valid` / `rx_rsp_ready` | `out`/`in` | `NUM_NODES` | Per-NI RX header/SINGLE cut-through handshake |
| `rx_src_x` / `rx_src_y` | `output` | `NUM_NODES * X_WIDTH` / `Y_WIDTH` | Source coordinates |
| `rx_pkt_id` | `output` | `NUM_NODES * 8` | Received packet ID |
| `rx_len` | `output` | `NUM_NODES * 5` | Decoded packet length `1..16` |
| `rx_head_payload` | `output` | `NUM_NODES * 14` | `[13:0]` for SINGLE, `{4'b0, [9:0]}` for HEAD |
| `rx_data_valid` / `rx_data_ready` | `out`/`in` | `NUM_NODES` | Per-NI RX BODY/TAIL stream handshake |
| `rx_data` | `output` | `NUM_NODES * 22` | 22-bit RX stream payload |
| `rx_last` / `rx_error` | `output` | `NUM_NODES` | End-of-packet / 1-cycle RX anomaly pulse |
| `mesh_ready` | `output` | 1 | `mesh_top.mesh_ready` (`rst_n && (&router_ready_all)`) |
| `system_init_done` | `output` | 1 | Latched HIGH post-reset; clears only on `rst_n == 0` |
| `system_quiescent` | `output` | 1 | `mesh_ready && (&ni_ready_all)` (diagnostic only) |
| `ni_ready` | `output` | `NUM_NODES` | Per-NI idle readiness |
| `status_err` | `output` | `NUM_NODES` | Per-router `route_err` from `mesh_top` |
| `status_framing_err` | `output` | `NUM_NODES` | Per-router `status_framing_err` from `mesh_top` |
| `status_hang_alert` | `output` | `NUM_NODES` | Per-router `status_hang_alert` from `mesh_top` |
| `ni_status_framing_err` | `output` | `NUM_NODES * 4` | Per-NI 4-bit `framing_anomaly_e` code |
| `status_tx_busy` / `status_rx_busy` | `output` | `NUM_NODES` | Per-NI active TX / RX diagnostics |

---

## 3. Router-Local Connectivity & Coordinate Mapping

```text
  Endpoint[NODE_ID] <===> flexnoc_ni[NODE_ID] <===> mesh_top.PORT_LOCAL[NODE_ID]
                            |   ^                      |   ^
       in_local_data/valid -+   |                      |   +- out_local_data/valid
       in_local_ready <---------+                      +----> out_local_ready
```

- **Coordinate Assignment:** For `y in 0..MESH_HEIGHT-1` and `x in 0..MESH_WIDTH-1`, `NODE_ID = (y * MESH_WIDTH) + x`, `NI_NODE_X = x`, `NI_NODE_Y = y`.
- **Parameter Legality:** `MESH_WIDTH >= 1`, `MESH_HEIGHT >= 1`, `MESH_WIDTH <= (1 << X_WIDTH)`, `MESH_HEIGHT <= (1 << Y_WIDTH)`. (Note: `1x1` compile compatibility of `mesh_top.sv` link arrays `[0:MESH_WIDTH-2]` must be verified in C5 Stage 1 before claiming 1×1 support.)
- **XY Routing:** `flexnoc_ni` embeds `tx_dest_x`, `tx_dest_y`, `NI_NODE_X`, `NI_NODE_Y` into `FLIT_HEAD` / `FLIT_SINGLE`; `mesh_top` routes X-first then Y-second to `PORT_LOCAL` at `(tx_dest_x, tx_dest_y)`.

---

## 4. Reset, Readiness & Concurrency Architecture

1. **Reset (`rst_n == 0`):** `mesh_ready = 0`, `ni_ready = '0`, `system_init_done <= 1'b0`, `system_quiescent = 0`, all `tx_req_ready = '0`.
2. **Cycle 1 Post-Reset:** Routers exit reset (`mesh_ready = 1`); all NIs idle (`&ni_ready = 1`).
3. **Cycle 2 Post-Reset:** `system_init_done <= 1'b1`. Remains `1'b1` during all active traffic until next `rst_n == 0`.
4. **Concurrent Admission:** `tx_req_ready[n]` depends solely on `system_init_done` and node `n`'s local TX state — never on `system_quiescent` or other nodes. Multiple nodes inject and receive simultaneously; contention is resolved fairly by router `round_robin_arbiter` and `output_reservation_controller` per packet.

---

## 5. Staged C5 Implementation Roadmap

1. **Stage C5-A — System Wrapper RTL (`rtl/network/mesh_ni_top.sv`):** Implement `mesh_ni_top`, instantiate `mesh_top` (`.MULTI_FLIT_ENABLE(1'b1)`) and `NUM_NODES` `flexnoc_ni` instances, implement `system_init_done` and `system_quiescent`, pass Verilator `--lint-only -Wall` and Yosys `check -assert; stat` (2×2 and 4×4; check 1×1 elaboration).
2. **Stage C5-B — 2×2 System Verification (`tb/mesh/tb_system_2x2_v03.sv`):** Validate reset/readiness (`system_init_done`, `system_quiescent`), 12-pair all-to-all sweep (`L=1,2,4,16`), simultaneous injection, opposite-direction traffic, contention, endpoint/router backpressure, `tx_done` local semantics, RX anomalies, and randomized scoreboard.
3. **Stage C5-C — 4×4 System Verification & Regression (`tb/mesh/tb_system_4x4_v03.sv`):** Validate 240-pair all-to-all sweep, 4-way hotspot contention, latency $H + 2L + 3$, deterministic randomized traffic, plus full C1/C2/C3/C4 and M1–M4 (`scripts/run_regression.py all`) regression.
4. **Stage C5-D — C5 Implementation Report (`docs/architecture/FLEXNOC_V0.3.0_C5_IMPLEMENTATION_REPORT.md`):** Record exact SHAs, Yosys generic cell counts, latency/throughput measurements, and carried-forward findings.

---

## 6. C4 Findings Carried Forward

| ID | Severity | C5 Consequence & Disposition |
|---|---|---|
| **F-C4-01** | **LOW** | `flexnoc_ni` TX only emits `FLIT_HEAD` for $L \ge 2$ and `FLIT_SINGLE` for $L=1$, so `mesh_ni_top` internal traffic cannot trigger `wire_len==0` on `FLIT_HEAD`. Only an external fault-injection test at router egress could hit it. |
| **F-C4-02** | **LOW** | Active-traffic reset in `tb_system_2x2_v03.sv` will naturally exercise system reset across concurrent TX and RX states. |
| **F-C4-03** | **INFO** | `mesh_ni_top` does not call `flexnoc_pkg::get_flit_pkt_id`, so Yosys `read_verilog -sv` remains unaffected. |
