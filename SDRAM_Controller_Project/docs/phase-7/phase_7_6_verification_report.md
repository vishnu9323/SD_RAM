# Phase 7.6 — Verification Report

**Overall result: PARTIAL.** The integrated-top timing path has a documented 25-cycle conservative bound against a 32-cycle warning lead. The generic scheduler/legacy configuration retains unbounded external waits, so universal tRAS(max) safety is not claimed.

## Phase 7.6 tests

| Test | Result |
|---|---|
| `run_phase7_6_timing_safety.ps1` | **PASS — 134 checks** |
| Warning age / maximum | 11,968 / 12,000 cycles |
| Maximum measured warning-to-PRECHARGE delay | 18 cycles |
| Waveform generation | **None** |

The directed suite covers normal operation, delayed READ and WRITE datapaths, tWR blocking, bounded command-ready and maintenance-approval stalls, held host response, four simultaneously warned active banks, and refresh conflict. It verifies accepted PRECHARGE timing legality and that all tested banks are closed before age 12,000.

The Phase 6 architectural audit naturally advances the timer from accepted ACTIVE and verifies warning at age 11,968. Its deliberate indefinite external `dp_done` stall advances past the deadline without issuing PRECHARGE. That expected limitation is retained and is why the generic scheduler is not considered safe without a bounded interface contract.

## Regressions

**Full project sweep: PASS — all 23 Icarus regression runners completed successfully.** The suites ran from a temporary project copy with waveform dump calls removed. Runner checks that only required VCD artifacts were bypassed in that copy; functional assertions and pass-count checks remained enabled. A final scan found no VCD files.

| Regression | Result |
|---|---|
| Phases 1–4 | **PASS** |
| Phase 5 timing controller | **PASS — 621 checks, 500 randomized events** |
| Phase 6 scheduler | **PASS — 1,132 checks** |
| Phase 6 refresh integration | **PASS — 55 checks** |
| Phase 6 scheduler architectural audit | **PASS — 54 checks** |
| Phase 6.5 top-level integration | **PASS — 96 checks** |
| Phase 6.6 integrated top | **PASS — 361 checks, 13 physical commands, 4 AUTO REFRESH** |
| Phase 7.0 physical integration audit | **PASS — 35 checks, 7 physical commands** |
| Phases 7.1–7.4 | **PASS — all available unit and integration runners** |
| Phase 7.5 complete top integration | **PASS — 906 checks, 8 randomized writes, 16 randomized reads, 2 unaligned errors** |
| Phase 7.6 timing safety | **PASS — 134 checks** |
| Generic Icarus environment smoke test | **PASS** |
| `git diff --check` | **PASS** |

The Phase 5 timing-controller unit test's warning-boundary expectations were updated from age 11,992 to the new 11,968 boundary; its one-cycle-before, per-bank, and deadline checks remain. The Phase 6/6.5/6.6/7.0 wrappers normally fail when VCD artifacts are absent, so only those VCD-existence checks were bypassed in the temporary copies. No functional test assertions were changed. GTKWave was not used.

## Iteration notes

- The first candidate age-priority selector caused the focused simulation to exceed its wall-clock timeout. It was removed; the simpler existing fixed bank ordering is retained, and its worst-case three preceding bank slots are included in the 25-cycle bound.
- The architectural audit's wait after warning was extended from 12 to 33 cycles to match the new warning age and still exercise a datapath stall beyond tRAS(max). No assertion was removed or weakened.
- The Phase 7.6 test was corrected to establish response backpressure before the request rather than submit a second request while the one-entry response register was occupied. Assertions remained enabled.

## Remaining closure items

The generic scheduler has no enforceable upper bounds on `dp_done`, maintenance approval, or `cmd_ready`; that configuration can exceed tRAS(max). The Phase 7.6 near-boundary suite directly stresses the scheduler/timing-controller interface rather than advancing the physical top through 11,968 natural cycles with its internal datapath. Hardware timing, FPGA/board sign-off, and validation of the project timing assumptions remain outside this RTL simulation evidence.
