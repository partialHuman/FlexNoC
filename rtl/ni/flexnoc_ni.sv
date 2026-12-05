// ==============================================================================
// File: flexnoc_ni.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: FlexNoC v0.3.0 Network Interface (NI).
//              C3 Scope: Complete TX path (TX_IDLE, TX_COLLECT, TX_ABORT,
//              TX_INJECT), F-R3-01 timeout-boundary priority, C1 tx_pkt_buffer
//              integration, and C2 tx_skid_buffer integration.
//              RX interface boundary is declared as a safe C4 shell (tied off).
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module flexnoc_ni #(
    parameter int unsigned DATA_WIDTH            = flexnoc_pkg::DEFAULT_FLIT_WIDTH,
    parameter int unsigned X_WIDTH               = flexnoc_pkg::DEFAULT_X_WIDTH,
    parameter int unsigned Y_WIDTH               = flexnoc_pkg::DEFAULT_Y_WIDTH,
    parameter int unsigned FIFO_DEPTH            = flexnoc_pkg::DEFAULT_FIFO_DEPTH,
    parameter int unsigned PKT_BUF_DEPTH         = flexnoc_pkg::MAX_PKT_LEN,
    parameter int unsigned NI_NODE_X             = 0,
    parameter int unsigned NI_NODE_Y             = 0,
    parameter int unsigned MESH_WIDTH            = 2,
    parameter int unsigned MESH_HEIGHT           = 2,
    parameter int unsigned ENDPOINT_HANG_TIMEOUT = 500
)(
    input  wire                                           clk,
    input  wire                                           rst_n,

    // --------------------------------------------------------------------------
    // Endpoint Transmit (TX) Interface
    // --------------------------------------------------------------------------
    input  wire                                           tx_req_valid,
    output wire                                           tx_req_ready,
    input  wire [X_WIDTH-1:0]                             tx_dest_x,
    input  wire [Y_WIDTH-1:0]                             tx_dest_y,
    input  wire [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0]   tx_pkt_id,
    input  wire [flexnoc_pkg::DECODED_LEN_WIDTH-1:0]      tx_len,
    input  wire [flexnoc_pkg::SINGLE_PAYLOAD_WIDTH-1:0]   tx_head_payload,

    input  wire                                           tx_data_valid,
    output wire                                           tx_data_ready,
    input  wire [flexnoc_pkg::STREAM_PAYLOAD_WIDTH-1:0]   tx_data,

    output logic                                          tx_done,
    output logic                                          tx_error,

    // --------------------------------------------------------------------------
    // Endpoint Receive (RX) Interface (C4 Boundary Shell — Tied Off in C3)
    // --------------------------------------------------------------------------
    /* verilator lint_off UNUSEDSIGNAL */
    output wire                                           rx_rsp_valid,
    input  wire                                           rx_rsp_ready,
    output wire [X_WIDTH-1:0]                             rx_src_x,
    output wire [Y_WIDTH-1:0]                             rx_src_y,
    output wire [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0]   rx_pkt_id,
    output wire [flexnoc_pkg::DECODED_LEN_WIDTH-1:0]      rx_len,
    output wire [flexnoc_pkg::SINGLE_PAYLOAD_WIDTH-1:0]   rx_head_payload,

    output wire                                           rx_data_valid,
    input  wire                                           rx_data_ready,
    output wire [flexnoc_pkg::STREAM_PAYLOAD_WIDTH-1:0]   rx_data,
    output wire                                           rx_last,
    output wire                                           rx_error,
    /* verilator lint_on UNUSEDSIGNAL */

    // --------------------------------------------------------------------------
    // Router Local Port Interface
    // --------------------------------------------------------------------------
    output wire [DATA_WIDTH-1:0]                          in_local_data,
    output wire                                           in_local_valid,
    input  wire                                           in_local_ready,

    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [DATA_WIDTH-1:0]                          out_local_data,
    input  wire                                           out_local_valid,
    /* verilator lint_on UNUSEDSIGNAL */
    output wire                                           out_local_ready,

    // --------------------------------------------------------------------------
    // Readiness & Diagnostics
    // --------------------------------------------------------------------------
    input  wire                                           system_init_done,
    output wire                                           ni_ready,
    output wire [3:0]                                     status_framing_err,
    output wire                                           status_tx_busy,
    output wire                                           status_rx_busy
);

    // --------------------------------------------------------------------------
    // Compile-time Parameter Validation
    // --------------------------------------------------------------------------
    /* verilator lint_off UNUSEDPARAM */
    localparam int unsigned _UNUSED_FIFO_DEPTH = FIFO_DEPTH;
    /* verilator lint_on UNUSEDPARAM */

    initial begin
        if (DATA_WIDTH != flexnoc_pkg::DEFAULT_FLIT_WIDTH) begin
            $fatal(1, "[flexnoc_ni] DATA_WIDTH must be 32. Provided = %0d", DATA_WIDTH);
        end
        if (PKT_BUF_DEPTH < flexnoc_pkg::MAX_PKT_LEN) begin
            $fatal(1, "[flexnoc_ni] PKT_BUF_DEPTH must be >= MAX_PKT_LEN (16). Provided = %0d", PKT_BUF_DEPTH);
        end
        if (ENDPOINT_HANG_TIMEOUT < 1) begin
            $fatal(1, "[flexnoc_ni] ENDPOINT_HANG_TIMEOUT must be >= 1. Provided = %0d", ENDPOINT_HANG_TIMEOUT);
        end
    end

    // --------------------------------------------------------------------------
    // TX State Machine & Internal Signals
    // --------------------------------------------------------------------------
    typedef enum logic [1:0] {
        TX_IDLE    = 2'd0,
        TX_COLLECT = 2'd1,
        TX_ABORT   = 2'd2,
        TX_INJECT  = 2'd3
    } tx_state_e;

    localparam int unsigned WD_WIDTH = $clog2(ENDPOINT_HANG_TIMEOUT + 1);

    tx_state_e                                           tx_state;
    logic [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0]        tx_latched_pid;
    logic [flexnoc_pkg::DECODED_LEN_WIDTH-1:0]           tx_latched_len;
    logic [flexnoc_pkg::FLIT_COUNT_WIDTH-1:0]            collect_idx;
    logic [WD_WIDTH-1:0]                                 watchdog_cnt;

    // C1 TX Packet Buffer Signals
    logic [DATA_WIDTH-1:0]                               pkt_buf_push_data;
    logic                                                pkt_buf_push_valid;
    wire                                                 pkt_buf_push_ready;
    wire  [DATA_WIDTH-1:0]                               pkt_buf_pop_data;
    wire                                                 pkt_buf_pop_valid;
    wire                                                 pkt_buf_pop_ready;
    wire                                                 pkt_buf_empty;
    /* verilator lint_off UNUSEDSIGNAL */
    wire                                                 pkt_buf_full;
    wire  [$clog2(PKT_BUF_DEPTH+1)-1:0]                  pkt_buf_count;
    /* verilator lint_on UNUSEDSIGNAL */
    wire                                                 pkt_buf_flush;

    // C2 TX Skid Buffer Signals
    wire                                                 skid_in_valid;
    wire                                                 skid_in_ready;
    wire                                                 skid_empty;
    /* verilator lint_off UNUSEDSIGNAL */
    wire                                                 skid_full;
    /* verilator lint_on UNUSEDSIGNAL */
    wire  [1:0]                                          skid_count;
    wire                                                 skid_valid;

    assign skid_valid = !skid_empty;

    // --------------------------------------------------------------------------
    // Request & Handshake Validation Equations
    // --------------------------------------------------------------------------
    wire tx_req_valid_len  = (tx_len >= flexnoc_pkg::DECODED_LEN_WIDTH'(flexnoc_pkg::MIN_PKT_LEN)) &&
                             (tx_len <= flexnoc_pkg::DECODED_LEN_WIDTH'(flexnoc_pkg::MAX_PKT_LEN));
    wire tx_req_valid_dest = (32'(tx_dest_x) < MESH_WIDTH) &&
                             (32'(tx_dest_y) < MESH_HEIGHT);
    wire tx_req_legal      = tx_req_valid_len && tx_req_valid_dest;

    assign tx_req_ready  = system_init_done && (tx_state == TX_IDLE) && pkt_buf_empty && !skid_valid;
    assign tx_data_ready = (tx_state == TX_COLLECT) && pkt_buf_push_ready;

    wire tx_req_fire     = tx_req_valid  && tx_req_ready;
    wire tx_data_fire    = tx_data_valid && tx_data_ready;
    wire watchdog_hit    = (tx_state == TX_COLLECT) && (watchdog_cnt == WD_WIDTH'(ENDPOINT_HANG_TIMEOUT));
    wire local_tail_fire = (tx_state == TX_INJECT) && pkt_buf_empty && (skid_count == 2'd1) &&
                           in_local_valid && in_local_ready;

    // --------------------------------------------------------------------------
    // Combinational Packet Buffer Push & Skid Injection Routing
    // --------------------------------------------------------------------------
    assign pkt_buf_flush = (tx_state == TX_ABORT);

    always_comb begin
        pkt_buf_push_valid = 1'b0;
        pkt_buf_push_data  = {DATA_WIDTH{1'b0}};

        if ((tx_state == TX_IDLE) && tx_req_fire && tx_req_legal) begin
            pkt_buf_push_valid = 1'b1;
            if (tx_len == flexnoc_pkg::DECODED_LEN_WIDTH'(1)) begin
                pkt_buf_push_data = {
                    flexnoc_pkg::FLIT_SINGLE,
                    tx_dest_x,
                    tx_dest_y,
                    X_WIDTH'(NI_NODE_X),
                    Y_WIDTH'(NI_NODE_Y),
                    tx_pkt_id,
                    tx_head_payload
                };
            end else begin
                pkt_buf_push_data = {
                    flexnoc_pkg::FLIT_HEAD,
                    tx_dest_x,
                    tx_dest_y,
                    X_WIDTH'(NI_NODE_X),
                    Y_WIDTH'(NI_NODE_Y),
                    tx_pkt_id,
                    flexnoc_pkg::encode_pkt_len(tx_len),
                    tx_head_payload[flexnoc_pkg::HEAD_PAYLOAD_WIDTH-1:0]
                };
            end
        end else if ((tx_state == TX_COLLECT) && tx_data_fire) begin
            pkt_buf_push_valid = 1'b1;
            if (collect_idx == tx_latched_len) begin
                pkt_buf_push_data = {flexnoc_pkg::FLIT_TAIL, tx_latched_pid, tx_data};
            end else begin
                pkt_buf_push_data = {flexnoc_pkg::FLIT_BODY, tx_latched_pid, tx_data};
            end
        end
    end

    // Autonomous TX_INJECT -> Skid -> Router Local Port
    assign skid_in_valid     = (tx_state == TX_INJECT) && pkt_buf_pop_valid;
    assign pkt_buf_pop_ready = (tx_state == TX_INJECT) && skid_in_ready;

    // --------------------------------------------------------------------------
    // C1 TX Packet Buffer Instance
    // --------------------------------------------------------------------------
    tx_pkt_buffer #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH     (PKT_BUF_DEPTH)
    ) u_tx_pkt_buf (
        .clk       (clk),
        .rst_n     (rst_n),
        .flush     (pkt_buf_flush),
        .push_data (pkt_buf_push_data),
        .push_valid(pkt_buf_push_valid),
        .push_ready(pkt_buf_push_ready),
        .pop_data  (pkt_buf_pop_data),
        .pop_valid (pkt_buf_pop_valid),
        .pop_ready (pkt_buf_pop_ready),
        .empty     (pkt_buf_empty),
        .full      (pkt_buf_full),
        .count     (pkt_buf_count)
    );

    // --------------------------------------------------------------------------
    // C2 Two-Entry TX Skid Buffer Instance
    // --------------------------------------------------------------------------
    tx_skid_buffer #(
        .DATA_WIDTH(DATA_WIDTH)
    ) u_tx_skid (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_data  (pkt_buf_pop_data),
        .in_valid (skid_in_valid),
        .in_ready (skid_in_ready),
        .out_data (in_local_data),
        .out_valid(in_local_valid),
        .out_ready(in_local_ready),
        .empty    (skid_empty),
        .full     (skid_full),
        .count    (skid_count)
    );

    // --------------------------------------------------------------------------
    // TX Sequential FSM & F-R3-01 Watchdog Priority
    // --------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state       <= TX_IDLE;
            tx_latched_pid <= '0;
            tx_latched_len <= '0;
            collect_idx    <= '0;
            watchdog_cnt   <= '0;
            tx_done        <= 1'b0;
            tx_error       <= 1'b0;
        end else begin
            // Default 1-cycle completion/error pulses
            tx_done  <= 1'b0;
            tx_error <= 1'b0;

            case (tx_state)
                TX_IDLE: begin
                    watchdog_cnt <= '0;
                    if (tx_req_fire) begin
                        if (!tx_req_legal) begin
                            tx_error <= 1'b1;
                            tx_state <= TX_IDLE;
                        end else begin
                            tx_latched_pid <= tx_pkt_id;
                            tx_latched_len <= tx_len;
                            if (tx_len == flexnoc_pkg::DECODED_LEN_WIDTH'(1)) begin
                                tx_state <= TX_INJECT;
                            end else begin
                                collect_idx <= flexnoc_pkg::FLIT_COUNT_WIDTH'(2);
                                tx_state    <= TX_COLLECT;
                            end
                        end
                    end
                end

                TX_COLLECT: begin
                    // F-R3-01 Priority:
                    //   1. !rst_n (above)
                    //   2. tx_data_fire (strictly beats watchdog_hit)
                    //   3. !tx_data_fire && watchdog_hit
                    //   4. Increment watchdog_cnt
                    if (tx_data_fire) begin
                        watchdog_cnt <= '0;
                        if (collect_idx == tx_latched_len) begin
                            tx_state <= TX_INJECT;
                        end else begin
                            collect_idx <= collect_idx + 1'b1;
                        end
                    end else if (watchdog_hit) begin
                        watchdog_cnt <= '0;
                        tx_error     <= 1'b1;
                        tx_state     <= TX_ABORT;
                    end else begin
                        watchdog_cnt <= watchdog_cnt + 1'b1;
                    end
                end

                TX_ABORT: begin
                    // pkt_buf_flush=1 synchronously clears u_tx_pkt_buf on this posedge
                    watchdog_cnt <= '0;
                    tx_state     <= TX_IDLE;
                end

                TX_INJECT: begin
                    if (local_tail_fire) begin
                        tx_done  <= 1'b1;
                        tx_state <= TX_IDLE;
                    end
                end

                default: begin
                    tx_state <= TX_IDLE;
                end
            endcase
        end
    end

    // --------------------------------------------------------------------------
    // Readiness, Status & C4 RX Boundary Tie-Offs
    // --------------------------------------------------------------------------
    assign ni_ready           = rst_n && (tx_state == TX_IDLE) && pkt_buf_empty && !skid_valid;
    assign status_tx_busy     = (tx_state != TX_IDLE) || !pkt_buf_empty || skid_valid;

    assign rx_rsp_valid       = 1'b0;
    assign rx_src_x           = {X_WIDTH{1'b0}};
    assign rx_src_y           = {Y_WIDTH{1'b0}};
    assign rx_pkt_id          = {flexnoc_pkg::DEFAULT_PKT_ID_WIDTH{1'b0}};
    assign rx_len             = {flexnoc_pkg::DECODED_LEN_WIDTH{1'b0}};
    assign rx_head_payload    = {flexnoc_pkg::SINGLE_PAYLOAD_WIDTH{1'b0}};
    assign rx_data_valid      = 1'b0;
    assign rx_data            = {flexnoc_pkg::STREAM_PAYLOAD_WIDTH{1'b0}};
    assign rx_last            = 1'b0;
    assign rx_error           = 1'b0;
    assign out_local_ready    = 1'b0;
    assign status_framing_err = flexnoc_pkg::ANOM_NONE;
    assign status_rx_busy     = 1'b0;

    // --------------------------------------------------------------------------
    // Simulation Invariants
    // --------------------------------------------------------------------------
    `ifndef SYNTHESIS
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // No checks during reset
        end else begin
            if (tx_done && tx_error) begin
                $error("[flexnoc_ni] Protocol violation: tx_done and tx_error asserted simultaneously.");
            end
            if ((tx_state == TX_COLLECT || tx_state == TX_ABORT) && in_local_valid) begin
                $error("[flexnoc_ni] Admission violation: in_local_valid active during TX_COLLECT/TX_ABORT.");
            end
        end
    end
    `endif

endmodule : flexnoc_ni

`default_nettype wire
