# Phase 7.6 — tRAS(max) Bound and Proof Assumptions

**Conclusion: conditional bound for the integrated top; no universal bound for the generic scheduler.**

## Cycle conversion and warning

The project accepts `TRAS_MAX_NS = 120,000 ns` and `TARGET_CLOCK_PERIOD_PS = 10,000 ps`:

```text
tRAS(max) cycles = ceil(120,000 ns / 10 ns) = 12,000 cycles
warning age      = 12,000 - 32 = 11,968 cycles
```

The age is reset by an accepted ACTIVE and increments once per clock while the bank is active. The warning is per bank. A PRECHARGE must be accepted before the age reaches 12,000; an acceptance at age 11,999 is still inside the configured limit.

## Conservative integrated-top delay budget

The bound is from the warning becoming active at age 11,968 to the physical output stage accepting a legal PRECHARGE. It conservatively sums delays that partly overlap:

| Delay source | Bound |
|---|---:|
| Remaining fixed datapath operation | 5 cycles (worst case: READ) |
| Completion observation, arbitration, query, and command acceptance | 4 cycles |
| Up to three other warned banks selected first; each uses arbitration, query, and acceptance | 3 × 3 = 9 cycles |
| Recovery allowance: tRTP plus tWR, independently budgeted | 4 + 2 = 6 cycles |
| One already-presented refresh per-bank PRECHARGE before tRAS arbitration resumes | 1 cycle |
| **Conservative total** | **25 cycles** |

The 25-cycle path is below the 32-cycle lead, leaving 7 cycles of budget. The READ completion bound (five cycles from the accepted column command) also exceeds the configured four-cycle tRTP interval; nevertheless, tRTP is separately included in the conservative sum. WRITE completion is fixed by the four-beat datapath and the two-cycle tWR recovery remains explicitly budgeted. At warning age, tRAS(min) has long elapsed. The timing controller remains authoritative for tRAS(min), tWR, tRTP, tRP, and all other command-legality checks; the scheduler does not bypass them.

The one-cycle refresh allowance covers a refresh per-bank PRECHARGE already presented when a warning becomes active. The integrated command stage accepts it without backpressure, then the scheduler returns to tRAS arbitration. A PRECHARGE ALL already accepted closes all active banks, and AUTO REFRESH cannot be issued while a bank remains active.

## Assumptions required by this bound

1. Operation is through `sdram_controller_top`, after initialization, at the configured 100 MHz clock.
2. The top retains its internal fixed-latency BL4/CL2 datapath; no external source can delay `dp_done`.
3. The internal approval policy grants maintenance in the tRAS query state.
4. The zero-pipeline output stage remains ready for valid commands while reset is released and CKE is active.
5. At most four SDRAM banks are active; host column work is serialized by the scheduler and fixed datapath.
6. The accepted `120 us` tRAS(max) requirement and configured clock period are the applicable operating assumptions.

Under these assumptions, the RTL architecture has a finite bound. The focused Phase 7.6 test measured a maximum of 18 cycles across its bounded stress scenarios; that measurement supplements but does not replace the conservative 25-cycle analysis.

## Why this is not a universal proof

The standalone scheduler and legacy integration expose `dp_done`, `maintenance_timing_approved`, and `cmd_ready` as external inputs. None has a timeout or enforceable maximum latency. The scheduler intentionally waits in `SCH_DP_WAIT`, and a ready/valid command already presented cannot be withdrawn or accepted without `cmd_ready`. An external datapath can therefore remain active past 12,000 cycles, or approval/command backpressure can remain indefinitely.

The minimum safe correction for those configurations is to require and verify finite response bounds for datapath completion, maintenance approval, and command acceptance, or to use the fixed internal datapath/policy/output-stage path. If a datapath timeout is needed, it must include a safe abort/idle acknowledgment before PRECHARGE; forcing PRECHARGE while an SDRAM burst may still be active would not be safe. Phase 7.6 does not add such an abort protocol or claim the generic path is protected.
