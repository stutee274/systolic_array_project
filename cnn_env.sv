// ------------------------------------------------------------------
// cnn_env.sv - agent + scoreboard
// ------------------------------------------------------------------
class cnn_env extends uvm_env;
  `uvm_component_utils(cnn_env)

  cnn_agent      agent;
  cnn_scoreboard scb;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    agent = cnn_agent::type_id::create("agent", this);
    scb   = cnn_scoreboard::type_id::create("scb", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agent.mon.ap.connect(scb.item_export);
  endfunction

endclass
