import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

from runner import run

DEPTH = 8


async def reset(dut):
    dut.i_rst_n.value = 0
    dut.i_wr.value = 0
    dut.i_rd.value = 0
    dut.i_data.value = 0
    await ClockCycles(dut.i_clk, 3)
    dut.i_rst_n.value = 1
    await RisingEdge(dut.i_clk)


@cocotb.test()
async def fill_and_drain(dut):
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    await reset(dut)
    assert dut.o_empty.value == 1, "FIFO must be empty after reset"

    data = [random.randrange(256) for _ in range(DEPTH)]
    for value in data:
        await FallingEdge(dut.i_clk)
        dut.i_wr.value = 1
        dut.i_data.value = value
    await FallingEdge(dut.i_clk)
    dut.i_wr.value = 0
    assert dut.o_full.value == 1, f"FIFO must be full after {DEPTH} writes"

    for expected in data:
        dut.i_rd.value = 1
        await FallingEdge(dut.i_clk)
        dut.i_rd.value = 0
        assert dut.o_data.value == expected, f"read {int(dut.o_data.value):#x}, expected {expected:#x}"
    assert dut.o_empty.value == 1, "FIFO must be empty after reading everything"


@cocotb.test()
async def random_traffic(dut):
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    await reset(dut)

    model = deque()
    for _ in range(2000):
        await FallingEdge(dut.i_clk)
        if dut.i_rd.value == 1 and model:
            expected = model.popleft()
            assert dut.o_data.value == expected, f"read {int(dut.o_data.value):#x}, expected {expected:#x}"

        assert dut.o_empty.value == (len(model) == 0)
        assert dut.o_full.value == (len(model) == DEPTH)

        write = random.random() < 0.5 and len(model) < DEPTH
        read = random.random() < 0.5 and len(model) > 0
        value = random.randrange(256)
        dut.i_wr.value = int(write)
        dut.i_rd.value = int(read)
        dut.i_data.value = value
        if write:
            model.append(value)


def test_fifo():
    run(top="fifo", sources=["rtl/fifo/fifo.v"], parameters={"Depth": DEPTH, "Width": 8}, module="test_fifo")
