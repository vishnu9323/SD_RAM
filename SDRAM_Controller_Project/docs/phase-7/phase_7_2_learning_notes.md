# Phase 7.2 — Physical Datapath Learning Notes

## Architecture and transfer contract

The physical datapath is integrated into `sdram_controller_top` without
changing the approved scheduler/Phase 5 event contract. The descriptor remains
the single source of buffered WRITE payload and strobes. Only an accepted,
matching column command (`dp_column_fire`) starts a burst. The datapath returns
the assembled READ result through the existing completion guard and scheduler
response register, and the final WRITE beat continues to drive the existing
Phase 5 write-burst accounting event.

The SDRAM interface is x16 with fixed sequential BL4 and CL2. Host words are
transferred low-beat-first: `[15:0]`, `[31:16]`, `[47:32]`, `[63:48]`.
WRITE DQM is active-high mask and is the inverse of each pair of active-high
host byte enables. READ capture samples the physical DQ bus at `n+2` through
`n+5`; READ keeps DQM low and never enables controller DQ output.

## Timing and ownership observations

- WRITE beat 0 is prepared while the matching WRITE command is pending and is
  sampled on the accepted command edge. The serializer advances only from the
  accepted `dp_column_fire`.
- READ data is assembled from four x16 samples. Completion follows the fourth
  sample and is consumed by the existing scheduler response path.
- The controller drives DQ only for WRITE. The SDRAM model drives DQ only for
  READ. Idle and reset release the resolved top-level bus.
- A stalled host response does not block maintenance: the integrated model
  observes bank precharge and AUTO REFRESH while the READ response remains
  stable.
- Response backpressure is still unbounded by contract. Fixed burst duration
  is not an unconditional host-response latency guarantee.

## Model scope

`tb_mt48lc16m16a2_model` is a controlled functional test model, not a complete
Micron device model. It decodes the physical command pins, models four banks
with a deliberately bounded 16-row by 32-column test store per bank, checks
active-row and mode-register use, models BL4 sequential bursts and CL2 READ
output timing, applies WRITE DQM byte masks, and includes the two-clock READ
DQM output-mask delay. The integration test validates the host-to-command/DQ-
to-response path with partial and full byte enables, same-bank and cross-bank
traffic, and refresh under response backpressure.

The model does not prove datasheet timing parameters, analog behavior, board
signal integrity, or full-device capacity. Its command-state checks are not a
replacement for Phase 5 timing verification or an FPGA timing-constraint
budget. The model's deterministic initial memory pattern exists only to make
byte-mask preservation observable in simulation.

## Verification discipline

Keep scheduler, Phase 5 timing, and electrical claims distinct. Functional
RTL simulation validates the implemented data path and interfaces; datasheet
review establishes nominal protocol sequencing; only a target FPGA/board
timing analysis can establish I/O setup/hold and electrical closure. The
current phase has no selected FPGA pad primitive, pin constraints, or board
timing budget, and it does not prove the tRAS(max) warning bound.

See [the Phase 7.2 verification report](phase_7_2_verification_report.md) for
the exact test results and known regression failures.
