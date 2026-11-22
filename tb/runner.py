import os
from pathlib import Path

from cocotb_tools.runner import Verilog, get_runner

ROOT = Path(__file__).resolve().parent.parent

GOWIN_SDRAM = [
    "tb/models/gowin_prim_sim.v",
    "ip/gowin/sdram_controller_hs/sdram_controller_hs.vo",
    "tb/models/MT48LC2M32B2.v",
]


def run(top, sources, module, parameters=None, testcase=None, fail_on=()):
    sim = os.environ.get("SIM", "icarus")
    waves = os.environ.get("WAVES") == "1"
    runner = get_runner(sim)
    build_dir = ROOT / "build" / "cocotb" / f"{top}_{sim}"
    runner.build(
        sources=[Verilog(ROOT / s) for s in sources],
        hdl_toplevel=top,
        parameters=parameters or {},
        build_dir=build_dir,
        build_args=["-g2012"] if sim == "icarus" else ["--timing", "-Wno-fatal"],
        timescale=("1ns", "1ps"),
        waves=waves,
        always=True,
    )
    log = build_dir / "sim.log"
    runner.test(
        hdl_toplevel=top,
        test_module=module,
        testcase=testcase,
        test_dir=Path(__file__).parent,
        build_dir=build_dir,
        results_xml=build_dir / "results.xml",
        log_file=log,
        waves=waves,
    )
    text = log.read_text(errors="ignore")
    for pattern in fail_on:
        hits = [line for line in text.splitlines() if pattern in line]
        assert not hits, f"{len(hits)} '{pattern}' lines in {log}, first: {hits[0].strip()}"
