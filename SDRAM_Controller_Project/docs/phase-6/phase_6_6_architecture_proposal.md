# Phase 6.6 Architecture Record

## Baseline and Architectural Decision

The Phase 1 through Phase 6.5 baseline was reproduced at 24,052 checks before Phase 6.6 RTL changes. See [`phase_6_6_baseline_report.md`](phase_6_6_baseline_report.md).

The implementation follows the reviewed architecture:

1. `sdram_command_approval_policy` produces mutually exclusive state-class grants from reset, initialization completion, and scheduler state. Phase 5 `timing_command_allowed` remains the separate command legality gate.
2. `sdram_command_output_stage` maps the package's Micron command encoding to the physical command pins with no command pipeline. The existing scheduler handshake is the physical issue event.
3. `sdram_controller_top` now integrates the policy, command stage, initialization, scheduler, and periodic refresh source. It exposes external DQM and DQ boundaries without implementing the datapath.
4. The historical Phase 6.5 integration bench remains unchanged and is replayed against the separately preserved legacy-interface wrapper in `sdram_controller_top_legacy.sv`.
5. The Phase 5 tRAS warning threshold and all existing timing constants remain unchanged. Datapath and response latency are still unbounded, so neither unconditional bounded completion nor an unconditional tRAS maximum guarantee can be claimed.

## Verification

The new Phase 6.6 suite passed 1,489 explicit checks: 1,280 approval-policy checks, 110 command-stage checks, and 99 top integration checks. The scheduler-policy smoke test also completed successfully. All new tests save VCD waveforms in `sim/waveforms`; their compile and simulation logs are stored in `sim/logs`.

The combined Phase 1 through Phase 6.6 regression passed 25,541 counted checks, plus the scheduler-policy smoke test's fatal assertions. Detailed results and limitations are in [`phase_6_6_completion_report.md`](phase_6_6_completion_report.md).

## Open Dependencies

The datapath has no bounded `dp_start_ready`, `dp_done`, write-final-beat, or host-response consumption contract. There is no timeout/abort/recovery protocol. The physical command and approval interfaces are implemented, but Phase 6.6 exit criteria remain blocked until those contracts and a sufficient tRAS warning lead are established. No Phase 7 implementation was started.
