#!/usr/bin/env python3
"""
Unit and subprocess tests for scripts/run_regression.py and scripts/run_lint.py.
Validates the mandatory 20-suite / 22-execution inventory, strict 13-condition
execution classification, scoped expected diagnostics, full stdout/stderr retention,
unique workspace isolation, Positive Control, and NC01-NC16 negative controls.
"""

import concurrent.futures
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from unittest.mock import MagicMock, patch

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if REPO_ROOT not in sys.path:
    sys.path.insert(0, REPO_ROOT)

from scripts import run_lint, run_regression


def _has_icarus() -> bool:
    run_regression.setup_env()
    return shutil.which("iverilog") is not None and shutil.which("vvp") is not None


def _valid_suite_stdout(suite: dict, seed: str | None = None) -> str:
    prefix = suite.get("summary_prefix") or suite["top"]
    lines = [f" Starting {suite['top']} Verification" + (f" (SEED=0x{seed})" if seed else "")]
    if suite["id"] == "router_v03":
        marker = "[ALL TESTS PASSED] 20/20 Scenarios Verified Cleanly."
    elif suite["id"] == "mesh_2x2_v03":
        marker = "[ALL TESTS PASSED] 2x2 Mesh Multi-Flit Wormhole Verified."
    elif suite["id"] == "mesh_4x4_v03":
        marker = "[ALL TESTS PASSED] 4x4 Mesh Multi-Flit Wormhole Verified."
    else:
        marker = "[ALL TESTS PASSED]"
    if suite["id"] == "scoreboard_fault_injection":
        lines.extend(
            [
                "[SCOREBOARD DETECT] Payload mismatch! Expected 0x1234, Got 0x1235",
                "[SCOREBOARD DETECT] Packet delivered to wrong node! target=(1,1) arrived at node 2",
                "[SCOREBOARD DETECT] Unexpected packet received at node 3! pkt_id=2",
                "[SCOREBOARD DETECT] Missing packet timeout detected! Packet not received.",
                "[SCOREBOARD DETECT] Duplicate packet detected! pkt_id=1",
            ]
        )
    if seed:
        lines.append(f" 4x4 Accounting & Coverage (SEED=0x{seed})")
    lines.append(f" {prefix} Complete: Total=10, Pass=10, Fail=0")
    lines.append(marker)
    return "\n".join(lines) + "\n"


def _make_compile_side_effect(return_code: int = 0, stdout: str = "", stderr: str = "", write_vvp: bool = True):
    def _side_effect(cmd, **_kwargs):
        if write_vvp and return_code == 0 and "-o" in cmd:
            vvp_path = cmd[cmd.index("-o") + 1]
            os.makedirs(os.path.dirname(vvp_path) or ".", exist_ok=True)
            with open(vvp_path, "w", encoding="utf-8") as f:
                f.write("#! /usr/bin/vvp\n")
        return MagicMock(returncode=return_code, stdout=stdout, stderr=stderr)

    return _side_effect


class TestRegressionRegistry(unittest.TestCase):
    def test_mandatory_20_suites_22_executions_and_validator(self):
        info = run_regression.validate_inventory(check_files=True)
        self.assertEqual(info["suite_count"], 20)
        self.assertEqual(info["default_execution_count"], 22)
        self.assertEqual(info["categories"], {"unit": 12, "router": 2, "mesh": 6})
        self.assertEqual(info["groups"], {"legacy": 8, "m5": 6, "v03_core": 6})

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
        expected_v03_core = [
            "pkg_framing",
            "output_reservation_controller",
            "ingress_port_controller",
            "router_v03",
            "mesh_2x2_v03",
            "mesh_4x4_v03",
        ]
        for suite_id in expected_legacy + expected_m5 + expected_v03_core:
            self.assertIn(suite_id, ids)

    def test_select_suites_filters_and_invalid(self):
        self.assertEqual(len(run_regression.select_suites("all")), 20)
        self.assertEqual(len(run_regression.select_suites("legacy")), 8)
        self.assertEqual(len(run_regression.select_suites("m5")), 6)
        self.assertEqual(len(run_regression.select_suites("v03_core")), 6)
        self.assertEqual(len(run_regression.select_suites("unit")), 12)
        self.assertEqual(len(run_regression.select_suites("router")), 2)
        self.assertEqual(len(run_regression.select_suites("mesh")), 6)
        self.assertEqual([s["id"] for s in run_regression.select_suites("system_4x4_v03")], ["system_4x4_v03"])
        self.assertEqual([s["id"] for s in run_regression.select_suites("tb_system_2x2_v03")], ["system_2x2_v03"])
        self.assertEqual([s["id"] for s in run_regression.select_suites("router_v03")], ["router_v03"])
        self.assertEqual(run_regression.select_suites("nonexistent_suite"), [])

    def test_invalid_cli_selection_and_invalid_seed_return_nonzero(self):
        with tempfile.TemporaryDirectory() as tmp:
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = run_regression.main(["nonexistent_suite", "--out-dir", tmp])
            self.assertEqual(rc, 1)
            self.assertIn("Unknown test selection", buf.getvalue())

            for bad_seed in ("not_hex", "-1", "100000000", ""):
                buf = io.StringIO()
                with redirect_stdout(buf):
                    rc = run_regression.main(["system_4x4_v03", "--seed", bad_seed, "--out-dir", tmp])
                self.assertEqual(rc, 1, f"Expected failure for seed={bad_seed!r}")

    def test_seed_normalization(self):
        self.assertEqual(run_regression.normalize_seed("c5c42026"), "c5c42026")
        self.assertEqual(run_regression.normalize_seed("0xDEADBEEF"), "deadbeef")
        self.assertEqual(run_regression.normalize_seed("0x1"), "00000001")

    def test_m5_command_and_dependencies(self):
        c5c = run_regression.select_suites("system_4x4_v03")[0]
        cmd = run_regression.build_compile_cmd(c5c, "tmp/tb_system_4x4_v03.vvp")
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

        sim_cmd = run_regression.build_sim_cmd("tmp/tb_system_4x4_v03.vvp", seed="c5c42026")
        self.assertEqual(sim_cmd, ["vvp", "tmp/tb_system_4x4_v03.vvp", "+SEED=c5c42026"])

    def test_nc08_missing_mandatory_suite_or_default_seed_fails(self):
        missing_suite = [s for s in run_regression.TEST_SUITES if s["id"] != "mesh_4x4_v03"]
        with self.assertRaises(run_regression.InventoryValidationError):
            run_regression.validate_inventory(suites=missing_suite, check_files=False)

        altered_seed = [dict(s) for s in run_regression.TEST_SUITES]
        for s in altered_seed:
            if s["id"] == "system_4x4_v03":
                s["seeds"] = ["c5c42026", "11223344"]  # missing deadbeef
        with self.assertRaises(run_regression.InventoryValidationError):
            run_regression.validate_inventory(suites=altered_seed, check_files=False)


class TestPositiveAndNegativeControls(unittest.TestCase):
    def _ok_proc(self, stdout="", stderr=""):
        return MagicMock(returncode=0, stdout=stdout, stderr=stderr)

    def _fail_proc(self, rc=1, stdout="[FAIL]\n", stderr="FATAL\n"):
        return MagicMock(returncode=rc, stdout=stdout, stderr=stderr)

    @patch("scripts.run_regression.subprocess.run")
    def test_positive_control_and_c5c_all_three_seeds_pass(self, mock_run):
        suite = run_regression.select_suites("system_4x4_v03")[0]
        compile_fx = _make_compile_side_effect(0)

        def _dispatch(cmd, **kwargs):
            if cmd[0] == "iverilog":
                return compile_fx(cmd, **kwargs)
            seed = cmd[2].split("=", 1)[1]
            return self._ok_proc(_valid_suite_stdout(suite, seed=seed))

        mock_run.side_effect = _dispatch
        with tempfile.TemporaryDirectory() as tmp:
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = run_regression.main(["system_4x4_v03", "--out-dir", tmp])
            self.assertEqual(rc, 0)
            out = buf.getvalue()
            self.assertIn("PARTIAL", out)
            self.assertIn("1/1 Test Suites Passed", out)
            self.assertIn("3/3 Simulation Executions Passed", out)
            for seed in ("c5c42026", "11223344", "deadbeef"):
                self.assertIn(f"seed={seed}", out)
            # Verify retained stdout/stderr logs exist
            runs = os.listdir(tmp)
            self.assertEqual(len(runs), 1)
            suite_dir = os.path.join(tmp, runs[0], "system_4x4_v03")
            self.assertTrue(os.path.isfile(os.path.join(suite_dir, "compile.stdout.log")))
            self.assertTrue(os.path.isfile(os.path.join(suite_dir, "compile.stderr.log")))
            self.assertTrue(os.path.isfile(os.path.join(suite_dir, "sim_c5c42026.stdout.log")))

    @patch("scripts.run_regression.subprocess.run")
    def test_c5c_single_seed_failure_fails_suite_and_identifies_seed(self, mock_run):
        suite = run_regression.select_suites("system_4x4_v03")[0]
        compile_fx = _make_compile_side_effect(0)

        def _dispatch(cmd, **kwargs):
            if cmd[0] == "iverilog":
                return compile_fx(cmd, **kwargs)
            seed = cmd[2].split("=", 1)[1]
            if seed == "11223344":
                return self._fail_proc(rc=1, stdout=f"Mismatch on SEED=0x{seed}\n")
            return self._ok_proc(_valid_suite_stdout(suite, seed=seed))

        mock_run.side_effect = _dispatch
        with tempfile.TemporaryDirectory() as tmp:
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = run_regression.main(["system_4x4_v03", "--out-dir", tmp])
            self.assertEqual(rc, 1)
            out = buf.getvalue()
            self.assertIn("0/1 Test Suites Passed", out)
            self.assertIn("2/3 Simulation Executions Passed", out)
            self.assertIn("SEED=11223344", out)
            self.assertIn("seed=11223344", out)

    @patch("scripts.run_regression.subprocess.run")
    def test_nc01_missing_marker_with_zero_exit_fails(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        mock_run.return_value = self._ok_proc("tb_tx_pkt_buffer Complete: Total=10, Pass=10, Fail=0\n")
        res = run_regression.run_single_sim("dummy.vvp", suite=suite)
        self.assertEqual(res["status"], "FAILED")
        self.assertTrue(any("missing_anchored_pass_marker" in r for r in res["reasons"]))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc02_zero_exit_valid_marker_plus_unexpected_rtl_error_fails(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        out = _valid_suite_stdout(suite) + "ERROR: unexpected protocol fault\n"
        mock_run.return_value = self._ok_proc(out)
        res = run_regression.run_single_sim("dummy.vvp", suite=suite)
        self.assertEqual(res["status"], "FAILED")
        self.assertTrue(any("runtime_error_prefix_stdout" in r for r in res["reasons"]))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc03_nonzero_exit_with_valid_marker_fails(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        mock_run.return_value = MagicMock(returncode=2, stdout=_valid_suite_stdout(suite), stderr="")
        res = run_regression.run_single_sim("dummy.vvp", suite=suite)
        self.assertEqual(res["status"], "FAILED")
        self.assertTrue(any("nonzero_exit_code(2)" in r for r in res["reasons"]))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc04_nonzero_exit_without_marker_fails(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        mock_run.return_value = MagicMock(returncode=1, stdout="aborted\n", stderr="")
        res = run_regression.run_single_sim("dummy.vvp", suite=suite)
        self.assertEqual(res["status"], "FAILED")
        self.assertTrue(any("nonzero_exit_code" in r for r in res["reasons"]))
        self.assertTrue(any("missing_anchored_pass_marker" in r for r in res["reasons"]))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc05_simulation_timeout_decodes_bytes_and_str(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        mock_run.side_effect = subprocess.TimeoutExpired(
            cmd=["vvp"], timeout=5, output=b"partial stdout bytes\n", stderr=b"partial stderr bytes\n"
        )
        with tempfile.TemporaryDirectory() as tmp:
            res = run_regression.run_single_sim("dummy.vvp", sim_timeout=5, suite=suite, log_dir=tmp)
            self.assertEqual(res["status"], "TIMEOUT")
            self.assertIn("partial stdout bytes", res["stdout"])
            self.assertIn("partial stderr bytes", res["stderr"])
            self.assertTrue(os.path.isfile(os.path.join(tmp, "sim.stdout.log")))
            self.assertTrue(os.path.isfile(os.path.join(tmp, "sim.stderr.log")))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc06_compile_failure_never_runs_stale_vvp(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        with tempfile.TemporaryDirectory() as tmp:
            suite_dir = os.path.join(tmp, suite["id"])
            os.makedirs(suite_dir, exist_ok=True)
            stale_vvp = os.path.join(suite_dir, f"{suite['top']}.vvp")
            with open(stale_vvp, "w", encoding="utf-8") as f:
                f.write("stale binary")
            mock_run.return_value = self._fail_proc(rc=2, stdout="", stderr="syntax error")
            res = run_regression.run_test(suite, work_dir=tmp)
            self.assertEqual(res["status"], "COMPILATION_FAILED")
            self.assertEqual(mock_run.call_count, 1)  # vvp was never invoked
            self.assertFalse(os.path.exists(stale_vvp))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc07_missing_compiler_and_simulator_propagate_nonzero(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        with tempfile.TemporaryDirectory() as tmp:
            mock_run.side_effect = FileNotFoundError("iverilog not found")
            res = run_regression.run_test(suite, work_dir=tmp)
            self.assertEqual(res["status"], "EXECUTION_ERROR")

            compile_fx = _make_compile_side_effect(0)

            def _sim_missing(cmd, **kwargs):
                if cmd[0] == "iverilog":
                    return compile_fx(cmd, **kwargs)
                raise FileNotFoundError("vvp not found")

            mock_run.side_effect = _sim_missing
            res2 = run_regression.run_test(suite, work_dir=tmp)
            self.assertEqual(res2["status"], "EXECUTION_ERROR")

    @patch("scripts.run_regression.subprocess.run")
    def test_nc09_stale_vvp_rejected(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        with tempfile.TemporaryDirectory() as tmp:
            def _stale_compile(cmd, **_kwargs):
                vvp_path = cmd[cmd.index("-o") + 1]
                with open(vvp_path, "w", encoding="utf-8") as f:
                    f.write("stale")
                past = time.time() - 120.0
                os.utime(vvp_path, (past, past))
                return self._ok_proc("")

            mock_run.side_effect = _stale_compile
            res = run_regression.run_test(suite, work_dir=tmp)
            self.assertEqual(res["status"], "STALE_ARTIFACT")
            self.assertEqual(mock_run.call_count, 1)

    @patch("scripts.run_regression.subprocess.run")
    def test_nc10_wrong_identity_prefix_or_seed_fails(self, mock_run):
        suite = run_regression.select_suites("system_4x4_v03")[0]
        wrong_seed_out = _valid_suite_stdout(suite, seed="deadbeef")
        mock_run.return_value = self._ok_proc(wrong_seed_out)
        res = run_regression.run_single_sim("dummy.vvp", seed="c5c42026", suite=suite)
        self.assertEqual(res["status"], "FAILED")
        self.assertTrue(any("identity_seed_mismatch" in r for r in res["reasons"]))

        wrong_prefix_out = _valid_suite_stdout(suite, seed="c5c42026").replace(
            "tb_system_4x4_v03 Complete:", "tb_other_module Complete:"
        )
        mock_run.return_value = self._ok_proc(wrong_prefix_out)
        res2 = run_regression.run_single_sim("dummy.vvp", seed="c5c42026", suite=suite)
        self.assertEqual(res2["status"], "FAILED")
        self.assertTrue(any("identity_summary_prefix_mismatch" in r for r in res2["reasons"]))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc12_and_nc13_scoped_expected_diagnostic_contract(self, mock_run):
        fi = run_regression.select_suites("scoreboard_fault_injection")[0]
        # Exact 5 expected detections -> PASS (NC12 unit check)
        mock_run.return_value = self._ok_proc(_valid_suite_stdout(fi))
        res_ok = run_regression.run_single_sim("dummy.vvp", suite=fi)
        self.assertEqual(res_ok["status"], "PASSED", res_ok["reasons"])

        # Missing 1 expected detection -> FAIL (NC13)
        missing_out = _valid_suite_stdout(fi).replace(
            "[SCOREBOARD DETECT] Duplicate packet detected! pkt_id=1\n", ""
        )
        mock_run.return_value = self._ok_proc(missing_out)
        res_miss = run_regression.run_single_sim("dummy.vvp", suite=fi)
        self.assertEqual(res_miss["status"], "FAILED")

        # Extra unexpected detection -> FAIL (NC13)
        extra_out = _valid_suite_stdout(fi) + "[SCOREBOARD DETECT] Unexpected extra fault!\n"
        mock_run.return_value = self._ok_proc(extra_out)
        res_extra = run_regression.run_single_sim("dummy.vvp", suite=fi)
        self.assertEqual(res_extra["status"], "FAILED")

        # Expected detection misplaced on stderr -> FAIL (NC13)
        misplaced_out = _valid_suite_stdout(fi).replace(
            "[SCOREBOARD DETECT] Duplicate packet detected! pkt_id=1\n", ""
        )
        mock_run.return_value = self._ok_proc(
            misplaced_out, stderr="[SCOREBOARD DETECT] Duplicate packet detected! pkt_id=1\n"
        )
        res_stderr = run_regression.run_single_sim("dummy.vvp", suite=fi)
        self.assertEqual(res_stderr["status"], "FAILED")

    @patch("scripts.run_regression.subprocess.run")
    def test_nc14_unexpected_runtime_error_only_on_stderr_fails(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        mock_run.return_value = self._ok_proc(_valid_suite_stdout(suite), stderr="ERROR: fatal assertion on stderr\n")
        res = run_regression.run_single_sim("dummy.vvp", suite=suite)
        self.assertEqual(res["status"], "FAILED")
        self.assertTrue(any("_stderr" in r for r in res["reasons"]))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc15_compile_timeout_retains_partial_output(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        mock_run.side_effect = subprocess.TimeoutExpired(
            cmd=["iverilog"], timeout=3, output=b"comp partial out\n", stderr=b"comp partial err\n"
        )
        with tempfile.TemporaryDirectory() as tmp:
            res = run_regression.run_test(suite, compile_timeout=3, work_dir=tmp)
            self.assertEqual(res["status"], "COMPILATION_TIMEOUT")
            self.assertIn("comp partial out", res["log"])
            self.assertIn("comp partial err", res["log"])
            self.assertTrue(os.path.isfile(res["compile_stdout_log"]))
            self.assertTrue(os.path.isfile(res["compile_stderr_log"]))

    @patch("scripts.run_regression.subprocess.run")
    def test_nc16_concurrent_runs_produce_isolated_workspaces(self, mock_run):
        suite = run_regression.select_suites("tx_pkt_buffer")[0]
        compile_fx = _make_compile_side_effect(0)

        def _dispatch(cmd, **kwargs):
            if cmd[0] == "iverilog":
                return compile_fx(cmd, **kwargs)
            return self._ok_proc(_valid_suite_stdout(suite))

        mock_run.side_effect = _dispatch
        with tempfile.TemporaryDirectory() as tmp:
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                f1 = pool.submit(run_regression.main, ["tx_pkt_buffer", "--out-dir", tmp])
                f2 = pool.submit(run_regression.main, ["tx_pkt_buffer", "--out-dir", tmp])
                self.assertEqual(f1.result(), 0)
                self.assertEqual(f2.result(), 0)
            run_dirs = sorted(os.listdir(tmp))
            self.assertEqual(len(run_dirs), 2)
            self.assertNotEqual(run_dirs[0], run_dirs[1])
            for rd in run_dirs:
                self.assertTrue(os.path.isfile(os.path.join(tmp, rd, "regression_summary.json")))

    def test_live_subprocess_nc02_nc10_nc12_nc14(self):
        """Real subprocess/HDL evidence for Positive, NC02, NC10, NC12, and NC14."""
        if not _has_icarus():
            self.skipTest("Icarus Verilog toolchain not available")

        with tempfile.TemporaryDirectory() as tmp:
            # Live NC12: actual tb_scoreboard_fault_injection simulation passes exact 5-detection contract
            fi = run_regression.select_suites("scoreboard_fault_injection")[0]
            res_fi = run_regression.run_test(fi, work_dir=tmp)
            self.assertEqual(res_fi["status"], "PASSED", res_fi["log"])

            # Live NC02: real compiled SV emitting valid pass marker + unexpected ERROR: line with exit 0
            sv_nc02 = os.path.join(tmp, "tb_nc02.sv")
            with open(sv_nc02, "w", encoding="utf-8") as f:
                f.write(
                    """module tb_nc02;
                        initial begin
                            $display(" tb_nc02 Complete: Total=1, Pass=1, Fail=0");
                            $display("ERROR: simulated unexpected RTL error");
                            $display("[ALL TESTS PASSED]");
                            $finish(0);
                        end
                    endmodule
                    """
                )
            s_nc02 = {"id": "nc02", "top": "tb_nc02", "sources": [sv_nc02]}
            res_nc02 = run_regression.run_test(s_nc02, work_dir=tmp)
            self.assertEqual(res_nc02["status"], "FAILED")
            self.assertTrue(any("runtime_error_prefix_stdout" in r for r in res_nc02["executions"][0]["reasons"]))

            # Live NC10: real compiled SV printing wrong summary prefix (wrong identity)
            sv_nc10 = os.path.join(tmp, "tb_nc10.sv")
            with open(sv_nc10, "w", encoding="utf-8") as f:
                f.write(
                    """module tb_nc10;
                        initial begin
                            $display(" tb_wrong_top Complete: Total=1, Pass=1, Fail=0");
                            $display("[ALL TESTS PASSED]");
                            $finish(0);
                        end
                    endmodule
                    """
                )
            s_nc10 = {"id": "nc10", "top": "tb_nc10", "sources": [sv_nc10]}
            res_nc10 = run_regression.run_test(s_nc10, work_dir=tmp)
            self.assertEqual(res_nc10["status"], "FAILED")
            self.assertTrue(any("identity_summary_prefix_mismatch" in r for r in res_nc10["executions"][0]["reasons"]))

            # Live NC14: real subprocess writing valid stdout + runtime ERROR only on stderr with exit 0
            py_nc14 = os.path.join(tmp, "fake_vvp_stderr.py")
            with open(py_nc14, "w", encoding="utf-8") as f:
                f.write(
                    "import sys\n"
                    "print(' tb_nc14 Complete: Total=1, Pass=1, Fail=0')\n"
                    "print('[ALL TESTS PASSED]')\n"
                    "print('ERROR: real stderr diagnostic', file=sys.stderr)\n"
                )
            s_nc14 = {"id": "nc14", "top": "tb_nc14", "sources": []}
            with patch("scripts.run_regression.build_sim_cmd", return_value=[sys.executable, py_nc14]):
                res_nc14 = run_regression.run_single_sim("ignored.vvp", suite=s_nc14, log_dir=tmp)
            self.assertEqual(res_nc14["status"], "FAILED")
            self.assertTrue(any("_stderr" in r for r in res_nc14["reasons"]))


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
