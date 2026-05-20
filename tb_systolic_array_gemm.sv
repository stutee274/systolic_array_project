`timescale 1ns / 1ps
// ═══════════════════════════════════════════════════════════════════
// tb_systolic_array_gemm.sv  –  Layer 4: System-Level Verification
//
// End-to-end test: Systolic Array → Post-Processing → Final Output
// Reads hex files, feeds the systolic array hardware, pipes results
// through bias+relu+maxpool, verifies against Python golden model.
//
// GEMM: C[16×4] = A[16×27] × B[4×27]^T
// Strategy: Process one output pixel at a time.
//   - For each of 16 output pixels:
//     1. Clear the array
//     2. Stream K=27 dot-product elements through row 0
//     3. Capture bottom_sums after pipeline drain
//     4. Feed result into post_proc_top
// ═══════════════════════════════════════════════════════════════════

module tb_systolic_array_gemm;

    // ── Parameters ─────────────────────────────────────────────────
    localparam int MESH_ROWS  = 4;
    localparam int MESH_COLS  = 4;
    localparam int CHANNELS   = MESH_COLS;

    // Conv geometry
    localparam int C_IN  = 3;
    localparam int K_H = 3, K_W = 3;
    localparam int IMG_H = 6, IMG_W = 6;
    localparam int OH = IMG_H - K_H + 1;   // 4
    localparam int OW = IMG_W - K_W + 1;   // 4
    localparam int M  = OH * OW;            // 16 output pixels
    localparam int K  = C_IN * K_H * K_W;  // 27 dot-product length

    // Post-proc geometry
    localparam int IN_WIDTH  = OW;          // 4
    localparam int IN_HEIGHT = OH;          // 4
    localparam int POOL_W    = IN_WIDTH/2;  // 2
    localparam int POOL_H    = IN_HEIGHT/2; // 2
    localparam int TOTAL_POOL = POOL_W * POOL_H; // 4

    // Pipeline latency of systolic array
    localparam int SA_LATENCY = MESH_ROWS + 2;

    localparam int CLK_PERIOD = 10;

    // ── Signals: Systolic Array ────────────────────────────────────
    logic             clk, rst_n;
    logic             sa_clr, sa_valid_in;
    logic signed [7:0]  left_act [MESH_ROWS];
    logic signed [7:0]  top_wgt  [MESH_COLS];
    logic signed [31:0] bottom_sums [MESH_COLS];
    logic               sa_valid_out;

    // ── Signals: Post-Processing ───────────────────────────────────
    logic               pp_valid_in;
    logic signed [31:0] pp_sum_in   [CHANNELS];
    logic signed [31:0] pp_bias_rom [CHANNELS];
    logic [$clog2(IN_WIDTH)-1:0]  pp_col;
    logic [$clog2(IN_HEIGHT)-1:0] pp_row;
    logic [7:0]         pp_feat_out [CHANNELS];
    logic               pp_valid_out;

    // ── Data arrays ────────────────────────────────────────────────
    logic signed [7:0]  A_mat  [M * K];            // 432 values
    logic signed [7:0]  B_mat  [CHANNELS * K];     // 108 values
    logic signed [31:0] bias   [CHANNELS];          // 4 values
    logic signed [31:0] conv_gold [CHANNELS * M];  // 64 values
    logic        [7:0]  pool_gold [CHANNELS * TOTAL_POOL]; // 16 values

    // ── Hardware GEMM results ──────────────────────────────────────
    logic signed [31:0] hw_conv [M][CHANNELS];  // captured from SA

    // ── Scoreboard ─────────────────────────────────────────────────
    int sa_checks, sa_mismatches;
    int pp_checks, pp_mismatches;
    int pool_idx;

    // ── Clock ──────────────────────────────────────────────────────
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ── DUT: Systolic Array ────────────────────────────────────────
    systolic_array_mesh #(
        .COLUMNS(MESH_COLS), .ROWS(MESH_ROWS)
    ) u_sa (
        .clk(clk), .rst_n(rst_n), .clr(sa_clr),
        .valid_in(sa_valid_in),
        .left_activations(left_act),
        .top_weights(top_wgt),
        .bottom_sums(bottom_sums),
        .valid_out(sa_valid_out)
    );

    // ── DUT: Post-Processing Pipeline ──────────────────────────────
    post_proc_top #(
        .CHANNELS(CHANNELS),
        .IN_WIDTH(IN_WIDTH), .IN_HEIGHT(IN_HEIGHT)
    ) u_pp (
        .clk(clk), .rst_n(rst_n),
        .valid_in(pp_valid_in),
        .sum_in(pp_sum_in),
        .bias_rom(pp_bias_rom),
        .col_idx(pp_col), .row_idx(pp_row),
        .feat_out(pp_feat_out),
        .valid_out(pp_valid_out)
    );

    // ── Pool output capture ────────────────────────────────────────
    always @(posedge clk) begin
        if (pp_valid_out) begin
            for (int ch = 0; ch < CHANNELS; ch++) begin
                automatic int py = pool_idx / POOL_W;
                automatic int px = pool_idx % POOL_W;
                automatic int gidx = ch * TOTAL_POOL + py * POOL_W + px;
                pp_checks++;
                if (pp_feat_out[ch] !== pool_gold[gidx]) begin
                    pp_mismatches++;
                    $display("[PP FAIL] pix=%0d ch=%0d | HW=0x%02H GOLD=0x%02H",
                             pool_idx, ch, pp_feat_out[ch], pool_gold[gidx]);
                end else begin
                    $display("[PP PASS] pix=%0d ch=%0d | HW=0x%02H GOLD=0x%02H",
                             pool_idx, ch, pp_feat_out[ch], pool_gold[gidx]);
                end
            end
            pool_idx++;
        end
    end

    // ── Main test sequence ─────────────────────────────────────────
    initial begin
        $dumpfile("tb_systolic_array_gemm.vcd");
        $dumpvars(0, tb_systolic_array_gemm);

        $display("");
        $display("================================================================");
        $display("  LAYER 4: System-Level Automated Verification");
        $display("  Systolic Array [HW] -> Bias -> ReLU -> MaxPool");
        $display("  GEMM: C[%0dx%0d] = A[%0dx%0d] x B[%0dx%0d]^T",
                 M, CHANNELS, M, K, CHANNELS, K);
        $display("================================================================");

        // ── Init ──────────────────────────────────────────────────
        rst_n       = 0;
        sa_clr      = 0;
        sa_valid_in = 0;
        pp_valid_in = 0;
        pp_col      = 0;
        pp_row      = 0;
        sa_checks   = 0; sa_mismatches  = 0;
        pp_checks   = 0; pp_mismatches  = 0;
        pool_idx    = 0;

        for (int i = 0; i < MESH_ROWS; i++) left_act[i] = 0;
        for (int i = 0; i < MESH_COLS; i++) top_wgt[i]  = 0;
        for (int i = 0; i < CHANNELS; i++) begin
            pp_sum_in[i]   = 0;
            pp_bias_rom[i] = 0;
        end

        // ── Load hex files ────────────────────────────────────────
        $display("\n[TB] Loading data files...");
        $readmemh("gemm_A_matrix.hex", A_mat);
        $readmemh("gemm_B_matrix.hex", B_mat);
        $readmemh("bias.hex",          bias);
        $readmemh("layer1_conv_out.hex", conv_gold);
        $readmemh("layer3_pool_out.hex", pool_gold);

        for (int i = 0; i < CHANNELS; i++) begin
            pp_bias_rom[i] = bias[i];
            $display("[TB] bias[%0d] = %0d", i, $signed(bias[i]));
        end

        // ── Reset ─────────────────────────────────────────────────
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);
        $display("[TB] Reset released.\n");

        // ══════════════════════════════════════════════════════════
        // PHASE 1: Drive Systolic Array Hardware
        // Process one output pixel at a time.
        // For pixel m: stream K=27 elements through row 0,
        // other rows get 0. After pipeline drain, capture result.
        // ══════════════════════════════════════════════════════════
        $display("================================================================");
        $display("  PHASE 1: Driving Systolic Array Hardware");
        $display("  Processing %0d output pixels x %0d channels", M, CHANNELS);
        $display("================================================================\n");

        for (int m = 0; m < M; m++) begin
            // 1. Clear array for new pixel
            @(posedge clk);
            sa_clr = 1;
            @(posedge clk);
            sa_clr = 0;
            @(posedge clk);

            // 2. Stream K + MESH_COLS-1 cycles with COLUMN SKEWING
            // Activations flow left→right: PE[0][c] sees act from c cycles ago.
            // So we skew weights: top_wgt[c] at cycle t = B[c][t-c]
            // This ensures PE[0][c] multiplies A[m][k] * B[c][k] (same k).
            // Total feed cycles = K + MESH_COLS - 1 = 27 + 3 = 30
            for (int t = 0; t < K + MESH_COLS - 1; t++) begin
                @(posedge clk);
                sa_valid_in = 1;

                // Activation: row 0 gets A[m][t], rows 1-3 get 0
                if (t < K)
                    left_act[0] = A_mat[m * K + t];
                else
                    left_act[0] = 8'sd0;
                left_act[1] = 8'sd0;
                left_act[2] = 8'sd0;
                left_act[3] = 8'sd0;

                // Weights: column c gets B[c][t-c] (skewed by c)
                for (int c = 0; c < MESH_COLS; c++) begin
                    if ((t - c) >= 0 && (t - c) < K)
                        top_wgt[c] = B_mat[c * K + (t - c)];
                    else
                        top_wgt[c] = 8'sd0;
                end
                
                if (m == 0) begin
                    $display("[DEBUG PE01] t=%0t | act_in=%0d wgt_in=%0d | act_out=%0d product=%0d acc=%0d", 
                             $time, 
                             $signed(u_sa.row_gen[0].col_gen[1].pe_inst.act_in),
                             $signed(u_sa.row_gen[0].col_gen[1].pe_inst.wgt_in),
                             $signed(u_sa.row_gen[0].col_gen[1].pe_inst.act_out),
                             $signed(u_sa.row_gen[0].col_gen[1].pe_inst.product_reg),
                             $signed(u_sa.row_gen[0].col_gen[1].pe_inst.acc_reg));
                end
            end

            // 3. De-assert valid, flush pipeline
            @(posedge clk);
            sa_valid_in = 0;
            left_act[0] = 0;
            for (int c = 0; c < MESH_COLS; c++) top_wgt[c] = 0;

            // Wait for pipeline to drain
            repeat(SA_LATENCY + 6) @(posedge clk);

            // 4. Capture bottom_sums (the raw conv output BEFORE bias)
            // Since we fed through row 0 only, bottom_sums[c] should
            // equal the dot product A[m] . B[c] = conv_out[c][m] - bias[c]
            for (int ch = 0; ch < CHANNELS; ch++) begin
                hw_conv[m][ch] = bottom_sums[ch];
                // Compare with golden (conv_gold includes bias, so subtract)
                begin
                    automatic logic signed [31:0] expected;
                    expected = conv_gold[ch * M + m] - bias[ch];
                    sa_checks++;
                    if (bottom_sums[ch] !== expected) begin
                        sa_mismatches++;
                        $display("[SA FAIL] pix=%0d ch=%0d | HW=%0d  EXP=%0d  (diff=%0d)",
                                 m, ch, $signed(bottom_sums[ch]),
                                 $signed(expected),
                                 $signed(bottom_sums[ch]) - $signed(expected));
                    end
                end
            end
            $display("[TB] Pixel %2d done | sums={%0d, %0d, %0d, %0d}",
                     m, $signed(bottom_sums[0]), $signed(bottom_sums[1]),
                     $signed(bottom_sums[2]), $signed(bottom_sums[3]));
        end

        $display("\n[TB] SA Phase complete: %0d checks, %0d mismatches\n",
                 sa_checks, sa_mismatches);

        // ══════════════════════════════════════════════════════════
        // PHASE 2: Feed captured HW sums through Post-Processing
        // Drive post_proc_top with the actual hardware results
        // ══════════════════════════════════════════════════════════
        $display("================================================================");
        $display("  PHASE 2: Post-Processing Pipeline (bias+relu+maxpool)");
        $display("================================================================\n");

        for (int r = 0; r < IN_HEIGHT; r++) begin
            for (int c = 0; c < IN_WIDTH; c++) begin
                @(posedge clk);
                pp_valid_in = 1;
                pp_col = c[$clog2(IN_WIDTH)-1:0];
                pp_row = r[$clog2(IN_HEIGHT)-1:0];
                for (int ch = 0; ch < CHANNELS; ch++) begin
                    automatic int m_idx = r * IN_WIDTH + c;
                    pp_sum_in[ch] = hw_conv[m_idx][ch];
                end
            end
        end

        @(posedge clk);
        pp_valid_in = 0;
        for (int i = 0; i < CHANNELS; i++) pp_sum_in[i] = 0;

        repeat(25) @(posedge clk);

        // ══════════════════════════════════════════════════════════
        // FINAL REPORT
        // ══════════════════════════════════════════════════════════
        $display("");
        $display("================================================================");
        $display("  LAYER 4: SYSTEM-LEVEL VERIFICATION RESULTS");
        $display("================================================================");
        $display("  Phase 1 - Systolic Array GEMM:");
        $display("    Checks    : %0d", sa_checks);
        $display("    Mismatches: %0d", sa_mismatches);
        $display("  Phase 2 - Post-Proc Pipeline:");
        $display("    Checks    : %0d", pp_checks);
        $display("    Mismatches: %0d", pp_mismatches);
        $display("    Pool outs : %0d (expected %0d)", pool_idx, TOTAL_POOL);
        $display("----------------------------------------------------------------");

        if (sa_mismatches == 0 && pp_mismatches == 0 &&
            pool_idx == TOTAL_POOL) begin
            $display("  >>> ALL LAYER 4 TESTS PASSED <<<");
            $display("  Hardware systolic array + post-proc verified!");
        end else begin
            $display("  >>> LAYER 4 TEST FAILED <<<");
            $display("  SA mismatches: %0d | PP mismatches: %0d",
                     sa_mismatches, pp_mismatches);
        end
        $display("================================================================\n");
        $finish;
    end

    // ── Timeout ────────────────────────────────────────────────────
    initial begin
        #(CLK_PERIOD * 50000);
        $display("[TB] TIMEOUT after 50000 cycles");
        $finish;
    end

endmodule
