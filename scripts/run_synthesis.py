#!/usr/bin/env python3
"""
Automated Synthesis Evaluation and Width-Aware Resource Accounting for FlexNoC using Yosys.
Uses deferred SystemVerilog elaboration (-defer -Irtl/common), hierarchy -check,
structured stat -json output, write_json hierarchical register-bit accounting,
complete stdout/stderr retention, and isolated per-run workspaces.
"""

import argparse
from datetime import datetime, timezone
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from typing import Dict, List, Optional, Set, Tuple

DEFAULT_SYNTH_TIMEOUT = 120
DEFAULT_SYNTH_OUT_DIR = "results/synthesis"
FRESHNESS_TOLERANCE_SEC = 2.0
MEASUREMENT_STAGE = "proc; opt; check -assert (generic RTLIL, pre-techmap)"

SEQ_CELL_TYPES = {
    "$dff",
    "$dffe",
    "$adff",
    "$adffe",
    "$sdff",
    "$sdffe",
    "$dffsr",
    "$dffsre",
    "$aldff",
    "$aldffe",
}

LEGACY_ROUTER_SOURCES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/routing/route_compute.sv",
    "rtl/arbitration/round_robin_arbiter.sv",
    "rtl/arbitration/output_reservation_controller.sv",
    "rtl/router/ingress_port_controller.sv",
    "rtl/switch/crossbar_switch.sv",
    "rtl/router/flexnoc_router.sv",
]

LEGACY_MESH_SOURCES = LEGACY_ROUTER_SOURCES + [
    "rtl/network/mesh_top.sv",
]

M5_NI_SOURCES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
]

M5_MESH_SOURCES = LEGACY_MESH_SOURCES + [
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
    "rtl/network/mesh_ni_top.sv",
]

SYNTH_TARGETS = [
    {
        "name": "input_fifo",
        "group": "legacy",
        "top": "input_fifo",
        "sources": ["rtl/fifo/input_fifo.sv"],
        "params": "",
        "mandatory": True,
    },
    {
        "name": "round_robin_arbiter",
        "group": "legacy",
        "top": "round_robin_arbiter",
        "sources": ["rtl/arbitration/round_robin_arbiter.sv"],
        "params": "",
        "mandatory": True,
    },
    {
        "name": "flexnoc_router",
        "group": "legacy",
        "top": "flexnoc_router",
        "sources": LEGACY_ROUTER_SOURCES,
        "params": "",
        "mandatory": True,
    },
    {
        "name": "mesh_2x2",
        "group": "legacy",
        "top": "mesh_top",
        "sources": LEGACY_MESH_SOURCES,
        "params": "-chparam MESH_WIDTH 2 -chparam MESH_HEIGHT 2",
        "mandatory": True,
    },
    {
        "name": "mesh_4x4",
        "group": "legacy",
        "top": "mesh_top",
        "sources": LEGACY_MESH_SOURCES,
        "params": "-chparam MESH_WIDTH 4 -chparam MESH_HEIGHT 4",
        "mandatory": True,
    },
    {
        "name": "tx_pkt_buffer",
        "group": "m5",
        "top": "tx_pkt_buffer",
        "sources": ["rtl/common/flexnoc_pkg.sv", "rtl/ni/tx_pkt_buffer.sv"],
        "params": "",
        "mandatory": True,
    },
    {
        "name": "tx_skid_buffer",
        "group": "m5",
        "top": "tx_skid_buffer",
        "sources": ["rtl/ni/tx_skid_buffer.sv"],
        "params": "",
        "mandatory": True,
    },
    {
        "name": "flexnoc_ni",
        "group": "m5",
        "top": "flexnoc_ni",
        "sources": M5_NI_SOURCES,
        "params": "",
        "mandatory": True,
    },
    {
        "name": "mesh_ni_top_2x2",
        "group": "m5",
        "top": "mesh_ni_top",
        "sources": M5_MESH_SOURCES,
        "params": "-chparam MESH_WIDTH 2 -chparam MESH_HEIGHT 2",
        "mandatory": True,
    },
    {
        "name": "mesh_ni_top_4x4",
        "group": "m5",
        "top": "mesh_ni_top",
        "sources": M5_MESH_SOURCES,
        "params": "-chparam MESH_WIDTH 4 -chparam MESH_HEIGHT 4",
        "mandatory": True,
    },
    {
        "name": "mesh_ni_top_3x2",
        "group": "m5",
        "top": "mesh_ni_top",
        "sources": M5_MESH_SOURCES,
        "params": "-chparam MESH_WIDTH 3 -chparam MESH_HEIGHT 2",
        "mandatory": False,
    },
]


class SynthesisParseError(ValueError):
    """Raised when structured Yosys stat or netlist JSON is missing or malformed."""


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


def find_yosys() -> Optional[str]:
    """Locate the Yosys executable."""
    return shutil.which("yosys")


def _decode_stream(data) -> str:
    if data is None:
        return ""
    if isinstance(data, bytes):
        return data.decode("utf-8", errors="replace")
    return str(data)


def _write_text_file(path: str, content: str) -> None:
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)


def _has_existing_synthesis_artifacts(directory: str) -> bool:
    if not os.path.isdir(directory):
        return False
    for name in os.listdir(directory):
        if name == "synthesis_summary.json" or (
            name.startswith("synth_") and name.endswith((".json", ".ys", ".log"))
        ):
            return True
    return False


def create_run_workspace(out_dir: Optional[str] = None) -> str:
    """
    Resolve an isolated synthesis workspace directory.
    - When out_dir is omitted, allocates a unique directory under OS temp storage
      so preexisting results/synthesis/ and results/synthesis_summary.json are never modified.
    - When out_dir is explicitly provided and empty/fresh, uses it directly.
    - When out_dir already holds synthesis artifacts, creates a unique child run_<ts>_<uid>
      directory so preexisting fixtures and concurrent runs never collide or overwrite.
    """
    ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    uid = uuid.uuid4().hex[:12]

    if out_dir is None:
        base_root = os.path.join(tempfile.gettempdir(), "flexnoc_synthesis")
        os.makedirs(base_root, exist_ok=True)
        run_dir = os.path.join(base_root, f"run_{ts}_{uid}")
        os.makedirs(run_dir, exist_ok=False)
        return run_dir

    target_dir = os.path.abspath(out_dir)
    if _has_existing_synthesis_artifacts(target_dir):
        run_dir = os.path.join(target_dir, f"run_{ts}_{uid}")
        os.makedirs(run_dir, exist_ok=False)
        return run_dir

    os.makedirs(target_dir, exist_ok=True)
    return target_dir


def decode_yosys_param_int(raw_val) -> int:
    """Decode Yosys JSON integer or binary-string parameter encoding (never decimal on bitstrings)."""
    if isinstance(raw_val, bool):
        raise SynthesisParseError(f"Invalid boolean parameter value: {raw_val!r}")
    if isinstance(raw_val, int):
        if raw_val <= 0:
            raise SynthesisParseError(f"Non-positive integer width: {raw_val}")
        return raw_val
    if isinstance(raw_val, str):
        s = raw_val.strip()
        if "'" in s:
            _, bits = s.split("'", 1)
            s = bits
        if not s or any(ch not in ("0", "1") for ch in s):
            raise SynthesisParseError(f"Invalid binary width string: {raw_val!r}")
        width = int(s, 2)
        if width <= 0:
            raise SynthesisParseError(f"Decoded non-positive width from {raw_val!r}")
        return width
    raise SynthesisParseError(f"Missing or unsupported width encoding: {raw_val!r}")


def _is_latch_type(cell_type: str) -> bool:
    low = cell_type.lower()
    return low.startswith("$") and ("dlatch" in low or low in ("$sr", "$latch"))


def _is_unsupported_seq_type(cell_type: str) -> bool:
    low = cell_type.lower()
    return low.startswith("$") and ("dff" in low) and (cell_type not in SEQ_CELL_TYPES)


def count_hierarchy_registers(
    netlist_data: Dict,
    top_module: str,
) -> Dict:
    """
    Recursively traverse the elaborated Yosys JSON netlist from top_module
    to compute exact sequential instance counts and register bits with
    actual hierarchy multiplicity.
    """
    modules = netlist_data.get("modules")
    if not isinstance(modules, dict) or top_module not in modules:
        raise SynthesisParseError(f"Top module '{top_module}' missing from netlist JSON.")

    def _walk(mod_name: str, stack: Set[str]) -> Tuple[int, int, int, Dict[str, int], Dict[str, int]]:
        if mod_name in stack:
            raise SynthesisParseError(f"Cyclic module hierarchy detected at '{mod_name}'.")
        mod = modules.get(mod_name)
        if not isinstance(mod, dict):
            raise SynthesisParseError(f"Malformed module definition for '{mod_name}'.")
        cells = mod.get("cells")
        if not isinstance(cells, dict):
            raise SynthesisParseError(f"Missing 'cells' dict in module '{mod_name}'.")

        next_stack = stack | {mod_name}
        seq_inst = 0
        reg_bits = 0
        latches = 0
        by_type_inst: Dict[str, int] = {}
        by_type_bits: Dict[str, int] = {}

        for cell_name, cell in cells.items():
            if not isinstance(cell, dict) or "type" not in cell:
                raise SynthesisParseError(f"Malformed cell '{cell_name}' in '{mod_name}'.")
            ctype = cell["type"]
            if not isinstance(ctype, str) or not ctype:
                raise SynthesisParseError(f"Invalid cell type for '{cell_name}' in '{mod_name}'.")

            if ctype in modules:
                c_inst, c_bits, c_latches, c_by_i, c_by_b = _walk(ctype, next_stack)
                seq_inst += c_inst
                reg_bits += c_bits
                latches += c_latches
                for k, v in c_by_i.items():
                    by_type_inst[k] = by_type_inst.get(k, 0) + v
                for k, v in c_by_b.items():
                    by_type_bits[k] = by_type_bits.get(k, 0) + v
            elif ctype in SEQ_CELL_TYPES:
                params = cell.get("parameters", {})
                if not isinstance(params, dict) or "WIDTH" not in params:
                    raise SynthesisParseError(
                        f"Sequential cell '{cell_name}' ({ctype}) in '{mod_name}' missing WIDTH parameter."
                    )
                width = decode_yosys_param_int(params["WIDTH"])
                seq_inst += 1
                reg_bits += width
                by_type_inst[ctype] = by_type_inst.get(ctype, 0) + 1
                by_type_bits[ctype] = by_type_bits.get(ctype, 0) + width
            elif _is_latch_type(ctype):
                latches += 1
            elif _is_unsupported_seq_type(ctype):
                raise SynthesisParseError(
                    f"Unsupported sequential cell type '{ctype}' on '{cell_name}' in '{mod_name}'."
                )
            elif not ctype.startswith("$"):
                raise SynthesisParseError(
                    f"Unresolved non-primitive module '{ctype}' instantiated as '{cell_name}' in '{mod_name}'."
                )

        return seq_inst, reg_bits, latches, by_type_inst, by_type_bits

    seq_inst, reg_bits, latches, by_type_inst, by_type_bits = _walk(top_module, set())

    child_breakdown = {}
    for mod_name in modules:
        c_inst, c_bits, _, _, _ = _walk(mod_name, set())
        child_breakdown[mod_name] = {
            "seq_instances": c_inst,
            "register_bits": c_bits,
        }

    return {
        "sequential_instances": seq_inst,
        "register_bits": reg_bits,
        "latches": latches,
        "seq_by_type_instances": by_type_inst,
        "seq_by_type_bits": by_type_bits,
        "module_register_breakdown": child_breakdown,
    }


def parse_yosys_outputs(
    stat_path: str,
    netlist_path: str,
    top_module: str,
    min_mtime: Optional[float] = None,
) -> Dict:
    """Parse and cross-validate structured Yosys stat -json and write_json outputs."""
    if not os.path.isfile(stat_path):
        raise SynthesisParseError(f"Missing statistics JSON artifact: {stat_path}")
    if not os.path.isfile(netlist_path):
        raise SynthesisParseError(f"Missing netlist JSON artifact: {netlist_path}")

    if min_mtime is not None:
        for label, path in (("statistics JSON", stat_path), ("netlist JSON", netlist_path)):
            mtime = os.path.getmtime(path)
            if mtime < min_mtime:
                raise SynthesisParseError(
                    f"Stale {label} artifact '{path}' (mtime={mtime:.3f} < min={min_mtime:.3f})."
                )

    try:
        with open(stat_path, "r", encoding="utf-8") as f:
            stat_data = json.load(f)
    except (OSError, json.JSONDecodeError) as exc:
        raise SynthesisParseError(f"Malformed statistics JSON '{stat_path}': {exc}") from exc

    try:
        with open(netlist_path, "r", encoding="utf-8") as f:
            netlist_data = json.load(f)
    except (OSError, json.JSONDecodeError) as exc:
        raise SynthesisParseError(f"Malformed netlist JSON '{netlist_path}': {exc}") from exc

    design = stat_data.get("design")
    if not isinstance(design, dict):
        raise SynthesisParseError("Statistics JSON missing 'design' section.")

    required_keys = ("num_cells", "num_memories", "num_memory_bits", "num_wires", "num_wire_bits", "num_cells_by_type")
    for k in required_keys:
        if k not in design:
            raise SynthesisParseError(f"Statistics JSON 'design' missing required field '{k}'.")

    cells_by_type = design["num_cells_by_type"]
    if not isinstance(cells_by_type, dict):
        raise SynthesisParseError("Statistics JSON 'num_cells_by_type' must be a dict.")

    hier = count_hierarchy_registers(netlist_data, top_module)

    stat_seq_total = sum(int(v) for k, v in cells_by_type.items() if k in SEQ_CELL_TYPES)
    if stat_seq_total != hier["sequential_instances"]:
        raise SynthesisParseError(
            f"Hierarchy sequential instance mismatch for '{top_module}': "
            f"stat={stat_seq_total} vs netlist={hier['sequential_instances']}"
        )

    if hier["latches"] > 0:
        raise SynthesisParseError(
            f"Unexpected latch inference detected in '{top_module}': latches={hier['latches']}"
        )

    return {
        "total_cells": int(design["num_cells"]),
        "num_submodules": int(design.get("num_submodules", 0)),
        "num_wires": int(design["num_wires"]),
        "num_wire_bits": int(design["num_wire_bits"]),
        "num_memories": int(design["num_memories"]),
        "num_memory_bits": int(design["num_memory_bits"]),
        "muxes": int(cells_by_type.get("$mux", 0)) + int(cells_by_type.get("$pmux", 0)),
        "cells_by_type": cells_by_type,
        "sequential_instances": hier["sequential_instances"],
        "register_bits": hier["register_bits"],
        "latches": hier["latches"],
        "seq_by_type_instances": hier["seq_by_type_instances"],
        "seq_by_type_bits": hier["seq_by_type_bits"],
        "module_register_breakdown": hier["module_register_breakdown"],
    }


def build_yosys_script(
    target: Dict,
    stat_json_path: str,
    netlist_json_path: str,
) -> str:
    """Build the Yosys synthesis script using deferred elaboration and structured JSON exports."""
    stat_p = stat_json_path.replace("\\", "/")
    net_p = netlist_json_path.replace("\\", "/")
    lines = [f"read_verilog -sv -defer -Irtl/common {src}" for src in target["sources"]]
    hier_cmd = f"hierarchy -check -top {target['top']}"
    if target.get("params"):
        hier_cmd = f"{hier_cmd} {target['params']}"
    lines.extend(
        [
            hier_cmd,
            "proc",
            "opt",
            "check -assert",
            f"tee -q -o {stat_p} stat -json",
            f"write_json {net_p}",
        ]
    )
    return "\n".join(lines) + "\n"


def _remove_if_exists(path: str) -> None:
    if os.path.exists(path):
        os.remove(path)


def synth_target(
    target: Dict,
    results_dir: Optional[str] = None,
    timeout: int = DEFAULT_SYNTH_TIMEOUT,
) -> Dict:
    """Run Yosys synthesis and structured resource accounting for one target."""
    if results_dir is None:
        results_dir = create_run_workspace()
    os.makedirs(results_dir, exist_ok=True)
    name = target["name"]
    ys_script = os.path.join(results_dir, f"synth_{name}.ys")
    stat_json = os.path.join(results_dir, f"synth_{name}_stat.json")
    netlist_json = os.path.join(results_dir, f"synth_{name}_netlist.json")
    stdout_log = os.path.join(results_dir, f"synth_{name}.stdout.log")
    stderr_log = os.path.join(results_dir, f"synth_{name}.stderr.log")

    # Prevent stale artifacts from a prior run from causing false passes
    _remove_if_exists(ys_script)
    _remove_if_exists(stat_json)
    _remove_if_exists(netlist_json)

    script_text = build_yosys_script(target, stat_json, netlist_json)
    _write_text_file(ys_script, script_text)

    yosys_exe = find_yosys()
    if not yosys_exe:
        msg = "Yosys executable not found in PATH."
        _write_text_file(stdout_log, "")
        _write_text_file(stderr_log, msg + "\n")
        return {"name": name, "top": target["top"], "error": msg}

    t0 = time.time()
    try:
        res = subprocess.run(
            [yosys_exe, "-s", ys_script],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as exc:
        dur = time.time() - t0
        out = _decode_stream(exc.stdout)
        err = _decode_stream(exc.stderr)
        msg = f"Yosys synthesis timed out after {timeout}s."
        _write_text_file(stdout_log, out)
        _write_text_file(stderr_log, (err + "\n" + msg).strip() + "\n")
        return {
            "name": name,
            "top": target["top"],
            "error": msg,
            "duration": dur,
            "stdout_log": stdout_log.replace("\\", "/"),
            "stderr_log": stderr_log.replace("\\", "/"),
        }
    except OSError as exc:
        dur = time.time() - t0
        msg = f"Failed to execute Yosys: {exc}"
        _write_text_file(stdout_log, "")
        _write_text_file(stderr_log, msg + "\n")
        return {
            "name": name,
            "top": target["top"],
            "error": msg,
            "duration": dur,
            "stdout_log": stdout_log.replace("\\", "/"),
            "stderr_log": stderr_log.replace("\\", "/"),
        }

    dur = time.time() - t0
    out = _decode_stream(res.stdout)
    err = _decode_stream(res.stderr)
    _write_text_file(stdout_log, out)
    _write_text_file(stderr_log, err)

    if res.returncode != 0:
        err_msg = (err or out or f"Yosys exited with code {res.returncode}").strip()
        return {
            "name": name,
            "top": target["top"],
            "error": err_msg,
            "returncode": res.returncode,
            "duration": dur,
            "stdout_log": stdout_log.replace("\\", "/"),
            "stderr_log": stderr_log.replace("\\", "/"),
        }

    try:
        parsed = parse_yosys_outputs(
            stat_json,
            netlist_json,
            target["top"],
            min_mtime=t0 - FRESHNESS_TOLERANCE_SEC,
        )
    except SynthesisParseError as exc:
        return {
            "name": name,
            "top": target["top"],
            "error": str(exc),
            "duration": dur,
            "stdout_log": stdout_log.replace("\\", "/"),
            "stderr_log": stderr_log.replace("\\", "/"),
        }

    return {
        "name": name,
        "group": target.get("group", "unknown"),
        "top": target["top"],
        "params": target.get("params", ""),
        "mandatory": target.get("mandatory", True),
        "stage": MEASUREMENT_STAGE,
        "structural_check": "PASSED",
        "duration": round(dur, 3),
        "artifacts": {
            "script": ys_script.replace("\\", "/"),
            "stat_json": stat_json.replace("\\", "/"),
            "netlist_json": netlist_json.replace("\\", "/"),
            "stdout_log": stdout_log.replace("\\", "/"),
            "stderr_log": stderr_log.replace("\\", "/"),
        },
        **parsed,
    }


def select_targets(target_name: str) -> List[Dict]:
    """Resolve CLI target name/group into synthesis targets."""
    if target_name == "all":
        return list(SYNTH_TARGETS)
    by_group = [t for t in SYNTH_TARGETS if t.get("group") == target_name]
    if by_group:
        return by_group
    return [t for t in SYNTH_TARGETS if t["name"] == target_name]


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    valid_names = ", ".join(t["name"] for t in SYNTH_TARGETS)
    parser = argparse.ArgumentParser(
        description="FlexNoC Automated Yosys Synthesis & Resource Accounting Runner",
        epilog=f"Targets: all, legacy, m5, {valid_names}",
    )
    parser.add_argument(
        "target",
        nargs="?",
        default="all",
        help="Synthesis target or group to run (default: all).",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=DEFAULT_SYNTH_TIMEOUT,
        help=f"Yosys timeout in seconds per target (default: {DEFAULT_SYNTH_TIMEOUT}).",
    )
    parser.add_argument(
        "--out-dir",
        default=None,
        help="Output directory for synthesis artifacts (default: isolated directory under OS temp dir).",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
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
        valid_names = ", ".join(t["name"] for t in SYNTH_TARGETS)
        print(f"[ERROR] Unknown synthesis target '{args.target}'. Valid targets: all, legacy, m5, {valid_names}")
        return 1

    out_dir = create_run_workspace(args.out_dir)

    yosys_version = None
    yosys_exe = find_yosys()
    if yosys_exe:
        try:
            ver_res = subprocess.run([yosys_exe, "-V"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=10)
            if ver_res.returncode == 0 and ver_res.stdout.strip():
                yosys_version = ver_res.stdout.strip().splitlines()[0]
        except (OSError, subprocess.TimeoutExpired):
            yosys_version = None

    print("=" * 94)
    print(f" Running Yosys Synthesis Sweeps ({MEASUREMENT_STAGE})")
    print(f" Run workspace: {out_dir}")
    print("=" * 94)
    print(
        f" {'Target':<20} | {'Top':<13} | {'Cells':>7} | {'SeqInst':>7} | "
        f"{'RegBits':>7} | {'MemBits':>7} | {'Latches':>7} | {'Time':>6}"
    )
    print("-" * 94)

    summary = []
    failures = []
    for tgt in targets:
        m = synth_target(tgt, results_dir=out_dir, timeout=args.timeout)
        if "error" in m:
            failures.append(m)
            print(f" {tgt['name']:<20} | {tgt['top']:<13} | ERROR: {m['error'][:45]}")
        else:
            summary.append(m)
            print(
                f" {m['name']:<20} | {m['top']:<13} | {m['total_cells']:>7} | "
                f"{m['sequential_instances']:>7} | {m['register_bits']:>7} | "
                f"{m['num_memory_bits']:>7} | {m['latches']:>7} | {m['duration']:>5.2f}s"
            )

    out_json = os.path.join(out_dir, "synthesis_summary.json").replace("\\", "/")
    with open(out_json, "w", encoding="utf-8", newline="\n") as f:
        json.dump(
            {
                "stage": MEASUREMENT_STAGE,
                "yosys_version": yosys_version,
                "targets_requested": len(targets),
                "targets_passed": len(summary),
                "targets_failed": len(failures),
                "work_dir": out_dir.replace("\\", "/"),
                "results": summary,
                "failures": failures,
            },
            f,
            indent=2,
        )

    print("-" * 94)
    print(f" SYNTHESIS SUMMARY: {len(summary)}/{len(targets)} Targets Passed")
    print(f"[INFO] Saved synthesis metrics to {out_json}")
    print("=" * 94)
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
