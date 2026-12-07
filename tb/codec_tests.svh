class codec_base_test extends uvm_test;
  `uvm_component_utils(codec_base_test)
  codec_env    env;
  codec_knobs  knobs;
  codec_memory mem;
  virtual codec_ctrl_if ctrl;
  int unsigned seed;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!$value$plusargs("SEED=%d", seed)) seed = 2026;
    void'($urandom(seed));
    knobs = codec_knobs::type_id::create("knobs");
    mem   = codec_memory::type_id::create("mem");
    uvm_config_db#(codec_knobs)::set(this, "env", "knobs", knobs);
    uvm_config_db#(codec_memory)::set(this, "env", "mem", mem);
    env = codec_env::type_id::create("env", this);
    if (!uvm_config_db#(virtual codec_ctrl_if)::get(this, "", "ctrl_vif", ctrl)) `uvm_fatal("TEST", "no ctrl_vif")
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    `uvm_info("SEED", $sformatf("test=%s seed=%0d", get_type_name(), seed), UVM_NONE)
    hw_reset(4);
    body();
    repeat (20) @(negedge ctrl.clock);
    phase.drop_objection(this);
  endtask

  virtual task body();
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server rs;
    int n;
    rs = uvm_report_server::get_server();
    n = rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL);
    `uvm_info("RESULT", $sformatf("%s seed=%0d: %s", get_type_name(), seed, n ? "FAIL" : "PASS"), UVM_NONE)
  endfunction

  function void step(string what);
    `uvm_info("STEP", $sformatf("%s | %s", what, knobs.convert2string()), UVM_LOW)
  endfunction

  function void dump_ports(string why);
    `uvm_error("TIMEOUT_STATE", $sformatf({"%s at %0t\n  busy=%0d encoding=%0d enc_base=%016h dec_base=%016h idx=%0d",
                                           "\n  req valid=%0d ready=%0d   res valid=%0d ready=%0d",
                                           "\n  encMem valid=%0d ready=%0d addr=%016h   decMem valid=%0d ready=%0d addr=%016h",
                                           "\n  scoreboard pending=%0d, in-flight=%0d"},
                                          why, $time, ctrl.busy, ctrl.encoding, ctrl.enc_base, ctrl.dec_base, ctrl.idx_base,
                                          env.req_vif.valid, env.req_vif.ready, env.res_vif.valid, env.res_vif.ready,
                                          env.enc_vif.valid, env.enc_vif.ready, env.enc_vif.addr,
                                          env.dec_vif.valid, env.dec_vif.ready, env.dec_vif.addr,
                                          env.sb.pending(), env.ctrl_mon.inflight()))
  endfunction

  task cycles(int n);
    repeat (n) @(negedge ctrl.clock);
  endtask

  task hw_reset(int n = 4);
    @(negedge ctrl.clock);
    ctrl.reset = 1'b1;
    repeat (n) @(negedge ctrl.clock);
    env.flush();
    ctrl.reset = 1'b0;
    @(negedge ctrl.clock);
  endtask

  task wait_done(int max_cycles = 50000);
    int c;
    c = 0;
    while (env.sb.pending() != 0 || env.ctrl_mon.inflight()) begin
      @(negedge ctrl.clock);
      if (++c > max_cycles) begin
        dump_ports("packet did not complete");
        `uvm_fatal("TIMEOUT", $sformatf("no completion within %0d cycles", max_cycles))
      end
    end
    c = 0;
    while (ctrl.busy !== 1'b0) begin
      @(negedge ctrl.clock);
      if (++c > 200) begin
        dump_ports("busy did not return to 0 after the last output word");
        `uvm_error("IDLE_TIMEOUT", "continuing although busy=1")
        return;
      end
    end
  endtask

  task program_table(huff_table t, bit enc, u64 eb = 0, u64 db = 0);
    wait_done();
    if (eb == 0 && db == 0) rand_bases(eb, db, 0);
    mem.load(t, eb, db);
    @(negedge ctrl.clock);
    ctrl.encoding = enc;
    ctrl.enc_base = eb;
    ctrl.dec_base = db;
    ctrl.idx_base = t.root;
    env.sb.tbl = t;
    @(negedge ctrl.clock);
  endtask

  task send_words(beatq_t w, int abort_after = -1);
    codec_pkt_seq seq;
    seq = codec_pkt_seq::type_id::create("seq");
    seq.pkt = codec_pkt::type_id::create("pkt");
    seq.pkt.beats = w;
    seq.pkt.abort_after = abort_after;
    seq.start(env.req_agt.sqr);
  endtask

  task send_bytes(byteq_t d, int abort_after = -1);
    send_words(codec_model::words_from_bytes(d), abort_after);
  endtask

  task send_symbols_as_bits(huff_table t, byteq_t syms, int abort_after = -1);
    send_words(codec_model::words_from_bits(codec_model::encode_bits(t, syms)), abort_after);
  endtask

  task encode(huff_table t, byteq_t d, u64 eb = 0, u64 db = 0);
    program_table(t, 1, eb, db);
    send_bytes(d);
    wait_done();
  endtask

  task decode(huff_table t, byteq_t syms, u64 eb = 0, u64 db = 0);
    program_table(t, 0, eb, db);
    send_symbols_as_bits(t, syms);
    wait_done();
  endtask

  task wait_pending(int n, int max_cycles = 20000);
    int c;
    c = 0;
    while (env.sb.pending() < n) begin
      @(negedge ctrl.clock);
      if (++c > max_cycles) begin
        dump_ports("input packet was not accepted");
        `uvm_fatal("TIMEOUT", "input not accepted")
      end
    end
  endtask

  function void rand_bases(output u64 eb, output u64 db, input bit wide);
    u64 lim;
    lim = wide ? 64'hFFFF_FFFF_FFFF_E000 : 64'h0000_0000_FFFF_0000;
    do begin
      eb = (rand64() % lim) & ~64'h7;
      db = (rand64() % lim) & ~64'h7;
    end while (eb == 0 || db == 0 || (eb < db + 8 * 511 && db < eb + 8 * 256));
  endfunction

  function byteq_t str2bytes(string s);
    byteq_t r;
    for (int i = 0; i < s.len(); i++) r.push_back(s[i]);
    return r;
  endfunction

  function byteq_t repeat_byte(byte unsigned v, int n);
    byteq_t r;
    repeat (n) r.push_back(v);
    return r;
  endfunction

  function byteq_t rand_syms(huff_table t, int n);
    byteq_t s, r;
    s = t.symbols();
    repeat (n) r.push_back(s[$urandom_range(0, s.size() - 1)]);
    return r;
  endfunction

  function int unsigned nbits(huff_table t, byteq_t syms);
    int unsigned n;
    n = 0;
    foreach (syms[i]) n += t.len[syms[i]];
    return n;
  endfunction

  function huff_table tbl_text(string s);
    huff_table t;
    t = new({"text:", s});
    t.build_from_bytes(str2bytes(s));
    return t;
  endfunction

  function huff_table tbl_random(int nmin, int nmax, bit with_edges);
    huff_table t;
    u64 f[256];
    int target, n, s;
    for (int i = 0; i < 256; i++) f[i] = 0;
    target = $urandom_range(nmin, nmax);
    if (target < 2) target = 2;
    n = 0;
    if (with_edges) begin
      f[0]   = $urandom_range(1, 1000);
      f[255] = $urandom_range(1, 1000);
      n = 2;
    end
    while (n < target) begin
      s = $urandom_range(0, 255);
      if (f[s] == 0) begin
        f[s] = $urandom_range(1, 1000);
        n++;
      end
    end
    t = new($sformatf("random%0d", target));
    t.build_from_freq(f);
    return t;
  endfunction

  function huff_table tbl_freq2(byte unsigned a, int fa, byte unsigned b, int fb);
    huff_table t;
    u64 f[256];
    t = new($sformatf("two:%02h,%02h", a, b));
    for (int i = 0; i < 256; i++) f[i] = 0;
    f[a] = fa;
    f[b] = fb;
    t.build_from_freq(f);
    return t;
  endfunction

  function huff_table tbl_uniform();
    huff_table t;
    u64 f[256];
    t = new("uniform256");
    for (int i = 0; i < 256; i++) f[i] = 1;
    t.build_from_freq(f);
    return t;
  endfunction

  function huff_table tbl_single(byte unsigned v);
    huff_table t;
    u64 f[256];
    t = new($sformatf("single:%02h", v));
    for (int i = 0; i < 256; i++) f[i] = 0;
    f[v] = 5;
    t.build_from_freq(f);
    return t;
  endfunction

  function huff_table tbl_chain(int n);
    huff_table t;
    u64 f[256];
    u64 c;
    int s;
    t = new($sformatf("chain%0d", n));
    for (int i = 0; i < 256; i++) f[i] = 0;
    f[0]   = 1;
    f[255] = 1;
    c = 2;
    for (int k = 2; k < n; k++) begin
      do s = $urandom_range(1, 254); while (f[s] != 0);
      f[s] = c;
      c = c << 1;
    end
    t.build_from_freq(f);
    return t;
  endfunction

  function byteq_t deepest(huff_table t, int k);
    byteq_t r, all;
    int unsigned m;
    all = t.symbols();
    m = t.max_len();
    while (r.size() < k && m > 0) begin
      foreach (all[i]) if (t.len[all[i]] == m && r.size() < k) r.push_back(all[i]);
      m--;
    end
    return r;
  endfunction
endclass

class codec_spec_example_test extends codec_base_test;
  `uvm_component_utils(codec_spec_example_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t d;
    beatq_t w;
    t = tbl_text("abacabad");
    d = str2bytes("abacabad");
    w = codec_model::words_from_bits(codec_model::encode_bits(t, d));
    if (t.enc_entry(8'h61) != 64'h0400000000000000 || t.enc_entry(8'h62) != 64'h0800000000000002)
      `uvm_fatal("MODEL", "encode table differs from algorithm.md")
    if (t.root != 258 || t.dec_entry(258) != ((64'h61 << 16) | 257) || t.dec_entry(257) != ((64'h62 << 16) | 256) ||
        t.dec_entry(256) != ((64'h63 << 16) | 64'h64))
      `uvm_fatal("MODEL", "decode tree differs from algorithm.md")
    if (w.size() != 1 || w[0].data != 64'h4c9c000000000000 || w[0].bcnt != 13 || w[0].cnt != 2 || !w[0].last)
      `uvm_fatal("MODEL", "encoded word differs from algorithm.md")
    `uvm_info("MODEL", "reference model reproduces the algorithm.md example", UVM_NONE)
    knobs.set_clean();
    step("encode abacabad, bases 0x1000/0x2000");
    encode(t, d, 64'h1000, 64'h2000);
    step("decode abacabad, bases 0x1000/0x2000");
    decode(t, d, 64'h1000, 64'h2000);
    step("encode/decode abacabad, random bases");
    encode(t, d);
    decode(t, d);
  endtask
endclass

class codec_enc_sizes_test extends codec_base_test;
  `uvm_component_utils(codec_enc_sizes_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    int sizes[$];
    knobs.set_clean();
    t = tbl_random(10, 40, 1);
    for (int n = 1; n <= 24; n++) sizes.push_back(n);
    sizes = {sizes, 31, 32, 33, 63, 64, 65, 127, 128, 129, 255, 256, 257, 500};
    foreach (sizes[i]) begin
      step($sformatf("encode %0d byte(s)", sizes[i]));
      encode(t, rand_syms(t, sizes[i]));
    end
  endtask
endclass

// Decode inputs whose last word carries every bcnt 0..63.
class codec_dec_sizes_test extends codec_base_test;
  `uvm_component_utils(codec_dec_sizes_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t s;
    int tries;
    knobs.set_clean();
    t = tbl_random(10, 40, 1);
    for (int target = 0; target < 64; target++) begin
      s = rand_syms(t, $urandom_range(1, 60));
      tries = 0;
      while (nbits(t, s) % 64 != (target + 1) % 64 && tries < 2000) begin
        s = {s, rand_syms(t, 1)};
        tries++;
      end
      if (nbits(t, s) % 64 != (target + 1) % 64) begin
        `uvm_warning("STIM", $sformatf("could not build input with last bcnt=%0d", target))
        continue;
      end
      step($sformatf("decode %0d bits, last bcnt=%0d", nbits(t, s), target));
      decode(t, s);
    end
  endtask
endclass

class codec_edge_symbols_test extends codec_base_test;
  `uvm_component_utils(codec_edge_symbols_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t2, tu, ts;
    byteq_t d;
    int sizes[$] = '{1, 2, 7, 8, 9, 64, 65};
    byte unsigned singles[$] = '{8'h00, 8'hff, 8'h61};
    knobs.set_clean();
    t2 = tbl_freq2(8'h00, 3, 8'hff, 1);
    foreach (sizes[i]) begin
      step($sformatf("two symbols {00,ff}: %0d x 00 / x ff / mixed", sizes[i]));
      encode(t2, repeat_byte(8'h00, sizes[i]));
      encode(t2, repeat_byte(8'hff, sizes[i]));
      decode(t2, repeat_byte(8'h00, sizes[i]));
      decode(t2, repeat_byte(8'hff, sizes[i]));
      d = rand_syms(t2, sizes[i]);
      encode(t2, d);
      decode(t2, d);
    end
    tu = tbl_uniform();
    d.delete();
    for (int i = 0; i < 256; i++) d.push_back(i);
    step("all 256 symbols ascending");
    encode(tu, d);
    decode(tu, d);
    d.delete();
    for (int i = 255; i >= 0; i--) d.push_back(i);
    step("all 256 symbols descending");
    encode(tu, d);
    decode(tu, d);
    foreach (singles[k]) begin
      ts = tbl_single(singles[k]);
      foreach (sizes[i]) begin
        step($sformatf("one-symbol alphabet %02h, %0d symbol(s): code is a single 0 bit", singles[k], sizes[i]));
        encode(ts, repeat_byte(singles[k], sizes[i]));
      end
    end
  endtask
endclass

class codec_long_codes_test extends codec_base_test;
  `uvm_component_utils(codec_long_codes_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t deep, d;
    knobs.set_clean();
    t = tbl_chain(59);
    if (t.max_len() != 58) `uvm_fatal("MODEL", $sformatf("chain table max length %0d, want 58", t.max_len()))
    deep = deepest(t, 4);
    for (int n = 1; n <= 10; n++) begin
      step($sformatf("%0d x 58-bit code", n));
      encode(t, repeat_byte(deep[n % 2], n));
      decode(t, repeat_byte(deep[n % 2], n));
    end
    for (int k = 0; k < 20; k++) begin
      d = rand_syms(t, $urandom_range(1, 30));
      foreach (d[i]) if ($urandom_range(0, 1)) d[i] = deep[$urandom_range(0, deep.size() - 1)];
      step($sformatf("mixed long codes, %0d symbols, %0d bits", d.size(), nbits(t, d)));
      encode(t, d);
      decode(t, d);
    end
  endtask
endclass

class codec_backpressure_test extends codec_base_test;
  `uvm_component_utils(codec_backpressure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table tu, t;
    byteq_t d;
    knobs.set_clean();
    tu = tbl_uniform();

    step("receiver blocked for 800 cycles, 1000-byte packet (125 output words > 64-word queue)");
    program_table(tu, 1);
    knobs.res_block = 1;
    d = rand_syms(tu, 1000);
    fork
      send_bytes(d);
    join_none
    cycles(800);
    knobs.res_block = 0;
    wait_done();

    step("receiver blocked for 300 cycles, short decode packet");
    t = tbl_random(5, 30, 1);
    program_table(t, 0);
    knobs.res_block = 1;
    d = rand_syms(t, 40);
    fork
      send_symbols_as_bits(t, d);
    join_none
    cycles(300);
    knobs.res_block = 0;
    wait_done();

    for (int k = 0; k < 30; k++) begin
      knobs.res_ready_pct = (k % 3 == 0) ? 10 : (k % 3 == 1) ? 50 : 80;
      t = tbl_random(2, 60, k % 2);
      d = rand_syms(t, $urandom_range(1, 200));
      step($sformatf("random ready, %0d symbols", d.size()));
      if (k % 2) encode(t, d);
      else decode(t, d);
    end
  endtask
endclass

class codec_mem_latency_test extends codec_base_test;
  `uvm_component_utils(codec_mem_latency_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t d;
    int lat_min[$] = '{1, 7, 0};
    int lat_max[$] = '{1, 7, 12};
    knobs.set_clean();
    foreach (lat_min[j]) begin
      knobs.mem_lat_min = lat_min[j];
      knobs.mem_lat_max = lat_max[j];
      for (int k = 0; k < 10; k++) begin
        t = tbl_random(2, 80, k % 2);
        d = rand_syms(t, $urandom_range(1, 120));
        step($sformatf("memory latency, %0d symbols", d.size()));
        encode(t, d);
        decode(t, d);
      end
    end
  endtask
endclass

class codec_bases_test extends codec_base_test;
  `uvm_component_utils(codec_bases_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t, tr;
    byteq_t d;
    u64 eb, db;
    knobs.set_clean();
    t = tbl_random(5, 50, 1);
    for (int k = 0; k < 12; k++) begin
      rand_bases(eb, db, 1);
      d = rand_syms(t, $urandom_range(1, 60));
      step($sformatf("wide bases enc=%016h dec=%016h", eb, db));
      encode(t, d, eb, db);
      decode(t, d, eb, db);
    end
    step("tables back to back: dec_base = enc_base + 0x800");
    eb = 64'h0000_0000_0040_0000;
    db = eb + 8 * 256;
    d = rand_syms(t, 50);
    encode(t, d, eb, db);
    decode(t, d, eb, db);
    step("tables back to back: enc_base = dec_base + 0xff8");
    db = 64'h0000_0000_0080_0000;
    eb = db + 8 * 511;
    encode(t, d, eb, db);
    decode(t, d, eb, db);
    for (int k = 0; k < 8; k++) begin
      tr = t.remapped(k == 0);
      d = rand_syms(tr, $urandom_range(1, 60));
      step($sformatf("tree with permuted node indices, root=%0d", tr.root));
      decode(tr, d);
    end
  endtask
endclass

class codec_repeat_test extends codec_base_test;
  `uvm_component_utils(codec_repeat_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table tabs[3];
    huff_table t;
    byteq_t d;
    knobs.set_clean();
    tabs[0] = tbl_random(2, 10, 0);
    tabs[1] = tbl_random(30, 120, 1);
    tabs[2] = tbl_chain(30);
    for (int k = 0; k < 30; k++) begin
      t = tabs[$urandom_range(0, 2)];
      d = rand_syms(t, $urandom_range(1, 80));
      step($sformatf("packet %0d: table %s, mode %s", k, t.name, (k % 3 == 0) ? "dec" : "enc"));
      if (k % 3 == 0) decode(t, d);
      else encode(t, d);
    end
    t = tabs[1];
    d = rand_syms(t, 33);
    step("same encode packet three times without reprogramming");
    program_table(t, 1);
    repeat (3) begin
      send_bytes(d);
      wait_done();
    end
    step("same decode packet three times without reprogramming");
    program_table(t, 0);
    repeat (3) begin
      send_symbols_as_bits(t, d);
      wait_done();
    end
  endtask
endclass

class codec_reset_test extends codec_base_test;
  `uvm_component_utils(codec_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t, t2;
    byteq_t d;
    knobs.set_clean();
    t  = tbl_random(5, 40, 1);
    t2 = tbl_random(5, 40, 0);

    step("reset while idle, then encode and decode");
    encode(t, rand_syms(t, 20));
    hw_reset(4);
    encode(t2, rand_syms(t2, 20));
    decode(t2, rand_syms(t2, 20));

    step("reset after 2 of 5 input words (encode), then a new packet in the other mode");
    program_table(t, 1);
    send_bytes(rand_syms(t, 40), 2);
    cycles(20);
    hw_reset(4);
    decode(t2, rand_syms(t2, 30));
    encode(t2, rand_syms(t2, 30));

    step("reset in the middle of a decode input packet");
    d = rand_syms(t, 120);
    program_table(t, 0);
    send_symbols_as_bits(t, d, 1);
    cycles(20);
    hw_reset(4);
    decode(t, rand_syms(t, 30));

    step("reset while output words wait for a blocked receiver");
    program_table(t, 1);
    knobs.res_block = 1;
    send_bytes(rand_syms(t, 16));
    wait_pending(1);
    cycles(30);
    hw_reset(4);
    knobs.res_block = 0;
    encode(t, rand_syms(t, 16));
    decode(t, rand_syms(t, 16));

    step("reset while a table read waits for memory ready");
    knobs.mem_lat_min = 50;
    knobs.mem_lat_max = 50;
    program_table(t, 1);
    send_bytes(rand_syms(t, 6));
    wait_pending(1);
    cycles(5);
    hw_reset(4);
    knobs.set_clean();
    encode(t2, rand_syms(t2, 25));
    decode(t2, rand_syms(t2, 25));
  endtask
endclass

class codec_garbage_test extends codec_base_test;
  `uvm_component_utils(codec_garbage_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t d;
    knobs.set_clean();
    knobs.garbage = 1;
    for (int k = 0; k < 15; k++) begin
      t = tbl_random(2, 60, k % 2);
      d = rand_syms(t, $urandom_range(1, 100));
      step($sformatf("noise in ignored fields, %0d symbols", d.size()));
      encode(t, d);
      decode(t, d);
    end
  endtask
endclass

class codec_random_test extends codec_base_test;
  `uvm_component_utils(codec_random_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t d;
    u64 eb, db;
    int kind;
    bit enc;
    for (int k = 0; k < 40; k++) begin
      knobs.set_random();
      kind = $urandom_range(0, 5);
      case (kind)
        0: t = tbl_random(2, 20, 0);
        1: t = tbl_random(20, 256, 1);
        2: t = tbl_uniform();
        3: t = tbl_chain($urandom_range(3, 59));
        4: t = tbl_freq2($urandom_range(0, 255), $urandom_range(1, 9), 8'h00, $urandom_range(1, 9));
        default: t = tbl_single($urandom_range(0, 255));
      endcase
      enc = (t.nsym == 1) ? 1 : $urandom_range(0, 1);
      if (!enc && $urandom_range(0, 2) == 0) t = t.remapped();
      d = rand_syms(t, $urandom_range(1, 250));
      rand_bases(eb, db, $urandom_range(0, 1));
      step($sformatf("random packet %0d: %s %s, %0d symbols", k, enc ? "encode" : "decode", t.name, d.size()));
      if (enc) encode(t, d, eb, db);
      else decode(t, d, eb, db);
      if ($urandom_range(0, 19) == 0) begin
        step("random idle reset");
        hw_reset($urandom_range(1, 6));
      end
    end
  endtask
endclass

class codec_repro_bcnt_test extends codec_base_test;
  `uvm_component_utils(codec_repro_bcnt_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t d;
    knobs.set_clean();
    t = tbl_text("ab");
    d = str2bytes("aa");
    step("CODEC-01: two one-bit codes must produce bcnt=1");
    encode(t, d, 64'h1000, 64'h2000);
  endtask
endclass

class codec_repro_encode_b_test extends codec_base_test;
  `uvm_component_utils(codec_repro_encode_b_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t d;
    knobs.set_clean();
    t = tbl_text("ab");
    d = str2bytes("b");
    step("CODEC-02: symbol b has code 1 and must produce 0x8000000000000000");
    encode(t, d, 64'h1000, 64'h2000);
  endtask
endclass

class codec_repro_decode_c_test extends codec_base_test;
  `uvm_component_utils(codec_repro_decode_c_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task body();
    huff_table t;
    byteq_t d;
    knobs.set_clean();
    t = tbl_text("abacabad");
    d = str2bytes("c");
    step("CODEC-03: code 110 must decode to byte 0x63 (c)");
    decode(t, d, 64'h1000, 64'h2000);
  endtask
endclass
