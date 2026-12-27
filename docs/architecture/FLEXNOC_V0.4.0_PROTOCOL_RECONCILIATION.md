# FlexNoC v0.4.0 — Protocol Reconciliation and Hardening Design

**Status:** `PROPOSED — PENDING INDEPENDENT CODEX REVIEW AND PROJECT OWNER APPROVAL`
**Baseline Audited:** `v0.3.0` (`93c9b7572720f5157d96ceaafb5a1128613330e2`)

---

## 1. `IA-RTL-01`: Stalled-Output Ready/Valid Stability Violation

### 1.1 Root Cause (Directly Confirmed in Source)

Both modes of `rtl/router/flexnoc_router.sv` expose combinational arbitration grants directly to egress `out_valid` and `crossbar_switch.grant_matrix` when an output is unlocked:
- **Multi-flit mode (`MULTI_FLIT_ENABLE=1`):** `rtl/arbitration/output_reservation_controller.sv` drives `grant = arb_grant` and `out_valid = arb_grant_valid` whenever `!output_locked`. `round_robin_arbiter` has combinational output priority (`priority_ptr` resets to `0`, so Port `0` > Port `1` > ... > Port `4`). When a lower-priority port (e.g., North = `1`) is presented while `out_ready == 0`, `output_locked` stays `0` (ownership is only acquired on accepted `FLIT_HEAD`). When a higher-priority port (e.g., Local = `0`) arrives on the next cycle while `out_ready` is still `0`, `arb_grant` switches combinationally from Port `1` to Port `0`, mutating `out_data` under `out_valid == 1 && out_ready == 0`.
- **Legacy mode (`MULTI_FLIT_ENABLE=0`):** `rtl/router/flexnoc_router.sv:360-378` drives `out_valid_arr[o]` and `xbar_grant_matrix[(o*5)+:5]` directly from combinational `v02_arb_grant[o]`, creating the exact same violation.

### 1.2 Independent Local Reproduction on `v0.3.0` (`93c9b75`)

Reproduced in an isolated scratch testbench (`tb_repro_iartl01.sv`, removed after run, never tracked) using **Icarus Verilog `14.0 (devel)`**:
- **Stimulus:** Router `(1,1)` in `4x4` mesh, `out_east_ready = 0`. Cycle 1: North (`Port 1`) injects flit targeting East (`dest=(2,1)`). Cycle 2: North flit presented on `out_east` while `out_east_ready = 0`; Local (`Port 0`) injects flit targeting East. Cycle 3: Local arrives at FIFO head while `out_east_ready = 0`.
- **Observed violations:**
  - Multi-flit (`MULTI_FLIT_ENABLE=1`): `t=55000 prev_data=e5004001 -> cur_valid=1 cur_data=e5408002 (out_ready=0)` (`mf_viol=1`)
  - Legacy (`MULTI_FLIT_ENABLE=0`): `t=55000 prev_data=94010001 -> cur_valid=1 cur_data=95020002 (out_ready=0)` (`lg_viol=1`)
- **Impact note:** Both packets still transfer once backpressure releases (not proven packet loss), **but successful delivery is not ready/valid protocol compliance**.

*(Evidence classification: independently reproduced by Antigravity and directly confirmed via source inspection; Codex's 6-step SAT traces `D4404001 -> D5408002` and `51010001 -> 55020002` were cited from the audit summary.)*

---

## 2. Output Retention Correction Alternatives

| Criterion | Alt A: Retained Unlocked Grant (Recommended) | Alt B: Dedicated Output Elastic / Holding Stage | Alt C: Integrated Arbiter/Reservation State Machine |
| :--- | :--- | :--- | :--- |
| Valid & Data Stability | Holds `hold_valid` + `hold_idx` on `out_valid && !out_ready` until accepted or reset | Holds registered flit in output slice/skid | Holds selected grant in unified FSM |
| Ownership Semantics | **Strictly separated:** `output_locked` still acquired ONLY on accepted `FLIT_HEAD` | Ownership still acquired on accepted transfer into output slice | Higher risk of conflating pre-transfer selection with lock |
| `FLIT_SINGLE` / `BODY` / `TAIL` | Unchanged; `round_robin_arbiter` updates strictly on accepted `TAIL`/`SINGLE` | Requires extra pipeline tracking for `TAIL` / `router_ready` | Same as A but couples two concerns |
| FIFO Dequeue | Still strictly gated by `fifo_valid && grant && out_ready` | Dequeue shifts upstream to slice entry (changes `router_ready`) | Unchanged |
| Latency Impact | **0 extra cycles** (uncontended & contended paths unchanged) | **+1 cycle/hop** (alters `T_elapsed` and `T_inclusive`) | 0 extra cycles |
| Register Overhead (per output) | `~4` bits (`hold_valid` [1b] + `hold_idx` [3b]) × 5 outputs = `~20` bits/router | `33+` bits/output × 5 = `165+` bits/router | `~4–6` bits/output |
| Combinational Path | Breaks arbiter-change effect while stalled; preserves `out_ready` cut semantics | Fully registers `out_data`/`out_valid` | Similar to A |
| Verification Complexity | Low–medium; minimal diff in ORC + legacy router wrapper | High; alters all latency benchmarks and `router_ready` | Medium–high; harder to keep `round_robin_arbiter` generic |

### Recommended Architecture: **Alternative A — Retained Unlocked Grant**

Add minimal, reset-cleared retention state per egress output (`hold_valid` [1 bit] and `hold_idx` [3 bits] for `NUM_INPUTS=5`, parameterized width):
- When `rst_n == 0`: `hold_valid <= 1'b0`, `hold_idx <= '0`.
- When unlocked (`!output_locked` in multi-flit mode, or always in legacy mode):
  - If `!hold_valid && arb_grant_valid && !out_ready`: capture `hold_valid <= 1'b1`, `hold_idx <= arb_grant_idx`.
  - If `hold_valid`: override the presented grant strictly to `hold_idx` (`grant = (1 << hold_idx)`, `out_valid = req[hold_idx]`), ignoring any newly arriving competing requests until accepted (`out_valid && out_ready`) or reset.
  - On accepted transfer (`out_valid && out_ready`): `hold_valid <= 1'b0`, `hold_idx <= '0`, and `arb_update_enable` fires on `TAIL`/`SINGLE` (or every flit in legacy mode).
- **Critical invariant (for formal proof):** While `hold_valid == 1`, `req[hold_idx]` MUST remain `1` (because the held input's FIFO is not popped without `out_ready == 1` and cannot drop its request while `hold_valid == 1`). Verify this invariant explicitly via assertion and formal property!
- **Pre-transfer retention ≠ packet ownership:** `output_locked` remains `0` during a stalled `FLIT_HEAD` and transitions to `1` strictly upon accepted `FLIT_HEAD`.
- **Legacy mode reuse:** Apply the same tiny helper or inline retention registers inside `gen_v02_arbiters` in `flexnoc_router.sv` (keeping `round_robin_arbiter.sv` generic).
- **Watchdog interaction:** Stalled unlocked `HEAD`/`SINGLE` does NOT start `hang_timer` (which tracks locked multi-flit stalls); confirm whether watchdog scope should remain locked-only (default recommendation) in owner review.

---

## 3. Formal Protocol Verification Plan

Maintain a formal verification suite (`tb/formal/` in V04-M2) runnable with Yosys (`read_verilog -sv -formal` / `smtbmc` if available, or bounded SAT via existing OSS CAD Suite — **no new dependencies installed in M0**).

### Mandatory Properties (Sampled at `posedge clk` when `past_valid && rst_n && $past(rst_n)`)

1. **P1 — Source-Side Ready/Valid Stability (Both Modes):**
   `if ($past(out_valid && !out_ready)) assert(out_valid && (out_data == $past(out_data)));`
2. **P2 — Grant Mutual Exclusion & Input Exclusivity:** `$onehot0(out_grant[o])` and `$onehot0(in_grant[i])`.
3. **P3 — No Dequeue Without Handshake:** `if (fifo_rd_en[i]) assert(fifo_valid[i] && active_grant[i] && active_ready[i]);`
4. **P4 — Retained Selection Persistence:** `if ($past(hold_valid && !out_ready)) assert(hold_valid && (hold_idx == $past(hold_idx)) && req[hold_idx]);`
5. **P5 — Ownership Acquisition / Release Contract:** `output_locked` rises strictly on accepted `FLIT_HEAD` and falls strictly on accepted `FLIT_TAIL` or `!rst_n`.
6. **P6 — Priority Pointer Rotation:** `priority_ptr` advances strictly on accepted `TAIL`/`SINGLE` (multi-flit) or accepted flit (legacy), never during stalls.
7. **P7 — FIFO Occupancy Bounds:** `0 <= count <= FIFO_DEPTH`, no overflow push, no underflow pop.

### Legal Environment Assumptions & Cover Properties

- Inputs follow standard source ready/valid stability (`if ($past(in_valid[i] && !in_ready[i])) assume(in_valid[i] && in_data[i] == $past(in_data[i]));`).
- **Crucial:** Do NOT constrain competing higher-priority requests from arriving during an output stall — that scenario MUST remain legal so `v0.3.0` **fails P1** and `v0.4.0` **passes P1**.
- Cover properties: reach `hold_valid && !out_ready && competing_req_arrived`, `output_locked && !out_ready`, `FLIT_SINGLE` contention, intra-packet bubble, and back-to-back accepted `TAIL -> HEAD`.
- Explicitly label every proof result as **bounded (`BMC`, depth `k`)** vs **inductive (`k-induction`)** vs **simulation assertion** vs **coverage**.

---

## 4. `IA-RTL-02`: Supported Coordinate-Width Enforcement

### Confirmed Source Gap

- `rtl/network/mesh_ni_top.sv:103` permits `X_WIDTH, Y_WIDTH in [1, 16]`.
- `rtl/router/ingress_port_controller.sv:56-57` hardcodes:
  ```systemverilog
  wire [X_WIDTH-1:0] curr_dest_x = fifo_data[29 -: X_WIDTH];
  wire [Y_WIDTH-1:0] curr_dest_y = fifo_data[27 -: Y_WIDTH];
  ```
- Noncanonical widths (`X_WIDTH != 2` or `Y_WIDTH != 2`) silently overlap `flit_type` (`[31:30]`), `dest_y` (`[27:26]`), `src_x` (`[25:24]`), or `pkt_id` (`[21:14]`).

### Recommended Enforcement (V04-M2)

- In multi-flit modules (`mesh_ni_top.sv`, `flexnoc_ni.sv`, `ingress_port_controller.sv`, and `mesh_top.sv` when `MULTI_FLIT_ENABLE == 1`): guard `X_WIDTH == 2 && Y_WIDTH == 2 && DATA_WIDTH == 32` using **both** elaboration-safe checks (`generate if (...) $error(...)` or invalid-instance error for synthesis/elaboration) and simulation `initial $fatal(1, ...)`.
- Preserve legacy `MULTI_FLIT_ENABLE == 0` parameterization freedom where source slicing is genuinely parameterized (`dest_x = fifo_data[DATA_WIDTH-1 -: X_WIDTH]`).
- Verify both legal (`2x2`, `4x4`, `3x2`) and intentionally invalid (`X_WIDTH=3`, `Y_WIDTH=1`, `MESH_WIDTH=1`, `MESH_WIDTH=5`) parameter negative controls.

---

## 5. Malformed `FLIT_HEAD` (`F-C4-01`) & Anomaly Contract (`ANOM-08`)

- **`F-C4-01` (`FLIT_HEAD` with encoded `wire_len == 0`):** Currently `decode_pkt_len(4'd0) == 5'd1` treats a corrupted length-0 `HEAD` as a 1-flit packet inside `flexnoc_ni` RX. Proposed contract (pending owner approval): in `flexnoc_ni` RX, reject `FLIT_HEAD` with `wire_len == 0` **before** asserting `rx_rsp_valid`: assert `rx_error` / framing error, pop/discard the offending flit (or enter recoverable error state cleanly — **exact consumption policy to be locked before M2**), and confirm subsequent legal packets resume cleanly.
- **`ANOM-08` (invalid destination coordinate in smaller mesh):** Reconcile historical review text against actual `route_compute.sv` / `ingress_port_controller.sv` behavior (local diversion / `status_route_err` flag) and document the exact authoritative contract without claiming reset-free recovery where `IPC_ERROR` holds until reset.

---

## 6. `v0.3.1` Maintenance-Release Assessment

| Option | Assessment |
| :--- | :--- |
| Modify published `v0.3.0` tag | **Unacceptable** — violates release immutability |
| Ignore `IA-RTL-01` | **Unacceptable** — verified protocol violation |
| Fix in `v0.4.0` and evaluate `v0.3.1` after M2 | **Recommended** — preserves `v0.3.0`, avoids premature dual-branch maintenance before Retention Alt A is proven and formally verified |
| Immediate `v0.3.1` backport | Not authorized — defer decision until V04-M2 completes |

No maintenance branch, tag, issue, or advisory is created in M0.
