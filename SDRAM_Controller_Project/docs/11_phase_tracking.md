# 11 Phase Tracking

## Phase 0

STATUS: COMPLETE

Scope:

- Environment inspection
- Folder structure
- Documentation
- Simulation infrastructure
- Smoke-test validation
- Git configuration

Phase 1 begins only after explicit user approval. Phase 0 completion is recorded in `PHASE_0_COMPLETION_REPORT.md`.

## Phase 1

STATUS: COMPLETE

Scope:

- Shared device and command package
- Shared timing package
- Host request and response structures
- Package smoke test
- Phase 1 configuration documentation

Phase 2 begins only after explicit user approval.

## Phase 2

STATUS: COMPLETE

Scope:

- SDRAM initialization FSM
- Initialization command-request interface
- Power-up, PRECHARGE, refresh, mode-register, and wait sequences
- Independent initialization testbench
- Phase 2 simulation script and waveform

Phase 3 begins only after explicit user approval.

## Phase 3

STATUS: COMPLETE

Scope:

- Combinational logical-address decoder
- Independent directed, boundary, and random testbench
- Phase 3 simulation script and waveform

Phase 4 begins only after explicit user approval.

## Phase 4

STATUS: COMPLETE

Scope:

- Four-bank state and open-row tracking
- Combinational request classification
- Accepted ACTIVE/PRECHARGE command event updates
- Directed and reference-model randomized verification
- Phase 4 simulation script and waveform

Phase 5 begins only after explicit user approval.

## Phase 5

STATUS: COMPLETE

Scope:

- Command timing legality controller
- Command-history and write-completion tracking
- tRAS maximum monitoring
- Dedicated refresh-recovery status

## Phase 6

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
- See `PHASE_6_COMPLETION_REPORT.md` and `PHASE_6_POST_SIMULATION_AUDIT.md` for regression results and integration limits
