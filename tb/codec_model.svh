typedef bit [63:0] u64;
typedef bit           bitq_t[$];
typedef byte unsigned byteq_t[$];

typedef struct {
  u64          data;
  int unsigned bcnt;
  u64          cnt;
  bit          last;
} beat_t;

typedef beat_t beatq_t[$];

function automatic u64 rand64();
  return {$urandom(), $urandom()};
endfunction

function automatic u64 low_mask(int unsigned bcnt);
  if (bcnt >= 63) return 64'd0;
  return (64'd1 << (63 - bcnt)) - 64'd1;
endfunction

function automatic string beat2str(beat_t b);
  return $sformatf("data=%016h bcnt=%0d cnt=%0d last=%0d", b.data, b.bcnt, b.cnt, b.last);
endfunction

class huff_table;
  string       name;
  int unsigned len[256];
  u64          code[256];
  bit          used[511];
  bit          leaf[511];
  int unsigned lft[511];
  int unsigned rgt[511];
  byte unsigned sym[511];
  int unsigned root;
  int unsigned nsym;
  bit          is_remapped;

  u64 nf[511];
  u64 nl[511];

  function new(string name = "table");
    this.name = name;
    clear();
  endfunction

  function void clear();
    for (int i = 0; i < 256; i++) begin
      len[i]  = 0;
      code[i] = 0;
    end
    for (int i = 0; i < 511; i++) begin
      used[i] = 0;
      leaf[i] = 0;
      lft[i]  = 0;
      rgt[i]  = 0;
      sym[i]  = 0;
      nf[i]   = 0;
      nl[i]   = 0;
    end
    root = 0;
    nsym = 0;
  endfunction

  function int pop_min(ref int alive[$]);
    int best_pos;
    int b, c;
    best_pos = 0;
    for (int i = 1; i < alive.size(); i++) begin
      b = alive[best_pos];
      c = alive[i];
      if (nf[c] < nf[b] || (nf[c] == nf[b] && (nl[c] < nl[b] || (nl[c] == nl[b] && c < b))))
        best_pos = i;
    end
    b = alive[best_pos];
    alive.delete(best_pos);
    return b;
  endfunction

  function void build_from_freq(u64 freq[256]);
    int alive[$];
    int next_idx;
    int a, b, n;
    int st_n[$];
    u64 st_c[$];
    int st_l[$];
    u64 c;
    int l;
    clear();
    for (int s = 0; s < 256; s++) begin
      if (freq[s] != 0) begin
        nf[s]   = freq[s];
        nl[s]   = s;
        used[s] = 1;
        leaf[s] = 1;
        sym[s]  = s;
        alive.push_back(s);
        nsym++;
      end
    end
    if (nsym == 0) `uvm_fatal("MODEL", "empty alphabet")
    if (nsym == 1) begin
      root = alive[0];
      len[alive[0]]  = 1;
      code[alive[0]] = 0;
      return;
    end
    next_idx = 256;
    while (alive.size() > 1) begin
      a = pop_min(alive);
      b = pop_min(alive);
      n = next_idx;
      next_idx++;
      nf[n]   = nf[a] + nf[b];
      nl[n]   = nl[a] + nl[b] + 256;
      used[n] = 1;
      lft[n]  = a;
      rgt[n]  = b;
      alive.push_back(n);
    end
    root = alive[0];
    st_n.push_back(root);
    st_c.push_back(0);
    st_l.push_back(0);
    while (st_n.size() > 0) begin
      n = st_n.pop_back();
      c = st_c.pop_back();
      l = st_l.pop_back();
      if (leaf[n]) begin
        if (l > 58) `uvm_fatal("MODEL", $sformatf("%s: code of symbol %0d is %0d bits (>58)", name, sym[n], l))
        len[sym[n]]  = l;
        code[sym[n]] = c;
      end else begin
        st_n.push_back(lft[n]); st_c.push_back(c << 1);          st_l.push_back(l + 1);
        st_n.push_back(rgt[n]); st_c.push_back((c << 1) | 64'd1); st_l.push_back(l + 1);
      end
    end
  endfunction

  function void build_from_bytes(byteq_t data);
    u64 freq[256];
    for (int i = 0; i < 256; i++) freq[i] = 0;
    foreach (data[i]) freq[data[i]]++;
    build_from_freq(freq);
  endfunction

  function u64 enc_entry(int s);
    return (u64'(len[s]) << 58) | code[s];
  endfunction

  function u64 dec_entry(int n);
    if (leaf[n]) return (u64'(16'hffff) << 16) | u64'(sym[n]);
    return (u64'(lft[n] & 16'hffff) << 16) | u64'(rgt[n] & 16'hffff);
  endfunction

  function int unsigned max_len();
    int unsigned m = 0;
    for (int s = 0; s < 256; s++) if (len[s] > m) m = len[s];
    return m;
  endfunction

  function byteq_t symbols();
    byteq_t r;
    for (int s = 0; s < 256; s++) if (len[s] != 0) r.push_back(s);
    return r;
  endfunction

  function huff_table remapped(bit root_at_zero = 0);
    huff_table t;
    int perm[511];
    int map[511];
    int j, tmp;
    t = new({name, "_remap"});
    for (int i = 0; i < 511; i++) perm[i] = i;
    for (int i = 510; i > 0; i--) begin
      j = $urandom_range(0, i);
      tmp = perm[i]; perm[i] = perm[j]; perm[j] = tmp;
    end
    if (root_at_zero) begin
      for (int i = 0; i < 511; i++) if (perm[i] == 0) j = i;
      tmp = perm[root]; perm[root] = 0; perm[j] = tmp;
    end
    for (int i = 0; i < 511; i++) map[i] = perm[i];
    for (int s = 0; s < 256; s++) begin
      t.len[s]  = len[s];
      t.code[s] = code[s];
    end
    t.nsym = nsym;
    for (int n = 0; n < 511; n++) begin
      if (used[n]) begin
        t.used[map[n]] = 1;
        t.leaf[map[n]] = leaf[n];
        t.sym[map[n]]  = sym[n];
        if (!leaf[n]) begin
          t.lft[map[n]] = map[lft[n]];
          t.rgt[map[n]] = map[rgt[n]];
        end
      end
    end
    t.root = map[root];
    t.is_remapped = 1;
    return t;
  endfunction
endclass

class codec_model;
  static function bitq_t encode_bits(huff_table t, byteq_t data);
    bitq_t r;
    int unsigned l;
    foreach (data[i]) begin
      l = t.len[data[i]];
      if (l == 0) `uvm_fatal("MODEL", $sformatf("symbol %02h is absent in table %s", data[i], t.name))
      for (int k = int'(l) - 1; k >= 0; k--) r.push_back(t.code[data[i]][k]);
    end
    return r;
  endfunction

  static function byteq_t decode_bits(huff_table t, bitq_t bits, output bit ok);
    byteq_t r;
    int unsigned node;
    ok = 1;
    if (t.nsym < 2) `uvm_fatal("MODEL", "decode of a one-symbol tree is not specified")
    node = t.root;
    foreach (bits[i]) begin
      node = bits[i] ? t.rgt[node] : t.lft[node];
      if (!t.used[node]) begin
        ok = 0;
        return r;
      end
      if (t.leaf[node]) begin
        r.push_back(t.sym[node]);
        node = t.root;
      end
    end
    if (node != t.root) ok = 0;
    return r;
  endfunction

  static function beatq_t words_from_bits(bitq_t b);
    beatq_t r;
    beat_t w;
    int n, i, k;
    n = b.size();
    i = 0;
    while (i < n) begin
      k = (n - i > 64) ? 64 : n - i;
      w.data = 0;
      for (int j = 0; j < k; j++) w.data[63 - j] = b[i + j];
      w.bcnt = k - 1;
      w.cnt  = (k + 7) / 8;
      w.last = (i + k == n);
      r.push_back(w);
      i += k;
    end
    return r;
  endfunction

  static function beatq_t words_from_bytes(byteq_t d);
    beatq_t r;
    beat_t w;
    int n, i, k;
    n = d.size();
    i = 0;
    while (i < n) begin
      k = (n - i > 8) ? 8 : n - i;
      w.data = 0;
      for (int j = 0; j < k; j++) w.data[63 - 8 * j -: 8] = d[i + j];
      w.bcnt = 8 * k - 1;
      w.cnt  = k;
      w.last = (i + k == n);
      r.push_back(w);
      i += k;
    end
    return r;
  endfunction

  static function bitq_t bits_from_words(beatq_t w);
    bitq_t r;
    foreach (w[i])
      for (int j = 0; j <= int'(w[i].bcnt); j++) r.push_back(w[i].data[63 - j]);
    return r;
  endfunction

  static function byteq_t bytes_from_words(beatq_t w);
    byteq_t r;
    foreach (w[i])
      for (int j = 0; j < (int'(w[i].bcnt) + 1) / 8; j++) r.push_back(w[i].data[63 - 8 * j -: 8]);
    return r;
  endfunction
endclass
