# Phase 6.5 Top-Level Architecture

## Status

**STRUCTURAL INTEGRATION IMPLEMENTED; SYSTEM INTERFACE CLOSURE BLOCKED.** The baseline inventory and architecture review preceded RTL changes. `rtl/controller/sdram_controller_top.sv` now wires initialization, scheduler, and periodic refresh using their existing contracts. Missing command-stage, timing-policy, and datapath producers remain explicit external ports.

## Module Responsibilities

| Block | Responsibility | Current location / status |
|---|---|---|
| `sdram_init` | Power-up wait and initialization PRECHARGE, AUTO REFRESH and LOAD MODE REGISTER commands. Holds each command until `cmd_ready`. | Implemented in `rtl/initialization/sdram_init.sv`. |
| `sdram_command_scheduler` | Sole shared command arbiter; host transaction flow, bank classification, Phase 5 timing queries, refresh and tRAS maintenance. | Implemented in `rtl/controller/sdram_command_scheduler.sv`. It already instantiates the decoder, bank manager and timing controller. |
| `sdram_periodic_refresh_controller` | Counts refresh intervals, holds due requests, counts additional due intervals while a request is in flight, and waits for service completion. | Implemented in `rtl/controller/sdram_periodic_refresh_controller.sv`. |
| `sdram_address_decoder` | Maps the accepted 24-bit logical host address into bank, row and column. | Implemented and instantiated inside the scheduler. |
| `sdram_bank_manager` | Tracks open bank rows and updates only on accepted shared commands. | Implemented and instantiated inside the scheduler. |
| `sdram_timing_controller` | Checks proposed commands and records accepted command history, write completion, tRFC and tRAS ages. | Implemented and instantiated inside the scheduler. |
| `sdram_controller_top` | Wires initialization, scheduler, periodic refresh, host and external boundaries. | Implemented in `rtl/controller/sdram_controller_top.sv`; missing producers are not tied to guessed values. |
| Datapath | Executes the four 16-bit beats for a host READ/WRITE and reports completion. | **Absent.** Only the scheduler-facing interface exists. |
| Timing approval policy | Supplies independent host, AUTO REFRESH and maintenance enables. | **Absent.** These are scheduler inputs, currently driven only by testbenches. |
| Physical command stage / pin encoder | Accepts the scheduler command and drives SDRAM pins. | **Absent.** The scheduler currently exposes an enum plus bank/address and `cmd_ready`. |

## Proposed Top-Level Boundary

`sdram_controller_top` wires existing module interfaces without duplicating the Phase 3/4/5 instances. Inputs and outputs are sourced from existing ports or explicit external boundaries:

- Clock/reset and `init_start` feed `sdram_init`, scheduler and periodic refresh controller.
- The host packed request/response interface connects directly to the scheduler.
- Initialization command fields and `init_done` connect from `sdram_init` to the scheduler. `init_cmd_ready` returns to the initialization controller's existing `cmd_ready` input.
- The periodic controller's request valid connects to the scheduler's refresh valid. Scheduler ready and service-done return to the periodic controller.
- `refresh_command_accepted` is derived only from the actual shared command handshake:

```systemverilog
refresh_command_accepted = initialization_done && cmd_valid && cmd_ready &&
                           (cmd_command == COMMAND_AUTO_REFRESH);
```

- The scheduler's `cmd_valid`, command, bank and address connect to the external command-stage boundary. `cmd_ready` returns from that stage.
- Scheduler datapath start, payload and address outputs, plus `dp_done`, read data/error and final-write-beat input, cross the top-level boundary unchanged. There is no datapath instance to connect.
- The three timing approval signals remain explicit top-level inputs unless their policy owners are identified. No current RTL source can drive them safely.
- `cke`, initialization status, scheduler state, timing violation information, refresh pending count and overflow can be exposed as status outputs.

```mermaid
flowchart LR
    Host[Host master] -->|host request| Top[sdram_controller_top]
    Top -->|host response| Host

    Top --> Init[sdram_init]
    Init -->|init valid, command, bank, address| Sched[sdram_command_scheduler]
    Sched -->|init ready on command handshake| Init

    Ref[sdram_periodic_refresh_controller] -->|request valid| Sched
    Sched -->|request ready, service done| Ref
    Cmd[External command stage / pin encoder] -->|cmd ready| Sched
    Sched -->|valid, command, bank, address| Cmd
    Sched -.->|actual AUTO REFRESH handshake| Ref

    Sched -->|dp start, payload, address| DP[External datapath]
    DP -->|start ready, done, data, error, final write beat| Sched

    Policy[External approval policy - currently absent] -.->|host / refresh / maintenance enables| Top
    Sched --- D[Internal Phase 3 decoder]
    Sched --- B[Internal Phase 4 bank manager]
    Sched --- T[Internal Phase 5 timing controller]
```

Dashed edges are required system-level connections whose producer is not present in the repository. They are not implemented in the existing design.

## Signal Ownership and Handshakes

| Signal group | Producer | Consumer | Handshake / status |
|---|---|---|---|
| `init_start` | External system sequencer | `sdram_init` | Request to begin initialization; its system-level source is not in the repository. |
| `init_done`, `init_busy`, `cke` | `sdram_init` | Scheduler, periodic controller, system status | `init_done` gates host/refresh operation. `cke` is not the command handshake. |
| Init command valid and payload | `sdram_init` | Scheduler init input | Source holds payload while valid; scheduler returns `init_cmd_ready` only when the shared command actually fires. |
| `refresh_req_valid/ready` | Periodic controller / scheduler | Scheduler / periodic controller | A request is accepted on `valid && ready`, including while the scheduler is finishing an accepted host transaction. Scheduler holds one request pending until service completion. |
| `refresh_command_accepted` | Derived from shared command handshake | Periodic controller | Pulses for an accepted `COMMAND_AUTO_REFRESH`; it resets the periodic interval phase. |
| `refresh_service_done` | Scheduler after Phase 5 tRFC recovery | Periodic controller and system status | One-cycle completion pulse; releases the refresh controller's in-flight slot. |
| Host request / response | Host master / scheduler | Scheduler / host master | One outstanding request. Request is accepted on `request_valid && request_ready`; response remains valid until response ready. |
| `cmd_valid/ready` plus command payload | Scheduler / external command stage | Command stage / scheduler | The only SDRAM command acceptance is `cmd_valid && cmd_ready`. Payload stays stable once valid is asserted. |
| Datapath start fields | Scheduler | External datapath | Datapath accepts on `dp_start_valid && dp_start_ready`; no bounded ready guarantee exists. |
| `dp_done`, response data/error | External datapath | Scheduler | Scheduler treats `dp_done` as operation completion. No bounded completion guarantee or timeout exists. |
| `dp_write_burst_complete`, `dp_bank` | External datapath | Phase 5 through scheduler | Must identify the actual final write data beat, exactly once, for the correct bank. No datapath implementation verifies this contract. |
| Three timing approval inputs | External policy owner | Scheduler | Supplemental class enables. Phase 5 `command_allowed` is a separate internal legality result and cannot be bypassed by these inputs. |

## Command and Refresh Flow

1. `sdram_init` owns commands until `init_done`. It presents a command and waits for the scheduler to report the downstream command handshake.
2. The scheduler is the only source of downstream commands. It captures each command before asserting `cmd_valid`; stalled command fields remain stable until `cmd_ready`.
3. Phase 4 bank history and Phase 5 timing history update from the same scheduler `command_fire` event. Timing queries are not accepted commands.
4. The periodic source counts from the accepted AUTO REFRESH command. It can present the next request after the configured interval, counts additional due intervals while a request is awaiting completion, and does not present a second accepted request before `refresh_service_done`.
5. The scheduler latches a refresh request independently of its current state. It completes an already accepted host operation, then uses Phase 5 to check PRECHARGE ALL or legal single-bank fallback, waits until banks are idle, and queries AUTO REFRESH. Phase 5 also enforces tRP and tRFC.
6. A host request not yet issued to READ/WRITE may be parked at a due tREFI violation. It remains stored and is reclassified after refresh service.

## Timing Approval Flow

The scheduler has three external class-enable inputs and a separate internal Phase 5 command legality result:

- `host_timing_approved`: permits host sequencing and host request acceptance. Its source is absent.
- `refresh_timing_approved`: permits AUTO REFRESH selection only after all banks are idle and Phase 5 allows the command. Its source is absent.
- `maintenance_timing_approved`: permits tRAS/refresh PRECHARGE selection only after Phase 5 allows it. Its source is absent.
- Internal Phase 5 `command_allowed`: computes legality for the scheduler's current query and is required for each normal command. It is generated inside `sdram_command_scheduler`, so there is no top-level signal to connect back into these class-enable inputs.

The class enables are sampled when the scheduler locks a command. Once `cmd_valid` is asserted, the ready/valid command cannot be withdrawn if an enable changes; the producer must hold the payload stable through acceptance. This is the existing scheduler contract, not a claim that the external policy signals are currently sourced.

## Reset and Backpressure

The wrapper distributes active-low `reset_n` to initialization, scheduler and periodic refresh state. Reset clears controller bookkeeping and pending refresh counts. It does not reset the SDRAM's internal bank state by itself. System reset handling must ensure the device is in a state where the initialization sequence is valid.

Command backpressure holds the scheduler's registered payload. Refresh request backpressure holds a due request in the periodic controller. Host request and response backpressure follow the packed interface handshakes. Datapath start backpressure holds the scheduler's captured fields. No finite datapath or command-stage response bound is part of the current contract.

## Connections Deferred or Blocked

- **BLOCKED:** no producers for the three approval inputs. Exposing them as top-level inputs is a real external boundary, but does not satisfy the requirement for in-repository policy sources.
- **BLOCKED:** no datapath RTL or bounded completion/timeout contract. The top can expose the existing scheduler-facing wires but cannot guarantee operation completion.
- **BLOCKED:** no physical command-stage or pin encoder. Top-level command outputs remain an enum/bank/address interface, not SDRAM pins.
- **PENDING:** tRAS maximum guarantee. The existing eight-cycle warning cannot bound an incomplete operation, response stall, approval delay, or command backpressure.
- **PENDING:** timing sign-off, including the Table 13/note 21 tMRD interpretation.

## Safe Implementation Plan

1. **DONE:** Added the structural top wrapper for established initialization, periodic refresh and scheduler handshakes. Approval and datapath signals remain explicit external ports, and refresh overflow is exposed.
2. **DONE:** Added a separate top-level integration testbench and runner without editing existing Phase 1-6 testbenches. Its chosen finite responder delays are test stimulus, not production timing guarantees.
3. **DONE:** Documented the datapath contract, tRAS proof/blocker and datasheet sign-off separately. No timing constants, source policies, watchdog values or fake synthesizable devices were added.
4. **VERIFIED:** Existing regression counts are preserved; the combined regression adds 93 top-level integration checks. Phase 6.5 remains NOT COMPLETE while policy and datapath guarantees are absent.

## Top-Level Integration Verification

Run `powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase6_5.ps1`. The new test passes 93 checks covering initialization command backpressure, host timing approval, command stability, host READ/WRITE and datapath payload pass-through, a refresh request arriving while a datapath operation is held, closed and reopened refresh approval, repeated AUTO REFRESH service, and completion/overflow observations. The testbench supplies finite external responses for these scenarios and does not establish production latency bounds.

Compile log, simulation log, and VCD are saved as `sim/logs/phase6_5_top_level_compile.log`, `sim/logs/phase6_5_top_level_simulation.log`, and `sim/waveforms/phase6_5_top_level_integration.vcd`.
