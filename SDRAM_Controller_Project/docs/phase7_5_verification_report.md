# Phase 7.5 — Complete Top-Level Verification Report

## Status

Phase 7.5 extends the existing physical top-level integration testbench with
an independent host-memory scoreboard and deterministic randomized traffic.
No RTL, interface width, host protocol, timing constant, or response protocol
was changed.

## Added/Extended Coverage

The existing `tb_phase7_2_top_integration.sv` now also verifies:

- Independent four-bank, 16-row, 32-column expected-memory state.
- Active-high byte-mask write updates.
- Read-after-write comparison for fixed and randomized transactions.
- Fully masked, full, partial, and alternating mask patterns.
- Randomized banks, bounded model rows, aligned columns, payloads, and
  operation directions.
- Unaligned READ and WRITE error responses.
- Exactly one error response for each unaligned request.
- No DQ/model protocol error after randomized masked writes.

The seed is fixed deterministically for reproducible results.

## Phase 7.5 Run

```powershell
.\sim\scripts\run_phase7_5_top_integration.ps1
```

No VCD or GTKWave artifact is used.

## Actual Result

| Test | Result |
|---|---|
| Phase 7.5 complete top-level integration | PASS — 906 checks |
| Randomized WRITE operations | 8 |
| Randomized READ operations | 16 |
| Unaligned error responses | 2 |
| Model protocol/data mismatch failures | 0 |

The run prints:

```text
PASS: Phase 7.5 complete top-level integration completed: 906 checks, 8 randomized writes, 16 randomized reads, 2 unaligned errors
```

## Preserved Existing Coverage

The same simulation retains the previous bounded top coverage:

- SDRAM initialization and BL4/CL2 mode register.
- DQ idle release.
- Two fixed partial/full-mask WRITE and READ sequences.
- Cross-bank traffic.
- Stalled READ response with physical refresh.
- WRITE response zero-data semantics.
- Exactly-once response consumption.
- Burst completion and final-WRITE accounting counters.

The old Phase 7.2.6 pass line remains present, reporting 906 checks after the
Phase 7.5 additions. The result is therefore not a claim that the original
759-check result remained unchanged; it is the extended top-level result.

## Related Phase 7 Results

| Regression | Result |
|---|---|
| Phase 7.1.4 completion guard | PASS — 8 checks |
| Phase 7.1.5 top logical integration | PASS — 32 checks |
| Phase 7.2.1 DQ interface | PASS — 13 checks |
| Phase 7.2.2 WRITE serializer | PASS — 191 checks |
| Phase 7.2.3 READ capture | PASS — 36 checks |
| Phase 7.2.4 event integration | PASS — 809 checks |
| Phase 7.3 standalone READ | PASS — 192 checks |
| Phase 7.4 host response | PASS — 326 checks |

## RTL Quality and Tool Availability

- Icarus and VVP are available and used.
- Verilator and Yosys are unavailable.
- FPGA synthesis and board-level static timing are unavailable and not claimed.
- `git diff --check` passed for the implementation/documentation changes.

## Regression Limits

The scoreboard is independent of the DUT but depends on the bounded SDRAM
model. It verifies host-visible data and mask behavior within the model's
16-row/32-column per-bank test capacity.

It does not establish:

- Full 8192-row or 512-column device capacity.
- Micron timing sign-off.
- FPGA I/O primitive or board setup/hold closure.
- tRAS(max) protection.
- Safe reset during a live transaction.
- Physical DQ X/Z fault detection.
- Exhaustive refresh preemption while a descriptor is armed before
  `dp_column_fire`.

## Legacy Failures

The legacy Phase 6 WRITE response assertion and legacy Phase 6.5
command-backpressure assertion remain preserved and unresolved. They were not
removed or weakened in Phase 7.5.

