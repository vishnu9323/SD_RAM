# Phase 7.5 — Complete Top-Level Integration Audit

## Audit Status

This is a documentation-only audit of the checked-out repository. It does not
modify RTL, timing constants, interfaces, test assertions, or legacy failures.
The approved `phase_7_interface_contract.md` remains the source of truth.

The repository already has a physical `sdram_controller_top.sv`. Phase 7.5
is therefore an integration-completeness and verification milestone, not a
blank-top implementation. The present implementation is not complete sign-off:
the reset, timing, and physical electrical boundaries documented in earlier
phases remain open.

## 1. Repository Inventory

### RTL

| Area | File |
|---|---|
| Shared types and command encodings | `rtl/common/sdram_pkg.sv` |
| Project timing constants | `rtl/common/sdram_timing_pkg.sv` |
| Initialization | `rtl/initialization/sdram_init.sv` |
| Logical address decode | `rtl/frontend/sdram_address_decoder.sv` |
| Open-row/bank state | `rtl/bank_management/sdram_bank_manager.sv` |
| Phase 5 timing authority | `rtl/controller/sdram_timing_controller.sv` |
| Host/refresh/arbitration FSM | `rtl/controller/sdram_command_scheduler.sv` |
| Periodic refresh | `rtl/controller/sdram_periodic_refresh_controller.sv` |
| Scheduler-state command grants | `rtl/controller/sdram_command_approval_policy.sv` |
| Physical command-pin mapper | `rtl/controller/sdram_command_output_stage.sv` |
| Descriptor one-slot storage | `rtl/datapath/sdram_datapath_descriptor.sv` |
| Shared WRITE/READ physical datapath | `rtl/datapath/sdram_datapath.sv` |
| Complete integrated top | `rtl/controller/sdram_controller_top.sv` |
| Historical top wrapper | `rtl/controller/sdram_controller_top_legacy.sv` |

### Documentation Inspected

- `docs/phase_7_interface_contract.md`
- `docs/phase_7_1_interface_audit.md`
- `docs/phase_7_1_learning_notes.md`
- `docs/phase_7_1_verification_report.md`
- `docs/phase_7_2_physical_datapath_audit.md`
- `docs/phase_7_2_learning_notes.md`
- `docs/phase_7_2_verification_report.md`
- `docs/phase_7_3_read_datapath_audit.md`
- `docs/phase_7_3_read_datapath_learning_notes.md`
- `docs/phase_7_3_read_datapath_verification_report.md`
- `docs/phase_7_4_host_response_audit.md`
- `docs/phase_7_4_host_response_learning_notes.md`
- `docs/phase_7_4_host_response_verification_report.md`
- `docs/phase_7_risk_register.md`
- `README.md`

### Relevant Verification

- `tb/integration/tb_phase7_1_5_top_integration.sv`
- `tb/integration/tb_phase7_2_top_integration.sv`
- `tb/integration/tb_phase7_4_host_response.sv`
- `tb/integration/tb_phase7_2_1_dq_interface.sv`
- `tb/integration/tb_phase7_2_4_event_integration.sv`
- `tb/datapath/tb_phase7_3_read_datapath.sv`
- `tb/datapath/tb_sdram_datapath_write_serializer.sv`
- `tb/datapath/tb_sdram_datapath_read_capture.sv`
- `tb/datapath/tb_sdram_datapath_descriptor.sv`
- `tb/datapath/tb_sdram_datapath_completion_guard.sv`

No FPGA I/O constraint files or board timing budget were found.
Icarus Verilog and VVP are available. Verilator, Yosys, and synthesis/lint
tools with HDL elaboration support were not found in the current environment.

## 2. Actual Module Hierarchy

```text
host_request_t
    |
    v
sdram_controller_top
    +-- sdram_init
    +-- sdram_address_decoder
    +-- sdram_bank_manager
    +-- sdram_command_scheduler
    |       +-- address decoder
    |       +-- bank manager
    |       +-- sdram_timing_controller
    +-- sdram_periodic_refresh_controller
    +-- sdram_command_approval_policy
    +-- sdram_command_output_stage
    +-- sdram_datapath_descriptor
    +-- sdram_datapath
    |
    +-- resolved sdram_dq pad
```

The top is the integration owner. It instantiates initialization and host
arbitration, directly wires the descriptor, and resolves the bidirectional DQ
bus for the shared datapath.

## 3. Existing Top-Level Architecture

`sdram_controller_top.sv` currently performs these integrations:

- Starts initialization through `init_start`.
- Keeps initialization, host scheduling, refresh, and physical command output
  inside one clock/reset domain.
- Wires the one-slot descriptor into the scheduler and datapath.
- Converts accepted READ/WRITE commands into `dp_column_fire`.
- Gives the resolved DQ pad to the shared READ/WRITE engine.
- Produces `datapath_dqm` and physical `sdram_dqm`.
- Publishes command, initialization, refresh, descriptor, scheduler, timing,
  datapath, and host-response observation signals.

The top also retains compatibility aliases for historical tests:
`dp_start_valid`, `dp_start_ready`, `dp_is_write`, `dp_write_data`,
`dp_write_strobe`, `dp_bank`, and `dp_column`. These are not the approved
independent datapath owner and must not be used to add a second implementation
path.

## 4. Clock and Reset

All inspected synchronous modules use the same `clk` and active-low `reset_n`.
There is no clock-domain-crossing logic in the current RTL.

Observed clock behavior:

- `sdram_clk` is assigned directly from `clk`.
- CKE is sourced from the initialization controller and is reset-gated by the
  command output stage.
- The command output stage drives command pins from the immediate scheduler
  command and acceptance signals; it is a zero-pipeline SDR SDRAM pin mapper.
- Synchronous modules use positive clock edges.
- Reset is asynchronous, active-low.
- The physical DQ bus is released to `Z` while reset is low or `dp_dq_oe` is
  low.
- Initialization, scheduler, bank, descriptor, datapath, response, and refresh
  state have reset initialization in their own modules.

The approved contract remains quiescent-reset-only. There is no safe
mid-transaction reset/recovery protocol, and no code in this audit claims it.

## 5. Request and Response Flow

```text
host request_valid/request_ready
    -> scheduler captures host_request_t
    -> address decoder maps bank/row/column
    -> bank manager supplies idle/row-hit/row-conflict state
    -> timing controller approves or rejects candidate commands
    -> scheduler latches and presents command
    -> physical command output stage issues SDRAM pins
    -> descriptor slot arms direction/payload/strobes/bank/column
    -> matching accepted READ/WRITE command raises dp_column_fire
    -> physical datapath performs fixed BL4 transfer
    -> dp_done/read_data/error returns to scheduler
    -> scheduler stores response_valid/data/error
    -> host consumes response_valid && response_ready
```

The host request and response handshake widths remain those in `sdram_pkg.sv`:
99-bit request and 67-bit response. Address mapping remains
`{bank[1:0], row[12:0], column[8:0]}`.

Request admission is blocked during initialization, while a host operation is
tracked, and while the one-entry response slot is occupied. A response pop and
new request acceptance cannot occur on the same edge.

## 6. WRITE Flow

For an accepted WRITE:

1. The scheduler stores the request and decodes the address.
2. Bank and timing queries determine PRECHARGE/ACTIVE/WRITE requirements.
3. The scheduler offers a descriptor containing write data and active-high byte
   strobes.
4. `sdram_datapath_descriptor` captures it and asserts `dp_busy`.
5. The matching accepted WRITE command sets `dp_column_fire`.
6. `sdram_datapath` drives beat 0 in the same WRITE command edge and then
   beats 1–3 on subsequent clocks.
7. DQM is formed by inverting the two strobes for each beat.
8. The fourth-beat event drives `dp_write_burst_complete` and `dp_write_burst_bank`.
9. `dp_done` is asserted after the fourth beat.
10. The scheduler captures exactly one completion and returns zero read data
    with the approved WRITE response semantics.

The top ties `dp_done` and `dp_read_data` to the physical datapath. It also
passes the final-write event to the Phase 5 timing controller.

## 7. READ Flow

For an accepted READ:

1. The scheduler stores and decodes the request.
2. Required PRECHARGE/ACTIVE/READ commands are approved and issued.
3. The descriptor slot arms the READ.
4. The matching accepted READ command raises `dp_column_fire`.
5. The shared datapath enters its CL2 wait state.
6. Four DQ words are captured at n+2 through n+5.
7. The words are assembled low-beat-first into the 64-bit read result.
8. `dp_done` is asserted after beat 3.
9. The scheduler captures the result and stores it in the response register.

The READ engine keeps OE low and DQM low while sampling DQ.

## 8. DQ and DQM Ownership

The top resolves the bidirectional bus as:

```systemverilog
assign sdram_dq = (reset_n && dp_dq_oe)
    ? dp_dq_out
    : {SDRAM_DATA_WIDTH{1'bz}};
assign dp_dq_in = sdram_dq;
```

This gives one controller DQ driver and one resolved input:

- Idle/reset: DQ is released.
- WRITE: OE is asserted for predrive, four beats, and hold.
- READ: OE remains low so the external SDRAM model/device may drive DQ.
- DQM is zero for unmasked READ bytes and is the per-beat inverse of active-high
  WRITE strobes.
- The command output stage masks DQM to `2'b11` while CKE/reset is inactive.

The physical top has no vendor I/O-buffer primitive or board pin constraints.
The `inout wire` and RTL assignments are functional test integration, not
FPGA/board pad timing closure.

## 9. Refresh and Maintenance

`sdram_periodic_refresh_controller` produces refresh demand with a single
inflight queued request. The scheduler arbiters host, refresh, and tRAS
maintenance.

The audit found:

- Refresh is independent from host response consumption.
- The response slot can remain stalled while refresh commands complete.
- The scheduler can return to arbitration after a completed host result while
  the host response remains occupied.
- Descriptor cancellation is supported before `dp_column_fire`.
- An accepted host request is retained and reoffered after maintenance.
- Post-fire cancellation is rejected.
- There is no dedicated physical-top test for refresh/preemption arriving
  while a descriptor is armed before `dp_column_fire`.
- Multiple long-traffic refresh behavior is not exhaustively covered.

Refresh priority and timing values are not changed in this audit.

## 10. Missing or Conflicting Connections

No missing functional owner was found for the main read/write/refresh path.
The following integration observations remain:

| Item | Current State | Impact |
|---|---|---|
| `dp_error` | Top assigns it to `1'b0` | The physical datapath has no error producer. Protocol/alignment errors work, but physical data/bus errors are not detectable. |
| Compatibility aliases | `dp_start_*` and `dp_*` remain exported | They are historical observation/compatibility names, not separate datapath implementation. |
| `dp_desc_ready` / `dp_busy` | Internally connected through descriptor module | No external missing producer in the actual top. |
| `dp_done` / `dp_read_data` | Internally produced by datapath | Correct internal result for the approved completion contract. |
| `dp_write_burst_complete` | Internally produced at beat 3 | Correctly connected to timing controller accounting. |
| `sdram_dq` | One resolved controller driver | No competing RTL driver found. External testbench can model the opposite direction. |
| Vendor pad primitives | Not present | RTL fabric tri-state and board I/O are not FPGA sign-off. |
| Mid-burst reset | Not safely recoverable | Quiescent reset contract is preserved, with the limitation unresolved. |

No duplicate owner or multiple RTL `sdram_dq` driver was found in
`sdram_controller_top.sv`. The external historical top may have different
compatibility behavior and is not the active integrated implementation.

## 11. Completion and Exactly-Once Behavior

The completion guard accepts `dp_done` only after a live matching transfer.
Illegal and duplicate completion are reported separately. The host response
register stores exactly one terminal result and clears only on
`response_valid && response_ready`.

Existing focused tests cover:

- Guarded completion.
- Illegal and duplicate completion.
- Stable response under backpressure.
- WRITE zero-data response.
- Alignment error response.
- Refresh under stalled response.
- Quiescent reset.

These tests do not prove reset during a burst or datapath-error detection in
the physical top.

## 12. Existing Regression Status

The relevant runners were executed again in this audit with no waveform output:

| Regression | Actual Result |
|---|---|
| Phase 7.1.4 completion guard | PASS — 8 checks |
| Phase 7.1.5 top logical integration | PASS — 32 checks |
| Phase 7.2.6 bounded modeled top | PASS — 759 checks |
| Phase 7.3 standalone READ datapath | PASS — 192 checks |
| Phase 7.4 host response | PASS — 326 checks |

Other prior results remain as follows:

- Phase 7.1.1 descriptor/cancellation: PASS — 26 checks.
- Phase 7.1.3 command matching: PASS — 15 checks.
- Phase 7.2.1 DQ interface: PASS — 13 checks.
- Phase 7.2.2 WRITE serializer: PASS — 191 checks.
- Phase 7.2.4 event integration: PASS — 809 checks.
- Four Phase 6.6 testbenches pass against the current RTL as rechecked by the
  Phase 7.4 report.

The following failures remain known and were not weakened:

- Legacy Phase 6 checks WRITE `dp_read_data` as nonzero, contrary to the
  approved zero-data response convention.
- Legacy Phase 6.5 fails on command valid dropped during backpressure; the
  exact handshake/race root cause remains unresolved.

These failures must remain classified during Phase 7.5 rather than rewritten
as passing top-level behavior.

## 13. Integration Risks

| Risk | Audit Finding |
|---|---|
| R7-01 complete top model | Partially implemented: bounded functional model exists; full capacity/timing model missing. |
| R7-03 READ electrical margin | CL2 functional capture verified; setup/hold and board budget open. |
| R7-04 tRAS(max) | Not proved; reserved for Phase 7.6. |
| R7-08 reset during burst | Accepted quiescent-only limitation. |
| R7-09 DQ/DQM | Functional RTL integration exists; vendor pad constraints and board closure open. |
| R7-10 timing constants | Existing timing values remain pending and unchanged. |
| R7-12 response latency | Unbounded host response-ready delay. |
| R7-13 armed descriptor maintenance | Logical cancellation exists; dedicated physical-top refresh-preemption test is missing. |
| R7-14 stale WRITE data | Resolved by zero-data scheduler response capture. |
| R7-15 exactly-once response | Functionally verified at scheduler and bounded top levels. |

## 14. Proposed Phase 7.5 Implementation Direction

No architectural rewrite is recommended. The existing top has the required
module set and the correct one-slot protocol. The next work should close
integration coverage gaps, first by audit/architecture documentation and then
by extending the existing bounded top testbench.

Recommended Phase 7.5 scope:

1. Add a dedicated read-after-write memory scoreboard with full bank/row/column
   and byte-mask expected-memory behavior.
2. Extend initialization coverage through the actual top-level pin interface.
3. Add directed refresh and maintenance-before-column scenarios.
4. Add deterministic mixed traffic and response-backpressure cases.
5. Add protocol counters for accepted, completed, READ, WRITE, error,
   refresh, duplicate completion, missing response, and DQ contention.
6. Preserve all legacy assertions and classify any newly introduced failure.
7. Review RTL quality and execute Icarus/lint where available.
8. Create architecture, learning, and verification reports.

No scheduler rewrite, Phase 5 rewrite, initialization rewrite, interface
width change, response-FIFO addition, transaction-tag addition, or timing
constant change is required for this plan.

## 15. Approval Boundary

The audit is complete. It identifies the following conditions for
implementation approval:

- The existing top is already physically integrated; Phase 7.5 should extend
  verification rather than duplicate or replace modules.
- The first implementation change, if approved, should be testbench/top
  behavioral coverage, not RTL redesign.
- Any RTL correction should be proposed separately and only if a simulation
  exposes a real integration defect.
- tRAS(max), vendor FPGA I/O, board setup/hold, and mid-burst reset remain
  outside Phase 7.5 and must not be declared solved.
- Legacy Phase 6/6.5 failures remain outside silent cleanup.
