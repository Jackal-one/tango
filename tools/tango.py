import argparse
import os
import random
import sys
import time

CMD_WRITE = 0x01
CMD_READ = 0x02
MAX_WORDS = 256
READS_IN_FLIGHT = 3
SDRAM_WORDS = 1 << 21


def pack_header(cmd: int, addr: int, n: int) -> bytes:
    if not 1 <= n <= MAX_WORDS:
        raise ValueError(f"frame length must be 1..{MAX_WORDS} words, got {n}")
    return bytes([cmd, n - 1]) + (addr & 0xFFFF_FFFF).to_bytes(4, "big")


def pack_words(words: list[int]) -> bytes:
    return b"".join((w & 0xFFFF_FFFF).to_bytes(4, "big") for w in words)


def unpack_words(data: bytes) -> list[int]:
    return [int.from_bytes(data[i : i + 4], "big") for i in range(0, len(data), 4)]


def pack_write(addr: int, words: list[int]) -> bytes:
    return pack_header(CMD_WRITE, addr, len(words)) + pack_words(words)


def pack_read(addr: int, n: int) -> bytes:
    return pack_header(CMD_READ, addr, n)


class Board:
    def __init__(self, port: str, baud: int):
        import serial

        self.baud = baud
        self.port = serial.Serial(port, baud, timeout=1.0)
        self.port.reset_input_buffer()

    def close(self) -> None:
        self.port.close()

    def write(self, addr: int, words: list[int]) -> None:
        for i in range(0, len(words), MAX_WORDS):
            self.port.write(pack_write(addr + i, words[i : i + MAX_WORDS]))
        self.port.flush()

    def read(self, addr: int, n: int) -> list[int]:
        frames = [(addr + i, min(MAX_WORDS, n - i)) for i in range(0, n, MAX_WORDS)]
        out: list[int] = []
        sent = 0
        for k, (start, count) in enumerate(frames):
            while sent < len(frames) and sent < k + READS_IN_FLIGHT:
                self.port.write(pack_read(*frames[sent]))
                sent += 1
            self.port.flush()
            expected = 4 * count
            self.port.timeout = 1.0 + expected * 10 / self.baud * 2
            data = self.port.read(expected)
            if len(data) != expected:
                raise TimeoutError(f"read at 0x{start:08x}: expected {expected} bytes, got {len(data)}")
            out += unpack_words(data)
        return out


def pattern_words(pattern: str, start: int, count: int, seed: int) -> list[int]:
    if pattern == "address":
        return [(start + i) & 0xFFFF_FFFF for i in range(count)]
    if pattern == "inverse":
        return [~(start + i) & 0xFFFF_FFFF for i in range(count)]
    rng = random.Random(seed)
    return [rng.getrandbits(32) for _ in range(count)]


def memtest(board: Board, start: int, count: int, pattern: str, seed: int, chunk: int) -> int:
    expected = pattern_words(pattern, start, count, seed)
    t0 = time.monotonic()
    for i in range(0, count, chunk):
        board.write(start + i, expected[i : i + chunk])
        print(f"\rwrite {i + min(chunk, count - i):>8}/{count}", end="", flush=True)
    print()
    errors = 0
    for i in range(0, count, chunk):
        got = board.read(start + i, min(chunk, count - i))
        for j, word in enumerate(got):
            if word != expected[i + j]:
                errors += 1
                if errors <= 10:
                    print(f"\nmismatch at 0x{start + i + j:08x}: got 0x{word:08x} expected 0x{expected[i + j]:08x}")
        print(f"\rread  {i + len(got):>8}/{count}  errors {errors}", end="", flush=True)
    print()
    print(f"{pattern}: {count} words, {errors} errors, {time.monotonic() - t0:.1f} s")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Talk to the tango FPGA over the debug UART protocol (docs/debug-protocol.md).")
    parser.add_argument("--port", default=os.environ.get("TANGO_PORT", "/dev/ttyUSB1"), help="serial port (env TANGO_PORT)")
    parser.add_argument("--baud", type=int, default=3_000_000)
    sub = parser.add_subparsers(dest="command", required=True)

    p_read = sub.add_parser("read", help="read words")
    p_read.add_argument("addr", type=lambda s: int(s, 0), help="word address")
    p_read.add_argument("count", type=int, nargs="?", default=1)

    p_write = sub.add_parser("write", help="write words")
    p_write.add_argument("addr", type=lambda s: int(s, 0), help="word address")
    p_write.add_argument("words", type=lambda s: int(s, 0), nargs="+")

    p_mem = sub.add_parser("memtest", help="write a pattern, read it back, compare")
    p_mem.add_argument("--start", type=lambda s: int(s, 0), default=0)
    p_mem.add_argument("--words", type=lambda s: int(s, 0), default=SDRAM_WORDS)
    p_mem.add_argument("--pattern", choices=["address", "inverse", "random", "all"], default="all")
    p_mem.add_argument("--seed", type=int, default=1)
    p_mem.add_argument("--chunk", type=int, default=4096, help="words per write/read pass")

    args = parser.parse_args()
    board = Board(args.port, args.baud)
    try:
        if args.command == "read":
            for i, word in enumerate(board.read(args.addr, args.count)):
                print(f"0x{args.addr + i:08x}: 0x{word:08x}")
            return 0
        if args.command == "write":
            board.write(args.addr, args.words)
            return 0
        patterns = ["address", "inverse", "random"] if args.pattern == "all" else [args.pattern]
        failed = sum(memtest(board, args.start, args.words, p, args.seed, args.chunk) for p in patterns)
        return 1 if failed else 0
    finally:
        board.close()


if __name__ == "__main__":
    sys.exit(main())
