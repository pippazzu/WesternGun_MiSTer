"""Static schedule of a core's program: the order and the cycle each instruction issues.

The core (rtl/sound/fx_core.v) issues in order, at most one instruction a cycle, with no
interlocks: every unit has a fixed latency and the schedule made here keeps every
dependency. Each instruction word carries its distance (in cycles) from the one issued
before it. Within a basic block the instructions are reordered by list scheduling
(longest path to the block's end first), in two ways, and the shorter is kept: cycle by
cycle, each taking the most urgent instruction able to issue; or instruction by
instruction in order of urgency, each at the first cycle left free, so that the longest
paths keep their cycles and the rest fill around them. Blocks overlap: a branch waits
only for its flag, and the block it leads to starts with whatever the blocks before it
left in flight (writes, reads, the write port's and the multiplier's busy cycles, the mac
unit), merged over every way into it. `wait` and `end` wait until everything before them
has finished. A block's first instruction must be able to issue at once (gen.py checks).

Timing (cycle t = the instruction's issue; rtl/sound/fx_core.v has the stages):
  - register reads: operands at t; a mac's terms in group g (L terms a group, one group a
    cycle) at t + 1 + g; its initial value at t.
  - writes reach the register file at t + latency (LAT; a mac's at t + 1 + G + its tail),
    one write a cycle. A read at cycle r sees a write at cycle w if r >= w (the write
    port forwards) and does not if r < w.
  - the mac unit takes a new mac G cycles after the last (G = its groups). mul, tab and
    the special functions share one multiplier (36 x 27 bits, two DSP blocks): a mul
    enters it three cycles after its issue, a special function four cycles after and a
    tab five (once their tables are read), and two may not enter in the same cycle.
  - flags behave as registers; MODE is read one cycle earlier than the operands (a moded
    mac addresses its coefficients with it at issue).
  - a branch issues the cycle after its flag's write (it reads the flag at issue); the
    next instruction (taken or not) issues BRANCH cycles later.

Semantics do not depend on the schedule: the interpreter (isa.Core.run) runs the program
in its written order and the reordering keeps every result.
"""
from dataclasses import dataclass

from .isa import NREG

LAT = {"alu": 2, "shl": 3, "mul": 6, "tab": 8, "sfu": 9}
DSP_AT = {"mul": 3, "tab": 5, "tabs": 5, "exp2": 4, "log2": 4, "rcp": 4}
BRANCH = 1
FLAG0 = NREG                # flags as pseudo-registers 256..271
MODE_R = NREG + 16

ALU = {"add", "sub", "min", "max", "abs", "shl", "shr", "sel", "get", "lt", "le",
       "fand", "for", "fnot", "mode", "put"}
SFU = {"exp2", "log2", "rcp"}
CONTROL = {"jmp", "bt", "bf", "end", "wait"}


def groups(ins, lanes):
    return max(1, -(-ins.n // lanes))


def mac_tail(lanes):
    """Cycles from a mac's last group read to its write: operand, view, multiply, round,
    shift (two cycles with more than one lane), the lanes' adder tree (one level a
    cycle), accumulate, saturate."""
    return 6 + (lanes > 1) + (lanes - 1).bit_length()


def access(ins, coef, lanes):
    """(reads [(reg, cycle offset)], writes [(reg, cycle offset)], unit)."""
    op = ins.op
    if op == "mac":
        g = groups(ins, lanes)
        reads = [(ins.a, 0)] if ins.a else []
        if ins.moded:
            reads.append((MODE_R, 0))
        n_modes = ins.k2 if ins.moded else 1
        for mode in range(n_modes):
            for j in range(ins.n):
                src = coef[ins.base + mode * ins.n + j][0]
                if src:
                    reads.append((src, 1 + j // lanes))
        return reads, [(ins.d, 1 + g + mac_tail(lanes))], "mac"
    if op in ("lt", "le"):
        return [(ins.a, 0), (ins.b, 0)], [(FLAG0 + ins.d, LAT["alu"])], "alu"
    if op in ("fand", "for"):
        return [(FLAG0 + ins.a, 0), (FLAG0 + ins.b, 0)], [(FLAG0 + ins.d, LAT["alu"])], "alu"
    if op == "fnot":
        return [(FLAG0 + ins.a, 0)], [(FLAG0 + ins.d, LAT["alu"])], "alu"
    if op == "mode":
        return [(ins.a, 0)], [(MODE_R, LAT["alu"])], "alu"
    if op == "put":
        return [(ins.a, 0)], [], "alu"
    if op == "get":
        return [], [(ins.d, LAT["alu"])], "alu"
    if op == "sel":
        return [(FLAG0 + ins.f, 0), (ins.a, 0), (ins.b, 0)], [(ins.d, LAT["alu"])], "alu"
    if op == "mul" and ins.moded:
        return [(ins.a, 0), (MODE_R, 0)], [(ins.d, LAT["mul"])], "mul"
    if op in ("add", "sub", "min", "max", "mul"):
        lat = LAT["mul"] if op == "mul" else LAT["alu"]
        return [(ins.a, 0), (ins.b, 0)], [(ins.d, lat)], "mul" if op == "mul" else "alu"
    if op == "shl":
        return [(ins.a, 0)], [(ins.d, LAT["shl"])], "alu"
    if op in ("abs", "shr"):
        return [(ins.a, 0)], [(ins.d, LAT["alu"])], "alu"
    if op in ("tab", "tabs"):
        return [(ins.a, 0)], [(ins.d, LAT["tab"])], "mul"
    if op in SFU:
        return [(ins.a, 0)], [(ins.d, LAT["sfu"])], "mul"
    if op in ("bt", "bf"):
        return [(FLAG0 + ins.f, 0)], [], "ctl"
    return [], [], "ctl"


@dataclass
class Scheduled:
    order: list             # instruction indices in issue order
    issue: dict             # index -> issue cycle within its block
    blocks: list            # (first index in order, last index in order, length in cycles)
    cost: dict              # original index of a block's branch/end -> cycles of the block


@dataclass(frozen=True)
class InFlight:
    """What a block starts with, in cycles from its start: registers' writes still to
    land ({reg: write cycle}), reads still to come ({reg: read cycle}), the write port's
    and the multiplier's busy cycles, and the first cycle the mac unit takes a new mac."""
    writes: tuple = ()
    reads: tuple = ()
    write_busy: frozenset = frozenset()
    dsp_busy: frozenset = frozenset()
    mac_free: int = 0

    def merge(self, other):
        w, r = dict(self.writes), dict(self.reads)
        for reg, c in other.writes:
            w[reg] = max(w.get(reg, c), c)
        for reg, c in other.reads:
            r[reg] = max(r.get(reg, c), c)
        return InFlight(tuple(sorted(w.items())), tuple(sorted(r.items())),
                        self.write_busy | other.write_busy, self.dsp_busy | other.dsp_busy,
                        max(self.mac_free, other.mac_free))


def blocks_of(code):
    """[(start, end)] of the basic blocks, end inclusive (a branch or end)."""
    targets = {ins.target for ins in code if ins.op in ("jmp", "bt", "bf")}
    out, start = [], 0
    for i, ins in enumerate(code):
        if ins.op in CONTROL:
            out.append((start, i))
            start = i + 1
        elif i + 1 in targets and i + 1 < len(code):
            out.append((start, i))      # falls through into a label
            start = i + 1
    assert start == len(code), "the program must end with a branch or end"
    return out


def _successors(code, blocks):
    first = {start: b for b, (start, _) in enumerate(blocks)}
    out = []
    for b, (_, end) in enumerate(blocks):
        op = code[end].op
        succ = []
        if op in ("jmp", "bt", "bf"):
            succ.append(first[code[end].target])
        if op not in ("jmp", "end") and b + 1 < len(blocks):
            succ.append(b + 1)
        out.append(succ)
    return out


def _deps(body, acc):
    """{later: [(earlier, minimum issue distance)]} within a block."""
    deps = {i: [] for i in body}
    for x, i in enumerate(body):
        ri, wi, _ = acc[i]
        for j in body[:x]:
            rj, wj, _ = acc[j]
            need = 0
            for reg, wo in wj:          # RAW: read at or after the write
                for r2, ro in ri:
                    if r2 == reg:
                        need = max(need, wo - ro + (reg == MODE_R))
                for r2, wo2 in wi:      # WAW: write after the write
                    if r2 == reg:
                        need = max(need, wo + 1 - wo2)
            for reg, ro in rj:          # WAR: write after the read
                for r2, wo in wi:
                    if r2 == reg:
                        need = max(need, ro + 1 - wo)
            if need > 0 or any(r == reg for reg, _ in wj for r, _ in ri) \
                    or any(r == reg for reg, _ in wj for r, _ in wi) \
                    or any(r == reg for reg, _ in rj for r, _ in wi):
                deps[i].append((j, max(need, 1)))
    return deps


class _Units:
    """A block's issue slots, write port, multiplier entries and mac unit, from its entry
    state: which cycles are taken."""

    def __init__(self, code, acc, entry, lanes):
        self.code, self.acc, self.lanes = code, acc, lanes
        self.write_busy, self.dsp_busy = set(entry.write_busy), set(entry.dsp_busy)
        self.issue_busy, self.mac_busy = set(), set(range(entry.mac_free))
        self.t_issue = {}

    def fits(self, i, t):
        _, w, unit = self.acc[i]
        op = self.code[i].op
        return (t not in self.issue_busy
                and not (unit == "mac" and any(c in self.mac_busy
                                               for c in range(t, t + groups(self.code[i], self.lanes))))
                and not any(t + wo in self.write_busy for reg, wo in w if reg < NREG)
                and not (op in DSP_AT and t + DSP_AT[op] in self.dsp_busy))

    def place(self, i, t):
        _, w, unit = self.acc[i]
        self.t_issue[i] = t
        self.issue_busy.add(t)
        self.write_busy.update(t + wo for reg, wo in w if reg < NREG)
        if unit == "mac":
            self.mac_busy.update(range(t, t + groups(self.code[i], self.lanes)))
        if self.code[i].op in DSP_AT:
            self.dsp_busy.add(t + DSP_AT[self.code[i].op])


def _place_in_order(u, body, deps, prio, e_in):
    """Cycle by cycle: at each, the most urgent instruction that can issue."""
    left, t = list(body), 0
    while left:
        best = None
        for i in left:
            if any(j not in u.t_issue for j, _ in deps[i]):
                continue
            if max([e_in[i]] + [u.t_issue[j] + d for j, d in deps[i]]) > t or not u.fits(i, t):
                continue
            if best is None or prio[i] > prio[best] or (prio[i] == prio[best] and i < best):
                best = i
        if best is None:
            t += 1
            continue
        u.place(best, t)
        left.remove(best)
        t += 1


def _place_urgent_first(u, body, deps, prio, e_in):
    """The most urgent instruction able to issue at cycle 0 there, then every other in
    order of urgency (which falls along every dependency) at the first cycle its
    dependencies and the units leave, before or after those already placed: the long
    paths keep their cycles, the rest fill around them."""
    rank = sorted(body, key=lambda i: (-prio[i], i))
    zero = [i for i in rank if not deps[i] and e_in[i] == 0 and u.fits(i, 0)]
    if zero:
        u.place(zero[0], 0)
    for i in rank:
        if i not in u.t_issue:
            t = max([e_in[i]] + [u.t_issue[j] + d for j, d in deps[i]])
            while not u.fits(i, t):
                t += 1
            u.place(i, t)


def _schedule_block(code, idx, acc, deps, prio, entry, lanes):
    """(issue cycles, order, length, the state the next block starts with): the shorter
    of the two placements (the first if equal)."""
    best = None
    for placement in (_place_in_order, _place_urgent_first):
        r = _schedule_block_by(code, idx, acc, deps, prio, entry, lanes, placement)
        if best is None or r[2] < best[2]:
            best = r
    return best


def _schedule_block_by(code, idx, acc, deps, prio, entry, lanes, placement):
    body = [i for i in idx if code[i].op not in CONTROL]
    ready = dict(entry.writes)          # reg -> its pending write's cycle
    pend_r = dict(entry.reads)          # reg -> its pending read's cycle

    def earliest_in(i):
        """The first cycle the block's entry state lets instruction i issue."""
        r, w, _ = acc[i]
        e = 0
        for reg, ro in r:
            if reg in ready:
                e = max(e, ready[reg] - ro + (reg == MODE_R))
        for reg, wo in w:
            if reg in ready:
                e = max(e, ready[reg] + 1 - wo)
            if reg in pend_r:
                e = max(e, pend_r[reg] + 1 - wo)
        return e

    u = _Units(code, acc, entry, lanes)
    placement(u, body, deps, prio, {i: earliest_in(i) for i in body})
    t_issue, write_busy, dsp_busy = u.t_issue, u.write_busy, u.dsp_busy
    order = sorted(t_issue, key=t_issue.get)
    t = max(t_issue.values(), default=-1) + 1
    mac_free = max(u.mac_busy, default=-1) + 1
    # what is in flight at the block's end (cycles from its start)
    for i in body:
        r, w, _ = acc[i]
        for reg, wo in w:
            ready[reg] = max(ready.get(reg, 0), t_issue[i] + wo)
        for reg, ro in r:
            pend_r[reg] = max(pend_r.get(reg, 0), t_issue[i] + ro)
    end = idx[-1]
    op = code[end].op
    if op in ("wait", "end"):
        # everything before has finished
        last = max([t] + [c + 1 for c in ready.values()] + [c + 1 for c in pend_r.values()]
                   + [c + 1 for c in write_busy] + [c + 1 for c in dsp_busy] + [mac_free])
        t_issue[end] = last
        order.append(end)
        return t_issue, order, last + BRANCH, InFlight()
    if op in ("jmp", "bt", "bf"):
        tb = t
        if op != "jmp":
            # the flag is written at the end of its write cycle; the branch reads it at issue
            tb = max(tb, ready.get(FLAG0 + code[end].f, -1) + 1)
        t_issue[end] = tb
        order.append(end)
        length = tb + BRANCH
    else:
        length = t                      # falls through: the next block starts after
    keep = lambda d, lo: tuple(sorted((reg, c - length) for reg, c in d.items() if c - length >= lo))
    out = InFlight(keep(ready, 0), keep(pend_r, 2),
                   frozenset(c - length for c in write_busy if c >= length),
                   frozenset(c - length for c in dsp_busy if c >= length),
                   max(0, mac_free - length))
    return t_issue, order, length, out


def schedule(prog, lanes):
    code, coef = prog.code, prog.coef
    blocks = blocks_of(code)
    succ = _successors(code, blocks)
    prep = []
    for start, end in blocks:
        idx = list(range(start, end + 1))
        body = [i for i in idx if code[i].op not in CONTROL]
        acc = {i: access(code[i], coef, lanes) for i in idx}
        deps = _deps(body, acc)
        # longest path to the block's end (priority)
        prio = {}
        for i in reversed(body):
            _, w, _ = acc[i]
            tail = max([wo for _, wo in w] + [1])
            later = [prio[k] + d for k in body if k in prio for (j, d) in deps[k] if j == i]
            prio[i] = max([tail] + later)
        prep.append((idx, acc, deps, prio))
    # entry states: merged over every block that leads in, until nothing changes
    entry = [InFlight() for _ in blocks]
    result = [None] * len(blocks)
    changed = True
    while changed:
        changed = False
        for b in range(len(blocks)):
            idx, acc, deps, prio = prep[b]
            result[b] = _schedule_block(code, idx, acc, deps, prio, entry[b], lanes)
            for s2 in succ[b]:
                merged = entry[s2].merge(result[b][3])
                if merged != entry[s2]:
                    entry[s2] = merged
                    changed = True
    order, issue, out_blocks, cost = [], {}, [], {}
    for b, (start, end) in enumerate(blocks):
        t_issue, b_order, length, _ = result[b]
        first = len(order)
        order.extend(b_order)
        issue.update(t_issue)
        out_blocks.append((first, len(order) - 1, length))
        cost[end] = length
    return Scheduled(order, issue, out_blocks, cost)
