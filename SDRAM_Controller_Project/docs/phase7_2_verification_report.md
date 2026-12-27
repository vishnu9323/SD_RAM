# Phase 7.2 — Physical Datapath Verification Report

## Status

Substeps 7.2.0–7.2.6 are implemented and tested. This report records functional
RTL evidence only. It is not datasheet timing sign-off, FPGA timing closure, or
board-level electrical sign-off.

## Implementation summary

- The top-level controller owns the resolved SDRAM DQ pad, separates internal
  DQ input/output/enable signals, releases DQ during reset/idle, and connects
  per-beat DQM to the physical command output stage.
- The integrated datapath serializes descriptor WRITE data low-beat-first,
  applies active-high DQM masks from the host byte strobes, captures four CL2
  READ beats, assembles the host result, and emits the existing completion and
  final-WRITE accounting events.
- The top-level behavioral integration uses a bounded SDRAM model that
  decodes physical command pins, stores and reads back BL4 data, applies DQM
  byte masks, and models CL2 output timing. It exercises same-bank and
  cross-bank access and checks response stability while refresh is physically
  serviced.
- The scheduler/Phase 5 interface was not redesigned. No scheduler or timing
  controller RTL change was needed for Substeps 7.2.5–7.2.6.

## Focused Phase 7 results

| Test | Result | Coverage |
|---|---:|---|
| Phase 7.2.1 DQ interface | PASS — 13 checks | DQ drive/release, model drive, reset/idle, and contention behavior |
| Phase 7.2.2 WRITE serializer | PASS — 191 checks | Four beat ordering, five strobe patterns, DQM lane mapping, event/bank, hold and release |
| Phase 7.2.3 READ capture | PASS — 36 checks | CL2 capture at `n+2..n+5`, data assembly, ownership and completion |
| Phase 7.2.4 event integration | PASS — 809 checks | Integrated READ/WRITE events, exactly-once completion, response stability, refresh service |
| Phase 7.2.5–7.2.6 modeled top integration | PASS — 759 checks | Partial/full-mask write/readback, same/cross-bank commands, refresh during stalled response, and zero data in WRITE responses |

The modeled integration runner is
`sim/scripts/run_phase7_2_top_integration.ps1`. Its model has four banks with
16 rows and 32 columns per bank; it is bounded test infrastructure, not a
full-capacity Micron behavioral model.

The original 757-check result was extended during Phase 7.4 with two checks,
one per modeled WRITE response, to verify the approved zero `read_data`
convention. The current count is 759; no physical datapath behavior changed.

## Regression results

| Regression | Result |
|---|---|
| Phase 7.1.5 top integration | PASS — 32 checks |
| Phase 7.0 architecture audit | PASS — 35 checks, 7 physical commands |
| Phase 6.6 regression | PASS — 1,751 explicit checks |
| Phase 6 scheduler baseline | FAIL — check 152, “host response handshake releases the outstanding request” |
| Phase 6.5 legacy top integration | FAIL — “command valid dropped during backpressure” |

The Phase 6 and Phase 6.5 failures reproduce the previously recorded
historical failures. Their assertions were not removed or weakened. The
Phase 6.6, Phase 7.0, and Phase 7.1.5 suites passed after the internal
datapath integration.

`git diff --check` passed. No waveform was visually inspected.

## Remaining risks and limits

- The controlled model verifies functional protocol and data mapping but does
  not enforce every device timing parameter or model analog behavior.
- No FPGA I/O primitive, pin assignment, `.xdc`/`.sdc`/equivalent constraints,
  board delay budget, or setup/hold closure exists.
- Datasheet DQ/DQM electrical setup and hold, bus turnaround margins, and
  operating-condition reconciliation remain open.
- Phase 5 timing values remain pending. The tRAS(max) warning lead is not a
  proven finite operation bound.
- Reset is quiescent-only; a mid-burst reset can leave SDRAM contents and
  operation outcome unknown.
- Refresh service during response backpressure is covered. A dedicated
  physical-top test of refresh preemption while a descriptor is armed but
  before `dp_column_fire` remains open.
- Host response backpressure has no finite bound; no unconditional response
  latency claim is made.
