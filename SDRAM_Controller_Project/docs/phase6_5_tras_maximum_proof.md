# Phase 6.5 tRAS Maximum Proof Status

## Device Timing Candidate

The local Micron Rev. W datasheet Table 12 gives `tRAS(max) = 120,000 ns` for speed grade -75. At the project's 100 MHz target (`10 ns` per cycle), the elapsed-active limit is 12,000 clocks. The current Phase 5 logic warns at age 11,992, leaving an eight-cycle candidate lead, and reports the deadline at age 12,000. This is a status indication; Phase 5 does not reject PRECHARGE at the deadline. Timing status and project approval remain pending.

## Required Lead

For a guarantee, the configured warning lead must cover the worst-case time after warning until the SDRAM accepts a legal PRECHARGE:

```text
L_required >= L_start_accept + L_operation_complete + L_write_final_beat
              + L_host_response + L_maintenance_approval
              + L_phase5_recovery + L_scheduler_query_and_lock
              + L_command_ready + margin
```

Not every term applies to every request, but the external interface and policy currently provide no finite maxima for start acceptance, operation completion/final write beat, host response readiness, maintenance approval, or downstream command readiness. Since one or more required terms are unbounded, no finite sufficient lead can be calculated. In particular, the existing eight-cycle lead cannot be certified as sufficient.

## Verification Meaning

The Phase 6 architectural audit produces a real warning by advancing an accepted ACTIVE command through the Phase 5 clocked age counter, without force/release. It checks that the scheduler waits rather than issuing an illegal PRECHARGE while the external operation/response is stalled, and later issues a legal maintenance PRECHARGE when the testbench releases those stalls. This verifies warning generation and observed scheduler behavior for that stimulus. It does not prove a tRAS maximum guarantee under arbitrary external stalls.

## Closure Status

**BLOCKED.** A guaranteed bound requires a datapath completion contract and finite system bounds for host response readiness, approval, and command-stage acceptance, or a defined timeout/abort/recovery path. No such limits are present. No warning constant is changed here.
