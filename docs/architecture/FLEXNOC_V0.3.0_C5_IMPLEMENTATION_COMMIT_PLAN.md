# FlexNoC v0.3.0 — C5 Implementation Commit Plan

**Document ID:** `FLEXNOC-V0.3.0-C5-COMMIT-PLAN`
**Branch:** `planning/v0.3.0-implementation-readiness`
**Baseline HEAD:** `c315ae5590b59837c67c6ff7785f1431d51b9f11`

---

## 1. Atomic Commit Policy

- **Zero modification** to M1–M4 RTL (`mesh_top.sv`, `flexnoc_router.sv`, `flexnoc_pkg.sv`, etc.), C1–C4 RTL (`flexnoc_ni.sv`, `tx_pkt_buffer.sv`, `tx_skid_buffer.sv`), historical reviews, or release tags (`v0.1.0`, `v0.2.0`).
- **No `git reset`, `git rebase`, `git commit --amend`, or `git push`.**
- **Pre-Commit Gate:** `git diff --cached --check`, `iverilog -g2012 -Irtl/common` clean compile, `[ALL TESTS PASSED]`, Verilator `--lint-only -Wall -Wno-DECLFILENAME` 0 warnings/errors, and Yosys `check -assert` 0 problems.

---

## 2. Staged C5 Commit Sequence

| Stage | Files Created | Commit Message | Mandatory Pre-Commit Gate |
|:---:|---|---|---|
| **C5-A** | `rtl/network/mesh_ni_top.sv` | `feat(mesh): integrate NI array with mesh_top in mesh_ni_top` | Verilator `--lint-only -Wall` 0 warnings across full M1–M5 tree; Yosys `check -assert; stat` clean for 2×2 and 4×4 `mesh_ni_top`. |
| **C5-B** | `tb/mesh/tb_system_2x2_v03.sv` | `test(mesh): implement 2x2 NI-mesh system verification suite` | `vvp` `tb_system_2x2_v03` `[ALL TESTS PASSED]`; Verilator lint 0 warnings/errors. |
| **C5-C** | `tb/mesh/tb_system_4x4_v03.sv` | `test(mesh): implement 4x4 NI-mesh system verification suite` | `vvp` `tb_system_4x4_v03` `[ALL TESTS PASSED]`; C1–C4 unit tests + `python scripts/run_regression.py all` (8/8) pass. |
| **C5-D** | `docs/architecture/FLEXNOC_V0.3.0_C5_IMPLEMENTATION_REPORT.md` | `docs(mesh): add C5 system-level NI integration report` | Clean working tree (`git status --porcelain` empty); tags `v0.1.0`/`v0.2.0` unchanged. |
