# SystemVerilog SDR SDRAM Controller

## 1. Project Title and Overview

This repository contains a simulation-focused SystemVerilog controller for a
Micron MT48LC16M16A2FG-75-IT x16 SDR SDRAM. The integrated RTL includes
initialization, host request scheduling, bank tracking, timing legality,
periodic refresh, a BL4/CL2 READ/WRITE datapath, and SDRAM command and DQ/DQM
interfaces.

The project targets a 100 MHz controller clock. The RTL and self-checking
Icarus Verilog simulations are the evidence available here; they are not proof
of FPGA implementation, board timing closure, or operation with a physical
SDRAM device.

## 2. Project Objectives

- Implement a single-device SDR SDRAM controller and host-side request/response
  interface.
- Serialize host transactions into legal SDRAM commands and four-beat data
  transfers.
- Track bank state, command timing, and periodic refresh from accepted command
  handshakes.
- Exercise the design with directed and bounded-model simulations, preserving
  timing assertions and reporting limitations explicitly.

## 3. Key Features

| Feature | Current implementation |
|---|---|
| Host interface | One outstanding 64-bit READ or WRITE transaction; request/response ready-valid fields |
| Addressing | 24-bit `{bank, row, column}` logical address |
| SDRAM commands | Initialization, ACTIVE, READ, WRITE, PRECHARGE, AUTO REFRESH, and LOAD MODE |
| Bank policy | Four-bank open-row tracking; row hit, idle-bank, and row-conflict classification |
| Burst | Fixed BL4 sequential transfers at CL2 |
| Data path | Four x16 WRITE beats and four x16 READ captures, with per-byte DQM |
| Timing | Command-legality checks; per-bank tRAS(max) age, warning, and deadline indications |
| Refresh | Periodic request queue and scheduler-managed bank precharge, AUTO REFRESH, and recovery |
| Waveforms | Phase testbenches emit VCD files for optional GTKWave inspection |

## 4. SDRAM Device Specifications

The project configuration and RTL target the following device:

| Property | Value |
|---|---|
| Device | Micron MT48LC16M16A2FG-75-IT |
| Memory type | 256-Mbit x16 SDR SDRAM |
| Organization | 4 banks × 8192 rows × 512 columns × 16 bits |
| Address widths | Bank 2 bits, row 13 bits, column 9 bits |
| Data bus | x16; two DQM byte-mask signals |
| Controller clock target | 100 MHz (10 ns period) |
| Burst configuration | Length 4, sequential |
| CAS latency | 2 |
| Mode register value | `13'h022` |

The checked-in [Micron datasheet](docs/datasheets/micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf)
is the device reference. The 100 MHz clock and timing values in the package are
project configuration, not evidence of FPGA or board-level timing closure.

## 5. System Architecture

The current integrated top is `sdram_controller_top`. The command scheduler
owns command selection; timing legality is checked before commands are
accepted. The physical command stage maps the accepted command to SDRAM pins
without a pipeline stage. A descriptor slot and datapath provide the modeled
BL4 data transfer.

```mermaid
flowchart LR
    HOST[Host request / response]
    SDRAM[SDRAM device pins]

    subgraph TOP["sdram_controller_top"]
        INIT["sdram_init"]
        subgraph SCHED["sdram_command_scheduler"]
            DEC["sdram_address_decoder"]
            BANK["sdram_bank_manager"]
            TIMING["sdram_timing_controller"]
        end
        POLICY["sdram_command_approval_policy"]
        REFRESH["sdram_periodic_refresh_controller"]
        DESC["sdram_datapath_descriptor"]
        DP["sdram_datapath"]
        STAGE["sdram_command_output_stage"]
    end

    HOST -->|"host_request_t"| SCHED
    SCHED -->|"host_response_t"| HOST
    SCHED --> DEC
    DEC --> BANK
    BANK -->|"bank state / classification"| SCHED
    SCHED -->|"timing query and accepted command"| TIMING
    TIMING -->|"command allowed / violation"| SCHED
    SCHED -->|"scheduler state"| POLICY
    POLICY -->|"host / refresh / maintenance grants"| SCHED
    INIT -->|"initialization command / CKE"| SCHED
    REFRESH <-->|"request / ready / service done"| SCHED
    SCHED -->|"descriptor valid / payload"| DESC
    DESC -->|"stored descriptor"| DP
    DP -->|"DQ data / output enable / DQM"| SDRAM
    SDRAM -->|"DQ input"| DP
    SCHED -->|"command / bank / address"| STAGE
    STAGE -->|"cmd_ready / accepted"| SCHED
    STAGE -->|"CLK, CKE, CS#, RAS#, CAS#, WE#, BA, A, DQM"| SDRAM
```

The legacy `sdram_controller_top_legacy.sv` file also declares a module named
`sdram_controller_top`. It is retained for the Phase 6.5 compatibility
regression and has external timing-approval and datapath ports. Do not compile
it together with `sdram_controller_top.sv` in one elaboration.

## 6. Complete RTL Module Hierarchy

| Module | Role / instance in integrated top |
|---|---|
| `sdram_controller_top` | Integrated top-level host, controller, datapath, and SDRAM pin boundary |
| `sdram_init` | `initialization_controller`; power-up and SDRAM initialization sequence |
| `sdram_command_scheduler` | `command_scheduler`; host, initialization, refresh, and maintenance arbitration |
| `sdram_address_decoder` | `decoder` inside the scheduler |
| `sdram_bank_manager` | `bank_manager` inside the scheduler |
| `sdram_timing_controller` | `timing_controller` inside the scheduler |
| `sdram_datapath_completion_guard` | Internal scheduler guard for illegal or duplicate completion pulses |
| `sdram_datapath_command_guard` | Internal scheduler guard matching a pending descriptor to a READ/WRITE command |
| `sdram_command_approval_policy` | `command_approval_policy`; combinational class grants from reset, initialization, and scheduler state |
| `sdram_periodic_refresh_controller` | `periodic_refresh_controller`; interval tracking and queued refresh demand |
| `sdram_command_output_stage` | `physical_command_stage`; zero-pipeline SDRAM command/pin mapping |
| `sdram_datapath_descriptor` | `datapath_descriptor`; one-entry descriptor storage and cancellation gate |
| `sdram_datapath` | `datapath_engine`; WRITE serializer, READ capture, and DQ/DQM control |
| `sdram_controller_top` (legacy source) | Compatibility wrapper for the Phase 6.5 testbench; separate source set |

## 7. Host Request and Response Interface

The interface types are declared in `sdram_pkg.sv`. The top accepts a packed
`host_request_t` and returns a packed `host_response_t`.

| Field | Direction | Meaning |
|---|---|---|
| `request_valid` | Host to controller | A request is available |
| `read_not_write` | Host to controller | `1` selects READ; `0` selects WRITE |
| `address[23:0]` | Host to controller | `{bank,row,column}` |
| `write_data[63:0]` | Host to controller | Four x16 WRITE beats |
| `write_strobe[7:0]` | Host to controller | Active-high byte enables |
| `response_ready` | Host to controller | Host can consume the current response |
| `request_ready` | Controller to host | Request may be accepted on the rising edge |
| `response_valid` | Controller to host | Response fields are valid |
| `read_data[63:0]` | Controller to host | Assembled READ data; zero for WRITE responses |
| `error_status` | Controller to host | Unaligned-request or controller protocol error status |

Requests are accepted on `request_valid && request_ready`. The scheduler
handles one transaction at a time and holds a response until
`response_valid && response_ready`. Requests with nonzero `address[1:0]` are
rejected with an error response and no SDRAM command. The integrated top ties
the datapath error input low; this does not represent a physical-device error
detector.

## 8. Address Mapping

The decoder slices the 24-bit logical address as `{bank,row,column}`:

| Logical bits | Width | Field |
|---|---:|---|
| `[23:22]` | 2 | Bank |
| `[21:9]` | 13 | Row |
| `[8:0]` | 9 | Column |

The controller additionally requires `[1:0] == 2'b00` for request alignment.
The mapping and fixed device widths are implemented by
`sdram_address_decoder` and `sdram_pkg`.

## 9. READ and WRITE Operations

1. The scheduler captures an aligned host request and classifies its target
   bank/row.
2. If the bank is idle, it issues ACTIVE. If the requested row is already
   open, it proceeds to the column command. A row conflict requires PRECHARGE
   and a later ACTIVE, subject to timing approval.
3. Before a READ or WRITE command, the descriptor slot accepts and stores the
   bank, column, direction, and WRITE payload/strobes.
4. The scheduler checks the command against the timing controller. The
   accepted READ/WRITE handshake starts the datapath burst.
5. The datapath transfers four x16 beats. The scheduler captures READ data or
   reports completion/error and holds the host response until consumed.

The scheduler, bank manager, and timing controller update command history from
the accepted-command handshake, `cmd_valid && cmd_ready`. A descriptor may be
cancelled before its column command for maintenance; an accepted burst is not
cancelled.

## 10. Four-Beat Burst Architecture

The host payload is 64 bits, equal to four x16 SDRAM transfers. Beat 0 uses
the least-significant slice; subsequent beats advance by 16 bits per clock.

| Beat | Host data bits | Host strobe bits | DQ sampling/capture |
|---:|---|---|---|
| 0 | `[15:0]` | `[1:0]` | WRITE command edge / first READ data beat |
| 1 | `[31:16]` | `[3:2]` | Next clock |
| 2 | `[47:32]` | `[5:4]` | Second clock after beat 0 |
| 3 | `[63:48]` | `[7:6]` | Third clock after beat 0 |

For READ, the RTL waits the configured CL2 latency before capturing the four
input beats and assembling `read_data[63:0]` in the same low-beat-first order.
The testbench verifies this behavior against a bounded SDRAM model; it is not
an electrical sampling-margin demonstration.

## 11. SDRAM Timing and Refresh Management

The timing controller evaluates proposed commands and maintains bank/global
history. Current package values are candidates; the package marks timing
statuses `TIMING_PENDING`.

| Timing item | Implemented candidate |
|---|---:|
| tRCD | 2 cycles |
| tRP | 2 cycles |
| tRAS(min) | 5 cycles |
| tRC | 7 cycles |
| tRRD | 2 cycles |
| tRFC | 7 cycles |
| tWR | 2 cycles after reported final WRITE beat |
| tMRD | 2 cycles |
| tREFI | 781 cycles |
| READ-to-PRECHARGE | 4 cycles (`TREAD_PRECHARGE_CYCLES`) |
| tRAS(max) | 120,000 ns / 12,000 cycles at 100 MHz |

`sdram_init` performs the configured power-up wait, PRECHARGE ALL, two
AUTO REFRESH commands with recovery waits, LOAD MODE, and the mode-register
wait. During normal operation, the periodic refresh controller queues refresh
demand; the scheduler closes active banks legally, issues AUTO REFRESH, and
waits for recovery. Timing legality remains authoritative during refresh and
tRAS maintenance.

The tRAS(max) warning is per-bank at age 11,968, providing a 32-cycle lead
against the 12,000-cycle target. Phase 7.6 documents a conservative 25-cycle
integrated-top path under fixed internal datapath, internal approval, and
zero-backpressure command-stage assumptions; directed tests measured a maximum
of 18 cycles. **Overall status remains PARTIAL:** generic/legacy scheduler
inputs `dp_done`, maintenance approval, and `cmd_ready` can stall without a
finite bound. Universal tRAS(max) protection is not proven.

## 12. DQ and DQM Handling

The top drives the bidirectional x16 `sdram_dq` bus only when reset is released
and the datapath output-enable is asserted; otherwise the RTL releases the bus
to high impedance. READ data is sampled from the DQ input. DQM is two bits,
one per byte lane. For WRITE, each pair of active-high host strobes is
inverted into the active-high SDRAM mask for that beat. READ capture keeps
DQM unmasked.

The command output stage exposes active-low `CS#`, `RAS#`, `CAS#`, and `WE#`,
plus `BA`, `A`, `CKE`, `CLK`, and `DQM`. Its `cmd_ready` is an internal RTL
handshake condition; SDRAM itself has no command-ready pin.

## 13. Repository Folder Structure

```text
SDRAM_Controller_Project/
├── docs/                 Phase reports, architecture notes, datasheet, and consolidated guide
├── rtl/
│   ├── bank_management/  Per-bank state and open-row tracking
│   ├── common/           Device and timing packages
│   ├── controller/       Initialization integration, scheduler, timing, refresh, and pin control
│   ├── datapath/         Descriptor storage and physical burst datapath
│   ├── frontend/         Logical address decoder
│   └── initialization/   SDRAM initialization FSM
├── sim/
│   ├── icarus/           Icarus compiled outputs and environment smoke VCD
│   ├── logs/             Compile and simulation logs
│   ├── scripts/          Phase runners, generic Icarus runner, and XSim placeholder
│   └── waveforms/        Phase testbench VCD files
├── tb/
│   ├── bank_management/
│   ├── common/
│   ├── datapath/
│   ├── frontend/
│   ├── initialization/
│   ├── integration/
│   └── unit/
└── README.md
```

## 14. Technology Stack and Tools

- SystemVerilog RTL and self-checking testbenches.
- Icarus Verilog (`iverilog`) for compilation and VVP for simulation.
- Windows PowerShell phase runners.
- GTKWave for optional manual inspection of VCD outputs.
- `run_xsim.bat` is placeholder infrastructure; it does not invoke Vivado or
  XSim. The repository contains no UVM environment.

## 15. Installation and Setup

1. Install Icarus Verilog/VVP and GTKWave using your platform's trusted
   distribution and add their executable directories to `PATH`.
2. Open PowerShell in `SDRAM_Controller_Project`.
3. Confirm the tools are discoverable:

   ```powershell
   Get-Command iverilog, vvp, gtkwave
   ```

4. Run a focused test, for example:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\sim\scripts\run_phase7_6_timing_safety.ps1
   ```

## 16. Simulation and Regression Instructions

Run a single phase runner from the project directory by passing its script to
PowerShell. For example:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\sim\scripts\run_phase7_5_top_integration.ps1
```

The repository has 22 phase runners and one generic Icarus environment smoke
runner. A full run can be launched from PowerShell as follows:

```powershell
$failed = $false
foreach ($runner in (Get-ChildItem .\sim\scripts\run_phase*.ps1 | Sort-Object Name)) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $runner.FullName
    if ($LASTEXITCODE -ne 0) {
        $failed = $true
        Write-Error ("Runner failed: {0}" -f $runner.Name)
    }
}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\sim\scripts\run_icarus.ps1
if ($LASTEXITCODE -ne 0) {
    $failed = $true
    Write-Error "Generic Icarus environment smoke test failed."
}
if ($failed) {
    throw "One or more simulation runners failed."
}
```

Phase runners write logs under `sim/logs/` and VCDs under `sim/waveforms/`.
The runner checks the expected VCD for the suites that require one. See the
[GTKWave command guide](sim/gtkwave_commands.md) for every phase's run/open
commands. For example, after the Phase 7.6 runner:

```powershell
gtkwave .\sim\waveforms\phase7_6_timing_safety.vcd
```

Waveform viewing is for manual analysis; assertions and runner exit status
remain the regression result.

## 17. Verification Results

The latest Phase 7.6 verification report records the following results:

| Verification | Result |
|---|---|
| Whole-project Icarus regression | **PASS — 23/23 runners** |
| Phase 5 timing controller | **PASS — 621 checks**, including 500 randomized events |
| Phase 6 scheduler | **PASS — 1,132 checks** |
| Phase 6.5 top integration | **PASS — 96 checks** |
| Phase 7.5 complete top integration | **PASS — 906 checks** |
| Phase 7.6 timing-safety suite | **PASS — 134 checks** |
| `git diff --check` | **PASS** |

Phase 7.6's testbench PASS does not mean universal timing protection is
proven. Its overall engineering status is **PARTIAL**, as described above.
Simulation results are not FPGA or physical SDRAM validation.

## 18. Supported Functionality

- SDRAM power-up initialization and BL4/CL2 mode programming.
- Four-bank state tracking, row-hit/conflict classification, and legal
  PRECHARGE/ACTIVE scheduling.
- One outstanding host READ or WRITE request with a held response.
- Fixed four-beat x16 READ capture and WRITE serialization, including
  byte-lane masking.
- Periodic refresh request queuing and scheduler-managed refresh recovery.
- Timing legality checks updated from accepted commands and final WRITE-beat
  reporting.
- Bounded-model functional integration and self-checking waveform generation.

## 19. Known Limitations

- Timing values in `sdram_timing_pkg` are still marked pending project and
  datasheet approval. A configured value is not a timing sign-off.
- Phase 7.6 is **PARTIAL**. The generic scheduler path has unbounded external
  completion, maintenance-approval, and command-ready waits; no universal
  tRAS(max) guarantee is claimed.
- The Phase 7.2/7.5 SDRAM model is bounded (16 rows × 32 columns per bank) and
  is not a complete Micron timing model. It does not cover full device
  capacity or electrical behavior.
- No FPGA synthesis, FPGA I/O timing constraints, board-level STA, or test
  with physical SDRAM hardware has been completed. No FPGA board is selected.
- Mid-burst reset recovery and physical DQ setup/hold, skew, and signal
  integrity are not signed off.
- The controller is configured for this device and fixed BL4/CL2 operation;
  it is not a verified general-purpose multi-device controller.
- The legacy top is a compatibility wrapper with the same module name as the
  integrated top and uses external datapath/approval interfaces. Compile the
  two top variants in separate source sets.
- No UVM testbench, formal verification run, or XSim/Vivado flow is present.

## 20. Project Phase Completion Status

| Phase | Status |
|---|---|
| 0 | Tool/environment smoke test documented |
| 1–4 | Package, initialization, address decode, and bank-management regressions |
| 5 | Timing-legality controller; 621-check regression |
| 6–6.6 | Scheduler, refresh, approval, and command-stage integration |
| 7.0–7.4 | Architecture boundary, descriptor/datapath, READ, and host-response coverage |
| 7.5 | Bounded complete top integration; 906 checks |
| 7.6 | **PARTIAL** — bounded integrated-top path documented; generic path unbounded |
| 7.7 | **NOT SIGNED OFF** — hardware timing and universal tRAS(max) closure remain open |

The checked-in Phase 7.7 final-verification report predates the later Phase 7.6
verification report and contains conflicting regression/timing status. This
README uses the later Phase 7.6 report for current regression results; the
project remains not signed off.

## 21. Future Improvements

- Resolve and approve all timing-package values against the exact device
  speed-grade datasheet and applicable operating conditions.
- Define enforceable maximum latency or a safe abort/recovery contract for
  generic datapath completion, maintenance approval, and command acceptance.
- Complete FPGA implementation, I/O constraints, board timing analysis, and
  physical SDRAM testing.
- Expand the SDRAM model and scoreboards toward full address-space and
  timing-corner coverage.
- Add reset-during-transaction recovery verification and, if needed, a
  UVM-based verification environment.
- Reconcile historical phase reports with the later Phase 7.6 results.

## 22. Learning Outcomes

The project exercises SystemVerilog package/interface design, command
handshakes, bank and timing state tracking, refresh arbitration, four-beat
datapath design, byte-mask mapping, self-checking simulation, deterministic
regression, and evidence-based treatment of timing and hardware-signoff
limits.

## 23. Author and Acknowledgments

The repository does not identify an individual author or maintainer.
Acknowledgment: the Micron SDR SDRAM datasheet included under
[`docs/datasheets/`](docs/datasheets/) is the device reference used by the
project. Icarus Verilog, VVP, and GTKWave are the simulation and waveform
tools used by the documented flow.

## Documentation Index

- [Consolidated project documentation](docs/datasheets/sdram_controller_project_documentation.md)
- [Historical project configuration](docs/project_configuration.md) — contains early planning status; the RTL and later phase reports are authoritative for current implementation.
- [Phase 5 timing-controller report](docs/phase-5/phase_5_timing_controller.md)
- [Phase 6.6 baseline report](docs/phase-6/phase_6_6_baseline_report.md)
- [Phase 6.5 completion report](docs/phase-6/phase_6_5_completion_report.md)
- [Phase 7.0 architecture audit](docs/phase-7/phase_7_architecture.md)
- [Phase 7.1 verification report](docs/phase-7/phase_7_1_verification_report.md)
- [Phase 7.2 physical datapath audit](docs/phase-7/phase_7_2_physical_datapath_audit.md)
- [Phase 7.2 verification report](docs/phase-7/phase_7_2_verification_report.md)
- [Phase 7.3 READ datapath learning notes](docs/phase-7/phase_7_3_read_datapath_learning_notes.md)
- [Phase 7.3 verification report](docs/phase-7/phase_7_3_read_datapath_verification_report.md)
- [Phase 7.4 host-response audit](docs/phase-7/phase_7_4_host_response_audit.md)
- [Phase 7.4 verification report](docs/phase-7/phase_7_4_host_response_verification_report.md)
- [Phase 7.5 top-level architecture](docs/phase-7/phase_7_5_architecture.md)
- [Phase 7.5 verification report](docs/phase-7/phase_7_5_verification_report.md)
- [Phase 7.6 timing-safety audit](docs/phase-7/phase_7_6_timing_safety_audit.md)
- [Phase 7.6 tRAS(max) proof and assumptions](docs/phase-7/phase_7_6_tras_max_proof.md)
- [Phase 7.6 verification report](docs/phase-7/phase_7_6_verification_report.md)
- [Phase 7.7 final sign-off report](docs/phase-7/phase_7_7_final_signoff_report.md)
- [Phase 7.7 final verification report](docs/phase-7/phase_7_7_final_verification_report.md)
