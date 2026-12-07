// ------------------------------------------------------------------
// cnn_driver.sv - converts seq_items into pin-level activity
//   reset -> idle -> 1-cycle start pulse -> wait for done
//   (optionally fires a reset in the middle of the run)
// ------------------------------------------------------------------
class cnn_driver extends uvm_driver #(cnn_seq_item);
  `uvm_component_utils(cnn_driver)

  virtual cnn_if vif;
  int unsigned   timeout_cycles = 5000;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual cnn_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "virtual interface not set for cnn_driver")
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      seq_item_port.get_next_item(req);
      drive_item(req);
      seq_item_port.item_done();
    end
  endtask

  task drive_item(cnn_seq_item item);
    int unsigned cyc;
    bit          got_done;

    // 1. reset
    @(posedge vif.clk);
    vif.rst_n <= 1'b0;
    repeat (3) @(posedge vif.clk);
    vif.rst_n <= 1'b1;

    // 2. idle gap
    repeat (item.start_delay) @(posedge vif.clk);

    // 3. one-cycle start pulse
    @(vif.drv_cb);
    vif.drv_cb.start <= 1'b1;
    @(vif.drv_cb);
    vif.drv_cb.start <= 1'b0;

    // 4. wait for done, or fire mid-run reset, or time out
    cyc = 0;
    got_done = 0;
    while (!got_done && !item.aborted && !item.timed_out) begin
      @(vif.drv_cb);
      cyc++;
      if (vif.drv_cb.done === 1'b1) begin
        got_done = 1;
      end else if (item.reset_mid_run && cyc == item.reset_after) begin
        `uvm_info("DRV", $sformatf("firing mid-run reset after %0d cycles", cyc), UVM_MEDIUM)
        vif.rst_n <= 1'b0;
        repeat (item.reset_hold) @(posedge vif.clk);
        vif.rst_n <= 1'b1;
        item.aborted = 1;
      end else if (cyc >= timeout_cycles) begin
        item.timed_out = 1;
        `uvm_error("DRV_TIMEOUT", $sformatf("done not seen within %0d cycles", timeout_cycles))
      end
    end

    item.latency = cyc;
    repeat (5) @(posedge vif.clk);   // let the monitor finish
  endtask

endclass
