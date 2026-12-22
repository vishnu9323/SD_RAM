# Phase 6 Command Scheduler Architecture

## Status

Architecture proposal updated for final review. **No Phase 6 RTL has been generated.** This document specifies the implementation boundary and required Phase 5 status extension. The host package and timing constants remain unchanged.

## Purpose and Authority

The scheduler arbitrates and sequences SDRAM command requests. It does not drive physical SDRAM pins and does not implement a refresh controller or read/write datapath.

- Phase 3 `sdram_address_decoder` is the address-decoding authority.
- Phase 4 `sdram_bank_manager` is the bank/open-row authority.
- Phase 5 `sdram_timing_controller` is the command-timing legality authority.
- Phase 2 `sdram_init` remains the initialization sequencer.
- Only the downstream command handshake updates Phase 4 or Phase 5 command history.

The existing host package is preserved: 64-bit write/read BL4 payloads and an 8-bit write strobe. The scheduler supports one outstanding host request and does not reorder requests.

## Block Diagram

```mermaid
flowchart LR
    H[host_request_t] --> S[Command scheduler]
    S --> A[Phase 3 address decoder]
    A --> S
    S --> B[Phase 4 bank manager]
    B --> S
    S --> T[Phase 5 timing checker]
    T --> S
    I[Phase 2 initialization requests] --> S
    R[Refresh request source] --> S
    S --> C[Central command valid/ready output]
    C --> S
    S --> D[Future BL4 datapath]
    D --> S
    S --> B
    S --> T
```

## Final Scheduler Port Table

| Port                      | Direction | Meaning                                                                                                                                                                     |
| ------------------------- | --------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `clk`, `reset_n`          | input     | Controller clock and active-low scheduler reset. Reset is not an SDRAM device reset.                                                                                        |
| `host_request`            | input     | Existing `host_request_t`: request valid, read/write, packed address, 64-bit payload, 8-bit strobe, and response-ready.                                                     |
| `host_response`           | output    | Existing `host_response_t`: request-ready, response-valid, 64-bit read data, and error status.                                                                              |
| `initialization_done`     | input     | Phase 2 completion status; host admission remains blocked until asserted.                                                                                                   |
| `init_cmd_valid`          | input     | Phase 2 initialization command request.                                                                                                                                     |
| `init_command`            | input     | Existing `sdram_command_t` command from Phase 2.                                                                                                                            |
| `init_bank`               | input     | Initialization bank address.                                                                                                                                                |
| `init_address`            | input     | 13-bit initialization command address.                                                                                                                                      |
| `init_cmd_ready`          | output    | Returns acceptance to Phase 2 only on the same downstream command-fire edge.                                                                                                |
| `host_timing_approved`    | input     | Explicit approval gate for normal host command sequences that depend on pending timing candidates. No approval is inferred by the scheduler.                                |
| `refresh_timing_approved` | input     | Explicit approval gate for issuing AUTO REFRESH and completing refresh service. It does not prevent a Phase-5-legal safety PRECHARGE needed to put banks into a safe state. |
| `refresh_req_valid`       | input     | One refresh request from the future refresh controller or testbench. Source holds it until ready.                                                                           |
| `refresh_req_ready`       | output    | Accepts and latches a refresh request; does not mean AUTO REFRESH has executed.                                                                                             |
| `refresh_recovery_done`   | input     | Dedicated Phase 5 level status for the tRFC interval after the most recently accepted AUTO REFRESH.                                                                         |
| `refresh_service_done`    | output    | One-cycle completion pulse after the accepted AUTO REFRESH has completed tRFC recovery.                                                                                     |
| `cmd_valid`               | output    | Registered command presented to the downstream command stage.                                                                                                               |
| `cmd_ready`               | input     | Downstream command-stage readiness.                                                                                                                                         |
| `cmd_command`             | output    | Registered SDRAM command.                                                                                                                                                   |
| `cmd_bank`                | output    | Registered bank address.                                                                                                                                                    |
| `cmd_address`             | output    | Registered 13-bit command address.                                                                                                                                          |
| `dp_start_valid`          | output    | Starts the datapath operation after accepted READ/WRITE. Held until `dp_start_ready`.                                                                                       |
| `dp_start_ready`          | input     | Datapath accepts the start request.                                                                                                                                         |
| `dp_is_write`             | output    | Operation direction associated with the accepted command.                                                                                                                   |
| `dp_write_data`           | output    | Captured host 64-bit BL4 write payload.                                                                                                                                     |
| `dp_write_strobe`         | output    | Captured host 8-bit byte strobe.                                                                                                                                            |
| `dp_bank`                 | output    | Bank associated with the datapath transfer.                                                                                                                                 |
| `dp_column`               | output    | Starting column associated with the datapath transfer.                                                                                                                      |
| `dp_done`                 | input     | Datapath reports completion of the full BL4 transfer.                                                                                                                       |
| `dp_read_data`            | input     | 64-bit data returned by the datapath for READ.                                                                                                                              |
| `dp_error`                | input     | Datapath error associated with the completed request.                                                                                                                       |
| `dp_write_burst_complete` | input     | Datapath marks the final write-data beat; forwarded to Phase 5 for tWR tracking.                                                                                            |
| `scheduler_state`         | output    | Optional enumerated state for verification/debug.                                                                                                                           |
| `timing_violation`        | output    | Current Phase 5 query result for the scheduler's selected command.                                                                                                          |
| `violation_code`          | output    | Phase 5 timing violation code.                                                                                                                                              |
| `violation_bank`          | output    | Bank associated with the Phase 5 violation.                                                                                                                                 |

No new package fields are required. The request-ready field is in `host_response_t`; the response-ready input is the existing field in `host_request_t`.

## Exact Command Acceptance Event

The design has one command acceptance event:

```systemverilog
command_fire = cmd_valid && cmd_ready;
```

`command_fire` is the sole source of `command_accepted` for both the Phase 4 bank manager and Phase 5 timing controller. The accepted command, bank, and address are the registered `cmd_*` output values on that edge. Timing permission does not update either module. A command that is timing-legal but stalled is not accepted and does not update history.

The registered `cmd_command`, `cmd_bank`, and `cmd_address` remain stable while `cmd_valid && !cmd_ready`. The scheduler advances its command state only on `command_fire`.

## Phase 5 Refresh-Recovery Extension

The current Phase 5 interface has no dedicated tRFC completion output. The minimum extension is:

```systemverilog
output logic refresh_recovery_done
```

It is a level indication for the most recently accepted AUTO REFRESH: clear on reset and on each newly accepted AUTO REFRESH; remain LOW while elapsed age is less than the existing `TRFC_CYCLES`; assert on the first rising edge at which elapsed age reaches `TRFC_CYCLES`; and remain HIGH until the next accepted AUTO REFRESH or reset. It is not inferred from a NOP legality query, and it does not change `TRFC_CYCLES` or any other timing value.

Phase 5 recovery boundary verification must check LOW at age `TRFC_CYCLES-1` and HIGH immediately after the boundary edge at age `TRFC_CYCLES`. Phase 6 samples this status only in its refresh-recovery state after its own AUTO REFRESH command has fired. It then pulses `refresh_service_done` to acknowledge completed service to the refresh-request source.

## Initialization Arbitration

Initialization requests have top command-source priority while initialization is active. The scheduler captures `init_command/init_bank/init_address` into registered command fields, presents them through the common `cmd_*` interface, and returns `init_cmd_ready` only on `command_fire`. Thus Phase 2's wait counters start from actual downstream acceptance, not from scheduler buffering.

Phase 5 normal-operation queries are blocked while `initialization_done=0`. Initialization commands therefore bypass the normal legality-query gate; Phase 2's existing FSM and timing waits remain responsible for their sequence. Nevertheless, every accepted initialization command produces the same `command_fire` event and updates Phase 4/5 history. Phase 2 is not rewritten. During its power-up wait it presents no command; the future physical command stage must still emit legal NOP/COMMAND INHIBIT pin values as documented for Phase 2.

## Datapath Handshake and Host Completion

After an accepted READ or WRITE command, the scheduler holds `dp_start_valid` and the associated operation fields until `dp_start_valid && dp_start_ready`. It then waits for `dp_done` from the datapath. For writes, `dp_write_burst_complete` identifies the actual final input beat and is forwarded to Phase 5; it is not synthesized from the command handshake.

`dp_done` means the complete BL4 data transfer has finished. The host response is not asserted at READ/WRITE command acceptance or datapath-start acceptance. On `dp_done`, the scheduler captures read data/error as applicable and asserts `host_response.response_valid`. Response fields remain stable until `host_response.response_valid && host_request.response_ready`. No read data is fabricated by the scheduler.

Only one host request is stored. Host `request_ready` is deasserted while that request is executing or its response is waiting for acceptance, and while initialization, refresh, tRAS maintenance, or timing-approval gating prevents safe admission.

## Maintenance Arbitration Priority

1. Initialization command requests.
2. Safe completion of an already accepted host operation, including its full datapath transfer and any required timing recovery before maintenance.
3. Pending refresh maintenance.
4. tRAS maximum warning/deadline PRECHARGE maintenance.
5. New host requests.

A refresh request can be latched while a host operation is active, but cannot interrupt that operation. New host admission stops while maintenance is pending. For a WRITE, refresh PRECHARGE remains blocked by Phase 5 until the final data beat and tWR recovery are satisfied. For an accepted host READ/WRITE, datapath completion is awaited before entering maintenance. A datapath that never reports completion can consequently delay maintenance; this integration dependency is not hidden by a timeout.

Phase 5 `bank_tras_max_warning` and `bank_tras_max_deadline` are consumed as maintenance priorities. The current Phase 5 RTL warns at 11,999 cycles, which is not enough lead; the Phase 5 architecture target is warning at age 11,992, eight cycles before the 12,000-cycle maximum. The candidate calculation is `max(4 BL4 cycles + 2 candidate tWR cycles, 4 candidate READ-to-PRECHARGE cycles) + 2 scheduler cycles = 8 cycles`. This assumes a bounded datapath: the accepted BL4 operation starts promptly and can have at most four transfer cycles remaining. The current `dp_start_ready`/`dp_done` interface has no such maximum-latency guarantee, so the warning margin cannot guarantee timely PRECHARGE until that datapath contract is made explicit. The scheduler must stop new host admission at warning, prioritize the indicated bank, and never override Phase 5 legality. The deadline is urgent status, not permission to issue an illegal command.

Approval controls are independent:

- `host_timing_approved=0` blocks acceptance/issue of ordinary host operations whose sequences rely on pending timing candidates.
- `refresh_timing_approved=0` blocks AUTO REFRESH and refresh-service completion; the refresh request is still accepted/latches, and new host work remains blocked.
- Initialization follows the existing Phase 2 sequencer and is not authorized by either normal-operation approval input.
- Safety PRECHARGE for tRAS warning/deadline or refresh bank closure bypasses these integration approval gates only when Phase 5 independently reports that exact PRECHARGE legal. The gate bypass does not alter timing status, approve a candidate, or permit an illegal command. A row-conflict PRECHARGE that is part of an ordinary host operation remains subject to `host_timing_approved`.

## Refresh PRECHARGE ALL Fallback

While refresh is pending, the scheduler performs this sequence:

1. Query Phase 5 for PRECHARGE ALL (A10 = 1).
2. If legal, register and present PRECHARGE ALL; wait for `command_fire`.
3. If illegal due to individual-bank readiness, inspect active banks using the bank manager. Query Phase 5 for single-bank PRECHARGE on eligible active banks and issue only a bank for which `command_allowed` is true. Keep scanning/retrying other active banks; never issue a rejected PRECHARGE.
4. If the PRECHARGE ALL rejection is global (for example tRFC/tMRD) or no individual PRECHARGE is legal yet, wait and retry. A global wait is not treated as an individual-bank fallback condition. Safety PRECHARGE queries remain available even if `refresh_timing_approved=0`, but AUTO REFRESH remains blocked until its approval gate is asserted.
5. Wait until Phase 4 reports every bank idle.
6. Query Phase 5 for AUTO REFRESH. Phase 5 must approve it, including all tRP and global recovery restrictions.
7. Register/present AUTO REFRESH and wait for `command_fire`.
8. Wait for the new Phase 5 `refresh_recovery_done` level, then pulse `refresh_service_done` and release the pending refresh.

The PRECHARGE ALL query is attempted first on each refresh-service decision. Individual PRECHARGE is only the fallback when the all-bank request is blocked by a bank-specific condition. Timing legality is always checked immediately before command presentation.

## FSM Proposal

```mermaid
stateDiagram-v2
    [*] --> ARBITRATE
    ARBITRATE --> INIT_CAPTURE: init request selected
    INIT_CAPTURE --> INIT_PRESENT: command registered
    INIT_PRESENT --> ARBITRATE: command_fire / init_cmd_ready

    ARBITRATE --> HOST_CLASSIFY: host request captured
    HOST_CLASSIFY --> HOST_PRE_QUERY: row conflict
    HOST_CLASSIFY --> HOST_ACTIVE_QUERY: idle bank
    HOST_CLASSIFY --> HOST_COLUMN_QUERY: row hit
    HOST_PRE_QUERY --> HOST_PRE_PRESENT: Phase 5 allows PRECHARGE
    HOST_PRE_PRESENT --> HOST_ACTIVE_QUERY: command_fire
    HOST_ACTIVE_QUERY --> HOST_ACTIVE_PRESENT: Phase 5 allows ACTIVE
    HOST_ACTIVE_PRESENT --> HOST_COLUMN_QUERY: command_fire
    HOST_COLUMN_QUERY --> HOST_COLUMN_PRESENT: Phase 5 allows READ/WRITE
    HOST_COLUMN_PRESENT --> DP_START: command_fire
    DP_START --> DP_WAIT: dp_start_valid && dp_start_ready
    DP_WAIT --> HOST_RESPONSE: dp_done
    HOST_RESPONSE --> ARBITRATE: response handshake

    ARBITRATE --> REFRESH_PRE_ALL_QUERY: refresh pending
    REFRESH_PRE_ALL_QUERY --> REFRESH_PRE_ALL_PRESENT: PRECHARGE ALL legal
    REFRESH_PRE_ALL_QUERY --> REFRESH_PRE_BANK_SCAN: bank-specific violation
    REFRESH_PRE_ALL_QUERY --> REFRESH_PRE_ALL_QUERY: global wait / no legal command
    REFRESH_PRE_BANK_SCAN --> REFRESH_PRE_BANK_PRESENT: single-bank PRECHARGE legal
    REFRESH_PRE_BANK_SCAN --> REFRESH_PRE_ALL_QUERY: no eligible bank this cycle
    REFRESH_PRE_ALL_PRESENT --> REFRESH_WAIT_IDLE: command_fire
    REFRESH_PRE_BANK_PRESENT --> REFRESH_PRE_ALL_QUERY: command_fire
    REFRESH_WAIT_IDLE --> REFRESH_AUTO_QUERY: all banks idle
    REFRESH_AUTO_QUERY --> REFRESH_AUTO_PRESENT: Phase 5 allows AUTO REFRESH
    REFRESH_AUTO_PRESENT --> REFRESH_RECOVERY: command_fire
    REFRESH_RECOVERY --> ARBITRATE: refresh_recovery_done / pulse refresh_service_done

    ARBITRATE --> TRAS_SELECT: tRAS warning or deadline
    TRAS_SELECT --> TRAS_PRE_QUERY: bank selected
    TRAS_PRE_QUERY --> TRAS_PRE_PRESENT: Phase 5 allows PRECHARGE
    TRAS_PRE_QUERY --> TRAS_PRE_QUERY: wait for legality
    TRAS_PRE_PRESENT --> ARBITRATE: command_fire
```

State names are conceptual; implementation may consolidate states only if it preserves registered command payloads, stable backpressure behavior, and the specified handshake transitions.

## Phase 3, 4, and 5 Integration

- Phase 3 receives the captured logical request address and supplies bank, row, and column. The scheduler does not duplicate field extraction.
- Phase 4 classifies the captured request and supplies active/open-row information. Its accepted-command inputs are driven only from `command_fire`.
- Phase 5 receives a legality query for each normal host or maintenance command. Its accepted-command inputs are driven only from `command_fire`; `dp_write_burst_complete` and bank are forwarded to its write-data completion inputs. Initialization requests bypass the normal query while `initialization_done=0`, but their fire event still updates Phase 5 history.
- The scheduler has no second authoritative bank-state copy. Its request registers and maintenance scan index are transaction/arbitration state only.

## Timing Approval and Unresolved Values

Phase 6 does not modify or silently approve `T_MRD_CYCLES`, `TREAD_PRECHARGE_CYCLES`, or any other Phase 5 timing constant. `host_timing_approved` and `refresh_timing_approved` are separate external integration decisions, not outcomes of simulation. Phase-5-legal safety PRECHARGE is independently allowed as described above. Initialization uses Phase 2's existing sequence and remains separate from normal timing approval.

## Exact File Plan

Create:

- `rtl/controller/sdram_command_scheduler.sv`
- `tb/unit/tb_sdram_command_scheduler.sv`
- `docs/phase6_command_scheduler.md` (this architecture document)
- `sim/scripts/run_phase6.ps1`

Modify for the required refresh-recovery status:

- `rtl/controller/sdram_timing_controller.sv`: add `refresh_recovery_done` derived from the existing accepted-AUTO-REFRESH age and `TRFC_CYCLES`; update the tRAS warning threshold to an 8-cycle lead only if the bounded datapath contract is approved; do not change timing values.
- `tb/unit/tb_sdram_timing_controller.sv`: connect and test the dedicated status one cycle before and exactly at the tRFC boundary, and test the revised tRAS warning boundary if implemented.
- `docs/phase5_timing_controller.md`: document the refresh status cycle convention, proposed warning lead, and datapath guarantee limitation.

No changes are planned to `sdram_pkg.sv`, Phase 2 initialization RTL, Phase 3 decoder RTL, Phase 4 bank-manager RTL, or timing constants. No refresh controller, datapath, physical pin driver, or UVM components will be created.

**Implementation gate:** Await final architecture review approval. No RTL changes have been made for Phase 6.
