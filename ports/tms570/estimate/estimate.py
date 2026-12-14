#!/usr/bin/env python3
"""The time of an on-board cycle on the TMS570LC4357 estimated from the
instructions it executes (a stream written by cycle_trace.c under QEMU)
and the cycle tables of ARM DDI 0460D (Cortex-R5 TRM r1p2) Appendix B,
with the memory system from the chip's data sheet (TI SPNS195C).

  estimate.py marks <disassembly>
      the plugin's mark arguments for the replay's main
  estimate.py cycle --dis D --sections S --trace T [--warm T0] [--label L]
      the estimate of one traced call (T), the cache warmed by an earlier
      one (T0)
  estimate.py objects --sections S --syms N --trace T [--warm T0]
                      [--group NAME=REGEX ...] [--shrink REGEX:FACTOR]
      the data of one traced call per object of the image (N: the
      output of nm -S -n): lines touched, accesses, misses; a group's
      sums; the caches' cycles with the objects of REGEX scaled by FACTOR
  estimate.py counts <file.counts> ...
      per sequence: the calls of Tick, the median, the histogram, and the
      inputs, outputs and kept image around each cycle
  estimate.py selftest --dis D --sections S --trace T --iterations N
      the known loop of known_loop.S against the tables by hand

Every number taken from a document is a constant below with its table;
every number of ours is named ASSUMED. Python's standard library only.
"""
import argparse
import bisect
import collections
import random
import re
import struct
import sys

# ---------------------------------------------------------------- documents
# SPNS195C Table 5-2: fGCLK (the R5F's clock) at most 300 MHz, fHCLK 150 MHz
CPU_HZ = 300_000_000
HCLK_RATIO = 2
# SPNS195C Figure 5-1: the flash's RWAIT 3 for HCLK 135..150 MHz; the
# RAM's data wait states 0
FLASH_RWAIT = 3
RAM_WAIT = 0
# DDI 0460D 2.x "8-word cache line length"; SPNS195C 6.x 32KB I and D
# caches; DDI 0460D Table 1-x 32KB = 4 x 8KB ways; pseudo-random
# replacement
LINE = 32
WAYS = 4
SETS = 32 * 1024 // LINE // WAYS
# ASSUMED: a line fill moves 4 beats of 64 bits (the R5's AXI master is
# 64-bit wide: SPNS195C 6.x), each beat one access of (wait states + 1)
# HCLK; the interconnect's and the wrapper's own latency, which SPNS195C
# 5.6 names without a number, is 0 here (MISSING: added per miss as a
# sensitivity)
BEATS = 4
FLASH_LINE = BEATS * (FLASH_RWAIT + 1) * HCLK_RATIO
RAM_LINE = BEATS * (RAM_WAIT + 1) * HCLK_RATIO
FLASH_BEAT = (FLASH_RWAIT + 1) * HCLK_RATIO
RAM_BEAT = (RAM_WAIT + 1) * HCLK_RATIO

REGS = {f'r{i}': f'r{i}' for i in range(16)}
REGS.update({'sb': 'r9', 'sl': 'r10', 'fp': 'r11', 'ip': 'r12', 'sp': 'r13',
             'lr': 'r14', 'pc': 'r15'})
CONDS = ('eq', 'ne', 'cs', 'hs', 'cc', 'lo', 'mi', 'pl', 'vs', 'vc', 'hi',
         'ls', 'ge', 'lt', 'gt', 'le')

# Table B-3 / B-4: data processing
DP = {'adc', 'add', 'addw', 'and', 'asr', 'bic', 'clz', 'cmn', 'cmp', 'eor',
      'lsl', 'lsr', 'mov', 'movt', 'movw', 'mvn', 'orn', 'orr', 'ror', 'rrx',
      'rsb', 'rsc', 'sbc', 'sub', 'subw', 'teq', 'tst', 'adr', 'neg'}
NO_DEST = {'cmn', 'cmp', 'teq', 'tst'}
SHIFTS = {'asr', 'lsl', 'lsr', 'ror', 'rrx'}
# Table B-6: media (Early operands by position: 'm' the last register,
# 'n' the first source, 'd' the destination as a source)
MEDIA = {'rev': 'm', 'rev16': 'm', 'revsh': 'm', 'rbit': 'm',
         'uxtb': 'm?', 'uxth': 'm?', 'sxtb': 'm?', 'sxth': 'm?',
         'uxtab': 'm', 'uxtah': 'm', 'sxtab': 'm', 'sxtah': 'm',
         'ubfx': 'n', 'sbfx': 'n', 'bfi': 'dn', 'bfc': 'd', 'ssat': 'm',
         'usat': 'm', 'pkhbt': 'm', 'pkhtb': 'm', 'sel': ''}
# Table B-9: multiplies: cycles, result latency, accumulate kind
MULS = {'mul': (2, 3, ''), 'mla': (2, 3, 'a'), 'mls': (2, 3, 'a'),
        'umull': (2, 3, ''), 'smull': (2, 3, ''), 'umlal': (2, 3, 'hl'),
        'smlal': (2, 3, 'hl'), 'umaal': (2, 3, 'hl'), 'smmul': (2, 3, ''),
        'smmla': (2, 3, 'a'), 'smmls': (2, 3, 'a')}
SINGLE_LD = {'ldr', 'ldrb', 'ldrh', 'ldrsb', 'ldrsh', 'ldrt', 'ldrbt',
             'ldrht', 'ldrsbt', 'ldrsht', 'ldrex', 'ldrexb', 'ldrexh'}
SINGLE_ST = {'str', 'strb', 'strh', 'strt', 'strbt', 'strht'}
SIZES = {'ldr': 4, 'ldrt': 4, 'ldrex': 4, 'str': 4, 'strt': 4, 'ldrb': 1,
         'ldrbt': 1, 'ldrsb': 1, 'ldrsbt': 1, 'strb': 1, 'strbt': 1,
         'ldrexb': 1, 'ldrh': 2, 'ldrsh': 2, 'ldrht': 2, 'ldrsht': 2,
         'strh': 2, 'strht': 2, 'ldrexh': 2}
LDM = {'ldm', 'ldmia', 'ldmib', 'ldmda', 'ldmdb', 'ldmfd', 'pop'}
STM = {'stm', 'stmia', 'stmib', 'stmda', 'stmdb', 'stmfd', 'push'}
BASES = sorted(DP | set(MEDIA) | set(MULS) | SINGLE_LD | SINGLE_ST | LDM |
               STM | {'ldrd', 'strd', 'b', 'bl', 'bx', 'blx', 'udiv', 'sdiv',
                      'mrc', 'mcr', 'mrs', 'msr', 'cps', 'nop', 'dmb', 'dsb',
                      'isb', 'svc', 'clrex', 'strex', 'wfi', 'vldr', 'vstr',
                      'vpush', 'vpop', 'vldm', 'vstm', 'vldmia', 'vstmia',
                      'vstmdb', 'vmov', 'vmrs', 'vmsr'},
               key=len, reverse=True)
FLAG_OK = DP | set(MULS) | {'vmov'}


def split_mnemonic(m):
    """(base, conditional, flag-setting) of an objdump mnemonic"""
    m = m.split('.')[0]
    for b in BASES:
        if not m.startswith(b):
            continue
        rest = m[len(b):]
        s = False
        if rest.startswith('s') and b in FLAG_OK and rest[1:] in CONDS + ('',):
            s, rest = True, rest[1:]
        if rest == '' or rest in CONDS:
            if b in NO_DEST:
                s = True
            return b, rest != '', s
    return None, False, False


def split_ops(text):
    out, depth, cur = [], 0, ''
    for ch in text:
        if ch in '[{':
            depth += 1
        elif ch in ']}':
            depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur.strip())
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def reg(tok):
    tok = tok.strip().rstrip('!')
    if tok in REGS:
        return REGS[tok]
    if re.fullmatch(r'[sd]\d+', tok):
        return tok
    return None


def reglist(tok):
    regs = []
    for part in tok.strip('{}^ ').split(','):
        part = part.strip()
        if '-' in part:
            a, b = part.split('-')
            p, lo, hi = a[0], int(a[1:]), int(b[1:])
            regs += [f'{p}{i}' if p in 'sd' else f'r{i}' for i in range(lo, hi + 1)]
        elif part:
            regs.append(reg(part) or part)
    return regs


class Insn:
    """One instruction of the disassembly, classified by Appendix B"""
    __slots__ = ('addr', 'text', 'base', 'cond', 'flags', 'kind', 'cycles',
                 'dests', 'srcs', 'mem', 'wb', 'nregs', 'mode3', 'ret',
                 'call', 'size', 'early_base', 'wordload', 'fn', 'imm',
                 'acc', 'table', 'post')

    def __init__(self, addr, mnem, ops, comment):
        self.addr, self.text = addr, f'{mnem} {ops}'.strip()
        self.base, self.cond, self.flags = split_mnemonic(mnem)
        self.kind = None
        self.cycles = 1
        self.dests = []          # (register, result latency)
        self.srcs = []           # (register, 'N' | 'E' | 'L' | 'V')
        self.mem = self.wb = self.mode3 = self.ret = self.call = False
        self.nregs = self.size = 0
        self.early_base = None
        self.wordload = False
        self.imm = None
        self.acc = ''
        self.table = ''
        self.fn = ''
        self.post = False
        if self.base is not None:
            self.classify(split_ops(ops), comment)

    # the operand 2 of a data processing instruction: its registers
    def op2(self, toks):
        if not toks:
            return
        r = reg(toks[0])
        if r is None:
            if toks[0].startswith('#'):
                try:
                    self.imm = int(toks[0][1:], 0)
                except ValueError:
                    self.imm = None
            return
        if len(toks) == 1:
            self.srcs.append((r, 'N'))
            return
        sh = toks[1].split()
        self.srcs.append((r, 'E'))
        if len(sh) > 1 and reg(sh[1]):
            self.srcs.append((reg(sh[1]), 'E'))

    def classify(self, ops, comment):
        b = self.base
        if b in DP:
            self.kind, self.table = 'dp', 'B-3'
            if b in SHIFTS:
                d, rest = ops[0], ops[1:]
                self.srcs.append((reg(rest[0]), 'E'))
                if len(rest) > 1 and reg(rest[1]):
                    self.srcs.append((reg(rest[1]), 'E'))
            elif b in NO_DEST:
                d = None
                self.srcs.append((reg(ops[0]), 'N'))
                self.op2(ops[1:])
            elif b in ('mov', 'mvn', 'movw', 'clz', 'neg'):
                d = ops[0]
                if b == 'mov' and not self.flags and len(ops) == 2 and reg(ops[1]):
                    self.srcs.append((reg(ops[1]), 'L'))
                else:
                    self.op2(ops[1:])
            elif b == 'movt':
                d = ops[0]
                self.srcs.append((reg(d), 'N'))
            elif b == 'adr':
                d = ops[0]
            else:
                d = ops[0]
                if len(ops) >= 3:
                    self.srcs.append((reg(ops[1]), 'N'))
                    self.op2(ops[2:])
                else:
                    self.srcs.append((reg(ops[0]), 'N'))
                    self.op2(ops[1:])
            if d is not None:
                if reg(d) == 'r15':
                    self.kind, self.cycles, self.table = 'dp_pc', 9, 'B-4'
                else:
                    self.dests.append((reg(d), 1))
        elif b in MEDIA:
            self.kind, self.table = 'media', 'B-6'
            early = MEDIA[b]
            rs = [reg(o) for o in ops if reg(o)]
            self.dests.append((rs[0], 1))
            srcs = rs[1:]
            rot = any('ror' in o for o in ops)
            for i, r in enumerate(srcs):
                last = i == len(srcs) - 1
                cls = 'N'
                if ('m' in early and last and (early != 'm?' or rot)) or \
                   ('n' in early and i == 0):
                    cls = 'E'
                self.srcs.append((r, cls))
            if 'd' in early:
                self.srcs.append((rs[0], 'E'))
        elif b in MULS:
            cyc, lat, acc = MULS[b]
            self.kind, self.cycles, self.table = 'mul', cyc, 'B-9'
            self.acc = acc
            rs = [reg(o) for o in ops]
            if b in ('umull', 'smull', 'umlal', 'smlal', 'umaal'):
                self.dests += [(rs[0], lat), (rs[1], lat)]
                self.srcs += [(rs[2], 'E'), (rs[3], 'E')]
                if acc:
                    self.srcs += [(rs[0], 'L'), (rs[1], 'L')]
            else:
                self.dests.append((rs[0], lat))
                self.srcs += [(rs[1], 'E'), (rs[2], 'E')]
                if acc:
                    self.srcs.append((rs[3], 'L'))
        elif b in ('udiv', 'sdiv'):
            # B.8: one issue cycle and one more to write the result
            self.kind, self.cycles, self.table = 'div', 2, 'B.8'
            rs = [reg(o) for o in ops]
            self.dests.append((rs[0], 3 if b == 'udiv' else 4))
            self.srcs += [(rs[1], 'N'), (rs[2], 'N')]
        elif b in SINGLE_LD or b in SINGLE_ST or b in ('ldrd', 'strd'):
            self.single(b, ops)
        elif b in LDM or b in STM:
            single = re.search(r'\((ldr|str)\s', comment or '')
            if single:
                # push {r} / pop {r}: one register, STR/LDR with writeback
                self.single('ldr' if b in LDM else 'str',
                            [ops[0].strip('{}'), '[sp, #-4]!' if b in STM else '[sp]', '#4'])
                if b in LDM and reg(ops[0].strip('{}')) == 'r15':
                    self.kind, self.ret = 'ldr_pc', True
                return
            self.kind, self.table = ('ldm' if b in LDM else 'stm'), 'B-17'
            self.mem = True
            if b in ('push', 'pop'):
                base, regs, self.wb = 'r13', reglist(ops[0]), True
            else:
                base, regs = reg(ops[0]), reglist(ops[1])
                self.wb = ops[0].endswith('!')
            self.nregs = len(regs)
            self.srcs.append((base, 'V'))
            if b in LDM:
                if 'r15' in regs:
                    self.kind, self.ret, self.table = 'ldm_pc', True, 'B-18'
                self.dests += [(r, 2 + k // 2) for k, r in enumerate(regs) if r != 'r15']
            else:
                # ASSUMED: a store multiple's registers Normal (B.13 names
                # no Late register for STM)
                self.srcs += [(r, 'N') for r in regs]
            if self.wb:
                self.dests.append((base, None))
        elif b in ('b', 'bl', 'blx', 'bx'):
            self.table = 'B-10'
            if b == 'bx':
                self.kind, self.ret = 'bx', True
                self.srcs.append((reg(ops[0]), 'N'))
            elif b == 'blx' and reg(ops[0]):
                self.kind, self.cycles, self.call = 'blx_reg', 9, True
                self.srcs.append((reg(ops[0]), 'N'))
                self.dests.append(('r14', 1))
            elif b in ('bl', 'blx'):
                self.kind, self.call = 'bl', True
                self.dests.append(('r14', 1))
            else:
                self.kind = 'b'
        elif b in ('mrc', 'mcr'):
            self.kind, self.cycles, self.table = b, 6, 'B-21'
            r = reg(ops[2])
            if b == 'mrc':
                self.dests.append((r, 6))
            else:
                self.srcs.append((r, 'N'))
        elif b in ('mrs', 'cps', 'nop', 'clrex'):
            self.kind, self.table = 'misc', 'B-11'
            if b == 'mrs':
                self.dests.append((reg(ops[0]), 1))
        elif b == 'msr':
            self.kind, self.table = 'misc', 'B-11'
            self.cycles = 1 if 'spsr' in ops[0].lower() else 5
            self.srcs.append((reg(ops[1]), 'N'))
        elif b in ('vldr', 'vstr', 'vpush', 'vpop', 'vldm', 'vstm', 'vldmia',
                   'vstmia', 'vstmdb'):
            self.kind, self.table, self.mem = 'vls', 'B-25', True
            if b in ('vldr', 'vstr'):
                r = reg(ops[0])
                self.size = 8 if r.startswith('d') else 4
                m = re.match(r'\[(\w+)', ops[1])
                self.srcs.append((reg(m.group(1)), 'V'))
                if b == 'vldr':
                    self.dests.append((r, 1))
                else:
                    self.srcs.append((r, 'L'))
                self.nregs = 1
            else:
                if b in ('vpush', 'vpop'):
                    base, regs, self.wb = 'r13', reglist(ops[0]), True
                else:
                    base, regs = reg(ops[0]), reglist(ops[1])
                    self.wb = ops[0].endswith('!')
                self.nregs = len(regs)
                self.size = 8 if regs and regs[0].startswith('d') else 4
                self.srcs.append((base, 'V'))
                if b in ('vpop', 'vldm', 'vldmia'):
                    self.dests += [(r, 1 + k) for k, r in enumerate(regs)]
                else:
                    self.srcs += [(r, 'L') for r in regs]
                if self.wb:
                    self.dests.append((base, None))
        elif b == 'vmov':
            # B-24: a transfer, 1 cycle; to a core register latency 2
            self.kind, self.table = 'vmov', 'B-24'
            rs = [reg(o) for o in ops if reg(o)]
            to_core = rs and rs[0].startswith('r')
            n_dest = 2 if len(rs) >= 3 and rs[1].startswith('r') == rs[0].startswith('r') else 1
            for r in rs[:n_dest]:
                self.dests.append((r, 2 if to_core else 1))
            for r in rs[n_dest:]:
                self.srcs.append((r, 'N'))
        else:
            self.kind = 'unmodelled'

    def single(self, b, ops):
        """Tables B-12 to B-16: a single or double load or store"""
        self.mem = True
        load = b in SINGLE_LD or b == 'ldrd'
        double = b in ('ldrd', 'strd')
        self.kind = ('ldrd' if load else 'strd') if double else ('ld' if load else 'st')
        self.table = 'B-15' if double else 'B-12'
        self.size = 8 if double else SIZES.get(b, 4)
        rt = reg(ops[0])
        if double and len(ops) > 1 and reg(ops[1]):
            rt2, ops = reg(ops[1]), [ops[0]] + ops[2:]
        else:
            rt2 = 'r%d' % (int(rt[1:]) + 1) if double else None
        addr = ops[1]
        post = ops[2:] if len(ops) > 2 else []
        m = re.match(r'\[([^\]]*)\](!?)', addr)
        inner = [x.strip() for x in m.group(1).split(',')]
        base = reg(inner[0])
        self.wb = m.group(2) == '!' or bool(post)
        self.post = bool(post)
        offset = inner[1:] if not post else post
        off_reg = None
        neg = False
        shift = None
        if offset and not offset[0].startswith('#'):
            neg = offset[0].startswith('-')
            off_reg = reg(offset[0].lstrip('+-'))
            if len(offset) > 1:
                shift = offset[1]
        if not post and off_reg and (neg or (shift and not re.fullmatch(r'lsl #[123]', shift))):
            self.mode3 = True
        if double and not post and off_reg and neg:
            self.mode3 = True
        if double:
            self.mode3 = bool(not post and off_reg and neg)
        if base != 'r15':
            self.srcs.append((base, 'V'))
        if off_reg:
            self.srcs.append((off_reg, 'V'))
        self.early_base = base
        if load:
            lat = 4 if self.mode3 else 2
            if rt == 'r15':
                self.kind, self.table = 'ldr_pc', 'B-13'
                self.ret = base == 'r13' and bool(post)
                self.cycles = 1 if self.ret else (11 if self.mode3 else 9)
            else:
                self.dests.append((rt, lat))
                if rt2:
                    self.dests.append((rt2, lat))
                self.wordload = b in ('ldr', 'ldrt', 'ldrex', 'ldrd')
            if self.kind != 'ldr_pc':
                self.cycles = 3 if self.mode3 else 1
        else:
            self.srcs.append((rt, 'L'))
            if rt2:
                self.srcs.append((rt2, 'L'))
            self.cycles = 3 if self.mode3 else 1
        if self.wb:
            self.dests.append((base, None))


def load_disassembly(path):
    insns, fns = {}, []
    line_re = re.compile(r'^\s*([0-9a-f]+):\t([0-9a-f]{8}) \t(\S+)(?:\t([^@]*))?(?:@(.*))?$')
    sym_re = re.compile(r'^([0-9a-f]{8}) <(.+)>:$')
    fn = ''
    with open(path) as f:
        for line in f:
            line = line.rstrip('\n')
            s = sym_re.match(line)
            if s:
                fn = s.group(2)
                fns.append((int(s.group(1), 16), fn))
                continue
            m = line_re.match(line)
            if not m or m.group(3).startswith('.'):
                continue
            i = Insn(int(m.group(1), 16), m.group(3), (m.group(4) or '').strip(),
                     m.group(5))
            i.fn = fn
            insns[i.addr] = i
    return insns


def load_sections(path):
    """the ELF's sections that are in flash on the board (code, constants)"""
    flash = []
    with open(path) as f:
        for line in f:
            p = line.split()
            if len(p) >= 6 and re.fullmatch(r'\d+', p[0]):
                name, size, vma = p[1], int(p[2], 16), int(p[3], 16)
                if name.startswith(('.text', '.rodata', '.ARM')) and size:
                    flash.append((vma, vma + size))
    return flash


def read_trace(path):
    """[(pc, [(store, size, address)...])...]"""
    data = open(path, 'rb').read()
    out = []
    for k, a in struct.iter_unpack('<II', data):
        if k == 0:
            out.append((a, []))
        else:
            out[-1][1].append(((k & 0xff) == 2, k >> 8, a))
    return out


# ---------------------------------------------------------------- the pipeline
class Pipeline:
    """Issue in order with the scoreboard of Table B-1: a register is
    ready for a Normal reader at the producer's first cycle plus its result
    latency; Late -1, Early +1, Very Early +2 (+1 after a word load that is
    not its base register)."""

    def __init__(self, div_extra):
        self.t = 0
        self.ready = {}
        self.div_extra = div_extra
        self.flagmul = None

    def issue(self, ins, cycles, mem_first, lat_extra):
        start = self.t
        need = start
        for r, cls in ins.srcs:
            if r is None or r == 'r15' or r not in self.ready:
                continue
            ready, wordload, agu = self.ready[r]
            adj = {'N': 0, 'L': -1, 'E': 1, 'V': 2}[cls]
            if cls == 'V':
                if agu and ins.kind in ('ld', 'st'):
                    adj = 0
                elif wordload:
                    adj = 1
            need = max(need, ready + adj)
        # B.7: a flag-setting multiply before a conditional or a
        # flag-setting instruction
        if self.flagmul is not None and self.flagmul == start:
            if ins.cond:
                need = max(need, start + (2 if ins.kind == 'mul' else 1))
            elif ins.flags and not (ins.kind == 'mul' and ins.flags):
                need = max(need, start + 1)
        stall = need - start
        t0 = need
        for r, lat in ins.dests:
            if r is None:
                continue
            agu = False
            if lat is None:
                # base writeback: the tables' base register latency
                lat = cycles if ins.kind in ('ldm', 'stm', 'ldm_pc', 'vls') else \
                    (cycles if ins.kind in ('ldrd', 'strd') else (3 if ins.mode3 else 1))
                # B.11.1: the forwarding path of a pre-indexed writeback
                agu = ins.kind in ('ld', 'st') and not ins.post
            elif ins.kind == 'div':
                lat += self.div_extra
            else:
                lat += lat_extra
            self.ready[r] = (t0 + lat, ins.wordload and r != ins.early_base, agu)
        self.t = t0 + cycles
        self.flagmul = self.t if ins.kind == 'mul' and ins.flags else None
        return stall


def ldm_cycles(n, aligned, wb):
    """Table B-17 (and B-25 for the VFP's 64-bit lists, B-18 with the pc)"""
    if aligned:
        return n // 2 + 1 if wb else (n + 1) // 2
    return (n + 1) // 2 + 1 if wb else n // 2 + 1


class ReturnStack:
    """DDI 0460D 5.3: 4 entries, circular; pushed by a taken BL, BLX;
    popped by a taken return"""

    def __init__(self):
        self.e = [None] * 4
        self.top = 0

    def push(self, a):
        self.top = (self.top + 1) % 4
        self.e[self.top] = a

    def pop(self):
        a = self.e[self.top]
        self.top = (self.top - 1) % 4
        return a


class Predictor:
    """The conditional branches' direction: 'last' (the previous outcome
    of the same branch), '2bit' (a 2-bit counter per branch, the hint of
    5.2.1 without its global history, whose length and index the manual
    does not give), 'all' (every one mispredicted)"""

    def __init__(self, model):
        self.model = model
        self.state = {}

    def miss(self, addr, taken):
        if self.model in ('all', 'none'):
            return self.model == 'all'
        if self.model == 'last':
            prev = self.state.get(addr, False)
            self.state[addr] = taken
            return prev != taken
        c = self.state.get(addr, 1)
        pred = c >= 2
        self.state[addr] = min(3, c + 1) if taken else max(0, c - 1)
        return pred != taken


class Cache:
    def __init__(self, seed):
        self.sets = [[] for _ in range(SETS)]
        self.rand = random.Random(seed)
        self.misses = self.dirty_evictions = 0

    def access(self, addr, write):
        line = addr // LINE
        s = self.sets[line % SETS]
        for e in s:
            if e[0] == line:
                e[1] = e[1] or write
                return True
        self.misses += 1
        if len(s) == WAYS:
            v = s.pop(self.rand.randrange(WAYS))
            if v[1]:
                self.dirty_evictions += 1
        s.append([line, write])
        return False


def simulate(insns, trace, model, div_extra, lat_extra=0):
    """the cycles of the trace: (total, parts, per function, unclassified)"""
    pipe = Pipeline(div_extra)
    pred = Predictor(model)
    rs = ReturnStack()
    parts = collections.Counter()
    per_fn = collections.Counter()
    unknown = collections.Counter()
    n = len(trace)
    for idx, (pc, mem) in enumerate(trace):
        ins = insns.get(pc)
        if ins is None or ins.kind in (None, 'unmodelled'):
            unknown[ins.text if ins else hex(pc)] += 1
            pipe.t += 1
            parts['base'] += 1
            continue
        nxt = trace[idx + 1][0] if idx + 1 < n else None
        taken = nxt is not None and nxt != pc + 4
        cyc = ins.cycles
        lat_x = lat_extra
        k = ins.kind
        lo = min((a for _, _, a in mem), default=0)
        if k in ('ld', 'st'):
            # B.11: an access not aligned to its size that crosses a
            # 64-bit boundary: one cycle more and a result one later
            if mem and any(a % sz and (a % 8) + sz > 8 for _, sz, a in mem):
                cyc += 1
                lat_x += 1
        elif k in ('ldrd', 'strd'):
            aligned = lo % 8 == 0
            if not aligned:
                cyc = 4 if ins.mode3 else 2
                lat_x += 0
            elif ins.wb:
                cyc = 4 if ins.mode3 else 2
        elif k in ('ldm', 'stm', 'ldm_pc'):
            cyc = ldm_cycles(ins.nregs, lo % 8 == 0, ins.wb)
        elif k == 'vls':
            if ins.nregs == 1 and not ins.wb:
                cyc = 1 if (ins.size == 4 or lo % 8 == 0) else 2
            elif ins.size == 8:
                cyc = ins.nregs + 1 if (ins.wb or lo % 8) else ins.nregs
            else:
                cyc = ldm_cycles(ins.nregs, lo % 8 == 0, ins.wb)
        floor_cyc = cyc
        extra = 0
        # the program flow (B-10, B-13, B-18, B-4)
        if k in ('b', 'bl'):
            # Table B-10: B <label> and BL <label> incorrectly predicted
            # take 8 cycles with a condition or without; the pessimistic
            # model ('all') counts the unconditional ones too
            if ins.cond and pred.miss(pc, taken):
                extra = 7
            elif not ins.cond and model == 'all':
                extra = 7
            if k == 'bl' and (taken or not ins.cond):
                rs.push(pc + 4)
        elif k == 'blx_reg':
            rs.push(pc + 4)
        elif k in ('bx', 'ldm_pc', 'ldr_pc'):
            passed = taken or not ins.cond
            cond_miss = ins.cond and pred.miss(pc, passed)
            if k == 'ldr_pc' and not ins.ret:
                cyc = floor_cyc = ins.cycles if passed else 1
            elif passed:
                target = rs.pop()
                rs_miss = model == 'all' or (model != 'none' and target != nxt)
                if cond_miss:
                    extra = 7
                elif rs_miss:
                    extra = 8
            elif cond_miss:
                extra = 7
        elif k == 'dp_pc' and not taken and ins.cond:
            cyc = floor_cyc = 1
        stall = pipe.issue(ins, cyc, lo, lat_x)
        pipe.t += extra
        parts['base'] += floor_cyc
        parts['interlock'] += stall
        parts['branch'] += extra
        per_fn[ins.fn] += floor_cyc + stall + extra
    return pipe.t, parts, per_fn, unknown


def dual_issue_credit(insns, trace):
    """B.23: the pairs that may issue together, taken greedily in order;
    each saves the smaller one's cycle"""
    def first_case(i):
        if i.kind in ('ldm', 'stm', 'ldm_pc', 'ldrd', 'strd', 'mrc', 'mcr',
                      'misc', 'vls', 'vmov', 'dp_pc', 'ldr_pc'):
            return None
        if i.kind == 'mul' and i.flags:
            return None
        cases = {'A'}
        if i.kind == 'ld' and not i.wb and not i.mode3 and i.base in (
                'ldr', 'ldrb', 'ldrh', 'ldrsb', 'ldrsh'):
            cases.add('B')
        if i.kind == 'st' and not i.wb and i.base in ('str', 'strb', 'strh') \
                and not any(c == 'V' for r, c in i.srcs[1:]):
            cases.add('B')
        if i.base in ('mov', 'movw') and not i.flags and not i.cond and (
                i.base == 'movw' or (i.imm is not None and 0 <= i.imm <= 255)
                or (len(i.srcs) == 1 and i.srcs[0][1] == 'L')):
            cases.add('C')
        return cases

    def second_ok(cases, j):
        # case A: B #immed (any condition) or NOP after any first
        if (j.kind == 'b' and j.base == 'b') or j.base == 'nop':
            return True
        if j.kind not in ('dp', 'media'):
            return False
        if 'C' in cases:
            return True
        # case B1, B2: no shift by a register (two Early registers)
        shifted_by_reg = j.kind == 'dp' and sum(1 for _, c in j.srcs if c == 'E') >= 2
        return 'B' in cases and not shifted_by_reg

    credit = 0
    k = 0
    n = len(trace)
    while k + 1 < n:
        a, b = insns.get(trace[k][0]), insns.get(trace[k + 1][0])
        if a is None or b is None or trace[k + 1][0] != trace[k][0] + 4:
            k += 1
            continue
        cases = first_case(a)
        if cases and second_ok(cases, b):
            dests = {r for r, _ in a.dests}
            srcs = {r for r, _ in b.srcs}
            uses_pc = 'r15' in srcs and b.kind != 'b'
            if not dests & srcs and not uses_pc and 'r15' not in dests:
                credit += 1
                k += 2
                continue
        k += 1
    return credit


def memory(insns, trace, flash, warm, seeds=3):
    """the caches: misses per kind, cold (empty at the cycle's start) and
    warm (after the earlier traced call), the worst of a few random seeds;
    and the footprint"""
    def in_flash(a):
        return any(lo <= a < hi for lo, hi in flash)

    code_lines = {pc // LINE for pc, _ in trace}
    data_flash, data_ram = set(), set()
    for _, mem in trace:
        for _, _, a in mem:
            (data_flash if in_flash(a) else data_ram).add(a // LINE)
    result = {'code_lines': len(code_lines), 'data_flash_lines': len(data_flash),
              'data_ram_lines': len(data_ram)}
    for name, pre in (('cold', None), ('warm', warm)):
        worst = None
        for seed in range(seeds):
            ic, dc = Cache(seed), Cache(seed + 100)
            counts = None
            for phase in ((pre, trace) if pre else (trace,)):
                ic.misses = dc.misses = dc.dirty_evictions = 0
                fl = 0
                last_line = None
                for pc, mem in phase:
                    line = pc // LINE
                    if line != last_line:
                        ic.access(pc, False)
                        last_line = line
                    for st, _, a in mem:
                        before = dc.misses
                        dc.access(a, st)
                        if dc.misses != before and in_flash(a):
                            fl += 1
                counts = (ic.misses, dc.misses - fl, fl, dc.dirty_evictions)
            cost = counts[0] * FLASH_LINE + counts[1] * RAM_LINE + \
                counts[2] * FLASH_LINE + counts[3] * RAM_LINE
            if worst is None or cost > worst[0]:
                worst = (cost, counts)
        result[name] = worst
    # no cache: every 64-bit fetch (two ARM instructions, DDI 0460D 5.1)
    # from the flash, every data access one beat
    fetches = 0
    last = None
    data_cost = 0
    for pc, mem in trace:
        if pc // 8 != last:
            fetches += 1
            last = pc // 8
        for _, _, a in mem:
            data_cost += FLASH_BEAT if in_flash(a) else RAM_BEAT
    result['nocache'] = fetches * FLASH_BEAT + data_cost
    # the model's upper line: random replacement may evict any line
    # between two uses, so every change of the fetched line is a line
    # fill from the flash and every data access a line fill that evicts
    # a dirty line; (misses, cycles)
    fills = 0
    last_line = None
    upper = 0
    for pc, mem in trace:
        if pc // LINE != last_line:
            last_line = pc // LINE
            fills += 1
            upper += FLASH_LINE
        for _, _, a in mem:
            fills += 1
            upper += (FLASH_LINE if in_flash(a) else RAM_LINE) + RAM_LINE
    result['upper'] = (upper, fills)
    return result


def sp(c):
    return f'{c:,}'.replace(',', ' ')


def ms(c):
    return c / CPU_HZ * 1000


def cmd_cycle(a):
    insns = load_disassembly(a.dis)
    flash = load_sections(a.sections)
    trace = read_trace(a.trace)
    warm = read_trace(a.warm) if a.warm else None
    n = len(trace)
    t_floor, p_floor, _, unknown = simulate(insns, trace, 'none', 0)
    # the floor: the tables' cycles, every branch predicted, no
    # interlock: the base part of any run
    floor = p_floor['base']
    t_2bit, p_2bit, fn_2bit, _ = simulate(insns, trace, '2bit', 0)
    t_last, p_last, _, _ = simulate(insns, trace, 'last', 0)
    t_all, p_all, _, _ = simulate(insns, trace, 'all', 16)
    dual = dual_issue_credit(insns, trace)
    mem = memory(insns, trace, flash, warm)
    cold_cost, cold = mem['cold']
    warm_cost, warmc = mem['warm'] if warm else (None, None)
    label = a.label or a.trace
    print(f'## {label}: {n} instructions')
    if unknown:
        print('unclassified:', ', '.join(f'{k} x{v}' for k, v in unknown.most_common()))
    else:
        print('unclassified: none')
    classes = collections.Counter(insns[pc].table or insns[pc].kind for pc, _ in trace if pc in insns)
    print('by table:', ', '.join(f'{k} {v}' for k, v in classes.most_common()))
    print(f'| level | cycles | ms at {CPU_HZ // 1_000_000} MHz | cycles/instr. | source |')
    print('|---|---|---|---|---|')

    def row(name, c, src):
        print(f'| {name} | {sp(c)} | {ms(c):.2f} | {c / n:.2f} | {src} |')
    row('floor with dual issue (B.23, every pair the rules allow)', floor - dual, 'manual, optimistic')
    row('(a) floor: tables, every branch predicted, no interlock', floor, 'manual')
    row('(b) + interlocks (scoreboard of B-1)', t_floor, 'manual')
    row('(b) + return stack, branches by a 2-bit counter per branch', t_2bit, 'manual + model (ours)')
    row('(b) + return stack, branches by their last outcome', t_last, 'manual + model (ours)')
    row('(b) pessimistic estimate: every branch (conditional or not, B-10) and return mispredicted, '
        'divides longest; the tables best-case (B.1: no resource conflict, every access a hit)',
        t_all, 'manual')
    if warm:
        row('(c) (b) 2-bit + caches warm after the previous cycle', t_2bit + warm_cost, 'data sheet + assumed fill')
    row('(c) (b) 2-bit + caches cold at the cycle start', t_2bit + cold_cost, 'data sheet + assumed fill')
    misses = sum(cold[:3])
    row(f'(c) pessimistic estimate: (b) pessimistic + caches from empty, random replacement, '
        f'the worst of 3 seeds (not a worst case); interconnect latency 0 (MISSING: '
        f'+{sp(misses)} cycles, {ms(misses):.3f} ms, per cycle of latency)',
        t_all + cold_cost, 'data sheet + assumed fill')
    up_cost, up_fills = mem['upper']
    row(f'(c) upper line of the model: (b) pessimistic + every fetched line and data access '
        f'a miss evicting a dirty line; interconnect latency 0 (MISSING: '
        f'+{sp(up_fills)} cycles, {ms(up_fills):.3f} ms, per cycle of latency)',
        t_all + up_cost, 'data sheet + assumed fill')
    row('no cache at all: (b) pessimistic + every fetch and access to memory', t_all + mem['nocache'],
        'data sheet + assumed, for scale')
    print(f'parts of (b) 2-bit: tables {sp(p_2bit["base"])}, interlocks {sp(p_2bit["interlock"])}, '
          f'mispredictions {sp(p_2bit["branch"])}; last outcome: mispredictions {sp(p_last["branch"])}; '
          f'pessimistic: interlocks {sp(p_all["interlock"])}, mispredictions {sp(p_all["branch"])}; '
          f'dual issue pairs {sp(dual)}')
    print(f'footprint: code {mem["code_lines"]} lines ({mem["code_lines"] * LINE} B), data in flash '
          f'{mem["data_flash_lines"]} lines, data in RAM {mem["data_ram_lines"]} lines '
          f'({(mem["data_flash_lines"] + mem["data_ram_lines"]) * LINE} B); caches 32 KB each')
    print(f'misses cold: code {cold[0]}, data RAM {cold[1]}, data flash {cold[2]}, '
          f'dirty evictions {cold[3]}: {cold_cost} cycles')
    if warm:
        print(f'misses warm: code {warmc[0]}, data RAM {warmc[1]}, data flash {warmc[2]}, '
              f'dirty evictions {warmc[3]}: {warm_cost} cycles')
    print(f'sensitivity: each cycle of interconnect latency per miss (MISSING) adds '
          f'{misses} cycles cold ({ms(misses):.3f} ms)')
    tot = sum(fn_2bit.values())
    print('heaviest subprograms ((b) 2-bit cycles, own instructions only):')
    own = collections.Counter(insns[pc].fn for pc, _ in trace if pc in insns)
    for fn, c in fn_2bit.most_common(a.top):
        print(f'  {c:>9} {100 * c / tot:5.1f} %  {own[fn]:>8} instr.  {fn}')
    entries = collections.Counter()
    fn_start = {}
    for ad, i in insns.items():
        fn_start.setdefault(i.fn, ad)
        fn_start[i.fn] = min(fn_start[i.fn], ad)
    starts = {v: k for k, v in fn_start.items()}
    for pc, _ in trace:
        if pc in starts:
            entries[starts[pc]] += 1
    lib = {k: v for k, v in entries.items() if k.startswith(('__aeabi', '__udivmoddi4', '__divmoddi4',
                                                             'system__arith_64', 'memcpy', 'memset',
                                                             'memmove', 'memcmp'))}
    print('library routines entered:', ', '.join(f'{k} x{v}' for k, v in sorted(lib.items())) or 'none')
    divs = sum(1 for pc, _ in trace if pc in insns and insns[pc].kind == 'div')
    print(f'hardware divides (udiv, sdiv) executed: {divs}')
    inclusive(insns, trace, starts, a.top)


def inclusive(insns, trace, starts, top):
    """the instructions of each call made by the traced subprogram itself
    (the first one of the trace), whole; and the callers of memcpy and
    memset with the instructions those calls took"""
    root = insns[trace[0][0]].fn
    child = collections.Counter()
    lib = collections.Counter()
    resume = None
    cur = None
    lib_resume = None
    lib_key = None
    prev = None
    for pc, _ in trace:
        if resume is not None and pc == resume:
            resume = cur = None
        if lib_resume is not None and pc == lib_resume:
            lib_resume = lib_key = None
        ins = insns.get(pc)
        if resume is None and prev is not None and ins and prev.fn == root \
                and prev.call and pc != prev.addr + 4:
            cur, resume = ins.fn, prev.addr + 4
        if lib_resume is None and pc in starts and starts[pc] in ('memcpy', 'memset') \
                and prev is not None:
            lib_key, lib_resume = (starts[pc], prev.fn), prev.addr + 4
        child[cur or root + ' (own)'] += 1
        if lib_key:
            lib[lib_key] += 1
        prev = ins
    n = len(trace)
    print(f'the calls of {root}, whole (instructions):')
    for k, v in child.most_common(top):
        print(f'  {v:>9} {100 * v / n:5.1f} %  {k}')
    print('memcpy and memset by caller (instructions):')
    for (f, c), v in lib.most_common(top):
        print(f'  {v:>9} {100 * v / n:5.1f} %  {f} from {c}')


def cmd_counts(a):
    for path in a.files:
        ticks, cycles = [], []
        cur = None
        for line in open(path):
            name, call, count = line.split()
            count = int(count)
            if name == 'tick':
                if cur is None:
                    cur = collections.Counter()
                cur['tick'] = count
                ticks.append(count)
                cur['call'] = int(call)
                cycles.append(cur)
                cur = None
            else:
                if name == 'input':
                    if cur is None:
                        cur = collections.Counter()
                    cur['input'] += count
                    cur['inputs'] += 1
                elif cycles:
                    cycles[-1][name] += count
                    cycles[-1][name + 's'] += 1
        if not ticks:
            print(f'{path}: no Tick')
            continue
        srt = sorted(ticks)
        med = srt[len(srt) // 2]
        worst = max(ticks)
        wi = ticks.index(worst) + 1
        mi = min(range(len(ticks)), key=lambda k: abs(ticks[k] - med)) + 1
        mean = sum(ticks) / len(ticks)
        bins = [0, 250_000, 500_000, 1_000_000, 2_000_000]
        hist = collections.Counter()
        for t in ticks:
            for k in range(len(bins) - 1, -1, -1):
                if t >= bins[k]:
                    hist[k] += 1
                    break
        names = ['< 0.25 M', '0.25-0.5 M', '0.5-1 M', '1-2 M', '>= 2 M']
        h = ' / '.join(f'{names[k]} {100 * hist[k] / len(ticks):.2f} %' for k in range(len(names)))
        print(f'{path}: {len(ticks)} cycles; Tick worst {worst} at cycle {wi}, median {med} '
              f'(cycle {mi}), mean {mean:.0f}; {h}')
        for label, c in (('worst', cycles[wi - 1]), ('median', cycles[mi - 1])):
            print(f'  {label} cycle {c["call"]}: Tick {c["tick"]}, Handle_Input {c["input"]} '
                  f'({c["inputs"]} calls), Take_Outputs {c["outputs"]} ({c["outputss"]} calls), '
                  f'Take_Retained {c["retained"]}')
        for key in ('input', 'outputs', 'retained'):
            vals = [c[key] for c in cycles]
            print(f'  {key}: worst {max(vals)} at cycle {vals.index(max(vals)) + 1}, '
                  f'mean {sum(vals) / len(vals):.0f}')
        print(f'  WORST={wi} MEDIAN={mi}')


def cmd_marks(a):
    insns = load_disassembly(a.dis)
    main = [i for i in insns.values() if i.kind == 'bl' and
            i.fn.startswith(('_ada_qemu_replay', 'qemu_replay__'))]
    want = {'evc_core__tick': 'tick', 'evc_core__handle_input': 'input',
            'evc_core__take_outputs': 'outputs', 'evc_core__take_retained': 'retained'}
    entry = {i.fn: ad for ad, i in sorted(insns.items(), reverse=True)}
    out = []
    for i in main:
        target = re.search(r'<([^>+]+)>', i.text)
        if target and target.group(1) in want:
            out.append(f'mark={want[target.group(1)]}:{entry[target.group(1)]:x}:{i.addr + 4:x}')
    print(','.join(sorted(set(out), key=lambda s: ['tick', 'input', 'outputs', 'retained'].index(s[5:].split(':')[0]))))


def cmd_selftest(a):
    insns = load_disassembly(a.dis)
    trace = read_trace(a.trace)
    n = a.iterations
    t, parts, _, unknown = simulate(insns, trace, '2bit', 0)
    # by hand, Tables B-2, B-10, B-12, B-3: per iteration
    #   ldr r3, [r0]        1, result latency 2
    #   add r3, r3, #1      1, +1 interlock (latency 2 - 1 cycle)
    #   str r3, [r0], #4    1, r3 a Late Reg: no interlock; base
    #                       latency 1 (writeback)
    #   subs r1, r1, #1     1
    #   bne loop            1 predicted, 8 mispredicted
    #   (the next ldr needs r0 Very Early: 1 + 2 = 3 cycles after the str,
    #   which the subs and the bne cover: no interlock)
    # the 2-bit counter starts weakly not taken: the first bne and the
    # last are mispredicted (+7 each); the bx lr after it 1 (the return
    # stack holds the bl's return)
    hand = {'base': 5 * n + 1, 'interlock': n, 'branch': 14}
    hand_total = sum(hand.values())
    print(f'known loop, {n} iterations: {len(trace)} instructions (by hand {5 * n + 1})')
    print(f'  script:  tables {parts["base"]}, interlocks {parts["interlock"]}, '
          f'mispredictions {parts["branch"]}, total {t}')
    print(f'  by hand: tables {hand["base"]}, interlocks {hand["interlock"]}, '
          f'mispredictions {hand["branch"]}, total {hand_total}')
    print('  unclassified:', dict(unknown) or 'none')
    same = (len(trace) == 5 * n + 1 and t == hand_total and not unknown
            and all(parts[k] == v for k, v in hand.items()))
    print('  agree' if same else '  DIFFER')
    return 0 if same else 1


def load_symbols(path):
    """the data objects of `nm -S -n` (with a size): [(start, end, name)]
    by address"""
    syms = []
    with open(path) as f:
        for line in f:
            p = line.split()
            if len(p) == 4 and p[2] in 'bBdDrR':
                start = int(p[0], 16)
                syms.append((start, start + int(p[1], 16), p[3]))
    syms.sort()
    return syms


def object_at(syms, starts, addr):
    i = bisect.bisect_right(starts, addr) - 1
    if i >= 0 and addr < syms[i][1]:
        return syms[i][2]
    return None


def shrink(trace, syms, pattern, factor):
    """the trace with every address inside an object whose name matches
    pattern moved towards the object's start by factor (0.5: each element
    of the object at half its size, its fields in the same order, every
    access kept): a model of a smaller element, not a layout"""
    rx = re.compile(pattern)
    chosen = [(s, e) for s, e, n in syms if rx.search(n)]
    starts = [s for s, _ in chosen]
    out = []
    for pc, mem in trace:
        moved = []
        for st, size, addr in mem:
            i = bisect.bisect_right(starts, addr) - 1
            if i >= 0 and addr < chosen[i][1]:
                addr = chosen[i][0] + int((addr - chosen[i][0]) * factor)
            moved.append((st, size, addr))
        out.append((pc, moved))
    return out, len(chosen)


def cmd_objects(a):
    """the data lines of a traced call per object of the linked image (its
    symbols), with the data cache's misses (warm, one seed) attributed to
    the object of the access that missed"""
    flash = load_sections(a.sections)
    syms = load_symbols(a.syms)
    starts = [s for s, _, _ in syms]
    size = {n: e - s for s, e, n in syms}
    trace = read_trace(a.trace)
    warm = read_trace(a.warm) if a.warm else None
    lines = collections.defaultdict(set)
    accesses = collections.Counter()
    misses = collections.Counter()
    dc = Cache(100)
    for _, mem in warm or ():
        for st, _, addr in mem:
            dc.access(addr, st)
    dc.misses = 0
    for _, mem in trace:
        for st, _, addr in mem:
            name = object_at(syms, starts, addr)
            if name is None:
                name = '(flash, no symbol)' if any(lo <= addr < hi for lo, hi in flash) \
                    else '(RAM, no symbol: the stack)'
            lines[name].add(addr // LINE)
            accesses[name] += 1
            before = dc.misses
            dc.access(addr, st)
            if dc.misses != before:
                misses[name] += 1
    all_lines = sum(len(v) for v in lines.values())
    all_misses = sum(misses.values())
    print(f'## {a.label or a.trace}: data by object ({len(lines)} objects, {all_lines} lines, '
          f'{all_lines * LINE} B; {all_misses} data misses {"warm" if warm else "cold"}, seed 0)')
    print('| object | size B | lines touched | B touched | accesses | misses |')
    print('|---|---|---|---|---|---|')
    for name in sorted(lines, key=lambda n: -len(lines[n]))[:a.top]:
        print(f'| {name} | {size.get(name, "-")} | {len(lines[name])} | {len(lines[name]) * LINE} | '
              f'{accesses[name]} | {misses[name]} |')
    for g in a.group or ():
        gname, pattern = g.split('=', 1)
        rx = re.compile(pattern)
        linked = [n for _, _, n in syms if rx.search(n)]
        names = [n for n in lines if rx.search(n)]
        gl = sum(len(lines[n]) for n in names)
        gm = sum(misses[n] for n in names)
        ga = sum(accesses[n] for n in names)
        gs = sum(size.get(n, 0) for n in linked)
        print(f'group {gname} ({len(linked)} objects linked, {gs} B; {len(names)} touched): '
              f'{gl} lines of {all_lines} ({100 * gl / max(all_lines, 1):.1f} %), '
              f'{ga} accesses, {gm} misses of {all_misses} ({100 * gm / max(all_misses, 1):.1f} %)')
    if a.shrink:
        pattern, factor = a.shrink.rsplit(':', 1)
        t2, n = shrink(trace, syms, pattern, float(factor))
        w2 = shrink(warm, syms, pattern, float(factor))[0] if warm else None
        kind = 'warm' if warm else 'cold'
        c1, m1 = memory(None, trace, flash, warm)[kind]
        c2, m2 = memory(None, t2, flash, w2)[kind]
        print(f'shrink {pattern} by {factor} ({n} objects): misses {kind} code {m1[0]} -> {m2[0]}, '
              f'data RAM {m1[1]} -> {m2[1]}, data flash {m1[2]} -> {m2[2]}, dirty evictions '
              f'{m1[3]} -> {m2[3]}; {sp(c1)} -> {sp(c2)} cycles of the caches '
              f'({ms(c1 - c2):.3f} ms saved at {CPU_HZ // 1_000_000} MHz)')


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = p.add_subparsers(dest='cmd', required=True)
    m = sub.add_parser('marks')
    m.add_argument('dis')
    c = sub.add_parser('cycle')
    for s in (c,):
        s.add_argument('--dis', required=True)
        s.add_argument('--sections', required=True)
        s.add_argument('--trace', required=True)
        s.add_argument('--warm')
        s.add_argument('--label')
        s.add_argument('--top', type=int, default=10)
    o = sub.add_parser('objects')
    o.add_argument('--sections', required=True)
    o.add_argument('--trace', required=True)
    o.add_argument('--syms', required=True)
    o.add_argument('--warm')
    o.add_argument('--label')
    o.add_argument('--top', type=int, default=12)
    o.add_argument('--group', action='append')
    o.add_argument('--shrink')
    k = sub.add_parser('counts')
    k.add_argument('files', nargs='+')
    t = sub.add_parser('selftest')
    t.add_argument('--dis', required=True)
    t.add_argument('--trace', required=True)
    t.add_argument('--iterations', type=int, required=True)
    a = p.parse_args()
    {'marks': cmd_marks, 'cycle': cmd_cycle, 'objects': cmd_objects, 'counts': cmd_counts,
     'selftest': cmd_selftest}[a.cmd](a)


if __name__ == '__main__':
    sys.exit(main())
