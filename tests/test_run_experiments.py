#!/usr/bin/env python3
"""
Unit and Regression Tests for the FlexNoC Benchmark Runner (scripts/run_experiments.py).
Tests subprocess error detection, stale output prevention, output validation,
metric constraints, private CWD isolation (NC16), setup_env portability,
and failure handling without requiring real EDA tools.
"""

import concurrent.futures
import copy
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import MagicMock, patch

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if REPO_ROOT not in sys.path:
    sys.path.insert(0, REPO_ROOT)

from scripts import run_experiments
from scripts.run_experiments import (
    BenchmarkExecutionError,
    BenchmarkOutputError,
    BenchmarkValidationError,
    compile_benchmark,
    create_run_workspace,
    main,
    run_all_experiments,
    run_point,
    validate_benchmark_data,
)

VALID_SAMPLE_DATA = {
    "traffic_pattern": 0,
    "offered_rate": 10,
    "injected": 350,
    "delivered": 350,
    "total_cycles": 237,
    "throughput": 1.4768,
    "min_latency": 3,
    "avg_latency": 4.83,
    "p50_latency": 5,
    "p95_latency": 7,
    "p99_latency": 8,
    "max_latency": 8,
}


class TestValidateBenchmarkData(unittest.TestCase):
    """Test validation of benchmark metric schema, types, and constraints."""

    def test_valid_data_passes(self):
        self.assertTrue(validate_benchmark_data(copy.deepcopy(VALID_SAMPLE_DATA), traffic=0, rate=10, packets=350))

    def test_missing_required_fields(self):
        required_fields = [
            "traffic_pattern", "offered_rate", "injected", "delivered",
            "total_cycles", "throughput", "min_latency", "avg_latency",
            "p50_latency", "p95_latency", "p99_latency", "max_latency"
        ]
        for field in required_fields:
            data = copy.deepcopy(VALID_SAMPLE_DATA)
            del data[field]
            with self.assertRaises(BenchmarkValidationError, msg=f"Should fail when missing {field}"):
                validate_benchmark_data(data, traffic=0, rate=10, packets=350)

    def test_boolean_rejected_for_integer_fields(self):
        for field in ["traffic_pattern", "offered_rate", "injected", "delivered", "total_cycles"]:
            data = copy.deepcopy(VALID_SAMPLE_DATA)
            data[field] = True
            with self.assertRaises(BenchmarkValidationError):
                validate_benchmark_data(data, traffic=0, rate=10, packets=350)

    def test_string_rejected_for_numeric_fields(self):
        for field in ["throughput", "avg_latency"]:
            data = copy.deepcopy(VALID_SAMPLE_DATA)
            data[field] = "invalid_numeric"
            with self.assertRaises(BenchmarkValidationError):
                validate_benchmark_data(data, traffic=0, rate=10, packets=350)

    def test_traffic_pattern_rate_injected_mismatches(self):
        for key, bad_val in (("traffic_pattern", 1), ("offered_rate", 20), ("injected", 400)):
            data = copy.deepcopy(VALID_SAMPLE_DATA)
            data[key] = bad_val
            if key == "injected":
                data["delivered"] = 400
            with self.assertRaises(BenchmarkValidationError):
                validate_benchmark_data(data, traffic=0, rate=10, packets=350)

    def test_packet_loss_rejected(self):
        data = copy.deepcopy(VALID_SAMPLE_DATA)
        data["delivered"] = 349
        with self.assertRaises(BenchmarkValidationError):
            validate_benchmark_data(data, traffic=0, rate=10, packets=350)

    def test_negative_or_zero_values_rejected(self):
        for patch_d in (
            {"injected": 0, "delivered": 0},
            {"total_cycles": 0},
            {"throughput": 0.0},
            {"min_latency": -1},
        ):
            d = copy.deepcopy(VALID_SAMPLE_DATA)
            d.update(patch_d)
            with self.assertRaises(BenchmarkValidationError):
                validate_benchmark_data(d)

    def test_avg_latency_below_min_latency_rejected(self):
        data = copy.deepcopy(VALID_SAMPLE_DATA)
        data["min_latency"] = 5
        data["avg_latency"] = 4.2
        with self.assertRaises(BenchmarkValidationError):
            validate_benchmark_data(data)

    def test_non_monotonic_percentiles_rejected(self):
        for patch_d in (
            {"min_latency": 6, "p50_latency": 5},
            {"p50_latency": 10, "p95_latency": 8},
            {"p95_latency": 15, "p99_latency": 12},
            {"p99_latency": 20, "max_latency": 18},
        ):
            d = copy.deepcopy(VALID_SAMPLE_DATA)
            d.update(patch_d)
            with self.assertRaises(BenchmarkValidationError):
                validate_benchmark_data(d)

    def test_non_finite_and_overflow_numeric_metrics_rejected(self):
        for field in ("throughput", "avg_latency"):
            for val in (float("nan"), float("inf"), float("-inf"), 10**1000, -(10**1000)):
                data = copy.deepcopy(VALID_SAMPLE_DATA)
                data[field] = val
                with self.assertRaises(BenchmarkValidationError):
                    validate_benchmark_data(data, traffic=0, rate=10, packets=350)


class TestRunPointAndIsolation(unittest.TestCase):
    """Test run_point subprocess isolation, CWD handling, error detection, and freshness."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.json_path = os.path.join(self.temp_dir, "benchmark_summary.json")

    def tearDown(self):
        shutil.rmtree(self.temp_dir, ignore_errors=True)

    def _write_json(self, data, path=None):
        with open(path or self.json_path, "w", encoding="utf-8") as f:
            json.dump(data, f)

    @patch("subprocess.run")
    def test_successful_simulation_with_private_sim_cwd(self, mock_subproc):
        sim_cwd = os.path.join(self.temp_dir, "sim_cwd")
        os.makedirs(os.path.join(sim_cwd, "results"), exist_ok=True)
        expected_out = os.path.join(sim_cwd, "results", "benchmark_summary.json")

        def side_effect(cmd, **kwargs):
            self.assertEqual(kwargs.get("cwd"), sim_cwd)
            self.assertTrue(os.path.isabs(cmd[1]))
            self._write_json(VALID_SAMPLE_DATA, path=expected_out)
            return MagicMock(returncode=0, stdout="Simulation completed", stderr="")

        mock_subproc.side_effect = side_effect
        result = run_point("sim.vvp", traffic=0, rate=10, packets=350, sim_cwd=sim_cwd)
        self.assertEqual(result["throughput"], 1.4768)
        self.assertEqual(result["delivered"], 350)

    @patch("subprocess.run")
    def test_nonzero_exit_code_fails_even_if_json_exists(self, mock_subproc):
        def side_effect(*args, **kwargs):
            self._write_json(VALID_SAMPLE_DATA)
            return MagicMock(returncode=1, stdout="err", stderr="fatal")

        mock_subproc.side_effect = side_effect
        with self.assertRaises(BenchmarkExecutionError) as ctx:
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)
        self.assertIn("exit code 1", str(ctx.exception))

    @patch("subprocess.run")
    def test_missing_malformed_empty_json_fail(self, mock_subproc):
        mock_subproc.return_value = MagicMock(returncode=0, stdout="", stderr="")
        with self.assertRaises(BenchmarkOutputError):
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)

        def write_bad(*args, **kwargs):
            with open(self.json_path, "w", encoding="utf-8") as f:
                f.write("{bad")
            return MagicMock(returncode=0, stdout="", stderr="")

        mock_subproc.side_effect = write_bad
        with self.assertRaises(BenchmarkOutputError):
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)

        def write_empty(*args, **kwargs):
            with open(self.json_path, "w", encoding="utf-8") as f:
                f.write("")
            return MagicMock(returncode=0, stdout="", stderr="")

        mock_subproc.side_effect = write_empty
        with self.assertRaises(BenchmarkOutputError):
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)

    @patch("subprocess.run")
    def test_stale_output_removed_and_stale_mtime_rejected_nc09(self, mock_subproc):
        stale_data = copy.deepcopy(VALID_SAMPLE_DATA)
        stale_data["throughput"] = 999.99
        self._write_json(stale_data)
        mock_subproc.return_value = MagicMock(returncode=0, stdout="", stderr="")
        with self.assertRaises(BenchmarkOutputError):
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)
        self.assertFalse(os.path.exists(self.json_path))

        def write_stale(*args, **kwargs):
            self._write_json(VALID_SAMPLE_DATA)
            past = time.time() - 100.0
            os.utime(self.json_path, (past, past))
            return MagicMock(returncode=0, stdout="", stderr="")

        mock_subproc.side_effect = write_stale
        with self.assertRaises(BenchmarkOutputError) as ctx:
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)
        self.assertIn("stale", str(ctx.exception))

    @patch("subprocess.run")
    def test_timeout_decodes_bytes(self, mock_subproc):
        mock_subproc.side_effect = subprocess.TimeoutExpired(
            cmd=["vvp"], timeout=5, output=b"partial out", stderr=b"partial err"
        )
        with self.assertRaises(BenchmarkExecutionError) as ctx:
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path, timeout=5)
        self.assertIn("partial out", str(ctx.exception))
        self.assertIn("partial err", str(ctx.exception))


class TestRunAllExperiments(unittest.TestCase):
    """Test suite-level orchestration, error propagation, and concurrent isolation."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.json_out = os.path.join(self.temp_dir, "experiments_summary.json")
        self.csv_out = os.path.join(self.temp_dir, "experiments_summary.csv")
        self.bench_json = os.path.join(self.temp_dir, "benchmark_summary.json")

    def tearDown(self):
        shutil.rmtree(self.temp_dir, ignore_errors=True)

    @patch("scripts.run_experiments.run_point")
    def test_sweep_aborts_immediately_on_point_failure(self, mock_run_point):
        def side_effect(vvp_file, traffic, rate, packets, seed, json_path):
            if rate == 15 and traffic == 0:
                raise BenchmarkExecutionError("Simulation failed at offered_rate=15")
            data = copy.deepcopy(VALID_SAMPLE_DATA)
            data["traffic_pattern"] = traffic
            data["offered_rate"] = rate
            return data

        mock_run_point.side_effect = side_effect
        with self.assertRaises(BenchmarkExecutionError):
            run_all_experiments(
                vvp_file="dummy.vvp",
                packets=350,
                json_out=self.json_out,
                csv_out=self.csv_out,
                json_path=self.bench_json,
            )
        self.assertFalse(os.path.exists(self.json_out))
        self.assertFalse(os.path.exists(self.csv_out))

    @patch("scripts.run_experiments.run_point")
    def test_full_sweep_and_concurrent_isolation_nc16(self, mock_run_point):
        def side_effect(vvp_file, traffic, rate, packets, seed, json_path, sim_cwd=None):
            data = copy.deepcopy(VALID_SAMPLE_DATA)
            data["traffic_pattern"] = traffic
            data["offered_rate"] = rate
            return data

        mock_run_point.side_effect = side_effect
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            f1 = pool.submit(run_all_experiments, vvp_file="dummy.vvp", out_dir=self.temp_dir)
            f2 = pool.submit(run_all_experiments, vvp_file="dummy.vvp", out_dir=self.temp_dir)
            self.assertEqual(len(f1.result()), 24)
            self.assertEqual(len(f2.result()), 24)
        runs = sorted(os.listdir(self.temp_dir))
        self.assertEqual(len(runs), 2)
        for rd in runs:
            self.assertTrue(os.path.isfile(os.path.join(self.temp_dir, rd, "experiments_summary.json")))
            self.assertTrue(os.path.isfile(os.path.join(self.temp_dir, rd, "experiments_summary.csv")))
            self.assertTrue(os.path.isdir(os.path.join(self.temp_dir, rd, "sim_cwd", "results")))

    def test_setup_env_uses_os_pathsep_and_respects_platform(self):
        with patch.object(run_experiments.os, "name", "posix"), patch.object(run_experiments.os, "pathsep", ":"), patch.dict(
            os.environ, {"PATH": "/usr/bin"}, clear=True
        ):
            run_experiments.setup_env()
            self.assertEqual(os.environ["PATH"], "/usr/bin")

        with patch.object(run_experiments.os, "name", "nt"), patch.object(run_experiments.os, "pathsep", ";"), patch.object(
            run_experiments.os.path, "isdir", return_value=True
        ), patch.dict(os.environ, {"PATH": "C:\\Windows"}, clear=True):
            run_experiments.setup_env()
            parts = os.environ["PATH"].split(os.pathsep)
            self.assertEqual(parts[-1], "C:\\Windows")
            self.assertEqual(len(parts), 3)

    @patch("scripts.run_experiments.compile_benchmark")
    @patch("scripts.run_experiments.run_all_experiments")
    def test_main_returns_nonzero_on_failure(self, mock_run_all, mock_compile):
        mock_compile.return_value = "sim.vvp"
        mock_run_all.side_effect = BenchmarkExecutionError("Sim execution failed")
        self.assertEqual(main(["--out-dir", self.temp_dir]), 1)


class TestProcessLaunchFailures(unittest.TestCase):
    """Test handling of missing executables and OS launch failures."""

    def setUp(self):
        self.temp_dir = tempfile.mkdtemp()
        self.json_path = os.path.join(self.temp_dir, "benchmark_summary.json")

    def tearDown(self):
        shutil.rmtree(self.temp_dir, ignore_errors=True)

    @patch("subprocess.run")
    def test_missing_iverilog_and_oserror_raise_execution_error(self, mock_subproc):
        mock_subproc.side_effect = FileNotFoundError(2, "No such file or directory: 'iverilog'")
        with self.assertRaises(BenchmarkExecutionError):
            compile_benchmark(vvp_file=os.path.join(self.temp_dir, "test.vvp"))

        mock_subproc.side_effect = OSError(13, "Permission denied")
        with self.assertRaises(BenchmarkExecutionError):
            compile_benchmark(vvp_file=os.path.join(self.temp_dir, "test.vvp"))

    @patch("subprocess.run")
    def test_missing_vvp_and_oserror_raise_execution_error(self, mock_subproc):
        mock_subproc.side_effect = FileNotFoundError(2, "No such file or directory: 'vvp'")
        with self.assertRaises(BenchmarkExecutionError):
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)

        mock_subproc.side_effect = OSError(13, "Permission denied")
        with self.assertRaises(BenchmarkExecutionError):
            run_point("sim.vvp", traffic=0, rate=10, packets=350, json_path=self.json_path)

    @patch("scripts.run_experiments.compile_benchmark")
    def test_main_returns_1_on_missing_iverilog_and_oserror(self, mock_compile):
        mock_compile.side_effect = BenchmarkExecutionError("Compiler executable 'iverilog' not found")
        self.assertEqual(main(["--out-dir", self.temp_dir]), 1)

    @patch("scripts.run_experiments.compile_benchmark")
    @patch("scripts.run_experiments.run_all_experiments")
    def test_main_returns_1_on_missing_vvp(self, mock_run_all, mock_compile):
        mock_compile.return_value = "sim.vvp"
        mock_run_all.side_effect = BenchmarkExecutionError("Simulator executable 'vvp' not found")
        self.assertEqual(main(["--out-dir", self.temp_dir]), 1)

    def test_default_workspace_isolated_from_repo_results(self):
        run_dir, sim_cwd = create_run_workspace()
        try:
            self.assertFalse(os.path.abspath(run_dir).startswith(os.path.join(REPO_ROOT, "results")))
            self.assertTrue(os.path.isdir(os.path.join(sim_cwd, "results")))
        finally:
            shutil.rmtree(run_dir, ignore_errors=True)


if __name__ == "__main__":
    unittest.main()
