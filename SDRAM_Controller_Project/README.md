# SDRAM Controller with SystemVerilog

Simulation-focused RTL for a Micron MT48LC16M16A2FG-75-IT x16 SDR SDRAM, with self-checking Icarus Verilog tests.

## Table of Contents

1. [Project Title](#1-project-title)
2. [Project Overview](#2-project-overview)
3. [Key Features](#3-key-features)
4. [Target SDRAM Specifications](#4-target-sdram-specifications)
5. [System Architecture](#5-system-architecture)
6. [Project Directory Structure](#6-project-directory-structure)
7. [Internal Architecture and Module Responsibilities](#7-internal-architecture-and-module-responsibilities)
8. [SDRAM Operation](#8-sdram-operation)
9. [Timing Parameters](#9-timing-parameters)
10. [Host Interface and Datapath](#10-host-interface-and-datapath)
11. [Verification and Testing](#11-verification-and-testing)
12. [Verification Results](#12-verification-results)
13. [Waveform Analysis](#13-waveform-analysis)
14. [Design Limitations and Known Issues](#14-design-limitations-and-known-issues)
15. [Future Improvements](#15-future-improvements)
16. [Learning Outcomes](#16-learning-outcomes)
17. [Tools and Technologies](#17-tools-and-technologies)
18. [Author and Contribution](#18-author-and-contribution)

## 1. Project Title

**SDRAM Controller with SystemVerilog** is a single-device SDR SDRAM controller and verification project. Its current scope is RTL simulation; it is not presented as a synthesized or hardware-validated product.

## 2. Project Overview

The project implements the control and data path required to initialize and operate a Micron MT48LC16M16A2FG-75-IT SDR SDRAM. The controller accepts one host transaction at a time, tracks open rows in four banks, schedules legal SDRAM commands, performs periodic refresh, and transfers host data as four x16 beats.

The engineering objectives are to keep command history tied to accepted command handshakes, separate command scheduling from timing legality, exercise the integrated design against a bounded SDRAM model, and document what the available simulations do and do not establish.

The RTL is SystemVerilog. Verification is simulation-focused and uses Icarus Verilog/VVP testbenches. No FPGA synthesis, board test, or physical SDRAM validation is claimed.

## 3. Key Features

| Feature | Implementation status |
|---|---|
| SDRAM initialization | Implemented; power-up delay, PRECHARGE ALL, two AUTO REFRESH commands, and LOAD MODE |
| Bank management | Implemented; tracks active banks and open rows, classifies idle/row-hit/row-conflict requests |
| Command scheduling | Implemented; serializes initialization, host, refresh, and tRAS maintenance work |
| Timing enforcement | Implemented as command-legality checks using package values that remain `TIMING_PENDING` |
| Periodic refresh | Implemented; queues interval requests and coordinates bank closure, refresh, and recovery |
| READ/WRITE datapath | Implemented; fixed BL4/CL2 operation on the x16 DQ bus |
| Host interface | Implemented; packed request/response structs, one transaction at a time |
| DQ/DQM control | Implemented; tri-state DQ ownership and per-byte WRITE masking |
| tRAS(max) safety | Per-bank warning/deadline tracking and scheduler maintenance priority; overall status **PARTIAL** |
| Verification | Unit and integration testbenches, a bounded memory model, PowerShell runners, logs, and VCD outputs |

## 4. Target SDRAM Specifications

These organization and mode settings are defined by the RTL package and project configuration. The corresponding device reference is included at [the Micron datasheet PDF](docs/datasheets/micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf).

| Property | Project target |
|---|---|
| Device | Micron MT48LC16M16A2FG-75-IT |
| Memory type | SDR SDRAM |
| Capacity | 256 Mbit (32 MB nominal) |
| Organization | 4 banks x 8192 rows/bank x 512 columns/row x 16 bits |
| Data width | 16 bits |
| Bank address | 2 bits |
| Row address | 13 bits |
| Column address | 9 bits |
| Controller clock target | 100 MHz (10 ns period) |
| Burst | Length 4, sequential |
| CAS latency | 2 |
| Mode register | `13'h022` |

The clock and timing values are project configuration, not evidence of FPGA timing closure. See [Timing Parameters](#9-timing-parameters) for their verification status.

## 5. System Architecture

The integrated top is `sdram_controller_top` in `rtl/controller/sdram_controller_top.sv`. The scheduler owns command selection and instantiates the address decoder, bank manager, and timing controller. At the top level, the scheduler connects to the initialization controller, approval policy, refresh controller, descriptor/data path, and zero-pipeline SDRAM command output stage.

```mermaid
flowchart LR
    HOST["Host request / response"]
    SDRAM["SDRAM command, address, DQM, and DQ pins"]

    subgraph TOP["sdram_controller_top"]
        INIT["sdram_init<br/>initialization_controller"]
        subgraph SCHED["sdram_command_scheduler"]
            CORE["Scheduler FSM and arbitration"]
            DEC["sdram_address_decoder"]
            BANK["sdram_bank_manager"]
            TIMING["sdram_timing_controller"]
            GUARDS["sdram_datapath_completion_guard<br/>sdram_datapath_command_guard"]
        end
        POLICY["sdram_command_approval_policy"]
        REFRESH["sdram_periodic_refresh_controller"]
        DESC["sdram_datapath_descriptor"]
        DP["sdram_datapath"]
        STAGE["sdram_command_output_stage"]
    end

    HOST -->|"host_request_t"| CORE
    CORE -->|"host_response_t"| HOST
    CORE --> DEC
    DEC --> BANK
    BANK -->|"bank state and row classification"| CORE
    CORE -->|"proposed and accepted commands"| TIMING
    TIMING -->|"command_allowed and violations"| CORE
    GUARDS --> CORE
    CORE -->|"scheduler state"| POLICY
    POLICY -->|"host, refresh, maintenance grants"| CORE
    INIT -->|"initialization command"| CORE
    INIT -->|"CKE"| STAGE
    CORE <-->|"refresh request, ready, service done"| REFRESH
    CORE -->|"descriptor handshake and payload"| DESC
    DESC -->|"stored descriptor"| DP
    DP <-->|"DQ read/write data through top-level tri-state port"| SDRAM
    DP -->|"DQM input"| STAGE
    CORE -->|"command, bank, address, valid"| STAGE
    STAGE -->|"cmd_ready and accepted handshake"| CORE
    STAGE -->|"clock, CKE, command pins, BA, A, DQM"| SDRAM
```

`sdram_command_approval_policy` grants scheduler command classes; the timing controller separately remains the command-legality authority. The command output stage maps accepted command values to SDRAM pins and adds no registered pipeline stage.

`rtl/controller/sdram_controller_top_legacy.sv` also declares a module named `sdram_controller_top`. It is a Phase 6.5 compatibility wrapper with external approval and datapath ports; compile it in a separate source set from the current integrated top.

## 6. Project Directory Structure

The tree below shows the RTL, testbench, runner, and documentation organization. Simulation logs, compiled VVP files, and waveforms are generated outputs.

```text
SDRAM_Controller_Project/
├── .gitignore
├── README.md
├── docs/
│   ├── datasheets/
│   │   ├── sdram_controller_project_documentation.md
│   │   └── micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf
│   ├── phase-0/
│   ├── phase-1/
│   ├── phase-2/
│   ├── phase-3/
│   ├── phase-4/
│   ├── phase-5/
│   ├── phase-6/
│   ├── phase-7/
│   └── project_configuration.md
├── rtl/
│   ├── bank_management/sdram_bank_manager.sv
│   ├── common/
│   │   ├── sdram_pkg.sv
│   │   └── sdram_timing_pkg.sv
│   ├── controller/
│   │   ├── sdram_command_approval_policy.sv
│   │   ├── sdram_command_output_stage.sv
│   │   ├── sdram_command_scheduler.sv
│   │   ├── sdram_controller_top.sv
│   │   ├── sdram_controller_top_legacy.sv
│   │   ├── sdram_periodic_refresh_controller.sv
│   │   └── sdram_timing_controller.sv
│   ├── datapath/
│   │   ├── sdram_datapath.sv
│   │   └── sdram_datapath_descriptor.sv
│   ├── frontend/sdram_address_decoder.sv
│   └── initialization/sdram_init.sv
├── sim/
│   ├── icarus/                 # Generated Icarus outputs and smoke-test VCD
│   ├── logs/                   # Generated compile and simulation logs
│   ├── scripts/
│   │   ├── environment_smoke_test.sv
│   │   ├── run_icarus.ps1
│   │   ├── run_phase*.ps1      # 22 phase runners
│   │   └── run_xsim.bat        # Placeholder; does not invoke XSim
│   ├── waveforms/              # Generated phase VCD files
│   └── gtkwave_commands.md
└── tb/
    ├── bank_management/tb_sdram_bank_manager.sv
    ├── common/tb_package_smoke.sv
    ├── datapath/
    │   ├── tb_phase7_3_read_datapath.sv
    │   ├── tb_sdram_datapath_command_matching.sv
    │   ├── tb_sdram_datapath_completion_guard.sv
    │   ├── tb_sdram_datapath_descriptor.sv
    │   ├── tb_sdram_datapath_read_capture.sv
    │   └── tb_sdram_datapath_write_serializer.sv
    ├── frontend/tb_sdram_address_decoder.sv
    ├── initialization/tb_sdram_init.sv
    ├── integration/
    │   ├── tb_phase6_6_integration.sv
    │   ├── tb_phase7_0_architecture_audit.sv
    │   ├── tb_phase7_1_5_top_integration.sv
    │   ├── tb_phase7_2_1_dq_interface.sv
    │   ├── tb_phase7_2_4_event_integration.sv
    │   ├── tb_phase7_2_top_integration.sv
    │   ├── tb_phase7_4_host_response.sv
    │   └── tb_sdram_controller_top_integration.sv
    └── unit/
        ├── tb_phase7_6_timing_safety.sv
        ├── tb_sdram_approval_scheduler_smoke.sv
        ├── tb_sdram_command_approval_policy.sv
        ├── tb_sdram_command_output_stage.sv
        ├── tb_sdram_command_scheduler.sv
        ├── tb_sdram_refresh_integration.sv
        ├── tb_sdram_scheduler_arch_audit.sv
        └── tb_sdram_timing_controller.sv
```

The 54 Markdown documents under `docs/` are grouped by phase and include completion reports, architecture/audit notes, verification reports, and learning notes. Useful references:

- [Consolidated project documentation](docs/datasheets/sdram_controller_project_documentation.md)
- [Phase 5 timing-controller report](docs/phase-5/phase_5_timing_controller.md) - historical baseline; its tRAS warning age was later changed to 11,968 cycles in Phase 7.6.
- [Phase 6.5 completion report](docs/phase-6/phase_6_5_completion_report.md) - historical integration snapshot; later regression evidence reports 96 checks.
- [Phase 6.6 baseline report](docs/phase-6/phase_6_6_baseline_report.md)
- [Phase 7 architecture audit](docs/phase-7/phase_7_architecture.md)
- [Phase 7.5 top-level verification report](docs/phase-7/phase_7_5_verification_report.md)
- [Phase 7.6 timing-safety audit](docs/phase-7/phase_7_6_timing_safety_audit.md)
- [Phase 7.6 tRAS(max) bound and assumptions](docs/phase-7/phase_7_6_tras_max_proof.md)
- [Phase 7.6 verification report](docs/phase-7/phase_7_6_verification_report.md)
- [Phase 7.7 final verification report](docs/phase-7/phase_7_7_final_verification_report.md)
- [Historical project configuration](docs/project_configuration.md) - early planning document; it incorrectly says RTL is not implemented. Current RTL and later verification reports are the source of truth.

## 7. Internal Architecture and Module Responsibilities

The packages define shared types and constants; the RTL has no separate SystemVerilog `interface` declaration. The host boundary uses the packed `host_request_t` and `host_response_t` structures from `sdram_pkg`.

| Module | Key inputs | Key outputs and responsibility |
|---|---|---|
| `sdram_controller_top` | Clock/reset, init start, host request | Integrated controller; connects init, scheduler, approval, refresh, descriptor/datapath, and SDRAM pins |
| `sdram_init` | `init_start`, command-ready | Initialization commands, CKE, busy/done status |
| `sdram_command_scheduler` | Host request, init/refresh status, grants, datapath handshakes, `cmd_ready` | Host response, scheduled command, descriptor controls, refresh service handshake, timing status |
| `sdram_address_decoder` | Address-valid and 24-bit logical address | Bank, row, and column fields |
| `sdram_bank_manager` | Requested bank/row and accepted SDRAM command | Bank active/open-row state and idle/row-hit/row-conflict classification |
| `sdram_timing_controller` | Proposed command query, accepted command, final WRITE-beat event | Command allowed/violation and per-bank/global timing ages, including tRAS(max) indicators |
| `sdram_command_approval_policy` | Reset, initialization-done, scheduler state | Host, refresh, and maintenance grant signals |
| `sdram_periodic_refresh_controller` | Initialization state, request-ready, service-done, accepted AUTO REFRESH | Queued refresh request/count and overflow status |
| `sdram_command_output_stage` | Command, bank, address, DQM, CKE | `cmd_ready`, accepted event, SDRAM clock/control/address/DQM pins |
| `sdram_datapath_descriptor` | Descriptor valid/ready, descriptor payload, cancel/column/release events | One-entry stored descriptor and cancellation status |
| `sdram_datapath` | Stored descriptor, DQ input, accepted column event | DQ output/enable, DQM, READ data, burst completion, datapath done |
| `sdram_datapath_completion_guard` | Completion, transfer, and column-fire state | Valid, illegal, or duplicate completion indications |
| `sdram_datapath_command_guard` | Pending command and stored descriptor | Column-command match/mismatch and column-fire handshake |
| `sdram_controller_top` in `sdram_controller_top_legacy.sv` | Host plus external timing approval and datapath signals | Phase 6.5 compatibility wrapper; duplicate module name, separate elaboration |

The two datapath guard modules are defined in `sdram_command_scheduler.sv` and instantiated within the scheduler. `sdram_pkg.sv` holds device dimensions, command enums, host structures, and mode-register fields. `sdram_timing_pkg.sv` holds the clock target, timing candidates/status flags, and violation codes.

## 8. SDRAM Operation

### Initialization

After `init_start`, `sdram_init` applies the configured 10,000-cycle power-up wait, issues PRECHARGE ALL, waits tRP, issues two AUTO REFRESH commands with tRFC waits, writes mode register `13'h022`, waits tMRD, and asserts initialization-done. The default wait values come from `sdram_timing_pkg`; their datasheet/project approval status is described below.

### Host access and bank operation

The decoder extracts `{bank,row,column}`. The scheduler asks the bank manager whether the requested bank is idle, has the target row open, or has a conflicting row:

- An idle bank is opened with ACTIVE for the requested row.
- A row hit proceeds to the READ or WRITE column command.
- A row conflict requires a timing-approved PRECHARGE followed by ACTIVE.
- The timing controller accepts history updates only on the shared command handshake (`cmd_valid && cmd_ready`) or the reported final WRITE-data beat.

### READ and WRITE bursts

The datapath performs fixed-length BL4 sequential transfers. WRITE beat 0 is `write_data[15:0]` on the WRITE command edge; beats 1-3 follow on successive clocks. For READ, the RTL waits the configured CL2 latency and captures four x16 beats on cycles n+2 through n+5 relative to the accepted READ command. These are functional RTL/model checks, not board-level sampling-margin measurements.

### PRECHARGE and AUTO REFRESH

The scheduler issues single-bank PRECHARGE for row conflicts and may use PRECHARGE ALL for refresh. The timing controller still checks tRAS(min), tWR, and READ-to-PRECHARGE eligibility. Periodic refresh requests are queued; the scheduler closes active banks, issues AUTO REFRESH once banks are idle, then waits for refresh recovery before servicing further work. A tRAS(max) warning takes priority over queued refresh and new host work, but does not bypass timing legality.

## 9. Timing Parameters

The following are the current package candidates at the 100 MHz (10 ns) target. The timing package marks the timing statuses `TIMING_PENDING`; the values are not datasheet sign-off.

| Parameter | Current implementation | Status / note |
|---|---:|---|
| tRCD | 2 cycles | Candidate; pending verification |
| tRP | 2 cycles | Candidate; pending verification |
| tRAS(min) | 5 cycles; `TRAS_MIN_NS = 44` | Candidate; pending verification |
| tRAS(max) | 120,000 ns = 120 us = 12,000 cycles | Project target; warning at age 11,968, 32-cycle lead; hardware/datasheet sign-off remains pending |
| tRC | 7 cycles | Candidate; pending verification |
| tRRD | 2 cycles | Candidate; pending verification |
| tRFC | 7 cycles | Candidate; pending verification |
| tMRD | 2 cycles | Candidate; Phase 2 historical documentation reported a conflicting 3-cycle wait |
| tWR | 2 cycles after the final WRITE-data beat; `TWR_MANUAL_NS = 15` | Candidate; pending verification |
| tRTP | No independent tRTP cycle parameter | `TRTP_STATUS` is pending; the timing controller instead checks the 4-cycle `TREAD_PRECHARGE_CYCLES` candidate |
| tREFI | 781 cycles (`TREFI_PS = 7,812,500`) | Candidate refresh interval; package status is pending |
| Power-up wait | 10,000 cycles by default | Configured initialization wait |

The 120 us tRAS(max) target converts to 12,000 cycles at a 10 ns period. The per-bank warning/deadline is a scheduling indication, not permission to bypass any other timing rule. The timing controller remains authoritative for tRAS(min), tWR, tRP, READ-to-PRECHARGE, and other implemented checks.

## 10. Host Interface and Datapath

### Host request and response

The 24-bit host address is packed as `{bank[1:0], row[12:0], column[8:0]}`. `address[1:0]` must be zero; an unaligned request receives an error response without issuing an SDRAM command.

| `host_request_t` field | Direction | Meaning |
|---|---|---|
| `request_valid` | Host to controller | Request is presented |
| `read_not_write` | Host to controller | `1` for READ, `0` for WRITE |
| `address[23:0]` | Host to controller | Bank, row, column address |
| `write_data[63:0]` | Host to controller | Four WRITE beats |
| `write_strobe[7:0]` | Host to controller | Eight active-high byte enables |
| `response_ready` | Host to controller | Host can consume the response |

| `host_response_t` field | Direction | Meaning |
|---|---|---|
| `request_ready` | Controller to host | A request can be accepted |
| `response_valid` | Controller to host | Response fields are valid |
| `read_data[63:0]` | Controller to host | READ result; zero for WRITE and error responses |
| `error_status` | Controller to host | Request/controller error indication |

The request handshake is `request_valid && request_ready`; the response is held until `response_valid && response_ready`. The scheduler serializes one host transaction at a time. There is no universal maximum host-request or response latency contract.

### Four-beat data mapping and DQ/DQM

| Beat | Host data bits | Host strobe bits | SDRAM transfer |
|---:|---|---|---|
| 0 | `[15:0]` | `[1:0]` | First x16 beat |
| 1 | `[31:16]` | `[3:2]` | Second x16 beat |
| 2 | `[47:32]` | `[5:4]` | Third x16 beat |
| 3 | `[63:48]` | `[7:6]` | Fourth x16 beat |

Each two-bit strobe pair is inverted into the active-high SDRAM DQM mask for its beat. READ capture assembles the x16 samples into a 64-bit word in the same low-beat-first order. The top drives the bidirectional DQ bus only during datapath output-enable and otherwise releases it to high impedance. The integrated top ties `dp_error` low; this is not a physical-device error detector.

## 11. Verification and Testing

The repository contains 26 self-checking SystemVerilog testbenches in unit, datapath, initialization, bank-management, frontend, and integration groups. Integration tests use a bounded SDRAM model; the Phase 7.5 scoreboard models 16 rows by 32 columns per bank, not the full device address space. Directed and deterministic randomized tests cover package/address behavior, bank tracking, timing rules, scheduler/refresh policy, descriptor and datapath handshakes, byte masks, read-after-write behavior, and tRAS(max) warning scenarios.

### Setup

Install Icarus Verilog (`iverilog` and `vvp`) and run the scripts from the `SDRAM_Controller_Project` directory in Windows PowerShell. GTKWave is optional for inspecting VCDs.

```powershell
Get-Command iverilog, vvp
```

### Run a focused test

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\sim\scripts\run_phase7_6_timing_safety.ps1
```

Other phase runners follow the same pattern; the 22 checked-in phase runner scripts are under `sim/scripts/`.

### Run the full regression set

The loop below runs every phase runner and the generic Icarus environment smoke test, returning an error if any child runner fails:

```powershell
$failed = $false
foreach ($runner in (Get-ChildItem .\sim\scripts\run_phase*.ps1 | Sort-Object Name)) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $runner.FullName
    if ($LASTEXITCODE -ne 0) {
        $failed = $true
        Write-Output ("FAIL: runner failed: {0}" -f $runner.Name)
    }
}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\sim\scripts\run_icarus.ps1
if ($LASTEXITCODE -ne 0) {
    $failed = $true
    Write-Output "FAIL: generic Icarus environment smoke test failed."
}
if ($failed) {
    throw "One or more simulation runners failed."
}
```

Runners write compile/simulation logs to `sim/logs/`, VVP builds to `sim/icarus/`, and phase waveforms to `sim/waveforms/`. The runners fail on missing required sources, simulator errors, failed testbench PASS checks, and missing/empty VCD files where required.

## 12. Verification Results

The current in-tree simulation logs and the later [Phase 7.6 verification report](docs/phase-7/phase_7_6_verification_report.md) provide the results below. Counts are reported per test; they are not summed across phases.

| Verification area | Test coverage | Result |
|---|---|---|
| Unit - package, initialization, decoder, bank manager | Package smoke; initialization sequence; 1,042 decoder checks; 20,721 bank-manager checks including 1,000 randomized events | **PASS** |
| Unit - timing controller | 621 checks including 500 deterministic randomized events | **PASS** |
| Unit - scheduler | Command scheduling, responses, refresh arbitration, and protocol checks; 1,132 checks | **PASS** |
| Unit/integration - refresh and scheduler audit | 55 refresh checks; 54 architectural-audit checks | **PASS** |
| Integration - Phase 6.5 | Legacy top-level integration, 96 checks | **PASS** |
| Unit - Phase 6.6 policy/output | Approval policy: 1,280 checks and 256 randomized states; command output stage: 110 checks | **PASS** |
| Integration - Phase 6.6 | 361 checks, 13 physical commands, 4 AUTO REFRESH commands | **PASS** |
| Datapath and integration - Phases 7.0-7.4 | Available descriptor, matching, completion, DQ, READ/WRITE, event, and host-response suites; notable counts include 35, 809, 192, and 326 checks | **PASS** |
| Integration - Phase 7.5 | 906 checks; 8 randomized writes, 16 randomized reads, and 2 unaligned error responses | **PASS** |
| Timing safety - Phase 7.6 | 134 checks; maximum measured warning-to-PRECHARGE delay 18 cycles | **PASS tests; overall status PARTIAL** |
| Whole-project Icarus regression | 23 runners: 22 phase scripts plus generic environment smoke test | **PASS — 23/23** |
| Markdown whitespace check | `git diff --check` after this README update | **PASS** |

The aggregate 23-run result in the Phase 7.6 report was performed on temporary no-wave copies: functional assertions and pass-count checks remained enabled, while VCD dump calls and artifact-only checks were bypassed in those copies. The current in-tree phase runners also have their own VCD checks; the latest local waveform inventory contains 26 non-empty phase VCD files. Phase documents are historical snapshots: the Phase 5 report records the former 11,992-cycle warning, the Phase 6.5 report predates the 96-check integration result, and the older Phase 7.7 final-verification report conflicts with later regression/timing status. The newer Phase 7.6 report and current in-tree logs are used here.

Simulation PASS results establish only the tested RTL behavior under the testbench assumptions. They do not establish synthesis, FPGA timing closure, or physical SDRAM correctness.

## 13. Waveform Analysis

Each phase testbench declares its VCD output. Run the matching simulation runner before opening a waveform. The complete phase-by-phase command list is in the [GTKWave command guide](sim/gtkwave_commands.md).

For example, run the Phase 7.5 integration test and open the VCD it produces:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\sim\scripts\run_phase7_5_top_integration.ps1
gtkwave .\sim\waveforms\phase7_2_top_integration.vcd
```

For tRAS(max) scheduler scenarios:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\sim\scripts\run_phase7_6_timing_safety.ps1
gtkwave .\sim\waveforms\phase7_6_timing_safety.vcd
```

Useful signal groups include:

| Operation | Signals to inspect |
|---|---|
| Initialization | `init_busy`, `initialization_done`, `cke`, `cmd_valid`, `command_issued`, `cmd_command`, `cmd_address` |
| READ | `host_request`, `host_response`, `dp_column_fire`, `dp_done`, `dp_read_data`, `sdram_dq`, `sdram_dqm` |
| WRITE | `dp_write_data`, `dp_write_strobe`, `dp_write_burst_complete`, `datapath_dqm`, `sdram_dq`, `sdram_dqm` |
| Refresh | `refresh_pending_request_count`, `refresh_request_overflow`, refresh request/service handshakes, `scheduler_state`, `cmd_command` |
| Timing safety | In the Phase 7.6 scheduler bench: `dut.tras_age_vector`, `dut.tras_warning`, `dut.tras_deadline`, `dp_done`, `maintenance_timing_approved`, `cmd_ready`, and accepted PRECHARGE |

At the SDRAM pin boundary, correlate command pins `sdram_cs_n`, `sdram_ras_n`, `sdram_cas_n`, `sdram_we_n`, bank/address pins, DQM, and DQ with the controller-side accepted-command event. GTKWave is an optional analysis aid; assertions and runner exit status determine test results.

## 14. Design Limitations and Known Issues

- **tRAS(max) is PARTIAL, not universally proven.** At 100 MHz, the configured target is 12,000 cycles and the per-bank warning is at age 11,968. The Phase 7.6 proof budgets 25 cycles from warning to accepted PRECHARGE for the integrated top under explicit assumptions, within a 32-cycle lead; directed scenarios measured at most 18 cycles.
- **Generic scheduler waits are unbounded.** In standalone/legacy scheduler configurations, external `dp_done`, `maintenance_timing_approved`, and `cmd_ready` have no enforced maximum latency. A stalled completion or command/approval handshake can keep a bank active past the target. The fixed internal datapath/policy/output-stage assumptions of the integrated top do not apply to those generic configurations.
- **The Phase 7.6 boundary test is not a 12,000-cycle physical-top demonstration.** The near-boundary suite tests the scheduler/timing-controller interface directly; the architectural audit deliberately demonstrates the unbounded external completion case.
- **Timing candidates are not signed off.** Timing status flags remain `TIMING_PENDING`; tMRD has a historical 2-cycle versus 3-cycle documentation discrepancy, and there is no separately named tRTP cycle value.
- **The memory model is bounded.** Integration scoreboarding covers only 16 rows by 32 columns per bank and does not model the full 8192-row by 512-column address space or all Micron device timing/electrical behavior.
- **No hardware validation is recorded.** No FPGA synthesis, I/O timing constraints, board static timing analysis, board testing, or physical SDRAM validation has been completed. No FPGA board is selected.
- **No universal host latency guarantee is specified.** The host response is held under backpressure, but there is no general maximum response-time contract for all scheduler configurations.
- **Reset and physical behavior are not fully closed.** Resetting controller logic does not itself reset the SDRAM's internal state; system sequencing must allow a legal initialization sequence. DQ electrical timing, signal integrity, and reset during a live transaction are not signed off.
- **Legacy integration uses a duplicate top module name.** Compile the compatibility wrapper and current integrated top in separate elaborations.
- **Verification tooling is simulation-only.** No UVM environment or formal-verification run is present. `run_xsim.bat` is placeholder infrastructure.

## 15. Future Improvements

- Reconcile and approve timing values against the exact device speed grade, datasheet AC tables, and operating conditions.
- Define and verify finite response bounds for generic datapath completion, maintenance approval, and command acceptance, or specify a safe abort/recovery protocol.
- Expand the SDRAM model and scoreboard toward full device address coverage and timing corner cases.
- Add reset-during-transaction and additional refresh/preemption coverage.
- Complete an FPGA implementation flow with constraints, synthesis, static timing analysis, and board validation if hardware deployment is intended.
- Reconcile the historical Phase 7.7 report and other planning documents with the later implementation and verification evidence.
- Consider formal checks or a UVM environment if they are useful for future verification scope.

## 16. Learning Outcomes

This project demonstrates practical work with:

- SystemVerilog packages, packed structures, enumerated command types, and synthesizable RTL patterns.
- FSM-based SDRAM initialization and serialized command scheduling.
- Bank/open-row state, accepted-command handshakes, and timing-history tracking.
- Refresh queuing and command arbitration.
- Fixed-length burst serialization/capture and byte-lane DQM mapping.
- Self-checking testbenches, deterministic random testing, bounded memory models, and regression scripting.
- Timing-safety analysis, waveform debugging, and explicit documentation of assumptions and verification boundaries.

## 17. Tools and Technologies

| Tool/technology | Use in this repository |
|---|---|
| SystemVerilog | RTL packages, controller modules, and self-checking testbenches |
| Icarus Verilog (`iverilog`) | RTL/testbench compilation |
| VVP (`vvp`) | Running compiled simulations |
| Windows PowerShell | Phase runner and regression orchestration |
| GTKWave | Optional manual inspection of generated VCD files; not part of pass/fail regression |
| Git / GitHub | Source version control and repository hosting |

`run_xsim.bat` only writes a placeholder log. Vivado/XSim, Verilator, Yosys, FPGA synthesis, and UVM are not part of the verified flow.

## 18. Author and Contribution

Author and profile details were not present in the repository. Replace these placeholders with verified information before publishing:

- **Name:** `[Add author name]`
- **Institution:** `[Add institution, if applicable]`
- **GitHub Profile:** `[Add GitHub profile URL]`
- **LinkedIn Profile:** `[Add LinkedIn profile URL]`

Contributions should preserve the existing timing assertions, update directly related documentation, and report simulation evidence separately from synthesis or hardware validation.
