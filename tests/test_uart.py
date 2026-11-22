import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer

from runner import run

CLK_FREQ = 27_000_000
BAUD = 3_000_000
CLK_PS = 2 * round(1e12 / CLK_FREQ / 2)
BIT_PS = round(1e12 / BAUD)


async def start(dut, clk, rst_n):
    cocotb.start_soon(Clock(clk, CLK_PS, unit="ps").start())
    rst_n.value = 0
    await ClockCycles(clk, 3)
    rst_n.value = 1
    await ClockCycles(clk, 3)


async def host_send(line, byte, bit_ps):
    for bit in [0] + [(byte >> i) & 1 for i in range(8)] + [1]:
        line.value = bit
        await Timer(bit_ps, unit="ps")


async def host_receive(line, bit_ps):
    await FallingEdge(line)
    await Timer(bit_ps * 3 // 2, unit="ps")
    value = 0
    for i in range(8):
        value |= int(line.value) << i
        await Timer(bit_ps, unit="ps")
    assert line.value == 1, "missing stop bit"
    return value


@cocotb.test()
async def rx_tolerates_host_baud_error(dut):
    dut.i_rx.value = 1
    await start(dut, dut.i_clk, dut.i_rst_n)

    received = []

    async def monitor():
        while True:
            await RisingEdge(dut.i_clk)
            if dut.o_rx_valid.value == 1:
                received.append(int(dut.o_rx_byte.value))

    cocotb.start_soon(monitor())

    for error_pct in (-4, -2, 0, 2, 3):
        bit_ps = round(BIT_PS * (1 + error_pct / 100))
        sent = [random.randrange(256) for _ in range(64)]
        received.clear()
        for byte in sent:
            await host_send(dut.i_rx, byte, bit_ps)
        await ClockCycles(dut.i_clk, 20)
        assert received == sent, f"host baud error {error_pct:+}%: received {len(received)} bytes, {sum(a != b for a, b in zip(received, sent))} wrong"


@cocotb.test()
async def tx_back_to_back(dut):
    dut.tx_enable.value = 0
    dut.tx_data.value = 0
    await start(dut, dut.clk, dut.reset_n)

    sent = [random.randrange(256) for _ in range(64)]

    async def transmit():
        for byte in sent:
            await FallingEdge(dut.clk)
            while dut.tx_busy.value == 1:
                await FallingEdge(dut.clk)
            dut.tx_data.value = byte
            dut.tx_enable.value = 1
            await FallingEdge(dut.clk)
            dut.tx_enable.value = 0

    cocotb.start_soon(transmit())
    received = [await host_receive(dut.tx, BIT_PS) for _ in sent]
    assert received == sent


def test_uart_rx():
    run(top="uart_rx", sources=["rtl/uart/uart_rx.v"], parameters={"ClkFreq": CLK_FREQ, "BaudRate": BAUD},
        module="test_uart", testcase="rx_tolerates_host_baud_error")


def test_uart_tx():
    run(top="uart_tx", sources=["rtl/uart/uart_tx.v"], parameters={"ClkFreq": CLK_FREQ, "BaudRate": BAUD},
        module="test_uart", testcase="tx_back_to_back")
