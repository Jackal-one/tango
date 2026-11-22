import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly, RisingEdge

from runner import GOWIN_SDRAM, run

CLK_FREQ = 54_000_000
CLK_PS = 2 * round(1e12 / CLK_FREQ / 2)
CLK_PER_REFRESH = CLK_FREQ // 64_000
LONGEST_ACCESS = 300


class Sdram:
    def __init__(self, dut):
        self.dut = dut
        self.write_words = []
        self.read_words = []
        self.refreshes = 0
        self.max_refresh_gap = 0
        cocotb.start_soon(self._data())
        cocotb.start_soon(self._refresh())

    async def _data(self):
        while True:
            await FallingEdge(self.dut.i_clk)
            if self.dut.o_data_ready.value == 1:
                self.dut.i_data.value = self.write_words.pop(0)
            if self.dut.o_data_valid.value == 1:
                self.read_words.append(int(self.dut.o_data.value))

    async def _refresh(self):
        gap = 0
        while True:
            await FallingEdge(self.dut.i_clk)
            gap += 1
            if self.dut.o_refresh_cmd.value == 1:
                if self.refreshes:
                    self.max_refresh_gap = max(self.max_refresh_gap, gap)
                self.refreshes += 1
                gap = 0

    async def request(self, we, addr, n):
        dut = self.dut
        await FallingEdge(dut.i_clk)
        dut.i_en.value, dut.i_we.value, dut.i_addr.value, dut.i_burst.value = 1, we, addr, n - 1
        await ReadOnly()
        while dut.o_ack.value == 0:
            await FallingEdge(dut.i_clk)
            await ReadOnly()
        await FallingEdge(dut.i_clk)
        dut.i_en.value = 0
        dut.i_we.value, dut.i_addr.value, dut.i_burst.value = random.getrandbits(1), random.getrandbits(21), random.getrandbits(8)

    async def write(self, addr, words):
        self.write_words = list(words)
        await self.request(1, addr, len(words))
        while self.write_words:
            await RisingEdge(self.dut.i_clk)

    async def read(self, addr, n):
        self.read_words = []
        await self.request(0, addr, n)
        while len(self.read_words) < n:
            await RisingEdge(self.dut.i_clk)
        return self.read_words


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def random_bursts(dut):
    cocotb.start_soon(Clock(dut.i_clk, CLK_PS, unit="ps").start())
    dut.i_en.value = 0
    dut.i_rstn.value = 0
    await ClockCycles(dut.i_clk, 5)
    dut.i_rstn.value = 1
    await RisingEdge(dut.o_init_done)

    sdram = Sdram(dut)
    shadow = {}
    blocks = []
    for _ in range(24):
        n = random.choice([1, 2, 16, 64, 200, 256])
        addr = (random.getrandbits(13) << 8) | random.randrange(0, 257 - n)
        data = [random.getrandbits(32) for _ in range(n)]
        await sdram.write(addr, data)
        shadow.update(zip(range(addr, addr + n), data))
        blocks.append((addr, n))
        assert await sdram.read(addr, n) == data, f"read-back mismatch at {addr:#08x} ({n} words)"

    for addr, n in blocks:
        expected = [shadow[a] for a in range(addr, addr + n)]
        assert await sdram.read(addr, n) == expected, f"final read mismatch at {addr:#08x}"

    assert sdram.refreshes > 0, "no refresh was issued"
    assert sdram.max_refresh_gap <= CLK_PER_REFRESH + LONGEST_ACCESS, f"refresh gap {sdram.max_refresh_gap} cycles"


def test_sdram_ctrl():
    run(top="sdram_ctrl_tb",
        sources=GOWIN_SDRAM + ["rtl/sdram/sdram_ctrl.sv", "tests/tb/sdram_ctrl_tb.sv"],
        parameters={"ClkFreq": CLK_FREQ}, module="test_sdram_ctrl", fail_on=["ERROR"])
