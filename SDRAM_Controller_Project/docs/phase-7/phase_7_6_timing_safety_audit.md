# Phase 7.6 — tRAS(max) Timing-Safety Audit

**Status: PARTIAL.** The integrated controller top has a finite, conservative RTL bound under the assumptions in [the proof](./phase_7_6_tras_max_proof.md). The generic scheduler interface does not. This is not universal tRAS(max) sign-off.

## Requirement and warning margin

The accepted project target is `tRAS(max) = 120 us` at 100 MHz. With a 10 ns clock, that is 12,000 cycles. The former warning at age 11,992 left only 8 cycles. That margin was not sufficient to cover a READ still in progress, scheduler state transitions, mandatory recovery, and command approval/output delays.

The timing controller now asserts the per-bank warning at age 11,968, leaving 32 cycles. `TRAS_MAX_NS` and the other SDRAM timing constants were not changed.

## RTL path inspection

| Block | Finding |
|---|---|
| Timing controller | Starts each bank's 14-bit tRAS(max) age on accepted ACTIVE. Warning/deadline are per-bank indications, not an override of command legality. PRECHARGE still passes the normal tRAS(min), tWR, and read-to-precharge checks. |
| Scheduler | Gives a tRAS warning/deadline priority over queued refresh and new host work; it yields from refresh pre-query/bank scan when tRAS work appears. It does not interrupt `SCH_DP_WAIT`; it waits for `dp_done`. |
| Datapath/top | The integrated top uses the fixed BL4/CL2 datapath. A READ completes within five cycles of its accepted column command. There is no externally supplied completion input on this supported path. |
| Approval policy | The integrated policy combinationally grants maintenance in the tRAS query state; it adds no registered wait. |
| Command output stage | The integrated stage is zero-pipeline and `cmd_ready` is asserted whenever reset, CKE, and the command encoding are valid. It does not apply command-stage backpressure. |
| Refresh | tRAS work wins over queued refresh. A refresh PRECHARGE already in flight is accepted by the integrated stage in one cycle; PRECHARGE ALL closes every active bank. |
| Generic/legacy scheduler use | `dp_done`, maintenance approval, and `cmd_ready` are external inputs and have no finite maximum wait. A stalled `dp_done` can leave a bank active past tRAS(max); a held command cannot be safely withdrawn or forced through a stalled ready/valid interface. |

## Tested scenarios

The no-wave Phase 7.6 suite checks normal maintenance, delayed READ and WRITE datapaths, tWR blocking, bounded approval and command-stage stalls, host-response backpressure, all four active banks warning together, and a refresh conflict. It checks legality and that accepted PRECHARGE ages are below 12,000 cycles. The maximum measured warning-to-PRECHARGE delay in these directed cases was 18 cycles.

The Phase 6 architectural audit naturally counts from ACTIVE to warning at age 11,968 and intentionally holds an external datapath completion past the deadline. This confirms the generic-interface limitation; it is not a passing tRAS(max) case.

See [the proof](./phase_7_6_tras_max_proof.md) for the bound and [the verification report](./phase_7_6_verification_report.md) for exact regression results and limitations.
