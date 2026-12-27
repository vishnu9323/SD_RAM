# Phase 6.6 Datapath Bounded Contract

## Current Interface and Boundaries

The scheduler-facing signals already exist: `dp_start_valid/ready`, operation direction and payload, bank/column, `dp_done`, READ data/error, and `dp_write_burst_complete`. The request, SDRAM command issue, datapath start, datapath completion, and host response are separate events:

1. Host request acceptance: `host_request.request_valid && host_response.request_ready`.
2. Scheduler command issue: `cmd_valid && cmd_ready`, after the command has been selected and held stable.
3. Datapath operation acceptance: `dp_start_valid && dp_start_ready`.
4. WRITE final-beat event: `dp_write_burst_complete` for `dp_bank`; this starts Phase 5 tWR accounting.
5. Datapath completion: `dp_done`, with READ data/error valid on that event. It can coincide with start acceptance.
6. Host response generation: scheduler raises `response_valid` after observing completion.
7. Host response consumption: `response_valid && host_request.response_ready`.

No datapath, command buffer, burst counter, write-beat serializer, DQ bus driver, READ capture logic, timeout, abort protocol, transaction tag, or busy output exists. Host write payload is a 64-bit value, but the current interface does not schedule its four 16-bit beats. The final-write-beat event is an external input to Phase 5 through the scheduler.

## Conditional Latency Contract

Let the following finite maxima be supplied by the future datapath/system owner:

| Bound | Meaning | Current value |
|---|---|---|
| `L_cmd` | Selected command to physical acceptance | 0 extra cycles for the proposed direct pin stage when `reset_n && CKE`; no bound under reset/CKE suppression. |
| `L_start` | `dp_start_valid` to `dp_start_ready` | **Unspecified / BLOCKED** |
| `L_write_prep` | Write operation acceptance to first valid write beat | **Unspecified / BLOCKED** |
| `L_write_last` | Write operation acceptance to final beat and `dp_write_burst_complete` | **Unspecified / BLOCKED** |
| `L_read_last` | Read operation acceptance to valid final read data and `dp_done` | **Unspecified / BLOCKED** |
| `L_dp_done` | Accepted datapath operation to `dp_done` | **Unspecified / BLOCKED** |
| `L_rsp` | `response_valid` to host `response_ready` | **Unspecified / BLOCKED** |
| `L_reset` | Reset during a transaction to host-visible error/recovery | **No contract exists** |

With explicit finite environment assumptions for command issue, datapath acceptance/completion, and host response consumption, an accepted host operation can be bounded symbolically by:

```text
L_host_read  <= L_host_admit + L_sched_read_commands + L_cmd
                + L_start + L_read_last + L_rsp
L_host_write <= L_host_admit + L_sched_write_commands + L_cmd
                + L_start + L_write_last + L_rsp
```

The direct physical command stage removes an extra pipeline cycle; it does not bound the external datapath or host. If any external ready/completion can remain low indefinitely, unconditional bounded completion does not hold. A timeout would need a defined way to abort or safely complete the SDRAM operation; none exists, so no arbitrary timeout is added.

## READ Timing Diagram (Interface-Level)

```text
cycle             C0        C1..Cn              Cn+1..Cm          Cm+1
host req/ready     VALID/ACCEPTED
scheduler command            ACTIVE / READ issue
dp start                                      VALID ... READY
SDRAM DQ                                              BL4 data (future datapath)
dp_done                                                               PULSE
host response                                                         VALID
```

The exact READ DQ beat capture and `L_read_last` belong to the missing datapath. The timing diagram defines event ordering only; it does not invent CAS-to-DQ timing.

## WRITE Timing Diagram (Interface-Level)

```text
cycle             C0        C1..Cn              Cn+1..Cm          Cm+1
host req/ready     VALID/ACCEPTED
scheduler command            ACTIVE / WRITE issue
dp start                                      VALID ... READY
SDRAM DQ                                              four 16-bit beats (future datapath)
dp_write_burst_complete                                      PULSE on final beat
dp_done                                                               PULSE
host response                                                         VALID
```

The actual data phase, per-beat DQM, and final-beat timing are not implemented. `dp_write_burst_complete` must occur exactly once on the true final beat and name the active bank. It may precede `dp_done`; Phase 5 starts tWR from the final-beat event.

## Reset and Error Contract

Asynchronous reset clears scheduler state and captured host state, but it does not cancel or reset SDRAM internal operations. The current interface has no transaction tag or post-reset abort response. Reset during an active operation therefore cannot be given a safe host-visible completion guarantee. It remains a system-level reset sequencing requirement until a datapath/device recovery protocol is specified.

## Closure Status

**BLOCKED.** No finite `L_start`, `L_write_last`, `L_read_last`, `L_dp_done`, or `L_rsp` is specified or implemented. This phase defines the required event contract and conditional bound equation only. It does not implement the Phase 7 burst datapath or claim bounded operation completion.
