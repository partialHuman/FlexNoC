#!/usr/bin/env python3
"""
Full Automated Regression Test Suite for FlexNoC
Executes all unit, router, mesh, and v0.3.0 NI+Mesh integration testbenches
with self-checking assertions and deterministic multi-seed orchestration.
"""

import argparse
import os
import subprocess
import sys
import time
from typing import Dict, List, Optional

DEFAULT_C5C_SEEDS = ["c5c42026", "11223344", "deadbeef"]
DEFAULT_COMPILE_TIMEOUT = 60
DEFAULT_SIM_TIMEOUT = 60

NI_RTL_SOURCES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
]

MESH_V03_RTL_SOURCES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/routing/route_compute.sv",
    "rtl/arbitration/round_robin_arbiter.sv",
    "rtl/arbitration/output_reservation_controller.sv",
    "rtl/router/ingress_port_controller.sv",
    "rtl/switch/crossbar_switch.sv",
    "rtl/router/flexnoc_router.sv",
    "rtl/network/mesh_top.sv",
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
    "rtl/network/mesh_ni_top.sv",
]

TEST_SUITES = [
    {
        "id": "input_fifo",
        "name": "Unit: input_fifo",
        "category": "unit",
        "group": "legacy",
        "sources": ["rtl/fifo/input_fifo.sv", "tb/unit/tb_input_fifo.sv"],
        "top": "tb_input_fifo",
    },
    {
        "id": "route_compute",
        "name": "Unit: route_compute",
        "category": "unit",
        "group": "legacy",
        "sources": ["rtl/common/flexnoc_pkg.sv", "rtl/routing/route_compute.sv", "tb/unit/tb_route_compute.sv"],
        "top": "tb_route_compute",
    },
    {
        "id": "round_robin_arbiter",
        "name": "Unit: round_robin_arbiter",
        "category": "unit",
        "group": "legacy",
        "sources": ["rtl/arbitration/round_robin_arbiter.sv", "tb/unit/tb_round_robin_arbiter.sv"],
        "top": "tb_round_robin_arbiter",
    },
    {
        "id": "crossbar_switch",
        "name": "Unit: crossbar_switch",
        "category": "unit",
        "group": "legacy",
        "sources": ["rtl/switch/crossbar_switch.sv", "tb/unit/tb_crossbar_switch.sv"],
        "top": "tb_crossbar_switch",
    },
    {
        "id": "flexnoc_router",
        "name": "Router: flexnoc_router (5-port)",
        "category": "router",
        "group": "legacy",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "tb/router/tb_flexnoc_router.sv",
        ],
        "top": "tb_flexnoc_router",
    },
    {
        "id": "mesh_2x2",
        "name": "Mesh: 2x2 Network (All-Pairs)",
        "category": "mesh",
        "group": "legacy",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/mesh/tb_mesh_2x2.sv",
        ],
        "top": "tb_mesh_2x2",
    },
    {
        "id": "mesh_4x4",
        "name": "Mesh: 4x4 Network (16 Nodes)",
        "category": "mesh",
        "group": "legacy",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/mesh/tb_mesh_4x4.sv",
        ],
        "top": "tb_mesh_4x4",
    },
    {
        "id": "scoreboard_fault_injection",
        "name": "Unit: scoreboard_fault_injection",
        "category": "unit",
        "group": "legacy",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/unit/tb_scoreboard_fault_injection.sv",
        ],
        "top": "tb_scoreboard_fault_injection",
    },
    {
        "id": "tx_pkt_buffer",
        "name": "Unit: tx_pkt_buffer (C1)",
        "category": "unit",
        "group": "m5",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/ni/tx_pkt_buffer.sv",
            "tb/unit/tb_tx_pkt_buffer.sv",
        ],
        "top": "tb_tx_pkt_buffer",
    },
    {
        "id": "tx_skid_buffer",
        "name": "Unit: tx_skid_buffer (C2)",
        "category": "unit",
        "group": "m5",
        "sources": [
            "rtl/ni/tx_skid_buffer.sv",
            "tb/unit/tb_tx_skid_buffer.sv",
        ],
        "top": "tb_tx_skid_buffer",
    },
    {
        "id": "flexnoc_ni_tx",
        "name": "Unit: flexnoc_ni_tx (C3)",
        "category": "unit",
        "group": "m5",
        "sources": NI_RTL_SOURCES + ["tb/unit/tb_flexnoc_ni_tx.sv"],
        "top": "tb_flexnoc_ni_tx",
    },
    {
        "id": "flexnoc_ni_rx",
        "name": "Unit: flexnoc_ni_rx (C4)",
        "category": "unit",
        "group": "m5",
        "sources": NI_RTL_SOURCES + ["tb/unit/tb_flexnoc_ni_rx.sv"],
        "top": "tb_flexnoc_ni_rx",
    },
    {
        "id": "system_2x2_v03",
        "name": "System: 2x2 NI+Mesh (C5-B)",
        "category": "mesh",
        "group": "m5",
        "sources": MESH_V03_RTL_SOURCES + ["tb/mesh/tb_system_2x2_v03.sv"],
        "top": "tb_system_2x2_v03",
    },
    {
        "id": "system_4x4_v03",
        "name": "System: 4x4 NI+Mesh (C5-C)",
        "category": "mesh",
        "group": "m5",
        "sources": MESH_V03_RTL_SOURCES + ["tb/mesh/tb_system_4x4_v03.sv"],
        "top": "tb_system_4x4_v03",
        "seeds": list(DEFAULT_C5C_SEEDS),
    },
]


def setup_env() -> None:
    """Configure OSS CAD Suite toolchain paths when present on Windows."""
    if os.name != "nt":
        return
    oss_root = os.path.expanduser("~/scoop/apps/oss-cad-suite-nightly/current")
    oss_bin = os.path.join(oss_root, "bin")
    oss_lib = os.path.join(oss_root, "lib")
    if os.path.isdir(oss_bin):
        path_parts = [oss_bin, oss_lib]
        existing_path = os.environ.get("PATH", "")
        if existing_path:
            path_parts.append(existing_path)
        os.environ["PATH"] = os.pathsep.join(path_parts)
        os.environ["VERILATOR_ROOT"] = os.path.join(oss_root, "share", "verilator")


def build_compile_cmd(test: Dict, vvp_file: str) -> List[str]:
    """Construct the Icarus Verilog compilation command for a suite."""
    return ["iverilog", "-g2012", "-Irtl/common", "-s", test["top"], "-o", vvp_file] + list(test["sources"])


def build_sim_cmd(vvp_file: str, seed: Optional[str] = None) -> List[str]:
    """Construct the vvp simulation command, optionally passing +SEED=<hex>."""
    cmd = ["vvp", vvp_file]
    if seed is not None:
        cmd.append(f"+SEED={seed}")
    return cmd


def _combine_logs(stdout: Optional[str], stderr: Optional[str]) -> str:
    """Combine stdout and stderr safely for diagnostics."""
    parts = [p for p in (stdout or "", stderr or "") if p]
    return "\n".join(parts)


def run_single_sim(
    vvp_file: str,
    seed: Optional[str] = None,
    sim_timeout: int = DEFAULT_SIM_TIMEOUT,
) -> Dict:
    """Execute one compiled vvp simulation and validate exit code and pass marker."""
    sim_cmd = build_sim_cmd(vvp_file, seed=seed)
    t0 = time.time()
    try:
        sim_res = subprocess.run(
            sim_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=sim_timeout,
        )
    except subprocess.TimeoutExpired as exc:
        dur = time.time() - t0
        out = exc.stdout if isinstance(exc.stdout, str) else ""
        err = exc.stderr if isinstance(exc.stderr, str) else ""
        msg = f"[TIMEOUT] Simulation exceeded {sim_timeout}s."
        log = _combine_logs(out, _combine_logs(err, msg))
        return {
            "seed": seed,
            "status": "TIMEOUT",
            "duration": dur,
            "returncode": None,
            "log": log,
        }
    except FileNotFoundError as exc:
        return {
            "seed": seed,
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "returncode": None,
            "log": f"[ERROR] Simulator executable 'vvp' not found: {exc}",
        }
    except OSError as exc:
        return {
            "seed": seed,
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "returncode": None,
            "log": f"[ERROR] Failed to execute 'vvp': {exc}",
        }

    dur = time.time() - t0
    out = sim_res.stdout or ""
    err = sim_res.stderr or ""
    passed = (sim_res.returncode == 0) and ("[ALL TESTS PASSED]" in out)
    status = "PASSED" if passed else "FAILED"
    return {
        "seed": seed,
        "status": status,
        "duration": dur,
        "returncode": sim_res.returncode,
        "log": out if passed else _combine_logs(out, err),
    }


def run_test(
    test: Dict,
    seeds_override: Optional[List[str]] = None,
    compile_timeout: int = DEFAULT_COMPILE_TIMEOUT,
    sim_timeout: int = DEFAULT_SIM_TIMEOUT,
) -> Dict:
    """Compile a testbench once and execute all required simulation cases."""
    vvp_file = f"results/{test['top']}.vvp"
    iverilog_cmd = build_compile_cmd(test, vvp_file)

    try:
        comp_res = subprocess.run(
            iverilog_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=compile_timeout,
        )
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout if isinstance(exc.stdout, str) else ""
        err = exc.stderr if isinstance(exc.stderr, str) else ""
        return {
            "status": "COMPILATION_TIMEOUT",
            "duration": 0.0,
            "executions": [],
            "log": _combine_logs(out, _combine_logs(err, f"[TIMEOUT] Compilation exceeded {compile_timeout}s.")),
        }
    except FileNotFoundError as exc:
        return {
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "executions": [],
            "log": f"[ERROR] Compiler executable 'iverilog' not found: {exc}",
        }
    except OSError as exc:
        return {
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "executions": [],
            "log": f"[ERROR] Failed to execute 'iverilog': {exc}",
        }

    if comp_res.returncode != 0:
        return {
            "status": "COMPILATION_FAILED",
            "duration": 0.0,
            "executions": [],
            "log": _combine_logs(comp_res.stdout, comp_res.stderr),
        }

    seeds = test.get("seeds")
    if seeds is not None:
        run_seeds = list(seeds_override) if seeds_override else list(seeds)
    else:
        run_seeds = [None]

    executions: List[Dict] = []
    for seed in run_seeds:
        executions.append(run_single_sim(vvp_file, seed=seed, sim_timeout=sim_timeout))

    total_dur = sum(ex["duration"] for ex in executions)
    all_passed = len(executions) > 0 and all(ex["status"] == "PASSED" for ex in executions)
    if all_passed:
        overall_status = "PASSED"
    elif any(ex["status"] == "TIMEOUT" for ex in executions) and all(
        ex["status"] in ("PASSED", "TIMEOUT") for ex in executions
    ):
        overall_status = "TIMEOUT"
    elif any(ex["status"] == "EXECUTION_ERROR" for ex in executions) and all(
        ex["status"] in ("PASSED", "EXECUTION_ERROR") for ex in executions
    ):
        overall_status = "EXECUTION_ERROR"
    else:
        overall_status = "FAILED"

    failed_logs = [
        f"[SEED={ex['seed']} status={ex['status']} rc={ex['returncode']}]\n{ex['log']}"
        if ex["seed"] is not None
        else ex["log"]
        for ex in executions
        if ex["status"] != "PASSED"
    ]
    combined_log = "\n".join(failed_logs) if failed_logs else executions[-1]["log"]

    return {
        "status": overall_status,
        "duration": total_dur,
        "executions": executions,
        "log": combined_log,
    }


def select_suites(target: Optional[str]) -> List[Dict]:
    """Resolve CLI target into an ordered list of logical test suites."""
    if target is None or target == "all":
        return list(TEST_SUITES)

    by_category_or_group = [
        t for t in TEST_SUITES if t["category"] == target or t.get("group") == target
    ]
    if by_category_or_group:
        return by_category_or_group

    by_id_or_top = [t for t in TEST_SUITES if t["id"] == target or t["top"] == target]
    if by_id_or_top:
        return by_id_or_top

    return []


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    """Parse CLI arguments while preserving legacy positional target compatibility."""
    valid_ids = ", ".join(t["id"] for t in TEST_SUITES)
    parser = argparse.ArgumentParser(
        description="FlexNoC Automated Regression Test Suite",
        epilog=f"Categories/groups: all, unit, router, mesh, legacy, m5. Suite IDs: {valid_ids}",
    )
    parser.add_argument(
        "target",
        nargs="?",
        default="all",
        help="Suite selection: 'all', category (unit|router|mesh), group (legacy|m5), or suite ID.",
    )
    parser.add_argument(
        "--seed",
        action="append",
        dest="seeds",
        help="Override C5-C (+SEED=<hex>) seed(s); repeatable. Defaults to c5c42026, 11223344, deadbeef.",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=DEFAULT_SIM_TIMEOUT,
        help=f"Simulation timeout in seconds per execution (default: {DEFAULT_SIM_TIMEOUT}).",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    setup_env()
    os.makedirs("results", exist_ok=True)

    try:
        args = parse_args(argv)
    except SystemExit as exc:
        return int(exc.code) if isinstance(exc.code, int) else 1

    if args.timeout <= 0:
        print(f"[ERROR] Invalid --timeout value: {args.timeout}. Must be > 0.")
        return 1

    selected = select_suites(args.target)
    if not selected:
        valid_ids = ", ".join(t["id"] for t in TEST_SUITES)
        print(
            f"[ERROR] Unknown test selection '{args.target}'. "
            f"Valid categories/groups: all, unit, router, mesh, legacy, m5. "
            f"Valid suite IDs: {valid_ids}"
        )
        return 1

    print("=" * 70)
    print(" FlexNoC Automated Regression Test Suite")
    print("=" * 70)

    results = []
    total_passed = 0
    total_executed = 0
    total_exec_passed = 0
    total_exec_count = 0

    for test in selected:
        total_executed += 1
        print(f" Running {test['name']:<36} ... ", end="", flush=True)
        res = run_test(test, seeds_override=args.seeds, sim_timeout=args.timeout)
        results.append((test["name"], res))

        executions = res.get("executions", [])
        if executions:
            total_exec_count += len(executions)
            total_exec_passed += sum(1 for ex in executions if ex["status"] == "PASSED")
        else:
            # Compile/launch failure before simulation execution
            expected_execs = len(args.seeds) if (test.get("seeds") and args.seeds) else len(test.get("seeds") or [None])
            total_exec_count += expected_execs

        if res["status"] == "PASSED":
            total_passed += 1
            if len(executions) > 1:
                print(f"[PASS] ({len(executions)}/{len(executions)} seeds, {res['duration']:.2f}s)")
            else:
                print(f"[PASS] ({res['duration']:.2f}s)")
        else:
            print(f"[FAIL]")
            print("-" * 50)
            print((res.get("log") or "Unknown error")[:1500])
            print("-" * 50)

    print("\n" + "=" * 70)
    print(f" REGRESSION SUMMARY: {total_passed}/{total_executed} Test Suites Passed")
    print(f" SIMULATION EXECUTIONS: {total_exec_passed}/{total_exec_count} Simulation Executions Passed")
    print("=" * 70)

    for name, res in results:
        status_str = f"[{res['status']}]"
        dur_str = f"{res.get('duration', 0.0):.2f}s" if "duration" in res else "N/A"
        print(f"  {name:<42} : {status_str:<18} ({dur_str})")
        for ex in res.get("executions", []):
            if ex.get("seed") is not None:
                ex_status = f"[{ex['status']}]"
                print(f"    - seed={ex['seed']:<10} : {ex_status:<18} ({ex['duration']:.2f}s)")

    print("=" * 70)
    return 0 if (total_executed > 0 and total_passed == total_executed and total_exec_passed == total_exec_count) else 1


if __name__ == "__main__":
    sys.exit(main())
