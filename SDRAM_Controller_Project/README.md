# SDRAM Controller Project

## Current status

- Target: Micron MT48LC16M16A2FG-75-IT, x16 SDR SDRAM, four banks, 100 MHz, BL4 sequential, CL2.
- Phases 1–6.6: the historical recorded regression baseline is 25,541 checks; it was not rerun wholesale for Phase 7.7. See [`docs/phase_6_6_baseline_report.md`](docs/phase_6_6_baseline_report.md).
- Phase 7.0: architecture review and interface contract are documented. The Phase 7.0 boundary test passes 35 checks and observes 7 physical command handshakes. It does not implement SDRAM data transfer.
- Phase 7.1: the logical datapath interface is implemented and integrated; see the [Phase 7.1 verification report](docs/phase_7_1_verification_report.md).
- Phase 7.2: the physical DQ/DQM datapath is integrated and functionally verified against a bounded SDRAM model. The model verifies BL4/CL2 transfers and byte-mask readback; it does not establish electrical timing closure or tRAS(max) protection.
- Phase 7.3: dedicated standalone READ datapath verification is added. READ capture already existed in the shared Phase 7.2 engine; the 192-check test verifies CL2 timing, beat assembly, DQ ownership, patterns, and completion without duplicating RTL.
- Phase 7.4: host response delivery reuses the scheduler's existing one-entry response register. Successful READ responses retain the captured data; WRITE and datapath-error responses return zero data. The focused response suite passes 326 checks, the bounded physical-model integration passes 759 checks, and all four Phase 6.6 testbenches pass against the current RTL.
- Phase 7.5: complete top-level integration coverage is documented and the bounded modeled top test includes a read-after-write memory scoreboard plus deterministic randomized traffic. The Phase 7.5 integration run passes 906 checks.
- Phase 7.7 final sign-off: **NOT SIGNED OFF**. Functional RTL simulation evidence is substantial, but tRAS(max), FPGA/board timing, legacy failures, and hardware sign-off remain open.
- Known legacy failures remain: the Phase 6 scheduler bench's WRITE-response assertion expects nonzero `dp_read_data`, contrary to the approved zero-data convention; before that correction the same bench failed at check 152 because it expected arbitration to remain idle while refresh was pending. The Phase 6.5 legacy top command-backpressure assertion also remains unresolved. No legacy assertions were changed. See the [Phase 7.2 verification report](docs/phase_7_2_verification_report.md) and [Phase 7.4 verification report](docs/phase_7_4_host_response_verification_report.md).

## Phase 7.0 files

- [Architecture audit](docs/phase_7_architecture.md)
- [Proposed host/datapath interface contract](docs/phase_7_interface_contract.md)
- [Risk register](docs/phase_7_risk_register.md)
- [Learning notes](docs/phase_7_learning_notes.md)

## Phase 7.1 files

- [Interface audit](docs/phase_7_1_interface_audit.md)
- [Learning notes](docs/phase_7_1_learning_notes.md)
- [Verification report](docs/phase_7_1_verification_report.md)

## Phase 7.2 files

- [Physical datapath audit and implementation outcomes](docs/phase_7_2_physical_datapath_audit.md)
- [Learning notes](docs/phase_7_2_learning_notes.md)
- [Verification report](docs/phase_7_2_verification_report.md)

Run the bounded SDRAM model integration test from this project directory in
Windows PowerShell:

```powershell
.\sim\scripts\run_phase7_2_top_integration.ps1
```

The runner writes compile and simulation logs under `sim/logs/`. The
integration model is a functional test aid, not a full Micron timing model or
an electrical sign-off environment.

## Phase 7.3 READ verification

- [Audit](docs/phase_7_3_read_datapath_audit.md)
- [Learning notes](docs/phase_7_3_read_datapath_learning_notes.md)
- [Verification report](docs/phase_7_3_read_datapath_verification_report.md)

Run the standalone READ datapath test from the project directory in Windows
PowerShell:

```powershell
.\sim\scripts\run_phase7_3_read_datapath.ps1
```

## Phase 7.4 host response

- [Audit and architecture](docs/phase_7_4_host_response_audit.md)
- [Learning notes](docs/phase_7_4_host_response_learning_notes.md)
- [Verification report](docs/phase_7_4_host_response_verification_report.md)

Run the focused scheduler response-protocol suite from the project directory
in Windows PowerShell:

```powershell
.\sim\scripts\run_phase7_4_host_response.ps1
```

The bounded physical-model integration is also rerun with WRITE-response
zero-data assertions by
`.\sim\scripts\run_phase7_2_top_integration.ps1`. Neither Phase 7.4 test
uses waveform verification or generates a VCD.

## Phase 7.5 complete top-level integration

- [Top-level integration audit](docs/phase_7_5_top_level_integration_audit.md)
- [Architecture](docs/phase_7_5_architecture.md)
- [Learning notes](docs/phase_7_5_learning_notes.md)
- [Verification report](docs/phase_7_5_verification_report.md)

Run the complete bounded top-level integration scoreboard:

```powershell
.\sim\scripts\run_phase7_5_top_integration.ps1
```

## Phase 7.7 final sign-off

- [Final sign-off report](docs/phase_7_7_final_signoff_report.md)
- [Final architecture](docs/phase_7_7_final_architecture.md)
- [Final verification report](docs/phase_7_7_final_verification_report.md)

Final conclusion: **NOT SIGNED OFF**.

## Run the Phase 7.0 boundary test

From this project directory in Windows PowerShell:

```powershell
.\sim\scripts\run_phase7_0.ps1
```

The runner writes compile/simulation logs under `sim/logs/` and a VCD to `sim/waveforms/phase7_0_architecture_audit.vcd`.

To open the VCD in GTKWave from this project directory:

```powershell
gtkwave .\sim\waveforms\phase7_0_architecture_audit.vcd
```
