// ==============================================================================
// File: tx_pkt_buffer.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Synchronous First-Word Fall-Through (FWFT) TX packet admission
//              buffer (default DEPTH=16, DATA_WIDTH=32) with synchronous flush
//              for local TX_ABORT recovery.
//              Semantics:
//                - FWFT read: When !empty, pop_valid=1 and pop_data=mem[rd_ptr]
//                  are presented continuously and remain stable until pop_fire.
//                - When empty, pop_valid=0 and pop_data='0 (no stale data).
//                - Reset: Active-low async-assert / sync-release (negedge rst_n)
//                  matching input_fifo.sv and flexnoc_router.sv.
//                - Combinational isolation: push_ready = !full depends strictly
//                  on registered buf_count (no combinational path from pop_ready).
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module tx_pkt_buffer #(
    parameter int unsigned DATA_WIDTH = 32,
    parameter int unsigned DEPTH      = 16
)(
    input  wire                        clk,
    input  wire                        rst_n,

    // Synchronous local abort flush
    input  wire                        flush,

    // Ingress (Push) Interface
    input  wire [DATA_WIDTH-1:0]       push_data,
    input  wire                        push_valid,
    output wire                        push_ready,

    // Egress (Pop) Interface (FWFT)
    output wire [DATA_WIDTH-1:0]       pop_data,
    output wire                        pop_valid,
    input  wire                        pop_ready,

    // Status Flags
    output wire                        empty,
    output wire                        full,
    output wire [$clog2(DEPTH+1)-1:0]  count
);

    // --------------------------------------------------------------------------
    // Compile-time Parameter Validation
    // --------------------------------------------------------------------------
    initial begin
        if (DEPTH < 2) begin
            $fatal(1, "[tx_pkt_buffer] DEPTH must be at least 2. Provided DEPTH = %0d", DEPTH);
        end
        if (DATA_WIDTH < 1) begin
            $fatal(1, "[tx_pkt_buffer] DATA_WIDTH must be at least 1. Provided DATA_WIDTH = %0d", DATA_WIDTH);
        end
    end

    // --------------------------------------------------------------------------
    // Local Parameters and Registers
    // --------------------------------------------------------------------------
    localparam int unsigned ADDR_WIDTH  = (DEPTH > 1) ? $clog2(DEPTH) : 1;
    localparam int unsigned COUNT_WIDTH = $clog2(DEPTH + 1);

    logic [DATA_WIDTH-1:0]  mem [0:DEPTH-1];
    logic [ADDR_WIDTH-1:0]  wr_ptr;
    logic [ADDR_WIDTH-1:0]  rd_ptr;
    logic [COUNT_WIDTH-1:0] buf_count;

    // Handshake qualifiers
    wire push_fire = push_valid && push_ready;
    wire pop_fire  = pop_valid  && pop_ready;

    // Registered-status outputs (no combinational loop from pop_ready)
    assign empty      = (buf_count == {COUNT_WIDTH{1'b0}});
    assign full       = (buf_count == COUNT_WIDTH'(DEPTH));
    assign push_ready = !full;
    assign pop_valid  = !empty;
    assign count      = buf_count;

    // FWFT output: mask with zero when empty to prevent stale data exposure
    assign pop_data   = empty ? {DATA_WIDTH{1'b0}} : mem[rd_ptr];

    // --------------------------------------------------------------------------
    // Sequential Storage, Pointers, and Occupancy
    // --------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr    <= {ADDR_WIDTH{1'b0}};
            rd_ptr    <= {ADDR_WIDTH{1'b0}};
            buf_count <= {COUNT_WIDTH{1'b0}};
        end else if (flush) begin
            wr_ptr    <= {ADDR_WIDTH{1'b0}};
            rd_ptr    <= {ADDR_WIDTH{1'b0}};
            buf_count <= {COUNT_WIDTH{1'b0}};
        end else begin
            // Write on accepted push
            if (push_fire) begin
                mem[wr_ptr] <= push_data;
                if (wr_ptr == ADDR_WIDTH'(DEPTH - 1)) begin
                    wr_ptr <= {ADDR_WIDTH{1'b0}};
                end else begin
                    wr_ptr <= wr_ptr + 1'b1;
                end
            end

            // Read pointer advance on accepted pop
            if (pop_fire) begin
                if (rd_ptr == ADDR_WIDTH'(DEPTH - 1)) begin
                    rd_ptr <= {ADDR_WIDTH{1'b0}};
                end else begin
                    rd_ptr <= rd_ptr + 1'b1;
                end
            end

            // Occupancy update
            case ({push_fire, pop_fire})
                2'b10:   buf_count <= buf_count + 1'b1;
                2'b01:   buf_count <= buf_count - 1'b1;
                default: buf_count <= buf_count; // 2'b00 idle or 2'b11 simultaneous
            endcase
        end
    end

    // --------------------------------------------------------------------------
    // Simulation Invariant Checks
    // --------------------------------------------------------------------------
    `ifndef SYNTHESIS
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // No checks during active reset
        end else if (!flush) begin
            if (push_valid && !push_ready && pop_fire === 1'b0 && full !== 1'b1) begin
                $error("[tx_pkt_buffer] Invariant failure: push_ready low when not full.");
            end
            if (buf_count > COUNT_WIDTH'(DEPTH)) begin
                $error("[tx_pkt_buffer] Overflow: buf_count=%0d > DEPTH=%0d", buf_count, DEPTH);
            end
        end
    end
    `endif

endmodule : tx_pkt_buffer

`default_nettype wire
