import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly
from runner import run

SYS_PS = 8_548
MEM_PS = 6_172
ACCEPTANCE = 4

W_BEATS = [
    (0xB0B0B0B0_A0A0A0A0, 0xFF),
    (0xB1B1B1B1_A1A1A1A1, 0x0F),
    (0xB2B2B2B2_A2A2A2A2, 0xF0),
    (0xB3B3B3B3_A3A3A3A3, 0x3C),
]
RD_WORDS = [0xC000_0000 + i for i in range(8)]


async def reset(dut):
    cocotb.start_soon(Clock(dut.i_sys_clk, SYS_PS, unit="ps").start())
    cocotb.start_soon(Clock(dut.i_mem_clk, MEM_PS, unit="ps").start())
    dut.i_sys_rstn.value = 0
    dut.i_mem_rstn.value = 0
    for sig in (
        "i_axi_awvalid",
        "i_axi_awaddr",
        "i_axi_wvalid",
        "i_axi_wdata",
        "i_axi_wstrb",
        "i_axi_wlast",
        "i_axi_bready",
        "i_axi_arvalid",
        "i_axi_araddr",
        "i_axi_rready",
        "i_req_ready",
        "i_wd_ready",
        "i_rd_valid",
        "i_rd_data",
        "i_rd_last",
    ):
        getattr(dut, sig).value = 0
    await ClockCycles(dut.i_sys_clk, 4)
    dut.i_sys_rstn.value = 1
    dut.i_mem_rstn.value = 1
    await ClockCycles(dut.i_sys_clk, 4)


async def req_take(dut):
    """Controller side: takes the next request; returns (we, addr)."""
    await FallingEdge(dut.i_mem_clk)
    while dut.o_req_valid.value == 0:
        await FallingEdge(dut.i_mem_clk)
    we, addr = int(dut.o_req_we.value), int(dut.o_req_addr.value)
    dut.i_req_ready.value = 1
    await FallingEdge(dut.i_mem_clk)
    dut.i_req_ready.value = 0
    return we, addr


async def rd_send(dut, words):
    for i, word in enumerate(words):
        await FallingEdge(dut.i_mem_clk)
        dut.i_rd_valid.value, dut.i_rd_data.value, dut.i_rd_last.value = 1, word, int(i == len(words) - 1)
    await FallingEdge(dut.i_mem_clk)
    dut.i_rd_valid.value, dut.i_rd_last.value = 0, 0


async def r_recv(dut, n):
    dut.i_axi_rready.value = 1
    beats = []
    while len(beats) < n:
        await FallingEdge(dut.i_sys_clk)
        if dut.o_axi_rvalid.value == 1:
            beats.append((int(dut.o_axi_rdata.value), int(dut.o_axi_rlast.value)))
    return beats


@cocotb.test()
async def write_burst(dut):
    await reset(dut)
    dut.i_axi_awvalid.value, dut.i_axi_awaddr.value = 1, 0x123
    awready = []
    for k, (data, strb) in enumerate(W_BEATS):
        await FallingEdge(dut.i_sys_clk)
        dut.i_axi_wvalid.value, dut.i_axi_wdata.value, dut.i_axi_wstrb.value = 1, data, strb
        dut.i_axi_wlast.value = int(k == 3)
        await ReadOnly()
        assert dut.o_axi_wready.value == 1
        awready.append(int(dut.o_axi_awready.value))
    assert awready == [0, 0, 0, 0], f"awready before wlast: {awready}"
    await FallingEdge(dut.i_sys_clk)
    dut.i_axi_wvalid.value, dut.i_axi_wlast.value = 0, 0
    await ReadOnly()
    while dut.o_axi_awready.value == 0:
        await FallingEdge(dut.i_sys_clk)
        await ReadOnly()
    await FallingEdge(dut.i_sys_clk)
    dut.i_axi_awvalid.value = 0

    assert await req_take(dut) == (1, 0x123 << 3)
    await ClockCycles(dut.i_mem_clk, 20)
    assert dut.o_axi_bvalid.value == 0, "B before the controller took the beats"

    beats = []
    await FallingEdge(dut.i_mem_clk)
    dut.i_wd_ready.value = 1
    for _ in range(8):
        beats.append((int(dut.o_wd_data.value), int(dut.o_wd_be.value)))
        await FallingEdge(dut.i_mem_clk)
    dut.i_wd_ready.value = 0
    expected = [(data >> 32 * h & 0xFFFF_FFFF, strb >> 4 * h & 0xF) for data, strb in W_BEATS for h in (0, 1)]
    assert beats == expected, [(hex(d), hex(b)) for d, b in beats]

    await ClockCycles(dut.i_sys_clk, 10)
    assert dut.o_axi_bvalid.value == 1, "no B after the last beat"


@cocotb.test()
async def read_burst(dut):
    await reset(dut)
    beats = cocotb.start_soon(r_recv(dut, 4))
    await FallingEdge(dut.i_sys_clk)
    dut.i_axi_arvalid.value, dut.i_axi_araddr.value = 1, 0x45
    await ReadOnly()
    while dut.o_axi_arready.value == 0:
        await FallingEdge(dut.i_sys_clk)
        await ReadOnly()
    await FallingEdge(dut.i_sys_clk)
    dut.i_axi_arvalid.value = 0

    assert await req_take(dut) == (0, 0x45 << 3)
    await rd_send(dut, RD_WORDS)
    assert await beats == [(RD_WORDS[2 * k + 1] << 32 | RD_WORDS[2 * k], int(k == 3)) for k in range(4)]


@cocotb.test()
async def read_acceptance(dut):
    await reset(dut)
    accepted = []

    async def ar_hold():
        await FallingEdge(dut.i_sys_clk)
        dut.i_axi_arvalid.value = 1
        while True:
            await ReadOnly()
            accepted.append(int(dut.o_axi_arready.value))
            await FallingEdge(dut.i_sys_clk)

    cocotb.start_soon(ar_hold())
    await ClockCycles(dut.i_sys_clk, 100)
    assert sum(accepted) == ACCEPTANCE, f"{sum(accepted)} reads accepted with no R"

    beats = cocotb.start_soon(r_recv(dut, 4))
    await req_take(dut)
    await rd_send(dut, RD_WORDS)
    await beats
    await ClockCycles(dut.i_sys_clk, 20)
    assert sum(accepted) == ACCEPTANCE + 1, f"{sum(accepted)} reads accepted after one rlast"


def test_axi_sdram():
    run(top="axi_sdram", sources=["rtl/fifo/fifo_async.sv", "rtl/sdram/axi_sdram.sv"], module="test_axi_sdram")
