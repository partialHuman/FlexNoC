# FlexNoC v0.4.0 — Integrated Network Performance Measurement Specification

**Status:** `PROPOSED — PENDING INDEPENDENT CODEX REVIEW AND PROJECT OWNER APPROVAL`
**Applies To:** `mesh_ni_top` (`MULTI_FLIT_ENABLE=1`), with optional raw-mesh (`mesh_top`) causal diagnostic

---

## 1. Analytical Baseline Derivation (From `v0.3.0` RTL)

Derived directly from `rtl/ni/flexnoc_ni.sv:158-212`:
- `tx_req_ready = system_init_done && (tx_state == TX_IDLE) && pkt_buf_empty && !skid_valid`
- `TX_IDLE -> TX_COLLECT` (or `TX_INJECT` for `L=1`) takes `1` cycle on `tx_req_fire` (pushing `HEAD`/`SINGLE` into `tx_pkt_buffer`).
- For `L >= 2`, `TX_COLLECT` pushes `L - 1` `BODY`/`TAIL` flits (`L - 1` cycles with continuous `tx_data_valid`).
- `TX_INJECT` transfers `L` flits into `tx_skid_buffer` (`L` cycles with continuous `in_local_ready`).
- Because `tx_req_ready` requires `!skid_valid`, `1` additional cycle is consumed draining the final flit from `tx_skid_buffer` before the next `tx_req_fire` is permitted.

Therefore, under **idealized assumptions** (legal packet, zero contention, continuous endpoint payload, continuous downstream `in_local_ready`, no reset/error):
- **Minimum request spacing:** $2L + 1$ cycles.
- **Theoretical NI injection ceiling:** $I_{\max}(L) = \frac{L}{2L + 1}$ flits/cycle/source:
  - $L=1$: $1/3 = 0.3333$ (33.3%)
  - $L=2$: $2/5 = 0.4000$ (40.0%)
  - $L=4$: $4/9 = 0.4444$ (44.4%)
  - $L=8$: $8/17 = 0.4706$ (47.1%)
  - $L=16$: $16/33 = 0.4848$ (48.5%)
- **Uncontended request-to-RX-last latency:**
  - `T_elapsed = H + 2L + 2` cycles (`t_rx_last - t_tx_req`)
  - `T_inclusive = H + 2L + 3` cycles (`t_rx_last - t_tx_req + 1`)
  - *Note:* Alternative A (retained unlocked grant) adds **0 cycles** on uncontended paths, so these formulas are expected to remain unchanged in `v0.4.0` — to be empirically confirmed in V04-M4/M6 directed microbenchmarks.
- **Existing `v0.3.0` testbench comparability issue (`IA-PERF-02`):** The `2x2` (`20` cyc, $H=2, L=8$) and `4x4` (`31` cyc, $H=6, L=8$) system traces differ by `7` extra non-hop cycles due to differing endpoint payload-driving habits. Historical testbenches remain untouched; v0.4.0 uses a single common continuous-payload driver contract.

---

## 2. Dedicated Integrated Benchmark Architecture (V04-M4)

Testbench-only wrapper around unmodified `mesh_ni_top` (**no production RTL monitor ports**):
- **Independent open-loop traffic generator** per source node with explicit external demand queue (finite capacity `Q_MAX`; overflow **invalidates** any unqualified open-loop point and is logged explicitly).
- **Common continuous-payload endpoint driver** (zero unintended collection bubbles; optional deliberate bubble injection mode flagged in manifest).
- **Independent per-destination RX readiness** (continuous ready or parameterized backpressure pattern).
- **Passive edge-sampled probes** on `tx_req`, `tx_data`, `in_local`, `out_local`, `rx_rsp`, `rx_data`, `rx_last`, plus per-router link handshakes for attribution.
- **Independent transaction ledger** keyed by unique global `txn_id` (not `pkt_id` alone) tracking `(txn_id, src, dst, pkt_id, len, t_gen, t_req, t_collect_done, t_inj_head, t_inj_tail, t_rx_rsp, t_rx_last, epoch)`.

---

## 3. Authoritative Metric Contracts (Rising-Edge Convention)

All timestamps are integer cycle indices at `posedge clk`. Zero denominators export `null` (never `0`, `NaN`, or `Inf`).

| Metric | Definition / Boundaries | Units |
| :--- | :--- | :--- |
| Offered packet / flit load | Generated demand entering external queue / `(N × W)` | pkts/cyc/src, flits/cyc/src |
| Accepted packet / flit load | `tx_req_fire` / committed payload flits over window `W` | pkts/cyc/src, flits/cyc/src |
| Network injection / ejection rate | Accepted `in_local` / `out_local` handshakes over `W` | flits/cyc (aggregate & /src) |
| Delivered packet / flit throughput | Accepted `rx_last` / `rx_data` (or `rx_rsp` for `SINGLE`) over `W` | pkts/cyc, flits/cyc |
| Max protocol payload goodput | Header+stream useful bits per flit (excluding framing/routing overhead) | bits/cyc |
| Useful application goodput | Actually delivered payload bits over `W` | bits/cyc |
| External queueing latency | `t_req - t_gen` | cycles |
| NI collection latency | `t_collect_done - t_req` | cycles |
| Post-collection / serialization | `t_inj_head - t_collect_done`, `t_inj_tail - t_inj_head` | cycles |
| Network traversal latency | `t_rx_rsp - t_inj_head` (head) / `t_rx_last - t_inj_tail` (tail) | cycles |
| Request-to-completion latency | `t_rx_last - t_req` (elapsed; `+1` for inclusive) | cycles |
| Demand-to-completion latency | `t_rx_last - t_gen` (elapsed) | cycles |
| Latency distribution | Mean, p50 (median), p95, p99 across completed cohort | cycles |
| Link utilization / backpressure | `valid && ready` cycles / `W`; `valid && !ready` cycles / `valid` cycles | fraction `[0, 1]` |
| Fairness | Jain's fairness index across active flows/sources | `[0, 1]` |
| Conservation | `generated == external_remaining + in_flight + delivered` (`0` lost/dup) | exact integer check |

**`tx_done` rule:** Never use `tx_done` as destination receipt; `tx_done` is strictly local `in_local` handoff.

---

## 4. Open-Loop Traffic, Warm-Up, Measurement & Drain

- **Generation law:** For target per-source offered flit load $\rho$ and fixed packet length $L$, Bernoulli packet-generation probability is $p_{\text{packet}} = \rho / L$ per cycle per source. Mixed-length workloads record exact discrete distribution and empirical $E[L]$.
- **Phases:** (1) Reset + `system_init_done` → (2) Warm-up (`W_warm`, in-flight traffic preserved) → (3) Measurement window (`W_meas`, cohort tagged by `t_gen` or `t_req` explicitly) → (4) Bounded drain (`W_drain`, collecting slow completions without dropping tail samples) → (5) Conservation check.
- **Overload vs failure:** Incomplete drain or unbounded backlog growth under overload is recorded as `status="saturated"` (valid observation), **not** merged with silent corruption or protocol failures (`status="error"`). External queue overflow sets `queue_overflow=true` and invalidates open-loop qualification.
- **Statistics:** Independent PRNG stream per source/seed; aggregate across runs (`mean`, `min`, `max`, `std` across seeds — do **not** assume `5` seeds guarantees tight p99 confidence intervals without checking empirical dispersion).

---

## 5. Saturation & Bottleneck Attribution

Require multi-indicator evidence (never a flat curve alone) to classify:
1. **NI admission saturation:** `tx_req_ready` low while external queue grows and network links remain underutilized.
2. **NI serialization ceiling:** source injection approaches $I_{\max}(L) = L/(2L+1)$ with low router buffer occupancy.
3. **Router contention / HoL blocking:** high ingress occupancy and `out_valid && !out_ready` at contested intermediate hops.
4. **Internal network saturation:** multiple interior links near capacity with rising traversal latency.
5. **Destination ejection saturation:** high `out_local` stall at hotspot/all-to-one sink.

If the NI ceiling prevents reaching intrinsic mesh saturation, report explicitly and optionally run a raw-mesh (`mesh_top`) diagnostic for causal attribution.

---

## 6. Preliminary Benchmark Matrix (Subject to M6 Pilot Calibration)

| Tier | Scope | Purpose |
| :--- | :--- | :--- |
| **Tier 1** | `60` directed microbenchmarks (`2x2` & `4x4`, all Manhattan hops, $L \in \{1,2,4,8,16\}$, continuous `SINGLE`/`L=16`, mixed contention, stall/recovery, controlled bubbles) | Validate analytical equations & driver contract |
| **Tier 2** | `4` compact CI smoke runs | Fast regression guard in CI |
| **Tier 3** | `88` standard configs × `5` seeds = `440` executions (`Uniform Random`, `Hotspot`, `Neighbor`, `All-to-One`, `RX Backpressure`, fixed & mixed lengths; initial `2,000` warm-up / `10,000` meas / bounded drain = `5.28M` scheduled cycles before drain) | Primary characterization baseline (**not frozen until M6**) |
| **Tier 4** | Optional `40–80` extended research configs | Deferred / optional |

---

## 7. Result Schema & Provenance Manifest

Every experiment run exports a machine-readable JSON manifest containing:
- `schema_version`, `source_commit_sha`, `git_tree_sha`, `git_dirty`
- `tool_versions` (`iverilog`, `vvp`, `python`, `os`)
- `topology` (`width`, `height`, `fifo_depth`, `pkt_buf_depth`)
- `workload`, `length_dist`, `nominal_rho`, `actual_generated_rho`, `seed`, `driver_mode`, `queue_capacity`
- `windows` (`warmup`, `measurement`, `drain`), `command_invocation`
- `status` (`ok` | `saturated` | `queue_overflow` | `error`), `conservation`, `metrics`
- Separate dataset directories per RTL revision (`v0.3.0-baseline`, `v0.4.0-proto-fixed`, `v0.4.0-qualified`, future `v0.5.0-opt`) — **never mix revisions without explicit labeling**.
