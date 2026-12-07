// ------------------------------------------------------------------
// cnn_seq_item.sv - one full inference run of the accelerator
//
// The DUT has no data input ports: A/B/BIAS BRAM images are loaded in
// tb_uvm_top via $readmemh. So the randomizable stimulus here is the
// control-side behaviour: start timing and an optional mid-run reset.
// ------------------------------------------------------------------
class cnn_seq_item extends uvm_sequence_item;

  // ---- stimulus ----
  rand int unsigned start_delay;    // idle cycles between reset release and start
  rand bit          reset_mid_run;  // 1: try to reset the DUT in the middle of the run
  rand int unsigned reset_after;    // cycles after start at which that reset fires
  rand int unsigned reset_hold;     // reset pulse width in cycles

  // ---- observed (filled by driver / monitor) ----
  logic [7:0]  actual_out [N_OUT];
  int unsigned latency;
  bit          aborted;     // driver really fired the mid-run reset
  bit          timed_out;   // done never came

  constraint c_delay { start_delay inside {[1:20]}; }
  constraint c_reset {
    reset_after inside {[10:900]};
    reset_hold  inside {[2:6]};
    reset_mid_run dist {0 := 6, 1 := 4};
  }

  `uvm_object_utils(cnn_seq_item)

  function new(string name = "cnn_seq_item");
    super.new(name);
  endfunction

  virtual function string convert2string();
    return $sformatf("start_delay=%0d reset_mid_run=%0b reset_after=%0d reset_hold=%0d aborted=%0b latency=%0d",
                     start_delay, reset_mid_run, reset_after, reset_hold, aborted, latency);
  endfunction

endclass
