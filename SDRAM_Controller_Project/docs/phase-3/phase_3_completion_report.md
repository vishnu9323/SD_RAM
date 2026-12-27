# PHASE 3 COMPLETION REPORT

## Status

- Decoder implementation: PASS
- Compilation: PASS
- Simulation: PASS
- Directed tests: PASS
- Boundary tests: PASS
- Random tests: PASS
- Waveform generation: PASS

## Files Created

- `rtl/frontend/sdram_address_decoder.sv`
- `tb/frontend/tb_sdram_address_decoder.sv`
- `sim/scripts/run_phase3.ps1`
- `docs/13_address_decoder.md`
- `docs/phase_3_completion_report.md`

## Address Mapping

Logical address: `{bank[1:0], row[12:0], column[8:0]}`.

- `address[23:22]`: bank
- `address[21:9]`: row
- `address[8:0]`: column

`HOST_ADDRESS_WIDTH` and the field widths are imported from `sdram_pkg`.

## Decoder Interface

- Inputs: `address_valid`, `logical_address`
- Outputs: `decode_valid`, `bank_address`, `row_address`, `column_address`
- `decode_valid` follows `address_valid`.
- Outputs are zero when `address_valid` is LOW.

## Verification Plan

The testbench includes directed address tests, all bank/field boundaries, 16 boundary combinations, back-to-back changes, validity behavior, and 1,000 fixed-seed pseudorandom addresses. These tests were executed using `sim/scripts/run_phase3.ps1`; measured results are recorded below.

## Actual Results

Simulator: Icarus Verilog 12.0

- Compile exit status: `0`
- Simulation exit status: `0`
- Self-check total: 1,042
- Random addresses: 1,000, fixed xorshift seed `32'h6D2B79F5`
- Boundary combinations: 16
- Failures: 0

Simulation output:

```text
PASS: SDRAM address decoder tests completed (1042 checks)
```

Compiler log: `sim/logs/phase3_compile.log` (no diagnostics).
Simulation log: `sim/logs/phase3_simulation.log`.
Waveform: `sim/waveforms/phase3_address_decoder.vcd` (232,750 bytes).

No inferred storage is used; the decoder outputs are continuous combinational assignments.

## Known Limitations

- The decoder performs starting-address field extraction only.
- Burst progression, alignment policy, and boundary handling remain out of scope.
- No bank manager or transaction engine is implemented.
