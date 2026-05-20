`timescale 1ns / 1ps
// ─────────────────────────────────────────────────────────────────
// pe_node.sv  -  Pipelined MAC Processing Element
// Systolic array node: weight-stationary dataflow
// Stage 1: Register multiply product  (1 cycle latency)
// Stage 2: Accumulate into local acc  (combinational within stage)
// Stage 3: Add to incoming chain sum, register sum_out
// INT8 signed inputs → 16-bit product → 32-bit accumulator
// ─────────────────────────────────────────────────────────────────
module pe_node (
    input  logic             clk,
    input  logic             rst_n,   // active-low async reset
    input  logic             clr,     // sync clear: flush for new tile

    // Data inputs
    input  logic signed [7:0]  act_in,  // activation from left neighbour
    input  logic signed [7:0]  wgt_in,  // weight from top neighbour
    input  logic signed [31:0] sum_in,  // partial sum from top neighbour

    // Data outputs
    output logic signed [7:0]  act_out, // pass activation to right
    output logic signed [7:0]  wgt_out, // pass weight to bottom
    output logic signed [31:0] sum_out  // accumulated sum to bottom
);

    // ── Pipeline registers ─────────────────────────────────────────
    logic signed [15:0] product_reg; // Stage 1: INT8×INT8 = INT16
    logic signed [31:0] acc_reg;     // Stage 2: local accumulator

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Async reset - clear everything
            act_out     <= '0;
            wgt_out     <= '0;
            sum_out     <= '0;
            product_reg <= '0;
            acc_reg     <= '0;

        end else if (clr) begin
            // Sync clear - flush for new output tile
            act_out     <= '0;
            wgt_out     <= '0;
            sum_out     <= '0;
            product_reg <= '0;
            acc_reg     <= '0;

        end else begin
            // ── Stage 0: Route activation and weight through ──────────
            act_out <= act_in;   // pass left→right (skewed by 1 cycle)
            wgt_out <= wgt_in;   // pass top→bottom

            // ── Stage 1: Multiply (INT8 × INT8 → INT16) ───────────────
            // Signed multiply: -128×-128=16384, fits in signed 16-bit
            product_reg <= act_in * wgt_in;

            // ── Stage 2: Local accumulate ─────────────────────────────
            // Sign-extend product_reg to 32 bits before adding
            acc_reg <= acc_reg + {{16{product_reg[15]}}, product_reg};

            // ── Stage 3: Chain sum - add local acc to incoming chain ──
            // sum_in comes from PE above; we add our running total
            sum_out <= sum_in + acc_reg;
        end
    end

endmodule