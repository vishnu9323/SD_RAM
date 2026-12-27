# GTKWave Commands

These commands are for Windows PowerShell. Run them from the
`SDRAM_Controller_Project` directory (the directory containing `rtl`, `sim`,
and `tb`). If your terminal is at the repository root, enter the project
directory first:

```powershell
Set-Location .\SDRAM_Controller_Project
```

Make sure Icarus Verilog (`iverilog` and `vvp`) and GTKWave (`gtkwave`) are
installed and available on `PATH`. Each runner compiles and runs its testbench;
the GTKWave command opens the resulting VCD. Run the two commands for a
waveform in order, and check the simulation result before analyzing it.

## Phase 1

```powershell
.\sim\scripts\run_phase1.ps1
gtkwave .\sim\waveforms\phase1_package_smoke.vcd
```

## Phase 2 — Initialization

```powershell
.\sim\scripts\run_phase2.ps1
gtkwave .\sim\waveforms\phase2_init.vcd
```

## Phase 3 — Address decoder

```powershell
.\sim\scripts\run_phase3.ps1
gtkwave .\sim\waveforms\phase3_address_decoder.vcd
```

## Phase 4 — Bank manager

```powershell
.\sim\scripts\run_phase4.ps1
gtkwave .\sim\waveforms\phase4_bank_manager.vcd
```

## Phase 5 — Timing controller

```powershell
.\sim\scripts\run_phase5.ps1
gtkwave .\sim\waveforms\phase5_timing_controller.vcd
```

## Phase 6 — Command scheduler and refresh

Run the Phase 6 suite once; it produces three VCD files. Open each one with
the corresponding GTKWave command:

```powershell
.\sim\scripts\run_phase6.ps1
gtkwave .\sim\waveforms\phase6_command_scheduler.vcd
gtkwave .\sim\waveforms\phase6_refresh_integration.vcd
gtkwave .\sim\waveforms\phase6_scheduler_arch_audit.vcd
```

## Phase 6.5 — Top-level integration

```powershell
.\sim\scripts\run_phase6_5.ps1
gtkwave .\sim\waveforms\phase6_5_top_level_integration.vcd
```

## Phase 6.6 — Approval and command output

Run the Phase 6.6 suite once; it produces four VCD files:

```powershell
.\sim\scripts\run_phase6_6.ps1
gtkwave .\sim\waveforms\phase6_6_approval_policy.vcd
gtkwave .\sim\waveforms\phase6_6_command_output_stage.vcd
gtkwave .\sim\waveforms\phase6_6_approval_scheduler_smoke.vcd
gtkwave .\sim\waveforms\phase6_6_integration.vcd
```

## Phase 7.0 — Architecture audit

This audit also covers the documented Phase 7.2 datapath integration boundary:

```powershell
.\sim\scripts\run_phase7_0.ps1
gtkwave .\sim\waveforms\phase7_0_architecture_audit.vcd
```

## Phase 7.1 — Datapath descriptor and integration

Phase 7.1.1 and 7.1.2 share the descriptor testbench and waveform.

```powershell
.\sim\scripts\run_phase7_1_1.ps1
gtkwave .\sim\waveforms\phase7_1_1_descriptor.vcd
```

```powershell
.\sim\scripts\run_phase7_1_3.ps1
gtkwave .\sim\waveforms\phase7_1_3_matching.vcd
```

```powershell
.\sim\scripts\run_phase7_1_4.ps1
gtkwave .\sim\waveforms\phase7_1_4_completion.vcd
```

```powershell
.\sim\scripts\run_phase7_1_5.ps1
gtkwave .\sim\waveforms\phase7_1_5_top.vcd
```

## Phase 7.2 — Physical datapath

```powershell
.\sim\scripts\run_phase7_2_1.ps1
gtkwave .\sim\waveforms\phase7_2_1_dq.vcd
```

```powershell
.\sim\scripts\run_phase7_2_2.ps1
gtkwave .\sim\waveforms\phase7_2_2_write.vcd
```

```powershell
.\sim\scripts\run_phase7_2_3.ps1
gtkwave .\sim\waveforms\phase7_2_3_read.vcd
```

```powershell
.\sim\scripts\run_phase7_2_4.ps1
gtkwave .\sim\waveforms\phase7_2_4_event.vcd
```

The modeled top-level integration test is available through either runner;
both write `phase7_2_top_integration.vcd`:

```powershell
.\sim\scripts\run_phase7_2_top_integration.ps1
gtkwave .\sim\waveforms\phase7_2_top_integration.vcd
```

## Phase 7.3 — READ datapath

```powershell
.\sim\scripts\run_phase7_3_read_datapath.ps1
gtkwave .\sim\waveforms\phase7_3_read_datapath.vcd
```

## Phase 7.4 — Host response

```powershell
.\sim\scripts\run_phase7_4_host_response.ps1
gtkwave .\sim\waveforms\phase7_4_host_response.vcd
```

## Phase 7.5 — Complete top-level integration

This runner uses the same modeled top-level testbench as Phase 7.2 and
regenerates `phase7_2_top_integration.vcd`.

```powershell
.\sim\scripts\run_phase7_5_top_integration.ps1
gtkwave .\sim\waveforms\phase7_2_top_integration.vcd
```

## Phase 7.6 — Timing safety

```powershell
.\sim\scripts\run_phase7_6_timing_safety.ps1
gtkwave .\sim\waveforms\phase7_6_timing_safety.vcd
```

Phase 7.7 is a documentation/sign-off phase and does not have a simulation
runner. To list VCD files currently present:

```powershell
Get-ChildItem .\sim\waveforms\*.vcd | Select-Object -ExpandProperty Name
```
