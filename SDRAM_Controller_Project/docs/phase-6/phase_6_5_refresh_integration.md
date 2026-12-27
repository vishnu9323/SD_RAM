# Phase 6.5 Refresh Integration

## Existing Refresh Source

`sdram_periodic_refresh_controller` is already implemented. Its default interval is `TREFI_CYCLES` (781 clocks in the current package). It waits for initialization, presents a valid request until `refresh_req_ready`, and allows one accepted request to remain in flight until `refresh_service_done`. Additional elapsed intervals are counted in a saturating 32-bit pending counter; saturation sets a sticky overflow flag.

The interval phase is restarted by `refresh_command_accepted`, which must represent the accepted shared AUTO REFRESH command, rather than request acceptance. The scheduler accepts at most one pending request and services it after an in-progress host operation. It uses PRECHARGE ALL where Phase 5 permits, or scans banks and issues individually legal PRECHARGE commands when a bank-specific restriction blocks PRECHARGE ALL. AUTO REFRESH is selected only after the banks are idle and `refresh_timing_approved` and Phase 5 both permit it. Completion is pulsed after Phase 5's tRFC recovery indication.

## Required Top-Level Wiring

```systemverilog
refresh_command_accepted = initialization_done && cmd_valid && cmd_ready &&
                           (cmd_command == COMMAND_AUTO_REFRESH);
```

The top connects the periodic request valid to scheduler request valid, scheduler request ready back to the periodic source, and scheduler service done back to the periodic source. The completion signal must not be confused with command acceptance: accepted AUTO REFRESH restarts the interval, while `refresh_service_done` releases the one-request-in-flight slot after recovery.

## Limits

- `refresh_req_ready` only proves that the scheduler captured a request, not that a physical refresh command completed.
- No bounded refresh service latency exists while host datapath completion, approval inputs, or downstream command readiness can stall without bound.
- The pending counter is finite. Sticky overflow reports that more intervals elapsed than it can represent; there is no safe policy in the existing interface to reconstruct an unbounded backlog.
- The configured 781-cycle interval is a conservative floor of 7.8125 us at 100 MHz, but `TREFI_STATUS` and the project refresh policy remain pending approval.
- Initialization AUTO REFRESH commands are excluded from the periodic interval reset by gating the accepted event with `initialization_done`.

## Verification

The existing Phase 6 refresh integration bench checks interval generation, request backpressure, pending requests, repeated refresh operations, reset, and scheduler integration. The new Phase 6.5 top-level bench will exercise the same real wrapper handshake and downstream command backpressure. It will use finite testbench responder delays as stimulus; those delays do not establish production datapath or system latency bounds.
