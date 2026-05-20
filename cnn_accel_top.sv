`timescale 1ns / 1ps
// ═══════════════════════════════════════════════════════════════════
// cnn_accel_top.sv  –  Layer 5: Top-Level FSM Controller
//
// Automates the CNN inference process.
// Orchestrates data movement from BRAMs to Systolic Array,
// handles column skewing, captures intermediate results,
// and pipes them through the Post-Processing module.
// ═══════════════════════════════════════════════════════════════════

module cnn_accel_top #(
    parameter int MESH_ROWS = 4,
    parameter int MESH_COLS = 4,
    parameter int CHANNELS  = 4,
    parameter int M         = 16, // Output pixels (4x4)
    parameter int K         = 27, // Dot product length (3x3x3)
    parameter int IN_WIDTH  = 4,
    parameter int IN_HEIGHT = 4
)(
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    output logic done,

    // Expose OUT_BRAM for the testbench to verify
    output logic [7:0] out_bram_read [CHANNELS * (IN_WIDTH/2) * (IN_HEIGHT/2)]
);

    // ── Local parameters ──────────────────────────────────────────
    localparam int TOTAL_SA_CYCLES = K + MESH_COLS - 1;  // 30
    localparam int DRAIN_CYCLES    = MESH_ROWS + 10;      // 14
    localparam int POOL_OUTPUTS    = (IN_WIDTH/2) * (IN_HEIGHT/2); // 4

    // ── BRAMs ──────────────────────────────────────────────────────
    logic signed [7:0]  A_BRAM [0 : M*K - 1];
    logic signed [7:0]  B_BRAM [0 : CHANNELS*K - 1];
    logic signed [31:0] BIAS_BRAM [0 : CHANNELS - 1];
    logic        [7:0]  OUT_BRAM [0 : CHANNELS * POOL_OUTPUTS - 1];

    // Intermediate accumulation buffer
    logic signed [31:0] conv_result [0 : M-1][0 : CHANNELS-1];

    // ── Sub-module signals ─────────────────────────────────────────
    // Systolic Array
    logic sa_clr;
    logic sa_valid_in;
    logic signed [7:0]  sa_left_act [MESH_ROWS];
    logic signed [7:0]  sa_top_wgt  [MESH_COLS];
    logic signed [31:0] sa_bottom_sums [MESH_COLS];
    logic sa_valid_out;

    // Post Processing
    logic pp_valid_in;
    logic signed [31:0] pp_sum_in [CHANNELS];
    logic [$clog2(IN_WIDTH)-1:0]  pp_col;
    logic [$clog2(IN_HEIGHT)-1:0] pp_row;
    logic [7:0] pp_feat_out [CHANNELS];
    logic pp_valid_out;

    // ── Instantiations ─────────────────────────────────────────────
    systolic_array_mesh #(
        .COLUMNS(MESH_COLS), .ROWS(MESH_ROWS)
    ) u_sa (
        .clk(clk), .rst_n(rst_n), .clr(sa_clr),
        .valid_in(sa_valid_in),
        .left_activations(sa_left_act),
        .top_weights(sa_top_wgt),
        .bottom_sums(sa_bottom_sums),
        .valid_out(sa_valid_out)
    );

    post_proc_top #(
        .CHANNELS(CHANNELS),
        .IN_WIDTH(IN_WIDTH), .IN_HEIGHT(IN_HEIGHT)
    ) u_pp (
        .clk(clk), .rst_n(rst_n),
        .valid_in(pp_valid_in),
        .sum_in(pp_sum_in),
        .bias_rom(BIAS_BRAM),
        .col_idx(pp_col), .row_idx(pp_row),
        .feat_out(pp_feat_out),
        .valid_out(pp_valid_out)
    );

    // ── FSM ────────────────────────────────────────────────────────
    typedef enum logic [3:0] {
        ST_IDLE,
        ST_SA_CLEAR,
        ST_SA_CLEAR_WAIT,
        ST_SA_COMPUTE,
        ST_SA_DRAIN,
        ST_SA_CAPTURE,
        ST_PP_FEED,       // Feed conv_result into post-proc
        ST_PP_WAIT,       // Wait for remaining pool outputs
        ST_DONE
    } state_t;

    state_t state, next_state;

    // Counters
    logic [7:0] m_cnt;      // Current output pixel (0..15)
    logic [7:0] t_cnt;      // Compute cycle counter
    logic [7:0] drain_cnt;  // Drain wait counter
    logic [7:0] pp_cnt;     // PP feed counter
    logic [7:0] pool_idx;   // Pool output capture index
    logic [7:0] pp_wait_cnt; // PP drain wait counter

    // ── Pool output capture (always active, state-independent) ────
    // This fires whenever pp_valid_out pulses, regardless of FSM state.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pool_idx <= 0;
        end else begin
            if (state == ST_IDLE && start) begin
                pool_idx <= 0;  // Reset on new inference
            end else if (pp_valid_out) begin
                for (int ch = 0; ch < CHANNELS; ch++) begin
                    OUT_BRAM[ch * POOL_OUTPUTS + pool_idx] <= pp_feat_out[ch];
                end
                pool_idx <= pool_idx + 1;
            end
        end
    end

    // ── FSM Sequential ─────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= ST_IDLE;
            m_cnt      <= 0;
            t_cnt      <= 0;
            drain_cnt  <= 0;
            pp_cnt     <= 0;
            pp_wait_cnt <= 0;
        end else begin
            state <= next_state;

            case (state)
                ST_IDLE: begin
                    if (start) begin
                        m_cnt      <= 0;
                        pp_cnt     <= 0;
                        pp_wait_cnt <= 0;
                    end
                end

                ST_SA_CLEAR: begin
                    t_cnt <= 0;
                end

                ST_SA_COMPUTE: begin
                    t_cnt <= t_cnt + 1;
                end

                ST_SA_DRAIN: begin
                    drain_cnt <= drain_cnt + 1;
                end

                ST_SA_CAPTURE: begin
                    for (int ch = 0; ch < CHANNELS; ch++) begin
                        conv_result[m_cnt][ch] <= sa_bottom_sums[ch];
                    end
                    $display("[FSM] Captured pixel %0d", m_cnt);
                    m_cnt     <= m_cnt + 1;
                    drain_cnt <= 0;
                end

                ST_PP_FEED: begin
                    pp_cnt <= pp_cnt + 1;
                end

                ST_PP_WAIT: begin
                    pp_wait_cnt <= pp_wait_cnt + 1;
                end
            endcase
        end
    end

    // ── FSM Combinational (next-state) ─────────────────────────────
    always_comb begin
        next_state = state;

        case (state)
            ST_IDLE: begin
                if (start) next_state = ST_SA_CLEAR;
            end

            ST_SA_CLEAR: begin
                next_state = ST_SA_CLEAR_WAIT;
            end

            ST_SA_CLEAR_WAIT: begin
                next_state = ST_SA_COMPUTE;
            end

            ST_SA_COMPUTE: begin
                // FIX: was K+MESH_COLS-2 (28), need K+MESH_COLS-1 (29) for 30 cycles
                if (t_cnt == TOTAL_SA_CYCLES - 1)
                    next_state = ST_SA_DRAIN;
            end

            ST_SA_DRAIN: begin
                if (drain_cnt == DRAIN_CYCLES - 1)
                    next_state = ST_SA_CAPTURE;
            end

            ST_SA_CAPTURE: begin
                if (m_cnt == M - 1)
                    next_state = ST_PP_FEED;
                else
                    next_state = ST_SA_CLEAR;
            end

            ST_PP_FEED: begin
                if (pp_cnt == M - 1)
                    next_state = ST_PP_WAIT;
            end

            ST_PP_WAIT: begin
                // Wait until all pool outputs captured OR timeout
                if (pool_idx >= POOL_OUTPUTS) begin
                    $display("[FSM] All pool outputs captured!");
                    next_state = ST_DONE;
                end else if (pp_wait_cnt >= 50) begin
                    $display("[FSM] Timeout in ST_PP_WAIT! pool_idx=%0d", pool_idx);
                    next_state = ST_DONE;
                end
            end

            ST_DONE: begin
                // Stay
            end
        endcase
    end

    // ── Datapath Control ───────────────────────────────────────────
    always_comb begin
        // Defaults
        sa_clr      = 0;
        sa_valid_in = 0;
        for (int i = 0; i < MESH_ROWS; i++) sa_left_act[i] = 8'sd0;
        for (int i = 0; i < MESH_COLS; i++) sa_top_wgt[i]  = 8'sd0;

        pp_valid_in = 0;
        pp_col      = '0;
        pp_row      = '0;
        for (int i = 0; i < CHANNELS; i++) pp_sum_in[i] = 32'sd0;
        done        = 0;

        case (state)
            ST_SA_CLEAR: begin
                sa_clr = 1;
            end

            ST_SA_COMPUTE: begin
                sa_valid_in = 1;

                // Activation: row 0 gets A[m][t], others get 0
                if (t_cnt < K)
                    sa_left_act[0] = A_BRAM[m_cnt * K + t_cnt];

                // Weights with column skewing (proven in Layer 4)
                for (int c = 0; c < MESH_COLS; c++) begin
                    int t_skewed = int'(t_cnt) - c;
                    if (t_skewed >= 0 && t_skewed < K)
                        sa_top_wgt[c] = B_BRAM[c * K + t_skewed];
                end
            end

            ST_PP_FEED: begin
                pp_valid_in = 1;
                pp_col = pp_cnt[$clog2(IN_WIDTH)-1:0];
                pp_row = pp_cnt[$clog2(IN_HEIGHT)+$clog2(IN_WIDTH)-1:$clog2(IN_WIDTH)];
                for (int ch = 0; ch < CHANNELS; ch++) begin
                    pp_sum_in[ch] = conv_result[pp_cnt][ch];
                end
            end

            ST_DONE: begin
                done = 1;
            end
        endcase
    end

    // ── Export OUT_BRAM to testbench ───────────────────────────────
    always_comb begin
        for (int i = 0; i < CHANNELS * POOL_OUTPUTS; i++) begin
            out_bram_read[i] = OUT_BRAM[i];
        end
    end

endmodule
