# Phase 6.6 Completion Report

## Executive Summary

**PHASE 6.6 — NOT COMPLETE**

The control-class approval policy and physical SDRAM command stage are implemented and tested. The original Phase 1 through Phase 6.5 baseline remains passing, and the added Phase 6.6 suite passed. The datapath still has no finite start, completion, final-write-beat, or host-response bounds, so the required bounded-operation contract and unconditional tRAS maximum protection remain blocked. The scheduler was not rewritten and Phase 7 was not started.

## Status Overview

| Area | Status | Result |
|---|---|---|
| Phase 1 through Phase 6.5 baseline | VERIFIED | 24,052 checks passed after the Phase 6.6 changes. |
| Original Phase 6 scheduler baseline | VERIFIED | 1,227 checks passed; the original scheduler testbench is unchanged. |
| Approval ownership and class policy | IMPLEMENTED AND TESTED | State-based host, refresh, and maintenance grants; 1,280 policy checks passed. |
| Normal timing legality | VERIFIED | Existing Phase 5 `timing_command_allowed` remains the scheduler's timing legality gate. No timing constants changed. |
| Physical command output stage | IMPLEMENTED AND TESTED | Micron command-bit mapping and direct command issue; 110 stage checks passed. |
| Top-level integration | IMPLEMENTED AND TESTED | Initialization, host command issue, external datapath interface, and periodic refresh integration; 99 checks passed. |
| Datapath bounded completion contract | BLOCKED | No finite downstream latency bounds, timeout, or safe abort/recovery protocol exists. |
| tRAS maximum guarantee | BLOCKED | The current eight-cycle warning lead is not sufficient evidence with unbounded datapath and response stalls. |
| Refresh and maintenance priority | VERIFIED | Fixed priority is tested for finite datapath scenarios; unconditional service is blocked by unbounded external stalls. |
| Physical board timing/electrical signoff | PENDING | RTL simulation does not establish clock forwarding, PCB skew, pin timing, or electrical compliance. |

## Baseline and Regression Results

The baseline was reproduced before Phase 6.6 RTL changes at 24,052 checks. The complete post-change run returned success for every runner:

| Regression | Checks | Result |
|---|---:|---|
| Phase 1 package smoke | 84 | VERIFIED |
| Phase 2 initialization | 157 | VERIFIED |
| Phase 3 address decoder | 1,042 | VERIFIED |
| Phase 4 bank manager | 20,721 | VERIFIED |
| Phase 5 timing controller | 621 | VERIFIED |
| Phase 6 scheduler | 1,227 | VERIFIED |
| Phase 6 periodic refresh integration | 54 | VERIFIED |
| Phase 6 scheduler architectural audit | 53 | VERIFIED |
| Phase 6.5 top-level integration | 93 | VERIFIED |
| Phase 6.6 approval policy | 1,280 | IMPLEMENTED AND TESTED |
| Phase 6.6 command output stage | 110 | IMPLEMENTED AND TESTED |
| Phase 6.6 top integration | 99 | IMPLEMENTED AND TESTED |
| **Total counted checks** | **25,541** | **VERIFIED** |

The Phase 6.6 approval/scheduler smoke test also completed successfully; that bench uses fatal assertions rather than a counted-check summary. The existing Phase 6.5 testbench was restored to its original instance name and run unchanged against the preserved legacy interface wrapper. The new Phase 6.6 integration compiles against the updated `sdram_controller_top`.

Icarus emitted the pre-existing timing-controller unpacked-array sensitivity and scheduler constant-select notices. They were non-fatal. Each new Phase 6.6 simulation generated a non-empty VCD waveform.

## Approval Policy

`sdram_command_approval_policy` now owns the three scheduler class grants. All are low during reset and before initialization. Host class grant is enabled in ARBITRATE and host states 2 through 8; refresh grant is enabled only in AUTO REFRESH query state 12; maintenance grant is enabled only in refresh PRECHARGE query, refresh bank scan, and tRAS PRECHARGE query states 9, 10, and 14. The classes are mutually exclusive.

The host grant does not itself accept a request. The scheduler's `request_ready` also requires ARBITRATE, no active host transaction, no initialization command, no pending refresh, no tRAS warning/deadline, and initialization completion. Phase 5 independently vets the proposed command for bank state and timing legality. Approval is sampled when the scheduler selects and locks a command; later class changes do not withdraw that locked command.

The policy is implemented as continuous state decodes. An initial `always_comb` version stalled Icarus at the first host ACTIVE issue; the equivalent continuous decode advanced through the integration and passed. This change did not alter the policy truth table or scheduler behavior.

## Datapath Contract and Limits

The scheduler interface distinguishes:

1. Host request acceptance: `request_valid && request_ready`.
2. Physical command issue: `cmd_valid && cmd_ready`.
3. Datapath start acceptance: `dp_start_valid && dp_start_ready`.
4. WRITE final beat: `dp_write_burst_complete` for `dp_bank`.
5. Operation completion: `dp_done`, with READ data/error valid then.
6. Host response generation and later response consumption.

The interface has no datapath implementation, burst counter, DQ driver/capture logic, transaction tag, timeout, abort, or reset-recovery protocol. `dp_start_ready`, `dp_done`, `dp_write_burst_complete`, and host `response_ready` have no specified maximum latency. A host operation can therefore stall indefinitely. A timeout cannot be added safely without specifying how an in-progress SDRAM operation is aborted or recovered.

The bounded contract document gives symbolic latency terms and READ/WRITE event diagrams. Its completion guarantee remains **BLOCKED** until a datapath owner supplies finite bounds or an approved abort/recovery design.

## Physical Command Interface

The new command stage maps the four-bit package encoding to `{CS#, RAS#, CAS#, WE#}` using the local Micron MT48LC16M16A2FG-75-IT Rev. W datasheet Table 14 (printed page 33). The package values match the table. Table 4 states SDRAM inputs are sampled on the positive edge of CLK.

The stage forwards CLK, uses initialization CKE, maps BA and A, passes external DQM while active, and forces DQM masked during reset/CKE low. Idle command pins carry NOP; reset, CKE-low, and invalid encoding select inhibit. DQ remains an external high-impedance boundary with no read or write timing implemented.

There is no command pipeline. `cmd_ready` is true when reset is released, CKE is active, and the command encoding is valid. `cmd_accepted`/`command_issued` is `cmd_valid && cmd_ready`, the same edge used by the scheduler's Phase 4/5 command history and the periodic refresh command timer. No duplicate issue occurs while command valid is held through the tested CKE-low suppression.

The stage does not model board clock delay, PCB skew, SDRAM electrical characteristics, or DQ timing. Those remain external signoff dependencies.

## tRAS Maximum Analysis

The project timing package sets `TRAS_MAX_NS` to 120,000 ns and `TARGET_CLOCK_PERIOD_PS` to 10,000 ps. The existing cycle conversion rounds up, giving 12,000 cycles. The Phase 5 tracker warns at 11,992 cycles, eight cycles before that limit. No timing value was changed.

The preserved Phase 6 scheduler audit verifies a real Phase 5 tRAS warning and deadline from an accepted ACTIVE command, without force/release. It also holds the datapath in `DP_WAIT` across the warning/deadline and confirms that the scheduler does not issue an illegal PRECHARGE. Once completion/response permits arbitration, a legal maintenance PRECHARGE is selected and held stably under command backpressure.

The eight-cycle lead is not proven sufficient. The current scheduler waits for datapath completion and host response consumption before maintenance arbitration, and Phase 5 waits for final WRITE beat/tWR or READ-to-PRECHARGE timing. Since those external event times are unbounded, the required warning lead has no finite upper bound under the current contract. The existing threshold is preserved and unconditional tRAS maximum protection remains **BLOCKED**.

## Refresh and Maintenance Arbitration

At arbitration the implemented priority is initialization, pending refresh, tRAS warning/deadline maintenance, then host admission. A refresh request can be recorded during a busy datapath operation; the scheduler does not interrupt that accepted operation. Once it returns to arbitration, a queued refresh closes banks with Phase 5-legal PRECHARGE and then waits for all banks idle and Phase 5 approval before AUTO REFRESH. `refresh_service_done` is separate from AUTO REFRESH acceptance and follows recovery.

The Phase 6 refresh integration test checks request backpressure, pending/repeated requests, exact-once AUTO REFRESH issue, completion pulses, and preservation of an accepted host request. The Phase 6.6 top test checks that periodic refresh does not interrupt a held datapath operation and then observes maintenance and refresh grants/commands after it completes. These finite scenarios passed.

Unconditional refresh/maintenance completion is not guaranteed if datapath completion or host response consumption can stall indefinitely. The conditional fairness requirement is documented in `phase_6_6_maintenance_arbitration.md`.

## Assertion and Test Coverage

- Policy tests exhaust all 16 scheduler states across reset/initialization combinations and add 256 deterministic LFSR samples. They check reset gating, class truth tables, and mutual exclusion.
- Command-stage tests cover all nine command encodings, CLK/CKE/BA/A/DQM mapping, reset and idle pins, invalid encodings, CKE-low suppression, held command inputs, and exactly-once issue.
- Integration tests check pre-initialization host blocking, initialization commands on the physical pins, host READ/WRITE paths, datapath handshakes and completion response, DQ non-driving, periodic refresh, maintenance/refresh grant states, and repeated refresh completion.
- Preserved scheduler tests cover command lock/stability under approval and command backpressure, refresh request preservation, reset state behavior, and real tRAS warning/deadline behavior.

These are self-checking directed and deterministic randomized testbench assertions. They are not formal proofs and do not replace a bounded datapath contract or physical implementation signoff.

## Files and Artifacts

RTL added/updated:

- `rtl/controller/sdram_command_approval_policy.sv`
- `rtl/controller/sdram_command_output_stage.sv`
- `rtl/controller/sdram_controller_top.sv`
- `rtl/controller/sdram_controller_top_legacy.sv` for replay of the original Phase 6.5 wrapper interface

Tests and runner:

- `tb/unit/tb_sdram_command_approval_policy.sv`
- `tb/unit/tb_sdram_command_output_stage.sv`
- `tb/unit/tb_sdram_approval_scheduler_smoke.sv`
- `tb/integration/tb_phase6_6_integration.sv`
- `sim/scripts/run_phase6_6.ps1`

Documentation:

- `docs/phase_6_6_baseline_report.md`
- `docs/phase_6_6_approval_policy.md`
- `docs/phase_6_6_datapath_bounded_contract.md`
- `docs/phase_6_6_physical_command_interface.md`
- `docs/phase_6_6_tras_maximum_proof.md`
- `docs/phase_6_6_maintenance_arbitration.md`
- `docs/phase_6_6_architecture_proposal.md`

Compile logs, simulation logs, and waveforms are in `sim/logs/` and `sim/waveforms/`, respectively.

## Exit Criteria

| Exit criterion | Status | Evidence / blocker |
|---|---|---|
| Existing 24,052 checks preserved | VERIFIED | Full Phase 1–6.5 regression passed. |
| Original scheduler 1,227 checks preserved | VERIFIED | Original testbench unchanged and passed. |
| Approval ownership and generation | IMPLEMENTED AND TESTED | State decode and 1,280 checks. |
| Datapath bounded contract and external assumptions | BLOCKED | No finite start/completion/write-beat/response bounds or abort recovery. |
| Physical command output and issue semantics | IMPLEMENTED AND TESTED | Micron mapping, 110 stage checks, 99 top checks. |
| tRAS warning lead mathematically justified | BLOCKED | Unbounded operation/response terms; eight cycles remain unproven. |
| Refresh/maintenance priority | VERIFIED | Directed refresh and scheduler audit regressions passed under finite scenarios. |
| Reset and command backpressure | VERIFIED | Policy/stage and scheduler reset/backpressure tests passed. |
| Full regression | VERIFIED | 25,541 counted checks plus smoke assertions passed. |
| `git diff --check` | VERIFIED | Completed with no whitespace errors; only existing Git line-ending notices were printed. |

## Recommendation

Do not declare Phase 6.6 complete. Before Phase 7 implementation, the datapath owner must define finite start, burst completion, READ capture, WRITE final-beat, host response, and reset-recovery contracts. Then calculate and test an adequate tRAS warning lead and document the system fairness assumptions. No Phase 7 work was performed here.
