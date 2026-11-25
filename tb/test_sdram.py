import math
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly

from runner import run

CLK_FREQ = 162_000_000
CLK_PS = 2 * round(1e12 / CLK_FREQ / 2)
INIT_NS = 1_000
READ_DELAY = 7

BANK_BITS, ROW_BITS, COL_BITS = 2, 11, 8
BANKS = 1 << BANK_BITS
BL, CL = 8, 3


def cycles(ns):
    return math.ceil(ns * CLK_FREQ / 1e9)


RCD, RP, RAS, RC, RRD, WR, RFC = (cycles(t) for t in (18, 18, 42, 60, 12, 12, 60))
MRD = 2
REFI = int(15_625 * CLK_FREQ / 1e9)
INIT = cycles(INIT_NS)
REFRESH_SLACK = 2 * BL + WR

SEAMLESS = BL
READ_TO_WRITE = BL + CL + 2
READ_MISS = BL + RP + RCD
WRITE_MISS = BL - 1 + WR + RP + RCD

COMMANDS = {0b0011: "ACT", 0b0101: "READ", 0b0100: "WRITE", 0b0010: "PRE", 0b0001: "REF", 0b0000: "MRS"}

RULES = [
    ("ACT", "READ", "bank", RCD),
    ("ACT", "WRITE", "bank", RCD),
    ("ACT", "PRE", "bank", RAS),
    ("ACT", "ACT", "bank", RC),
    ("ACT", "ACT", "any", RRD),
    ("PRE", "ACT", "bank", RP),
    ("PRE", "REF", "bank", RP),
    ("PRE", "MRS", "bank", RP),
    ("READ", "PRE", "bank", BL),
    ("WRITE", "PRE", "bank", BL - 1 + WR),
    ("READ", "READ", "any", BL),
    ("READ", "WRITE", "any", BL),
    ("WRITE", "READ", "any", BL),
    ("WRITE", "WRITE", "any", BL),
    ("REF", "*", "any", RFC),
    ("MRS", "*", "any", MRD),
]

ROW_WORDS = 1 << (BANK_BITS + COL_BITS)


def join(bank, row, col):
    return (row << (COL_BITS + BANK_BITS)) | (bank << COL_BITS) | col


def words(n, rng):
    return [rng.getrandbits(32) for _ in range(n)]


class Bench:
    """Client and SDRAM memory, stepped once per cycle; everything else is checked after the run."""

    def __init__(self, dut, client=True):
        self.dut = dut
        self.client = client
        self.cycle = 0
        self.reqs, self.wd, self.reads, self.burst = [], [], [], []
        self.commands, self.oe = [], []
        self.mem, self.row, self.rd_due, self.wr = {}, {}, {}, None
        cocotb.start_soon(self._run())

    def write(self, addr, data, be=None):
        self.wd += zip(data, be or [0xF] * BL)
        self.reqs.append((1, addr))

    def read(self, addr):
        self.reqs.append((0, addr))

    async def idle(self, n_reads, limit=100_000):
        for _ in range(limit):
            if not (self.reqs or self.wd or len(self.reads) < n_reads):
                break
            await FallingEdge(self.dut.i_clk)
        else:
            raise AssertionError(f"not idle after {limit} cycles")
        await ClockCycles(self.dut.i_clk, 30)

    async def _run(self):
        dut = self.dut
        while True:
            await FallingEdge(dut.i_clk)
            self.cycle += 1
            dut.i_dq_in.value = self.mem.get(self.rd_due.pop(self.cycle, None), 0)
            if self.client:
                dut.i_req_valid.value = bool(self.reqs)
                if self.reqs:
                    dut.i_req_we.value, dut.i_req_addr.value = self.reqs[0]
                if self.wd:
                    dut.i_wd_data.value, dut.i_wd_be.value = self.wd[0]
            await ReadOnly()
            self._memory()
            if self.client:
                self._client()

    def _memory(self):
        dut = self.dut
        if dut.o_cs_n.value == 0:
            name = COMMANDS.get(int(dut.o_ras_n.value) << 2 | int(dut.o_cas_n.value) << 1 | int(dut.o_we_n.value))
            bank, addr = int(dut.o_ba.value), int(dut.o_addr.value)
            if name:
                self.commands.append((self.cycle, name, bank, addr))
            if name == "ACT":
                self.row[bank] = addr
            elif name == "READ":
                for i in range(BL):
                    self.rd_due[self.cycle + READ_DELAY - 1 + i] = (bank, self.row.get(bank), addr + i)
            elif name == "WRITE":
                self.wr = (self.cycle, bank, self.row.get(bank), addr)
        if dut.o_dq_oe.value == 1:
            self.oe.append(self.cycle)
        if dut.o_dq_oe.value == 1 and self.wr:
            t, bank, row, col = self.wr
            key = (bank, row, col + self.cycle - t)
            mask = sum(0xFF << (8 * b) for b in range(4) if not int(dut.o_dqm.value) >> b & 1)
            self.mem[key] = (self.mem.get(key, 0) & ~mask) | (int(dut.o_dq_out.value) & mask)

    def _client(self):
        dut = self.dut
        if self.reqs and dut.o_req_ready.value == 1:
            self.reqs.pop(0)
        if dut.o_wd_ready.value == 1:
            assert self.wd, "o_wd_ready with no write beat left"
            self.wd.pop(0)
        if dut.o_rd_valid.value == 1:
            self.burst.append(int(dut.o_rd_data.value))
            if dut.o_rd_last.value == 1:
                self.reads.append(self.burst)
                self.burst = []


def check(bench):
    """Datasheet checks over the recorded commands and output enable."""
    errors, last, open_rows, mode_set = [], {}, {}, False
    for t, name, bank, addr in bench.commands:
        banks = range(BANKS) if name in ("REF", "MRS") or (name == "PRE" and addr >> 10 & 1) else [bank]
        for prev, nxt, scope, minimum in RULES:
            if nxt not in (name, "*"):
                continue
            for b in range(BANKS) if scope == "any" else banks:
                if (prev, b) in last and t - last[(prev, b)] < minimum:
                    errors.append(f"cycle {t}: {prev} -> {name}: {t - last[(prev, b)]} cycles, needs {minimum}")
        if name == "ACT" and bank in open_rows or name in ("READ", "WRITE") and bank not in open_rows:
            errors.append(f"cycle {t}: {name} on {'open' if name == 'ACT' else 'closed'} bank {bank}")
        if name in ("REF", "MRS") and open_rows:
            errors.append(f"cycle {t}: {name} with banks open")
        if name in ("ACT", "READ", "WRITE") and not mode_set:
            errors.append(f"cycle {t}: {name} before mode register set")
        if name in ("READ", "WRITE") and (addr & (BL - 1) or addr >> 10):
            errors.append(f"cycle {t}: {name} column {addr:#x} not burst aligned or A10 set")
        if name == "MRS" and addr != (CL << 4) | 0b011:
            errors.append(f"cycle {t}: mode word {addr:#x} is not BL8 sequential CL{CL}")
        mode_set = mode_set or name == "MRS"
        if name == "ACT":
            open_rows[bank] = addr
        elif name == "PRE":
            for b in banks:
                open_rows.pop(b, None)
        for b in banks:
            last[(name, b)] = t
    beats = {t + i for t, name, *_ in bench.commands if name == "WRITE" for i in range(BL)}
    sdram_drives = {t + CL + i for t, name, *_ in bench.commands if name == "READ" for i in range(BL + 2)}
    if set(bench.oe) != beats:
        errors.append(f"output enable differs from the write beats at cycles {sorted(set(bench.oe) ^ beats)[:5]}")
    if set(bench.oe) & sdram_drives:
        errors.append(f"bus contention at {sorted(set(bench.oe) & sdram_drives)[:5]}")
    assert not errors, "\n".join(errors[:10])


def refresh_late(bench):
    refs = [t for t, name, *_ in bench.commands if name == "REF"][2:]
    return len(refs), max(t - refs[0] - k * REFI for k, t in enumerate(refs))


def gaps(bench, start):
    """{(cmd, next cmd): cycles between READ/WRITE commands}, skipping gaps with a refresh in between."""
    out, prev = {}, None
    for t, name, *_ in bench.commands[start:]:
        if name == "REF":
            prev = None
        elif name in ("READ", "WRITE"):
            if prev:
                out.setdefault((prev[1], name), set()).add(t - prev[0])
            prev = (t, name)
    return out


async def reset(dut):
    cocotb.start_soon(Clock(dut.i_clk, CLK_PS, unit="ps").start())
    dut.i_rstn.value = 0
    for sig in (dut.i_req_valid, dut.i_req_we, dut.i_req_addr, dut.i_wd_data, dut.i_wd_be, dut.i_dq_in):
        sig.value = 0
    await ClockCycles(dut.i_clk, 4)
    await FallingEdge(dut.i_clk)
    assert dut.o_cs_n.value == 1 and dut.o_cke.value == 0, "SDRAM must be deselected with CKE low in reset"
    bench = Bench(dut)
    dut.i_rstn.value = 1
    return bench


async def ready(dut):
    bench = await reset(dut)
    while dut.o_req_ready.value == 0:
        await FallingEdge(dut.i_clk)
    return bench


async def stream(dut, addrs, pattern):
    """Write every address, run `pattern` of (we, addr), check the data; return the CAS gaps of `pattern`."""
    bench = await ready(dut)
    rng = random.Random(3)
    golden = {a: words(BL, rng) for a in addrs}
    for a in addrs:
        bench.write(a, golden[a])
    await bench.idle(0)
    start, expected = len(bench.commands), []
    for we, a in pattern:
        if we:
            golden[a] = words(BL, rng)
            bench.write(a, golden[a])
        else:
            expected.append(golden[a])
            bench.read(a)
    await bench.idle(len(expected))
    assert bench.reads == expected
    check(bench)
    return gaps(bench, start)


@cocotb.test()
async def init_sequence(dut):
    bench = await reset(dut)
    await ClockCycles(dut.i_clk, INIT + 2 * RFC + 50)
    cmds = bench.commands
    assert [c[1] for c in cmds] == ["PRE", "REF", "REF", "MRS"], cmds
    assert cmds[0][0] >= INIT and cmds[0][3] >> 10 & 1, "PRECHARGE ALL must follow the power-up wait"
    assert dut.o_cke.value == 1 and dut.o_req_ready.value == 1
    check(bench)


@cocotb.test()
async def periodic_refresh(dut):
    bench = await reset(dut)
    await ClockCycles(dut.i_clk, INIT + 2 * RFC + 50 + 5 * REFI)
    cmds = [c[1] for c in bench.commands[4:]]
    assert len(cmds) >= 8 and cmds == ["PRE", "REF"] * (len(cmds) // 2), cmds
    n, late = refresh_late(bench)
    assert n >= 4 and late <= REFRESH_SLACK, f"{n} refreshes, up to {late} cycles behind the tREFI schedule"
    check(bench)


@cocotb.test()
async def byte_masks(dut):
    bench = await ready(dut)
    addr = join(2, 9, 0x80)
    old = [0x11111111 * (i + 1) for i in range(BL)]
    lanes = [i % 4 for i in range(BL)]
    bench.write(addr, old)
    bench.write(addr, [0xAAAAAAAA] * BL, [1 << lane for lane in lanes])
    bench.read(addr)
    await bench.idle(1)
    expected = [(w & ~(0xFF << 8 * lane)) | (0xAA << 8 * lane) for w, lane in zip(old, lanes)]
    assert bench.reads == [expected], [hex(w) for w in bench.reads[0]]
    check(bench)


@cocotb.test()
async def random_traffic(dut):
    bench = await ready(dut)
    rng = random.Random(2)
    rows = [rng.randrange(1 << ROW_BITS) for _ in range(3)]
    addrs = [join(rng.randrange(BANKS), rng.choice(rows), rng.randrange(1 << COL_BITS) & ~(BL - 1)) for _ in range(40)]
    golden, expected = {}, []
    for _ in range(800):
        addr = rng.choice(addrs)
        if rng.random() < 0.5:
            golden[addr] = words(BL, rng)
            bench.write(addr, golden[addr])
        elif addr in golden:
            expected.append(golden[addr])
            bench.read(addr)
    await bench.idle(len(expected))
    assert bench.reads == expected
    n, late = refresh_late(bench)
    assert n >= 2 and late <= REFRESH_SLACK, f"{n} refreshes, up to {late} cycles behind the tREFI schedule"
    check(bench)


@cocotb.test()
async def stream_same_row(dut):
    addrs = [join(0, 7, c) for c in range(0, 1 << COL_BITS, BL)]
    half = len(addrs) // 2
    pattern = [(0, a) for a in addrs[:half]] + [(i % 2, a) for i, a in enumerate(addrs)] + [(1, a) for a in addrs[half:]]
    assert await stream(dut, addrs, pattern) == {
        ("READ", "READ"): {SEAMLESS}, ("READ", "WRITE"): {READ_TO_WRITE},
        ("WRITE", "READ"): {SEAMLESS}, ("WRITE", "WRITE"): {SEAMLESS}}


@cocotb.test()
async def stream_bank_interleave(dut):
    addrs = [join(i % BANKS, 20 + i, 0) for i in range(16)]
    assert await stream(dut, addrs, [(0, a) for a in addrs]) == {("READ", "READ"): {SEAMLESS}}


@cocotb.test()
async def stream_same_bank_miss(dut):
    addrs = [join(1, 30 + i, 0) for i in range(8)]
    assert await stream(dut, addrs, [(0, a) for a in addrs] + [(1, a) for a in addrs]) == {
        ("READ", "READ"): {READ_MISS}, ("READ", "WRITE"): {READ_MISS}, ("WRITE", "WRITE"): {WRITE_MISS}}


@cocotb.test()
async def stream_linear(dut):
    addrs = list(range(0, 4 * ROW_WORDS, BL))
    assert await stream(dut, addrs, [(0, a) for a in addrs]) == {("READ", "READ"): {SEAMLESS}}


@cocotb.test()
async def stream_two_buffers_same_bank(dut):
    src, dst = 16 * ROW_WORDS, 17 * ROW_WORDS
    addrs = [a for i in range(0, 32 * BL, BL) for a in (src + i, dst + i)]
    assert await stream(dut, addrs, [(0, a) for a in addrs]) == {("READ", "READ"): {READ_MISS}}


def test_sdram():
    run(
        top="sdram",
        sources=["rtl/sdram/sdram.sv"],
        module="test_sdram",
        parameters={"ClkFreq": CLK_FREQ, "tINIT_ns": INIT_NS, "ReadDelay": READ_DELAY},
    )
