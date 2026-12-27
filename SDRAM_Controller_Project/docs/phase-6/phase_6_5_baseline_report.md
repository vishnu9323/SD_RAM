# Phase 6.5 Baseline Report

## Baseline Result

The working project at commit `913b499` was inspected before Phase 6.5 RTL changes. The complete existing regression passed. No Phase 6.5 RTL changes have been made at the time of this report.

| Phase / bench | Compile top | Checks | Result | Notes |
|---|---|---:|---|---|
| Phase 1 package smoke | `tb_package_smoke` | 84 | PASS | Package widths, encodings, fields, timing candidates and status flags. |
| Phase 2 initialization | `tb_sdram_init` | 157 | PASS | Power-up, PRECHARGE, two refreshes, mode register, waits and stalls. |
| Phase 3 decoder | `tb_sdram_address_decoder` | 1,042 | PASS | Directed, boundary and random address decoding. |
| Phase 4 bank manager | `tb_sdram_bank_manager` | 20,721 | PASS | Includes 1,000 random events. |
| Phase 5 timing controller | `tb_sdram_timing_controller` | 621 | PASS | Includes 500 random events and tRAS/tRFC checks. |
| Phase 6 scheduler baseline | `tb_sdram_command_scheduler` | 1,227 | PASS | 79 commands, 27 host column commands, 3 AUTO REFRESH commands, 3 service pulses. |
| Phase 6 refresh integration | `tb_sdram_refresh_integration` | 54 | PASS | 3 periodic requests, 3 AUTO REFRESH commands, 3 service pulses. |
| Phase 6 scheduler audit | `tb_sdram_scheduler_arch_audit` | 53 | PASS | All 16 reset encodings and real tRAS warning at age 11,992. |
| **Total** |  | **23,959** | **PASS** |  |

The original scheduler bench and all its 1,227 checks are unchanged.

## Project Inventory

### RTL

- Packages: `rtl/common/sdram_pkg.sv`, `rtl/common/sdram_timing_pkg.sv`.
- Initialization: `rtl/initialization/sdram_init.sv`.
- Address decode: `rtl/frontend/sdram_address_decoder.sv`.
- Bank tracking: `rtl/bank_management/sdram_bank_manager.sv`.
- Timing enforcement: `rtl/controller/sdram_timing_controller.sv`.
- Command scheduling: `rtl/controller/sdram_command_scheduler.sv`.
- Periodic refresh requests: `rtl/controller/sdram_periodic_refresh_controller.sv`.
- No controller top-level module or datapath RTL exists.

### Testbenches

- `tb/common/tb_package_smoke.sv`
- `tb/initialization/tb_sdram_init.sv`
- `tb/frontend/tb_sdram_address_decoder.sv`
- `tb/bank_management/tb_sdram_bank_manager.sv`
- `tb/unit/tb_sdram_timing_controller.sv`
- `tb/unit/tb_sdram_command_scheduler.sv`
- `tb/unit/tb_sdram_refresh_integration.sv`
- `tb/unit/tb_sdram_scheduler_arch_audit.sv`

### Scripts and configuration

- Regression scripts: `sim/scripts/run_phase1.ps1` through `run_phase6.ps1`.
- Shared Icarus runner: `sim/scripts/run_icarus.ps1`.
- Additional vendor launcher: `sim/scripts/run_xsim.bat`.
- Project/device configuration: `docs/project_configuration.md` and `rtl/common/*_pkg.sv`.
- Exact Micron Rev. W PDF: `docs/datasheets/micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf`.

## Exact Baseline Commands

All commands run from `C:\SD_RAM\SDRAM_Controller_Project`. Each listed PowerShell command performs both compilation and simulation and writes logs under `sim/logs`.

| Phase | Runner command | Compile command used by runner | Simulation command used by runner |
|---|---|---|---|
| 1 | `powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase1.ps1` | `iverilog -g2012 -Wall -s tb_package_smoke -o sim/icarus/phase1_package_smoke.vvp rtl/common/sdram_timing_pkg.sv rtl/common/sdram_pkg.sv tb/common/tb_package_smoke.sv` | `vvp sim/icarus/phase1_package_smoke.vvp` |
| 2 | `powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase2.ps1` | `iverilog -g2012 -Wall -s tb_sdram_init -o sim/icarus/phase2_init.vvp rtl/common/sdram_timing_pkg.sv rtl/common/sdram_pkg.sv rtl/initialization/sdram_init.sv tb/initialization/tb_sdram_init.sv` | `vvp sim/icarus/phase2_init.vvp` |
| 3 | `powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase3.ps1` | `iverilog -g2012 -Wall -s tb_sdram_address_decoder -o sim/icarus/phase3_address_decoder.vvp rtl/common/sdram_pkg.sv rtl/frontend/sdram_address_decoder.sv tb/frontend/tb_sdram_address_decoder.sv` | `vvp sim/icarus/phase3_address_decoder.vvp` |
| 4 | `powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase4.ps1` | `iverilog -g2012 -Wall -s tb_sdram_bank_manager -o sim/icarus/phase4_bank_manager.vvp rtl/common/sdram_pkg.sv rtl/bank_management/sdram_bank_manager.sv tb/bank_management/tb_sdram_bank_manager.sv` | `vvp sim/icarus/phase4_bank_manager.vvp` |
| 5 | `powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase5.ps1` | `iverilog -g2012 -Wall -s tb_sdram_timing_controller -o sim/icarus/phase5_timing_controller.vvp rtl/common/sdram_pkg.sv rtl/common/sdram_timing_pkg.sv rtl/controller/sdram_timing_controller.sv tb/unit/tb_sdram_timing_controller.sv` | `vvp sim/icarus/phase5_timing_controller.vvp` |
| 6 | `powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase6.ps1` | Three `iverilog -g2012 -Wall` compilations, tops `tb_sdram_command_scheduler`, `tb_sdram_refresh_integration`, and `tb_sdram_scheduler_arch_audit`; each includes both packages, decoder, bank manager, timing controller, scheduler, periodic controller, and its unchanged testbench. | `vvp` runs each corresponding `sim/icarus/phase6*.vvp` output. |

The phase-specific simulation logs are in `sim/logs/phase1_simulation.log` through `phase6_scheduler_arch_audit_simulation.log`. The baseline waveforms include the Phase 5 timing waveform and three Phase 6 waveforms.

## Baseline Warnings

- Phase 5 and Phase 6 compilation report Icarus `@*` sensitivity warnings because the timing controller reads unpacked arrays. Compilation and simulation exit codes are zero.
- Phase 6 compilation reports Icarus's non-fatal notice that constant selects in an `always_*` process are conservatively treated as selecting all bits.
- No baseline simulation failure or timeout occurred.
- `git diff --check` passed. The only pre-existing untracked path is the parent workspace `.vscode/` directory, outside `SDRAM_Controller_Project`.

## Existing Limitations and Baseline Decisions

- The command scheduler internally instantiates the Phase 3 decoder, Phase 4 bank manager, and Phase 5 timing controller. They must not be instantiated a second time by a top-level wrapper.
- Phase 2 initialization is a separate module and can be connected to the scheduler's initialization command interface.
- Periodic refresh is separate and can be connected to the scheduler request interface; its actual AUTO REFRESH command event must be derived from the shared command handshake.
- The three scheduler approval inputs have no non-testbench producers.
- There is no datapath RTL or bounded start/completion contract.
- The Phase 5 eight-cycle warning margin is not a guaranteed tRAS maximum protection margin under unbounded datapath, approval, response, or command backpressure.
- Timing candidates remain pending project sign-off. Micron tMRD table/note interpretation remains unresolved between the Table 13 two-clock value and its JEDEC/PC100 three-clock note.
- The scheduler's fallback path is covered, but its blocked PRECHARGE result is forced in the preserved unit bench; the real legal single-bank fallback commands are checked by Phase 5.

**Baseline verdict: PASS.** Phase 6.5 design work may proceed only at interfaces whose actual contracts are established. Missing approval policy or datapath guarantees remain explicit blockers.
