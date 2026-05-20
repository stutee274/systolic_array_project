`timescale 1ns / 1ps
// ─────────────────────────────────────────────────────────────────
// systolic_array_mesh.sv  -  N×N PE grid, weight-stationary
// Activations flow left→right, weights flow top→bottom,
// partial sums accumulate top→bottom and are read at bottom row.
// valid_out pulses after ROWS+2 cycles (pipeline fill latency).
// ─────────────────────────────────────────────────────────────────
module systolic_array_mesh #(
    parameter int COLUMNS = 4,
    parameter int ROWS    = 4
)(
    input  logic             clk,
    input  logic             rst_n,
    input  logic             clr,
    input  logic             valid_in,                      // NEW

    input  logic signed [7:0]  left_activations [ROWS],
    input  logic signed [7:0]  top_weights      [COLUMNS],

    output logic signed [31:0] bottom_sums      [COLUMNS],
    output logic               valid_out                   // NEW
);

    // ── Internal mesh interconnect ────────────────────────────────
    logic signed [7:0]  act_w [ROWS][COLUMNS+1];  // horizontal activation wires
    logic signed [7:0]  wgt_w [ROWS+1][COLUMNS];  // vertical weight wires
    logic signed [31:0] sum_w [ROWS+1][COLUMNS];  // vertical sum chain wires

    // ── Boundary connections ──────────────────────────────────────
    genvar r, c;
    generate
        for (r = 0; r < ROWS; r++) begin : act_boundary
            assign act_w[r][0] = left_activations[r];
        end
        for (c = 0; c < COLUMNS; c++) begin : wgt_boundary
            assign wgt_w[0][c] = top_weights[c];
            assign sum_w[0][c] = 32'sd0;          // top row gets zero sum
            assign bottom_sums[c] = sum_w[ROWS][c];
        end
    endgenerate

    // ── PE grid instantiation ─────────────────────────────────────
    generate
        for (r = 0; r < ROWS; r++) begin : row_gen
            for (c = 0; c < COLUMNS; c++) begin : col_gen
                pe_node pe_inst (
                    .clk    (clk),
                    .rst_n  (rst_n),
                    .clr    (clr),
                    .act_in (act_w[r][c]),
                    .wgt_in (wgt_w[r][c]),
                    .sum_in (sum_w[r][c]),
                    .act_out(act_w[r][c+1]),
                    .wgt_out(wgt_w[r+1][c]),
                    .sum_out(sum_w[r+1][c])
                );
            end
        end
    endgenerate

    // ── Valid shift register - tracks pipeline fill latency ───────
    // ROWS pipeline stages + 2 internal PE stages = ROWS+2 cycles
    logic [ROWS+1:0] valid_sr;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) valid_sr <= '0;
        else if (clr) valid_sr <= '0;
        else          valid_sr <= {valid_sr[ROWS:0], valid_in};
    end
    assign valid_out = valid_sr[ROWS+1];

endmodule