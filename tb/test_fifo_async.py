import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, Timer

from runner import run

DEPTH = 8
WIDTH = 16
CAPACITY = DEPTH + 1

CLOCKS_PS = [
    (10_000, 10_000),
    (6_172, 8_334),
    (8_334, 6_172),
    (6_172, 37_036),
    (37_036, 6_172),
]


async def start(dut, wr_ps, rd_ps):
    dut.i_wr_rstn.value = 0
    dut.i_rd_rstn.value = 0
    dut.i_wr_en.value = 0
    dut.i_wr_data.value = 0
    dut.i_rd_en.value = 0
    cocotb.start_soon(Clock(dut.i_wr_clk, wr_ps, unit="ps").start())
    await Timer(wr_ps // 3, unit="ps")
    cocotb.start_soon(Clock(dut.i_rd_clk, rd_ps, unit="ps").start())
    await ClockCycles(dut.i_wr_clk, 3)
    dut.i_wr_rstn.value = 1
    await ClockCycles(dut.i_rd_clk, 3)
    dut.i_rd_rstn.value = 1
    await ClockCycles(dut.i_rd_clk, 2)


async def settle(dut):
    await ClockCycles(dut.i_wr_clk, 8)
    await ClockCycles(dut.i_rd_clk, 8)


async def writer(dut, values, accepted, rate):
    pending = deque(values)
    while pending:
        await FallingEdge(dut.i_wr_clk)
        enable = random.random() < rate
        dut.i_wr_en.value = int(enable)
        dut.i_wr_data.value = pending[0]
        if enable and dut.o_full.value == 0:
            accepted.append(pending.popleft())
    await FallingEdge(dut.i_wr_clk)
    dut.i_wr_en.value = 0


async def reader(dut, accepted, received, count, rate):
    while len(received) < count:
        await FallingEdge(dut.i_rd_clk)
        enable = random.random() < rate
        dut.i_rd_en.value = int(enable)
        if dut.o_empty.value == 0:
            assert len(accepted) > len(received), "o_empty is low with nothing left to read"
            head = accepted[len(received)]
            assert dut.o_rd_data.value == head, f"head {int(dut.o_rd_data.value):#x}, expected {head:#x}"
            if enable:
                received.append(head)
    await FallingEdge(dut.i_rd_clk)
    dut.i_rd_en.value = 0


@cocotb.test()
@cocotb.parametrize(clocks=CLOCKS_PS)
async def reset_state(dut, clocks):
    await start(dut, *clocks)
    assert dut.o_empty.value == 1, "o_empty must be high after reset"
    assert dut.o_full.value == 0, "o_full must be low after reset"


@cocotb.test()
@cocotb.parametrize(clocks=CLOCKS_PS)
async def fill_and_drain(dut, clocks):
    await start(dut, *clocks)

    accepted = []
    for _ in range(4 * CAPACITY):
        await FallingEdge(dut.i_wr_clk)
        value = random.randrange(1 << WIDTH)
        dut.i_wr_en.value = 1
        dut.i_wr_data.value = value
        if dut.o_full.value == 0:
            accepted.append(value)
        await FallingEdge(dut.i_wr_clk)
        dut.i_wr_en.value = 0
        await settle(dut)
    assert len(accepted) == CAPACITY, f"accepted {len(accepted)} words, expected {CAPACITY}"
    assert dut.o_full.value == 1, "o_full must be high when full"

    received = []
    await reader(dut, accepted, received, CAPACITY, 1.0)
    await settle(dut)
    assert received == accepted
    assert dut.o_empty.value == 1, "o_empty must be high after draining"
    assert dut.o_full.value == 0, "o_full must be low after draining"


@cocotb.test()
@cocotb.parametrize(clocks=CLOCKS_PS, rates=[(0.5, 0.5), (0.9, 0.3), (0.3, 0.9), (1.0, 1.0)])
async def random_traffic(dut, clocks, rates):
    await start(dut, *clocks)

    count = 1500
    values = [random.randrange(1 << WIDTH) for _ in range(count)]
    accepted, received = [], []
    cocotb.start_soon(writer(dut, values, accepted, rates[0]))
    await reader(dut, accepted, received, count, rates[1])
    assert received == values
    await settle(dut)
    assert dut.o_empty.value == 1, "o_empty must be high after draining"


def test_fifo_async():
    run(
        top="fifo_async",
        sources=["rtl/fifo/fifo_async.sv"],
        parameters={"Depth": DEPTH, "Width": WIDTH},
        module="test_fifo_async",
    )
