class codec_pkt extends uvm_sequence_item;
  `uvm_object_utils(codec_pkt)
  beat_t beats[$];
  int    abort_after = -1;
  time   t_start;
  time   t_end;

  function new(string name = "codec_pkt");
    super.new(name);
  endfunction

  function string convert2string();
    string s;
    s = $sformatf("%0d word(s) [%0t..%0t]", beats.size(), t_start, t_end);
    foreach (beats[i]) s = {s, $sformatf("\n    [%0d] %s", i, beat2str(beats[i]))};
    return s;
  endfunction
endclass

class codec_pkt_seq extends uvm_sequence #(codec_pkt);
  `uvm_object_utils(codec_pkt_seq)
  codec_pkt pkt;

  function new(string name = "codec_pkt_seq");
    super.new(name);
  endfunction

  task body();
    start_item(pkt);
    finish_item(pkt);
  endtask
endclass

typedef uvm_sequencer #(codec_pkt) codec_sequencer;

class codec_knobs extends uvm_object;
  `uvm_object_utils(codec_knobs)
  int unsigned req_gap_max   = 0;
  int unsigned res_ready_pct = 100;
  bit          res_block     = 0;
  int unsigned mem_lat_min   = 0;
  int unsigned mem_lat_max   = 0;
  bit          garbage       = 0;

  function new(string name = "codec_knobs");
    super.new(name);
  endfunction

  function void set_clean();
    req_gap_max   = 0;
    res_ready_pct = 100;
    res_block     = 0;
    mem_lat_min   = 0;
    mem_lat_max   = 0;
    garbage       = 0;
  endfunction

  function void set_random();
    int unsigned pcts[4] = '{100, 80, 50, 20};
    req_gap_max   = $urandom_range(0, 4);
    res_ready_pct = pcts[$urandom_range(0, 3)];
    res_block     = 0;
    mem_lat_min   = 0;
    mem_lat_max   = $urandom_range(0, 8);
    garbage       = $urandom_range(0, 1);
  endfunction

  function string convert2string();
    return $sformatf("gap<=%0d ready=%0d%% block=%0d mem_lat=%0d..%0d garbage=%0d",
                     req_gap_max, res_ready_pct, res_block, mem_lat_min, mem_lat_max, garbage);
  endfunction
endclass
