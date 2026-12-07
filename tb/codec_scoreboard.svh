`uvm_analysis_imp_decl(_req)
`uvm_analysis_imp_decl(_res)

class codec_scoreboard extends uvm_component;
  `uvm_component_utils(codec_scoreboard)
  uvm_analysis_imp_req #(codec_pkt, codec_scoreboard) req_imp;
  uvm_analysis_imp_res #(codec_pkt, codec_scoreboard) res_imp;
  virtual codec_ctrl_if ctrl;
  huff_table     tbl;
  codec_coverage cov;
  codec_knobs    knobs;

  codec_pkt    exp_q[$];
  string       desc_q[$];
  int unsigned n_in, n_ok, n_bad, n_unexpected;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    req_imp = new("req_imp", this);
    res_imp = new("res_imp", this);
  endfunction

  function int unsigned pending();
    return exp_q.size();
  endfunction

  function void flush();
    if (exp_q.size() != 0) `uvm_info("SB", $sformatf("reset: dropped %0d expected packet(s)", exp_q.size()), UVM_LOW)
    exp_q.delete();
    desc_q.delete();
  endfunction

  function void write_req(codec_pkt p);
    codec_pkt e;
    byteq_t   d;
    bitq_t    b;
    bit       ok;
    bit       enc;
    if (tbl == null) `uvm_fatal("SB", "no table configured")
    enc = (ctrl.encoding === 1'b1);
    e = codec_pkt::type_id::create("exp");
    n_in++;
    if (enc) begin
      d = codec_model::bytes_from_words(p.beats);
      e.beats = codec_model::words_from_bits(codec_model::encode_bits(tbl, d));
      desc_q.push_back($sformatf("pkt#%0d encode %0d byte(s), table %s", n_in, d.size(), tbl.name));
      cov.sample_pkt(1, p, d, tbl, knobs);
    end else begin
      b = codec_model::bits_from_words(p.beats);
      d = codec_model::decode_bits(tbl, b, ok);
      if (!ok) `uvm_fatal("TB_STIM", "decode input is not a whole number of valid codes")
      e.beats = codec_model::words_from_bytes(d);
      desc_q.push_back($sformatf("pkt#%0d decode %0d bit(s) -> %0d byte(s), table %s root=%0d",
                                 n_in, b.size(), d.size(), tbl.name, tbl.root));
      cov.sample_pkt(0, p, d, tbl, knobs);
    end
    e.t_start = p.t_start;
    exp_q.push_back(e);
  endfunction

  function string dump(codec_pkt p, int around);
    string s;
    int lo, hi;
    lo = (around > 3) ? around - 3 : 0;
    hi = (around + 4 < p.beats.size()) ? around + 4 : p.beats.size();
    if (lo > 0) s = {s, "\n      ..."};
    for (int i = lo; i < hi; i++) s = {s, $sformatf("\n      [%0d] %s", i, beat2str(p.beats[i]))};
    if (hi < p.beats.size()) s = {s, $sformatf("\n      ... (%0d words total)", p.beats.size())};
    return s;
  endfunction

  function void write_res(codec_pkt p);
    codec_pkt e;
    string    desc;
    int       first;
    int       n;
    if (exp_q.size() == 0) begin
      n_unexpected++;
      `uvm_error("SB_UNEXPECTED", {"output packet with no matching input packet: ", p.convert2string()})
      return;
    end
    e    = exp_q.pop_front();
    desc = desc_q.pop_front();
    first = -1;
    n = (e.beats.size() > p.beats.size()) ? e.beats.size() : p.beats.size();
    for (int i = 0; i < n && first < 0; i++) begin
      if (i >= e.beats.size() || i >= p.beats.size()) first = i;
      else if (e.beats[i].data != p.beats[i].data || e.beats[i].bcnt != p.beats[i].bcnt ||
               e.beats[i].cnt != p.beats[i].cnt || e.beats[i].last != p.beats[i].last) first = i;
    end
    if (first < 0) begin
      n_ok++;
      `uvm_info("SB", {"match: ", desc}, UVM_MEDIUM)
    end else begin
      n_bad++;
      `uvm_error("SB_MISMATCH", $sformatf("%s\n  output time %0t..%0t, first difference at word %0d (expected %0d words, got %0d)\n  expected:%s\n  got:%s",
                                          desc, p.t_start, p.t_end, first, e.beats.size(), p.beats.size(),
                                          dump(e, first), dump(p, first)))
    end
  endfunction

  function void check_phase(uvm_phase phase);
    if (exp_q.size() != 0)
      `uvm_error("SB_MISSING", $sformatf("%0d expected output packet(s) never arrived; first: %s", exp_q.size(), desc_q[0]))
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SB", $sformatf("inputs=%0d matched=%0d mismatched=%0d unexpected=%0d missing=%0d",
                              n_in, n_ok, n_bad, n_unexpected, exp_q.size()), UVM_NONE)
  endfunction
endclass
