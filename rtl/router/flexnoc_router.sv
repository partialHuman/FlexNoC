// ==============================================================================
// File: flexnoc_router.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Fully integrated 5-port input-queued router with dimension-order
//              XY routing, per-output round-robin arbitration, and non-blocking
//              crossbar switching.
//              Supports both stateless single-flit mode (MULTI_FLIT_ENABLE=0)
//              and decoupled dual-controller multi-flit wormhole switching
//              with 5 IPCs and 5 ORCs (MULTI_FLIT_ENABLE=1).
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module flexnoc_router #(
    parameter int unsigned DATA_WIDTH          = 32,
    parameter int unsigned X_WIDTH             = 2,
    parameter int unsigned Y_WIDTH             = 2,
    parameter int unsigned FIFO_DEPTH          = 4,
    parameter int unsigned ROUTER_X            = 0,
    parameter int unsigned ROUTER_Y            = 0,
    parameter int unsigned MESH_WIDTH          = 4,
    parameter int unsigned MESH_HEIGHT         = 4,
    /* verilator lint_off UNUSEDPARAM */
    parameter int unsigned HANG_TIMEOUT_CYCLES = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES,
    /* verilator lint_on UNUSEDPARAM */
    parameter bit          MULTI_FLIT_ENABLE   = 1'b0
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // --------------------------------------------------------------------------
    // 5 Ingress Ports (Local, North, East, South, West)
    // --------------------------------------------------------------------------
    // Local Ingress
    input  wire [DATA_WIDTH-1:0]   in_local_data,
    input  wire                    in_local_valid,
    output wire                    in_local_ready,

    // North Ingress
    input  wire [DATA_WIDTH-1:0]   in_north_data,
    input  wire                    in_north_valid,
    output wire                    in_north_ready,

    // East Ingress
    input  wire [DATA_WIDTH-1:0]   in_east_data,
    input  wire                    in_east_valid,
    output wire                    in_east_ready,

    // South Ingress
    input  wire [DATA_WIDTH-1:0]   in_south_data,
    input  wire                    in_south_valid,
    output wire                    in_south_ready,

    // West Ingress
    input  wire [DATA_WIDTH-1:0]   in_west_data,
    input  wire                    in_west_valid,
    output wire                    in_west_ready,

    // --------------------------------------------------------------------------
    // 5 Egress Ports (Local, North, East, South, West)
    // --------------------------------------------------------------------------
    // Local Egress
    output wire [DATA_WIDTH-1:0]   out_local_data,
    output wire                    out_local_valid,
    input  wire                    out_local_ready,

    // North Egress
    output wire [DATA_WIDTH-1:0]   out_north_data,
    output wire                    out_north_valid,
    input  wire                    out_north_ready,

    // East Egress
    output wire [DATA_WIDTH-1:0]   out_east_data,
    output wire                    out_east_valid,
    input  wire                    out_east_ready,

    // South Egress
    output wire [DATA_WIDTH-1:0]   out_south_data,
    output wire                    out_south_valid,
    input  wire                    out_south_ready,

    // West Egress
    output wire [DATA_WIDTH-1:0]   out_west_data,
    output wire                    out_west_valid,
    input  wire                    out_west_ready,

    // --------------------------------------------------------------------------
    // Router Diagnostic Status & Reset Handshake
    // --------------------------------------------------------------------------
    output wire [4:0]              status_fifo_full,
    output wire [4:0]              status_fifo_empty,
    output wire [4:0]              status_route_err,
    output wire [4:0]              status_framing_err,
    output wire [4:0]              status_hang_alert,
    output wire                    router_ready
);

    // --------------------------------------------------------------------------
    // Internal Array Signal Packing
    // --------------------------------------------------------------------------
    // Port order: 0:Local, 1:North, 2:East, 3:South, 4:West
    wire [DATA_WIDTH-1:0] in_data_arr  [0:4];
    wire                  in_valid_arr [0:4];
    wire                  in_ready_arr [0:4];

    wire [DATA_WIDTH-1:0] out_data_arr  [0:4];
    wire                  out_valid_arr [0:4];
    wire                  out_ready_arr [0:4];

    // Ingress bindings
    assign in_data_arr[flexnoc_pkg::PORT_LOCAL] = in_local_data;
    assign in_valid_arr[flexnoc_pkg::PORT_LOCAL] = in_local_valid;
    assign in_local_ready           = in_ready_arr[flexnoc_pkg::PORT_LOCAL];

    assign in_data_arr[flexnoc_pkg::PORT_NORTH] = in_north_data;
    assign in_valid_arr[flexnoc_pkg::PORT_NORTH] = in_north_valid;
    assign in_north_ready           = in_ready_arr[flexnoc_pkg::PORT_NORTH];

    assign in_data_arr[flexnoc_pkg::PORT_EAST]  = in_east_data;
    assign in_valid_arr[flexnoc_pkg::PORT_EAST]  = in_east_valid;
    assign in_east_ready            = in_ready_arr[flexnoc_pkg::PORT_EAST];

    assign in_data_arr[flexnoc_pkg::PORT_SOUTH] = in_south_data;
    assign in_valid_arr[flexnoc_pkg::PORT_SOUTH] = in_south_valid;
    assign in_south_ready           = in_ready_arr[flexnoc_pkg::PORT_SOUTH];

    assign in_data_arr[flexnoc_pkg::PORT_WEST]  = in_west_data;
    assign in_valid_arr[flexnoc_pkg::PORT_WEST]  = in_west_valid;
    assign in_west_ready            = in_ready_arr[flexnoc_pkg::PORT_WEST];

    // Egress bindings
    assign out_local_data          = out_data_arr[flexnoc_pkg::PORT_LOCAL];
    assign out_local_valid         = out_valid_arr[flexnoc_pkg::PORT_LOCAL];
    assign out_ready_arr[flexnoc_pkg::PORT_LOCAL] = out_local_ready;

    assign out_north_data          = out_data_arr[flexnoc_pkg::PORT_NORTH];
    assign out_north_valid         = out_valid_arr[flexnoc_pkg::PORT_NORTH];
    assign out_ready_arr[flexnoc_pkg::PORT_NORTH] = out_north_ready;

    assign out_east_data           = out_data_arr[flexnoc_pkg::PORT_EAST];
    assign out_east_valid          = out_valid_arr[flexnoc_pkg::PORT_EAST];
    assign out_ready_arr[flexnoc_pkg::PORT_EAST]  = out_east_ready;

    assign out_south_data          = out_data_arr[flexnoc_pkg::PORT_SOUTH];
    assign out_south_valid         = out_valid_arr[flexnoc_pkg::PORT_SOUTH];
    assign out_ready_arr[flexnoc_pkg::PORT_SOUTH] = out_south_ready;

    assign out_west_data           = out_data_arr[flexnoc_pkg::PORT_WEST];
    assign out_west_valid          = out_valid_arr[flexnoc_pkg::PORT_WEST];
    assign out_ready_arr[flexnoc_pkg::PORT_WEST]  = out_west_ready;

    // --------------------------------------------------------------------------
    // Ingress FIFOs (5x)
    // --------------------------------------------------------------------------
    wire [DATA_WIDTH-1:0] fifo_data  [0:4];
    wire                  fifo_valid [0:4];
    wire                  fifo_ready [0:4];
    wire                  fifo_empty [0:4];
    wire                  fifo_full  [0:4];
    /* verilator lint_off UNUSEDSIGNAL */
    wire [$clog2(FIFO_DEPTH+1)-1:0] fifo_count_unused [0:4];
    /* verilator lint_on UNUSEDSIGNAL */

    assign status_fifo_full  = {fifo_full[4],  fifo_full[3],  fifo_full[2],  fifo_full[1],  fifo_full[0]};
    assign status_fifo_empty = {fifo_empty[4], fifo_empty[3], fifo_empty[2], fifo_empty[1], fifo_empty[0]};

    generate
        for (genvar i = 0; i < 5; i++) begin : gen_input_fifos
            input_fifo #(
                .DATA_WIDTH(DATA_WIDTH),
                .DEPTH(FIFO_DEPTH)
            ) u_input_fifo (
                .clk       (clk),
                .rst_n     (rst_n),
                .push_data (in_data_arr[i]),
                .push_valid(in_valid_arr[i]),
                .push_ready(in_ready_arr[i]),
                .pop_data  (fifo_data[i]),
                .pop_valid (fifo_valid[i]),
                .pop_ready (fifo_ready[i]),
                .empty     (fifo_empty[i]),
                .full      (fifo_full[i]),
                .count     (fifo_count_unused[i])
            );
        end
    endgenerate

    // --------------------------------------------------------------------------
    // Crossbar Switch Internal Connectivity
    // --------------------------------------------------------------------------
    wire [(5*DATA_WIDTH)-1:0] xbar_in_data;
    wire [(5*5)-1:0]          xbar_grant_matrix;
    wire [(5*DATA_WIDTH)-1:0] xbar_out_data;

    generate
        for (genvar i = 0; i < 5; i++) begin : gen_xbar_in_pack
            assign xbar_in_data[(i*DATA_WIDTH) +: DATA_WIDTH] = fifo_data[i];
        end
        for (genvar o = 0; o < 5; o++) begin : gen_xbar_out_unpack
            assign out_data_arr[o] = xbar_out_data[(o*DATA_WIDTH) +: DATA_WIDTH];
        end
    endgenerate

    // ==========================================================================
    // MULTI-FLIT CONTROL PIPELINE (v0.3.0 Mode: MULTI_FLIT_ENABLE == 1)
    // ==========================================================================
    generate
        if (MULTI_FLIT_ENABLE) begin : gen_multi_flit_router
            // Flattened ready vector for easy cross-indexing
            wire [4:0] out_ready_arr_packed = {out_ready_arr[4], out_ready_arr[3], out_ready_arr[2], out_ready_arr[1], out_ready_arr[0]};
            // Ingress Port Controller Signals
            wire [4:0]                  ipc_orc_req        [0:4];
            flexnoc_pkg::flit_type_e    ipc_flit_type      [0:4];
            wire [4:0]                  ipc_fifo_rd_en;
            flexnoc_pkg::ipc_state_e    ipc_state          [0:4];
            /* verilator lint_off UNUSEDSIGNAL */
            wire [4:0]                  ipc_flit_count     [0:4];
            wire [4:0]                  ipc_decoded_len    [0:4];
            wire [7:0]                  ipc_latched_pkt_id [0:4];
            wire [4:0]                  ipc_latched_route  [0:4];
            /* verilator lint_on UNUSEDSIGNAL */
            wire [4:0]                  ipc_framing_err;
            wire [4:0]                  ipc_route_err;

            // Output Reservation Controller Signals
            wire [4:0]                  orc_grant          [0:4];
            wire [4:0]                  orc_out_valid;
            /* verilator lint_off UNUSEDSIGNAL */
            wire [4:0]                  orc_grant_valid;
            wire [2:0]                  orc_grant_idx      [0:4];
            wire [2:0]                  orc_locked_owner   [0:4];
            /* verilator lint_on UNUSEDSIGNAL */
            wire [4:0]                  orc_output_locked;
            wire [4:0]                  orc_hang_alert;

            // Ingress Port Controllers (5x)
            for (genvar i = 0; i < 5; i++) begin : gen_ipcs
                wire [4:0] orc_grant_for_ipc = {orc_grant[4][i], orc_grant[3][i], orc_grant[2][i], orc_grant[1][i], orc_grant[0][i]};

                ingress_port_controller #(
                    .DATA_WIDTH (DATA_WIDTH),
                    .X_WIDTH    (X_WIDTH),
                    .Y_WIDTH    (Y_WIDTH),
                    .ROUTER_X   (ROUTER_X),
                    .ROUTER_Y   (ROUTER_Y),
                    .MESH_WIDTH (MESH_WIDTH),
                    .MESH_HEIGHT(MESH_HEIGHT)
                ) u_ipc (
                    .clk               (clk),
                    .rst_n             (rst_n),
                    .fifo_data         (fifo_data[i]),
                    .fifo_valid        (fifo_valid[i]),
                    .fifo_rd_en        (ipc_fifo_rd_en[i]),
                    .orc_req           (ipc_orc_req[i]),
                    .current_flit_type (ipc_flit_type[i]),
                    .orc_grant         (orc_grant_for_ipc),
                    .egress_ready      (out_ready_arr_packed),
                    .state             (ipc_state[i]),
                    .flit_count        (ipc_flit_count[i]),
                    .decoded_len       (ipc_decoded_len[i]),
                    .latched_pkt_id    (ipc_latched_pkt_id[i]),
                    .latched_route     (ipc_latched_route[i]),
                    .status_framing_err(ipc_framing_err[i]),
                    .status_route_err  (ipc_route_err[i])
                );

                assign fifo_ready[i] = ipc_fifo_rd_en[i];
            end

            // Packed flit types for all 5 inputs: [1:0]=Port0 ... [9:8]=Port4
            wire [9:0] orc_in_flit_types = {ipc_flit_type[4], ipc_flit_type[3], ipc_flit_type[2], ipc_flit_type[1], ipc_flit_type[0]};

            // Output Reservation Controllers (5x)
            for (genvar o = 0; o < 5; o++) begin : gen_orcs
                wire [4:0] req_for_orc = {ipc_orc_req[4][o], ipc_orc_req[3][o], ipc_orc_req[2][o], ipc_orc_req[1][o], ipc_orc_req[0][o]};

                output_reservation_controller #(
                    .NUM_INPUTS         (5),
                    .HANG_TIMEOUT_CYCLES(HANG_TIMEOUT_CYCLES)
                ) u_orc (
                    .clk          (clk),
                    .rst_n        (rst_n),
                    .req          (req_for_orc),
                    .in_flit_type (orc_in_flit_types),
                    .out_ready    (out_ready_arr[o]),
                    .out_valid    (orc_out_valid[o]),
                    .grant        (orc_grant[o]),
                    .grant_valid  (orc_grant_valid[o]),
                    .grant_idx    (orc_grant_idx[o]),
                    .output_locked(orc_output_locked[o]),
                    .locked_owner (orc_locked_owner[o]),
                    .hang_alert   (orc_hang_alert[o])
                );

                assign xbar_grant_matrix[(o*5) +: 5] = orc_grant[o];
                assign out_valid_arr[o]               = orc_out_valid[o];
            end

            // Diagnostics & Status
            assign status_route_err   = ipc_route_err;
            assign status_framing_err = ipc_framing_err;
            assign status_hang_alert  = orc_hang_alert;

            // Router readiness handshake: reset released, all FIFOs empty, all ORCs unlocked, all IPCs in IDLE
            assign router_ready = rst_n &&
                                  (status_fifo_empty == 5'b11111) &&
                                  (orc_output_locked == 5'b00000) &&
                                  (ipc_state[0] == flexnoc_pkg::IPC_IDLE) &&
                                  (ipc_state[1] == flexnoc_pkg::IPC_IDLE) &&
                                  (ipc_state[2] == flexnoc_pkg::IPC_IDLE) &&
                                  (ipc_state[3] == flexnoc_pkg::IPC_IDLE) &&
                                  (ipc_state[4] == flexnoc_pkg::IPC_IDLE);

        end else begin : gen_v02_router
            // ==================================================================
            // BASELINE STATELESS SINGLE-FLIT ROUTER (v0.2.0 Compatibility Mode)
            // ==================================================================
            wire [4:0] rc_req [0:4];
            wire [4:0] rc_err;

            assign status_route_err   = rc_err;
            assign status_framing_err = 5'b00000;
            assign status_hang_alert  = 5'b00000;
            assign router_ready       = rst_n && (status_fifo_empty == 5'b11111);

            for (genvar i = 0; i < 5; i++) begin : gen_v02_route_compute
                wire [X_WIDTH-1:0] dest_x = fifo_data[i][DATA_WIDTH-1 -: X_WIDTH];
                wire [Y_WIDTH-1:0] dest_y = fifo_data[i][DATA_WIDTH-1-X_WIDTH -: Y_WIDTH];

                route_compute #(
                    .X_WIDTH    (X_WIDTH),
                    .Y_WIDTH    (Y_WIDTH),
                    .MESH_WIDTH (MESH_WIDTH),
                    .MESH_HEIGHT(MESH_HEIGHT)
                ) u_route_compute (
                    .curr_x   (X_WIDTH'(ROUTER_X)),
                    .curr_y   (Y_WIDTH'(ROUTER_Y)),
                    .dest_x   (dest_x),
                    .dest_y   (dest_y),
                    .pkt_valid(fifo_valid[i]),
                    .route_req(rc_req[i]),
                    .route_err(rc_err[i])
                );
            end

            logic [4:0] v02_arb_req [0:4];
            wire  [4:0] v02_arb_grant [0:4];
            wire  [4:0] v02_arb_grant_valid;
            /* verilator lint_off UNUSEDSIGNAL */
            wire  [2:0] v02_arb_grant_idx_unused [0:4];
            /* verilator lint_on UNUSEDSIGNAL */

            always_comb begin
                for (int o = 0; o < 5; o++) begin
                    for (int i = 0; i < 5; i++) begin
                        v02_arb_req[o][i] = fifo_valid[i] && rc_req[i][o];
                    end
                end
            end

            for (genvar o = 0; o < 5; o++) begin : gen_v02_arbiters
                wire update_enable = out_valid_arr[o] && out_ready_arr[o];

                round_robin_arbiter #(
                    .NUM_REQS(5)
                ) u_v02_arbiter (
                    .clk          (clk),
                    .rst_n        (rst_n),
                    .req          (v02_arb_req[o]),
                    .update_enable(update_enable),
                    .grant        (v02_arb_grant[o]),
                    .grant_valid  (v02_arb_grant_valid[o]),
                    .grant_idx    (v02_arb_grant_idx_unused[o])
                );

                assign out_valid_arr[o]              = v02_arb_grant_valid[o];
                assign xbar_grant_matrix[(o*5) +: 5] = v02_arb_grant[o];
            end

            // Ingress FIFO Pop Control Logic
            for (genvar i = 0; i < 5; i++) begin : gen_v02_fifo_pop
                logic v02_pop_cond;
                always_comb begin
                    v02_pop_cond = 1'b0;
                    for (int o = 0; o < 5; o++) begin
                        if (v02_arb_grant[o][i] && out_ready_arr[o]) begin
                            v02_pop_cond = 1'b1;
                        end
                    end
                end
                assign fifo_ready[i] = v02_pop_cond;
            end
        end
    endgenerate

    // --------------------------------------------------------------------------
    // Crossbar Switch Instance
    // --------------------------------------------------------------------------
    crossbar_switch #(
        .DATA_WIDTH (DATA_WIDTH),
        .NUM_INPUTS (5),
        .NUM_OUTPUTS(5)
    ) u_crossbar_switch (
        .in_data     (xbar_in_data),
        .grant_matrix(xbar_grant_matrix),
        .out_data    (xbar_out_data)
    );

endmodule

`default_nettype wire
