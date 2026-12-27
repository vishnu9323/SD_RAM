# Phase 7.3 — READ Datapath Verification Report

## Status

The existing Phase 7.2 shared datapath already implemented READ capture.
Phase 7.3 adds a dedicated self-checking standalone READ testbench and runner;
no RTL, interface, scheduler, top-level response logic, or timing constant was
changed. Results below are functional RTL verification, not electrical
timing closure.

## New focused test

Runner:

```powershell
.\sim\scripts\run_phase7_3_read_datapath.ps1
```

`tb_phase7_3_read_datapath.sv` instantiates the actual descriptor storage and
shared `sdram_datapath`. Its pin-side SDRAM model observes a valid READ
`dp_column_fire`, waits two clocks, drives the four words, and releases the
resolved DQ bus after beat 3.

Coverage includes:

- Six 64-bit patterns: all-zero, all-one, repeated `AAAA`, repeated `5555`,
  four distinct words, and seeded deterministic pseudo-random words.
- Backpressure after descriptor acceptance: no model start, no completion,
  no DQ drive, and the prior result remains stable until the READ command is
  accepted.
- A fire with no descriptor does not start a READ.
- A duplicate fire during each active READ is observed by the model but does
  not restart the engine or change the scheduled capture edges.
- No capture at `n+1`; captures at `n+2..n+5` go to the corresponding
  low-first 16-bit slices.
- Completion stays low until beat 3, then is sampled once; result remains
  stable through `n+6`.
- Controller DQ OE remains low, model data is known at every capture edge,
  READ DQM remains `2'b00`, and the bus returns to Z after the burst.
- The four-state predicate rejects both X and Z.

| Test | Result | Failures |
|---|---:|---:|
| Phase 7.3 standalone READ datapath | PASS — 192 checks | 0 |

## Preserved Phase 7.2 regressions

| Test | Result | Failures |
|---|---:|---:|
| Phase 7.2.2 WRITE serializer | PASS — 191 checks | 0 |
| Phase 7.2.3 original READ capture | PASS — 36 checks | 0 |
| Phase 7.2.4 event integration | PASS — 809 checks | 0 |
| Phase 7.2.5/7.2.6 bounded-model top integration | PASS — 757 checks | 0 |

The top integration sequence includes WRITE followed by READ and a later
READ-to-WRITE-to-READ path across same and different banks. It continues to
pass with the Phase 7.3 verification-only additions. The Phase 6.6, Phase 7.0,
and Phase 7.1.5 regressions were not rerun in this verification pass because
no scheduler, top, or host response RTL changed.

No waveform was generated or inspected by the new Phase 7.3 runner. `git diff
--check` passed.

## Limits

- The testbench fails if X/Z reaches any required sample edge and unit-checks
  the four-state predicate. It does not force an invalid beat through the
  datapath: the current hardware interface has no separate DQ-valid signal or
  synthesizable physical X/Z detector, and `dp_error` remains tied low at the
  top level.
- The bounded SDRAM model used by existing top integration is not a complete
  Micron device or timing model.
- The exact capture edge follows the approved contract and Micron Rev. W
  Figure 20 p.50. `tAC(CL2) <= 6 ns`, `tOH >= 3 ns`, and the 10 ns minimum
  CL2 clock period do not establish FPGA/board setup/hold closure.
- Refresh/maintenance preemption while a descriptor is armed before
  `dp_column_fire` remains a separate integration gap.
- No Phase 5 timing value, tRAS(max) behavior, host response semantics, or
  electrical sign-off was changed or claimed.
