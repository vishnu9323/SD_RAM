# Phase 6.6 Baseline Report

## Baseline Result

The Phase 1-6.5 regression was rerun before any Phase 6.6 RTL changes on 2026-12-24. It passed **24,052 checks**. No Phase 6.6 RTL has been changed at the time of this report.

| Regression | Checks | Result | Simulation log |
|---|---:|---|---|
| Phase 1 package smoke | 84 | PASS | `sim/logs/phase1_simulation.log` |
| Phase 2 initialization | 157 | PASS | `sim/logs/phase2_simulation.log` |
| Phase 3 address decoder | 1,042 | PASS | `sim/logs/phase3_simulation.log` |
| Phase 4 bank manager | 20,721 | PASS | `sim/logs/phase4_simulation.log` |
| Phase 5 timing controller | 621 | PASS | `sim/logs/phase5_simulation.log` |
| Phase 6 scheduler baseline | 1,227 | PASS | `sim/logs/phase6_simulation.log` |
| Phase 6 periodic refresh integration | 54 | PASS | `sim/logs/phase6_refresh_integration_simulation.log` |
| Phase 6 scheduler architectural audit | 53 | PASS | `sim/logs/phase6_scheduler_arch_audit_simulation.log` |
| Phase 6.5 top integration | 93 | PASS | `sim/logs/phase6_5_top_level_simulation.log` |
| **Total** | **24,052** | **PASS** |  |

The original Phase 6 scheduler regression remains unchanged at 1,227 checks, 79 accepted commands, 27 host column commands, 3 AUTO REFRESH commands, and 3 refresh completion pulses. All pre-existing unit tests and the Phase 6.5 integration test passed.

## Source Inventory and Interfaces

- RTL modules: packages, initialization controller, address decoder, bank manager, timing controller, command scheduler, periodic refresh controller, and Phase 6.5 structural top wrapper.
- No datapath RTL, control-policy RTL, SDRAM command pin stage, or physical DQ interface exists.
- The scheduler's internal command boundary is `cmd_valid`, `cmd_ready`, `cmd_command`, `cmd_bank`, and `cmd_address`. Acceptance is exactly `cmd_valid && cmd_ready`.
- Phase 4 bank state and Phase 5 timing history both update from that same accepted command event.
- `sdram_command_t` is a four-bit `{CS#, RAS#, CAS#, WE#}` encoding. The local Micron Rev. W datasheet Table 14 (printed page 33) confirms the command truth table. It does not contain BA, address, or DQM; those are separate pins/fields.
- The existing top wrapper exposes the command boundary and timing approvals as external inputs/outputs. It does not yet map commands to physical pins.

## Approval Source Audit

No RTL producer exists for the scheduler's `host_timing_approved`, `refresh_timing_approved`, or `maintenance_timing_approved` inputs. Testbenches currently drive them. The scheduler consumes them as class gates:

- Host approval gates request admission and host PRECHARGE, ACTIVE, READ, and WRITE selection.
- Refresh approval gates AUTO REFRESH selection after banks are idle.
- Maintenance approval gates refresh PRECHARGE and tRAS maintenance PRECHARGE selection.
- Phase 5's separate internal `timing_command_allowed` is the command-legality result. It checks initialization, tRCD, tRP, tRAS minimum, tRC, tRRD, tWR, READ-to-PRECHARGE (current candidate `TREAD_PRECHARGE_CYCLES`), tRFC, tMRD, tREFI, and bank state. Class gates do not bypass it.

The existing class gate is sampled when the scheduler selects/registers a command. Once the scheduler enters command-present, it holds the command stable until the actual command handshake even if the approval input later changes.

## Datapath and Latency Audit

The scheduler exposes `dp_start_valid/ready`, operation fields, `dp_done`, READ data/error, and `dp_write_burst_complete`. It has no datapath instance, transaction tag, timeout, abort protocol, or maximum latency. `dp_start_ready`, `dp_done`, final write-beat reporting, host `response_ready`, and the prior external command `cmd_ready` can all stall without a specified bound. No unconditional bounded operation or tRAS maximum guarantee can be calculated from this contract.

The scheduler waits for datapath start acceptance and then `dp_done`; it emits a host response only after completion and waits for host response consumption before returning to arbitration. `dp_write_burst_complete` is a distinct final-write-beat event that starts Phase 5 tWR accounting.

## Command Stage and Reset Audit

The package's command enum directly encodes Micron's active-low command pins. Table 14 states that commands are sampled on the positive edge of CLK (Table 4 pin descriptions, printed page 16). SDRAM has no command-ready pin: a physical command stage can report its internal ready when it is able to present the stable command to the device for that edge. A direct combinational pin mapping can preserve the scheduler handshake without a staging cycle. Any added register stage would require command/timing history alignment and adds latency that must be proven.

There is no existing stage with physical CLK, CKE, CS#, RAS#, CAS#, WE#, BA, A, DQM, or DQ ports. The DQ path must remain an explicit external boundary; the Phase 6.6 command stage must not invent burst data timing. DQM is also controlled by the absent datapath.

Reset clears controller bookkeeping. It does not reset SDRAM internal state, so the system must establish a device state in which the initialization sequence is valid after reset.

## Baseline Warnings and Workspace State

- Existing Icarus `@*` sensitivity notices reference unpacked arrays in the Phase 5 timing controller.
- Existing Icarus reports a non-fatal constant-select notice in the scheduler `always_*` process.
- All regression process exit codes were zero. Compile logs and waveforms were regenerated by the existing runners.
- Phase 6.5 files and documentation are uncommitted in the shared workspace; this audit preserves them. The parent workspace `.vscode` path is unrelated and untouched.

## Baseline Verdict

**PASS: 24,052 checks.** The verified baseline is intact. The main Phase 6.6 dependencies are an approval owner/policy, a production datapath contract or bounded environment assumptions, and a physical command boundary. These are analyzed in the Phase 6.6 policy and interface documents before any RTL change.
