#!/usr/bin/env python3
"""
Performance Benchmark Sweep and Workload Experiments for FlexNoC
Executes automated sweeps across offered loads and traffic patterns,
measuring throughput, average latency, p95/p99 tail latency, and saturation.
Uses unique isolated run workspaces (including a private simulator CWD with its
own results/ subdirectory for tb_mesh_performance.sv's hardcoded relative output).
Exports results to CSV and JSON formats.
"""

import argparse
import csv
from datetime import datetime, timezone
import json
import math
import os
import subprocess
import sys
import tempfile
import time
import uuid

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
DEFAULT_SIM_TIMEOUT = 120
DEFAULT_COMPILE_TIMEOUT = 60


class BenchmarkError(Exception):
    """Base exception for all benchmark runner and validation failures."""
    pass


class BenchmarkExecutionError(BenchmarkError):
    """Raised when simulation compilation or execution fails."""
    pass


class BenchmarkOutputError(BenchmarkError):
    """Raised when simulation output is missing, stale, or malformed."""
    pass


class BenchmarkValidationError(BenchmarkError):
    """Raised when simulation metrics fail schema or consistency validation."""
    pass


def _decode_stream(data) -> str:
    if data is None:
        return ""
    if isinstance(data, bytes):
        return data.decode("utf-8", errors="replace")
    return str(data)


def setup_env():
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


def create_run_workspace(out_dir=None):
    """Create a unique isolated workspace containing a private simulator CWD and results/ directory."""
    base_root = os.path.abspath(out_dir) if out_dir else os.path.join(tempfile.gettempdir(), "flexnoc_experiments")
    os.makedirs(base_root, exist_ok=True)
    ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    uid = uuid.uuid4().hex[:12]
    run_dir = os.path.join(base_root, f"run_{ts}_{uid}")
    sim_cwd = os.path.join(run_dir, "sim_cwd")
    os.makedirs(os.path.join(sim_cwd, "results"), exist_ok=False)
    return run_dir, sim_cwd


def compile_benchmark(vvp_file=None, timeout=DEFAULT_COMPILE_TIMEOUT):
    """Compile tb_mesh_performance.sv into an isolated executable using absolute paths."""
    if vvp_file is None:
        run_dir, _ = create_run_workspace()
        vvp_file = os.path.join(run_dir, "sim_perf.vvp")
    abs_vvp = os.path.abspath(vvp_file)
    os.makedirs(os.path.dirname(abs_vvp) or ".", exist_ok=True)

    if os.path.exists(abs_vvp):
        try:
            os.remove(abs_vvp)
        except OSError as e:
            raise BenchmarkExecutionError(f"Failed to remove prior executable '{vvp_file}': {e}")

    inc_dir = os.path.join(REPO_ROOT, "rtl", "common")
    rel_sources = [
        "rtl/common/flexnoc_pkg.sv",
        "rtl/fifo/input_fifo.sv",
        "rtl/routing/route_compute.sv",
        "rtl/arbitration/round_robin_arbiter.sv",
        "rtl/switch/crossbar_switch.sv",
        "rtl/router/flexnoc_router.sv",
        "rtl/network/mesh_top.sv",
        "tb/traffic/tb_mesh_performance.sv",
    ]
    sources = [os.path.join(REPO_ROOT, s) for s in rel_sources]
    cmd = ["iverilog", "-g2012", f"-I{inc_dir}", "-o", abs_vvp] + sources
    print(f"Compiling performance testbench to {abs_vvp}...")
    start_time = time.time()
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired as e:
        out = _decode_stream(e.stdout)
        err = _decode_stream(e.stderr)
        raise BenchmarkExecutionError(
            f"Performance testbench compilation timed out after {timeout}s.\nSTDOUT:\n{out}\nSTDERR:\n{err}"
        )
    except FileNotFoundError as e:
        raise BenchmarkExecutionError(f"Compiler executable '{cmd[0]}' not found: {e}")
    except OSError as e:
        raise BenchmarkExecutionError(f"Failed to execute compiler command '{cmd[0]}': {e}")

    if res.returncode != 0:
        err_msg = (_decode_stream(res.stderr).strip() or _decode_stream(res.stdout).strip())
        print(f"[ERROR] Compilation failed (exit code {res.returncode}):")
        if err_msg:
            print(err_msg)
        raise BenchmarkExecutionError(f"Performance testbench compilation failed:\n{err_msg}")

    if not os.path.isfile(abs_vvp) or os.path.getsize(abs_vvp) <= 0:
        raise BenchmarkOutputError(f"Compiler exited 0 but did not produce executable '{abs_vvp}'.")
    if os.path.getmtime(abs_vvp) < start_time - 2.0:
        raise BenchmarkOutputError(f"Compiled executable '{abs_vvp}' is stale.")

    return abs_vvp


def validate_benchmark_data(data, traffic=None, rate=None, packets=None):
    """
    Validate the structure, types, and mathematical consistency of a benchmark output dictionary.
    Rejects missing fields, incorrect types, invalid ranges, and inconsistent relations.
    """
    if not isinstance(data, dict):
        raise BenchmarkValidationError(f"Expected benchmark data dictionary, got {type(data).__name__}")

    int_fields = [
        "traffic_pattern", "offered_rate", "injected", "delivered",
        "total_cycles", "min_latency", "p50_latency", "p95_latency",
        "p99_latency", "max_latency"
    ]
    for field in int_fields:
        if field not in data:
            raise BenchmarkValidationError(f"Missing required integer field: '{field}'")
        val = data[field]
        if not isinstance(val, int) or isinstance(val, bool):
            raise BenchmarkValidationError(
                f"Field '{field}' must be an integer (got {type(val).__name__}: {val})"
            )

    num_fields = ["throughput", "avg_latency"]
    for field in num_fields:
        if field not in data:
            raise BenchmarkValidationError(f"Missing required numeric field: '{field}'")
        val = data[field]
        if not isinstance(val, (int, float)) or isinstance(val, bool):
            raise BenchmarkValidationError(
                f"Field '{field}' must be numeric (got {type(val).__name__}: {val})"
            )
        try:
            if not math.isfinite(val):
                raise BenchmarkValidationError(
                    f"Field '{field}' must be a finite real number (got {val})"
                )
        except OverflowError:
            raise BenchmarkValidationError(
                f"Field '{field}' exceeds finite numeric representation limit (got {val})"
            )

    if traffic is not None and data["traffic_pattern"] != traffic:
        raise BenchmarkValidationError(
            f"Traffic pattern mismatch: expected {traffic}, got {data['traffic_pattern']}"
        )
    if rate is not None and data["offered_rate"] != rate:
        raise BenchmarkValidationError(
            f"Offered rate mismatch: expected {rate}, got {data['offered_rate']}"
        )
    if packets is not None and data["injected"] != packets:
        raise BenchmarkValidationError(
            f"Injected packet count mismatch: expected {packets}, got {data['injected']}"
        )

    if data["injected"] <= 0:
        raise BenchmarkValidationError(f"Injected flit count must be positive, got {data['injected']}")
    if data["delivered"] != data["injected"]:
        raise BenchmarkValidationError(
            f"Incomplete drain / packet loss detected: injected={data['injected']}, delivered={data['delivered']}"
        )
    if data["total_cycles"] <= 0:
        raise BenchmarkValidationError(f"Total cycles must be positive, got {data['total_cycles']}")
    if data["throughput"] <= 0.0:
        raise BenchmarkValidationError(f"Throughput must be positive, got {data['throughput']}")
    if data["min_latency"] < 0:
        raise BenchmarkValidationError(f"min_latency cannot be negative, got {data['min_latency']}")
    if data["avg_latency"] < data["min_latency"]:
        raise BenchmarkValidationError(
            f"avg_latency ({data['avg_latency']}) cannot be less than min_latency ({data['min_latency']})"
        )

    if not (data["min_latency"] <= data["p50_latency"] <= data["p95_latency"] <= data["p99_latency"] <= data["max_latency"]):
        raise BenchmarkValidationError(
            f"Latency percentiles are not monotonically non-decreasing: "
            f"min={data['min_latency']}, p50={data['p50_latency']}, "
            f"p95={data['p95_latency']}, p99={data['p99_latency']}, max={data['max_latency']}"
        )

    return True


def run_point(
    vvp_file,
    traffic,
    rate,
    packets=350,
    seed=100,
    json_path="results/benchmark_summary.json",
    runner_cmd=None,
    sim_cwd=None,
    timeout=DEFAULT_SIM_TIMEOUT,
):
    """
    Execute a single performance benchmark point with strict subprocess checking,
    optional private simulator CWD isolation, and output freshness verification.
    """
    abs_vvp = os.path.abspath(vvp_file)
    if sim_cwd is not None:
        os.makedirs(os.path.join(sim_cwd, "results"), exist_ok=True)
        abs_json_path = (
            os.path.join(sim_cwd, "results", "benchmark_summary.json")
            if json_path == "results/benchmark_summary.json"
            else os.path.abspath(json_path)
        )
    else:
        abs_json_path = os.path.abspath(json_path)

    if os.path.exists(abs_json_path):
        try:
            os.remove(abs_json_path)
        except OSError as e:
            raise BenchmarkOutputError(f"Failed to remove prior output file '{abs_json_path}': {e}")

    start_time = time.time()

    if runner_cmd is None:
        cmd = [
            "vvp", abs_vvp,
            f"+TRAFFIC={traffic}",
            f"+RATE={rate}",
            f"+PACKETS={packets}",
            f"+SEED={seed}",
        ]
    else:
        cmd = runner_cmd

    run_kwargs = {"capture_output": True, "text": True, "timeout": timeout}
    if sim_cwd is not None:
        run_kwargs["cwd"] = sim_cwd

    try:
        res = subprocess.run(cmd, **run_kwargs)
    except subprocess.TimeoutExpired as e:
        out = _decode_stream(e.stdout)
        err = _decode_stream(e.stderr)
        raise BenchmarkExecutionError(
            f"Simulation timed out after {timeout}s for traffic={traffic}, rate={rate}\n"
            f"STDOUT:\n{out}\nSTDERR:\n{err}"
        )
    except FileNotFoundError as e:
        raise BenchmarkExecutionError(f"Simulator executable '{cmd[0]}' not found: {e}")
    except OSError as e:
        raise BenchmarkExecutionError(f"Failed to execute simulation command '{cmd[0]}': {e}")

    stdout_txt = _decode_stream(res.stdout)
    stderr_txt = _decode_stream(res.stderr)

    if res.returncode != 0:
        diag_parts = []
        if stdout_txt:
            diag_parts.append(f"STDOUT:\n{stdout_txt.strip()}")
        if stderr_txt:
            diag_parts.append(f"STDERR:\n{stderr_txt.strip()}")
        diag = "\n" + "\n".join(diag_parts) if diag_parts else ""
        raise BenchmarkExecutionError(
            f"Simulation failed with exit code {res.returncode} for traffic={traffic}, rate={rate}{diag}"
        )

    if not os.path.exists(abs_json_path):
        diag_parts = []
        if stdout_txt:
            diag_parts.append(f"STDOUT:\n{stdout_txt.strip()}")
        if stderr_txt:
            diag_parts.append(f"STDERR:\n{stderr_txt.strip()}")
        diag = "\n" + "\n".join(diag_parts) if diag_parts else ""
        raise BenchmarkOutputError(
            f"Simulation finished with exit code 0 but '{abs_json_path}' was not generated for traffic={traffic}, rate={rate}{diag}"
        )

    mtime = os.path.getmtime(abs_json_path)
    if mtime < start_time - 2.0:
        raise BenchmarkOutputError(
            f"Output file '{abs_json_path}' is stale (file mtime {mtime} < run start {start_time})"
        )

    try:
        with open(abs_json_path, "r", encoding="utf-8") as f:
            raw_text = f.read().strip()
        if not raw_text:
            raise BenchmarkOutputError(f"Benchmark output '{abs_json_path}' is empty")
        data = json.loads(raw_text)
    except json.JSONDecodeError as e:
        raise BenchmarkOutputError(f"Failed to parse JSON from '{abs_json_path}': {e}")
    except OSError as e:
        raise BenchmarkOutputError(f"Failed to read benchmark output '{abs_json_path}': {e}")

    validate_benchmark_data(data, traffic=traffic, rate=rate, packets=packets)
    return data


def run_all_experiments(
    vvp_file=None,
    packets=350,
    json_out=None,
    csv_out=None,
    json_path=None,
    sim_cwd=None,
    out_dir=None,
    timeout=DEFAULT_SIM_TIMEOUT,
):
    """Run all 24 legacy benchmark points inside an isolated workspace."""
    if sim_cwd is None and json_out is None and csv_out is None and json_path is None:
        run_dir, sim_cwd = create_run_workspace(out_dir=out_dir)
        json_out = os.path.join(run_dir, "experiments_summary.json")
        csv_out = os.path.join(run_dir, "experiments_summary.csv")
        json_path = os.path.join(sim_cwd, "results", "benchmark_summary.json")
    else:
        json_out = json_out or "results/experiments_summary.json"
        csv_out = csv_out or "results/experiments_summary.csv"
        json_path = json_path or (
            os.path.join(sim_cwd, "results", "benchmark_summary.json")
            if sim_cwd is not None
            else "results/benchmark_summary.json"
        )

    if vvp_file is None:
        run_dir = os.path.dirname(os.path.abspath(json_out))
        vvp_file = os.path.join(run_dir, "sim_perf.vvp")

    patterns = [
        {"id": 0, "name": "Uniform Random"},
        {"id": 1, "name": "Hotspot Contention"},
        {"id": 2, "name": "Neighbor Traffic"},
    ]

    rates = [5, 10, 15, 20, 25, 30, 40, 50]
    expected_total_points = len(patterns) * len(rates)
    all_results = []

    print("\n" + "=" * 80)
    print(" Running FlexNoC Multi-Workload Performance Sweeps")
    if sim_cwd is not None:
        print(f" Isolated simulator CWD: {sim_cwd}")
    print("=" * 80)

    for pat in patterns:
        print(f"\n--- Workload: {pat['name']} ---")
        print(f" {'Rate (%)':<10} | {'Throughput (flits/cyc)':<24} | {'Avg Lat':<10} | {'p50 Lat':<10} | {'p95 Lat':<10} | {'p99 Lat':<10} | {'Loss (%)':<10}")
        print("-" * 88)

        for r in rates:
            point_kwargs = {
                "packets": packets,
                "seed": 42 + r,
                "json_path": json_path,
            }
            if sim_cwd is not None:
                point_kwargs["sim_cwd"] = sim_cwd
            if timeout != DEFAULT_SIM_TIMEOUT:
                point_kwargs["timeout"] = timeout
            data = run_point(vvp_file, pat["id"], r, **point_kwargs)
            data["pattern_name"] = pat["name"]
            all_results.append(data)
            loss_pct = 100.0 * (1.0 - (data["delivered"] / data["injected"]))
            print(f" {r:<10} | {data['throughput']:<24.4f} | {data['avg_latency']:<10.2f} | {data['p50_latency']:<10} | {data['p95_latency']:<10} | {data['p99_latency']:<10} | {loss_pct:<10.2f}")

    if len(all_results) != expected_total_points:
        raise BenchmarkValidationError(
            f"Expected {expected_total_points} benchmark points, but gathered {len(all_results)}"
        )

    os.makedirs(os.path.dirname(json_out) or ".", exist_ok=True)
    with open(json_out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(all_results, f, indent=2)
    print(f"\n[INFO] Saved detailed results to {json_out}")

    os.makedirs(os.path.dirname(csv_out) or ".", exist_ok=True)
    fieldnames = [
        "pattern_name", "traffic_pattern", "offered_rate", "injected", "delivered",
        "total_cycles", "throughput", "min_latency", "avg_latency", "p50_latency",
        "p95_latency", "p99_latency", "max_latency"
    ]
    with open(csv_out, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        for row in all_results:
            writer.writerow(row)
    print(f"[INFO] Saved CSV table to {csv_out}")

    print("=" * 80)
    print(" Benchmark sweeps completed successfully.")
    print("=" * 80)
    return all_results


def parse_args(argv=None):
    parser = argparse.ArgumentParser(
        description="FlexNoC Legacy Performance Benchmark Runner (isolated workspace)",
    )
    parser.add_argument(
        "--out-dir",
        default=None,
        help="Parent directory for isolated benchmark run workspace (default: OS temp dir).",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=DEFAULT_SIM_TIMEOUT,
        help=f"Simulation timeout in seconds per point (default: {DEFAULT_SIM_TIMEOUT}).",
    )
    return parser.parse_args(argv)


def main(argv=None):
    setup_env()
    try:
        args = parse_args(argv)
        if args.timeout <= 0:
            raise BenchmarkValidationError(f"Invalid --timeout value: {args.timeout}. Must be > 0.")
        run_dir, sim_cwd = create_run_workspace(out_dir=args.out_dir)
        vvp_file = compile_benchmark(vvp_file=os.path.join(run_dir, "sim_perf.vvp"))
        json_out = os.path.join(run_dir, "experiments_summary.json")
        csv_out = os.path.join(run_dir, "experiments_summary.csv")
        json_path = os.path.join(sim_cwd, "results", "benchmark_summary.json")
        run_all_experiments(
            vvp_file=vvp_file,
            json_out=json_out,
            csv_out=csv_out,
            json_path=json_path,
            sim_cwd=sim_cwd,
            timeout=args.timeout,
        )
        return 0
    except BenchmarkError as e:
        print(f"\n[FATAL ERROR] Benchmark runner failed:\n{e}", file=sys.stderr)
        return 1
    except SystemExit as exc:
        return int(exc.code) if isinstance(exc.code, int) else 1


if __name__ == "__main__":
    sys.exit(main())
