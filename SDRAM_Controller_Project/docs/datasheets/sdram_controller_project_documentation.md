# SDRAM Controller Project Documentation

Consolidated from the numbered design guides in `docs/`. Both files numbered 12 are included. The original numbered source files were removed after consolidation at the user's request.

## Contents
- [01 Device Specification](#01-device-specification)
- [02 Architecture](#02-architecture)
- [03 Address Mapping](#03-address-mapping)
- [04 Timing Calculations](#04-timing-calculations)
- [05 Initialization](#05-initialization)
- [06 Read and Write Operations](#06-read-and-write-operations)
- [07 Verification Plan](#07-verification-plan)
- [08 UVM Architecture](#08-uvm-architecture)
- [09 Waveform Analysis](#09-waveform-analysis)
- [10 Coding Guidelines](#10-coding-guidelines)
- [11 Phase Tracking](#11-phase-tracking)
- [12 SDRAM Initialization Controller](#12-sdram-initialization-controller)
- [12 Tool Environment](#12-tool-environment)
- [13 SDRAM Address Decoder](#13-sdram-address-decoder)
- [14 SDRAM Bank Manager](#14-sdram-bank-manager)

## 01 Device Specification

*Source: `01_device_specification.md`.*

### Approved Target

- Project: Design and Verification of a Parameterized SDR SDRAM Controller Using SystemVerilog and UVM
- Device: Micron MT48LC16M16A2FG-75-IT
- Memory type: SDR SDRAM
- Capacity: 256 Mbits
- Data width: 16 bits
- Banks: 4
- Rows per bank: 8192
- Columns per row: 512
- Row address width: 13 bits
- Column address width: 9 bits
- Bank address width: 2 bits

### Approved Initial Configuration

- Clock: 100 MHz
- Clock period: 10 ns
- Burst length: 4
- CAS latency: 2
- Burst type: sequential
- Mode register: `13'h022`
- RTL language: SystemVerilog
- Verification: self-checking SystemVerilog testbench followed by UVM

STATUS: PENDING DATASHEET VALIDATION

## 02 Architecture

*Source: `02_architecture.md`.*

### Approved Architectural Rule

The controller shall use a centralized command scheduler as the common arbitration and command issue point. Per-feature modules shall provide state and request information, while the centralized scheduler remains responsible for issuing SDRAM commands according to approved policy.

### Planned Top-Level Domains

- `rtl/common`
- `rtl/initialization`
- `rtl/frontend`
- `rtl/bank_management`
- `rtl/scheduler`
- `rtl/timing`
- `rtl/datapath`
- `rtl/refresh`
- `rtl/physical`
- `rtl/top`

Implementation of these domains is deferred beyond Phase 0.

## 03 Address Mapping

*Source: `03_address_mapping.md`.*

### Approved Baseline

- Bank address width: 2 bits
- Row address width: 13 bits
- Column address width: 9 bits
- Four-bank SDR SDRAM organization

The exact host-to-device address mapping policy is not approved until implementation documentation is completed.

STATUS: PENDING DATASHEET VALIDATION

## 04 Timing Calculations

*Source: `04_timing_calculations.md`.*

No controller timing values shall be invented in Phase 0.

- SDRAM clock: 100 MHz
- Clock period: 10 ns
- CAS latency: 2

Detailed timing parameters and clock-cycle calculations remain pending datasheet validation.

STATUS: PENDING DATASHEET VALIDATION

## 05 Initialization

*Source: `05_initialization.md`.*

Initialization behavior is intentionally not implemented in Phase 0.

The approved sequence, reset requirements, and initialization timing remain subject to datasheet validation.

STATUS: PENDING DATASHEET VALIDATION

## 06 Read and Write Operations

*Source: `06_read_write_operations.md`.*

READ and WRITE functionality is outside Phase 0 scope.

The implementation shall later document burst length, CAS latency, data path behavior, and host interface handshakes without changing the approved burst or latency configuration.

## 07 Verification Plan

*Source: `07_verification_plan.md`.*

### Methodology

1. Independent SystemVerilog testbenches for individual modules.
2. Self-checking PASS/FAIL reports.
3. Reset, boundary, and timing verification.
4. Waveform inspection and regression logs.
5. Migration to UVM after the self-checking testbench baseline is stable.

Phase 0 only validates the HDL toolchain using `environment_smoke_test.sv`.

## 08 UVM Architecture

*Source: `08_uvm_architecture.md`.*

No UVM components are created in Phase 0.

The approved UVM workspace divisions are:

- sequence items
- sequences
- host agent
- SDRAM agent
- scoreboard
- coverage
- environment
- tests

STATUS: PENDING IMPLEMENTATION APPROVAL

## 09 Waveform Analysis

*Source: `09_waveform_analysis.md`.*

Waveforms shall be inspected for reset behavior, clocking, handshakes, boundary conditions, and timing violations.

Phase 0 smoke-test waveform data, if successfully generated, shall confirm only the clock, reset, and counter behavior.

## 10 Coding Guidelines

*Source: `10_coding_guidelines.md`.*

### RTL Rules

- Use synthesizable SystemVerilog.
- Use `logic` for RTL signals.
- Use `always_ff` for sequential logic.
- Use `always_comb` for combinational logic.
- Use nonblocking assignments in sequential blocks.
- Use blocking assignments in combinational blocks.
- Avoid inferred latches.
- Use explicit reset behavior.
- Use named parameters and `localparam`.
- Avoid unexplained numeric constants.
- Avoid arbitrary delays in synthesizable RTL.
- Avoid multiple drivers.
- Use clear module interfaces.
- Follow single-responsibility module design.

### Verification Rules

- Every module must have an independent testbench.
- Every testbench must check expected results.
- Every testbench must generate a clear PASS/FAIL report.
- Verify reset behavior.
- Verify boundary conditions.
- Verify timing conditions.
- Use waveform inspection.
- Maintain regression logs.
- Compilation alone is not functional verification.

## 11 Phase Tracking

*Source: `11_phase_tracking.md`.*

### Phase 0

STATUS: COMPLETE

Scope:

- Environment inspection
- Folder structure
- Documentation
- Simulation infrastructure
- Smoke-test validation
- Git configuration

Phase 1 begins only after explicit user approval. Phase 0 completion is recorded in `phase_0_completion_report.md`.

### Phase 1

STATUS: COMPLETE

Scope:

- Shared device and command package
- Shared timing package
- Host request and response structures
- Package smoke test
- Phase 1 configuration documentation

Phase 2 begins only after explicit user approval.

### Phase 2

STATUS: COMPLETE

Scope:

- SDRAM initialization FSM
- Initialization command-request interface
- Power-up, PRECHARGE, refresh, mode-register, and wait sequences
- Independent initialization testbench
- Phase 2 simulation script and waveform

Phase 3 begins only after explicit user approval.

### Phase 3

STATUS: COMPLETE

Scope:

- Combinational logical-address decoder
- Independent directed, boundary, and random testbench
- Phase 3 simulation script and waveform

Phase 4 begins only after explicit user approval.

### Phase 4

STATUS: COMPLETE

Scope:

- Four-bank state and open-row tracking
- Combinational request classification
- Accepted ACTIVE/PRECHARGE command event updates
- Directed and reference-model randomized verification
- Phase 4 simulation script and waveform

Phase 5 begins only after explicit user approval.

### Phase 5

STATUS: COMPLETE

Scope:

- Command timing legality controller
- Command-history and write-completion tracking
- tRAS maximum monitoring
- Dedicated refresh-recovery status

### Phase 6

STATUS: COMPLETE

Scope:

- Command scheduler RTL
- Initialization, host, refresh, and tRAS arbitration
- Registered command handshake
- Datapath start and host-response handshakes
- Independent scheduler testbench and simulation script
- Separate periodic refresh controller with valid/ready and service completion tracking
- Real tRAS warning generation and all-state reset audit coverage
- Refresh fallback, tRFC recovery, tRAS maintenance, and tREFI-deferred host recovery
- See `phase_6_completion_report.md` and `phase_6_post_simulation_audit.md` for regression results and integration limits

## 12 SDRAM Initialization Controller

*Source: `12_initialization_controller.md`.*

### Datasheet Power-Up Sequence

The Micron MT48LC16M16A2 datasheet, page 44, requires the SDRAM clock to be stable and at least 100 us to elapse before issuing any command other than NOP or COMMAND INHIBIT. One or more NOP or COMMAND INHIBIT commands must be applied during this interval and continue through its end; PRECHARGE ALL follows only after the interval completes.

The initialization controller uses system-level `init_start` as the indication that:

- Power supplies are valid.
- The SDRAM clock is stable.
- The reference point for the initialization power-up counter has arrived.

The 100 MHz target clock has a 10 ns period. The required 100 microsecond power-up interval is:

```text
100 us / 10 ns = 10,000 clock periods
```

The RTL uses `POWERUP_DELAY_CYCLES = 10,000`.
The interval is counted from the rising clock edge on which `init_start` is sampled in `INIT_IDLE`. In the testbench, the first PRECHARGE ALL acceptance occurs exactly 10,000 active clock edges after that `init_start` acceptance edge.

### CKE Policy

- Reset and `INIT_IDLE`: CKE is LOW.
- On the clock edge that accepts `init_start`, the FSM enters `INIT_POWERUP_WAIT`; CKE is HIGH during that state, including throughout the countdown.
- PRECHARGE and later initialization states: CKE remains HIGH.
- `INIT_COMPLETE`: CKE remains HIGH.

This deterministic transition occurs without attempting to detect supply or clock analog validity. `init_start` must not be asserted until both are valid.

### FSM States

- `INIT_IDLE`
- `INIT_POWERUP_WAIT`
- `INIT_PRECHARGE_ALL`
- `INIT_WAIT_TRP`
- `INIT_AUTO_REFRESH_1`
- `INIT_WAIT_TRFC_1`
- `INIT_AUTO_REFRESH_2`
- `INIT_WAIT_TRFC_2`
- `INIT_LOAD_MODE_REG`
- `INIT_WAIT_TMRD`
- `INIT_COMPLETE`

### Command-Request Interface

The initialization controller does not drive physical pins. It presents command requests for the future centralized command generator.

| Signal | Direction | Meaning |
|---|---|---|
| clk | input | 100 MHz controller clock |
| reset_n | input | Active-low reset |
| init_start | input | System-level initialization permission |
| cmd_ready | input | Future scheduler can accept command |
| cke | output | SDRAM CKE control |
| cmd_valid | output | Command request is valid |
| cmd | output | Existing `sdram_command_t` command |
| cmd_addr | output | 13-bit command address |
| cmd_ba | output | 2-bit bank address |
| init_busy | output | Initialization is in progress |
| init_done | output | tMRD wait completed |

A command is accepted only when `cmd_valid && cmd_ready`. A command is not superseded until the handshake occurs.

#### Power-Up Command Integration Requirement

The current initialization request interface intentionally has `cmd_valid=0` during `INIT_POWERUP_WAIT`. This means only that the initialization controller has no command request to transfer. It does **not** prove that the SDRAM receives legal NOP or COMMAND INHIBIT values on its physical CS#, RAS#, CAS#, and WE# pins.

The future centralized command generator must satisfy this integration contract:

- While CKE is LOW, drive a legal COMMAND INHIBIT combination.
- From the `init_start` reference through the full 10,000-cycle wait, drive legal NOP or COMMAND INHIBIT control-pin values on every SDRAM clock, including after CKE is raised.
- Do not drive PRECHARGE ALL or another non-NOP/non-INHIBIT command before the power-up interval completes.
- When `cmd_valid=0` during initialization wait states, the generator must continue to drive a legal idle command rather than treating the absence of a request as permission to leave command pins undefined.
- Accept and forward PRECHARGE ALL only after the initialization controller presents it following completion of the wait.

The existing command request interface alone cannot guarantee or verify these physical-pin requirements because it has no physical command-pin outputs and no explicit indication that the controller is in the power-up sub-interval. `cmd_valid=0` is not a physical SDRAM command.

**Minimal future interface improvement proposal (not implemented here):** add a `powerup_active` output, asserted from acceptance of `init_start` until the 10,000-cycle wait completes. The centralized command generator can use it to force NOP or COMMAND INHIBIT while leaving the single physical command-pin driver in that generator. This adds one control signal but no second pin driver and does not change the command handshake. Until that signal is approved/added, the integrating scheduler must obtain equivalent phase information or conservatively emit legal NOP/COMMAND INHIBIT whenever no command is accepted during initialization.

### Initialization Command Sequence

1. PRECHARGE ALL:
   - `COMMAND_PRECHARGE`
   - A10 = 1
   - `BA = 00`
2. Wait tRP.
3. AUTO REFRESH #1.
4. Wait tRFC.
5. AUTO REFRESH #2.
6. Wait tRFC.
7. LOAD MODE REGISTER:
   - Address `13'h022`
   - `BA = 00`
8. Wait tMRD.
9. Assert `init_done`.

### Counter Convention

At command acceptance edge X, the controller enters the corresponding wait state and loads the counter with `N-1`. The wait counter is decremented on subsequent rising edges. The wait state transitions after the Nth clock edge relative to the accepting edge, and the next command can be accepted at edge X+N.

Verification measures command-to-command intervals using the monitor's active-edge acceptance cycle numbers. Therefore the exact expected differences are:

- PRECHARGE acceptance to AUTO REFRESH #1 acceptance: 2 cycles.
- AUTO REFRESH #1 to AUTO REFRESH #2 acceptance: 7 cycles.
- AUTO REFRESH #2 to LOAD MODE REGISTER acceptance: 7 cycles.
- LOAD MODE REGISTER acceptance to `init_done`: 3 cycles.
- `init_start` acceptance to PRECHARGE acceptance: 10,000 cycles.

The command request may become valid before the accepting edge; it is not issued/accepted until `cmd_valid && cmd_ready` at that rising edge. No command is accepted before the complete configured wait.

No wait counter underflows because decrements stop at zero.

### Timing Values

- Power-up: 10,000 cycles
- tRP: 2 cycles
- tRFC: 7 cycles
- tMRD: follows the current 2-cycle timing-package candidate. Earlier Phase 2 documentation recorded 3 cycles; approval and datasheet reconciliation remain pending.

The values are parameter defaults. All counters are parameterized and use the approved Phase 1 timing package for tRP, tRFC, and tMRD.

### Reset Behavior

Asynchronous reset clears the FSM to `INIT_IDLE`, CKE low, `cmd_valid` low, `init_done` low, `init_busy` low, and the wait counter clear.

Controller reset is not an SDRAM power-on reset and does not guarantee that the SDRAM has lost its prior state. Reset does not restart controller initialization unless `init_start` is asserted again. If the controller is restarted while the SDRAM remains powered, a defined recovery strategy is required before normal initialization commands are issued; that strategy must account for the SDRAM's retained/unknown state and datasheet command timing. This phase does not define or implement that recovery behavior.

### Central Scheduler Integration

The future scheduler will consume `cmd_valid/cmd/cmd_addr/cmd_ba` and return `cmd_ready`. Only the scheduler will arbitrate normal-controller commands and drive the future physical command pins.

### Testbench and Waveform

The directed testbench synchronizes to the internal `dut.state` enum for reset testing; it checks that each target state is active before asserting reset. Stimulus is driven on falling edges, while command acceptance and cycle logging are sampled on rising edges.

Reset is applied and verified in each of `INIT_POWERUP_WAIT`, `INIT_WAIT_TRP`, `INIT_WAIT_TRFC_1`, `INIT_WAIT_TRFC_2`, and `INIT_WAIT_TMRD`. Backpressure is tested for PRECHARGE ALL and AUTO REFRESH #1, verifying stable `cmd_valid` and payload, no acceptance while `cmd_ready` is low, and one acceptance when ready returns high.

The directed testbench also checks exact timing deltas, their minimum constraints, busy/done behavior, idle before start, no command request during wait states, no duplicate command, and no post-completion command. Since no physical command-pin generator is present in this phase, the testbench cannot verify that NOP/COMMAND INHIBIT reaches the SDRAM pins during power-up; that requirement is an explicit integration obligation.

The generated VCD is `sim/waveforms/phase2_init.vcd`. Open it in GTKWave and inspect:

- `clk`
- `reset_n`
- `init_start`
- `cke`
- `state`
- `cmd_valid`
- `cmd_ready`
- `cmd`
- `cmd_addr`
- `cmd_ba`
- `wait_counter`
- `init_busy`
- `init_done`

## 12 Tool Environment

*Source: `12_tool_environment.md`.*

### Detected Development Tools

Tool availability and versions are recorded in `docs/phase_0_completion_report.md` after validation.

Optional FPGA and UVM tools shall not be assumed available.

## 13 SDRAM Address Decoder

*Source: `13_address_decoder.md`.*

### Purpose

The address decoder combinationally separates a 24-bit logical SDRAM address into bank, row, and column fields. It decodes only the starting address of a transaction.

### SDRAM Organization

- Four banks: 2 bits
- 8192 rows per bank: 13 bits
- 512 columns per row: 9 bits
- Logical address width: 24 bits

The module uses `HOST_ADDRESS_WIDTH`, `SDRAM_BANK_ADDR_WIDTH`, `SDRAM_ROW_ADDR_WIDTH`, and `SDRAM_COLUMN_ADDR_WIDTH` from `sdram_pkg`.

### Logical Address Format

```text
23             22 21                       9 8                 0
+----------------+--------------------------+-------------------+
|    bank [1:0]  |        row [12:0]         |   column [8:0]    |
+----------------+--------------------------+-------------------+
```

Exact slices:

- `address[23:22]`: bank
- `address[21:9]`: row
- `address[8:0]`: column

Example: `{bank=2'b10, row=13'h0123, column=9'h055}` encodes to `24'h824655`; decoding returns bank `2`, row `0x0123`, column `0x055`.

### Interface

| Signal | Direction | Description |
|---|---|---|
| `address_valid` | input | Indicates that the logical address should be decoded |
| `logical_address` | input | 24-bit `{bank,row,column}` address |
| `decode_valid` | output | Combinational copy of `address_valid` |
| `bank_address` | output | Decoded bank field |
| `row_address` | output | Decoded row field |
| `column_address` | output | Decoded column field |

The decoder is combinational and has no clock, reset, state, counter, or protocol handshake.

When `address_valid` is LOW, `decode_valid` is LOW and all three address outputs are zero. When HIGH, the fields are extracted directly. Every possible field value is within the SDRAM's representable bank/row/column ranges; the decoder adds no alignment or boundary restrictions.

### Four-Beat Transaction Boundary

The host provides a 24-bit starting address and 64-bit payload for four 16-bit beats. This decoder returns only the initial bank, row, and column. It does not split payloads, increment columns, calculate burst wrap, interpret strobes or read/write direction, or define row/bank crossing behavior. Those tasks belong to future transaction-level logic.

### Testbench

`tb/frontend/tb_sdram_address_decoder.sv` uses an independent reference based on the specified bit slices. It verifies:

- Zero, each bank value, row and column boundaries/patterns, and mixed addresses.
- Invalid/valid behavior and deterministic zero outputs when invalid.
- All 16 combinations of four banks, minimum/maximum rows, and minimum/maximum columns.
- Consecutive address changes without a clock.
- 1,000 reproducible xorshift-generated addresses using seed `32'h6D2B79F5`.

The testbench uses immediate self-checks and `$fatal` on the first failure.

### Waveform

The run script writes `sim/waveforms/phase3_address_decoder.vcd`, containing validity, logical address, decode validity, and decoded fields. Open the VCD in GTKWave and add those signals to inspect immediate combinational field updates as the address changes.

### Future Integration

The future transaction engine will supply a request's starting address. The decoded bank and row can feed bank-management/ACTIVATE request logic; the decoded column can feed READ/WRITE request generation. This decoder does not implement those modules or schedule SDRAM commands.

## 14 SDRAM Bank Manager

*Source: `14_bank_manager.md`.*

### Purpose and Scope

The bank manager tracks bank open/idle state and each bank's currently open row. It classifies requests but does not generate commands or enforce SDRAM timing.

The SDRAM has four independent banks, each with 8192 rows. Each bank has an independent `bank_state_t` and row register.

### Classification

`bank_request_result_t` is separate from the bank state enum. Its literals are `BANK_CLASS_IDLE`, `BANK_CLASS_ROW_HIT`, and `BANK_CLASS_ROW_CONFLICT`; the `BANK_CLASS_` prefix avoids collision with the existing `BANK_IDLE` bank-state literal.

- Idle bank request -> `BANK_CLASS_IDLE`.
- Active bank and requested row equals open row -> `BANK_CLASS_ROW_HIT`.
- Active bank and requested row differs -> `BANK_CLASS_ROW_CONFLICT`.

The result is combinational and does not change bank state. `request_result_valid` follows `request_valid`. When no request is valid, result defaults to idle, selected state defaults to `BANK_IDLE`, selected row and active flag are zero, while all-bank outputs continue to reflect tracked records.

`ROW_HIT` only identifies an open-row match; it does not mean READ or WRITE is immediately timing-legal.

### Interface

Inputs:

- `clk`, active-low asynchronous `reset_n`
- Request valid, bank, and row from the address decoder
- One accepted-command event per cycle: `command_accepted`, `accepted_command`, `accepted_bank`, and the 13-bit `accepted_address`

Outputs:

- Request result valid and classification
- Selected bank state, open row, and active flag
- Four-bit `bank_active_vector`, indexed by bank number
- Packed `bank_open_rows`; each row occupies `bank * SDRAM_ROW_ADDR_WIDTH +: SDRAM_ROW_ADDR_WIDTH`

The command event must represent a command actually accepted by the centralized scheduler/generator handshake. A merely requested command must not assert `command_accepted`.

### State Updates

- Accepted ACTIVE: opens `accepted_bank` and stores `accepted_address[12:0]`.
- Accepted PRECHARGE with A10 low: idles only `accepted_bank` and clears its row.
- Accepted PRECHARGE with A10 high: idles all banks and clears every row.
- Accepted NOP, COMMAND INHIBIT, READ, WRITE, AUTO REFRESH, LOAD MODE REGISTER, and BURST TERMINATE: no bank-state change.
- Unaccepted command fields: no state change.
- Reset: clears all internal bank states to `BANK_IDLE` and all open rows to zero. This resets only controller tracking state and does not physically reset the SDRAM.

For simultaneous request classification and accepted command, classification before the active edge uses the pre-edge bank records. The accepted event updates records at that edge; combinational classification then reflects the new state.

### Responsibility Boundary

The bank manager does not enforce tRCD, tRP, tRAS, tRC, tRFC, or other timing. It does not perform arbitration, buffering, command generation, READ/WRITE execution, refresh scheduling, auto-precharge, or bank interleaving.

The future scheduler may consume the classification and bank records when deciding which command request to issue. Timing legality remains another module's responsibility.

### Verification

`tb/bank_management/tb_sdram_bank_manager.sv` includes directed checks for reset, ACTIVE, hit/conflict classification, independent bank rows, single PRECHARGE, PRECHARGE ALL, ignored commands, unaccepted commands, back-to-back events, and row boundaries 0/8191 for every bank. It also executes 1,000 deterministic randomized request/command events against an independent reference model. The executed Icarus Verilog 12.0 run passed 21,721 checks with no failures.

Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File sim/scripts/run_phase4.ps1
```

### Waveform

The run creates `sim/waveforms/phase4_bank_manager.vcd`. Inspect request fields/classification and accepted-command inputs alongside `bank_active_vector`, `bank_open_rows`, and the internal per-bank state/row records. The waveform includes directed examples of ACTIVE, row hit/conflict, single PRECHARGE, PRECHARGE ALL, and independent open rows.
