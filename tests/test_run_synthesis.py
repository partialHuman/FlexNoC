#!/usr/bin/env python3
"""
Unit tests for scripts/run_synthesis.py.
Covers target registry, deferred Yosys script construction, width-aware
hierarchical register-bit accounting (Cases A-H), structured stat/netlist
validation, stale artifact cleanup, workspace isolation (NC11/NC16),
and failure propagation. Every writing test uses TemporaryDirectory().
"""

import concurrent.futures
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest.mock import MagicMock, patch

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if REPO_ROOT not in sys.path:
    sys.path.insert(0, REPO_ROOT)

from scripts import run_synthesis


def _make_stat_json(num_cells, cells_by_type, num_memories=0, num_memory_bits=0):
    return {
        "design": {
            "num_cells": num_cells,
            "num_submodules": 0,
            "num_wires": 10,
            "num_wire_bits": 64,
            "num_memories": num_memories,
            "num_memory_bits": num_memory_bits,
            "num_cells_by_type": cells_by_type,
        }
    }


class TestSynthesisRegistryAndScript(unittest.TestCase):
    def test_legacy_and_m5_targets_registered(self):
        names = [t["name"] for t in run_synthesis.SYNTH_TARGETS]
        for req in [
            "input_fifo",
            "round_robin_arbiter",
            "flexnoc_router",
            "mesh_2x2",
            "mesh_4x4",
            "tx_pkt_buffer",
            "tx_skid_buffer",
            "flexnoc_ni",
            "mesh_ni_top_2x2",
            "mesh_ni_top_4x4",
            "mesh_ni_top_3x2",
        ]:
            self.assertIn(req, names)
        self.assertEqual(len(run_synthesis.SYNTH_TARGETS), 11)

    def test_select_targets_and_invalid_cli(self):
        self.assertEqual(len(run_synthesis.select_targets("all")), 11)
        self.assertEqual(len(run_synthesis.select_targets("legacy")), 5)
        self.assertEqual(len(run_synthesis.select_targets("m5")), 6)
        self.assertEqual([t["name"] for t in run_synthesis.select_targets("flexnoc_ni")], ["flexnoc_ni"])
        self.assertEqual(run_synthesis.select_targets("does_not_exist"), [])

        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = run_synthesis.main(["does_not_exist"])
        self.assertEqual(rc, 1)
        self.assertIn("Unknown synthesis target", buf.getvalue())

    def test_yosys_script_uses_deferred_elaboration_and_json_exports(self):
        tgt = run_synthesis.select_targets("mesh_ni_top_4x4")[0]
        script = run_synthesis.build_yosys_script(
            tgt, "tmp/synth_mesh_ni_top_4x4_stat.json", "tmp/synth_mesh_ni_top_4x4_netlist.json"
        )
        self.assertIn("read_verilog -sv -defer -Irtl/common rtl/arbitration/output_reservation_controller.sv", script)
        self.assertIn("read_verilog -sv -defer -Irtl/common rtl/ni/flexnoc_ni.sv", script)
        self.assertIn("read_verilog -sv -defer -Irtl/common rtl/network/mesh_ni_top.sv", script)
        self.assertIn("hierarchy -check -top mesh_ni_top -chparam MESH_WIDTH 4 -chparam MESH_HEIGHT 4", script)
        self.assertIn("check -assert", script)
        self.assertIn("tee -q -o tmp/synth_mesh_ni_top_4x4_stat.json stat -json", script)
        self.assertIn("write_json tmp/synth_mesh_ni_top_4x4_netlist.json", script)


class TestRegisterWidthAndHierarchyAccounting(unittest.TestCase):
    def test_case_a_and_h_multibit_and_binary_width_encoding(self):
        netlist = {
            "modules": {
                "top": {
                    "cells": {
                        "r8": {"type": "$dff", "parameters": {"WIDTH": "00000000000000000000000000001000"}},
                        "r16": {"type": "$dffe", "parameters": {"WIDTH": "32'00000000000000000000000000010000"}},
                        "r32": {"type": "$adffe", "parameters": {"WIDTH": "00000000000000000000000000100000"}},
                    }
                }
            }
        }
        res = run_synthesis.count_hierarchy_registers(netlist, "top")
        self.assertEqual(res["sequential_instances"], 3)
        self.assertEqual(res["register_bits"], 56)

    def test_case_b_and_c_repeated_and_nested_hierarchy(self):
        netlist = {
            "modules": {
                "leaf": {
                    "cells": {
                        "reg_a": {"type": "$adff", "parameters": {"WIDTH": "00000000000000000000000000000100"}},
                    }
                },
                "mid": {
                    "cells": {
                        "u0": {"type": "leaf", "parameters": {}},
                        "u1": {"type": "leaf", "parameters": {}},
                        "m_reg": {"type": "$sdffe", "parameters": {"WIDTH": "00000000000000000000000000000011"}},
                    }
                },
                "top": {
                    "cells": {
                        "m0": {"type": "mid", "parameters": {}},
                        "m1": {"type": "mid", "parameters": {}},
                        "t_reg": {"type": "$sdff", "parameters": {"WIDTH": "00000000000000000000000000000001"}},
                    }
                },
            }
        }
        res = run_synthesis.count_hierarchy_registers(netlist, "top")
        self.assertEqual(res["sequential_instances"], 7)
        self.assertEqual(res["register_bits"], 23)

    def test_case_d_and_f_seq_variants_and_combinational_exclusion(self):
        netlist = {
            "modules": {
                "top": {
                    "cells": {
                        "c1": {"type": "$dff", "parameters": {"WIDTH": "0001"}},
                        "c2": {"type": "$dffe", "parameters": {"WIDTH": "0010"}},
                        "c3": {"type": "$adff", "parameters": {"WIDTH": "0011"}},
                        "c4": {"type": "$adffe", "parameters": {"WIDTH": "0100"}},
                        "c5": {"type": "$sdff", "parameters": {"WIDTH": "0101"}},
                        "c6": {"type": "$sdffe", "parameters": {"WIDTH": "0110"}},
                        "m1": {"type": "$mux", "parameters": {"WIDTH": "100000"}},
                        "a1": {"type": "$add", "parameters": {"WIDTH": "100000"}},
                    }
                }
            }
        }
        res = run_synthesis.count_hierarchy_registers(netlist, "top")
        self.assertEqual(res["sequential_instances"], 6)
        self.assertEqual(res["register_bits"], 21)

    def test_case_e_malformed_width_raises_parse_error(self):
        bad_netlist = {"modules": {"top": {"cells": {"r_bad": {"type": "$dffe", "parameters": {}}}}}}
        with self.assertRaises(run_synthesis.SynthesisParseError):
            run_synthesis.count_hierarchy_registers(bad_netlist, "top")
        with self.assertRaises(run_synthesis.SynthesisParseError):
            run_synthesis.decode_yosys_param_int("0000")
        with self.assertRaises(run_synthesis.SynthesisParseError):
            run_synthesis.decode_yosys_param_int("invalid")

    def test_case_g_abstract_memory_not_added_to_register_bits(self):
        with tempfile.TemporaryDirectory() as tmp:
            stat_p = os.path.join(tmp, "stat.json")
            net_p = os.path.join(tmp, "net.json")
            with open(stat_p, "w", encoding="utf-8") as f:
                json.dump(_make_stat_json(2, {"$dffe": 1, "$mem_v2": 1}, num_memories=1, num_memory_bits=512), f)
            with open(net_p, "w", encoding="utf-8") as f:
                json.dump(
                    {
                        "modules": {
                            "top": {
                                "cells": {
                                    "ctrl": {"type": "$dffe", "parameters": {"WIDTH": "0100"}},
                                    "mem0": {"type": "$mem_v2", "parameters": {}},
                                }
                            }
                        }
                    },
                    f,
                )
            parsed = run_synthesis.parse_yosys_outputs(stat_p, net_p, "top")
            self.assertEqual(parsed["register_bits"], 4)
            self.assertEqual(parsed["num_memories"], 1)
            self.assertEqual(parsed["num_memory_bits"], 512)


class TestSynthesisFailureAndIsolation(unittest.TestCase):
    @patch("scripts.run_synthesis.find_yosys", return_value="yosys")
    @patch("scripts.run_synthesis.subprocess.run")
    def test_stale_artifacts_removed_before_failed_run(self, mock_run, _mock_find):
        with tempfile.TemporaryDirectory() as tmp:
            stat_p = os.path.join(tmp, "synth_tx_skid_buffer_stat.json")
            net_p = os.path.join(tmp, "synth_tx_skid_buffer_netlist.json")
            with open(stat_p, "w", encoding="utf-8") as f:
                json.dump(_make_stat_json(1, {"$dffe": 1}), f)
            with open(net_p, "w", encoding="utf-8") as f:
                json.dump({"modules": {"tx_skid_buffer": {"cells": {"r": {"type": "$dffe", "parameters": {"WIDTH": "01"}}}}}}, f)

            mock_run.return_value = MagicMock(returncode=1, stdout="", stderr="ERROR: Hierarchy check failed")
            tgt = run_synthesis.select_targets("tx_skid_buffer")[0]
            res = run_synthesis.synth_target(tgt, results_dir=tmp)
            self.assertIn("error", res)
            self.assertFalse(os.path.exists(stat_p))
            self.assertFalse(os.path.exists(net_p))

    @patch("scripts.run_synthesis.find_yosys", return_value=None)
    def test_missing_yosys_returns_nonzero(self, _mock_find):
        with tempfile.TemporaryDirectory() as tmp:
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = run_synthesis.main(["tx_skid_buffer", "--out-dir", tmp])
            self.assertEqual(rc, 1)

    @patch("scripts.run_synthesis.find_yosys", return_value="yosys")
    @patch("scripts.run_synthesis.subprocess.run", side_effect=subprocess.TimeoutExpired(cmd=["yosys"], timeout=5))
    def test_timeout_returns_nonzero_and_preserves_fixture_nc11(self, _mock_run, _mock_find):
        with tempfile.TemporaryDirectory() as tmp:
            fixture_path = os.path.join(tmp, "synthesis_summary.json")
            original_payload = {"sentinel": "preexisting-fixture", "targets_passed": 11}
            with open(fixture_path, "w", encoding="utf-8") as f:
                json.dump(original_payload, f)
            with open(fixture_path, "rb") as f:
                original_bytes = f.read()

            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = run_synthesis.main(["tx_skid_buffer", "--out-dir", tmp])
            self.assertEqual(rc, 1)
            self.assertIn("timed out", buf.getvalue())
            # NC11: preexisting fixture in populated dir MUST remain untouched byte-for-byte
            with open(fixture_path, "rb") as f:
                self.assertEqual(f.read(), original_bytes)

    def test_malformed_json_and_latch_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            stat_p = os.path.join(tmp, "stat.json")
            net_p = os.path.join(tmp, "net.json")
            with open(stat_p, "w", encoding="utf-8") as f:
                f.write("{bad json")
            with open(net_p, "w", encoding="utf-8") as f:
                f.write("{}")
            with self.assertRaises(run_synthesis.SynthesisParseError):
                run_synthesis.parse_yosys_outputs(stat_p, net_p, "top")

            with open(stat_p, "w", encoding="utf-8") as f:
                json.dump(_make_stat_json(1, {"$dlatch": 1}), f)
            with open(net_p, "w", encoding="utf-8") as f:
                json.dump({"modules": {"top": {"cells": {"l0": {"type": "$dlatch", "parameters": {}}}}}}, f)
            with self.assertRaises(run_synthesis.SynthesisParseError):
                run_synthesis.parse_yosys_outputs(stat_p, net_p, "top")

    def test_default_workspace_isolates_from_repo_results(self):
        args = run_synthesis.parse_args([])
        self.assertIsNone(args.out_dir)
        ws = run_synthesis.create_run_workspace(None)
        try:
            self.assertFalse(os.path.abspath(ws).startswith(os.path.join(REPO_ROOT, "results")))
        finally:
            if os.path.isdir(ws):
                os.rmdir(ws)

    @patch("scripts.run_synthesis.find_yosys", return_value="yosys")
    @patch("scripts.run_synthesis.subprocess.run")
    def test_out_dir_writes_isolated_summary_without_touching_legacy_path(self, mock_run, _mock_find):
        with tempfile.TemporaryDirectory() as tmp:
            def _fake_run(cmd, **_kwargs):
                if "-V" in cmd:
                    return MagicMock(returncode=0, stdout="Yosys 0.70+219\n", stderr="")
                script_p = cmd[cmd.index("-s") + 1]
                run_dir = os.path.dirname(script_p)
                with open(os.path.join(run_dir, "synth_tx_skid_buffer_stat.json"), "w", encoding="utf-8") as f:
                    json.dump(_make_stat_json(23, {"$adffe": 3, "$dffe": 2}), f)
                with open(os.path.join(run_dir, "synth_tx_skid_buffer_netlist.json"), "w", encoding="utf-8") as f:
                    json.dump(
                        {
                            "modules": {
                                "tx_skid_buffer": {
                                    "cells": {
                                        "r0": {"type": "$dffe", "parameters": {"WIDTH": "00100000"}},
                                        "r1": {"type": "$dffe", "parameters": {"WIDTH": "00100000"}},
                                        "r2": {"type": "$adffe", "parameters": {"WIDTH": "00000001"}},
                                        "r3": {"type": "$adffe", "parameters": {"WIDTH": "00000001"}},
                                        "r4": {"type": "$adffe", "parameters": {"WIDTH": "00000010"}},
                                    }
                                }
                            }
                        },
                        f,
                    )
                return MagicMock(returncode=0, stdout="", stderr="")

            mock_run.side_effect = _fake_run
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = run_synthesis.main(["tx_skid_buffer", "--out-dir", tmp])
            self.assertEqual(rc, 0)
            summary_p = os.path.join(tmp, "synthesis_summary.json")
            self.assertTrue(os.path.isfile(summary_p))
            with open(summary_p, encoding="utf-8") as f:
                data = json.load(f)
            self.assertEqual(data["yosys_version"], "Yosys 0.70+219")
            self.assertEqual(data["targets_passed"], 1)
            self.assertEqual(data["results"][0]["register_bits"], 68)

            # NC16: concurrent repeated run against populated tmp creates isolated child run dirs
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                f1 = pool.submit(run_synthesis.main, ["tx_skid_buffer", "--out-dir", tmp])
                f2 = pool.submit(run_synthesis.main, ["tx_skid_buffer", "--out-dir", tmp])
                self.assertEqual(f1.result(), 0)
                self.assertEqual(f2.result(), 0)
            child_runs = [d for d in os.listdir(tmp) if d.startswith("run_") and os.path.isdir(os.path.join(tmp, d))]
            self.assertEqual(len(child_runs), 2)
            for cr in child_runs:
                self.assertTrue(os.path.isfile(os.path.join(tmp, cr, "synthesis_summary.json")))

    def test_setup_env_uses_os_pathsep_and_respects_platform(self):
        with patch.object(run_synthesis.os, "name", "posix"), patch.object(run_synthesis.os, "pathsep", ":"), patch.dict(
            os.environ, {"PATH": "/usr/bin"}, clear=True
        ):
            run_synthesis.setup_env()
            self.assertEqual(os.environ["PATH"], "/usr/bin")

        with patch.object(run_synthesis.os, "name", "nt"), patch.object(run_synthesis.os, "pathsep", ";"), patch.object(
            run_synthesis.os.path, "isdir", return_value=True
        ), patch.dict(os.environ, {"PATH": "C:\\Windows"}, clear=True):
            run_synthesis.setup_env()
            parts = os.environ["PATH"].split(os.pathsep)
            self.assertEqual(parts[-1], "C:\\Windows")
            self.assertEqual(len(parts), 3)


if __name__ == "__main__":
    unittest.main()
