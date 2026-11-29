import math

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly
from runner import run

CLK_FREQ = 162_000_000
CLK_PS = 6_172
INIT_NS = 1_000
READ_LATENCY = 7
BL, CL = 8, 3


def cycles(ns):
    return math.ceil(ns * CLK_FREQ / 1e9)


RCD, RP, RAS, RFC = cycles(18), cycles(18), cycles(42), cycles(60)
REFI = int(15_625 * CLK_FREQ / 1e9)
INIT = cycles(INIT_NS)
REFRESH_SLACK = 2 * BL + cycles(12)
TRTW = BL + CL + 3
MODE = CL << 4 | 0b011

COMMANDS = {0b0011: "ACT", 0b0101: "READ", 0b0100: "WRITE", 0b0010: "PRE", 0b0001: "REF", 0b0000: "MRS"}


def join(bank, row, col):
    return row << 10 | bank << 8 | col


class Pins:
    """SDRAM side, sampled once per cycle: records commands and the DQ bus (oe, dq, dqm), drives i_dq_in from `dq`."""

    def __init__(self, dut):
        self.dut, self.cycle = dut, 0
        self.cmds, self.bus, self.dq = [], {}, {}
        cocotb.start_soon(self._run())

    async def _run(self):
        dut = self.dut
        while True:
            await FallingEdge(dut.i_clk)
            self.cycle += 1
            dut.i_dq_in.value = self.dq.pop(self.cycle, 0)
            await ReadOnly()
            code = (
                int(dut.o_cs_n.value) << 3
                | int(dut.o_ras_n.value) << 2
                | int(dut.o_cas_n.value) << 1
                | int(dut.o_we_n.value)
            )
            if code in COMMANDS:
                self.cmds.append((self.cycle, COMMANDS[code], int(dut.o_ba.value), int(dut.o_addr.value)))
            self.bus[self.cycle] = (int(dut.o_dq_oe.value), int(dut.o_dq_out.value), int(dut.o_dqm.value))


async def start(dut):
    cocotb.start_soon(Clock(dut.i_clk, CLK_PS, unit="ps").start())
    dut.i_rstn.value = 0
    for sig in (dut.i_req_valid, dut.i_req_we, dut.i_req_addr, dut.i_wd_data, dut.i_wd_be, dut.i_dq_in):
        sig.value = 0
    await ClockCycles(dut.i_clk, 4)
    return Pins(dut)


async def ready(dut):
    pins = await start(dut)
    dut.i_rstn.value = 1
    while not pins.cmds or pins.cmds[-1][1] != "MRS" or dut.o_req_ready.value == 0:
        await FallingEdge(dut.i_clk)
    return pins


async def req(dut, we, addr):
    await FallingEdge(dut.i_clk)
    dut.i_req_valid.value, dut.i_req_we.value, dut.i_req_addr.value = 1, we, addr
    await ReadOnly()
    while dut.o_req_ready.value == 0:
        await FallingEdge(dut.i_clk)
        await ReadOnly()
    await FallingEdge(dut.i_clk)
    dut.i_req_valid.value = 0


async def wd(dut, beats):
    for data, be in beats:
        await FallingEdge(dut.i_clk)
        dut.i_wd_data.value, dut.i_wd_be.value = data, be
        await ReadOnly()
        while dut.o_wd_ready.value == 0:
            await FallingEdge(dut.i_clk)
            await ReadOnly()


async def rd(dut, n):
    beats = []
    while len(beats) < n:
        await FallingEdge(dut.i_clk)
        await ReadOnly()
        if dut.o_rd_valid.value == 1:
            beats.append((int(dut.o_rd_data.value), int(dut.o_rd_last.value)))
    return beats


@cocotb.test()
async def init(dut):
    pins = await start(dut)
    assert dut.o_cke.value == 0 and dut.o_cs_n.value == 1, "in reset: CKE low, deselected"
    dut.i_rstn.value = 1
    await ClockCycles(dut.i_clk, INIT + 2 * RFC + 20)

    (t_pre, pre, _, a_pre), (t_ref1, ref1, *_), (t_ref2, ref2, *_), (t_mrs, mrs, _, mode) = pins.cmds
    assert [pre, ref1, ref2, mrs] == ["PRE", "REF", "REF", "MRS"], pins.cmds
    assert t_pre >= INIT and a_pre >> 10 & 1, "PRECHARGE ALL after tINIT"
    assert t_ref1 - t_pre >= RP and t_ref2 - t_ref1 >= RFC and t_mrs - t_ref2 >= RFC, pins.cmds
    assert mode == MODE, f"mode word {mode:#x}"
    assert dut.o_cke.value == 1 and dut.o_req_ready.value == 1


@cocotb.test()
async def write(dut):
    pins = await ready(dut)
    data = [0x11111111 * (i + 1) for i in range(BL)]
    be = [0xF, 0x1, 0x2, 0x4, 0x8, 0x3, 0xC, 0x0]
    first = len(pins.cmds)
    cocotb.start_soon(wd(dut, list(zip(data, be))))
    await req(dut, 1, join(2, 9, 0x80))
    await ClockCycles(dut.i_clk, RCD + BL + 10)

    (t_act, act, ba_act, row), (t_wr, wr, ba_wr, col) = pins.cmds[first:]
    assert (act, ba_act, row) == ("ACT", 2, 9), pins.cmds[first:]
    assert (wr, ba_wr, col) == ("WRITE", 2, 0x80), pins.cmds[first:]
    assert t_wr - t_act >= RCD
    assert pins.bus[t_wr - 1][0] == 1, "DQ not driven the cycle before WRITE"
    beats = [pins.bus[t_wr + i] for i in range(BL)]
    assert beats == [(1, d, ~b & 0xF) for d, b in zip(data, be)], beats


@cocotb.test()
async def read(dut):
    pins = await ready(dut)
    words = [0xA000_0000 + i for i in range(BL)]
    first = len(pins.cmds)
    beats = cocotb.start_soon(rd(dut, BL))
    await req(dut, 0, join(1, 5, 0x40))
    while len(pins.cmds) < first + 2:
        await FallingEdge(dut.i_clk)

    (t_act, act, ba_act, row), (t_rd, rd_cmd, ba_rd, col) = pins.cmds[first : first + 2]
    assert (act, ba_act, row) == ("ACT", 1, 5), pins.cmds[first:]
    assert (rd_cmd, ba_rd, col) == ("READ", 1, 0x40), pins.cmds[first:]
    assert t_rd - t_act >= RCD
    pins.dq.update({t_rd + READ_LATENCY - 1 + i: w for i, w in enumerate(words)})
    assert await beats == [(w, int(i == BL - 1)) for i, w in enumerate(words)]


@cocotb.test()
async def read_to_write(dut):
    pins = await ready(dut)
    first = len(pins.cmds)
    beats = cocotb.start_soon(rd(dut, BL))
    cocotb.start_soon(wd(dut, [(0x5555_5555, 0xF)] * BL))
    await req(dut, 0, join(3, 4, 0))
    await req(dut, 1, join(3, 4, 0x10))
    await beats
    await ClockCycles(dut.i_clk, TRTW + BL)

    (_, act, *_), (t_rd, rd_cmd, *_), (t_wr, wr, *_) = pins.cmds[first:]
    assert (act, rd_cmd, wr) == ("ACT", "READ", "WRITE"), pins.cmds[first:]
    assert t_wr - t_rd >= TRTW, f"WRITE {t_wr - t_rd} cycles after READ"
    oe = [pins.bus[t][0] for t in range(t_rd, t_wr + BL)]
    assert oe == [0] * (CL + BL + 2) + [1] * (t_wr + BL - t_rd - CL - BL - 2), oe


@cocotb.test()
async def row_miss(dut):
    pins = await ready(dut)
    first = len(pins.cmds)
    beats = cocotb.start_soon(rd(dut, 2 * BL))
    await req(dut, 0, join(1, 5, 0))
    await req(dut, 0, join(1, 6, 0))
    await beats

    cmds = pins.cmds[first:]
    expected = [("ACT", 1), ("READ", 1), ("PRE", 1), ("ACT", 1), ("READ", 1)]
    assert [(name, ba) for _, name, ba, _ in cmds] == expected, cmds
    (t_act0, *_, row0), (t_rd0, *_), (t_pre, *_, a_pre), (t_act1, *_, row1), (t_rd1, *_) = cmds
    assert (row0, row1) == (5, 6) and not a_pre >> 10 & 1, cmds
    assert t_pre - t_act0 >= RAS and t_pre - t_rd0 >= BL, cmds
    assert t_act1 - t_pre >= RP and t_rd1 - t_act1 >= RCD, cmds


@cocotb.test()
async def refresh(dut):
    pins = await ready(dut)
    first = len(pins.cmds)
    await ClockCycles(dut.i_clk, 3 * REFI)

    cmds = pins.cmds[first:]
    refs = [t for t, name, *_ in cmds if name == "REF"]
    assert len(refs) >= 2 and [name for _, name, *_ in cmds] == ["PRE", "REF"] * len(refs), cmds
    assert all(ref - pre >= RP for (pre, *_), (ref, *_) in zip(cmds[::2], cmds[1::2])), cmds
    assert all(b - a <= REFI + REFRESH_SLACK for a, b in zip(refs, refs[1:])), refs


def test_sdram():
    run(
        top="sdram",
        sources=["rtl/sdram/sdram.sv"],
        module="test_sdram",
        parameters={"ClkFreq": CLK_FREQ, "tINIT_ns": INIT_NS, "ReadLatency": READ_LATENCY},
    )
