import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, Timer
from runner import run

CLK_FREQ = 117_000_000
BAUD = 3_000_000
CLK_PS = 8_548
BIT_PS = round(1e12 / BAUD)
FRAME_CYCLES = 2_000


async def reset(dut):
    cocotb.start_soon(Clock(dut.i_clk, CLK_PS, unit="ps").start())
    dut.i_rstn.value = 0
    dut.i_uart_rx.value = 1
    for sig in ("awready", "wready", "bvalid", "arready", "rvalid", "rdata", "rlast"):
        getattr(dut, f"i_m_axi_{sig}").value = 0
    await ClockCycles(dut.i_clk, 4)
    dut.i_rstn.value = 1
    await ClockCycles(dut.i_clk, 4)


async def uart_send(dut, data, bit_ps=BIT_PS):
    for byte in data:
        for bit in [0, *((byte >> i) & 1 for i in range(8)), 1]:
            dut.i_uart_rx.value = bit
            await Timer(bit_ps, unit="ps")


async def uart_recv(dut, n):
    data = bytearray()
    for _ in range(n):
        await FallingEdge(dut.o_uart_tx)
        await Timer(BIT_PS * 3 // 2, unit="ps")
        byte = 0
        for i in range(8):
            byte |= int(dut.o_uart_tx.value) << i
            await Timer(BIT_PS, unit="ps")
        data.append(byte)
    return bytes(data)


async def w_burst(dut):
    """Slave side of one write without B: takes the W burst, then the AW; returns (awaddr, [(wdata, wstrb, wlast)])."""
    dut.i_m_axi_wready.value = 1
    beats = []
    while len(beats) < 4:
        await FallingEdge(dut.i_clk)
        if dut.o_m_axi_wvalid.value == 1:
            beats.append((int(dut.o_m_axi_wdata.value), int(dut.o_m_axi_wstrb.value), int(dut.o_m_axi_wlast.value)))
    await FallingEdge(dut.i_clk)
    dut.i_m_axi_wready.value = 0
    assert dut.o_m_axi_awvalid.value == 1
    awaddr = int(dut.o_m_axi_awaddr.value)
    dut.i_m_axi_awready.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_m_axi_awready.value = 0
    return awaddr, beats


async def b_resp(dut):
    await FallingEdge(dut.i_clk)
    dut.i_m_axi_bvalid.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_m_axi_bvalid.value = 0


async def r_burst(dut, beats):
    """Slave side of one read: takes the AR, returns the R burst; returns araddr."""
    await FallingEdge(dut.i_clk)
    while dut.o_m_axi_arvalid.value == 0:
        await FallingEdge(dut.i_clk)
    araddr = int(dut.o_m_axi_araddr.value)
    dut.i_m_axi_arready.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_m_axi_arready.value = 0
    for k, data in enumerate(beats):
        dut.i_m_axi_rvalid.value, dut.i_m_axi_rdata.value, dut.i_m_axi_rlast.value = 1, data, int(k == 3)
        await FallingEdge(dut.i_clk)
    dut.i_m_axi_rvalid.value, dut.i_m_axi_rlast.value = 0, 0
    return araddr


R_BEATS = [0xA0A1A2A3_B0B1B2B3, 0xC0C1C2C3_D0D1D2D3, 0xE0E1E2E3_F0F1F2F3, 0x10111213_20212223]
READ = bytes([0x02, 0x01, 0x00, 0x00, 0x01, 0x01])
REPLY = bytes.fromhex("A0A1A2A3D0D1D2D3")


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def write(dut):
    await reset(dut)
    cocotb.start_soon(
        uart_send(
            dut, bytes([0x07, 0x01, 0x01, 0x00, 0x20, 0x01, 0x01, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88])
        )
    )

    awaddr, beats = await w_burst(dut)
    assert awaddr == 0x20, f"awaddr {awaddr:#x}: word 0x200101 must wrap to 0x101"
    assert beats == [
        (0x11223344_11223344, 0xF0, 0),
        (0x11223344_11223344, 0x00, 0),
        (0x11223344_11223344, 0x00, 0),
        (0x11223344_11223344, 0x00, 1),
    ], beats

    await ClockCycles(dut.i_clk, FRAME_CYCLES)
    assert dut.o_m_axi_awvalid.value == 0 and dut.o_m_axi_wvalid.value == 0, "next word issued before B"
    await b_resp(dut)

    awaddr, beats = await w_burst(dut)
    assert awaddr == 0x20, f"awaddr {awaddr:#x}"
    assert beats == [
        (0x55667788_55667788, 0x00, 0),
        (0x55667788_55667788, 0x0F, 0),
        (0x55667788_55667788, 0x00, 0),
        (0x55667788_55667788, 0x00, 1),
    ], beats
    await b_resp(dut)


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def read(dut):
    await reset(dut)
    reply = cocotb.start_soon(uart_recv(dut, len(REPLY)))
    cocotb.start_soon(uart_send(dut, READ))
    assert await r_burst(dut, R_BEATS) == 0x20
    assert await r_burst(dut, R_BEATS) == 0x20
    assert await reply == REPLY, (await reply).hex()


@cocotb.test(timeout_time=2, timeout_unit="ms")
@cocotb.parametrize(error=[-0.03, 0.03])
async def baud_error(dut, error):
    await reset(dut)
    reply = cocotb.start_soon(uart_recv(dut, len(REPLY)))
    cocotb.start_soon(uart_send(dut, READ, round(BIT_PS * (1 + error))))
    await r_burst(dut, R_BEATS)
    await r_burst(dut, R_BEATS)
    assert await reply == REPLY, (await reply).hex()


def test_host():
    run(
        top="host",
        sources=[
            "rtl/fifo/fifo_sync.sv",
            "rtl/uart/uart_rx.v",
            "rtl/uart/uart_tx.v",
            "rtl/host/host_uart.sv",
            "rtl/host/host_frame.sv",
            "rtl/host/host_m_axi.sv",
            "rtl/host/host.sv",
        ],
        module="test_host",
        parameters={"ClkFreq": CLK_FREQ, "BaudRate": BAUD, "AddrBits": 21},
    )
