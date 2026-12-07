class codec_coverage extends uvm_component;
  `uvm_component_utils(codec_coverage)
  int unsigned hits[string];
  bit          enc_last_seen[64];
  bit          dec_last_seen[64];

  int s_mode, s_words, s_last_bcnt, s_maxlen, s_nsym, s_has0, s_has255;
  int s_lat, s_ready, s_garbage, s_gap, s_remap;

`ifndef CODEC_NO_CG
  covergroup cg;
    cp_mode:      coverpoint s_mode      { bins dec = {0}; bins enc = {1}; }
    cp_words:     coverpoint s_words     { bins one = {1}; bins w2_7 = {[2:7]}; bins w8_64 = {[8:64]}; bins w65_up = {[65:1000000]}; }
    cp_last_bcnt: coverpoint s_last_bcnt { bins b[] = {[0:63]}; }
    cp_maxlen:    coverpoint s_maxlen    { bins l1 = {1}; bins l2_8 = {[2:8]}; bins l9_31 = {[9:31]}; bins l32_57 = {[32:57]}; bins l58 = {58}; }
    cp_nsym:      coverpoint s_nsym      { bins one = {1}; bins two = {2}; bins few = {[3:16]}; bins many = {[17:255]}; bins all = {256}; }
    cp_has0:      coverpoint s_has0      { bins no = {0}; bins yes = {1}; }
    cp_has255:    coverpoint s_has255    { bins no = {0}; bins yes = {1}; }
    cp_lat:       coverpoint s_lat       { bins zero = {0}; bins lat1_3 = {[1:3]}; bins lat4_up = {[4:1000]}; }
    cp_ready:     coverpoint s_ready     { bins always_ready = {100}; bins mostly = {[50:99]}; bins rarely = {[0:49]}; }
    cp_garbage:   coverpoint s_garbage   { bins off = {0}; bins on = {1}; }
    cp_gap:       coverpoint s_gap       { bins none = {0}; bins some = {[1:100]}; }
    cp_remap:     coverpoint s_remap     { bins plain = {0}; bins remapped = {1}; }
  endgroup
`endif

  function new(string name, uvm_component parent);
    super.new(name, parent);
`ifndef CODEC_NO_CG
    cg = new();
`endif
  endfunction

  function void hit(string key);
    if (hits.exists(key)) hits[key]++;
    else hits[key] = 1;
  endfunction

  function void sample_pkt(bit enc, codec_pkt in_pkt, byteq_t syms, huff_table t, codec_knobs k);
    string m;
    s_mode      = enc;
    s_words     = in_pkt.beats.size();
    s_last_bcnt = in_pkt.beats[in_pkt.beats.size() - 1].bcnt;
    s_maxlen    = t.max_len();
    s_nsym      = t.nsym;
    s_has0      = 0;
    s_has255    = 0;
    foreach (syms[i]) begin
      if (syms[i] == 8'h00) s_has0 = 1;
      if (syms[i] == 8'hff) s_has255 = 1;
    end
    s_lat     = k.mem_lat_max;
    s_ready   = k.res_block ? 0 : k.res_ready_pct;
    s_garbage = k.garbage;
    s_gap     = k.req_gap_max;
    s_remap   = t.is_remapped;
`ifndef CODEC_NO_CG
    cg.sample();
`endif
    m = enc ? "enc" : "dec";
    if (enc) enc_last_seen[s_last_bcnt] = 1;
    else dec_last_seen[s_last_bcnt] = 1;
    hit($sformatf("%s.words=%s", m, s_words == 1 ? "1" : s_words < 8 ? "2..7" : s_words <= 64 ? "8..64" : ">64"));
    hit($sformatf("%s.maxlen=%s", m, s_maxlen == 1 ? "1" : s_maxlen <= 8 ? "2..8" : s_maxlen < 32 ? "9..31" : s_maxlen < 58 ? "32..57" : "58"));
    hit($sformatf("%s.nsym=%s", m, s_nsym == 1 ? "1" : s_nsym == 2 ? "2" : s_nsym <= 16 ? "3..16" : s_nsym < 256 ? "17..255" : "256"));
    if (s_has0) hit({m, ".symbol_00"});
    if (s_has255) hit({m, ".symbol_ff"});
    hit($sformatf("%s.mem_lat=%s", m, s_lat == 0 ? "0" : s_lat < 4 ? "1..3" : ">=4"));
    hit($sformatf("%s.ready=%s", m, s_ready == 100 ? "100%" : s_ready >= 50 ? "50..99%" : "<50%"));
    hit($sformatf("%s.garbage=%0d", m, s_garbage));
    hit($sformatf("%s.input_gaps=%s", m, s_gap == 0 ? "none" : "some"));
    hit($sformatf("%s.remapped_tree=%0d", m, s_remap));
  endfunction

  function void report_phase(uvm_phase phase);
    string s;
    int ne, nd;
    ne = 0;
    nd = 0;
    foreach (enc_last_seen[i]) if (enc_last_seen[i]) ne++;
    foreach (dec_last_seen[i]) if (dec_last_seen[i]) nd++;
    s = $sformatf("\n  input last-word bcnt seen: encode %0d/8 (7,15..63), decode %0d/64", ne, nd);
    foreach (hits[k]) s = {s, $sformatf("\n  %-28s %0d", k, hits[k])};
    `uvm_info("COVERAGE", s, UVM_NONE)
  endfunction
endclass
