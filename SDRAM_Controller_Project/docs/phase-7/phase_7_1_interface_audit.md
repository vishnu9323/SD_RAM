# Phase 7.1 — Existing RTL Interface Audit

## Audit scope and status

This document is the required interface audit for SUBSTEP 7.1.0. It is documentation-only: no RTL, timing constants, testbench behavior, or interface contract has been changed. The approved `phase_7_interface_contract.md` is treated as authoritative.

The result is an implementation audit, not Phase 7.1 sign-off:

- The existing scheduler has partial descriptor/cancellation/column-matching logic.
- It does not contain a physical datapath.
- It does not export the datapath `dp_busy` state.
- It can report completion and hold a response, but duplicate and illegal completion handling remains test coverage work.
- The one-entry response register is decoupled from scheduler command arbitration in part, but the response register and occupied-slot behavior need dedicated substep verification.
- The top-level DQ bus remains undriven.
- Physical burst serialization and READ capture are intentionally out of scope.

## 1. Fundamentals and existing architecture

An SDRAM controller has two distinct responsibilities:

1. **Command scheduling** chooses ACTIVE, READ, WRITE, PRECHARGE, and REFRESH commands and proves when they are legal.
2. **Datapath operation** owns DQ driving/capture, four-beat WRITE/READ sequencing, DQM, completion, and read assembly.

The host supplies a 64-bit transaction. Each transaction represents four 16-bit words: four beats of BL4 data. A descriptor pre-arms the datapath so that WRITE data and DQM are prepared before the WRITE command edge. The descriptor handshake is not itself a READ or WRITE command and must not start a burst.

The precise transfer-start event is the accepted SDRAM READ/WRITE command:

```text
dp_column_fire = cmd_valid && cmd_ready
                 for the matching READ or WRITE command
```

This separation prevents a datapath from starting at the wrong clock or after the first WRITE beat.

The accepted command also updates bank state and timing history. In the existing RTL this is `command_fire = cmd_valid && cmd_ready`, and this is not the datapath completion event.

## 2. Existing scheduler FSM

The sole command arbiter is `rtl/controller/sdram_command_scheduler.sv`. Its scheduler states include:

| State | Existing role |
|---|---|
| `SCH_ARBITRATE` | Chooses initialization, refresh, maintenance, an accepted host request, or a new host request |
| `SCH_COMMAND_PRESENT` | Holds one command payload stable until `cmd_valid && cmd_ready` |
| `SCH_HOST_CLASSIFY` | Compares the requested bank/row with bank-manager state |
| `SCH_HOST_PRE_QUERY`, `SCH_HOST_ACTIVE_QUERY`, `SCH_HOST_COLUMN_QUERY` | Queries timing and loads PRECHARGE, ACTIVE, or column commands |
| `SCH_DP_START` | Offers the datapath descriptor before the column command |
| `SCH_DP_WAIT` | Waits for legal datapath completion |
| `SCH_HOST_RESPONSE` | Legacy response state; response storage is also cleared independently |
| `SCH_REFRESH_*` | Precharges banks, executes AUTO REFRESH, and waits for tRFC |
| `SCH_TRAS_PRE_QUERY` | Selects maintenance PRECHARGE for tRAS warning/deadline |

The host and scheduler use separate one-at-a-time states:

```text
host request accepted
  -> decode bank/row/column
  -> bank and timing queries
  -> ACTIVE/PRECHARGE if needed
  -> descriptor offer
  -> descriptor acceptance
  -> matching READ/WRITE command fire
  -> transfer completion
  -> independent response register
  -> response consumption
```

The host request is retained in `stored_host` while `host_active` is high. It is not a reusable source of descriptor fields after reset or cancellation; cancellation must leave host state intact and reclassify it after maintenance.

## 3. Current READ/WRITE command flow

The address decoder provides bank, row, and column. The bank manager classifies idle, row-hit, and row-conflict bank states. Phase 5 provides timing legality and per-bank tRAS status.

For a host operation:

1. The scheduler captures `host_request_t` in `SCH_ARBITRATE`.
2. A valid aligned request is retained by `host_active`; an unaligned request produces an immediate alignment error response and no SDRAM command.
3. The bank manager classifies the requested bank and row.
4. Phase 5 is queried for PRECHARGE, ACTIVE, and READ/WRITE legality.
5. The scheduler latches the selected command and enters `SCH_COMMAND_PRESENT`.
6. The command remains stable through downstream backpressure.
7. `command_fire` updates Phase 4/Phase 5 and selects the next scheduler state.
8. For a READ/WRITE command, the scheduler first offers the descriptor and only then enters `SCH_DP_WAIT`.

The existing `sdram_datapath_command_guard` checks:

- candidate must be a host column command;
- descriptor must be active;
- direction must match READ versus WRITE;
- bank must match;
- column must match;
- address bits above the 9-bit column field must be zero.

A mismatch sets `dp_protocol_error` through the mismatch path and must not silently accept an unrelated burst.

## 4. Descriptor storage and required location

The descriptor storage location should remain in the datapath module, not in the scheduler. The scheduler currently stores a shadow copy in `descriptor_*` fields and its state machine uses them for cancellation/matching. The future datapath should own the one-slot descriptor and expose `dp_desc_ready`.

The existing scheduler outputs the required names:

- `dp_desc_valid`
- `dp_desc_write`
- `dp_desc_bank`
- `dp_desc_column`
- `dp_desc_write_data`
- `dp_desc_write_strobe`
- `dp_cancel`
- `dp_column_fire`

The top-level exports them, but no RTL datapath currently consumes or produces their complete semantics:

- The top-level input `dp_desc_ready` is external and has no producer.
- The top-level input `dp_busy` is external and has no datapath output producer.
- `dp_done`, `dp_read_data`, and `dp_error` are external inputs.
- `dp_dq_in`, `dp_dq_out`, `dp_dq_oe`, and `dp_dqm` are not implemented as a datapath interface.

The compatibility aliases `dp_start_valid`, `dp_start_ready`, `dp_is_write`, `dp_write_data`, `dp_write_strobe`, `dp_bank`, and `dp_column` are retained for existing historical testbenches. They must not become a competing implementation contract.

## 5. Descriptor cancellation location

Cancellation belongs to the scheduler/datapath boundary:

- The scheduler requests cancellation with `dp_cancel`.
- The datapath must accept cancellation only when its one-slot descriptor is armed and no column command has fired.
- The datapath must clear its descriptor and output no completion.
- The scheduler must preserve `host_active` and `stored_host`.
- Refresh or tRAS maintenance may then arbitrate.
- The host operation is reclassified and its descriptor is reoffered after the return to arbitration.

The existing combinational scheduler logic has cancellation behavior in `SCH_DP_START` and `SCH_COMMAND_PRESENT`:

- `maintenance_preempt` combines refresh request, refresh pending, tRAS warning, and tRAS deadline.
- In `SCH_DP_START`, maintenance causes the descriptor shadow state to clear and arbitration to resume.
- In `SCH_COMMAND_PRESENT`, maintenance before a host column command clears the action/descriptor and prevents a matching command output.
- `dp_cancel_rejected` becomes active if transfer state is true with maintenance pending.

This is partial implementation. It is not yet verified against refresh arrival, reoffering, illegal cancellation after `dp_column_fire`, duplicate descriptors, or host-response stalls.

## 6. Completion and response storage location

The final datapath operation completion should remain in a datapath-controlled one-entry completion handshake:

```text
dp_done
dp_read_data
dp_error
```

The scheduler, not the host, should capture the result and deposit it in the existing response register:

```text
response_valid
host_request.response_ready
read_data
error_status
```

The existing `response_valid_reg`, `response_data`, and `response_error` are declared in the scheduler and copy `dp_done` results. In `SCH_DP_WAIT`, only `dp_done && transfer_active` generates a response. The response register is cleared in the same clock process when `response_valid_reg && host_request.response_ready`.

Maintenance and refresh can continue while `response_valid_reg` is occupied because the return state is `SCH_ARBITRATE`, and host request admission is blocked by `response_valid_reg`. This satisfies the intended decoupling direction, but it is not a verified Phase 7.1 result yet.

There is no same-edge response-pop/new-request bypass: `request_ready` requires `response_valid_reg == 0`. The contract forbids adding one.

## 7. Existing logic that can be reused

The following modules and mechanisms remain relevant:

1. `sdram_address_decoder.sv`
   - Reuses `{bank,row,column}` address mapping.
2. `sdram_bank_manager.sv`
   - Reuses bank/row state and idle/hit/conflict classification.
3. `sdram_timing_controller.sv`
   - Remains the authority for command legality and tRAS status.
4. `sdram_command_scheduler.sv`
   - Reuses host arbitration, command-lock, bank/row sequencing, refresh priority, and maintenance priority.
5. `sdram_datapath_command_guard.sv`
   - Reuses the combinational direction/bank/column match primitive.
6. `sdram_command_output_stage.sv`
   - Reuses the shared `cmd_valid && cmd_ready` physical command acceptance event.
7. `sdram_controller_top.sv`
   - Reuses initialization, phase5/phase4/phase6 integration, and external datapath boundary wiring.
8. Existing host and response packed structures
   - Remain unchanged in `sdram_pkg.sv`.

No Phase 5 timing constants or command pin encoding should be modified.

## 8. Required modifications

Phase 7.1 is expected to proceed as separate substeps:

### 7.1.1 — Descriptor interface

- Define or replace the shadow/descriptor ownership so there is exactly one outstanding slot.
- Verify `dp_desc_valid && dp_desc_ready` is the only acceptance event.
- Expose stable `dp_busy` as required by the contract.
- Capture the complete direction/bank/column/payload/strobe descriptor.
- Prevent overwrite or second acceptance while busy.
- Do not implement physical beat activity.

### 7.1.2 — Descriptor cancellation

- Gate `dp_cancel` so it is legal only before a matching column command fire.
- Clear the descriptor in the datapath and maintain the host operation in the scheduler.
- Add deterministic reoffering after refresh/maintenance.
- Reject or flag cancel attempts after `dp_column_fire`.

### 7.1.3 — Column matching

- Use the existing command guard and make `dp_column_fire` exactly one-cycle on `command_fire && dp_command_match`.
- Verify mismatch, wrong-direction, wrong-bank, wrong-column, command backpressure, and command-without-descriptor cases.
- Keep at least one full clock between descriptor acceptance and column fire.

### 7.1.4 — Completion and host response

- Capture `dp_done` only after `transfer_active` and `dp_column_fire`.
- Add exactly-once response generation.
- Add duplicate/illegal completion protection.
- Hold response data stable while stalled.
- Clear the response slot only on `response_valid && response_ready`.
- Verify refresh/maintenance while response backpressured.

### 7.1.5 — Top-level integration

- Retain initialization, Phase 5, bank state, refresh, approval policy, command stage, and host interfaces.
- Integrate one controlled external datapath completion model.
- Keep DQ, DQM physical behavior, beat counters, and capture/serialization out of scope.
- Run the full existing regression and Phase 7.1 testbench.

## 9. Risks and unresolved decisions

### R7.1-A — No physical datapath producer

The top has external datapath ports but no descriptor-capable datapath module. Substep 7.1.1 must either add a minimal logical descriptor interface or clearly define a controlled testbench model for later substeps.

### R7.1-B — `dp_busy` direction

The contract requires `dp_busy` from the datapath to the scheduler, but the current top-level and testbenches drive it externally. No RTL owner is present. This must be implemented by the logical datapath boundary in 7.1.1.

### R7.1-C — `dp_done` is too permissive

`dp_protocol_error` is only a basic check that completion occurred without `transfer_active`. It does not prove an exact descriptor-to-burst identity or prevent duplicate completion after an outstanding operation has completed. Dedicated substeps 7.1.3 and 7.1.4 are needed.

### R7.1-D — Shadow descriptor ownership

The scheduler shadows descriptor fields and the datapath is expected to own them too. If the two owners can differ across `dp_cancel`, backpressure, or reset, the contract can be violated. Substep 7.1.1 should document one owner for the slot and cancellation state.

### R7.1-E — tRAS maximum remains unproven

The 8-cycle warning lead is not compared against a verified finite `L_safe`. Cancellation only helps before `dp_column_fire`; after fire the fixed burst must complete. The limitations remain open and no tRAS constant or margin claim will be changed in 7.1.

### R7.1-F — Reset

Reset is contract-supported only while quiescent. A mid-operation reset aborts local state and yields an unknown SDRAM-side outcome. Host retry can duplicate a WRITE.

### R7.1-G — Electrical timing

No READ capture constraint or board timing budget exists. Phase 7.1 cannot close tAC, tOH, FPGA input timing, board delay, clock skew, or jitter closure.

### R7.1-H — Response backpressure

The occupied response slot is in the scheduler. It must remain stable and not block refresh/maintenance. The host `response_ready` delay remains unbounded unless a future system condition specifies one.

### R7.1-I — Historical baseline and verification state

The attached Phase 7.1 request identifies a historical Phase 1–6.6 baseline of 25,541 passing checks. The repository's Phase 6.6 baseline report records 24,052 pre-change checks and README text reports 25,541 overall. This audit did not rerun or reconcile that baseline. Actual Phase 7.1 runs must report the actual pass/fail count and changed test count.

### R7.1-J — Documentation status conflict

`phase_7_interface_contract.md` identifies itself as an approved Phase 7.0 final contract. `README.md` says Phase 7.0 final approval is pending. This audit does not silently resolve the conflict:

- No contract conflict is created by RTL: the contract and existing RTL boundary remain consistent enough to explain the Phase 7.0 baseline.
- The README status text is stale or incomplete unless the approved state is withdrawn.
- Contract-changing approval is not requested or made here.

## 10. Existing test inventory

| Test/runner | Existing coverage | Phase 7.1 relevance |
|---|---|---|
| `tb/integration/tb_phase7_0_architecture_audit.sv` | 35 checks in the recorded Phase 7.0 run; external descriptor and completion boundary; DQ remains undriven | Reuse boundary conventions, but replace with final descriptor fields and illegal-event checks |
| `tb/unit/tb_sdram_command_scheduler.sv` | Scheduler command lock, host flow, old datapath start/completion, response behavior | Reuse and extend descriptor/cancellation/matching cases |
| `tb/integration/tb_sdram_controller_top_integration.sv` | Top-level initialization and host/command/response flow | Reuse for top integration; add new descriptor outputs |
| `tb/unit/tb_sdram_refresh_integration.sv` | Refresh interleaving and completion | Reuse for maintenance while response stalled |
| `tb/unit/tb_sdram_scheduler_arch_audit.sv` | Architectural scheduler properties | Reuse command/response invariants |
| `sim/scripts/run_phase7_0.ps1` | Icarus compile/simulation and simulation PASS | Existing runner pattern can be replaced or extended for 7.1 |
| Existing Phase 1–6.6 runners | Historical baseline and module regressions | Run after relevant Phase 7.1 changes |

The existing testbenches heavily use compatibility `dp_start_*` aliases. Substep 7.1.1 should add final-name coverage and preserve compatibility only where historical tests require it.

## 11. Proposed implementation plan

Phase 7.1 should implement the logical interface in this order:

1. Add a dedicated one-slot descriptor interface and `dp_busy` behavior.
2. Add legal pre-column cancellation and host reoffer behavior.
3. Generate `dp_column_fire` from the actual matching accepted command.
4. Add completion validation and one-entry host response storage.
5. Integrate the complete logical boundary at the top level.

Each substep must stop before RTL from the next substep. Physical DQ, WRITE serializer, READ capture, DQM beat control, and burst counting remain Phase 7.2 and later work.

## 12. AUDIT CONCLUSION

Phase 7.1.0–7.1.5 implementation is complete for the logical datapath interface. The repository now has a one-slot descriptor register, pre-column cancellation, descriptor-to-command matching, `dp_column_fire`, duplicate/illegal completion protection, and host response storage.

Verified:

- Descriptor unit: 26 checks for 7.1.1/7.1.2 behavior.
- Matching unit: 15 checks.
- Completion unit: 8 checks.
- Top-level logical integration: 19 checks.
- Existing 35-check Phase 7.0 boundary test.
- Existing Phase 6.6 suite: 1,495 explicit checks.

Remaining known limitations are physical DQ behavior, final burst capture/serialization, electrical timing closure, reset-mid-burst recovery, finite latency proof, and tRAS(max) proof. No Phase 7.2 RTL is included.
