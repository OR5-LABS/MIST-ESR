#!/usr/bin/env python3
"""List every register bit of the three TMR cores and the repair controller for the upset test.

gen_targets.py <Verilator directory> <RTL files...>: names assigned with `<=` in the RTL are
looked up in the public Verilator model; writes targets.h into the Verilator directory."""
import re, sys
import glob, os
d, files = sys.argv[1], sys.argv[2:]
root = os.path.basename(glob.glob(d + '/V*___024root.h')[0])[1:-len('___024root.h')]
regs = set()
for f in files:
    t = re.sub(r'//.*', '', open(f).read())
    regs |= set(re.findall(r'(?:^|[;:)]|\bbegin\b|\belse\b)\s*([A-Za-z_]\w*)\s*(?:\[[^;=<]*?\]\s*)*<=(?!=)', t, re.M))
hdr = open(d + f'/V{root}___024root.h').read()
out, seen = [], set()
W = {'CData': 8, 'SData': 16, 'IData': 32, 'QData': 64}
for m in re.finditer(r'(?:VlUnpacked<(\w+)/\*(\d+):0\*/, (\d+)>|(CData|SData|IData|QData)/\*(\d+):0\*/|VlWide<(\d+)>/\*(\d+):0\*/)\s+(%s__DOT__(\w+?))\s*;' % root, hdr):
    inst = re.search(r'(?:^|__DOT__)u_(core[012]|repair)__DOT__', m[9])
    if not inst: continue
    path = m[9][inst.start():].removeprefix('__DOT__')
    leaf = path.split('__DOT__')[-1]
    if leaf in ('pmpcfg_r', 'pmpaddr_r', 'mseccfg', 'priv'): continue   # constant 0 with SECURE=0
    if leaf not in regs or leaf.startswith('__V'): continue
    if leaf == 'scrub_due' and 'g_scrub__DOT__left' not in hdr: continue   # SCRUB=0: a constant, no register
    if m[1]: n, bits, wide = int(m[3]), int(m[2]) + 1, m[1] == 'VlWide'
    elif m[4]: n, bits, wide = 0, int(m[5]) + 1, False
    else: n, bits, wide = 0, int(m[7]) + 1, True
    who = {'core0': 0, 'core1': 1, 'core2': 2, 'repair': 3}[inst[1]]
    if wide and not n: out.append(f'  {{{who}, "{path}", {bits}, [](R&r,int b){{ r.{m[8]}[b/32] ^= 1u<<(b%32); }}, [](R&r,int b)->int{{ return r.{m[8]}[b/32]>>(b%32)&1; }}}},')
    elif n: out.append(f'  {{{who}, "{path}", {bits*n}, [](R&r,int b){{ r.{m[8]}[b/{bits}] ^= 1ull<<(b%{bits}); }}, [](R&r,int b)->int{{ return r.{m[8]}[b/{bits}]>>(b%{bits})&1; }}}},')
    else: out.append(f'  {{{who}, "{path}", {bits}, [](R&r,int b){{ r.{m[8]} ^= 1ull<<b; }}, [](R&r,int b)->int{{ return r.{m[8]}>>b&1; }}}},')
    seen.add(leaf)
open(d + '/targets.h', 'w').write(f'typedef V{root}___024root R;\nstruct Target {{ int who; const char *name; int bits; void (*flip)(R&,int); int (*get)(R&,int); }};\nstatic const Target targets[] = {{\n' + '\n'.join(out) + '\n};\n')
print(len(out), 'registers; names not found in the model:', ' '.join(sorted(regs - seen)))
