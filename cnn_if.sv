`timescale 1ns/1ps
// ------------------------------------------------------------------
// cnn_if.sv - SystemVerilog interface for cnn_accel_top
// DUT ports: clk, rst_n, start, done, out_bram_read[16]
// ------------------------------------------------------------------
interface cnn_if #(parameter int N_OUT = 16) (input logic clk);

  logic        rst_n;
  logic        start;
  logic        done;
  logic [7:0]  out_bram [N_OUT];

  initial begin
    rst_n = 1'b0;
    start = 1'b0;
  end

  // Driver clocking block: drives start, samples done
  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output start;
    input  done;
  endclocking

  // Monitor clocking block: samples only
  clocking mon_cb @(posedge clk);
    default input #1step;
    input rst_n;
    input start;
    input done;
  endclocking

  modport DRV (clocking drv_cb, output rst_n);
  modport MON (clocking mon_cb, input out_bram);

endinterface
