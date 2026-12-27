# Phase 7.5 — Top-Level Integration Learning Notes

## Why an SDRAM Controller Needs a Top-Level Owner

An SDRAM controller is not only a command FSM. It joins initialization,
addressing, bank state, timing, refresh, burst data movement, and host
handshakes. The top-level module owns those connections and prevents each
submodule from inventing an incompatible clock, reset, or completion event.

## Host Request versus SDRAM Transfer

`request_valid && request_ready` means the host request was captured. It does
not mean the memory operation completed. The scheduler may later issue several
ACTIVE/PRECHARGE/column commands before a datapath operation finishes.

Similarly, `dp_done` means the fixed burst is complete. It does not mean the
host has consumed the response.

## Why Descriptor Acceptance and Column Fire Are Separate

Descriptor acceptance reserves the payload and datapath state. It is not a
transfer start. The exact accepted READ/WRITE command start is
`dp_column_fire`.

This separation is required for WRITE setup: beat 0 must already be stable at
the DQ pins and DQM must already match beat 0 while command backpressure is
resolved.

## Why DQ is a Shared Resource

WRITE and READ cannot drive DQ simultaneously. The top-level pad assignment
uses a datapath OE signal to provide one resolved controller driver. READ
uses OE low so the SDRAM model/device can drive; WRITE uses OE high.

DQM does not solve DQ contention. DQM masks bytes; OE controls DQ drive
ownership.

## Why Refresh is an Independent Arbiter

Refresh is not an extension of the host response. The scheduler can complete a
READ/WRITE and host response may remain stalled while the refresh controller
still requests essential maintenance.

The response register therefore does not gate refresh state. It only blocks new
host admission and retains the terminal result until the host consumes it.

## Why the Memory Scoreboard Matters

A successful WRITE response proves only that the controller returned a
completion. It does not prove that masked bytes reached the right memory
locations. A read-after-write check compares an independent expected-memory
model with the host response.

The randomized test also checks multiple banks and rows within the bounded
model. It is simulation confidence, not proof of full device capacity or
datasheet timing.

## Reset Discipline

The approved reset contract is quiescent-only. Reset is not treated as a
transaction cancellation protocol. Resetting while an operation is active can
leave memory and operation outcome unknown.

## Interview Explanation

A concise top-level design explanation is:

> The host transaction enters a one-slot scheduler. The scheduler decodes it,
> queries bank and timing state, maintains the command lock and refresh
> priorities, and offers a one-slot datapath descriptor. The accepted matching
> column command starts fixed BL4 data movement. The datapath owns DQ/DQM and
> completion; the scheduler owns exactly-once response buffering. Refresh
> remains independent of host backpressure.

