# Phase 7.3 — SDRAM READ Datapath Audit

## Scope and finding

The Phase 7.3 request was audited against the checked-out RTL before changes.
The physical READ datapath already exists in `rtl/datapath/sdram_datapath.sv`
as part of the shared Phase 7.2 READ/WRITE burst engine. It was not necessary
or appropriate to add a second READ engine, DQ input, beat counter, or
completion owner. This Phase 7.3 work therefore adds focused standalone READ
verification and learning/verification documentation; it does not change RTL,
the approved Phase 7.1 contract, Phase 5 timing values, the scheduler, or host
response integration.

The requested exclusions for Phase 7.4/7.5 predate the current repository
state: Phase 7.2 already connected `dp_done` and `dp_read_data` through the
existing scheduler response path and top-level DQ interface. Phase 7.3 does
not extend or redesign that existing integration.

## Existing implementation

`sdram_datapath` contains one `beat_index` shared by its READ and WRITE
states, plus a two-bit `read_latency_count`. In `DP_IDLE`, a READ starts only
when the descriptor is busy, the stored direction is READ, and the accepted
matching-command event `dp_column_fire` is asserted. The engine enters
`DP_READ_WAIT`, loads `SDRAM_CAS_LATENCY`, clears the previous result, captures
beat 0 after the CL2 wait, then captures the remaining words in
`DP_READ_BURST`.

The captured words occupy ascending 16-bit slices of the 64-bit result:

| Beat | Capture edge | Result slice |
|---:|---|---|
| 0 | `n+2` | `[15:0]` |
| 1 | `n+3` | `[31:16]` |
| 2 | `n+4` | `[47:32]` |
| 3 | `n+5` | `[63:48]` |

`dp_done` asserts after beat 3. `DP_READ_HOLD` retains the result until the
scheduler samples completion at `n+6`; descriptor release is driven from that
same completion interface. The next accepted READ clears the prior result.

At the top, `dp_dq_in` is assigned from the resolved `sdram_dq` bus. The
top-level pad has one controller assignment, enabled only by `dp_dq_oe`.
The shared datapath raises OE for WRITE predrive/burst/hold states, not READ
states. During READ, the controller releases DQ for the SDRAM driver. The
datapath's READ/default DQM value is `2'b00` (both bytes unmasked); WRITE DQM
continues to use the inverted host strobe pairs.

## CAS latency and datasheet basis

A READ command selects a bank/column but does not put its first word on DQ
immediately. The SDRAM performs its internal column access; CAS latency is the
clock-edge interval from registering READ to the first returned data beat.
The programmed value is CL2. With the accepted READ edge named `n`, Micron
Rev. W Figure 20 (p.50) says output begins driving after `n+1` and is valid by
`n+2`. The contract therefore samples at `n+2` through `n+5`, one beat per
clock, and asserts completion only after the fourth sample. This differs from
WRITE, where the first input data beat is sampled on the accepted WRITE edge.

The same datasheet's -75 Table 12 (p.29) gives `tAC(CL2) <= 6 ns` and
`tOH >= 3 ns`; Table 12 also specifies a minimum CL2 clock period of 10 ns.
The arithmetic `10 ns - 6 ns = 4 ns` is only a nominal edge-to-valid remainder.
FPGA input setup/hold, board flight time, loading, clock/data skew, jitter,
and uncertainty are not available, so no electrical timing closure is
claimed. READ DQM is kept low; Micron assigns two-clock latency to READ output
masking, unlike the zero-clock WRITE input mask.

## DQ and completion boundaries

- The SDRAM model in the standalone test observes `dp_column_fire` with a
  busy READ descriptor, waits CL2, drives four consecutive beats, then
  releases its driver.
- The controller output enable remains low throughout READ, and the resolved
  bus must equal the model's known beat at every capture edge. An X/Z value
  fails the self-checking sample assertion.
- A `dp_column_fire` without a descriptor must not start a READ. Descriptor
  backpressure before fire must not start the model or alter the prior result.
- Duplicate fire attempts during a live burst must not restart or shorten its
  four-beat operation. Completion stays low until beat 3 and pulses once.
- The existing datapath has no explicit hardware-valid input for DQ and its
  top-level `dp_error` is tied low. Four-state X/Z rejection is therefore a
  simulation assertion/environment check, not a synthesizable means to
  diagnose physical signal integrity. A real device does not transmit a
  digital X/Z indication.

## Files and verification boundary

The focused additions are:

- `tb/datapath/tb_phase7_3_read_datapath.sv`
- `sim/scripts/run_phase7_3_read_datapath.ps1`

The test reuses the actual descriptor slot and shared datapath, with a
controlled pin-side READ model. It does not duplicate or change the top-level
host response path. No Phase 5 constants or scheduler behavior were changed.
The exact results and limits are in
[`phase_7_3_read_datapath_verification_report.md`](phase_7_3_read_datapath_verification_report.md).
