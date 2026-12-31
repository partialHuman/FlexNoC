#!/usr/bin/env python3
"""
Full Automated Regression Test Suite for FlexNoC
Executes all mandatory legacy, v0.3.0 core, and M5 NI+Mesh integration testbenches
with independent inventory validation, strict 13-condition execution classification,
deterministic multi-seed orchestration, complete stdout/stderr retention, and
unique per-run workspace isolation.
"""

import argparse
from datetime import datetime, timezone
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import uuid
from typing import Dict, List, Optional, Pattern, Tuple

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))

DEFAULT_C5C_SEEDS = ["c5c42026", "11223344", "deadbeef"]
DEFAULT_COMPILE_TIMEOUT = 60
DEFAULT_SIM_TIMEOUT = 60
FRESHNESS_TOLERANCE_SEC = 2.0

NI_RTL_SOURCES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
]

ROUTER_V03_RTL_SOURCES = [
    "rtl/common/flexnoc_pkg.sv",
    "rtl/fifo/input_fifo.sv",
    "rtl/routing/route_compute.sv",
    "rtl/arbitration/round_robin_arbiter.sv",
    "rtl/arbitration/output_reservation_controller.sv",
    "rtl/router/ingress_port_controller.sv",
    "rtl/switch/crossbar_switch.sv",
    "rtl/router/flexnoc_router.sv",
]

MESH_V03_CORE_RTL_SOURCES = ROUTER_V03_RTL_SOURCES + [
    "rtl/network/mesh_top.sv",
]

MESH_V03_RTL_SOURCES = MESH_V03_CORE_RTL_SOURCES + [
    "rtl/ni/tx_pkt_buffer.sv",
    "rtl/ni/tx_skid_buffer.sv",
    "rtl/ni/flexnoc_ni.sv",
    "rtl/network/mesh_ni_top.sv",
]

# Scoped expected diagnostic contract for tb_scoreboard_fault_injection.sv.
# Each entry declares (suite, scenario, phase, category, pattern, expected_count, expected_outcome).
SCOREBOARD_FI_EXPECTED_DIAGNOSTICS = [
    {
        "suite": "scoreboard_fault_injection",
        "scenario": "Fault 1: corrupted payload",
        "phase": "simulation",
        "category": "expected_scoreboard_detect",
        "pattern": r"^\[SCOREBOARD DETECT\] Payload mismatch! Expected 0x1234, Got 0x1235$",
        "expected_count": 1,
        "expected_outcome": "detected",
    },
    {
        "suite": "scoreboard_fault_injection",
        "scenario": "Fault 2: misrouted packet",
        "phase": "simulation",
        "category": "expected_scoreboard_detect",
        "pattern": r"^\[SCOREBOARD DETECT\] Packet delivered to wrong node! target=\(1,1\) arrived at node 2$",
        "expected_count": 1,
        "expected_outcome": "detected",
    },
    {
        "suite": "scoreboard_fault_injection",
        "scenario": "Fault 3: unexpected arrival of Fault 2 packet at Node 3",
        "phase": "simulation",
        "category": "expected_scoreboard_detect",
        "pattern": r"^\[SCOREBOARD DETECT\] Unexpected packet received at node 3! pkt_id=2$",
        "expected_count": 1,
        "expected_outcome": "detected",
    },
    {
        "suite": "scoreboard_fault_injection",
        "scenario": "Fault 3: missing packet timeout",
        "phase": "simulation",
        "category": "expected_scoreboard_detect",
        "pattern": r"^\[SCOREBOARD DETECT\] Missing packet timeout detected! Packet not received\.$",
        "expected_count": 1,
        "expected_outcome": "detected",
    },
    {
        "suite": "scoreboard_fault_injection",
        "scenario": "Fault 4: duplicate packet",
        "phase": "simulation",
        "category": "expected_scoreboard_detect",
        "pattern": r"^\[SCOREBOARD DETECT\] Duplicate packet detected! pkt_id=1$",
        "expected_count": 1,
        "expected_outcome": "detected",
    },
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
        "summary_prefix": "Scoreboard Fault-Injection",
        "expected_diagnostics": SCOREBOARD_FI_EXPECTED_DIAGNOSTICS,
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
    {
        "id": "pkg_framing",
        "name": "Unit: pkg_framing (v0.3 core)",
        "category": "unit",
        "group": "v03_core",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "tb/unit/tb_pkg_framing.sv",
        ],
        "top": "tb_pkg_framing",
    },
    {
        "id": "output_reservation_controller",
        "name": "Unit: output_reservation_controller (v0.3 core)",
        "category": "unit",
        "group": "v03_core",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/arbitration/output_reservation_controller.sv",
            "tb/unit/tb_output_reservation_controller.sv",
        ],
        "top": "tb_output_reservation_controller",
        "summary_prefix": "tb_output_reservation_ctrl",
    },
    {
        "id": "ingress_port_controller",
        "name": "Unit: ingress_port_controller (v0.3 core)",
        "category": "unit",
        "group": "v03_core",
        "sources": [
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/router/ingress_port_controller.sv",
            "tb/unit/tb_ingress_port_controller.sv",
        ],
        "top": "tb_ingress_port_controller",
    },
    {
        "id": "router_v03",
        "name": "Router: router_v03 (v0.3 core)",
        "category": "router",
        "group": "v03_core",
        "sources": ROUTER_V03_RTL_SOURCES + ["tb/router/tb_router_v03.sv"],
        "top": "tb_router_v03",
        "pass_marker_pattern": r"^\[ALL TESTS PASSED\] 20/20 Scenarios Verified Cleanly\.$",
    },
    {
        "id": "mesh_2x2_v03",
        "name": "Mesh: 2x2 Multi-Flit (v0.3 core)",
        "category": "mesh",
        "group": "v03_core",
        "sources": MESH_V03_CORE_RTL_SOURCES + ["tb/mesh/tb_mesh_2x2_v03.sv"],
        "top": "tb_mesh_2x2_v03",
        "pass_marker_pattern": r"^\[ALL TESTS PASSED\] 2x2 Mesh Multi-Flit Wormhole Verified\.$",
    },
    {
        "id": "mesh_4x4_v03",
        "name": "Mesh: 4x4 Multi-Flit (v0.3 core)",
        "category": "mesh",
        "group": "v03_core",
        "sources": MESH_V03_CORE_RTL_SOURCES + ["tb/mesh/tb_mesh_4x4_v03.sv"],
        "top": "tb_mesh_4x4_v03",
        "pass_marker_pattern": r"^\[ALL TESTS PASSED\] 4x4 Mesh Multi-Flit Wormhole Verified\.$",
    },
]

# Independent mandatory inventory specification (NOT derived from TEST_SUITES).
MANDATORY_SUITE_INVENTORY: Tuple[Dict, ...] = (
    {
        "id": "input_fifo",
        "category": "unit",
        "group": "legacy",
        "top": "tb_input_fifo",
        "tb": "tb/unit/tb_input_fifo.sv",
        "sources": ("rtl/fifo/input_fifo.sv", "tb/unit/tb_input_fifo.sv"),
        "seeds": None,
    },
    {
        "id": "route_compute",
        "category": "unit",
        "group": "legacy",
        "top": "tb_route_compute",
        "tb": "tb/unit/tb_route_compute.sv",
        "sources": ("rtl/common/flexnoc_pkg.sv", "rtl/routing/route_compute.sv", "tb/unit/tb_route_compute.sv"),
        "seeds": None,
    },
    {
        "id": "round_robin_arbiter",
        "category": "unit",
        "group": "legacy",
        "top": "tb_round_robin_arbiter",
        "tb": "tb/unit/tb_round_robin_arbiter.sv",
        "sources": ("rtl/arbitration/round_robin_arbiter.sv", "tb/unit/tb_round_robin_arbiter.sv"),
        "seeds": None,
    },
    {
        "id": "crossbar_switch",
        "category": "unit",
        "group": "legacy",
        "top": "tb_crossbar_switch",
        "tb": "tb/unit/tb_crossbar_switch.sv",
        "sources": ("rtl/switch/crossbar_switch.sv", "tb/unit/tb_crossbar_switch.sv"),
        "seeds": None,
    },
    {
        "id": "flexnoc_router",
        "category": "router",
        "group": "legacy",
        "top": "tb_flexnoc_router",
        "tb": "tb/router/tb_flexnoc_router.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "tb/router/tb_flexnoc_router.sv",
        ),
        "seeds": None,
    },
    {
        "id": "mesh_2x2",
        "category": "mesh",
        "group": "legacy",
        "top": "tb_mesh_2x2",
        "tb": "tb/mesh/tb_mesh_2x2.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/mesh/tb_mesh_2x2.sv",
        ),
        "seeds": None,
    },
    {
        "id": "mesh_4x4",
        "category": "mesh",
        "group": "legacy",
        "top": "tb_mesh_4x4",
        "tb": "tb/mesh/tb_mesh_4x4.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/mesh/tb_mesh_4x4.sv",
        ),
        "seeds": None,
    },
    {
        "id": "scoreboard_fault_injection",
        "category": "unit",
        "group": "legacy",
        "top": "tb_scoreboard_fault_injection",
        "tb": "tb/unit/tb_scoreboard_fault_injection.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/unit/tb_scoreboard_fault_injection.sv",
        ),
        "seeds": None,
    },
    {
        "id": "tx_pkt_buffer",
        "category": "unit",
        "group": "m5",
        "top": "tb_tx_pkt_buffer",
        "tb": "tb/unit/tb_tx_pkt_buffer.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/ni/tx_pkt_buffer.sv",
            "tb/unit/tb_tx_pkt_buffer.sv",
        ),
        "seeds": None,
    },
    {
        "id": "tx_skid_buffer",
        "category": "unit",
        "group": "m5",
        "top": "tb_tx_skid_buffer",
        "tb": "tb/unit/tb_tx_skid_buffer.sv",
        "sources": (
            "rtl/ni/tx_skid_buffer.sv",
            "tb/unit/tb_tx_skid_buffer.sv",
        ),
        "seeds": None,
    },
    {
        "id": "flexnoc_ni_tx",
        "category": "unit",
        "group": "m5",
        "top": "tb_flexnoc_ni_tx",
        "tb": "tb/unit/tb_flexnoc_ni_tx.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/ni/tx_pkt_buffer.sv",
            "rtl/ni/tx_skid_buffer.sv",
            "rtl/ni/flexnoc_ni.sv",
            "tb/unit/tb_flexnoc_ni_tx.sv",
        ),
        "seeds": None,
    },
    {
        "id": "flexnoc_ni_rx",
        "category": "unit",
        "group": "m5",
        "top": "tb_flexnoc_ni_rx",
        "tb": "tb/unit/tb_flexnoc_ni_rx.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/ni/tx_pkt_buffer.sv",
            "rtl/ni/tx_skid_buffer.sv",
            "rtl/ni/flexnoc_ni.sv",
            "tb/unit/tb_flexnoc_ni_rx.sv",
        ),
        "seeds": None,
    },
    {
        "id": "system_2x2_v03",
        "category": "mesh",
        "group": "m5",
        "top": "tb_system_2x2_v03",
        "tb": "tb/mesh/tb_system_2x2_v03.sv",
        "sources": (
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
            "tb/mesh/tb_system_2x2_v03.sv",
        ),
        "seeds": None,
    },
    {
        "id": "system_4x4_v03",
        "category": "mesh",
        "group": "m5",
        "top": "tb_system_4x4_v03",
        "tb": "tb/mesh/tb_system_4x4_v03.sv",
        "sources": (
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
            "tb/mesh/tb_system_4x4_v03.sv",
        ),
        "seeds": ("c5c42026", "11223344", "deadbeef"),
    },
    {
        "id": "pkg_framing",
        "category": "unit",
        "group": "v03_core",
        "top": "tb_pkg_framing",
        "tb": "tb/unit/tb_pkg_framing.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "tb/unit/tb_pkg_framing.sv",
        ),
        "seeds": None,
    },
    {
        "id": "output_reservation_controller",
        "category": "unit",
        "group": "v03_core",
        "top": "tb_output_reservation_controller",
        "tb": "tb/unit/tb_output_reservation_controller.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/arbitration/output_reservation_controller.sv",
            "tb/unit/tb_output_reservation_controller.sv",
        ),
        "seeds": None,
    },
    {
        "id": "ingress_port_controller",
        "category": "unit",
        "group": "v03_core",
        "top": "tb_ingress_port_controller",
        "tb": "tb/unit/tb_ingress_port_controller.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/router/ingress_port_controller.sv",
            "tb/unit/tb_ingress_port_controller.sv",
        ),
        "seeds": None,
    },
    {
        "id": "router_v03",
        "category": "router",
        "group": "v03_core",
        "top": "tb_router_v03",
        "tb": "tb/router/tb_router_v03.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/arbitration/output_reservation_controller.sv",
            "rtl/router/ingress_port_controller.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "tb/router/tb_router_v03.sv",
        ),
        "seeds": None,
    },
    {
        "id": "mesh_2x2_v03",
        "category": "mesh",
        "group": "v03_core",
        "top": "tb_mesh_2x2_v03",
        "tb": "tb/mesh/tb_mesh_2x2_v03.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/arbitration/output_reservation_controller.sv",
            "rtl/router/ingress_port_controller.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/mesh/tb_mesh_2x2_v03.sv",
        ),
        "seeds": None,
    },
    {
        "id": "mesh_4x4_v03",
        "category": "mesh",
        "group": "v03_core",
        "top": "tb_mesh_4x4_v03",
        "tb": "tb/mesh/tb_mesh_4x4_v03.sv",
        "sources": (
            "rtl/common/flexnoc_pkg.sv",
            "rtl/fifo/input_fifo.sv",
            "rtl/routing/route_compute.sv",
            "rtl/arbitration/round_robin_arbiter.sv",
            "rtl/arbitration/output_reservation_controller.sv",
            "rtl/router/ingress_port_controller.sv",
            "rtl/switch/crossbar_switch.sv",
            "rtl/router/flexnoc_router.sv",
            "rtl/network/mesh_top.sv",
            "tb/mesh/tb_mesh_4x4_v03.sv",
        ),
        "seeds": None,
    },
)

DEFAULT_PASS_MARKER_PATTERN = r"^\[ALL TESTS PASSED\]$"

FAILURE_MARKER_PATTERNS: Tuple[Tuple[str, Pattern[str]], ...] = (
    ("test_suite_failed", re.compile(r"\[TEST SUITE FAILED\b")),
    ("check_fail", re.compile(r"\[FAIL\b")),
    ("fatal_marker", re.compile(r"\[FATAL\b")),
    ("interleaving_fatal", re.compile(r"\[INTERLEAVING FATAL\]")),
    ("error_marker", re.compile(r"\[ERROR\b")),
    ("runtime_error_prefix", re.compile(r"(?i)^\s*(?:runtime\s+)?(?:error|fatal)\s*:")),
    ("assertion_failure", re.compile(r"(?i)\bassertion\s+fail")),
    ("sv_error_task", re.compile(r"\$(?:error|fatal)\b")),
    ("vvp_error", re.compile(r"(?i)\bvvp\b.*\berror\b")),
    ("sorry_unsupported", re.compile(r"(?i)^\s*sorry\s*:")),
    ("unexpected_scoreboard_detect", re.compile(r"\[SCOREBOARD DETECT\]")),
)

SUMMARY_LINE_RE = re.compile(
    r"^\s*(?P<prefix>.+?)\s*(?:Complete:|Summary:|:)\s*Total=(?P<total>\d+),\s*Pass=(?P<pass>\d+),\s*Fail=(?P<fail>\d+)\s*$"
)
OBSERVED_SEED_RE = re.compile(r"\bSEED=0x([0-9a-fA-F]{1,8})\b")
STARTING_TOP_RE = re.compile(r"^\s*Starting\s+(\S+)\s+Verification\b")
HEX_SEED_RE = re.compile(r"^(?:0[xX])?([0-9a-fA-F]{1,8})$")


class InventoryValidationError(ValueError):
    """Raised when the registered regression suite inventory deviates from mandatory baseline."""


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


def normalize_seed(raw_seed: str) -> str:
    """Validate and normalize an unsigned 32-bit hex seed string to 8 lowercase hex digits."""
    if not isinstance(raw_seed, str):
        raise ValueError(f"Seed must be a string, got {type(raw_seed).__name__}.")
    candidate = raw_seed.strip()
    m = HEX_SEED_RE.match(candidate)
    if not m:
        raise ValueError(
            f"Invalid --seed value '{raw_seed}'. Expected unsigned 32-bit hex (1-8 hex digits, optional 0x prefix)."
        )
    value = int(m.group(1), 16)
    if value < 0 or value > 0xFFFFFFFF:
        raise ValueError(f"Seed '{raw_seed}' is outside unsigned 32-bit range.")
    return f"{value:08x}"


def _decode_stream(data) -> str:
    """Safely decode subprocess stdout/stderr (bytes or str) without crashing on TimeoutExpired."""
    if data is None:
        return ""
    if isinstance(data, bytes):
        return data.decode("utf-8", errors="replace")
    return str(data)


def _write_text_file(path: str, content: str) -> None:
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)


def create_run_workspace(out_dir: Optional[str] = None) -> str:
    """Create a unique, non-colliding workspace directory for one regression invocation."""
    base_root = os.path.abspath(out_dir) if out_dir else os.path.join(tempfile.gettempdir(), "flexnoc_regression")
    os.makedirs(base_root, exist_ok=True)
    ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    uid = uuid.uuid4().hex[:12]
    run_dir = os.path.join(base_root, f"run_{ts}_{uid}")
    os.makedirs(run_dir, exist_ok=False)
    return run_dir


def validate_inventory(
    suites: Optional[List[Dict]] = None,
    mandatory: Tuple[Dict, ...] = MANDATORY_SUITE_INVENTORY,
    check_files: bool = True,
) -> Dict:
    """Independently validate registered suites against the mandatory 20-suite / 22-execution baseline."""
    actual = TEST_SUITES if suites is None else suites
    errors: List[str] = []

    if len(actual) != len(mandatory):
        errors.append(f"Expected {len(mandatory)} mandatory suites, found {len(actual)}.")

    seen_ids = set()
    seen_tops = set()
    seen_tbs = set()
    actual_by_id: Dict[str, Dict] = {}

    for s in actual:
        sid = s.get("id")
        top = s.get("top")
        sources = s.get("sources") or []
        tb = sources[-1] if sources else None
        if not sid or sid in seen_ids:
            errors.append(f"Duplicate or missing suite id: {sid!r}")
        else:
            seen_ids.add(sid)
            actual_by_id[sid] = s
        if not top or top in seen_tops:
            errors.append(f"Duplicate or missing top module: {top!r} (suite={sid!r})")
        else:
            seen_tops.add(top)
        if not tb or tb in seen_tbs:
            errors.append(f"Duplicate or missing testbench path: {tb!r} (suite={sid!r})")
        else:
            seen_tbs.add(tb)

    total_execs = 0
    for req in mandatory:
        sid = req["id"]
        total_execs += len(req["seeds"]) if req["seeds"] else 1
        s = actual_by_id.get(sid)
        if s is None:
            errors.append(f"Missing mandatory suite '{sid}'.")
            continue
        if s.get("category") != req["category"]:
            errors.append(f"Suite '{sid}' category mismatch: expected {req['category']!r}, got {s.get('category')!r}.")
        if s.get("group") != req["group"]:
            errors.append(f"Suite '{sid}' group mismatch: expected {req['group']!r}, got {s.get('group')!r}.")
        if s.get("top") != req["top"]:
            errors.append(f"Suite '{sid}' top mismatch: expected {req['top']!r}, got {s.get('top')!r}.")
        actual_sources = tuple(s.get("sources") or ())
        if actual_sources != req["sources"]:
            errors.append(f"Suite '{sid}' ordered sources mismatch: expected {req['sources']!r}, got {actual_sources!r}.")
        actual_tb = actual_sources[-1] if actual_sources else None
        if actual_tb != req["tb"]:
            errors.append(f"Suite '{sid}' testbench mismatch: expected {req['tb']!r}, got {actual_tb!r}.")
        actual_seeds = tuple(s["seeds"]) if s.get("seeds") is not None else None
        if actual_seeds != req["seeds"]:
            errors.append(f"Suite '{sid}' default seeds mismatch: expected {req['seeds']!r}, got {actual_seeds!r}.")
        if check_files:
            for src in actual_sources:
                if not os.path.isfile(os.path.join(REPO_ROOT, src)):
                    errors.append(f"Suite '{sid}' missing source file: {src}")

    if errors:
        raise InventoryValidationError("Mandatory inventory validation failed:\n- " + "\n- ".join(errors))

    return {
        "suite_count": len(actual),
        "default_execution_count": total_execs,
        "categories": {
            cat: sum(1 for s in actual if s["category"] == cat)
            for cat in ("unit", "router", "mesh")
        },
        "groups": {
            grp: sum(1 for s in actual if s.get("group") == grp)
            for grp in ("legacy", "m5", "v03_core")
        },
    }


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


def _check_expected_diagnostics(
    stdout_lines: List[Tuple[int, str]],
    stderr_lines: List[Tuple[int, str]],
    expected_rules: List[Dict],
) -> Tuple[List[str], set, set]:
    """
    Match scoped expected negative diagnostic rules against simulation stdout/stderr lines.
    Returns (errors, matched_stdout_line_indices, matched_stderr_line_indices).
    Missing, extra, or misplaced expected diagnostics are all reported as errors.
    """
    errors: List[str] = []
    matched_out: set = set()
    matched_err: set = set()

    for rule in expected_rules:
        pat = re.compile(rule["pattern"])
        exp_count = int(rule.get("expected_count", 1))
        out_hits = [idx for idx, line in stdout_lines if pat.search(line)]
        err_hits = [idx for idx, line in stderr_lines if pat.search(line)]
        if err_hits:
            errors.append(
                f"Expected diagnostic for '{rule['scenario']}' appeared unexpectedly on stderr (lines {err_hits})."
            )
            matched_err.update(err_hits)
        if len(out_hits) != exp_count:
            errors.append(
                f"Expected diagnostic count mismatch for '{rule['scenario']}': "
                f"expected={exp_count}, observed={len(out_hits)} (pattern={rule['pattern']!r})."
            )
        matched_out.update(out_hits)

    return errors, matched_out, matched_err


def _evaluate_sim_output(
    stdout: str,
    stderr: str,
    returncode: int,
    seed: Optional[str],
    suite: Optional[Dict],
) -> Tuple[bool, str, List[str], Dict]:
    """
    Evaluate simulation exit status, markers, summary consistency, runtime diagnostics,
    scoped expected diagnostic contracts, and observed execution identity.
    """
    reasons: List[str] = []
    details: Dict = {
        "pass_marker_matched": False,
        "summary_checked": False,
        "summary": None,
        "observed_seeds": [],
        "observed_top": None,
    }

    if returncode != 0:
        reasons.append(f"nonzero_exit_code({returncode})")

    stdout_lines = list(enumerate(stdout.splitlines(), start=1))
    stderr_lines = list(enumerate(stderr.splitlines(), start=1))

    # 1. Anchored suite-specific pass marker
    marker_pat_str = (suite or {}).get("pass_marker_pattern") or DEFAULT_PASS_MARKER_PATTERN
    marker_pat = re.compile(marker_pat_str)
    marker_hits = [idx for idx, line in stdout_lines if marker_pat.match(line.strip())]
    if len(marker_hits) == 1:
        details["pass_marker_matched"] = True
    elif len(marker_hits) == 0:
        reasons.append("missing_anchored_pass_marker")
    else:
        reasons.append(f"duplicate_pass_marker(count={len(marker_hits)})")

    # 2. Scoped expected diagnostics contract (if declared for this suite)
    expected_rules = (suite or {}).get("expected_diagnostics") or []
    matched_out = set()
    matched_err = set()
    if expected_rules:
        diag_errors, matched_out, matched_err = _check_expected_diagnostics(
            stdout_lines, stderr_lines, expected_rules
        )
        reasons.extend(diag_errors)

    # 3. Scan stdout and stderr for contradictory markers and unexpected runtime diagnostics
    for stream_name, lines, exempt in (
        ("stdout", stdout_lines, matched_out),
        ("stderr", stderr_lines, matched_err),
    ):
        for idx, line in lines:
            if idx in exempt:
                continue
            for label, pat in FAILURE_MARKER_PATTERNS:
                if pat.search(line):
                    reasons.append(f"unexpected_{label}_{stream_name}(line={idx}): {line.strip()[:160]}")
                    break

    # 4. Summary consistency check (Total > 0, Pass == Total, Fail == 0, matching prefix)
    expected_prefix = None
    if suite is not None:
        expected_prefix = suite.get("summary_prefix") or suite.get("top")

    summaries = []
    for idx, line in stdout_lines:
        m = SUMMARY_LINE_RE.match(line)
        if m:
            entry = {
                "line": idx,
                "prefix": m.group("prefix").strip(),
                "total": int(m.group("total")),
                "pass": int(m.group("pass")),
                "fail": int(m.group("fail")),
            }
            summaries.append(entry)

    if summaries:
        details["summary_checked"] = True
        details["summary"] = summaries[-1]
        if len(summaries) > 1:
            reasons.append(f"multiple_summary_lines(count={len(summaries)})")
        for s in summaries:
            if expected_prefix and s["prefix"] != expected_prefix:
                reasons.append(
                    f"identity_summary_prefix_mismatch(expected={expected_prefix!r}, observed={s['prefix']!r})"
                )
            if s["total"] <= 0:
                reasons.append(f"summary_zero_total(total={s['total']})")
            if s["fail"] != 0:
                reasons.append(f"summary_nonzero_fail(fail={s['fail']})")
            if s["pass"] != s["total"]:
                reasons.append(f"summary_pass_total_mismatch(pass={s['pass']}, total={s['total']})")
    elif suite is not None:
        reasons.append("missing_suite_summary_line")

    # 5. Starting-line module identity check (when present)
    expected_top = (suite or {}).get("top")
    for idx, line in stdout_lines:
        m = STARTING_TOP_RE.match(line)
        if m:
            obs_top = m.group(1)
            details["observed_top"] = obs_top
            if expected_top and obs_top != expected_top:
                reasons.append(f"identity_top_mismatch(expected={expected_top!r}, observed={obs_top!r})")

    # 6. Seed identity verification (when seed requested)
    if seed is not None:
        try:
            req_seed_norm = normalize_seed(seed)
        except ValueError as exc:
            reasons.append(f"invalid_requested_seed({exc})")
            req_seed_norm = seed.lower()
        obs_seeds = [f"{int(m, 16):08x}" for m in OBSERVED_SEED_RE.findall(stdout)]
        details["observed_seeds"] = obs_seeds
        if not obs_seeds:
            reasons.append(f"missing_observed_seed(expected={req_seed_norm})")
        else:
            for obs in obs_seeds:
                if obs != req_seed_norm:
                    reasons.append(f"identity_seed_mismatch(expected={req_seed_norm}, observed={obs})")

    if not reasons:
        return True, "PASSED", [], details
    return False, "FAILED", reasons, details


def run_single_sim(
    vvp_file: str,
    seed: Optional[str] = None,
    sim_timeout: int = DEFAULT_SIM_TIMEOUT,
    suite: Optional[Dict] = None,
    log_dir: Optional[str] = None,
) -> Dict:
    """Execute one compiled vvp simulation and apply strict execution classification."""
    sim_cmd = build_sim_cmd(vvp_file, seed=seed)
    tag = f"sim_{seed}" if seed is not None else "sim"
    stdout_path = os.path.join(log_dir, f"{tag}.stdout.log") if log_dir else None
    stderr_path = os.path.join(log_dir, f"{tag}.stderr.log") if log_dir else None

    if seed is not None:
        try:
            seed = normalize_seed(seed)
            sim_cmd = build_sim_cmd(vvp_file, seed=seed)
        except ValueError as exc:
            msg = f"[ERROR] {exc}"
            if stdout_path:
                _write_text_file(stdout_path, "")
            if stderr_path:
                _write_text_file(stderr_path, msg + "\n")
            return {
                "seed": seed,
                "status": "INVALID_SEED",
                "duration": 0.0,
                "returncode": None,
                "stdout": "",
                "stderr": msg,
                "log": msg,
                "reasons": [str(exc)],
                "stdout_log": stdout_path,
                "stderr_log": stderr_path,
            }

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
        out = _decode_stream(exc.stdout)
        err = _decode_stream(exc.stderr)
        msg = f"[TIMEOUT] Simulation exceeded {sim_timeout}s."
        full_err = _combine_logs(err, msg)
        if stdout_path:
            _write_text_file(stdout_path, out)
        if stderr_path:
            _write_text_file(stderr_path, full_err)
        return {
            "seed": seed,
            "status": "TIMEOUT",
            "duration": dur,
            "returncode": None,
            "stdout": out,
            "stderr": full_err,
            "log": _combine_logs(out, full_err),
            "reasons": [f"simulation_timeout({sim_timeout}s)"],
            "stdout_log": stdout_path,
            "stderr_log": stderr_path,
        }
    except FileNotFoundError as exc:
        msg = f"[ERROR] Simulator executable 'vvp' not found: {exc}"
        if stdout_path:
            _write_text_file(stdout_path, "")
        if stderr_path:
            _write_text_file(stderr_path, msg + "\n")
        return {
            "seed": seed,
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "returncode": None,
            "stdout": "",
            "stderr": msg,
            "log": msg,
            "reasons": [msg],
            "stdout_log": stdout_path,
            "stderr_log": stderr_path,
        }
    except OSError as exc:
        msg = f"[ERROR] Failed to execute 'vvp': {exc}"
        if stdout_path:
            _write_text_file(stdout_path, "")
        if stderr_path:
            _write_text_file(stderr_path, msg + "\n")
        return {
            "seed": seed,
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "returncode": None,
            "stdout": "",
            "stderr": msg,
            "log": msg,
            "reasons": [msg],
            "stdout_log": stdout_path,
            "stderr_log": stderr_path,
        }

    dur = time.time() - t0
    out = _decode_stream(sim_res.stdout)
    err = _decode_stream(sim_res.stderr)

    if stdout_path:
        _write_text_file(stdout_path, out)
    if stderr_path:
        _write_text_file(stderr_path, err)

    passed, status, reasons, details = _evaluate_sim_output(
        stdout=out,
        stderr=err,
        returncode=sim_res.returncode,
        seed=seed,
        suite=suite,
    )
    diag_log = _combine_logs(out, err)
    if not passed and reasons:
        diag_log = _combine_logs(diag_log, "[CLASSIFICATION] " + "; ".join(reasons))

    return {
        "seed": seed,
        "status": status,
        "duration": dur,
        "returncode": sim_res.returncode,
        "stdout": out,
        "stderr": err,
        "log": diag_log,
        "reasons": reasons,
        "details": details,
        "stdout_log": stdout_path,
        "stderr_log": stderr_path,
    }


def _remove_if_exists(path: str) -> None:
    if os.path.exists(path):
        os.remove(path)


def run_test(
    test: Dict,
    seeds_override: Optional[List[str]] = None,
    compile_timeout: int = DEFAULT_COMPILE_TIMEOUT,
    sim_timeout: int = DEFAULT_SIM_TIMEOUT,
    work_dir: Optional[str] = None,
    check_vvp_freshness: bool = True,
) -> Dict:
    """Compile a testbench once into an isolated directory and execute all required simulation cases."""
    owns_dir = False
    if work_dir is None:
        suite_dir = os.path.join(create_run_workspace(), test["id"])
        owns_dir = True
    else:
        suite_dir = os.path.join(work_dir, test["id"])
    os.makedirs(suite_dir, exist_ok=True)

    vvp_file = os.path.join(suite_dir, f"{test['top']}.vvp")
    comp_stdout_path = os.path.join(suite_dir, "compile.stdout.log")
    comp_stderr_path = os.path.join(suite_dir, "compile.stderr.log")
    exec_json_path = os.path.join(suite_dir, "execution.json")

    _remove_if_exists(vvp_file)
    iverilog_cmd = build_compile_cmd(test, vvp_file)
    compile_start = time.time()

    try:
        comp_res = subprocess.run(
            iverilog_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=compile_timeout,
        )
    except subprocess.TimeoutExpired as exc:
        comp_dur = time.time() - compile_start
        out = _decode_stream(exc.stdout)
        err = _combine_logs(_decode_stream(exc.stderr), f"[TIMEOUT] Compilation exceeded {compile_timeout}s.")
        _write_text_file(comp_stdout_path, out)
        _write_text_file(comp_stderr_path, err)
        result = {
            "id": test["id"],
            "top": test["top"],
            "status": "COMPILATION_TIMEOUT",
            "duration": comp_dur,
            "compile_duration": comp_dur,
            "compile_returncode": None,
            "compile_stdout_log": comp_stdout_path,
            "compile_stderr_log": comp_stderr_path,
            "work_dir": suite_dir,
            "executions": [],
            "log": _combine_logs(out, err),
            "reasons": [f"compilation_timeout({compile_timeout}s)"],
        }
        _write_text_file(exec_json_path, json.dumps(result, indent=2))
        return result
    except FileNotFoundError as exc:
        msg = f"[ERROR] Compiler executable 'iverilog' not found: {exc}"
        _write_text_file(comp_stdout_path, "")
        _write_text_file(comp_stderr_path, msg + "\n")
        result = {
            "id": test["id"],
            "top": test["top"],
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "compile_duration": 0.0,
            "compile_returncode": None,
            "compile_stdout_log": comp_stdout_path,
            "compile_stderr_log": comp_stderr_path,
            "work_dir": suite_dir,
            "executions": [],
            "log": msg,
            "reasons": [msg],
        }
        _write_text_file(exec_json_path, json.dumps(result, indent=2))
        return result
    except OSError as exc:
        msg = f"[ERROR] Failed to execute 'iverilog': {exc}"
        _write_text_file(comp_stdout_path, "")
        _write_text_file(comp_stderr_path, msg + "\n")
        result = {
            "id": test["id"],
            "top": test["top"],
            "status": "EXECUTION_ERROR",
            "duration": 0.0,
            "compile_duration": 0.0,
            "compile_returncode": None,
            "compile_stdout_log": comp_stdout_path,
            "compile_stderr_log": comp_stderr_path,
            "work_dir": suite_dir,
            "executions": [],
            "log": msg,
            "reasons": [msg],
        }
        _write_text_file(exec_json_path, json.dumps(result, indent=2))
        return result

    comp_dur = time.time() - compile_start
    comp_out = _decode_stream(comp_res.stdout)
    comp_err = _decode_stream(comp_res.stderr)
    _write_text_file(comp_stdout_path, comp_out)
    _write_text_file(comp_stderr_path, comp_err)

    if comp_res.returncode != 0:
        result = {
            "id": test["id"],
            "top": test["top"],
            "status": "COMPILATION_FAILED",
            "duration": comp_dur,
            "compile_duration": comp_dur,
            "compile_returncode": comp_res.returncode,
            "compile_stdout_log": comp_stdout_path,
            "compile_stderr_log": comp_stderr_path,
            "work_dir": suite_dir,
            "executions": [],
            "log": _combine_logs(comp_out, comp_err),
            "reasons": [f"compile_nonzero_exit({comp_res.returncode})"],
        }
        _write_text_file(exec_json_path, json.dumps(result, indent=2))
        return result

    # Freshness gate: never execute missing, empty, or stale .vvp artifacts.
    if check_vvp_freshness:
        vvp_error = None
        if not os.path.isfile(vvp_file):
            vvp_error = f"Compiled executable missing: {vvp_file}"
        elif os.path.getsize(vvp_file) <= 0:
            vvp_error = f"Compiled executable is empty: {vvp_file}"
        else:
            mtime = os.path.getmtime(vvp_file)
            if mtime < compile_start - FRESHNESS_TOLERANCE_SEC:
                vvp_error = (
                    f"Compiled executable is stale (mtime={mtime:.3f} < compile_start={compile_start:.3f}): {vvp_file}"
                )
        if vvp_error is not None:
            result = {
                "id": test["id"],
                "top": test["top"],
                "status": "STALE_ARTIFACT",
                "duration": comp_dur,
                "compile_duration": comp_dur,
                "compile_returncode": comp_res.returncode,
                "compile_stdout_log": comp_stdout_path,
                "compile_stderr_log": comp_stderr_path,
                "work_dir": suite_dir,
                "executions": [],
                "log": _combine_logs(_combine_logs(comp_out, comp_err), f"[ERROR] {vvp_error}"),
                "reasons": [vvp_error],
            }
            _write_text_file(exec_json_path, json.dumps(result, indent=2))
            return result

    seeds = test.get("seeds")
    if seeds is not None:
        run_seeds = list(seeds_override) if seeds_override else list(seeds)
    else:
        run_seeds = [None]

    executions: List[Dict] = []
    for seed in run_seeds:
        executions.append(
            run_single_sim(
                vvp_file,
                seed=seed,
                sim_timeout=sim_timeout,
                suite=test,
                log_dir=suite_dir,
            )
        )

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

    result = {
        "id": test["id"],
        "top": test["top"],
        "status": overall_status,
        "duration": total_dur,
        "compile_duration": comp_dur,
        "compile_returncode": comp_res.returncode,
        "compile_stdout_log": comp_stdout_path,
        "compile_stderr_log": comp_stderr_path,
        "compile_warnings": comp_err,
        "vvp_file": vvp_file,
        "work_dir": suite_dir,
        "executions": executions,
        "log": combined_log,
        "temp_workspace_created": owns_dir,
    }
    _write_text_file(
        exec_json_path,
        json.dumps(
            {
                k: v
                for k, v in result.items()
                if k not in ("log", "executions")
            }
            | {
                "executions": [
                    {ek: ev for ek, ev in ex.items() if ek not in ("stdout", "stderr", "log")}
                    for ex in executions
                ]
            },
            indent=2,
        ),
    )
    return result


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
        epilog=f"Categories/groups: all, unit, router, mesh, legacy, m5, v03_core. Suite IDs: {valid_ids}",
    )
    parser.add_argument(
        "target",
        nargs="?",
        default="all",
        help="Suite selection: 'all', category (unit|router|mesh), group (legacy|m5|v03_core), or suite ID.",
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
    parser.add_argument(
        "--compile-timeout",
        type=int,
        default=DEFAULT_COMPILE_TIMEOUT,
        help=f"Compilation timeout in seconds per suite (default: {DEFAULT_COMPILE_TIMEOUT}).",
    )
    parser.add_argument(
        "--out-dir",
        default=None,
        help="Parent directory for isolated per-run regression artifacts (default: OS temp dir).",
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
    if args.compile_timeout <= 0:
        print(f"[ERROR] Invalid --compile-timeout value: {args.compile_timeout}. Must be > 0.")
        return 1

    normalized_seeds: Optional[List[str]] = None
    if args.seeds:
        try:
            normalized_seeds = [normalize_seed(s) for s in args.seeds]
        except ValueError as exc:
            print(f"[ERROR] {exc}")
            return 1

    try:
        inventory_info = validate_inventory(check_files=True)
    except InventoryValidationError as exc:
        print(f"[ERROR] {exc}")
        return 1

    selected = select_suites(args.target)
    if not selected:
        valid_ids = ", ".join(t["id"] for t in TEST_SUITES)
        print(
            f"[ERROR] Unknown test selection '{args.target}'. "
            f"Valid categories/groups: all, unit, router, mesh, legacy, m5, v03_core. "
            f"Valid suite IDs: {valid_ids}"
        )
        return 1

    is_full_run = (
        args.target == "all"
        and len(selected) == inventory_info["suite_count"]
        and (normalized_seeds is None or normalized_seeds == DEFAULT_C5C_SEEDS)
    )
    run_scope = "FULL" if is_full_run else "PARTIAL"
    run_dir = create_run_workspace(args.out_dir)

    print("=" * 70)
    print(f" FlexNoC Automated Regression Test Suite ({run_scope})")
    print(f" Run workspace: {run_dir}")
    print("=" * 70)

    results = []
    total_passed = 0
    total_executed = 0
    total_exec_passed = 0
    total_exec_count = 0

    for test in selected:
        total_executed += 1
        print(f" Running {test['name']:<46} ... ", end="", flush=True)
        res = run_test(
            test,
            seeds_override=normalized_seeds,
            compile_timeout=args.compile_timeout,
            sim_timeout=args.timeout,
            work_dir=run_dir,
        )
        results.append((test, res))

        executions = res.get("executions", [])
        if executions:
            total_exec_count += len(executions)
            total_exec_passed += sum(1 for ex in executions if ex["status"] == "PASSED")
        else:
            expected_execs = (
                len(normalized_seeds)
                if (test.get("seeds") and normalized_seeds)
                else len(test.get("seeds") or [None])
            )
            total_exec_count += expected_execs

        if res["status"] == "PASSED":
            total_passed += 1
            if len(executions) > 1:
                print(f"[PASS] ({len(executions)}/{len(executions)} seeds, {res['duration']:.2f}s)")
            else:
                print(f"[PASS] ({res['duration']:.2f}s)")
        else:
            print("[FAIL]")
            print("-" * 50)
            print((res.get("log") or "Unknown error")[:1500])
            print("-" * 50)

    all_ok = (
        total_executed > 0
        and total_passed == total_executed
        and total_exec_passed == total_exec_count
    )
    if is_full_run and total_exec_count != inventory_info["default_execution_count"]:
        all_ok = False

    summary_path = os.path.join(run_dir, "regression_summary.json")
    summary_payload = {
        "run_scope": run_scope,
        "target": args.target,
        "mandatory_suite_count": inventory_info["suite_count"],
        "mandatory_execution_count": inventory_info["default_execution_count"],
        "suites_executed": total_executed,
        "suites_passed": total_passed,
        "executions_total": total_exec_count,
        "executions_passed": total_exec_passed,
        "status": "PASSED" if all_ok else "FAILED",
        "work_dir": run_dir,
        "suites": [
            {
                "id": t["id"],
                "name": t["name"],
                "category": t["category"],
                "group": t.get("group"),
                "top": t["top"],
                "status": r["status"],
                "duration": round(r.get("duration", 0.0), 4),
                "compile_duration": round(r.get("compile_duration", 0.0), 4),
                "compile_stdout_log": r.get("compile_stdout_log"),
                "compile_stderr_log": r.get("compile_stderr_log"),
                "executions": [
                    {
                        "seed": ex.get("seed"),
                        "status": ex.get("status"),
                        "returncode": ex.get("returncode"),
                        "duration": round(ex.get("duration", 0.0), 4),
                        "reasons": ex.get("reasons", []),
                        "details": ex.get("details"),
                        "stdout_log": ex.get("stdout_log"),
                        "stderr_log": ex.get("stderr_log"),
                    }
                    for ex in r.get("executions", [])
                ],
            }
            for t, r in results
        ],
    }
    _write_text_file(summary_path, json.dumps(summary_payload, indent=2))

    print("\n" + "=" * 70)
    print(f" REGRESSION SUMMARY ({run_scope}): {total_passed}/{total_executed} Test Suites Passed")
    print(f" SIMULATION EXECUTIONS: {total_exec_passed}/{total_exec_count} Simulation Executions Passed")
    print(f" SUMMARY ARTIFACT: {summary_path}")
    print("=" * 70)

    for test, res in results:
        status_str = f"[{res['status']}]"
        dur_str = f"{res.get('duration', 0.0):.2f}s" if "duration" in res else "N/A"
        print(f"  {test['name']:<48} : {status_str:<18} ({dur_str})")
        for ex in res.get("executions", []):
            if ex.get("seed") is not None:
                ex_status = f"[{ex['status']}]"
                print(f"    - seed={ex['seed']:<10} : {ex_status:<18} ({ex['duration']:.2f}s)")

    print("=" * 70)
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
