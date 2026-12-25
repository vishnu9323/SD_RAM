# SDRAM Controller Project

## Current status

- Target: Micron MT48LC16M16A2FG-75-IT, x16 SDR SDRAM, four banks, 100 MHz, BL4 sequential, CL2.
- Phases 1–6.6: the recorded regression baseline is 25,541 passing checks; see [`docs/phase6_6_baseline_report.md`](docs/phase6_6_baseline_report.md).
- Phase 7.0: architecture review and interface contract are documented. The Phase 7.0 boundary test passes 35 checks and observes 7 physical command handshakes. It does not implement SDRAM data transfer.
- Phase 7.1: the logical datapath interface is implemented and integrated. A 19-check top-level test, descriptor/cancellation/matching/completion unit tests, and the 35-check Phase 7.0 boundary test pass. Physical DQ transfer remains out of scope.
- Phase 7 data path: not implemented. The current top-level DQ bus is undriven. The existing eight-cycle tRAS(max) warning lead remains unproven.
- Phase 7.2 is blocked until separate explicit approval.

## Phase 7.0 files

- [Architecture audit](docs/phase7_architecture.md)
- [Proposed host/datapath interface contract](docs/phase7_interface_contract.md)
- [Risk register](docs/phase7_risk_register.md)
- [Learning notes](docs/phase7_learning_notes.md)

## Phase 7.1 files

- [Interface audit](docs/phase7_1_interface_audit.md)
- [Learning notes](docs/phase7_1_learning_notes.md)
- [Verification report](docs/phase7_1_verification_report.md)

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
