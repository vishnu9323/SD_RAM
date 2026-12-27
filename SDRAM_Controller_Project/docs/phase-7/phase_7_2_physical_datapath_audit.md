# Phase 7.2.0 — Physical Datapath Audit and Timing Review

## Status and scope

The Phase 7.2.0 audit itself was documentation-only. After the user's
approvals, Substep 7.2.1 added DQ pad wiring and focused interface tests, and
Substep 7.2.2 added a standalone WRITE serializer and directed tests. No
timing constant, approved interface contract, or legacy regression behavior
was changed. The approved `phase_7_interface_contract.md` remains authoritative
for the scheduler-to-datapath protocol.

The audit recommends implementing the physical datapath inside
`sdram_controller_top`, while preserving the existing scheduler-facing
descriptor, column-fire, completion, and write-burst-complete semantics. The
current top-level boundary exposes some of those datapath signals as external
test inputs; integrating a real datapath requires changing those top-level
ports to internal connections (and retaining observation outputs where
useful). This is an integration-boundary change, not a change to the approved
host request/response format or scheduler-to-datapath contract. Existing
testbenches that inject `dp_done` must be converted to controlled SDRAM models
or to focused boundary-level tests without weakening their checks.

## Repository inventory

The repository does not contain a module named `sdram_top`. The current
physical-controller integration point is
`rtl/controller/sdram_controller_top.sv`.

### RTL inspected

| Area | Files |
|---|---|
| Common definitions | `rtl/common/sdram_pkg.sv`, `rtl/common/sdram_timing_pkg.sv` |
| Initialization and address/bank state | `rtl/initialization/sdram_init.sv`, `rtl/frontend/sdram_address_decoder.sv`, `rtl/bank_management/sdram_bank_manager.sv` |
| Command scheduling and physical command pins | `rtl/controller/sdram_command_scheduler.sv`, `rtl/controller/sdram_command_output_stage.sv`, `rtl/controller/sdram_command_approval_policy.sv` |
| Timing and refresh | `rtl/controller/sdram_timing_controller.sv`, `rtl/controller/sdram_periodic_refresh_controller.sv` |
| Phase 7.1 descriptor and integration | `rtl/datapath/sdram_datapath_descriptor.sv`, `rtl/controller/sdram_controller_top.sv` |
| Historical wrapper | `rtl/controller/sdram_controller_top_legacy.sv` |

### Authoritative and related documentation inspected

- `docs/phase_7_interface_contract.md`
- `docs/phase_7_1_interface_audit.md`
- `docs/phase_7_1_learning_notes.md`
- `docs/phase_7_1_verification_report.md`
- `docs/phase_5_timing_controller.md`
- `docs/phase_6_5_datapath_contract.md`
- `docs/phase_6_6_datapath_bounded_contract.md`
- `docs/phase_7_risk_register.md`
- `docs/datasheets/micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf`

### Relevant verification surfaces inspected

- `tb/datapath/tb_sdram_datapath_descriptor.sv`
- `tb/datapath/tb_sdram_datapath_command_matching.sv`
- `tb/datapath/tb_sdram_datapath_completion_guard.sv`
- `tb/datapath/tb_sdram_datapath_write_serializer.sv`
- `tb/integration/tb_phase7_2_1_dq_interface.sv`
- `tb/integration/tb_phase7_1_5_top_integration.sv`
- `tb/integration/tb_phase7_0_architecture_audit.sv`
- `tb/integration/tb_phase6_6_integration.sv`
- `tb/integration/tb_sdram_controller_top_integration.sv`
- `tb/unit/tb_sdram_command_scheduler.sv`
- `sim/scripts/run_phase7_1_5.ps1`, `sim/scripts/run_phase7_0.ps1`,
  `sim/scripts/run_phase6_6.ps1`, `sim/scripts/run_phase6_5.ps1`

No FPGA I/O constraints or board timing-constraint files (`.xdc`, `.sdc`,
`.qsf`, `.ucf`, or `.pcf`) were found.

## Existing architecture and Phase 7.1 state

The following inventory records the Phase 7.2.0 audit baseline; later
substep-specific implementation outcomes are appended below. The host provides
a 64-bit payload and eight active-high byte enables. The
SDRAM is x16 with fixed sequential BL4, so each logical host operation becomes
four x16 data beats. The command scheduler chooses legal PRECHARGE, ACTIVE,
READ, WRITE, and AUTO REFRESH commands. It does not currently move data.

The current path is:

```text
host_request_t
    -> scheduler stores the host request and sequences commands
    -> descriptor handshake stores one operation
    -> matching accepted READ/WRITE command produces dp_column_fire
    -> external datapath inputs currently supply dp_done/read_data/error
    -> scheduler captures the result in its response register
    -> host_response_t
```

`sdram_datapath_descriptor` owns one accepted descriptor and holds direction,
bank, column, write payload, and strobes until cancellation or `dp_done`.
`dp_column_fire` is a combinational pulse for the exact accepted, matching
READ/WRITE command (`cmd_valid && cmd_ready`). The scheduler completion guard
accepts only the first `dp_done` after a live transfer and column fire. The
host response register is in the scheduler.

The top currently has:

- `sdram_dq` declared as `inout wire [15:0]`, but no RTL DQ driver or sampler.
- `datapath_dqm` as an external input passed through the command output stage
  to `sdram_dqm`; no RTL generates per-beat DQM.
- `dp_done`, `dp_read_data`, `dp_error`, and
  `dp_write_burst_complete` as external inputs; no physical engine produces
  them.
- `dp_busy` and descriptor-ready behavior from the Phase 7.1 descriptor slot.
- A direct command pin stage. Its `cmd_ready` is high when reset is released,
  CKE is active, and the command encoding is valid; command acceptance and
  physical pin issue use the same edge.

The current top-level integration test explicitly ties SDRAM DQ to `Z` and
manually injects completion. It verifies logical wiring, not data movement.
The existing scheduler and timing-controller interfaces already carry the
events needed for a physical datapath, so the first implementation should reuse
them rather than invent a second completion or timing-accounting path.

## Fundamentals and proposed physical architecture

A **serializer** selects one 16-bit slice of the buffered 64-bit host payload
on each SDRAM clock. The selected beat is stable before the SDRAM samples it.
A **deserializer** captures one 16-bit READ value on each defined capture edge
and places it into the corresponding 16-bit slice of a 64-bit result register.
The data movement is fixed length: there is no per-beat ready signal and no
legal way to pause a burst halfway through.

The descriptor is already the payload storage. The proposed engine should read
its stored fields directly and not duplicate the 64-bit write payload or add a
second descriptor slot. A single shared burst-phase counter should represent
the current fixed transfer phase for either direction; a separate WRITE beat
counter and READ beat counter would add state without adding capability. The
READ result register is new storage because the external DQ samples must be
assembled before they can be returned through the existing completion path.

```text
host request
    |
    v
Phase 7.1 descriptor slot (owns direction, bank, column, payload, strobes)
    |
    v
scheduler's matching accepted column command: dp_column_fire
    |
    v
physical datapath
    +-- WRITE: indexed 16-bit beat + matching two-bit DQM -> DQ pins
    +-- READ:  DQ pins -> indexed 16-bit capture -> 64-bit result
    |
    +-- dp_write_burst_complete + bank -> existing Phase 5 tWR history
    +-- dp_done + read data/error -> existing Phase 7.1 completion guard
                                                   |
                                                   v
                                      existing host response register
```

### Signal ownership to reuse

| Signal | Current owner / use | Proposed use |
|---|---|---|
| `dp_desc_valid`, `dp_desc_ready` | Scheduler and descriptor slot | Keep as the one-entry descriptor handshake. |
| Stored descriptor direction/bank/column/data/strobes | Descriptor slot | Consume these stored fields as the datapath's source; do not shadow another payload register. |
| `dp_column_fire` | Scheduler command guard | Keep as the only accepted-burst start event. Never start a burst on descriptor acceptance. |
| `dp_busy` | Descriptor slot and scheduler | Keep asserted through completion as currently contracted. |
| `dp_done`, `dp_read_data`, `dp_error` | External top inputs into scheduler today | Produce internally from the datapath; present stable READ data/error with the one-cycle completion pulse. |
| `dp_write_burst_complete`, `dp_bank` | External completion event to timing controller today | Produce from the fourth WRITE beat and the stored descriptor bank; retain the current Phase 5 event path. |
| `sdram_dqm` | Command output stage output | Drive it from the datapath's current-beat DQM; retain reset/CKE masking in the output stage. |
| `sdram_dq` | Undriven top-level inout | Add top-level-only tri-state drive and sample the same resolved pad value. |
| `response_valid_reg`, `response_data`, `response_error` | Scheduler | Keep as the sole host response storage; no new response queue. |

### New datapath-local signals required

The proposed physical engine needs internal `dp_dq_out[15:0]`,
`dp_dq_in[15:0]`, `dp_dq_oe`, `dp_dqm[1:0]`, a READ result register, and one
shared phase/burst counter. It also needs an indication that the matching
WRITE command is being presented, so beat 0 and DQM can be driven before the
acceptance edge even if command-ready is delayed. `dp_column_fire` remains the
only event that advances into an accepted burst. Exact module port names are
implementation details for 7.2.1; they must not alter the approved logical
contract.

The external bidirectional bus should be driven only at the physical top-level
pad:

```systemverilog
assign sdram_dq = dp_dq_oe ? dp_dq_out : {SDRAM_DATA_WIDTH{1'bz}};
assign dp_dq_in = sdram_dq;
```

This is a conceptual interface fragment, not implemented RTL. Internal FPGA
logic should use separate input/output/enable signals, not internal tri-states.
No FPGA vendor or synthesis flow is identified in the repository. If the
selected board flow requires an I/O-buffer primitive, it must be isolated in a
technology-specific pad wrapper after that target is selected; this audit does
not guess a primitive.

## Data ordering and byte-mask mapping

The approved contract agrees with the requested low-beat-first ordering:

| Beat | WRITE source | READ destination | Host enable bits | SDRAM DQM |
|---:|---|---|---|---|
| 0 | `write_data[15:0]` | `read_data[15:0]` | `[1:0]` | `{~strobe[1],~strobe[0]}` |
| 1 | `write_data[31:16]` | `read_data[31:16]` | `[3:2]` | `{~strobe[3],~strobe[2]}` |
| 2 | `write_data[47:32]` | `read_data[47:32]` | `[5:4]` | `{~strobe[5],~strobe[4]}` |
| 3 | `write_data[63:48]` | `read_data[63:48]` | `[7:6]` | `{~strobe[7],~strobe[6]}` |

Micron maps LDQM to DQ[7:0] and UDQM to DQ[15:8]; DQM high masks the associated
byte. Thus all-enabled `8'hFF` produces DQM `2'b00` for every beat, all-masked
`8'h00` produces `2'b11`, and only bit 0 enabled (`8'h01`) produces beat-0
DQM `2'b10`. The order in the table is `{UDQM, LDQM}`.

For READ, keep DQM low (`2'b00`) throughout the capture window. READ DQM affects
output enable with two-clock latency; it is not the zero-clock WRITE input
mask. Reset/CKE-disabled behavior remains the command output stage's existing
`2'b11`.

## Datasheet timing evidence and clock-by-clock behavior

The checked-in manufacturer document is Micron
`256Mb: x4, x8, x16 SDRAM`, PDF `09005aef8091e6d1`, Rev. W, May 2015. The
relevant evidence is Table 4 p.16, Table 12 p.29, Table 13 p.30, Figure 20
p.50, and the WRITE operation description/Figure 31 p.61. Values below are
from the -75 column at CL2 where applicable; they do not prove the FPGA or
board interface.

| Requirement | Micron -75 evidence | At 100 MHz |
|---|---|---|
| CL2 clock period | Table 12 p.29: `tCK(CL2) >= 10 ns` | Project's 10 ns period is exactly the minimum. |
| READ access | Table 12 p.29: `tAC(CL2) <= 6 ns` | Nominal edge-to-edge remainder is `10 - 6 = 4 ns` before FPGA input setup, board delay, skew, jitter, and uncertainty. |
| READ output hold | Table 12 p.29: `tOH >= 3 ns` with the specified load | A board-level hold budget still needs actual receiver, board, and clock values. |
| READ output release | Table 12 p.29: `tHZ(CL2) <= 6 ns` | Must be included in DQ direction turnaround analysis. |
| WRITE input setup/hold | Table 12 p.29: `tDS >= 1.5 ns`, `tDH >= 0.8 ns` | Sub-cycle pin requirements around every beat edge; they are not integer-cycle delays. |
| DQM input setup/hold | Table 12 p.29: DQM shares `tCMS/tCMH = 1.5/0.8 ns` | Each current-beat mask must be stable around that beat's sampling edge. |
| WRITE data alignment | Table 13 p.30: `tDWD = 0 tCK`; p.61: first data-in is registered coincident with WRITE | Beat 0 is sampled on the accepted WRITE command edge. |
| DQM operation | Table 13 p.30: WRITE mask `tDQM = 0 tCK`; READ output-mask `tDQZ = 2 tCK` | WRITE mask is coincident with its data beat; READ mask acts two clocks later. |
| Manual write recovery | Table 12 p.29: -75 `tWR = 1 tCK + 7.5 ns` and listed 15 ns minimum; Table 13 p.30: `tDPL = 2 tCK`, `tRDL = 2 tCK` | At 10 ns, the candidate minimum maps to 2 clocks by ceiling. Phase 5 currently uses 2 cycles after the reported final beat, but its edge-count convention and status remain pending review. |
| Maximum active time | Table 12 p.29: `tRAS(max) = 120,000 ns` | `ceil(120,000/10) = 12,000` cycles; the existing warning at age 11,992 leaves an unproven 8-cycle lead. |

### WRITE edge sequence

Let `n` be the rising edge that accepts the WRITE command. The scheduler has
accepted the descriptor before this command cycle, so the datapath can select
beat 0 and its DQM before edge `n`.

| Edge | SDRAM command | DQ at sampling edge | DQM at sampling edge | Controller DQ OE | Datapath event |
|---|---|---|---|---|---|
| `n-1` | Prior command/NOP | Beat 0 prepared | Mask 0 prepared | Asserted for matching pending WRITE before `n` | Descriptor already occupied |
| `n` | WRITE | Beat 0 `[15:0]` | Mask 0 | Enabled | `dp_column_fire`; burst starts |
| `n+1` | NOP | Beat 1 `[31:16]` | Mask 1 | Enabled | Advance beat |
| `n+2` | NOP | Beat 2 `[47:32]` | Mask 2 | Enabled | Advance beat |
| `n+3` | NOP | Beat 3 `[63:48]` | Mask 3 | Enabled through at least `tDH` | Fourth beat; `dp_write_burst_complete` sampled by Phase 5 |
| `n+4` | NOP or later legal command | Bus released after hold | Normal/unmasked idle value | Disabled | Scheduler samples `dp_done`; response capture may proceed |

The `dp_write_burst_complete` pulse must be high before edge `n+3` so Phase 5
samples it on that edge. `dp_done` follows the beat-3 edge and is sampled by
the scheduler on `n+4`. DQ must not be changed before the final edge's
`tDH=0.8 ns` hold has elapsed. Holding the output for the full following cycle
is a conservative RTL release policy, but actual pad timing remains a board
sign-off item. No extra beat 0 may be inserted after the WRITE command.

### READ edge sequence

Let `n` be the edge that accepts READ. CL2 means the command edge is not the
first data capture edge. Micron Figure 20 p.50 says DQ starts driving after
`n+1` and is valid by `n+2`.

| Edge | SDRAM command / phase | SDRAM DQ | Controller DQ OE | Datapath action |
|---|---|---|---|---|
| `n` | READ accepted | No first beat yet | Disabled | `dp_column_fire`; arm READ phase |
| `n+1` | First CL2 latency edge | Begins driving after edge | Disabled | No capture |
| `n+2` | Beat 0 valid by this edge | Beat 0 | Disabled | Capture into `[15:0]` |
| `n+3` | Beat 1 | Beat 1 | Disabled | Capture into `[31:16]` |
| `n+4` | Beat 2 | Beat 2 | Disabled | Capture into `[47:32]` |
| `n+5` | Beat 3 | Beat 3 | Disabled | Capture into `[63:48]`; assert completion after edge |
| `n+6` | Scheduler observes completion | Burst output window ends per device timing | Disabled | Scheduler samples `dp_done` and captures result |

The nominal RTL input sample edge is `n+2..n+5`; the 4 ns arithmetic budget
for beat 0 (`tCK - tAC`) is not a timing-closure result. FPGA I/O delays, board
trace delays, clock/data skew, jitter, receiver setup/hold, and loading have
not been specified. The READ capture edge must not be shifted without a
separate timing analysis and approval.

## DQ ownership, DQM, reset, and completion

- During a WRITE command/data window the controller owns DQ and the SDRAM is
  an input receiver. The bus driver uses the stored payload; its OE is active
  for the matching pending WRITE through the final beat's hold interval.
- During READ capture the controller OE is low before the command and remains
  low. The SDRAM behavioral model alone drives the bus beginning in the CL2
  output window.
- During idle, descriptor cancellation, and reset, controller OE is low.
  Cancellation is only legal before `dp_column_fire`. After fire, the fixed
  burst runs to completion.
- The testbench must use a resolved `tri` bus with separate controller and
  model drivers, detect `X`/`Z` at each expected beat, and assert that both
  sides are never enabled together. It must also check controller release
  after WRITE and before READ drive. RTL simulation cannot establish
  board-level contention or electrical margins.
- Reset support remains quiescent-only. Reset during a live transfer clears
  controller-local state and releases DQ, but SDRAM state and partial WRITE
  effects are unknown; there is no replay or recovery guarantee.
- `dp_write_burst_complete` must carry the descriptor bank and occur on the
  fourth WRITE beat edge. The existing timing controller samples that event
  to clear `bank_write_pending` and begin its write-data age. No Phase 5
  timing constant is changed by this audit.
- `dp_done` is emitted once only after beat 3 (WRITE or READ), with assembled
  data/error stable for the scheduler. The existing completion guard and
  host-response storage remain the sole completion and response path.

## Exact files proposed for implementation

No files in this table are modified by this audit.

| Substep | Proposed files | Purpose |
|---|---|---|
| 7.2.1 | Modify `rtl/controller/sdram_controller_top.sv`; add `tb/integration/tb_phase7_2_1_dq_interface.sv` and `sim/scripts/run_phase7_2_1.ps1` | Add internal DQ input/output/OE wires, top-level tri-state pad connection, idle/reset release, and focused ownership tests. The burst engine is intentionally not present yet. |
| 7.2.2 | `rtl/datapath/sdram_datapath.sv`, `tb/datapath/tb_sdram_datapath_write_serializer.sv`, `sim/scripts/run_phase7_2_2.ps1` | Add WRITE beat selection, DQM mapping, beat tracking, final-beat event, and release timing. The module is tested standalone and is not yet wired into the controller top. |
| 7.2.3 | `rtl/datapath/sdram_datapath.sv`, `tb/datapath/tb_sdram_datapath_read_capture.sv`, `sim/scripts/run_phase7_2_3.ps1` | Add CL2 READ phase, four beat samples, result assembly, and completion after beat 3. Implemented standalone; controller-top integration remains later work. |
| 7.2.4 | `rtl/datapath/sdram_datapath.sv`, `rtl/controller/sdram_controller_top.sv`, `tb/integration/tb_phase7_2_4_event_integration.sv`, `sim/scripts/run_phase7_2_4.ps1` | Connect existing column-fire, completion, and write-bank timing events; prove exactly-once completion and response/maintenance behavior. Scheduler and Phase 5 RTL are not redesigned. |
| 7.2.5–7.2.6 | `rtl/controller/sdram_controller_top.sv`; new `tb/integration/tb_phase7_2_top_integration.sv`; new runner; adapt `tb/integration/tb_phase7_1_5_top_integration.sv`, `tb/integration/tb_phase7_0_architecture_audit.sv`, and `tb/integration/tb_phase6_6_integration.sv` only as required by the internal datapath boundary | Add a controlled SDRAM DQ/DQM model and verify complete host-to-pin-to-response operation. Keep assertions meaningful; do not turn physical data tests back into externally injected completion. |
| 7.2.7 | New Phase 7.2 learning notes and verification report; update `docs/phase_7_risk_register.md` and `README.md` after implementation | Record actual implementation, test results, regressions, and remaining electrical/timing risks. Do not change the approved interface contract absent an approved contract change. |

The intended implementation reuses the current scheduler's descriptor,
`dp_column_fire`, `dp_done`, `dp_read_data`, `dp_error`, and
`dp_write_burst_complete` semantics. The timing controller already accepts the
write-burst bank and event. Changes to `sdram_command_scheduler.sv` or
`sdram_timing_controller.sv` are not currently justified; if implementation
shows one is necessary, stop and present the reason before changing it.

## Known regression failures and impact

The Phase 7.1 verification report records these actual outcomes:

| Regression | Recorded result | Relevance to Phase 7.2 |
|---|---|---|
| Phase 7.1.5 logical top integration | PASS, 19 directed checks | Uses a manual completion model and DQ=`Z`; it must not be mistaken for physical-transfer coverage. |
| Phase 6.6 regression | PASS, 1,495 explicit checks | Includes top-level external datapath injection; its integration test must move to a physical model or a separately scoped boundary test when the datapath becomes internal. |
| Phase 6 scheduler unit | FAIL at check 152, “host response handshake releases the outstanding request” | The failing assertion is in scheduler/response sequencing, not DQ transfer. Keep the scheduler unchanged and preserve this baseline failure; any new failure around completion must be distinguished from it. |
| Phase 6.5 legacy top integration | FAIL, “command valid dropped during backpressure” | The assertion is in the legacy top command-backpressure test. This is not a DQ failure, but command presentation is a shared integration surface and the failure must not be hidden. The legacy wrapper is separate from the new physical top. |

These are the last recorded results from the Phase 7.1 report, not reruns for
this audit. The Phase 6 scheduler failure does not by itself block a datapath
module that consumes the existing scheduler events, but it limits confidence
in end-to-end response behavior. The Phase 6.5 failure is in the historical
wrapper and should remain separately classified. Run relevant current tests
at each implementation substep; do not claim all legacy regressions pass.

## Verification plan

1. **7.2.1:** compile the physical interface with Icarus; test idle, quiescent
   reset, OE high/low, controller release, model drive, and both-driver
   exclusion. Do not use waveform viewing as verification.
2. **7.2.2:** check four distinct WRITE beats at exact edges, all-enabled,
   all-masked, one-byte, and alternating strobes, DQM lane order, no missing
   or extra beat, final-beat event/bank, DQ hold, and release.
3. **7.2.3:** model CL2 output timing; check no capture at `n` or `n+1`, four
   distinct beats at `n+2..n+5`, data assembly, invalid `X`/`Z` detection,
   DQ ownership, and one completion after beat 3.
4. **7.2.4–7.2.6:** test accepted READ/WRITE matching, duplicate/illegal event
   rejection, response stability, maintenance during response backpressure,
   same/different-bank traffic, refresh preemption before fire, and
   WRITE-to-Phase-5 accounting. Use directed tests first and deterministic
   randomized traffic where it improves coverage.
5. Run the existing Phase 7.1/7.0/6.6 suites and relevant legacy Phase 6 and
   6.5 tests, record actual check counts/failures, and compare them to the
   known failures above. Never weaken or remove assertions to obtain a pass.
6. Report functional RTL simulation separately from datasheet verification
   and from FPGA/board electrical timing closure. No waveform inspection is
   part of this project workflow.

## Risks and unresolved points

1. **Electrical READ timing is open.** The CL2 edge is established, but no
   FPGA input-delay, board delay, skew, jitter, or receiver constraints exist.
   The nominal 4 ns setup arithmetic is not closure.
2. **DQ turnaround needs implementation tests.** Include `tHZ(CL2) <= 6 ns`
   for SDRAM release and ensure controller OE is off before READ drive. Verify
   WRITE release only after the final data hold window.
3. **DQM pin timing is not proven.** DQM must meet the same 1.5 ns setup and
   0.8 ns hold around each WRITE beat; read masking has two-clock latency.
4. **Phase 5 timing values remain pending.** In particular, verify the
   write-completion edge convention against `tWR`, `tDPL`, and `tDAL`; do not
   alter any Phase 5 constants in Phase 7.2 without separate approval.
5. **tRAS(max) is unproven.** The datasheet gives 120 us (12,000 cycles at
   100 MHz), while the warning lead is only eight cycles. No finite bound has
   been proven for descriptor preparation, fixed burst completion, recovery,
   scheduler-to-PRECHARGE, and command issue.
6. **Reset remains quiescent-only.** Mid-burst reset can leave partially
   modified memory and unknown device state; no retry or exactly-once claim.
7. **Top-level simulation boundary change.** The physical top must own
   datapath completion rather than accept a manually driven `dp_done`. Keep
   the scheduler-facing interface unchanged, and explicitly review the
   top-level port/testbench migration before implementing it.
8. **No FPGA I/O primitive is selected.** Keep technology-specific pad code
   isolated and do not claim synthesis or electrical sign-off without a
   selected target flow.
9. **Bounded latency is conditional.** The existing contract has no finite
   maximum for host response backpressure; completion latency is not
   unconditionally bounded.

## Audit conclusion

At the Phase 7.2.0 audit baseline, the repository had a complete Phase 7.1
logical descriptor/command/completion boundary but no physical data-transfer
engine. The approved mapping and
datasheet's nominal WRITE/READ sequencing are consistent: WRITE beat 0 is
coincident with the command; CL2 READ beat 0 is captured at `n+2`, not at the
READ command edge. The existing descriptor storage, `dp_column_fire`,
completion guard, host response register, and Phase 5 write-burst input are
the intended reusable architecture.

At the end of the audit, the next step was only Substep 7.2.1, pending explicit
approval. Substeps 7.2.1 through 7.2.6 have since been approved, implemented,
and functionally verified. This work grants no Phase 5 timing approval, no
tRAS(max) guarantee, and no FPGA/board timing closure.

## Substep 7.2.1 outcome

Approved and implemented: `sdram_controller_top` now has separate internal
`dp_dq_out`, `dp_dq_in`, and `dp_dq_oe` signals. A top-level-only tri-state
assignment drives `sdram_dq` when OE is high and releases it otherwise; reset
also forces release. DQ input is connected directly from the resolved pin to
`dp_dq_in`. At the 7.2.1 boundary, controller-top DQ data and OE remained tied
inactive; Substep 7.2.4 later connected the serializer/capture engine. The
Phase 7.1 descriptor and completion interfaces were unchanged by 7.2.1.

`tb_phase7_2_1_dq_interface.sv` uses a controlled testbench force on the
internal DQ controls to verify the pad path independently of the not-yet-built
burst engine. It checks controller drive, controller release, SDRAM-model
drive and input observation, idle/reset high impedance, and detectable
opposing-driver contention. This does not claim normal READ/WRITE burst
ownership sequencing; that requires later substeps.

Icarus results:

| Test | Result |
|---|---|
| Phase 7.2.1 DQ interface | PASS — 13 directed checks |
| Phase 7.1.5 top integration regression | PASS — 32 directed checks with the 7.2.4 datapath |

No waveform was used. The existing non-fatal Icarus array-sensitivity
warnings remain. No actual serializer, READ capture engine, DQM generator,
device model, timing-constraint set, FPGA I/O primitive, or electrical timing
closure is included in 7.2.1.

## Substep 7.2.2 outcome

Approved and implemented in `rtl/datapath/sdram_datapath.sv`. The serializer
reads the descriptor slot's stored payload and strobe directly, so the 64-bit
payload is not duplicated. A 2-bit beat index is set to beat 1 on the accepted
WRITE edge because beat 0 is already sampled on that edge. The current beat
selects both the x16 DQ value and its inverted two-bit byte enables.

`write_command_valid` means the matching WRITE command is being presented,
independent of its ready/acceptance. This lets beat 0 and DQM settle before
`dp_column_fire`; if that command remains backpressured, the serializer holds
beat 0 without advancing. `dp_column_fire` is still the only accepted-burst
start event. During beat 3, `dp_write_burst_complete` and its descriptor bank
are valid before the fourth data edge. `dp_done` is asserted after that edge,
and DQ/DQM hold beat 3 through the following edge before OE releases.

| Edge | DQ data / DQM | State effect |
|---|---|---|
| Before `n` | Beat 0 and mask 0 are prepared while a matching WRITE command is presented | No counter advance while command is stalled |
| `n` | Beat 0 / mask 0 | Accepted `dp_column_fire`; index becomes 1 |
| `n+1` | Beat 1 / mask 1 | Index becomes 2 |
| `n+2` | Beat 2 / mask 2 | Index becomes 3 |
| `n+3` | Beat 3 / mask 3 | One write-burst-complete event is sampled; `dp_done` asserts after the edge |
| `n+4` | Beat 3 held through edge, then DQ releases | Descriptor slot samples `dp_done` and releases |

`tb_sdram_datapath_write_serializer.sv` composes the existing descriptor slot
with the standalone serializer and a resolved DQ bus. It verifies two cycles
of pre-command backpressure, all-enabled (`FF`), all-masked (`00`), only low
byte (`01`), only high byte (`02`), and alternating (`A5`) strobes, four
distinct ordered payload beats, per-beat DQM, bank identity, exactly one
burst-complete event, exactly four beats, completion timing, hold, and release.

| Test | Result |
|---|---|
| Phase 7.2.2 WRITE serializer | PASS — 191 directed checks across five mask patterns |
| Phase 7.2.1 DQ interface | PASS — 13 directed checks |
| Phase 7.1.5 top integration regression | PASS — 32 directed checks |

At the 7.2.2 boundary, the serializer was standalone and not yet connected to
`sdram_controller_top`, `sdram_dqm`, or the Phase 5 timing-controller event
input. Substep 7.2.4 subsequently wires those datapath outputs into the top.
Electrical timing closure and physical pad timing remain open.

## Substep 7.2.3 outcome

Approved and implemented in `rtl/datapath/sdram_datapath.sv`. A READ descriptor
starts capture only on its accepted `dp_column_fire`. The datapath waits the
two-clock CL2 latency, then samples `dp_dq_in` on exactly `n+2`, `n+3`, `n+4`,
and `n+5`. The four 16-bit beats are assembled low-beat-first in
`dp_read_data`; the read result register is cleared when a new READ is
accepted. The datapath never asserts DQ OE during READ and holds DQM low.
`dp_done` asserts after beat 3 is captured at `n+5`, remains available for the
scheduler's `n+6` sample, and then the descriptor releases.

`tb_sdram_datapath_read_capture.sv` composes the descriptor slot and datapath
with a resolved bus driven only by the SDRAM model. It checks no capture at
the READ edge or `n+1`, each capture edge and byte-lane order, exact assembled
data (so X/Z or mismatched values fail the four-state comparisons), no WRITE
burst event, DQM-low behavior, controller DQ release throughout, one-cycle
completion, result hold through scheduler sampling, and descriptor release.

| Test | Result |
|---|---|
| Phase 7.2.3 READ capture | PASS — 36 directed checks |
| Phase 7.2.2 WRITE serializer | PASS — 191 directed checks |

At the 7.2.3 boundary, verification was standalone. Substep 7.2.4 subsequently
connected the engines to the controller top and scheduler response path.
Substeps 7.2.5–7.2.6 later added a bounded functional SDRAM model and
host-to-pin-to-response coverage. That model is not a complete SDRAM timing
model. Electrical input-delay constraints, an FPGA I/O primitive, and
board-level timing closure remain absent.

## Substep 7.2.4 outcome

Approved and implemented in `sdram_controller_top.sv`. The top instantiates
the WRITE/READ datapath using the existing descriptor slot and accepted
`dp_column_fire`. WRITE beat 0 is prepared only for a valid matching pending
WRITE command; `dp_cancel` suppresses predrive and `dp_column_fire` remains the
only burst-start event. DQ input/output/OE are connected through the resolved
top-level pin, reset and idle release the bus, and generated per-beat DQM is
connected to the existing command-output stage. `dp_done`, `dp_read_data`,
`dp_error`, `dp_write_burst_complete`, and `datapath_dqm` are now top-level
datapath outputs rather than externally injected completion inputs. The
datapath currently reports no transfer error (`dp_error=0`); scheduler-side
request validation errors are unchanged.

The datapath provides the bank for its WRITE event. To avoid changing the
approved scheduler/Phase 5 interface, the scheduler continues to send its
held operation bank (`dp_bank`) with the event. The integrated test verifies
that this bank is identical to the datapath descriptor bank on the event
cycle. No scheduler or timing-controller RTL was redesigned.

`tb_phase7_2_4_event_integration.sv` drives only SDRAM DQ during READ and
observes the top-generated WRITE beats/DQM. It checks matching accepted
commands, two physical data directions, exactly one completion per operation,
one bank-matched WRITE timing event, stable response under backpressure, and
automatic periodic refresh while a READ response is stalled.

| Test | Result |
|---|---|
| Phase 7.2.4 top event integration | PASS — 809 directed checks |
| Phase 7.1.5 top integration regression | PASS — 32 directed checks |
| Phase 7.0 architecture audit regression | PASS — 35 checks, 7 physical commands |
| Phase 6.6 suite | PASS — 1,751 explicit checks |

These are functional RTL results, not board-level electrical timing closure.
The physical pad timing budget and complete device behavioral model remain
open.

## Substeps 7.2.5–7.2.6 outcomes

Approved and implemented: `tb_phase7_2_top_integration.sv` now connects the
controller's actual command pins, DQ, and DQM to a bounded
`tb_mt48lc16m16a2_model`. The model tracks active banks/rows and the BL4/CL2
mode, decodes physical ACTIVE/READ/WRITE/PRECHARGE/AUTO REFRESH/LOAD MODE
commands, stores a deterministic test image, applies per-byte WRITE DQM, and
drives READ data at the CL2 capture edges. The model's memory is deliberately
bounded to four banks, 16 rows, and 32 columns; it does not model the complete
device capacity or all datasheet timing parameters.

The integrated scenario writes and reads back partial-byte and full-byte
payloads through physical command/DQ pins, covers same-bank and cross-bank
traffic, verifies completion and WRITE accounting counts, and holds a READ
response under backpressure while the model observes precharge and a physical
AUTO REFRESH. The result remains stable until the host accepts it. This
validates functional transfer and maintenance behavior without injecting
external completion signals.

| Test | Result |
|---|---|
| Phase 7.2.5–7.2.6 modeled top integration | PASS — 757 checks |
| Phase 7.2.4 top event integration | PASS — 809 checks |
| Phase 6.6 regression | PASS — 1,751 explicit checks |
| Phase 7.0 architecture audit | PASS — 35 checks, 7 physical commands |
| Phase 7.1.5 top integration | PASS — 32 checks |
| Phase 6 scheduler baseline | FAIL — check 152, “host response handshake releases the outstanding request” |
| Phase 6.5 legacy top integration | FAIL — “command valid dropped during backpressure” |

The Phase 6 and Phase 6.5 results reproduce their recorded historical
failures; those assertions were not weakened or removed. `git diff --check`
passed. No waveform was visually inspected.

These results do not prove electrical DQ/DQM setup/hold, complete device
timing, bounded host response latency, tRAS(max) protection, or FPGA/board
timing closure. Refresh preemption while a descriptor is armed before
`dp_column_fire` remains a dedicated integration-test gap.
