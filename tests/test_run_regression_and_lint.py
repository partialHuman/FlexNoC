#!/usr/bin/env python3
"""
Unit tests for scripts/run_regression.py and scripts/run_lint.py.
Validates suite registry, M5 dependency lists, multi-seed C5-C orchestration,
failure/timeout/missing-tool propagation, and Verilator lint configuration
without requiring external EDA binaries.
"""

import io
import os
import subprocess
import sys
import unittest
from contextlib import redirect_stdout
from unittest.mock import MagicMock, patch

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if REPO_ROOT not in sys.path:
    sys.path.insert(0, REPO_ROOT)

from scripts import run_lint, run_regression


class TestRegressionRegistry(unittest.TestCase):
    def test_legacy_and_m5_suites_registered(self):
        ids = [s["id"] for s in run_regression.TEST_SUITES]
        expected_legacy = [
            "input_fifo",
            "route_compute",
            "round_robin_arbiter",
            "crossbar_switch",
            "flexnoc_router",
            "mesh_2x2",
            "mesh_4x4",
            "scoreboard_fault_injection",
        ]
        expected_m5 = [
            "tx_pkt_buffer",
            "tx_skid_buffer",
            "flexnoc_ni_tx",
            "flexnoc_ni_rx",
            "system_2x2_v03",
            "system_4x4_v03",
        ]
        for suite_id in expected_legacy + expected_m5:
            self.assertIn(suite_id, ids)
        self.assertEqual(len(run_regression.TEST_SUITES), 14)

    def test_select_suites_filters_and_invalid(self):
        self.assertEqual(len(run_regression.select_suites("all")), 14)
        self.assertEqual(len(run_regression.select_suites("legacy")), 8)
        self.assertEqual(len(run_regression.select_suites("m5")), 6)
        self.assertEqual([s["id"] for s in run_regression.select_suites("system_4x4_v03")], ["system_4x4_v03"])
        self.assertEqual([s["id"] for s in run_regression.select_suites("tb_system_2x2_v03")], ["system_2x2_v03"])
        self.assertEqual(run_regression.select_suites("nonexistent_suite"), [])

    def test_invalid_cli_selection_returns_nonzero(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["nonexistent_suite"])
        self.assertEqual(rc, 1)
        self.assertIn("Unknown test selection", buf.getvalue())

    def test_m5_command_and_dependencies(self):
        c5c = run_regression.select_suites("system_4x4_v03")[0]
        cmd = run_regression.build_compile_cmd(c5c, "results/tb_system_4x4_v03.vvp")
        self.assertEqual(cmd[:6], ["iverilog", "-g2012", "-Irtl/common", "-s", "tb_system_4x4_v03", "-o"])
        for req in [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/arbitration/output_reservation_controller.sv",
            "rtl/router/ingress_port_controller.sv",
            "rtl/ni/tx_pkt_buffer.sv",
            "rtl/ni/tx_skid_buffer.sv",
            "rtl/ni/flexnoc_ni.sv",
            "rtl/network/mesh_ni_top.sv",
            "tb/mesh/tb_system_4x4_v03.sv",
        ]:
            self.assertIn(req, cmd)

        sim_cmd = run_regression.build_sim_cmd("results/tb_system_4x4_v03.vvp", seed="c5c42026")
        self.assertEqual(sim_cmd, ["vvp", "results/tb_system_4x4_v03.vvp", "+SEED=c5c42026"])


class TestMultiSeedAndFailurePropagation(unittest.TestCase):
    def _ok_proc(self, stdout="[ALL TESTS PASSED]\n"):
        m = MagicMock()
        m.returncode = 0
        m.stdout = stdout
        m.stderr = ""
        return m

    def _fail_proc(self, rc=1, stdout="[FAIL]\n", stderr="FATAL\n"):
        m = MagicMock()
        m.returncode = rc
        m.stdout = stdout
        m.stderr = stderr
        return m

    @patch("scripts.run_regression.subprocess.run")
    def test_c5c_all_three_seeds_pass(self, mock_run):
        mock_run.side_effect = [
            self._ok_proc(""),  # compile
            self._ok_proc("[ALL TESTS PASSED]\n"),
            self._ok_proc("[ALL TESTS PASSED]\n"),
            self._ok_proc("[ALL TESTS PASSED]\n"),
        ]
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["system_4x4_v03"])
        self.assertEqual(rc, 0)
        out = buf.getvalue()
        self.assertIn("1/1 Test Suites Passed", out)
        self.assertIn("3/3 Simulation Executions Passed", out)
        for seed in ("c5c42026", "11223344", "deadbeef"):
            self.assertIn(f"seed={seed}", out)

    @patch("scripts.run_regression.subprocess.run")
    def test_c5c_single_seed_failure_fails_suite_and_identifies_seed(self, mock_run):
        mock_run.side_effect = [
            self._ok_proc(""),  # compile
            self._ok_proc("[ALL TESTS PASSED]\n"),            # c5c42026
            self._fail_proc(rc=1, stdout="Mismatch on 11223344\n"),  # 11223344
            self._ok_proc("[ALL TESTS PASSED]\n"),            # deadbeef
        ]
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["system_4x4_v03"])
        self.assertEqual(rc, 1)
        out = buf.getvalue()
        self.assertIn("0/1 Test Suites Passed", out)
        self.assertIn("2/3 Simulation Executions Passed", out)
        self.assertIn("SEED=11223344", out)
        self.assertIn("seed=11223344", out)

    @patch("scripts.run_regression.subprocess.run")
    def test_compile_failure_propagates_nonzero(self, mock_run):
        mock_run.return_value = self._fail_proc(rc=2, stdout="", stderr="syntax error")
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["tx_pkt_buffer"])
        self.assertEqual(rc, 1)
        self.assertIn("COMPILATION_FAILED", buf.getvalue())

    @patch("scripts.run_regression.subprocess.run")
    def test_missing_marker_even_with_zero_exit_fails(self, mock_run):
        mock_run.side_effect = [
            self._ok_proc(""),
            self._ok_proc("[TEST SUITE FAILED] fail_count=1\n"),
        ]
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["tx_pkt_buffer"])
        self.assertEqual(rc, 1)
        self.assertIn("0/1 Test Suites Passed", buf.getvalue())

    @patch("scripts.run_regression.subprocess.run")
    def test_simulation_timeout_propagates_nonzero(self, mock_run):
        mock_run.side_effect = [
            self._ok_proc(""),
            subprocess.TimeoutExpired(cmd=["vvp"], timeout=60, output="partial", stderr=""),
        ]
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["tx_pkt_buffer"])
        self.assertEqual(rc, 1)
        self.assertIn("TIMEOUT", buf.getvalue())

    @patch("scripts.run_regression.subprocess.run")
    def test_missing_compiler_executable_propagates_nonzero(self, mock_run):
        mock_run.side_effect = FileNotFoundError("iverilog not found")
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["tx_pkt_buffer"])
        self.assertEqual(rc, 1)
        self.assertIn("EXECUTION_ERROR", buf.getvalue())

    @patch("scripts.run_regression.subprocess.run")
    def test_missing_simulator_executable_propagates_nonzero(self, mock_run):
        mock_run.side_effect = [
            self._ok_proc(""),
            FileNotFoundError("vvp not found"),
        ]
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_regression.main(["tx_pkt_buffer"])
        self.assertEqual(rc, 1)
        self.assertIn("EXECUTION_ERROR", buf.getvalue())


class TestLintRunner(unittest.TestCase):
    def test_lint_targets_and_flags(self):
        ids = [t["id"] for t in run_lint.LINT_TARGETS]
        self.assertEqual(
            ids,
            ["mesh_top", "flexnoc_ni", "mesh_ni_top_2x2", "mesh_ni_top_4x4", "mesh_ni_top_3x2"],
        )
        t_4x4 = run_lint.select_targets("mesh_ni_top_4x4")[0]
        cmd = run_lint.build_lint_cmd("verilator_bin", t_4x4)
        self.assertIn("--lint-only", cmd)
        self.assertIn("-Wall", cmd)
        self.assertIn("-Irtl/common", cmd)
        self.assertIn("--top-module", cmd)
        self.assertIn("mesh_ni_top", cmd)
        self.assertIn("-GMESH_WIDTH=4", cmd)
        self.assertIn("-GMESH_HEIGHT=4", cmd)
        self.assertNotIn("-Wno-fatal", cmd)
        self.assertIn("rtl/ni/flexnoc_ni.sv", cmd)
        self.assertIn("rtl/network/mesh_ni_top.sv", cmd)

    @patch("scripts.run_lint.find_verilator", return_value="verilator_bin")
    @patch("scripts.run_lint.subprocess.run")
    def test_lint_failure_propagates_nonzero(self, mock_run, _mock_find):
        m_ok = MagicMock(returncode=0)
        m_fail = MagicMock(returncode=1)
        mock_run.side_effect = [m_ok, m_ok, m_fail, m_ok, m_ok]
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_lint.main(["all"])
        self.assertEqual(rc, 1)
        self.assertIn("4/5 Configurations Passed", buf.getvalue())

    @patch("scripts.run_lint.find_verilator", return_value=None)
    def test_missing_verilator_returns_nonzero(self, _mock_find):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_lint.main(["all"])
        self.assertEqual(rc, 1)
        self.assertIn("Verilator not found", buf.getvalue())

    def test_invalid_lint_target_returns_nonzero(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_lint.main(["bad_target"])
        self.assertEqual(rc, 1)
        self.assertIn("Unknown lint target", buf.getvalue())

    @patch("scripts.run_lint.find_verilator", return_value="verilator_bin")
    @patch("scripts.run_lint.subprocess.run")
    def test_lint_timeout_propagates_nonzero(self, mock_run, _mock_find):
        m_ok = MagicMock(returncode=0)
        mock_run.side_effect = [
            m_ok,
            subprocess.TimeoutExpired(cmd=["verilator_bin"], timeout=5),
            m_ok,
            m_ok,
            m_ok,
        ]
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_lint.main(["all", "--timeout", "5"])
        self.assertEqual(rc, 1)
        out = buf.getvalue()
        self.assertIn("TIMEOUT", out)
        self.assertIn("flexnoc_ni", out)
        self.assertIn("4/5 Configurations Passed", out)

    def test_setup_env_uses_os_pathsep_and_respects_platform(self):
        for mod in (run_regression, run_lint):
            with patch.object(mod.os, "name", "posix"), patch.object(mod.os, "pathsep", ":"), patch.dict(
                os.environ, {"PATH": "/usr/bin"}, clear=True
            ):
                mod.setup_env()
                self.assertEqual(os.environ["PATH"], "/usr/bin")

            with patch.object(mod.os, "name", "nt"), patch.object(mod.os, "pathsep", ";"), patch.object(
                mod.os.path, "isdir", return_value=True
            ), patch.dict(os.environ, {"PATH": "C:\\Windows"}, clear=True):
                mod.setup_env()
                parts = os.environ["PATH"].split(os.pathsep)
                self.assertEqual(parts[-1], "C:\\Windows")
                self.assertEqual(len(parts), 3)

            with patch.object(mod.os, "name", "nt"), patch.object(mod.os, "pathsep", ";"), patch.object(
                mod.os.path, "isdir", return_value=True
            ), patch.dict(os.environ, {}, clear=True):
                mod.setup_env()
                parts = os.environ["PATH"].split(os.pathsep)
                self.assertEqual(len(parts), 2)
                self.assertNotIn("", parts)


if __name__ == "__main__":
    unittest.main()
