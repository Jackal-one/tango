import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, Timer
from runner import run

DEPTH = 8
WIDTH = 16
CAPACITY = DEPTH + 1


@cocotb.test()
@cocotb.parametrize(clocks=[(6_172, 37_036), (37_036, 6_172)])
async def full_empty(dut, clocks):
    wr_ps, rd_ps = clocks
    settle = 8 * max(wr_ps, rd_ps)
    cocotb.start_soon(Clock(dut.i_wr_clk, wr_ps, unit="ps").start())
    cocotb.start_soon(Clock(dut.i_rd_clk, rd_ps, unit="ps").start())
    dut.i_wr_rstn.value, dut.i_rd_rstn.value = 0, 0
    dut.i_wr_en.value, dut.i_wr_data.value, dut.i_rd_en.value = 0, 0, 0
    await Timer(settle, unit="ps")
    dut.i_wr_rstn.value, dut.i_rd_rstn.value = 1, 1
    await Timer(settle, unit="ps")
    assert (dut.o_empty.value, dut.o_full.value) == (1, 0), "after reset: empty, not full"

    data = [0x1000 + i for i in range(CAPACITY + 1)]
    for value in data:
        await FallingEdge(dut.i_wr_clk)
        dut.i_wr_en.value, dut.i_wr_data.value = 1, value
        await FallingEdge(dut.i_wr_clk)
        dut.i_wr_en.value = 0
        await Timer(settle, unit="ps")
    assert dut.o_full.value == 1, f"not full after {len(data)} writes"

    received = []
    while len(received) < CAPACITY:
        await FallingEdge(dut.i_rd_clk)
        dut.i_rd_en.value = 1
        if dut.o_empty.value == 0:
            received.append(int(dut.o_rd_data.value))
    await FallingEdge(dut.i_rd_clk)
    dut.i_rd_en.value = 0
    await Timer(settle, unit="ps")
    assert received == data[:CAPACITY], [hex(v) for v in received]
    assert (dut.o_empty.value, dut.o_full.value) == (1, 0), "after draining: empty, not full"


def test_fifo_async():
    run(
        top="fifo_async",
        sources=["rtl/fifo/fifo_async.sv"],
        module="test_fifo_async",
        parameters={"Depth": DEPTH, "Width": WIDTH},
    )
