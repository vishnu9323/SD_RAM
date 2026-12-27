# Phase 7.1.1 — Descriptor Interface Learning Notes

## Purpose

A descriptor is a reservation for one host operation. It is not an SDRAM command. The descriptor tells the future datapath:

- the operation direction: READ or WRITE;
- the target bank;
- the target starting column;
- the four-beat WRITE payload;
- the active-high byte strobes.

The descriptor must be accepted before the corresponding READ/WRITE command. A host payload may be 64 bits, while SDRAM x16 transfer is 16 bits per beat.

## Ready/valid fundamentals

The handshake is:

```text
descriptor accepted = dp_desc_valid && dp_desc_ready
```

At the rising edge, `dp_desc_ready=1` means the datapath has a free one-slot register. The source must hold every field stable while `dp_desc_valid=1` and `dp_desc_ready=0`.

The slot has two states:

| State | `dp_busy` | `dp_desc_ready` | Behavior |
|---|---:|---:|---|
| EMPTY | 0 | 1 | A descriptor may be latched |
| OCCUPIED | 1 | 0 | Backpressure remains asserted; no overwrite |

## Clock behavior

At the acceptance edge:

1. The source asserts `dp_desc_valid`.
2. The slot sees `dp_desc_ready=1`.
3. The rising edge latches all fields.
4. The slot sets `dp_busy=1` after the edge.
5. `dp_desc_ready` becomes 0.
6. The payload, strobe, direction, bank, and column remain stable until release.

The following edge can observe the occupied state. A second descriptor presented with `dp_desc_valid=1` is not accepted because `dp_desc_ready=0`.

## Release behavior

Substep 7.1.1 provides the slot-release input but does not implement physical completion or cancellation. In the top level, release is currently driven by `dp_done || dp_cancel`; full completion and cancellation behavior are verified in later substeps.

Reset clears the slot only in the supported quiescent case.

## Phase 7.1.2 — Cancellation

The cancellation state is part of the datapath slot:

- `dp_cancel=1` before `dp_column_fire` clears a busy, not-yet-fired slot.
- The scheduler keeps `host_active` and `stored_host`, so the original request is not consumed.
- No `dp_done` is produced by a canceled descriptor.
- After cancellation, the slot becomes ready and the scheduler may reoffer the original host descriptor.
- `dp_cancel=1` after `dp_column_fire` sets `dp_cancel_rejected`; the fixed operation remains active.
- `dp_cancel` and `dp_column_fire` must not be presented together for the same descriptor.

## Phase 7.1.3 — Column command matching

The accepted column-command event is:

```text
cmd_valid && cmd_ready
```

`dp_column_fire` is also required to match the outstanding descriptor:

```text
column_fire =
    host_column_candidate &&
    descriptor_active &&
    cmd_ready &&
    direction_match &&
    bank_match &&
    column_match
```

The guard intentionally does not generate a fire for:

- backpressured commands with `cmd_ready=0`;
- READ/WRITE commands with wrong direction;
- wrong bank;
- wrong column;
- ACTIVE or other non-column commands;
- a candidate with no descriptor.

The guard output is combinational and therefore lasts exactly while the matching accepted command is present. The scheduler leaves `SCH_COMMAND_PRESENT` after the acceptance edge, so it cannot issue the same command again or produce a duplicate fire.

## Phase 7.1.4 — Completion and response storage

A datapath completion is valid only when:

```text
dp_done &&
transfer_active &&
column_fire_seen &&
!completion_seen
```

The completion guard separates three cases:

1. **Valid completion:** first `dp_done` after a column fire.
2. **Illegal completion:** `dp_done` with no live transfer or no column-fire evidence.
3. **Duplicate completion:** a later `dp_done` after completion has already been seen.

The scheduler captures read data and error status once, stores them in the one-entry response register, and remains in arbitration afterward. The host consumes the result with `response_valid && response_ready`. Payload fields remain stable until the handshake. While stalled, refresh and maintenance arbitration remain independent.

This substep does not implement physical READ assembly or WRITE beat completion. The controlled `dp_done` and `dp_read_data` inputs are the completion model.

## Phase 7.1.5 — Top-level integration

The top-level integration keeps all existing controller blocks and connects them to the logical datapath boundary:

```text
host -> scheduler -> descriptor slot -> matching guard
                         |                 |
                         |                 +-> dp_column_fire
                         |
                         +-> completion guard -> one-entry response
                                                |
                                                +-> host
```

Refresh, bank state, timing, initialization, and the command pin stage remain separate. The top has no DQ driver or capture logic in this phase.

The clock-edge sequence for an integrated READ or WRITE is:

1. The host request is accepted.
2. The scheduler decodes bank and row/column.
3. The descriptor is offered and accepted at least one clock before the column command.
4. The matching guard observes the accepted READ/WRITE command.
5. `dp_column_fire` is asserted for that accepted edge.
6. A controlled completion model asserts `dp_done`.
7. The scheduler stores the response.
8. The host consumes the response with `response_valid && response_ready`.

No physical DQ timing is implied by this sequence.

## Scope boundary

Substep 7.1.1 does not implement:

- SDRAM DQ drive or capture;
- WRITE beat serialization;
- READ beat capture;
- physical burst counters;
- column-fire matching;
- datapath completion storage;
- host response storage.
