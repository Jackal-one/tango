import random
import sys

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, Timer

from runner import GOWIN_SDRAM, ROOT, run

sys.path.insert(0, str(ROOT / "tools"))
import tango

BOARD_CLK_PS = 2 * round(1e12 / 27_000_000 / 2)
BIT_PS = round(1e12 / 3_000_000)


class Uart:
    def __init__(self, rx, tx):
        self.rx, self.tx = rx, tx
        self.rx.value = 1
        self.received = bytearray()
        cocotb.start_soon(self._receive())

    async def send(self, data: bytes):
        for byte in data:
            for bit in [0] + [(byte >> i) & 1 for i in range(8)] + [1]:
                self.rx.value = bit
                await Timer(BIT_PS, unit="ps")

    async def _receive(self):
        while True:
            await FallingEdge(self.tx)
            await Timer(BIT_PS * 3 // 2, unit="ps")
            byte = 0
            for i in range(8):
                byte |= int(self.tx.value) << i
                await Timer(BIT_PS, unit="ps")
            self.received.append(byte)

    async def words(self, n):
        while len(self.received) < 4 * n:
            await Timer(BIT_PS, unit="ps")
        data, self.received = self.received[: 4 * n], self.received[4 * n :]
        return tango.unpack_words(bytes(data))


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def host_path(dut):
    cocotb.start_soon(Clock(dut.i_clk, BOARD_CLK_PS, unit="ps").start())
    uart = Uart(dut.i_uart_rx, dut.o_uart_tx)
    dut.i_rst.value = 1
    await ClockCycles(dut.i_clk, 10)
    dut.i_rst.value = 0
    while dut.o_led_0.value == 1:
        await ClockCycles(dut.i_clk, 1000)

    await uart.send(tango.pack_read(0x8000_0000, 2))
    assert await uart.words(2) == [0, 0], "unmapped addresses must read as 0"

    data = [random.getrandbits(32) for _ in range(20)]
    base = 0x1FFE00
    await uart.send(bytes([0x07]) + tango.pack_write(base, data[:12]) + tango.pack_write(base + 12, data[12:]))

    frames = [(base, 8), (base + 8, 8), (base + 16, 4)]
    await uart.send(b"".join(tango.pack_read(a, n) for a, n in frames))
    got = await uart.words(20)
    bad = [i for i, (g, d) in enumerate(zip(got, data)) if g != d]
    assert not bad, f"{len(bad)} words differ, first at {base + bad[0]:#08x}: got {got[bad[0]]:#010x}, expected {data[bad[0]]:#010x}"


def test_top():
    run(top="top_tb",
        sources=GOWIN_SDRAM + [
            "ip/gowin/rpll_54mhz/gowin_rpll_54Mhz.v",
            "rtl/common/reset_sync.sv",
            "rtl/fifo/fifo.v",
            "rtl/uart/uart_rx.v",
            "rtl/uart/uart_tx.v",
            "rtl/host/uart_wb_bridge.sv",
            "rtl/host/wb_bus.sv",
            "rtl/sdram/sdram_ctrl.sv",
            "rtl/sdram/wb_sdram.sv",
            "rtl/video/video_signal_gen.v",
            "boards/tang-nano-20k/top.sv",
            "tests/tb/top_tb.sv",
        ],
        module="test_top", fail_on=["ERROR"])
