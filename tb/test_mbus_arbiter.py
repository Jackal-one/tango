import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly
from runner import run

CLK_PS = 8_548
MASTERS = 2
ADDR_BITS = 18
GNT_LIMIT = 4


def pack(values, bits):
    return sum(v << bits * m for m, v in enumerate(values))


async def reset(dut):
    cocotb.start_soon(Clock(dut.i_clk, CLK_PS, unit="ps").start())
    dut.i_rstn.value = 0
    for sig in (
        "i_m_awvalid",
        "i_m_awaddr",
        "i_m_wvalid",
        "i_m_wdata",
        "i_m_wstrb",
        "i_m_wlast",
        "i_m_arvalid",
        "i_m_araddr",
        "i_s_awready",
        "i_s_wready",
        "i_s_bvalid",
        "i_s_arready",
        "i_s_rvalid",
        "i_s_rdata",
        "i_s_rlast",
    ):
        getattr(dut, sig).value = 0
    await ClockCycles(dut.i_clk, 4)
    dut.i_rstn.value = 1
    await ClockCycles(dut.i_clk, 2)


async def request(dut, ch, m, addr):
    """Master m issues one AR or AW (`ch`); the slave accepts it."""
    await FallingEdge(dut.i_clk)
    getattr(dut, f"i_m_{ch}valid").value = 1 << m
    getattr(dut, f"i_m_{ch}addr").value = addr << ADDR_BITS * m
    getattr(dut, f"i_s_{ch}ready").value = 1
    await ReadOnly()
    while not int(getattr(dut, f"o_m_{ch}ready").value) >> m & 1:
        await FallingEdge(dut.i_clk)
        await ReadOnly()
    await FallingEdge(dut.i_clk)
    getattr(dut, f"i_m_{ch}valid").value = 0
    getattr(dut, f"i_s_{ch}ready").value = 0


@cocotb.test()
async def round_robin(dut):
    await reset(dut)
    await FallingEdge(dut.i_clk)
    dut.i_m_arvalid.value, dut.i_m_araddr.value = 0b01, pack([0x100, 0], ADDR_BITS)
    dut.i_m_awvalid.value, dut.i_m_awaddr.value = 0b10, pack([0, 0x200], ADDR_BITS)
    for _ in range(8):
        await ReadOnly()
        assert (dut.o_s_arvalid.value, dut.o_s_araddr.value, dut.o_s_awvalid.value) == (1, 0x100, 0), (
            "a request on the slave port must hold until accepted"
        )
        await FallingEdge(dut.i_clk)

    dut.i_s_arready.value, dut.i_s_awready.value = 1, 1
    owners = []
    while len(owners) < 4 * GNT_LIMIT:
        await ReadOnly()
        if int(dut.o_m_arready.value) & 1:
            owners.append(0)
        if int(dut.o_m_awready.value) >> 1 & 1:
            owners.append(1)
        await FallingEdge(dut.i_clk)
    assert owners == ([0] * GNT_LIMIT + [1] * GNT_LIMIT) * 2, owners


@cocotb.test()
async def write_ordering(dut):
    """Both masters present AW and W together: W must flow only from the master whose AW is on the slave port."""
    await reset(dut)
    wdata = [[0xA0 + k for k in range(4)], [0xB0 + k for k in range(4)]]
    addr = [0x10, 0x20]
    beat, aw_done, seen = [0, 0], [False, False], []
    dut.i_s_wready.value = 1
    while len(seen) < 8:
        await FallingEdge(dut.i_clk)
        dut.i_m_awvalid.value = sum(1 << m for m in range(MASTERS) if not aw_done[m])
        dut.i_m_awaddr.value = pack(addr, ADDR_BITS)
        dut.i_m_wvalid.value = sum(1 << m for m in range(MASTERS) if beat[m] < 4)
        dut.i_m_wdata.value = pack([wdata[m][min(beat[m], 3)] for m in range(MASTERS)], 64)
        dut.i_m_wlast.value = sum(1 << m for m in range(MASTERS) if beat[m] == 3)
        dut.i_s_awready.value = int(sum(w[2] for w in seen) > sum(aw_done))
        await ReadOnly()
        if dut.o_s_wvalid.value == 1:
            seen.append((int(dut.o_s_awaddr.value), int(dut.o_s_wdata.value), int(dut.o_s_wlast.value)))
        for m in range(MASTERS):
            beat[m] += int(dut.o_m_wready.value) >> m & 1
            aw_done[m] |= bool(int(dut.o_m_awready.value) >> m & 1)
    assert seen == [(addr[m], wdata[m][k], int(k == 3)) for m in range(MASTERS) for k in range(4)], seen


@cocotb.test()
async def id_routing(dut):
    await reset(dut)
    await request(dut, "ar", 0, 0x10)
    await request(dut, "ar", 1, 0x20)
    rvalid = []
    for k in range(8):
        await FallingEdge(dut.i_clk)
        dut.i_s_rvalid.value, dut.i_s_rdata.value, dut.i_s_rlast.value = 1, k, int(k % 4 == 3)
        await ReadOnly()
        rvalid.append(int(dut.o_m_rvalid.value))
    await FallingEdge(dut.i_clk)
    dut.i_s_rvalid.value, dut.i_s_rlast.value = 0, 0
    assert rvalid == [0b01] * 4 + [0b10] * 4, rvalid

    await request(dut, "aw", 1, 0x30)
    await request(dut, "aw", 0, 0x40)
    bvalid = []
    for _ in range(2):
        await FallingEdge(dut.i_clk)
        dut.i_s_bvalid.value = 1
        await ReadOnly()
        bvalid.append(int(dut.o_m_bvalid.value))
    await FallingEdge(dut.i_clk)
    dut.i_s_bvalid.value = 0
    assert bvalid == [0b10, 0b01], bvalid


def test_mbus_arbiter():
    run(
        top="mbus_arbiter",
        sources=["rtl/fifo/fifo_sync.sv", "rtl/bus/mbus_arbiter.sv"],
        module="test_mbus_arbiter",
        parameters={"Masters": MASTERS, "AddrBits": ADDR_BITS, "GntLimit": GNT_LIMIT},
    )
