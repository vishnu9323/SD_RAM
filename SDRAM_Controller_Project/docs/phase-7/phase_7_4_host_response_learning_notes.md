# Phase 7.4 — Host Response Learning Notes

## Three separate transaction events

An SDRAM controller has at least three different milestones for one host
request:

1. **Request acceptance:** the controller accepts the host command and copies
   its fields into internal storage.
2. **Datapath completion:** the SDRAM burst has finished and the controller
   has a complete READ result or WRITE completion.
3. **Response consumption:** the host accepts the stored result.

These are not interchangeable. The host can keep `response_ready` low long
after `dp_done`; the controller must still retain the response without
restarting the SDRAM operation or losing its result.

## Valid/ready from fundamentals

`valid` says that the producer has an item available. `ready` says that the
consumer can accept it. A transfer occurs only when both are high at a rising
clock edge:

```text
handshake = valid && ready
```

| Edge | valid | ready | What happens |
|---|---:|---:|---|
| `k` | 1 | 0 | No transfer; producer keeps valid and the payload stable. |
| `k+1` | 1 | 0 | Still stalled; the same item remains available. |
| `k+2` | 1 | 1 | Transfer occurs; consumer samples the payload. |
| After `k+2` | may fall or present a new item | consumer-controlled | The consumed payload may change. |

In this design, the request-side handshake is
`request_valid && request_ready`. It means the scheduler copied the complete
request into `stored_host`; it does not mean SDRAM has completed the access.
On the response side,
`response_valid && response_ready` means the host consumed a result. The
`dp_done` pulse is different: it is a completion event from the physical
datapath, which the scheduler validates and captures.

## Why the response register exists

The physical datapath can finish while the host is not ready. Its completion
result must therefore be captured in storage owned by the controller. The
existing scheduler registers are:

- `response_valid_reg` — one result is available.
- `response_data` — the 64-bit READ result or the contract-defined zero value.
- `response_error` — the terminal error status.

The response producer owns these fields. Once valid is asserted, they remain
unchanged until a rising edge samples `response_valid && response_ready`.
Without the register, an SDRAM datapath could release or reuse its result
before the host consumes it.

There is exactly one response slot. `request_ready` is held low while it is
occupied, and this contract does not allow the same edge to pop a response
and accept a replacement request. This is simpler than a FIFO, preserves
in-order behavior, and matches the project's one-outstanding-request
interface.

## Response data rules

For a successful READ, the physical datapath assembles four x16 beats
low-word-first:

| Beat | Host response slice |
|---:|---|
| 0 | `read_data[15:0]` |
| 1 | `read_data[31:16]` |
| 2 | `read_data[47:32]` |
| 3 | `read_data[63:48]` |

For example, beats `1234`, `5678`, `9ABC`, and `DEF0` produce
`64'hDEF09ABC56781234`.

The approved host contract defines `read_data=0` for WRITE and error
responses. The datapath's READ result register can retain the previous READ
value while a later WRITE executes, so copying `dp_read_data` blindly for a
WRITE would leak stale data. The scheduler now captures physical data only
for a successful READ; it stores zero for WRITE or when `dp_error` is set.
Error status still comes from `dp_error`, while alignment errors use the
existing direct zero-data error response.

## Backpressure and maintenance

If `response_valid=1` while `response_ready=0`, the response is pending. The
controller must keep `response_valid`, `read_data`, and `error_status`
stable. The host is allowed to insert any number of stall cycles; there is no
response timeout in the current contract.

The scheduler returns to arbitration when it captures the result, rather than
waiting in a host-response state. Refresh and tRAS maintenance can therefore
proceed while the response is pending. A maintenance command may change the
scheduler FSM state, but it must not clear or modify the response register.
Host request admission remains blocked until the response is consumed.

## Error behavior and reset boundary

An unaligned request is accepted by the host interface but does not issue
ACTIVE, READ, or WRITE for that request. It returns one response with
`error_status=1` and `read_data=0`. The physical top currently ties
`dp_error` low, so the scheduler-level tests inject a datapath error at that
boundary to verify the response convention; no physical error detector or
new error code is introduced.

Reset is supported only when the controller is quiescent: no operation,
descriptor, burst, or pending response. Reset clears response valid, data,
and error state. Reset during an active SDRAM operation is not safely
recoverable by this interface and may leave a partially completed WRITE.

## Interview summary

A concise architecture explanation is:

> The scheduler accepts one host request and stores it. The physical datapath
> completes the fixed BL4 transfer and emits `dp_done`. The scheduler's guard
> accepts only a completion associated with the active descriptor and fired
> column command, then stores one terminal response. The host consumes that
> response only on `response_valid && response_ready`. This decouples SDRAM
> timing from host backpressure and lets refresh continue while the response
> is stalled. The one-entry slot prevents overwrite, and the scheduler masks
> `read_data` to zero for WRITE and error responses.
