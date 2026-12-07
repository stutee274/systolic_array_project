// ------------------------------------------------------------------
// cnn_monitor.sv - passive: watches start/done/rst_n, and when a run
// completes, samples out_bram and broadcasts it on the analysis port.
// Runs that are aborted by reset are dropped (nothing to check).
// ------------------------------------------------------------------
class cnn_monitor extends uvm_monitor;
  `uvm_component_utils(cnn_monitor)

  virtual cnn_if vif;
  uvm_analysis_port #(cnn_seq_item) ap;
  int unsigned max_cycles = 5000;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db#(virtual cnn_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "virtual interface not set for cnn_monitor")
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.rst_n === 1'b1 && vif.mon_cb.start === 1'b1)
        collect_run();
    end
  endtask

  task collect_run();
    cnn_seq_item obs;
    int unsigned cyc;
    bit          finished;
    bit          aborted;

    obs      = cnn_seq_item::type_id::create("obs");
    cyc      = 0;
    finished = 0;
    aborted  = 0;

    while (!finished && !aborted && cyc < max_cycles) begin
      @(vif.mon_cb);
      cyc++;
      if (vif.mon_cb.rst_n !== 1'b1)      aborted  = 1;
      else if (vif.mon_cb.done === 1'b1)  finished = 1;
    end

    if (finished) begin
      @(vif.mon_cb);  // DONE state is sticky, output is stable
      for (int i = 0; i < N_OUT; i++)
        obs.actual_out[i] = vif.out_bram[i];
      obs.latency = cyc;
      `uvm_info("MON", $sformatf("run complete after %0d cycles", cyc), UVM_MEDIUM)
      ap.write(obs);
    end else if (aborted) begin
      `uvm_info("MON", "run aborted by reset - not checked", UVM_MEDIUM)
    end else begin
      `uvm_error("MON_TIMEOUT", "run neither completed nor was reset")
    end
  endtask

endclass
