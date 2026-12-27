# Phase 6 Post-Simulation Architectural Audit

## Scope and Result

The Phase 6 scheduler was not rewritten. The original scheduler regression remains unchanged and still reports its original 1,227 checks. Two additional benches cover periodic refresh integration, real tRAS warning generation, reset from every state encoding, and the related integration contracts.

## Audit Findings

| Area | Finding and verification |
|---|---|
| Exactly-once command acceptance | `command_fire = cmd_valid && cmd_ready` is the only event that advances `COMMAND_PRESENT`. The original bench checks payload stability and exactly one counter increment through backpressure. |
| Phase 4 and Phase 5 updates | Both modules receive the same `command_fire` and command payload. The original monitor checks that bank state and command counts do not change while stalled and that accepted normal commands have Phase 5 approval. |
| Refresh PRECHARGE fallback | The preserved scheduler bench deliberately selects the bank-scan fallback with a forced Phase 5 result; the fallback's single-bank PRECHARGEs themselves use actual Phase 5 legality. The code path is covered, but the repository has no realistic datapath timing model that naturally creates this blocked PRECHARGE situation after a completed host transaction. |
| Refresh request ownership | The new generator holds due intervals in a counter, permits one request in flight, and waits for `refresh_service_done` before offering the next one. Its 32-bit pending count saturates and raises sticky `refresh_request_overflow` rather than wrapping silently. The integration test checks repeated intervals, closed approval, request backpressure, queued work, and reset. |
| tRAS maintenance | The new audit bench reaches Phase 5 warning age 11,992 through real clocked ACTIVE age, without force/release. It holds the datapath past the 12,000-cycle tRAS maximum and verifies that the scheduler waits instead of issuing an illegal PRECHARGE. After datapath and host response completion, it checks the legal maintenance PRECHARGE with host timing approval low. |
| Timing approvals | Normal host, AUTO REFRESH, and maintenance commands are each gated by their respective scheduler input and Phase 5 legality. Approval values are sampled when a command is loaded. Once `cmd_valid` is asserted, the command is locked and cannot be withdrawn when an approval input changes; the command remains stable until `cmd_ready`. The existing scheduler test and new refresh/maintenance tests exercise this behavior. |
| Combinational paths | The timing query decoder depends on scheduler/request state, while the timing response is consumed only by sequential decision logic. The periodic controller's valid output does not depend combinationally on ready. No ready/query feedback loop was found in the reviewed paths; the scheduler simulation completes. |
| Host preservation during refresh | The new integration test holds an accepted host row miss until the actual Phase 5 tREFI deadline and periodic request coincide. It checks the stored address before refresh and after Phase 5 recovery, then completes the original READ. |
| Reset | The new audit bench injects each of the 16 encoded scheduler states and asserts asynchronous reset. Every encoding returns to arbitration with command, response, and refresh completion outputs clear. This is reset-state coverage, not a claim that all transitions into every state were separately exercised. |
| Approval sources | There is no system top-level or approval policy module in the repository. `host_timing_approved`, `refresh_timing_approved`, and `maintenance_timing_approved` are direct scheduler inputs driven by testbenches. A system integration must provide these sources. |
| Datapath | There is no datapath RTL in the repository, and the interface has no maximum `dp_start_ready`, `dp_done`, final write-beat, host response, or downstream command-ready latency. No bounded completion guarantee can be claimed. |

## Datapath Contract Required for a Future Guarantee

The current interface requires the datapath to hold off accepting start until `dp_start_valid && dp_start_ready`, complete the full BL4 operation, return `dp_done` with final data/error, and report `dp_write_burst_complete` on the actual final write-data beat. The final write-beat pulse must identify the bank whose tWR age starts, and must occur exactly once for a write. The scheduler holds operation payload/address stable while start is backpressured and waits for completion before responding.

A finite tRAS warning lead would need to cover, at minimum, the worst remaining time to datapath start acceptance and BL4 completion, any remaining host response stall, the maintenance approval delay, Phase 5 recovery/tWR wait, scheduler query/lock latency, and downstream command backpressure. In symbolic form:

```text
warning_lead >= L_start + L_BL4_complete + L_host_response
                + L_maintenance_approval + L_timing_recovery
                + L_query + L_cmd_ready + margin
```

None of those external latency terms has a finite bound in the current interface. The required lead is therefore unbounded. The current eight-cycle/80 ns warning is only a candidate and is not sufficient to guarantee PRECHARGE by tRAS maximum. No warning constant was changed.

## Micron Timing Audit

The exact part is MT48LC16M16A2FG-75-IT. Micron Rev. W (05/15 EN), Table 12 and Table 13 list the -75 speed-grade values. At 100 MHz the period is 10 ns. Minimum time constraints are converted with ceiling division; maximum intervals are rounded down so the generated interval does not exceed the limit.

| Parameter | Datasheet basis | 100 MHz cycle result | Current candidate |
|---|---|---:|---:|
| tRCD | 20 ns minimum | ceil(20/10) = 2 | 2 |
| tRP | 20 ns minimum | ceil(20/10) = 2 | 2 |
| tRAS minimum | 44 ns minimum | ceil(44/10) = 5 | 5 |
| tRC | 66 ns minimum | ceil(66/10) = 7 | 7 |
| tRFC | 66 ns minimum | ceil(66/10) = 7 | 7 |
| tRRD | 15 ns minimum | ceil(15/10) = 2 | 2 |
| tWR manual PRECHARGE | 15 ns, Table 12 note 14 | ceil(15/10) = 2 | 2 |
| tWR AUTO PRECHARGE | 1 tCK + 7.5 ns, Table 12 note 13 | ceil(17.5/10) = 2 | 2 |
| tMRD | Table 13: 2 tCK | 2 | 2, approval pending |
| tREFI | 64 ms / 8,192 rows = 7.8125 us | floor(7.8125 us / 10 ns) = 781 | 781 |
| tRAS maximum | 120,000 ns | 12,000 | 12,000 |
| Power-up pause | 100 us initialization requirement | 10,000 | 10,000 |
| BL4/CL2 READ-to-manual-PRECHARGE | Figure 43: READ at T2, PRECHARGE at T6 (Figure 45 is BL1) | 4 | 4 |

Table 13 lists tMRD as two clocks, while its note 21 says JEDEC and PC100 specify three clocks. The project targets 100 MHz and has earlier Phase 2 documentation/tests that used three. This is an explicit sign-off item; the existing two-cycle candidate was not changed. Timing package status flags remain `TIMING_PENDING`, so the datasheet comparison is not treated as project approval.

Source: local [Micron MT48LC16M16A2FG-75-IT datasheet, Rev. W](datasheets/micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf), especially Tables 12–13 and Figure 43. Figure 45's BL1 example is not used for the BL4 candidate.

## Verification Results

| Testbench | Result | Checks |
|---|---|---:|
| Preserved Phase 6 scheduler baseline | PASS | 1,227 |
| Periodic refresh/scheduler integration | PASS | 54 |
| Scheduler architectural audit | PASS | 53 |
| **Phase 6 audit total** | **PASS** | **1,334** |

Each run saved a compile log, simulation log, and non-empty VCD under `sim/logs` and `sim/waveforms`. The complete Phase 1–6 regression must be rerun after any later source correction; these results are from the executions recorded in the audit session.

## Integration Limits

- The system top-level must connect the periodic generator's `refresh_command_accepted` input to `cmd_valid && cmd_ready && (cmd_command == COMMAND_AUTO_REFRESH)` and route its request, ready, and service-done signals.
- The system top-level must provide the three timing approval inputs and monitor the periodic controller's sticky overflow output.
- A finite queue cannot preserve an unbounded number of missed refresh intervals. `refresh_request_overflow` exposes saturation; an external bounded-service contract is still required.
- The scheduler cannot guarantee physical tREFI command spacing or tRAS maximum under unbounded datapath, host response, approval, or command backpressure.
- No Phase 7 work was started.
