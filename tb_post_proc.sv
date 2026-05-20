`timescale 1ns / 1ps
// ═════════════════════════════════════════════════════════════════════
// tb_post_proc.sv  –  Full Layer-3 Post-Processing Pipeline Testbench
//
// This testbench validates the COMPLETE Layer 3 pipeline:
//   Stage 1: bias_add1   → adds per-channel bias to raw 32-bit sums
//   Stage 2: relu_sat    → ReLU + saturate to unsigned INT8 [0,127]
//   Stage 3: maxpool_unit → 2×2 max pooling, stride 2
//
// Data flow:
//   1. Loads bias.hex             → bias ROM  (4 × 32-bit signed)
//   2. Loads layer1_conv_out.hex  → raw conv sums BEFORE bias
//      (these are what bottom_sums from systolic array would carry,
//       but with bias already baked in by Python. So we subtract bias
//       to get the true pre-bias sums the hardware expects.)
//   3. Loads layer3_pool_out.hex  → golden expected output (16 × 8-bit)
//   4. Drives post_proc_top pixel-by-pixel in raster-scan order
//   5. Compares each pooled output against golden reference
//   6. Reports automated PASS / FAIL with mismatch details
//
// Geometry:
//   C_out      = 4  output channels (COLUMNS of systolic array)
//   OH × OW    = 4 × 4  output feature map (conv output spatial size)
//   Pool 2×2/2 → 2 × 2  pooled output per channel → 16 total values
//
// ═════════════════════════════════════════════════════════════════════

module tb_post_proc;

    // ── Parameters ─────────────────────────────────────────────────
    localparam int CHANNELS  = 4;
    localparam int IN_WIDTH  = 4;   // conv output spatial width
    localparam int IN_HEIGHT = 4;   // conv output spatial height
    localparam int POOL_W    = IN_WIDTH  / 2;  // = 2
    localparam int POOL_H    = IN_HEIGHT / 2;  // = 2
    localparam int TOTAL_PIX = IN_WIDTH * IN_HEIGHT;  // 16 pixels
    localparam int TOTAL_POOL= POOL_W * POOL_H;      // 4 pooled pixels per ch
    localparam int CLK_PERIOD= 10;  // 10 ns → 100 MHz

    // ── DUT signals ────────────────────────────────────────────────
    logic             clk;
    logic             rst_n;
    logic             valid_in;
    logic signed [31:0] sum_in   [CHANNELS];
    logic signed [31:0] bias_rom [CHANNELS];
    logic [$clog2(IN_WIDTH)-1:0]  col_idx;
    logic [$clog2(IN_HEIGHT)-1:0] row_idx;
    logic [7:0]        feat_out  [CHANNELS];
    logic              valid_out;

    // ── Test data storage ──────────────────────────────────────────
    // conv_out_raw: 32-bit signed conv outputs from Python (with bias)
    // We subtract bias to get the true pre-bias bottom_sums
    logic signed [31:0] conv_out_flat [CHANNELS * TOTAL_PIX];
    logic signed [31:0] bias_data     [CHANNELS];
    logic        [7:0]  golden_pool   [CHANNELS * TOTAL_POOL];

    // ── Scoreboard ─────────────────────────────────────────────────
    int total_checks;
    int total_mismatches;
    int pool_capture_idx;

    // ── Clock generation ───────────────────────────────────────────
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ── DUT instantiation ──────────────────────────────────────────
    post_proc_top #(
        .CHANNELS  (CHANNELS),
        .IN_WIDTH  (IN_WIDTH),
        .IN_HEIGHT (IN_HEIGHT)
    ) u_dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .valid_in  (valid_in),
        .sum_in    (sum_in),
        .bias_rom  (bias_rom),
        .col_idx   (col_idx),
        .row_idx   (row_idx),
        .feat_out  (feat_out),
        .valid_out (valid_out)
    );

    // ── File loading ───────────────────────────────────────────────
    // Using standard $readmemh instead of custom tasks for Vivado compatibility

    // ── Output capture & verification ──────────────────────────────
    // Captures valid_out pulses and compares against golden reference
    always @(posedge clk) begin
        if (valid_out) begin
            for (int ch = 0; ch < CHANNELS; ch++) begin
                automatic int gold_idx = pool_capture_idx * CHANNELS + ch;
                // Golden data is stored channel-major: all ch0, then ch1, etc.
                // Python flatten order: (C_out, OH_pool, OW_pool) → channel-first
                // pool_capture_idx counts output pixels in raster order
                // Map: pool pixel (py, px) with py = pool_capture_idx / POOL_W
                //                               px = pool_capture_idx % POOL_W
                automatic int py = pool_capture_idx / POOL_W;
                automatic int px = pool_capture_idx % POOL_W;
                automatic int golden_flat_idx = ch * TOTAL_POOL + py * POOL_W + px;

                total_checks++;
                if (feat_out[ch] !== golden_pool[golden_flat_idx]) begin
                    total_mismatches++;
                    $display("[MISMATCH] pool_pix=%0d ch=%0d | DUT=0x%02H  GOLDEN=0x%02H  (idx=%0d)",
                             pool_capture_idx, ch,
                             feat_out[ch], golden_pool[golden_flat_idx],
                             golden_flat_idx);
                end else begin
                    $display("[  MATCH ] pool_pix=%0d ch=%0d | DUT=0x%02H  GOLDEN=0x%02H",
                             pool_capture_idx, ch,
                             feat_out[ch], golden_pool[golden_flat_idx]);
                end
            end
            pool_capture_idx++;
        end
    end

    // ── Main stimulus ──────────────────────────────────────────────
    initial begin
        // ── Waveform dump for debugging ────────────────────────────
        $dumpfile("tb_post_proc.vcd");
        $dumpvars(0, tb_post_proc);

        // ── Initialize ────────────────────────────────────────────
        $display("═══════════════════════════════════════════════════════");
        $display("  Layer 3 Post-Processing Pipeline Testbench");
        $display("  Channels=%0d  InSize=%0dx%0d  PoolOut=%0dx%0d",
                 CHANNELS, IN_WIDTH, IN_HEIGHT, POOL_W, POOL_H);
        $display("═══════════════════════════════════════════════════════");

        rst_n     = 0;
        valid_in  = 0;
        col_idx   = 0;
        row_idx   = 0;
        total_checks    = 0;
        total_mismatches= 0;
        pool_capture_idx= 0;

        for (int i = 0; i < CHANNELS; i++) begin
            sum_in[i]   = 32'sd0;
            bias_rom[i] = 32'sd0;
        end

        // ── Load hex files ────────────────────────────────────────
        $display("\n[TB] Loading hex reference files...");
        $readmemh("bias.hex",            bias_data);
        $readmemh("layer1_conv_out.hex", conv_out_flat);
        $readmemh("layer3_pool_out.hex", golden_pool);

        // ── Copy bias into DUT bias_rom port ──────────────────────
        for (int i = 0; i < CHANNELS; i++) begin
            bias_rom[i] = bias_data[i];
            $display("[TB] bias_rom[%0d] = 0x%08H (%0d)",
                     i, bias_data[i], $signed(bias_data[i]));
        end

        // ── Reset sequence ────────────────────────────────────────
        repeat(5) @(posedge clk);
        rst_n = 1;
        $display("\n[TB] Reset released. Starting pixel drive...\n");
        repeat(2) @(posedge clk);

        // ── Drive pixels in raster-scan order ─────────────────────
        // Python conv_out is stored as (C_out, OH, OW) → channel-first
        // layer1_conv_out.hex stores: ch0_pix0, ch0_pix1, ..., ch0_pix15,
        //                              ch1_pix0, ..., ch3_pix15
        // The systolic array bottom_sums would be the GEMM output
        // BEFORE bias addition. Python's conv_gemm already includes bias:
        //   R = A @ B.T + b
        // So to get the true bottom_sums we subtract bias:
        //   bottom_sum[ch][pixel] = conv_out[ch][pixel] - bias[ch]
        //
        // We feed pixels one column at a time (all channels at once)
        // in raster order: row0 col0, row0 col1, ..., row3 col3

        for (int r = 0; r < IN_HEIGHT; r++) begin
            for (int c = 0; c < IN_WIDTH; c++) begin
                @(posedge clk);
                valid_in = 1;
                col_idx  = c[$clog2(IN_WIDTH)-1:0];
                row_idx  = r[$clog2(IN_HEIGHT)-1:0];

                for (int ch = 0; ch < CHANNELS; ch++) begin
                    // conv_out_flat index: channel-major order
                    // idx = ch * (OH * OW) + row * OW + col
                    automatic int flat_idx = ch * TOTAL_PIX + r * IN_WIDTH + c;
                    // Subtract bias to get pre-bias bottom_sums
                    sum_in[ch] = conv_out_flat[flat_idx] - bias_data[ch];
                end

                $display("[TB] Driving pixel row=%0d col=%0d | sums = {%0d, %0d, %0d, %0d}",
                         r, c,
                         $signed(sum_in[0]), $signed(sum_in[1]),
                         $signed(sum_in[2]), $signed(sum_in[3]));
            end
        end

        // ── De-assert valid and wait for pipeline flush ────────────
        @(posedge clk);
        valid_in = 0;
        for (int i = 0; i < CHANNELS; i++)
            sum_in[i] = 32'sd0;

        // Wait for pipeline to drain (bias=1clk + relu=1clk + pool=1clk + margin)
        repeat(20) @(posedge clk);

        // ── Final report ──────────────────────────────────────────
        $display("\n═══════════════════════════════════════════════════════");
        $display("  LAYER 3 POST-PROCESSING TESTBENCH RESULTS");
        $display("═══════════════════════════════════════════════════════");
        $display("  Total checks   : %0d", total_checks);
        $display("  Mismatches     : %0d", total_mismatches);
        $display("  Pool outputs   : %0d captured (expected %0d)",
                 pool_capture_idx, TOTAL_POOL);

        if (total_mismatches == 0 && pool_capture_idx == TOTAL_POOL) begin
            $display("  ╔═══════════════════════════════════════════════╗");
            $display("  ║       ★★★  ALL TESTS PASSED  ★★★            ║");
            $display("  ║  Post-proc pipeline matches Python golden!   ║");
            $display("  ╚═══════════════════════════════════════════════╝");
        end else begin
            if (pool_capture_idx != TOTAL_POOL)
                $display("  !! WARNING: Expected %0d pool outputs, got %0d",
                         TOTAL_POOL, pool_capture_idx);
            $display("  ╔═══════════════════════════════════════════════╗");
            $display("  ║       ✗✗✗  TEST FAILED  ✗✗✗                 ║");
            $display("  ║  %0d mismatches detected!                     ║",
                     total_mismatches);
            $display("  ╚═══════════════════════════════════════════════╝");
        end

        $display("═══════════════════════════════════════════════════════\n");
        $finish;
    end

    // ── Timeout watchdog ───────────────────────────────────────────
    initial begin
        #(CLK_PERIOD * 500);
        $display("\n[TB] !! TIMEOUT !! Simulation exceeded 500 cycles.");
        $finish;
    end

endmodule
