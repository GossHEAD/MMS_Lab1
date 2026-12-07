class codec_memory extends uvm_object;
  `uvm_object_utils(codec_memory)
  u64  words[u64];
  byte kind[u64];
  u64  enc_base;
  u64  dec_base;

  localparam byte KIND_ENC = 1;
  localparam byte KIND_DEC = 2;

  function new(string name = "codec_memory");
    super.new(name);
  endfunction

  function void load(huff_table t, u64 eb, u64 db);
    words.delete();
    kind.delete();
    enc_base = eb;
    dec_base = db;
    for (int s = 0; s < 256; s++) begin
      words[eb + 8 * s] = t.enc_entry(s);
      kind[eb + 8 * s]  = KIND_ENC;
    end
    for (int n = 0; n < 511; n++) begin
      if (t.used[n]) begin
        if (kind.exists(db + 8 * n)) `uvm_fatal("TB_MEM", "encode and decode tables overlap")
        words[db + 8 * n] = t.dec_entry(n);
        kind[db + 8 * n]  = KIND_DEC;
      end
    end
  endfunction
endclass

class codec_mem_agent extends uvm_component;
  `uvm_component_utils(codec_mem_agent)
  virtual codec_mem_if  vif;
  virtual codec_ctrl_if ctrl;
  codec_memory mem;
  codec_knobs  knobs;
  bit          is_enc;
  string       port;
  int unsigned n_ops;
  int unsigned max_lat_seen;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function int unsigned pick_latency();
    if (knobs.mem_lat_max <= knobs.mem_lat_min) return knobs.mem_lat_min;
    return $urandom_range(knobs.mem_lat_min, knobs.mem_lat_max);
  endfunction

  function u64 noise();
    return knobs.garbage ? rand64() : 64'd0;
  endfunction

  function void check_request(u64 a, bit m);
    if (a[2:0] != 3'd0)
      `uvm_error("MEM_ALIGN", $sformatf("%s port: address %016h is not a multiple of 8", port, a))
    if (m)
      `uvm_error("MEM_WRITE", $sformatf("%s port: write request to %016h; Codec only reads tables", port, a))
    if (is_enc && ctrl.encoding !== 1'b1)
      `uvm_error("MEM_PORT", $sformatf("encode-table port used in decode mode, addr %016h", a))
    if (!is_enc && ctrl.encoding !== 1'b0)
      `uvm_error("MEM_PORT", $sformatf("decode-table port used in encode mode, addr %016h", a))
  endfunction

  function u64 read_word(u64 a);
    u64 off;
    if (!mem.words.exists(a)) begin
      if (is_enc) begin
        off = a - mem.enc_base;
        `uvm_error("MEM_UNMAPPED", $sformatf("encode port read %016h: outside table [%016h..+0x7f8] (offset %0h)",
                                             a, mem.enc_base, off))
      end else begin
        off = a - mem.dec_base;
        if (a >= mem.dec_base && off <= 64'd8 * 510 && off[2:0] == 0)
          `uvm_error("MEM_UNMAPPED", $sformatf("decode port read %016h = unused node index %0d (unused nodes must not be read)",
                                               a, off / 8))
        else
          `uvm_error("MEM_UNMAPPED", $sformatf("decode port read %016h: outside tree [%016h..+0xff0]", a, mem.dec_base))
      end
      return 64'hDEAD_BEEF_DEAD_BEEF;
    end
    if (is_enc && mem.kind[a] != codec_memory::KIND_ENC)
      `uvm_error("MEM_WRONG_TABLE", $sformatf("encode port read %016h, which belongs to the decode tree", a))
    if (!is_enc && mem.kind[a] != codec_memory::KIND_DEC)
      `uvm_error("MEM_WRONG_TABLE", $sformatf("decode port read %016h, which belongs to the encode table", a))
    if (is_enc && mem.words[a] == 0)
      `uvm_warning("MEM_ENC_ABSENT", $sformatf("encode port read entry of absent symbol %0d (addr %016h)",
                                               (a - mem.enc_base) / 8, a))
    return mem.words[a];
  endfunction

  task run_phase(uvm_phase phase);
    bit          pending;
    u64          a, w;
    bit          m;
    int unsigned left, lat;
    pending = 0;
    a = 0; w = 0; m = 0; left = 0; lat = 0;
    vif.ready = 1'b0;
    vif.rdata = '0;
    forever begin
      @(negedge vif.clock);
      #1;
      if (vif.reset === 1'b1) begin
        pending   = 0;
        vif.ready = 1'b0;
        continue;
      end
      if (vif.valid === 1'b1) begin
        if (!pending) begin
          pending = 1;
          a       = vif.addr;
          m       = vif.mode;
          w       = vif.wdata;
          lat     = pick_latency();
          left    = lat;
          check_request(a, m);
        end else if (vif.addr !== a || vif.mode !== m || (m && vif.wdata !== w)) begin
          `uvm_error("MEM_UNSTABLE", $sformatf("%s port: request changed before ready: addr %016h->%016h mode %0d->%0d",
                                               port, a, vif.addr, m, vif.mode))
          a = vif.addr;
          m = vif.mode;
          w = vif.wdata;
        end
        if (left == 0) begin
          vif.ready = 1'b1;
          vif.rdata = m ? noise() : read_word(a);
        end else begin
          vif.ready = 1'b0;
          vif.rdata = noise();
          left--;
        end
      end else begin
        if (pending)
          `uvm_error("MEM_DROP", $sformatf("%s port: valid dropped before ready, addr %016h", port, a))
        pending   = 0;
        vif.ready = 1'b0;
        vif.rdata = noise();
      end
      #3;
      if (vif.valid === 1'b1 && vif.ready === 1'b1) begin
        pending = 0;
        n_ops++;
        if (lat > max_lat_seen) max_lat_seen = lat;
        `uvm_info("MEM", $sformatf("%s RD addr=%016h data=%016h lat=%0d", port, a, vif.rdata, lat), UVM_HIGH)
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("MEM", $sformatf("%s port: %0d operations, max latency %0d", port, n_ops, max_lat_seen), UVM_LOW)
  endfunction
endclass
