class codec_env extends uvm_env;
  `uvm_component_utils(codec_env)
  virtual codec_ctrl_if   ctrl_vif;
  virtual codec_stream_if req_vif, res_vif;
  virtual codec_mem_if    enc_vif, dec_vif;
  codec_knobs  knobs;
  codec_memory mem;

  codec_req_agent    req_agt;
  codec_res_agent    res_agt;
  codec_mem_agent    enc_agt;
  codec_mem_agent    dec_agt;
  codec_ctrl_monitor ctrl_mon;
  codec_scoreboard   sb;
  codec_coverage     cov;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual codec_ctrl_if)::get(this, "", "ctrl_vif", ctrl_vif)) `uvm_fatal("ENV", "no ctrl_vif")
    if (!uvm_config_db#(virtual codec_stream_if)::get(this, "", "req_vif", req_vif)) `uvm_fatal("ENV", "no req_vif")
    if (!uvm_config_db#(virtual codec_stream_if)::get(this, "", "res_vif", res_vif)) `uvm_fatal("ENV", "no res_vif")
    if (!uvm_config_db#(virtual codec_mem_if)::get(this, "", "enc_vif", enc_vif)) `uvm_fatal("ENV", "no enc_vif")
    if (!uvm_config_db#(virtual codec_mem_if)::get(this, "", "dec_vif", dec_vif)) `uvm_fatal("ENV", "no dec_vif")
    if (!uvm_config_db#(codec_knobs)::get(this, "", "knobs", knobs)) `uvm_fatal("ENV", "no knobs")
    if (!uvm_config_db#(codec_memory)::get(this, "", "mem", mem)) `uvm_fatal("ENV", "no mem")

    req_agt = codec_req_agent::type_id::create("req_agt", this);
    req_agt.vif = req_vif;
    req_agt.knobs = knobs;
    res_agt = codec_res_agent::type_id::create("res_agt", this);
    res_agt.vif = res_vif;
    res_agt.knobs = knobs;

    enc_agt = codec_mem_agent::type_id::create("enc_agt", this);
    enc_agt.vif = enc_vif;
    enc_agt.ctrl = ctrl_vif;
    enc_agt.mem = mem;
    enc_agt.knobs = knobs;
    enc_agt.is_enc = 1;
    enc_agt.port = "ENC";
    dec_agt = codec_mem_agent::type_id::create("dec_agt", this);
    dec_agt.vif = dec_vif;
    dec_agt.ctrl = ctrl_vif;
    dec_agt.mem = mem;
    dec_agt.knobs = knobs;
    dec_agt.is_enc = 0;
    dec_agt.port = "DEC";

    ctrl_mon = codec_ctrl_monitor::type_id::create("ctrl_mon", this);
    ctrl_mon.ctrl = ctrl_vif;
    ctrl_mon.req = req_vif;
    ctrl_mon.res = res_vif;

    cov = codec_coverage::type_id::create("cov", this);
    sb  = codec_scoreboard::type_id::create("sb", this);
    sb.ctrl  = ctrl_vif;
    sb.knobs = knobs;
    sb.cov   = cov;
  endfunction

  function void connect_phase(uvm_phase phase);
    req_agt.mon.ap.connect(sb.req_imp);
    res_agt.mon.ap.connect(sb.res_imp);
  endfunction

  function void flush();
    sb.flush();
    ctrl_mon.flush();
  endfunction
endclass
