# Phase 7.1 — Interface Verification Report

## Implemented

- New `sdram_datapath_descriptor.sv` one-slot descriptor register.
- `dp_desc_valid && dp_desc_ready` acceptance.
- Stable storage for direction, bank, column, write payload, and write strobe.
- Busy/ready behavior.
- No overwrite while occupied.
- Reset clearing while quiescent.
- Top-level integration of the logical descriptor slot.

## Testbench

`tb/datapath/tb_sdram_datapath_descriptor.sv` checks:

1. Reset/quiescent ready/busy state.
2. Normal WRITE descriptor acceptance.
3. Backpressure while occupied.
4. Stable stored fields.
5. Slot release.
6. Normal READ descriptor acceptance.
7. No second descriptor while busy.
8. Reset release behavior.

## Icarus commands

```powershell
powershell -ExecutionPolicy Bypass -File .\sim\scripts\run_phase7_1_1.ps1
```

```text
iverilog -g2012 -Wall -s tb_sdram_datapath_descriptor \
  -o sim/icarus/phase7_1_1_descriptor.vvp \
  rtl/common/sdram_pkg.sv \
  rtl/datapath/sdram_datapath_descriptor.sv \
  tb/datapath/tb_sdram_datapath_descriptor.sv
vvp sim/icarus/phase7_1_1_descriptor.vvp
```

## Actual results

| Regression | Result | Checks |
|---|---|---:|
| Phase 7.1.1 descriptor unit | PASS | 19 directed checks |
| Phase 7.1.2 cancellation slot unit | PASS | 26 directed checks |
| Phase 7.1.3 column matching unit | PASS | 15 directed checks |
| Phase 7.1.4 completion guard unit | PASS | 8 directed checks |
| Phase 7.1.5 top-level logical integration | PASS | 19 directed checks |
| Phase 7.0 top boundary | PASS | 35 |
| Phase 6.6 full regression | PASS | 1,495 explicit checks |
| Phase 6 scheduler unit | FAIL | First failure at check 152 |
| Phase 6.5 legacy top integration | FAIL | Command valid dropped during backpressure |

The Phase 6 scheduler failure is reproducible in `tb_sdram_command_scheduler.sv`:

```text
FAIL [check 152 at 876000]: host response handshake releases the outstanding request
```

The Phase 6.5 legacy test also fails at command backpressure:

```text
FAIL: command valid dropped during backpressure
```

These legacy failures are reported without claim of baseline preservation. They require separate scheduler/legacy-wrapper investigation. The Phase 7.1.5 implementation itself passes its integrated logical test.

## Limits

Phase 7.1.5 does not prove:

- physical DQ timing;
- final beat handling;
- real READ capture or WRITE serialization;
- tRAS maximum protection.
