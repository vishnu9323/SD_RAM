# Phase 7.4 — SDRAM Host Response Audit

## Audit status and scope

This document records the initial, documentation-only audit and its approved
implementation direction. At audit time, no RTL, interface, timing value, or
test assertion had been changed. The audit uses the checked-out RTL and the
Phase 7 interface contract as the source of truth. The approved minimal
response correction and its verification results are recorded below and in
the Phase 7.4 verification report.

The current repository already contains a one-entry host response register in
the command scheduler and a physically integrated READ/WRITE datapath. Phase
7.4 should strengthen and verify the host response behavior; it should not
recreate response storage, redesign the datapath, or expand the interface.

## RTL and verification surfaces inspected

- `rtl/common/sdram_pkg.sv`
- `rtl/controller/sdram_command_scheduler.sv`
- `rtl/controller/sdram_controller_top.sv`
- `rtl/controller/sdram_controller_top_legacy.sv`
- `rtl/datapath/sdram_datapath_descriptor.sv`
- `rtl/datapath/sdram_datapath.sv`
- `tb/unit/tb_sdram_command_scheduler.sv`
- `tb/integration/tb_sdram_controller_top_integration.sv`
- `tb/integration/tb_phase7_2_top_integration.sv`
- Phase 7 interface contract, Phase 7.1/7.2/7.3 audits and reports,
  Phase 5 timing documentation, README, and risk register

The current 99-bit request and 67-bit response packed structures match the
approved contract. The READ datapath assembles beat 0 into `[15:0]`, beat 1
into `[31:16]`, beat 2 into `[47:32]`, and beat 3 into `[63:48]`.

## Request-to-response flow

```text
host request_valid && request_ready
    -> scheduler stores the complete host_request_t
    -> bank/row classification and legal PRECHARGE/ACTIVE scheduling
    -> descriptor slot accepts the READ/WRITE descriptor
    -> matching accepted column command raises dp_column_fire
    -> physical datapath transfers/captures four x16 beats
    -> dp_done + dp_read_data + dp_error
    -> scheduler completion guard accepts one legal completion
    -> existing scheduler response register captures the terminal result
    -> host consumes response_valid && response_ready
```

### Request acceptance and storage

The scheduler asserts `host_response.request_ready` only while it is in
`SCH_ARBITRATE`, no host operation is active, initialization is complete,
timing/maintenance gates allow host admission, and the response slot is empty.
At a rising edge where `request_valid && request_ready` is true, the complete
request is copied to `stored_host`.

An unaligned address (`address[1:0] != 2'b00`) is accepted but does not become
an SDRAM operation. The scheduler directly places a zero-data, error response
in the response register; no ACTIVE, READ, or WRITE command is scheduled.
Aligned requests are held as `host_active` while the scheduler classifies the
bank/row, sequences any required commands, and offers the datapath descriptor.

The descriptor slot stores direction, bank, column, write payload, and strobes.
The accepted matching READ/WRITE command is the transfer-start event:
`dp_column_fire` is derived from the accepted command and descriptor match.
The physical datapath starts its fixed-length operation at that event. WRITE
completion and Phase 5 tWR accounting remain tied to the final write beat;
READ completion follows capture of the fourth returned beat.

### Datapath completion and response storage

Datapath completion is not the same event as host response consumption:

| Event | Meaning |
|---|---|
| `dp_done` | The physical datapath finished the READ/WRITE operation and its result is available to the scheduler. |
| `response_valid` | The scheduler has stored a terminal result for the host. |
| `response_valid && response_ready` | The host consumes that stored result on this rising edge. |

The scheduler's `sdram_datapath_completion_guard` accepts completion only
after `transfer_active` and a matching `dp_column_fire`, and only once before
`completion_seen` is cleared. Illegal and duplicate completion indications
are recorded by the existing guard/protocol-error path.

The response storage already exists in
`sdram_command_scheduler.sv`: `response_valid_reg`, `response_data`, and
`response_error`. A legal completion stores `dp_read_data` and `dp_error`,
asserts `response_valid_reg`, clears the active host transfer, and returns
the scheduler to arbitration. Alignment/protocol error paths use zero
response data and asserted error status.

The response slot is cleared only when it is occupied and
`host_request.response_ready` is high at a rising edge. `request_ready`
includes `!response_valid_reg`, so there is no same-edge response-pop/new
request bypass. The response payload registers are not changed while a
response is stalled. The one-entry register is necessary because the host
may delay consumption after the datapath has finished; it decouples the
datapath result lifetime and scheduler maintenance from host timing.

## Valid/ready fundamentals

For either channel, a transfer occurs only on a sampling edge where both
signals are high:

```text
handshake = valid && ready
```

`valid` means the producer has a real item available. `ready` means the
consumer can accept it. Neither signal alone transfers an item.

| Sampling edge | valid | ready | Result |
|---|---:|---:|---|
| A | 1 | 0 | No handshake; producer holds valid and payload stable. |
| B | 1 | 0 | Still no handshake; payload remains unchanged despite the stall. |
| C | 1 | 1 | Handshake; the consumer samples the payload on this edge. |
| After C | producer may deassert valid or present the next item | consumer-controlled | The consumed payload may change only after the handshake. |

Applied to this controller:

- The host holds request fields while `request_valid=1` and
  `request_ready=0`; acceptance is not transaction completion.
- The scheduler holds one stored request while SDRAM commands and the
  four-beat datapath operation execute.
- `dp_done` is an operation-completion pulse, not a host ready/valid
  handshake; the scheduler captures it under the completion guard.
- The host response is consumed only when `response_valid` and
  `response_ready` are both high at the same rising edge. While
  `response_valid=1` and `response_ready=0`, valid, data, and error must
  remain stable.

## READ, WRITE, and error behavior found

| Case | Current behavior | Audit result |
|---|---|---|
| Successful READ | `dp_read_data` is assembled low-beat-first by the physical engine and captured by the scheduler on guarded completion. | Existing path matches the contract; top-level bounded-model tests exercise readback. |
| Successful WRITE | The datapath waits for all four beats before `dp_done`; the scheduler captures `dp_read_data` without checking request direction. | **Contract violation:** the approved response convention requires zero `read_data` for WRITE, but the physical engine retains its prior READ result while performing WRITE. A READ followed by a WRITE can therefore return stale READ data in the WRITE response. Existing WRITE response tests check valid/error but do not check the data field. |
| Unaligned READ/WRITE | Accepted request gets one response with zero data and asserted error; scheduler does not issue the host's column command. | Matches the approved alignment-error convention; add explicit end-to-end checks for both directions and forbidden SDRAM commands. |
| Datapath error | The scheduler captures `dp_error`, but the physical top currently assigns `dp_error = 1'b0`; the present engine cannot report a physical datapath error. | No new error codes should be invented. Verify alignment/protocol errors; document datapath-error injection as a boundary-only test unless the interface is changed with approval. |
| Illegal/duplicate `dp_done` | Existing completion guard detects completion without a live, fired transfer and duplicate completion after `completion_seen`. | Guard exists, but end-to-end response count, storage integrity, and descriptor release behavior need focused testing. |

## Backpressure, admission, and maintenance

The response path uses one response slot, not a FIFO. While it is occupied:

- `response_valid`, `read_data`, and `error_status` remain asserted/stable
  until the response handshake.
- A new host request is not admitted; the contract does not permit
  same-edge pop-and-replace.
- Refresh requests remain accepted/queued independently. In
  `SCH_ARBITRATE`, refresh and tRAS maintenance have priority over new host
  admission, and do not clear or rewrite the response payload.

The Phase 7.2 modeled top test already holds a READ response under backpressure
while observing a physical AUTO REFRESH command, then consumes the response.
Phase 7.4 should retain that test and add corresponding response-slot
invariants around READ, WRITE, and error responses. Maintenance must remain
independent of response readiness; no scheduler redesign is proposed.

## Reset behavior

On reset, the scheduler clears response valid/data/error and its transaction
state; the datapath and descriptor slot also clear their local state. The
approved contract supports reset only while quiescent: no active host
operation, descriptor, burst, or pending response. Reset during a live
operation remains unsupported because the SDRAM has no reset pin and a WRITE
may have partially changed memory. Phase 7.4 should verify the quiescent
response reset state and must not claim safe mid-transaction reset or
exactly-once behavior across reset/replay.

## Existing regression failures and classification

Both legacy tests were reproduced from temporary testbench copies with only
their `$dumpfile`/`$dumpvars` statements removed. The test logic was
unchanged, no VCD was generated, and no waveform was used.

| Existing failure | Reproduced result | Classification and evidence |
|---|---|---|
| Phase 6 scheduler response-data assertion after the Phase 7.4 correction | FAIL at check 125, “host response preserves datapath data and error status.” The legacy test injects nonzero `dp_read_data` for a WRITE and expects that value in the host response. | **Outdated testbench assumption.** The approved contract requires `read_data=0` for WRITE responses. The RTL correction follows that convention; the legacy assertion is preserved unchanged. |
| Phase 6 scheduler check 152, “host response handshake releases the outstanding request” | Reproduced before the Phase 7.4 correction at check 152, 876000. At the failing state check, the response had been consumed, but refresh was pending and the scheduler had advanced into a maintenance command state instead of remaining in `SCH_ARBITRATE`. After the response-data correction, check 125 fails first, so check 152 is masked by the earlier legacy assertion. | **Outdated testbench assumption.** The assertion equates response consumption with scheduler idle/arbitration. The approved contract requires refresh/maintenance to proceed independently while a response is pending; response handshake does not promise that arbitration state is idle. The original assertion remains unchanged. |
| Phase 6.5 legacy top, “command valid dropped during backpressure” | FAIL at the legacy top's command-valid assertion. Diagnostic replay observed the scheduler in `SCH_DP_WAIT`, with `pending_action=ACTION_NONE`, while the test sampled `cmd_ready=0` and `cmd_valid=0`. | **Unknown pending focused investigation.** The scheduler had already advanced past command presentation, suggesting the test may assert backpressure after the command handshake, but the legacy test does not log the precise handshake edge. The compatibility wrapper also has an unconnected final `dp_desc_ready` input. Do not weaken this regression or claim the failure is resolved; Phase 7.4 should avoid relying on this legacy wrapper and leave its root-cause investigation separate unless the focused new tests expose the same failure. |

These are preserved failures, not evidence that the current Phase 7.4 response
path is broken. No legacy assertions were removed or weakened.

## Phase 7.2/7.3 verification rechecked for this audit

The following existing Icarus runners were executed successfully during this
audit:

| Test | Result |
|---|---:|
| Phase 7.2.1 DQ interface | PASS — 13 checks |
| Phase 7.2.2 WRITE serializer | PASS — 191 checks |
| Phase 7.2.3 READ capture | PASS — 36 checks |
| Phase 7.2.4 event integration | PASS — 809 checks |
| Phase 7.2.5/7.2.6 modeled top integration | PASS — 757 checks |
| Phase 7.3 standalone READ verification | PASS — 192 checks |

These are functional simulations, not physical timing closure. The existing
bounded top model covers READ/WRITE readback and refresh during a stalled READ
response, but it does not currently check that a WRITE response's
`read_data` is zero.

## Proposed Phase 7.4 architecture and verification

Reuse `response_valid_reg`, `response_data`, and `response_error` in the
scheduler. Do not add a response FIFO, tags, new host signals, or a second
response owner. Preserve the current request admission policy, completion
guard, physical datapath timing, refresh arbitration, Phase 5 tWR event, and
quiescent-reset-only contract.

The approved correction is implemented at guarded completion capture:
successful READs store `dp_read_data`; WRITEs and datapath-error responses
store zero; `response_error` continues to capture `dp_error`. No top-level
datapath or scheduler interface change was needed.

Focused verification should use the current bounded SDRAM top model and
self-checking tests to cover:

- READ result bit-for-bit, response count, and stable valid/data/error while
  stalled; consume only on the handshake.
- WRITE completion after beat 3, exactly-one response, zero response data,
  and stable response under backpressure.
- Unaligned READ and WRITE: one zero-data error response and no ACTIVE,
  READ, or WRITE command for the invalid host request.
- Illegal and duplicate completion signals: no lost/duplicated response and
  no overwrite of a pending response.
- Request valid while request ready is low; no second acceptance while the
  single response slot is occupied; admission after response consumption.
- Response ready without valid; no state corruption.
- Refresh/maintenance during stalled success and error responses, preserving
  response fields and descriptor/host-operation behavior.
- Quiescent reset clears response state; do not test or claim mid-transaction
  recovery.
- Deterministic randomized READ/WRITE data, strobes, request timing,
  response stalls, and refresh timing, checked by an accepted-request versus
  consumed-response scoreboard.

Implementation/test surfaces are `rtl/controller/sdram_command_scheduler.sv`,
`tb/integration/tb_phase7_4_host_response.sv`, its Icarus runner, and the
Phase 7.4 learning notes/report plus README and risk-register updates. The
legacy Phase 6/6.5 assertions remain intact. This is a response-path
milestone; it does not perform the Phase 7.5 integration milestone or claim
electrical timing/tRAS(max) closure.

## Audit conclusion

The existing architecture already separates request acceptance, datapath
completion, and host response consumption, and already owns one response
register that remains stable during host backpressure while refresh
continues. The confirmed stale-data defect in successful WRITE responses was
fixed with the approved direction/error-aware capture and covered by both a
focused scheduler test and the bounded physical-model integration. No
response-storage redesign was needed.
