# Phase 7.7 — Final SDRAM Controller Sign-Off

## Final Conclusion

# NOT SIGNED OFF

The repository has substantial functional RTL and Icarus verification evidence,
but the evidence does not satisfy the project's final sign-off requirements.
Phase 7.6 timing-safety/tRAS(max) completion is absent, timing constants remain
pending, the legacy Phase 6 and Phase 6.5 failures remain, and FPGA/board
static timing closure has not been performed.

This is not "fully verified" and is not "functionally verified with open
hardware limitations" because an unresolved legacy functional/backpressure
failure and an unproved tRAS(max) safety result remain release-blocking.

## Verification Basis

The following suites were rerun for this final audit without changing
functional assertions or waveform output:

| Suite | Actual result |
|---|---|
| Initialization | PASS — no exact check count is printed by the existing testbench |
| Phase 5 timing controller | PASS — 621 checks plus 500 randomized events |
| Address decoder | PASS — 1042 checks |
| Bank manager | PASS — 20,721 checks plus 1000 randomized events |
| Package smoke | PASS |
| Phase 7.1.1 descriptor/cancellation | PASS — 26 checks |
| Phase 7.1.3 matching | PASS — 15 checks |
| Phase 7.1.4 completion guard | PASS — 8 checks |
| Phase 7.1.5 top integration | PASS — 32 checks |
| Phase 7.2.1 DQ interface | PASS — 13 checks |
| Phase 7.2.2 WRITE serializer | PASS — 191 checks |
| Phase 7.2.3 READ capture | PASS — 36 checks |
| Phase 7.2.4 event integration | PASS — 809 checks |
| Phase 7.2.6/7.5 top scoreboard | PASS — 906 checks |
| Phase 7.3 READ datapath | PASS — 192 checks |
| Phase 7.4 host response | PASS — 326 checks |
| Phase 6.6 approval policy | PASS — 1280 checks, 256 randomized states |
| Phase 6.6 command output stage | PASS — 110 checks |
| Phase 6.6 approval/scheduler smoke | PASS |
| Phase 6.6 integrated top | PASS — 361 checks, 13 physical commands, 4 refresh commands |

The Phase 7.2.6 log was extended to the Phase 7.5 906-check run. It includes
8 deterministic randomized writes, 16 randomized reads, and 2 unaligned error
responses.

## Remaining Failures

| ID | Test | Result | Classification |
|---|---|---|---|
| F1 | Legacy Phase 6 scheduler | FAIL | The test's WRITE response expects nonzero `dp_read_data`, contrary to the approved zero-data convention. Its original check 152 refresh/arbitration assumption is also incompatible with independent maintenance. Assertions were preserved. |
| F2 | Legacy Phase 6.5 top | Unresolved; no clean Icarus elaboration | The original testbench declares output-port variables as `reg` in places where the current top is driven by continuous RTL. This is a legacy compatibility/elaboration defect. The historical "command valid dropped during backpressure" assertion was not weakened or removed. |

The legacy failure output was not hidden or modified.

## tRAS(max) and Timing Safety

The repository's Phase 6.5 and Phase 6.6 documents explicitly state:

- tRAS(max) is 120 us / 12,000 clocks at 100 MHz.
- A warning exists at age 11,992.
- The implementation has no finite maximum for datapath start, operation
  completion, host response consumption, approval, or command-stage readiness.
- Therefore the eight-clock warning lead is not a proven sufficient margin.
- tRAS(max) protection is BLOCKED.

No Phase 7.6 audit, proof, or verification report exists in the repository.
No timing constant was changed for this sign-off.

Conclusion: tRAS(max) safety is **not proven**.

## RTL Quality

Icarus Verilog elaborated the integrated top with the available RTL and test
sources. It reported Icarus limitations and sensitivity warnings in the timing
controller and one testbench-width issue.

The Phase 7.4 testbench width warning was corrected:

- Initialization command uses an explicit 4-bit `4'b0111`.
- Initialization bank uses `2'b00`.
- Initialization address uses `13'd0`.
- The Phase 7.4 suite passes after this correction.

Icarus also reports:

- `@*` sensitivity warnings for timing-controller arrays.
- "constant selects in always_* processes" limitations for datapath/scheduler
  constant indexed selects.
- Dangling input warnings in a partial DQ-interface test that instantiates only
  `reset_n` and `sdram_dq`.

No latch, multiple-driver, or combinational-loop finding was established by
the available tools. This is not a substitute for Verilator/Yosys or a
commercial synthesis/lint result.

Verilator and Yosys are unavailable. No synthesis run or synthesis netlist
was produced.

## Datapath and Interface Findings

Implemented and functionally verified:

- 99-bit host request and 67-bit host response structures.
- `{bank,row,column}` address mapping.
- Aligned-only host BL4 policy.
- One-slot host operation and datapath descriptor.
- One-slot host response register.
- WRITE four-beat serialization and DQM mapping.
- READ CL2 four-beat capture and low-beat-first assembly.
- DQ OE pad ownership and reset/idle release.
- Exactly-one response storage and consumption under backpressure.
- Periodic refresh independent of response consumption.
- Initialization sequence through the current top.
- Read-after-write scoreboard for a bounded 4-bank/16-row/32-column model.

Known limitations:

- Top-level `dp_error` is tied low.
- No synthesizable physical DQ-valid/error detector exists.
- Reset is quiescent-only.
- Host response ready and datapath ready are unbounded.
- Full 8192-row/512-column memory behavior is not exhaustively modeled.
- Legacy armed-descriptor maintenance preemption lacks a dedicated physical-top
  directed closure test.

## Datasheet and Hardware Status

Simulation uses the local Micron -75 datasheet audit for CL2, BL4, DQM, command
timing, and candidate timing values. It does not prove physical compliance.

Open hardware items:

- No FPGA target, vendor I/O primitives, pin assignments, or board part selected.
- No `.xdc`, `.sdc`, `.qsf`, `.ucf`, or equivalent constraints.
- No FPGA clock constraint or clock/DDRx implementation.
- No board trace delays or skew budget.
- No DQ/DQM setup/hold closure.
- No READ output/FPGA input-delay analysis.
- No WRITE data/DQM setup/hold analysis.
- No SDRAM-clock/CKE/command timing closure.
- No tRAS maximum enforcement proof.
- No production temperature/refresh policy confirmed.
- No board-level reset/powerup startup evidence.

## Final Module Hierarchy

```text
host_request_t
    -> sdram_controller_top
        -> sdram_init
        -> sdram_address_decoder
        -> sdram_bank_manager
        -> sdram_command_scheduler
            -> sdram_timing_controller
        -> sdram_periodic_refresh_controller
        -> sdram_command_approval_policy
        -> sdram_command_output_stage
        -> sdram_datapath_descriptor
        -> sdram_datapath
        -> resolved sdram_dq pad
    -> host_response_t
```

## Release Gates

Before a future sign-off attempt, all of the following must be closed:

1. Create and pass Phase 7.6 timing-safety verification.
2. Define and prove finite datapath, response, approval, command-ready, and
   host-latency bounds, or add an approved abort/recovery policy.
3. Resolve or explicitly release the legacy Phase 6 and Phase 6.5 failures.
4. Approve timing constants and datasheet operating conditions.
5. Add FPGA target constraints and vendor I/O integration.
6. Execute synthesis and FPGA static timing analysis.
7. Add board-level DQ/DQM setup/hold and clock/skew budget evidence.
8. Verify armed-descriptor refresh preemption in the physical top.
9. Decide the reset-active-transaction policy and test only approved quiescent
   reset until a safe recovery protocol exists.

