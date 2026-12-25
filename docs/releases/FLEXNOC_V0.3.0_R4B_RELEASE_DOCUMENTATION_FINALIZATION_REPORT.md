# FlexNoC v0.3.0 — R4-B: Release Documentation Finalization Report

**Outcome:** **COMPLETE**
**Status:** `R4-B RELEASE DOCUMENTATION FINALIZATION COMPLETE — INDEPENDENT R4-C RELEASE READINESS REVIEW PENDING`
**Date:** 2026-12-25
**Branch:** `planning/v0.3.0-implementation-readiness`
**Starting Baseline (R4-A):** `ab9a8fb303cb053136c78b52ef7f0ddc135ed96c`
**Successful Hosted Engineering Candidate (RC3):** `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc` (Run `51799164482`)
**`F-R3E-01` Disposition:** **`DOCUMENTATION REMEDIATION COMPLETE — INDEPENDENT R4-C CLOSURE PENDING`**

---

## 1. Executive Summary

This documentation-only work package finalized the three release-facing documents (`README.md`, `CHANGELOG.md`, and `docs/releases/FLEXNOC_V0.3.0_RELEASE_NOTES_DRAFT.md`) using the formally accepted R4-A engineering evidence, remediated all stale pre-R3-D synthesis cell counts (`F-R3E-01`), preserved the `pyproject.toml` `0.1.0` version decision, validated all `18/18` local Markdown links, and passed a clean-workspace `make validate` (`exit 0`).

No RTL, testbench, Python runner/test, Makefile, CI workflow, `pyproject.toml`, or historical report was modified. No remote operations were performed.

---

## 2. Scope, Authorization & Commits

| Commit | Full SHA | Subject | Authorized Files | Diff Stat |
| :--- | :--- | :--- | :--- | :--- |
| **R4-B1** | `3be4ca4ed7ef682f587307562f693ec5563499aa` | `docs(readme): finalize v0.3.0 architecture and verification evidence` | `README.md` | `+23 / -18` |
| **R4-B2** | `27899889a1e0cf0d96862329ac1ce17a1680f83d` | `docs(release): finalize v0.3.0 changelog and publication-ready notes` | `CHANGELOG.md`, `docs/releases/FLEXNOC_V0.3.0_RELEASE_NOTES_DRAFT.md` | `+72 / -41` |

Exact changed files (`ab9a8fb..2789988`): `README.md`, `CHANGELOG.md`, `docs/releases/FLEXNOC_V0.3.0_RELEASE_NOTES_DRAFT.md` only.

---

## 3. Starting Git Baseline & Preservation

Verified via local & cached remote-tracking refs (no network operations performed in R4-B):
- Branch: `planning/v0.3.0-implementation-readiness` (clean)
- Starting HEAD: `ab9a8fb303cb053136c78b52ef7f0ddc135ed96c`
- `main`: `1d0cb0a777d638ac83e03d83a4dd565e3c050831`
- `release/v0.3.0-rc1`: `79a7944778b8c31cc6dcc777960fbd958d290913`
- `release/v0.3.0-rc2`: `bdf8c4d05eef140e289ffe5655e94735d61e5333`
- `release/v0.3.0-rc3`: `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`
- Tags: `v0.1.0` -> `8c6493b2c1b379ef39b078794e297e339b1717ea`, `v0.2.0` -> `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (no `v0.3.0` tag)
- Historical `results/synthesis_summary.json` SHA256: `73E7A633C0BA5E05C1934CBEE7E4A30F88195117CD014359380F9FE7163C3548` (unchanged)

---

## 4. Summary of Release-Facing Changes

- **`README.md` (`3be4ca4`):**
  - Updated release status notice to reflect completed local and hosted engineering acceptance (RC3 run `51799164482` on `6d85adc`), pending final documentation review and stable `v0.3.0` publication (`v0.2.0` remains latest stable).
  - Scoped CI badge label to `main / v0.2.0` and linked directly to RC3 run `51799164482`.
  - Fixed `F-R3E-01` cell counts in Supported Configurations and Synthesis Summary tables (`7,389 -> 7,369`, `11,081 -> 11,051`, `29,541 -> 29,461`).
  - Added separate Remediation Proofs (`179` formal ORC obligations + `266` differential `alloc_pid` checks, kept outside the `78,342` M5 check total), Hosted CI Validation summary, and Hosted vs Local synthesis comparison table.
  - Updated legacy benchmark provenance (`24/24` single-flit points, `0.00%` loss) and links to R4-A / R3-F reports.
- **`CHANGELOG.md` (`2789988`):**
  - Updated heading to `## [Unreleased] — v0.3.0` with publication-pending status notice.
  - Added `Verification` and `Compatibility` sections; documented Python `os.pathsep`, ORC enum cast, and `alloc_pid` loop-guard fixes; preserved `v0.1.0` and `v0.2.0` entries verbatim.
- **`docs/releases/FLEXNOC_V0.3.0_RELEASE_NOTES_DRAFT.md` (`2789988`):**
  - Retained draft filename; marked `PUBLICATION-READY DRAFT — STABLE RELEASE NOT YET AUTHORIZED`.
  - Rewrote into 11 external-reader-friendly sections with corrected local (`Yosys 0.70+219`) and hosted (`Yosys 0.52`) resource tables, explicit provenance, supported configurations, cross-platform compatibility, legacy benchmark scope, known limitations, and links to R4-A/R3-F/R3-E/M5 docs.

---

## 5. `F-R3E-01` Correction & Synthesis Resource Reference

| Target | Local Cells (`Yosys 0.70+219`) | Hosted Cells (`Yosys 0.52`) | Seq Inst | Reg Bits |
| :--- | ---: | ---: | ---: | ---: |
| `input_fifo` | 36 | 36 | 7 | 135 |
| `round_robin_arbiter` | 24 | 24 | 1 | 3 |
| `flexnoc_router` | 517 | 517 | 40 | 690 |
| `mesh_2x2` | 2,082 | 2,082 | 160 | 2,760 |
| `mesh_4x4` | 8,322 | 8,322 | 640 | 11,040 |
| `tx_pkt_buffer` | 93 | 93 | 19 | 525 |
| `tx_skid_buffer` | 23 | 23 | 5 | 68 |
| `flexnoc_ni` | 379 | 376 | 44 | 784 |
| `mesh_ni_top_2x2` | 7,369 | 7,337 | 557 | 6,837 |
| `mesh_ni_top_3x2` | 11,051 | 11,003 | 835 | 10,255 |
| `mesh_ni_top_4x4` | 29,461 | 29,333 | 2,225 | 27,345 |

Stale-value scan (`7389`, `7,389`, `11081`, `11,081`, `29541`, `29,541`) across `README.md`, `CHANGELOG.md`, and `FLEXNOC_V0.3.0_RELEASE_NOTES_DRAFT.md` returned **zero hits**. Sequential counts and register bits agree identically across all 11 targets (`0` mem, `0` latches). Integrated generic cell deltas (`-32`, `-48`, `-128`) are consistent with `-8` cells/tile between Yosys `0.52` and `0.70+219` (generic RTLIL only, not FPGA LUTs, area, power, or timing closure).

---

## 6. Version Metadata Decision & `F-R3E-02` Evidence Precision

- **`pyproject.toml`:** Retained at `version = "0.1.0"` per independent R2 acceptance (Python package metadata is not synchronized with RTL release tags and is not separately published).
- **`F-R3E-02` precision:** Raw `vvp` on `tb_output_reservation_controller` can exit `0` while printing `[FAIL]` and omitting `[ALL TESTS PASSED]`. `scripts/run_regression.py` checks `(sim_res.returncode == 0) and ("[ALL TESTS PASSED]" in out)`. Note that R4-A's integrated `system_2x2_v03` negative control rejected the mutated ORC via a fatal watchdog expiration (`RUNNER_EXIT=1`) — it did **not** directly exercise the exit-zero/missing-marker rejection path. Recommend R4-C confirm that exact path via an isolated unit test or targeted runner check.

---

## 7. Link, Formatting & Clean-Workspace Validation

- **Local Markdown links** across `README.md`, `CHANGELOG.md`, `FLEXNOC_V0.3.0_RELEASE_NOTES_DRAFT.md`: **`18/18` valid, `0` broken**. External URLs were not fetched during this local-only work package.
- **`git diff --check`:** Passed (`exit 0`) on both R4-B1 and R4-B2.
- **Clean-workspace `make validate` (detached worktree at `27899889a1e0cf0d96862329ac1ce17a1680f83d`, removed after run):**
  - `MAKE_VALIDATE_EXIT=0` | `WT_STATUS=''` (clean)
  - `results/synthesis_summary.json` SHA256: `73E7A633C0BA5E05C1934CBEE7E4A30F88195117CD014359380F9FE7163C3548` (unchanged)
  - Lint `5/5` (`0` warn/err), Python `66/66` (`0.129s`), Regression `14/14` (`16/16` execs, 3 C5-C seeds), Synthesis `11/11` (`0` mem, `0` latches, matching post-R3-D baseline: `379`/`7,369`/`11,051`/`29,461`).

---

## 8. Dispositions, Findings & Remaining Gates

- **`F-R3E-01`:** **`DOCUMENTATION REMEDIATION COMPLETE — INDEPENDENT R4-C CLOSURE PENDING`**
- **New findings (`F-R4B-*`):** None.
- **Remaining publication gates:**
  1. **`R4-C`** — Independent final release readiness review (formal `F-R3E-01` closure + `F-R3E-02` exit-zero/missing-marker check confirmation).
  2. **`R4-D`** — Separately authorized final revision hosted validation (if selected).
  3. **`R5`** — Publication-time `CHANGELOG.md` heading/date transition, `README.md` / release notes stable-status transition, merge to `main`, `v0.3.0` tag, and GitHub Release publication.
