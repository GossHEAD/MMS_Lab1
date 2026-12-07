class codec_req_driver extends uvm_driver #(codec_pkt);
  `uvm_component_utils(codec_req_driver)
  virtual codec_stream_if vif;
  codec_knobs knobs;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  
  function void idle();
    vif.valid = 1'b0;
    if (knobs.garbage) begin
      vif.data = rand64();
      vif.bcnt = 7'($urandom_range(0, 127));
      vif.cnt  = rand64();
      vif.last = 1'($urandom_range(0, 1));
    end else begin
      vif.data = '0;
      vif.bcnt = '0;
      vif.cnt  = '0;
      vif.last = 1'b0;
    end
  endfunction

  function void put(beat_t b);
    vif.valid = 1'b1;
    vif.data  = knobs.garbage ? (b.data | (rand64() & low_mask(b.bcnt))) : b.data;
    vif.bcnt  = 7'(b.bcnt);
    vif.cnt   = knobs.garbage ? rand64() : b.cnt;
    vif.last  = b.last;
  endfunction

  task drive(codec_pkt p);
    int unsigned gap;
    @(negedge vif.clock);
    foreach (p.beats[i]) begin
      if (p.abort_after >= 0 && i >= p.abort_after) break;
      gap = (knobs.req_gap_max == 0) ? 0 : $urandom_range(0, knobs.req_gap_max);
      repeat (gap) begin
        idle();
        @(negedge vif.clock);
      end
      put(p.beats[i]);
      forever begin
        #4;
        if (vif.ready === 1'b1) break;
        @(negedge vif.clock);
      end
      @(negedge vif.clock);
    end
    idle();
  endtask

  task run_phase(uvm_phase phase);
    codec_pkt p;
    idle();
    forever begin
      seq_item_port.get_next_item(p);
      drive(p);
      seq_item_port.item_done();
    end
  endtask
endclass

class codec_res_driver extends uvm_component;
  `uvm_component_utils(codec_res_driver)
  virtual codec_stream_if vif;
  codec_knobs knobs;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    vif.ready = 1'b0;
    forever begin
      @(negedge vif.clock);
      if (knobs.res_block) vif.ready = 1'b0;
      else vif.ready = ($urandom_range(1, 100) <= knobs.res_ready_pct);
    end
  endtask
endclass

class codec_stream_monitor extends uvm_component;
  `uvm_component_utils(codec_stream_monitor)
  virtual codec_stream_if vif;
  uvm_analysis_port #(codec_pkt) ap;
  bit          check_source;
  string       tag;
  int unsigned n_beats, n_pkts, n_stall;

  beat_t cur[$];
  time   t_first;
  bit    p_stall;
  beat_t pb;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function beat_t sample();
    beat_t b;
    b.data = vif.data;
    b.bcnt = vif.bcnt;
    b.cnt  = vif.cnt;
    b.last = vif.last;
    return b;
  endfunction

  function void check_out(beat_t b);
    if (p_stall) begin
      if (vif.valid !== 1'b1)
        `uvm_error("OUT_VALID_DROP", $sformatf("%s: valid dropped without handshake; held word %s", tag, beat2str(pb)))
      else if (b.data != pb.data || b.bcnt != pb.bcnt || b.cnt != pb.cnt || b.last != pb.last)
        `uvm_error("OUT_UNSTABLE", $sformatf("%s: word changed while ready=0\n  before: %s\n  now:    %s",
                                             tag, beat2str(pb), beat2str(b)))
      return;
    end
    if (vif.valid !== 1'b1) return;
    if (b.bcnt > 63)
      `uvm_error("OUT_FORMAT", $sformatf("%s: bcnt=%0d out of range: %s", tag, b.bcnt, beat2str(b)))
    if (b.cnt != (b.bcnt + 8) / 8)
      `uvm_error("OUT_FORMAT", $sformatf("%s: cnt must be ceil((bcnt+1)/8)=%0d: %s", tag, (b.bcnt + 8) / 8, beat2str(b)))
    if ((b.data & low_mask(b.bcnt)) != 0)
      `uvm_error("OUT_FORMAT", $sformatf("%s: unused low bits are not zero: %s", tag, beat2str(b)))
    if (!b.last && b.bcnt != 63)
      `uvm_error("OUT_FORMAT", $sformatf("%s: non-last word must be full (bcnt=63): %s", tag, beat2str(b)))
  endfunction

  task run_phase(uvm_phase phase);
    beat_t    b;
    codec_pkt p;
    p_stall = 0;
    forever begin
      @(negedge vif.clock);
      #4;
      if (vif.reset === 1'b1) begin
        if (cur.size() != 0) `uvm_info(tag, $sformatf("reset: dropped partial packet of %0d word(s)", cur.size()), UVM_LOW)
        cur.delete();
        p_stall = 0;
        continue;
      end
      b = sample();
      if (check_source) check_out(b);
      if (vif.valid === 1'b1 && vif.ready === 1'b1) begin
        if (cur.size() == 0) t_first = $time;
        cur.push_back(b);
        n_beats++;
        p_stall = 0;
        if (b.last) begin
          p = codec_pkt::type_id::create("p");
          p.beats   = cur;
          p.t_start = t_first;
          p.t_end   = $time;
          cur.delete();
          n_pkts++;
          `uvm_info(tag, {"packet ", p.convert2string()}, UVM_HIGH)
          ap.write(p);
        end
      end else if (vif.valid === 1'b1) begin
        p_stall = 1;
        pb = b;
        n_stall++;
      end else begin
        p_stall = 0;
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info(tag, $sformatf("%0d packets, %0d words, %0d stall cycles", n_pkts, n_beats, n_stall), UVM_LOW)
  endfunction
endclass

class codec_req_agent extends uvm_agent;
  `uvm_component_utils(codec_req_agent)
  virtual codec_stream_if vif;
  codec_knobs          knobs;
  codec_sequencer      sqr;
  codec_req_driver     drv;
  codec_stream_monitor mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    sqr = new("sqr", this);
    drv = codec_req_driver::type_id::create("drv", this);
    mon = codec_stream_monitor::type_id::create("mon", this);
    drv.vif   = vif;
    drv.knobs = knobs;
    mon.vif   = vif;
    mon.tag   = "REQ";
    mon.check_source = 0;
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass

class codec_res_agent extends uvm_agent;
  `uvm_component_utils(codec_res_agent)
  virtual codec_stream_if vif;
  codec_knobs          knobs;
  codec_res_driver     drv;
  codec_stream_monitor mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    drv = codec_res_driver::type_id::create("drv", this);
    mon = codec_stream_monitor::type_id::create("mon", this);
    drv.vif   = vif;
    drv.knobs = knobs;
    mon.vif   = vif;
    mon.tag   = "RES";
    mon.check_source = 1;
  endfunction
endclass

// Watches busy and the configuration: busy must be 1 while a packet is in flight and
// fall back to 0 after the last output word; config must not change while busy=1.
class codec_ctrl_monitor extends uvm_component;
  `uvm_component_utils(codec_ctrl_monitor)
  virtual codec_ctrl_if   ctrl;
  virtual codec_stream_if req;
  virtual codec_stream_if res;

  bit          in_started;
  int unsigned n_in, n_out;
  int unsigned infl_cyc, idle_busy_cyc;
  bit          busy_low_reported, stuck_reported;
  bit          cfg_valid;
  bit          s_enc;
  u64          s_eb, s_db, s_ix;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void flush();
    in_started = 0;
    n_in = 0;
    n_out = 0;
    infl_cyc = 0;
    idle_busy_cyc = 0;
    busy_low_reported = 0;
    stuck_reported = 0;
  endfunction

  function bit inflight();
    return in_started || (n_in != n_out);
  endfunction

  task run_phase(uvm_phase phase);
    flush();
    cfg_valid = 0;
    forever begin
      @(negedge ctrl.clock);
      #4;
      if (ctrl.reset === 1'b1) begin
        flush();
        continue;
      end
      if (ctrl.busy === 1'b1 && cfg_valid) begin
        if (ctrl.encoding !== s_enc || ctrl.enc_base !== s_eb || ctrl.dec_base !== s_db || ctrl.idx_base !== s_ix)
          `uvm_error("TB_CFG", "testbench changed configuration while busy=1")
      end
      if (ctrl.busy !== 1'b1) begin
        s_enc = ctrl.encoding;
        s_eb  = ctrl.enc_base;
        s_db  = ctrl.dec_base;
        s_ix  = ctrl.idx_base;
        cfg_valid = 1;
      end
      if (inflight()) begin
        infl_cyc++;
        idle_busy_cyc = 0;
        if (infl_cyc > 2 && ctrl.busy !== 1'b1 && !busy_low_reported) begin
          `uvm_error("BUSY_LOW", $sformatf("busy=0 while a packet is in flight (inputs done=%0d, outputs done=%0d, input started=%0d)",
                                           n_in, n_out, in_started))
          busy_low_reported = 1;
        end
      end else begin
        if (ctrl.busy === 1'b1) idle_busy_cyc++;
        else idle_busy_cyc = 0;
        if (idle_busy_cyc > 32 && !stuck_reported) begin
          `uvm_error("BUSY_STUCK", "busy=1 for >32 cycles although no packet is in flight")
          stuck_reported = 1;
        end
      end
      if (req.valid === 1'b1 && req.ready === 1'b1) begin
        if (!inflight()) begin
          infl_cyc = 0;
          busy_low_reported = 0;
          stuck_reported = 0;
        end
        in_started = 1;
        if (req.last === 1'b1) begin
          in_started = 0;
          n_in++;
        end
      end
      if (res.valid === 1'b1 && res.ready === 1'b1 && res.last === 1'b1) n_out++;
    end
  endtask
endclass
