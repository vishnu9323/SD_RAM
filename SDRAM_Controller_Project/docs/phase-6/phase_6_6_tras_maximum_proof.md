# Phase 6.6 tRAS Maximum Protection Proof

## Limit and Current Warning

Micron Table 12 for speed grade -75 gives tRAS(max) = 120,000 ns. At the project target of 10 ns per clock, the candidate limit is 12,000 cycles. Existing Phase 5 warning begins at age 11,992, giving a candidate lead of eight cycles. The current threshold is not changed by this analysis.

## Required Margin

For warning age `W` and tRAS maximum `M = 12,000`, the required lead is `L = M - W`. The guarantee requires:

```text
L >= max(L_read_remaining, L_write_remaining, L_no_data_operation)
     + L_scheduler + L_approval + L_physical_issue + safety_margin

L_read_remaining  <= L_dp_start + L_read_data_complete + L_host_response
                    + tRTP_remaining
L_write_remaining <= L_dp_start + L_write_final_beat + tWR_remaining
                    + L_host_response
```

The current candidate `TREAD_PRECHARGE_CYCLES=4` is the Phase 5 READ-to-manual-PRECHARGE interval for the configured BL4/CL2 mode (Figure 43); it is not a separate datasheet signal named tRTP. tWR manual PRECHARGE candidate is two cycles. Phase 5 blocks PRECHARGE while its actual tRAS-minimum, tWR, read-to-precharge, bank-state, and other applicable checks fail. The proposed physical command mapper adds zero pipeline cycles when CKE is active and reset is released.

## Worst-Case READ

After a READ command, the scheduler waits for datapath start acceptance and `dp_done` before responding. It then waits for host `response_ready` before returning to arbitration and selecting maintenance PRECHARGE. Phase 5 additionally waits until its read-to-precharge counter allows PRECHARGE. Neither start acceptance, READ completion, host response readiness, nor the system-level approval/ready conditions have a finite bound in the repository. Therefore `L_read_remaining` has no finite upper bound.

## Worst-Case WRITE

The scheduler waits for datapath operation completion. Phase 5 starts tWR only after the external `dp_write_burst_complete` event for the active bank. No maximum time exists for start acceptance, final-beat delivery, completion, or host response acceptance. PRECHARGE remains blocked while `bank_write_pending` is set or tWR has not elapsed. Therefore `L_write_remaining` has no finite upper bound.

## Arbitration and Physical Issue

The scheduler gives pending refresh priority over tRAS maintenance and host admission when it reaches arbitration. It does not preempt an already accepted host datapath operation or a host response being held. The physical pin mapper can add zero cycles after a selected command; command issue occurs on `cmd_valid && cmd_ready` at the SDRAM sampling edge. It does not remove the unbounded operation/response terms.

## Result and Assumptions

**BLOCKED: no finite final warning threshold can be proven from current contracts.** The sufficient margin is unbounded because at least the datapath completion and host response terms are unbounded. An eight-cycle lead is not sufficient evidence. A numerical lead requires approved finite maxima for `L_dp_start`, read/write completion and final beat, host response acceptance, and any remaining policy delay, plus a reset/recovery policy. Under explicit finite values, the bound above can be calculated and tested. Without those values, lowering `W` based on guessed latency would be unjustified.

No PRECHARGE is forced, no Phase 5 threshold is changed, and no unconditional tRAS protection claim is made.
