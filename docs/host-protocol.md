# Host protocol

`rtl/host/host_frame.sv` (FPGA) and `tools/tango.py` (host) both implement this contract. Any change to it starts here.

## Link

UART, 3 Mbaud, 8 data bits, no parity, 1 stop bit.

## Frame (host → FPGA)

| Byte | Field | Value |
|---|---|---|
| 0 | command | `0x01` write, `0x02` read; other values are ignored |
| 1 | length | words − 1 (`0x00` = 1 word … `0xFF` = 256 words) |
| 2-5 | address | 32-bit word address, most significant byte first |
| 6… | data | write only: length + 1 words, 4 bytes each, most significant byte first |

The address increments by one for each word.

## Reply (FPGA → host)

- **read:** length + 1 words, 4 bytes each, most significant byte first
- **write:** none

## Rules

- Frames are processed in order.
- While a read reply is being sent, at most 16 more bytes may be in flight: up to 3 read frames outstanding, and no write frame until all read replies have arrived.
- There is no timeout. After an incomplete frame, reset the FPGA.

## Address map

| Word address | Target |
|---|---|
| `0x0000_0000` – `0x001F_FFFF` | SDRAM, 8 MB, `{row[20:10], bank[9:8], column[7:0]}` |

Higher address bits are ignored: word addresses wrap at `0x0020_0000`.

## Example

Read 4 words at `0x100`: `02 03 00 00 01 00`

Write `0xDEADBEEF` at `0x10`: `01 00 00 00 00 10 DE AD BE EF`
