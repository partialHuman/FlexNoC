// ==============================================================================
// File: tx_skid_buffer.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Two-entry registered TX skid buffer decoupling the 16-flit
//              complete-packet admission buffer (tx_pkt_buffer) from the
//              router Local ingress port (in_local_*).
//
//              Architectural Distinction vs. C1 (tx_pkt_buffer):
//                - tx_pkt_buffer (C1) is a 16-flit flushable Store-and-Forward
//                  packet admission buffer used during TX_COLLECT/TX_INJECT.
//                - tx_skid_buffer (C2) is a 2-entry non-flushable registered
//                  pipeline decoupling stage at the router boundary.
//
//              Registered-Ready & No-Combinational-Path Contract:
//                - in_ready  = !full  = (skid_count < 2'd2)
//                - out_valid = !empty = (skid_count > 2'd0)
//                - out_data  = empty ? '0 : mem[rd_ptr]
//                - Zero combinational path from out_ready to in_ready.
//                - Zero combinational fall-through from in_data to out_data.
//                - At occupancy=1, simultaneous push and pop both fire (2'b11),
//                  sustaining 1 flit/cycle throughput.
//                - At occupancy=2 (full), in_ready=0 strictly (no out_ready
//                  bypass), so pop fires (2 -> 1) while upstream holds in_valid.
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module tx_skid_buffer #(
    parameter int unsigned DATA_WIDTH = 32
)(
    input  wire                   clk,
    input  wire                   rst_n,

    // Upstream (Push) Interface
    input  wire [DATA_WIDTH-1:0]  in_data,
    input  wire                   in_valid,
    output wire                   in_ready,

    // Downstream (Pop) Interface
    output wire [DATA_WIDTH-1:0]  out_data,
    output wire                   out_valid,
    input  wire                   out_ready,

    // Status Flags
    output wire                   empty,
    output wire                   full,
    output wire [1:0]             count
);

    // --------------------------------------------------------------------------
    // Compile-time Parameter Validation
    // --------------------------------------------------------------------------
    initial begin
        if (DATA_WIDTH < 1) begin
            $fatal(1, "[tx_skid_buffer] DATA_WIDTH must be at least 1. Provided = %0d", DATA_WIDTH);
        end
    end

    // --------------------------------------------------------------------------
    // Storage, Pointers (1-bit), and Occupancy Counter (2-bit: 0..2)
    // --------------------------------------------------------------------------
    logic [DATA_WIDTH-1:0] mem [0:1];
    logic                  wr_ptr;
    logic                  rd_ptr;
    logic [1:0]            skid_count;

    // Handshake qualifiers
    wire push_fire = in_valid  && in_ready;
    wire pop_fire  = out_valid && out_ready;

    // Strictly registered-status outputs (no combinational path from out_ready)
    assign empty     = (skid_count == 2'd0);
    assign full      = (skid_count == 2'd2);
    assign in_ready  = !full;
    assign out_valid = !empty;
    assign count     = skid_count;

    // Mask output with zero when empty (no stale or invalid data exposed)
    assign out_data  = empty ? {DATA_WIDTH{1'b0}} : mem[rd_ptr];

    // --------------------------------------------------------------------------
    // Sequential Storage, Pointer Wraparound, and Occupancy Update
    // --------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr     <= 1'b0;
            rd_ptr     <= 1'b0;
            skid_count <= 2'd0;
        end else begin
            if (push_fire) begin
                mem[wr_ptr] <= in_data;
                wr_ptr      <= ~wr_ptr;
            end

            if (pop_fire) begin
                rd_ptr <= ~rd_ptr;
            end

            case ({push_fire, pop_fire})
                2'b10:   skid_count <= skid_count + 2'd1;
                2'b01:   skid_count <= skid_count - 2'd1;
                default: skid_count <= skid_count; // 2'b00 idle or 2'b11 simultaneous
            endcase
        end
    end

    // --------------------------------------------------------------------------
    // Simulation Invariant Checks
    // --------------------------------------------------------------------------
    `ifndef SYNTHESIS
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // No checks during reset
        end else if (skid_count > 2'd2) begin
            $error("[tx_skid_buffer] Overflow: skid_count=%0d > 2", skid_count);
        end
    end
    `endif

endmodule : tx_skid_buffer

`default_nettype wire
