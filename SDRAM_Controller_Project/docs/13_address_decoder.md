# 13 SDRAM Address Decoder

## Purpose

The address decoder combinationally separates a 24-bit logical SDRAM address into bank, row, and column fields. It decodes only the starting address of a transaction.

## SDRAM Organization

- Four banks: 2 bits
- 8192 rows per bank: 13 bits
- 512 columns per row: 9 bits
- Logical address width: 24 bits

The module uses `HOST_ADDRESS_WIDTH`, `SDRAM_BANK_ADDR_WIDTH`, `SDRAM_ROW_ADDR_WIDTH`, and `SDRAM_COLUMN_ADDR_WIDTH` from `sdram_pkg`.

## Logical Address Format

```text
23             22 21                       9 8                 0
+----------------+--------------------------+-------------------+
|    bank [1:0]  |        row [12:0]         |   column [8:0]    |
+----------------+--------------------------+-------------------+
```

Exact slices:

- `address[23:22]`: bank
- `address[21:9]`: row
- `address[8:0]`: column

Example: `{bank=2'b10, row=13'h0123, column=9'h055}` encodes to `24'h824655`; decoding returns bank `2`, row `0x0123`, column `0x055`.

## Interface

| Signal | Direction | Description |
|---|---|---|
| `address_valid` | input | Indicates that the logical address should be decoded |
| `logical_address` | input | 24-bit `{bank,row,column}` address |
| `decode_valid` | output | Combinational copy of `address_valid` |
| `bank_address` | output | Decoded bank field |
| `row_address` | output | Decoded row field |
| `column_address` | output | Decoded column field |

The decoder is combinational and has no clock, reset, state, counter, or protocol handshake.

When `address_valid` is LOW, `decode_valid` is LOW and all three address outputs are zero. When HIGH, the fields are extracted directly. Every possible field value is within the SDRAM's representable bank/row/column ranges; the decoder adds no alignment or boundary restrictions.

## Four-Beat Transaction Boundary

The host provides a 24-bit starting address and 64-bit payload for four 16-bit beats. This decoder returns only the initial bank, row, and column. It does not split payloads, increment columns, calculate burst wrap, interpret strobes or read/write direction, or define row/bank crossing behavior. Those tasks belong to future transaction-level logic.

## Testbench

`tb/frontend/tb_sdram_address_decoder.sv` uses an independent reference based on the specified bit slices. It verifies:

- Zero, each bank value, row and column boundaries/patterns, and mixed addresses.
- Invalid/valid behavior and deterministic zero outputs when invalid.
- All 16 combinations of four banks, minimum/maximum rows, and minimum/maximum columns.
- Consecutive address changes without a clock.
- 1,000 reproducible xorshift-generated addresses using seed `32'h6D2B79F5`.

The testbench uses immediate self-checks and `$fatal` on the first failure.

## Waveform

The run script writes `sim/waveforms/phase3_address_decoder.vcd`, containing validity, logical address, decode validity, and decoded fields. Open the VCD in GTKWave and add those signals to inspect immediate combinational field updates as the address changes.

## Future Integration

The future transaction engine will supply a request's starting address. The decoded bank and row can feed bank-management/ACTIVATE request logic; the decoded column can feed READ/WRITE request generation. This decoder does not implement those modules or schedule SDRAM commands.
