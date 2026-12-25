// ==============================================================================
// File: output_reservation_controller.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Dedicated Output Reservation Controller (ORC) for wormhole
//              multi-flit switching. Manages per-output atomic packet ownership,
//              grant locking, round-robin arbitration gating, and configurable
//              watchdog hang detection. Keeps round_robin_arbiter generic.
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

/* verilator lint_off UNUSEDPARAM */
/* verilator lint_off UNUSEDSIGNAL */
module output_reservation_controller #(
    parameter int unsigned NUM_INPUTS          = 5,
    parameter int unsigned HANG_TIMEOUT_CYCLES = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES
)(
    input  wire                               clk,
    input  wire                               rst_n,

    // Ingress Port Request Interface
    // req[i]: Ingress port i has a flit targeting this egress port
    input  wire [NUM_INPUTS-1:0]              req,

    // in_flit_type: Flattened array of flit types for each ingress port [1:0]
    // Indexed as: in_flit_type[(i * 2) +: 2]
    input  wire [(NUM_INPUTS*2)-1:0]          in_flit_type,

    // Downstream Flow Control
    // out_ready: Downstream receiver ready/valid credit-less flow control
    input  wire                               out_ready,

    // Egress Transfer Valid
    // out_valid: Asserted when an active grant is valid and flit data is ready
    output logic                              out_valid,

    // Grant Output to Crossbar Switch
    output logic [NUM_INPUTS-1:0]             grant,
    output logic                              grant_valid,
    output logic [$clog2(NUM_INPUTS)-1:0]     grant_idx,

    // Reservation Status & Diagnostic Flags
    output logic                              output_locked,
    output logic [$clog2(NUM_INPUTS)-1:0]     locked_owner,
    output logic                              hang_alert
);

    // --------------------------------------------------------------------------
    // Compile-time Parameter Validation
    // --------------------------------------------------------------------------
    initial begin
        if (NUM_INPUTS < 1) begin
            $fatal(1, "[output_reservation_controller] NUM_INPUTS must be at least 1. Got: %0d", NUM_INPUTS);
        end
        if (HANG_TIMEOUT_CYCLES < 1) begin
            $fatal(1, "[output_reservation_controller] HANG_TIMEOUT_CYCLES must be at least 1. Got: %0d", HANG_TIMEOUT_CYCLES);
        end
    end

    localparam int unsigned OWNER_WIDTH = (NUM_INPUTS > 1) ? $clog2(NUM_INPUTS) : 1;
    localparam int unsigned TIMER_WIDTH = (HANG_TIMEOUT_CYCLES > 1) ? $clog2(HANG_TIMEOUT_CYCLES + 1) : 1;

    // --------------------------------------------------------------------------
    // Unpack Ingress Flit Types
    // --------------------------------------------------------------------------
    flexnoc_pkg::flit_type_e flit_type_arr [0:NUM_INPUTS-1];

    always_comb begin
        for (int i = 0; i < int'(NUM_INPUTS); i++) begin
            flit_type_arr[i] = flexnoc_pkg::flit_type_e'(in_flit_type[(i * 2) +: 2]);
        end
    end

    // --------------------------------------------------------------------------
    // Arbiter Request Gating & Generic Arbiter Instantiation
    // --------------------------------------------------------------------------
    // When unlocked: Ingress ports presenting FLIT_HEAD or FLIT_SINGLE compete.
    // When locked: Arbiter requests are completely suppressed; grant is locked.
    logic [NUM_INPUTS-1:0]          arb_req;
    logic                           arb_update_enable;
    wire  [NUM_INPUTS-1:0]          arb_grant;
    wire                            arb_grant_valid;
    wire  [OWNER_WIDTH-1:0]         arb_grant_idx;

    always_comb begin
        if (!rst_n) begin
            arb_req = '0;
        end else if (!output_locked) begin
            for (int i = 0; i < int'(NUM_INPUTS); i++) begin
                // Ingress can only initiate a new packet transfer with HEAD or SINGLE
                arb_req[i] = req[i] && (
                    (flit_type_arr[i] == flexnoc_pkg::FLIT_HEAD) ||
                    (flit_type_arr[i] == flexnoc_pkg::FLIT_SINGLE)
                );
            end
        end else begin
            for (int i = 0; i < int'(NUM_INPUTS); i++) begin
                // While locked, all competing requests are masked out of the arbiter;
                // only the active locked owner is exposed so round_robin_arbiter
                // observes grant_valid == 1 and comb_grant_idx == locked_owner during
                // the accepted TAIL transfer, advancing priority_ptr atomically on packet completion.
                arb_req[i] = (i == int'(locked_owner)) && req[locked_owner];
            end
        end
    end

    round_robin_arbiter #(
        .NUM_REQS(NUM_INPUTS)
    ) u_round_robin_arbiter (
        .clk          (clk),
        .rst_n        (rst_n),
        .req          (arb_req),
        .update_enable(arb_update_enable),
        .grant        (arb_grant),
        .grant_valid  (arb_grant_valid),
        .grant_idx    (arb_grant_idx)
    );

    // --------------------------------------------------------------------------
    // Grant Selection & Multiplexer Generation
    // --------------------------------------------------------------------------
    logic [OWNER_WIDTH-1:0]         comb_active_idx;
    logic                           comb_has_flit;
    flexnoc_pkg::flit_type_e        active_flit_type;
    wire                            egress_handshake;

    always_comb begin
        if (!rst_n) begin
            grant            = '0;
            grant_valid      = 1'b0;
            grant_idx        = '0;
            comb_active_idx  = '0;
            comb_has_flit    = 1'b0;
            out_valid        = 1'b0;
            active_flit_type = flexnoc_pkg::FLIT_HEAD;
        end else begin
            if (!output_locked) begin
                // Unlocked: Driven by arbiter grant
                grant            = arb_grant;
                grant_valid      = arb_grant_valid;
                grant_idx        = arb_grant_idx;
                comb_active_idx  = arb_grant_idx;
                comb_has_flit    = arb_grant_valid;
                out_valid        = grant_valid;
            end else begin
                // Locked: Forced strictly to locked_owner if owner has an active flit
                comb_active_idx  = locked_owner;
                comb_has_flit    = req[locked_owner];
                if (comb_has_flit) begin
                    grant       = (NUM_INPUTS'(1'b1) << locked_owner);
                    grant_valid = 1'b1;
                end else begin
                    // Intra-packet bubble (owner FIFO temporarily empty): suppress grant
                    grant       = '0;
                    grant_valid = 1'b0;
                end
                grant_idx        = locked_owner;
                out_valid        = grant_valid;
            end

            // Select active flit type with explicit enum cast for Icarus Verilog 12.0 compatibility
            active_flit_type = flexnoc_pkg::FLIT_HEAD;
            for (int i = 0; i < int'(NUM_INPUTS); i++) begin
                if (i == int'(comb_active_idx)) begin
                    active_flit_type = flexnoc_pkg::flit_type_e'(in_flit_type[(i * 2) +: 2]);
                end
            end
        end
    end

    // Canonical Transfer Event: out_valid && out_ready
    assign egress_handshake = out_valid && out_ready;

    // --------------------------------------------------------------------------
    // Sequential Reservation Lock & Watchdog Hang Timer
    // --------------------------------------------------------------------------
    logic [TIMER_WIDTH-1:0] hang_timer;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            output_locked   <= 1'b0;
            locked_owner    <= '0;
            hang_timer      <= '0;
            hang_alert      <= 1'b0;
        end else begin
            // ------------------------------------------------------------------
            // 1. Output Reservation Lifecycle (CTR-02, CTR-04, CTR-05, CTR-07)
            // ------------------------------------------------------------------
            if (!output_locked) begin
                // Lock Acquisition on accepted FLIT_HEAD
                if (egress_handshake && (active_flit_type == flexnoc_pkg::FLIT_HEAD)) begin
                    output_locked  <= 1'b1;
                    locked_owner   <= arb_grant_idx;
                end
            end else begin
                // Lock Release on accepted FLIT_TAIL
                if (egress_handshake && (active_flit_type == flexnoc_pkg::FLIT_TAIL)) begin
                    output_locked  <= 1'b0;
                    locked_owner   <= '0;
                end
            end

            // ------------------------------------------------------------------
            // 2. Watchdog Hang Alert Counter (CTR-09, CTR-10)
            // ------------------------------------------------------------------
            // Increments when output is locked and forward progress is stalled.
            // A watchdog alert asserts diagnostic alert without auto-unlocking.
            if (output_locked && !egress_handshake) begin
                if (hang_timer < TIMER_WIDTH'(HANG_TIMEOUT_CYCLES)) begin
                    hang_timer <= hang_timer + 1'b1;
                end
                if ((hang_timer + 1'b1) >= TIMER_WIDTH'(HANG_TIMEOUT_CYCLES)) begin
                    hang_alert <= 1'b1;
                end
            end else begin
                // Reset timer when unreserved or upon any successful flit transfer
                hang_timer <= '0;
                hang_alert <= 1'b0;
            end
        end
    end

    // --------------------------------------------------------------------------
    // Round-Robin Priority Pointer Advance Gating
    // --------------------------------------------------------------------------
    // Pointer advances strictly when packet completes: on FLIT_TAIL or FLIT_SINGLE.
    // Frozen during FLIT_HEAD and intermediate FLIT_BODY transfers.
    always_comb begin
        arb_update_enable = egress_handshake && (
            (active_flit_type == flexnoc_pkg::FLIT_TAIL) ||
            (active_flit_type == flexnoc_pkg::FLIT_SINGLE)
        );
    end

    // --------------------------------------------------------------------------
    // Simulation Formal Invariant Checks
    // --------------------------------------------------------------------------
    `ifndef SYNTHESIS
    always_comb begin
        if (rst_n) begin
            // Invariant 1: At most one ingress is granted to this output
            if (grant_valid) begin
                assert ($onehot(grant)) else
                    $error("[ORC] Invariant violation: Multiple ingress ports granted simultaneously! grant=%b", grant);
            end

            // Invariant 2: When locked, grant must strictly belong to locked_owner
            if (output_locked && grant_valid) begin
                assert (grant == (NUM_INPUTS'(1'b1) << locked_owner)) else
                    $error("[ORC] Invariant violation: Output locked to %0d but granted to %b",
                           locked_owner, grant);
            end

            // Invariant 3: Competing requests cannot be admitted to arbiter while locked
            if (output_locked) begin
                for (int i = 0; i < int'(NUM_INPUTS); i++) begin
                    if (i != int'(locked_owner)) begin
                        assert (arb_req[i] == 1'b0) else
                            $error("[ORC] Invariant violation: Competing port %0d requested while output_locked to %0d! arb_req=%b",
                                   i, locked_owner, arb_req);
                    end
                end
            end
        end
    end
    `endif

endmodule

/* verilator lint_on UNUSEDPARAM */
/* verilator lint_on UNUSEDSIGNAL */
`default_nettype wire
