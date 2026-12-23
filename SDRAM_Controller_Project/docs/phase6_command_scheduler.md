# Phase 6 Command Scheduler Architecture

## Architecture Freeze

This document freezes the Phase 6 design before its RTL rewrite. The scheduler is the only command-source arbiter. It instantiates the existing Phase 3 address decoder, Phase 4 bank manager, and Phase 5 timing controller. Phase 2 remains an external initialization sequencer. The periodic refresh request generator is a separate Phase 6 module; the BL4 datapath remains external.

The device and host configuration remain unchanged: four banks, 8192 rows, 512 columns, x16 data, BL4, CL2, sequential bursts, 100 MHz clock, 24-bit host address, 64-bit host read/write payload, and 8-bit write strobe.

## Block Diagram

```mermaid
flowchart LR
    I[Phase 2 sdram_init] -->|init valid, command, bank, address| S[Phase 6 scheduler]
    S -->|init ready on command fire| I
    H[Host request and response] <--> S
    S -->|captured host address| D[Phase 3 address decoder]
    D -->|bank, row, column| S
    S -->|request classification and command fire| B[Phase 4 bank manager]
    B -->|active banks and open rows| S
    S -->|timing query and accepted command| T[Phase 5 timing controller]
    T -->|legality, violations, refresh recovery, tRAS status| S
    R[Phase 6 periodic refresh controller] -->|held valid until ready| S
    S -->|AUTO REFRESH accepted, service done| R
    S -->|datapath start and captured BL4 payload| P[External datapath]
    P -->|start ready, done, read data, write completion| S
    S -->|command valid, command, bank, address| C[Downstream command stage]
    C -->|command ready| S
```

## Interface Decisions

The scheduler retains the current Phase 6 host and datapath fields. The 64-bit BL4 payloads and 8-bit write strobe are not changed. Phase 2's `cmd`, `cmd_ba`, and `cmd_addr` map to `init_command`, `init_bank`, and `init_address`; `init_cmd_ready` returns only on the downstream command handshake. `initialization_done` is Phase 2's completion output.

Phase 3 receives the registered host address and supplies bank, row, and column. Phase 4 receives every accepted command through the common `command_fire`. Phase 5 receives the same accepted command and the real `dp_write_burst_complete` event. Neither Phase 4 nor Phase 5 observes timing queries or stalled commands as accepted commands.

The Phase 5 instance is inside the scheduler. Its `refresh_recovery_done` output is therefore used directly. The legacy scheduler input with the same name is removed in the rewrite because it would duplicate the internal Phase 5 status source. No Phase 1–5 module change is needed for this interface decision. The existing 4-bit `scheduler_state` debug output is retained.

The `sdram_periodic_refresh_controller` is a separate synthesizable Phase 6 source for the existing `refresh_req_valid`/`refresh_req_ready` boundary. It counts from an accepted AUTO REFRESH command, presents due intervals as valid/ready requests, and holds queued due requests across scheduler backpressure. It allows one accepted request in flight until `refresh_service_done`; additional elapsed intervals are counted. Its 32-bit pending count saturates with a sticky overflow indication rather than silently wrapping. System integration must wire `refresh_command_accepted` to the shared command handshake qualified by `COMMAND_AUTO_REFRESH`.

The configured interval remains a candidate pending project approval. `TREFI_CYCLES=781` is derived by flooring 7.8125 us at a 10 ns clock so a periodic request is not generated later than the datasheet interval. The generator cannot guarantee the interval between physical AUTO REFRESH commands if the scheduler is blocked by an unbounded datapath transaction or command-stage backpressure.

`host_timing_approved`, `refresh_timing_approved`, and `maintenance_timing_approved` are separate integration gates. They can prevent their respective command classes from being selected, but none can override Phase 5 command legality. Their values are sampled when the scheduler loads a registered command. Once `cmd_valid` is asserted, that valid/payload pair is irrevocably held until `cmd_ready`; a gate drop cannot withdraw a ready/valid transfer. Maintenance PRECHARGE does not depend on `host_timing_approved`; it does depend on `maintenance_timing_approved` and a positive Phase 5 legality result.

| Interface | Direction | Contract |
|---|---|---|
| `clk`, `reset_n` | input | Controller clock and active-low scheduler reset. |
| `host_request`, `host_response` | in/out | Existing packed host structures; one outstanding request, 64-bit read/write, 8-bit strobe. |
| `initialization_done`, `init_cmd_valid`, `init_command`, `init_bank`, `init_address` | input | Phase 2 status and command payload. The command source holds valid/payload until ready. |
| `init_cmd_ready` | output | High only on accepted Phase 2 command fire. |
| `host_timing_approved` | input | Enables normal host command sequencing. |
| `refresh_timing_approved` | input | Enables AUTO REFRESH only. |
| `maintenance_timing_approved` | input | Enables safety PRECHARGE only when Phase 5 independently allows it. |
| `refresh_req_valid`, `refresh_req_ready` | in/out | One-entry refresh request handshake; source holds valid until accepted. |
| `refresh_service_done` | output | One-cycle pulse after accepted AUTO REFRESH plus Phase 5 tRFC recovery. |
| `cmd_valid`, `cmd_ready`, `cmd_command`, `cmd_bank`, `cmd_address` | in/out | Shared downstream command handshake and payload. |
| `dp_start_valid`, `dp_start_ready` | in/out | Datapath operation start handshake after accepted READ/WRITE. |
| `dp_is_write`, `dp_write_data`, `dp_write_strobe`, `dp_bank`, `dp_column` | output | Captured host operation fields; payload is held until the operation completes. |
| `dp_done`, `dp_read_data`, `dp_error`, `dp_write_burst_complete` | input | Full BL4 completion, response payload/status, and actual final write-data beat indication. |
| `scheduler_state` | output | 4-bit state code for simulation/debug. |
| `timing_violation`, `violation_code`, `violation_bank` | output | Current Phase 5 query result. |

The periodic controller has a separate integration interface: `refresh_req_valid`/`refresh_req_ready`, `refresh_service_done`, and `refresh_command_accepted`. The last input is the actual downstream command handshake qualified by AUTO REFRESH. The scheduler's three timing approval inputs do not have producers in this repository; they remain external policy inputs.

## Command Acceptance and Stability

There is exactly one accepted-command event:

```systemverilog
command_fire = cmd_valid && cmd_ready;
```

`command_fire` drives both Phase 4 and Phase 5 `command_accepted`. `cmd_command`, `cmd_bank`, and `cmd_address` come from scheduler registers while the FSM is in a command-present state. Those registers are written before entering the state and are not changed until the current command fires. Therefore fields remain stable for the whole `cmd_valid && !cmd_ready` interval. State transitions out of command-present states occur only on `command_fire`.

## State Machine

```mermaid
stateDiagram-v2
    [*] --> ARBITRATE
    ARBITRATE --> COMMAND_PRESENT: initialization active and init command valid
    COMMAND_PRESENT --> ARBITRATE: init command_fire / init_cmd_ready

    ARBITRATE --> REFRESH_PRE_ALL_QUERY: refresh pending
    REFRESH_PRE_ALL_QUERY --> COMMAND_PRESENT: PRECHARGE ALL is legal
    REFRESH_PRE_ALL_QUERY --> REFRESH_BANK_SCAN: bank-specific PRECHARGE violation
    REFRESH_PRE_ALL_QUERY --> REFRESH_PRE_ALL_QUERY: global wait or approval gate closed
    REFRESH_BANK_SCAN --> COMMAND_PRESENT: selected bank PRECHARGE is legal
    REFRESH_BANK_SCAN --> REFRESH_PRE_ALL_QUERY: scan wrapped without a legal bank
    COMMAND_PRESENT --> REFRESH_WAIT_IDLE: PRECHARGE ALL command_fire
    COMMAND_PRESENT --> REFRESH_PRE_ALL_QUERY: single-bank PRECHARGE command_fire
    REFRESH_WAIT_IDLE --> REFRESH_AUTO_QUERY: every bank idle
    REFRESH_AUTO_QUERY --> COMMAND_PRESENT: AUTO REFRESH is legal and approved
    REFRESH_AUTO_QUERY --> REFRESH_AUTO_QUERY: timing recovery or approval wait
    COMMAND_PRESENT --> REFRESH_RECOVERY: AUTO REFRESH command_fire
    REFRESH_RECOVERY --> ARBITRATE: Phase 5 tRFC complete / pulse service done

    ARBITRATE --> TRAS_PRE_QUERY: tRAS warning or deadline
    TRAS_PRE_QUERY --> COMMAND_PRESENT: selected bank PRECHARGE is legal
    TRAS_PRE_QUERY --> TRAS_PRE_QUERY: wait for legality or maintenance approval
    COMMAND_PRESENT --> ARBITRATE: maintenance PRECHARGE command_fire

    ARBITRATE --> HOST_CLASSIFY: host request accepted
    HOST_CLASSIFY --> HOST_ACTIVE_QUERY: bank idle / row miss
    HOST_CLASSIFY --> HOST_COLUMN_QUERY: row hit
    HOST_CLASSIFY --> HOST_PRE_QUERY: row conflict
    HOST_PRE_QUERY --> COMMAND_PRESENT: timing approved
    COMMAND_PRESENT --> HOST_ACTIVE_QUERY: row-conflict PRECHARGE command_fire
    HOST_ACTIVE_QUERY --> COMMAND_PRESENT: timing approved
    COMMAND_PRESENT --> HOST_COLUMN_QUERY: ACTIVE command_fire
    HOST_COLUMN_QUERY --> COMMAND_PRESENT: timing approved
    COMMAND_PRESENT --> DP_START: READ/WRITE command_fire
    DP_START --> DP_WAIT: start handshake
    DP_START --> HOST_RESPONSE: start and completion coincide
    DP_WAIT --> HOST_RESPONSE: dp_done
    HOST_RESPONSE --> ARBITRATE: response handshake
```

`COMMAND_PRESENT` is the single command-lock state. It holds a preloaded payload and does not change it while backpressured. A small registered action field determines the next scheduler state after `command_fire`. Query states do not assert `cmd_valid`; they latch a command only when the appropriate integration gate is open and Phase 5 asserts `command_allowed`.

## State Table

| State | Purpose and outputs | Entry condition | Exit condition | Timing dependencies and exceptional behavior |
|---|---|---|---|---|
| `ARBITRATE` | Select one source; no SDRAM command. Host `request_ready` is asserted only when host admission is safe. | Reset, completed init command, completed host response, maintenance command, or refresh completion. | Select initialization, refresh, tRAS maintenance, or a host request in the documented priority order. | Blocks host admission during any refresh request/pending state or tRAS warning/deadline. |
| `COMMAND_PRESENT` | Present one registered command from initialization, host sequencing, refresh, or tRAS maintenance. Assert `init_cmd_ready` only when the registered action is initialization and `command_fire` is true. | A corresponding query state finds the command legal and its gate open, or initialization supplies a command. | `command_fire`; the registered action selects the next state. | The command payload is unchanged throughout backpressure. No new command can overwrite it. |
| `HOST_CLASSIFY` | Ask Phase 4 to classify the captured bank and row. | A host request handshakes. | Idle bank to ACTIVE query; row hit to column query; conflict to PRECHARGE query. | No command is issued in this state. |
| `HOST_PRE_QUERY` | Query Phase 5 for single-bank PRECHARGE. | Row conflict. | If host gate and timing allow, register PRECHARGE and enter `COMMAND_PRESENT`. | Obeys tRAS minimum, tWR, READ-to-PRECHARGE, refresh recovery, and other Phase 5 checks. Waits indefinitely if timing never becomes legal; no unsafe timeout. |
| `HOST_ACTIVE_QUERY` | Query Phase 5 for ACTIVE to the captured row. | Idle bank or accepted row-conflict PRECHARGE. | If host gate and timing allow, register ACTIVE into `COMMAND_PRESENT`. If tREFI is due and refresh is pending, park the accepted host request for refresh and reclassification. | Phase 5 enforces tRP, tRC, tRRD and global recovery. |
| `HOST_COLUMN_QUERY` | Query Phase 5 for READ or WRITE at captured column. | Row hit or accepted ACTIVE. | If host gate and timing allow, register READ/WRITE into `COMMAND_PRESENT`. If tREFI is due and refresh is pending, park the accepted host request for refresh and reclassification. | Phase 5 enforces tRCD and global timing. The refresh source must provide a request before/at its deadline. |
| `DP_START` | Assert `dp_start_valid` with captured bank, column, operation, payload and strobe. | Accepted READ/WRITE. | Start handshake to wait, or directly to response if `dp_done` coincides. | Payload remains held through operation completion. No bounded start latency is assumed. |
| `DP_WAIT` | Wait for the external datapath's full BL4 completion. | Datapath start accepted without simultaneous completion. | `dp_done` captures data/error and enters response. | Maintenance cannot preempt an outstanding datapath operation. Without a bounded completion contract, tRAS deadline protection cannot be guaranteed. |
| `HOST_RESPONSE` | Hold read data and error status; assert response valid. | Datapath completion. | Host response handshake. | Response fields stable until accepted. One request remains outstanding through response acceptance. |
| `REFRESH_PRE_ALL_QUERY` | Query PRECHARGE ALL first. | Accepted refresh request selected by arbitration or a completed single-bank fallback. | Legal plus maintenance gate to `COMMAND_PRESENT`; bank-specific violation to bank scan. | Global violations and closed gates cause retry. PRECHARGE ALL is never forced. |
| `REFRESH_BANK_SCAN` | Scan active banks and query each single-bank PRECHARGE. | PRECHARGE ALL is blocked by bank-specific tRAS/tWR/read-to-precharge status. | Legal bank to `COMMAND_PRESENT`; scan wrap returns to all-bank query. | Global timing waits retry. A legal bank waits here if the separate maintenance gate is closed. |
| `REFRESH_WAIT_IDLE` | Wait until Phase 4 reports all banks idle. | Accepted PRECHARGE ALL. | No active banks to AUTO REFRESH query. | AUTO REFRESH is additionally checked by Phase 5 for tRP and global restrictions. |
| `REFRESH_AUTO_QUERY` | Query and gate AUTO REFRESH. | All banks idle after refresh precharge. | Approved legal query registers AUTO REFRESH in `COMMAND_PRESENT`. | Waits for tRP/tRFC/tMRD constraints or `refresh_timing_approved`. |
| `REFRESH_RECOVERY` | Wait for Phase 5 `refresh_recovery_done`. | Accepted AUTO REFRESH. | Recovery level high pulses service done, clears pending, returns to arbitration. | A NOP legality query is never used as evidence of tRFC completion. |
| `TRAS_PRE_QUERY` | Query PRECHARGE for the selected warning/deadline bank. | Warning/deadline selected by arbitration. | Legal maintenance-approved query registers PRECHARGE in `COMMAND_PRESENT`. | Never overrides Phase 5; stays pending if PRECHARGE is not yet legal. Deadline indication does not authorize an illegal command. |

All states have no independent timeout that fabricates command acceptance or abandons a request. The testbench has bounded watchdogs. In hardware, progress depends on the downstream command stage, timing becoming legal, and the datapath completing under its integration contract.

## Arbitration Priority

| Priority | Work | Rule |
|---:|---|---|
| 1 | Initialization | While `initialization_done` is low, only valid Phase 2 commands are selected. Host and refresh admission are blocked. |
| 2 | Finish accepted host transaction | Once a host request has been accepted, its command sequence, datapath transfer, and response handshake complete without preemption. A refresh request may latch meanwhile. |
| 3 | Pending refresh | Stop admitting new host requests. Close banks and service AUTO REFRESH once timing and approval allow. |
| 4 | tRAS maximum maintenance | If no refresh is pending, select a warned bank and issue a Phase 5-legal PRECHARGE. |
| 5 | New host request | Accept only when no maintenance is pending and the host approval gate is open. |

Refresh has priority over tRAS maintenance because a pending refresh closes all active banks through PRECHARGE ALL or legal single-bank fallback. Maintenance is never allowed to interrupt an accepted BL4 datapath operation. A host request that has not reached READ/WRITE may be parked if Phase 5 reports tREFI due and a refresh is pending; after refresh recovery it is reclassified from Phase 4 bank state and resumes. This preserves the accepted host request. It also means safety cannot be guaranteed if the external datapath can stall without bound.

## Timing and Maintenance Rules

The scheduler does not implement timing counters. It asks Phase 5 about each command before loading the command-present state. The timing audit documents the current package candidates (tRCD 2, tRP 2, tRAS minimum 5, tRC 7, tRRD 2, tRFC 7, tMRD 2, tWR 2 cycles from the final write beat, tREFI 781, and tRAS maximum 12,000 cycles) without changing them. The package marks these values pending project/datasheet approval; Phase 6 does not elevate that status.

Phase 5 warns eight cycles before tRAS maximum in the current RTL, but the external datapath has no bounded `dp_start_ready` or `dp_done` contract. The scheduler finishes an accepted host operation before maintenance and never forces an illegal PRECHARGE. Therefore the eight-cycle warning is a candidate lead, and this design cannot guarantee that PRECHARGE occurs before the maximum under arbitrary datapath stalls.

## Required Verification Properties

The Phase 6 testbench checks command stability and exactly-once acceptance during backpressure, initialization priority, one-entry host buffering, row hit/miss/conflict flow, full 64-bit/8-bit datapath fields, response stability, refresh fallback and recovery, maintenance priority, and timing approval. Phase 5 remains the authority for timing boundary behavior. Every wait in the testbench has a finite cycle bound and the runner has a wall-clock timeout.
