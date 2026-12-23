# Phase 6.5 Datapath Contract

## Interface Present in RTL

The scheduler exposes a single-operation start handshake:

- `dp_start_valid` with stable `dp_is_write`, write data/strobes, bank, and column while start is backpressured.
- Start acceptance is exactly `dp_start_valid && dp_start_ready`.
- `dp_done` ends the operation; `dp_read_data` and `dp_error` are captured when `dp_done` is observed. `dp_done` can coincide with start acceptance.
- `dp_write_burst_complete` is a separate event supplied to Phase 5. The event must identify the bank whose final write data beat has actually completed; the bank is conveyed through `dp_bank`.

The repository contains no datapath implementation, timing model, timeout, abort protocol, or asserted maximum for `dp_start_ready`, `dp_done`, final write-beat reporting, or host `response_ready`. The interface does not encode a burst-beat count or a transaction tag.

## Minimum Integration Requirements

An external datapath implementation must accept each asserted start at most once, keep its own sampled transaction, and report completion once per accepted operation. A WRITE must report the final data beat exactly once and associate it with the active bank so Phase 5 can begin tWR accounting. A READ must return valid data/error with completion. These are requirements for a future implementation, not proven properties of existing RTL.

## Bounded Latency Status

**BLOCKED.** No finite start-acceptance or completion limit can be derived from the existing interface or repository. The top-level wrapper can expose the pins without adding fake behavior. A simulation responder may exercise the handshake with chosen finite delays, but that only verifies wiring and scheduler behavior for that scenario. It does not establish a production bound.

Because the scheduler waits for a datapath operation and then for host response consumption before it can arbitrate tRAS maintenance, no tRAS maximum guarantee follows from the current interface. Adding a timeout or changing transaction policy would require a defined system-level error and recovery contract.
