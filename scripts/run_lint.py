#!/usr/bin/env python3
"""
RTL Lint Runner for FlexNoC using Verilator.
Validates legacy M1-M4 mesh_top, standalone M5 flexnoc_ni, and full-hierarchy
M5 mesh_ni_top (2x2, 4x4, 3x2) with -Wall and zero blanket suppressions.
"""

import argparse
import os
import shutil
import subprocess
import sys
import time
from typing import Dict, List, Optional

DEFAULT_LINT_TIMEOUT = 60

LEGACY_MESH_RTL_FILES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/routing/route_compute.sv",
    "rtl/arbitration/round_robin_arbiter.sv",
    "rtl/arbitration/output_reservation_controller.sv",
    "rtl/router/ingress_port_controller.sv",
    "rtl/switch/crossbar_switch.sv",
    "rtl/router/flexnoc_router.sv",
    "rtl/network/mesh_top.sv",
]

NI_STANDALONE_RTL_FILES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
]

FULL_M5_RTL_FILES = LEGACY_MESH_RTL_FILES + [
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
    "rtl/network/mesh_ni_top.sv",
]

LINT_TARGETS = [
    {
        "id": "mesh_top",
        "name": "Legacy M1-M4: mesh_top (2x2)",
        "top": "mesh_top",
        "params": [],
        "files": LEGACY_MESH_RTL_FILES,
    },
    {
        "id": "flexnoc_ni",
        "name": "M5 Standalone: flexnoc_ni",
        "top": "flexnoc_ni",
        "params": [],
        "files": NI_STANDALONE_RTL_FILES,
    },
    {
        "id": "mesh_ni_top_2x2",
        "name": "M5 System: mesh_ni_top (2x2)",
        "top": "mesh_ni_top",
        "params": ["-GMESH_WIDTH=2", "-GMESH_HEIGHT=2"],
        "files": FULL_M5_RTL_FILES,
    },
    {
        "id": "mesh_ni_top_4x4",
        "name": "M5 System: mesh_ni_top (4x4)",
        "top": "mesh_ni_top",
        "params": ["-GMESH_WIDTH=4", "-GMESH_HEIGHT=4"],
        "files": FULL_M5_RTL_FILES,
    },
    {
        "id": "mesh_ni_top_3x2",
        "name": "M5 System: mesh_ni_top (3x2)",
        "top": "mesh_ni_top",
        "params": ["-GMESH_WIDTH=3", "-GMESH_HEIGHT=2"],
        "files": FULL_M5_RTL_FILES,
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


def find_verilator() -> Optional[str]:
    """Locate the Verilator executable."""
    return shutil.which("verilator_bin") or shutil.which("verilator")


def build_lint_cmd(verilator_exe: str, target: Dict) -> List[str]:
    """Build the Verilator lint command for a lint configuration target."""
    return (
        [
            verilator_exe,
            "--lint-only",
            "-Wall",
            "-Wno-DECLFILENAME",
            "-Irtl/common",
            "--top-module",
            target["top"],
        ]
        + list(target["params"])
        + list(target["files"])
    )


def run_lint_target(
    verilator_exe: str,
    target: Dict,
    timeout: int = DEFAULT_LINT_TIMEOUT,
) -> Dict:
    """Execute Verilator lint for one target configuration."""
    cmd = build_lint_cmd(verilator_exe, target)
    print(f"\n--- {target['name']} ---")
    print(f"Executing: {' '.join(cmd)}")
    t0 = time.time()
    try:
        res = subprocess.run(cmd, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        dur = time.time() - t0
        print(f"[LINT TIMEOUT] {target['id']} exceeded {timeout}s.")
        return {"id": target["id"], "status": "TIMEOUT", "returncode": 1, "duration": dur}
    except FileNotFoundError as exc:
        print(f"[LINT ERROR] Verilator executable not found: {exc}")
        return {"id": target["id"], "status": "EXECUTION_ERROR", "returncode": 1, "duration": 0.0}
    except OSError as exc:
        print(f"[LINT ERROR] Failed to execute Verilator: {exc}")
        return {"id": target["id"], "status": "EXECUTION_ERROR", "returncode": 1, "duration": 0.0}

    dur = time.time() - t0
    if res.returncode == 0:
        print(f"[PASS] {target['id']} ({dur:.2f}s)")
        return {"id": target["id"], "status": "PASSED", "returncode": 0, "duration": dur}
    print(f"[FAIL] {target['id']} (exit code {res.returncode}, {dur:.2f}s)")
    return {"id": target["id"], "status": "FAILED", "returncode": res.returncode, "duration": dur}


def select_targets(target_name: str) -> List[Dict]:
    """Resolve lint CLI target into configured Verilator lint runs."""
    if target_name == "all":
        return list(LINT_TARGETS)
    return [t for t in LINT_TARGETS if t["id"] == target_name]


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    valid_ids = ", ".join(t["id"] for t in LINT_TARGETS)
    parser = argparse.ArgumentParser(
        description="FlexNoC Verilator RTL Lint Runner",
        epilog=f"Targets: all, {valid_ids}",
    )
    parser.add_argument(
        "target",
        nargs="?",
        default="all",
        help="Lint target to run (default: all).",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=DEFAULT_LINT_TIMEOUT,
        help=f"Verilator timeout in seconds per target (default: {DEFAULT_LINT_TIMEOUT}).",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    print("=" * 60)
    print(" Running Verilator Lint on FlexNoC RTL")
    print("=" * 60)

    setup_env()

    try:
        args = parse_args(argv)
    except SystemExit as exc:
        return int(exc.code) if isinstance(exc.code, int) else 1

    if args.timeout <= 0:
        print(f"[ERROR] Invalid --timeout value: {args.timeout}. Must be > 0.")
        return 1

    targets = select_targets(args.target)
    if not targets:
        valid_ids = ", ".join(t["id"] for t in LINT_TARGETS)
        print(f"[ERROR] Unknown lint target '{args.target}'. Valid targets: all, {valid_ids}")
        return 1

    verilator_exe = find_verilator()
    if not verilator_exe:
        print("[ERROR] Verilator not found in PATH!")
        return 1

    results = [run_lint_target(verilator_exe, t, timeout=args.timeout) for t in targets]
    passed = sum(1 for r in results if r["status"] == "PASSED")
    total = len(results)

    print("\n" + "=" * 60)
    print(f" LINT SUMMARY: {passed}/{total} Configurations Passed")
    print("=" * 60)
    for r in results:
        print(f"  {r['id']:<20} : [{r['status']}] ({r['duration']:.2f}s)")
    print("=" * 60)

    if passed == total:
        print("\n[LINT SUCCESS] Zero warnings, zero errors across all RTL configurations.")
        return 0

    print("\n[LINT FAILED] Verilator reported issues in one or more configurations.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
