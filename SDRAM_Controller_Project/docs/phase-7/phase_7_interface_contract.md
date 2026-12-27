# Phase 7.0 — Proposed Host and Datapath Interface Contract

> **Approved Phase 7.0 contract:** The “Final interface contract” section is authoritative for Phase 7.1. Earlier exploratory wording is superseded. This file specifies the protocol; Phase 7.1 implementation and verification results are recorded separately.

## Current package shapes

The actual definitions in `rtl/common/sdram_pkg.sv` are:

| Type | Fields | Packed width |
|---|---|---:|
| `host_request_t` | request_valid (1), read_not_write (1), address (24), write_data (64), write_strobe (8), response_ready (1) | 99 bits |
| `host_response_t` | request_ready (1), response_valid (1), read_data (64), error_status (1) | 67 bits |

Address is `{bank[1:0], row[12:0], column[8:0]}`. The request/response types contain no transaction tag, byte address, length, busy indication, separate write-data channel, or explicit cancel signal.

## Handshakes that exist today

| Event | Current definition | Consequence |
|---|---|---|
| Host request accepted | `request_valid && request_ready` at a rising edge | Scheduler copies the full request into `stored_host`; only one operation is tracked. |
| SDRAM command accepted | `cmd_valid && cmd_ready` | Scheduler's held command and Phase 5 timing state advance on this event. |
| Datapath descriptor accepted | `dp_start_valid && dp_start_ready` | Currently occurs after a READ/WRITE command was accepted. This is too late to guarantee the first WRITE beat at that same command edge. |
| Write burst complete | `dp_write_burst_complete` | External input to Phase 5; no current DQ engine proves it corresponds to beat 3. |
| Datapath operation complete | `dp_done` | Scheduler captures `dp_read_data` and `dp_error`; there is no separate done-ready signal. |
| Host response consumed | `response_valid && request.response_ready` | Scheduler remains in the response state until accepted; no finite ready bound exists. |

## Proposed host protocol

1. The host asserts `request_valid` with operation, address, payload, and strobe, and holds every field stable until a rising edge with `request_ready=1`.
2. Exactly one request is accepted per `request_valid && request_ready` edge. The scheduler captures its descriptor and payload. No second request is accepted while the current operation or response is outstanding.
3. The controller returns exactly one terminal response for an accepted request. `response_valid`, `read_data`, and `error_status` remain stable until `response_ready` is sampled high on a rising edge.
4. The host keeps `response_ready` independent of `request_valid`; if the existing bundled structure is retained, each field has the same stable-across-stall requirement as a conventional ready/valid interface.
5. A reset during an active SDRAM operation is not safely recoverable under the current protocol. Phase 7.1 must specify whether system reset is prohibited mid-transaction, whether reset causes a controller reinitialization and host retry, or whether an explicit abort/recovery response is added. No current signal can cancel an SDRAM-side operation.

The current interface provides no timeout. Adding a timeout alone is unsafe: it can report an error while the SDRAM is still performing a burst or waiting for recovery. Any timeout must be paired with a safe abort/reinitialization protocol.

## Proposed datapath protocol

The current `dp_start_valid/ready` meaning is not sufficient for both command timing and payload transfer. Proposed conceptual events:

| Proposed event | Meaning |
|---|---|
| `op_desc_valid/ready` | Scheduler offers bank, row/column, direction, and buffered write payload/strobe. Ready means the datapath has reserved storage and is armed. It does not mean SDRAM data transfer has started. |
| `column_cmd_accepted` | Existing `cmd_valid && cmd_ready` for READ or WRITE. Starts the physical burst. For WRITE, beat 0 must already be stable at the SDRAM pins for this edge. For READ, the receiver must already be armed. |
| `write_burst_complete` | One-cycle event at the accepted final (fourth) write beat; drives Phase 5 tWR accounting for the accepted bank. |
| `op_done` | Terminal completion pulse after all four beats have been transferred/captured, with `read_data` and `error` valid on that event. Must not occur before descriptor acceptance or be lost during start/command backpressure. |
| `response_valid/ready` | Host terminal result; held stable until consumed. |

Names and exact signal-level changes are proposals for Phase 7.1 review. In particular, a descriptor can be accepted before a column command while `column_cmd_accepted` must stay the only event that starts a real SDRAM burst.

## Beat, address, and mask proposal

- Four x16 words map low beat first: `write_data[15:0]`, `[31:16]`, `[47:32]`, `[63:48]`.
- Read assembly is the inverse: beat 0 becomes `read_data[15:0]`, through beat 3 in `[63:48]`.
- Require `column[1:0] == 0` for a contiguous four-word transaction, or formally define the device's aligned-block wrap and host rotation behavior. The datasheet's BL4 sequential counter wraps within the selected aligned four-column block.
- If `write_strobe` is active-high byte enable, map each pair of bits to DQM by inversion: `DQM[0]=~strobe[2*i]` for the low byte and `DQM[1]=~strobe[2*i+1]` for the high byte on beat `i`. This polarity/order is not specified by current project comments and needs approval.
- Micron DQM is active-high mask. During writes it masks the input byte with zero-cycle write-mask latency; during reads it controls output masking with two-clock latency. Do not reuse write-mask timing assumptions for READ.

## Latency and backpressure contract

The current repo provides no maximum latency for `dp_start_ready`, `dp_done`, or host `response_ready`. It therefore cannot guarantee finite host transaction completion. Conditional bounds can be introduced only after a datapath implementation and environmental assumptions exist:

```text
L_read  <= L_host_admit + L_sched + L_command_issue
           + L_descriptor_ready + L_CAS/data_capture + L_response_accept
L_write <= L_host_admit + L_sched + L_command_issue
           + L_descriptor_ready + 4 beat edges + L_response_accept
```

These are equations, not current guarantees. Scheduler command issue is zero extra pipeline cycles at the top's direct output stage when reset and CKE allow issue. Host and datapath backpressure can otherwise be unbounded. Refresh requests remain queued while the scheduler is busy; an accepted host transaction is retained. The scheduler cannot return to arbitration until its operation completes and the host consumes the response, so refresh and tRAS maintenance can wait behind those events.

## Reset and errors

Current `dp_error` is sampled with `dp_done` and copied to `error_status`; no error code or invalid-address classification exists. A host request with a nonaligned column has no defined error behavior. Asynchronous reset clears controller state, but SDRAM has no reset pin and may retain an open row or pending operation. A post-reset initialization/recovery sequence and host retry semantics must be agreed before a reset-safe transaction guarantee is claimed.

## Datasheet references

Use the checked-in Micron Rev. W datasheet at `docs/datasheets/micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf`: Table 4 p.16 for DQM lane mapping and read/write masking; Table 12 p.29 for -75 AC values; Table 13 p.30 for command-to-data timing; Figures 19/20 p.47–50 for programmed BL4/CL2 behavior; and the WRITE timing diagram p.61 for first write-data registration coincident with WRITE. Project timing constants remain `TIMING_PENDING`; this contract does not approve them.

## Final interface contract

The choices below close Phase 7.0 interface ambiguity. They do not claim implementation, board timing closure, or tRAS(max) compliance.

### Transaction and address policy

- One accepted host transaction is one aligned four-column BL4 operation in one bank and one open row.
- `address[23:22]` is bank, `[21:9]` is row, and `[8:0]` is column. The request is valid only when `address[1:0] == 2'b00`.
- An unaligned request is accepted at the host interface, then returns one error response with `read_data=0`; it issues no ACTIVE/READ/WRITE command for that request. The policy avoids silently relying on BL4 wrap/rotation semantics.
- Host byte strobes are **active-high byte enables**: 1 means that byte is written; 0 means preserve the SDRAM byte.
- Each beat `i=0..3` uses `write_data[16*i +: 16]`, with beat 0 in `[15:0]` and beat 3 in `[63:48]`. Read assembly is the inverse.
- For beat `i`, DQ[7:0] maps to strobe `[2*i]` and DQ[15:8] maps to strobe `[2*i+1]`. Micron DQM is an active-high mask, so `DQM[0]=~write_strobe[2*i]` and `DQM[1]=~write_strobe[2*i+1]`. Thus strobe `8'hFF` yields DQM `2'b00` for all beats and `8'h00` yields `2'b11` for all beats.
- During READ, DQM stays `2'b00` so output data is not masked. Read-side DQM has two-clock output-mask latency; it is not treated like write-side zero-clock masking.

### Host-side signals and semantics

The existing packed request/response types remain the Phase 7.0 contract. Directions are relative to the controller top.

| Signal | Direction | Width | Meaning and cycle rule |
|---|---|---:|---|
| `host_request.request_valid` | input | 1 | Host presents one request. Hold high and keep all request fields stable until accepted. |
| `host_response.request_ready` | output | 1 | Controller can capture a request. |
| `host_request.read_not_write` | input | 1 | 1=READ, 0=WRITE; stable with request. |
| `host_request.address` | input | 24 | `{bank[1:0],row[12:0],column[8:0]}`; stable with request. |
| `host_request.write_data` | input | 64 | Four little-beat-order x16 words; stable with request. Ignored for READ. |
| `host_request.write_strobe` | input | 8 | Active-high byte enables, two per beat; stable with request. Ignored for READ. |
| `host_request.response_ready` | input | 1 | Host can consume response on this edge. Independent of request fields. |
| `host_response.response_valid` | output | 1 | One response is available; held until response handshake. |
| `host_response.read_data` | output | 64 | Four x16 READ beats assembled low beat first; zero for WRITE or error. Stable while response is stalled. |
| `host_response.error_status` | output | 1 | Valid only with response_valid; 1 indicates alignment or datapath error. |

Host request acceptance is exactly `request_valid && request_ready` sampled at a rising edge. Host response consumption is `response_valid && response_ready` sampled at a rising edge. Each accepted request gets exactly one terminal response unless reset interrupts the transaction; reset behavior is specified below. No transaction ID or multiple outstanding request support is defined.

`request_ready` may assert only after initialization, when the single host-operation slot and one-entry response slot are both available and the scheduler selects host admission. It stays low while `response_valid` is high; there is no same-edge response-pop/new-request bypass in this contract. Pending refresh/maintenance can still run while the response slot is occupied.

### Datapath and command-side signals

Names below are the Phase 7.1 implementation contract. A descriptor has one slot. Directions are relative to the datapath module.

| Signal | Direction | Width | Meaning and cycle rule |
|---|---|---:|---|
| `dp_desc_valid` | scheduler → datapath | 1 | Descriptor is stable and available. Hold until ready. |
| `dp_desc_ready` | datapath → scheduler | 1 | Descriptor slot is free. A handshake latches the complete descriptor and arms the transfer engine. |
| `dp_desc_write` | scheduler → datapath | 1 | 1=WRITE, 0=READ. |
| `dp_desc_bank` | scheduler → datapath | 2 | Target bank. |
| `dp_desc_column` | scheduler → datapath | 9 | Aligned column; low two bits must be zero. |
| `dp_desc_write_data` | scheduler → datapath | 64 | Buffered WRITE payload. |
| `dp_desc_write_strobe` | scheduler → datapath | 8 | Active-high byte-enable vector. |
| `dp_busy` | datapath → scheduler | 1 | High after descriptor acceptance and through the `dp_done` pulse; goes low after the scheduler samples that pulse on the following rising edge. |
| `dp_cancel` | scheduler → datapath | 1 | One-cycle cancellation of an accepted descriptor only before `dp_column_fire`; clears the armed descriptor, causes no SDRAM command or dp_done, and releases DQ. The scheduler retains the host request and may offer it again after maintenance. |
| `dp_column_fire` | scheduler → datapath | 1 | One-cycle event on the exact READ/WRITE command acceptance edge (`cmd_valid && cmd_ready` with the corresponding column command). Not a separate ready/valid channel. |
| `dp_dq_in` | top/pad → datapath | 16 | Sampled SDRAM DQ input. |
| `dp_dq_out` | datapath → top/pad | 16 | SDRAM write data. |
| `dp_dq_oe` | datapath → top/pad | 1 | 1 drives DQ; 0 releases DQ. It is asserted early enough for beat-0 tDS and remains asserted through at least tDH after beat 3. |
| `dp_dqm` | datapath → SDRAM pins | 2 | Active-high byte masks, mapped as above. |
| `dp_write_burst_complete` | datapath → timing controller | 1 | High during the cycle before the fourth WRITE beat edge; Phase 5 samples it on that edge. |
| `dp_write_burst_bank` | datapath → timing controller | 2 | Descriptor bank, stable when write_burst_complete is high. |
| `dp_done` | datapath → scheduler | 1 | One-cycle pulse asserted after the final beat edge; scheduler samples it on the following rising edge. |
| `dp_read_data` | datapath → scheduler | 64 | Stable with dp_done; final assembled READ data. |
| `dp_error` | datapath → scheduler | 1 | Stable with dp_done; datapath terminal error indication. |

`dp_desc_valid` and its payload remain stable while `dp_desc_ready=0`. A descriptor must handshake at least one full controller clock before `dp_column_fire`, so the WRITE engine can satisfy DQ/DQM setup. `dp_column_fire` is illegal unless a matching descriptor is already busy/armed. Before `dp_column_fire`, the scheduler may pulse `dp_cancel` to yield to refresh/tRAS maintenance; during cancel, `dp_desc_valid` is low, the accepted host request remains stored, and it is reoffered after maintenance. `dp_cancel` and `dp_column_fire` must never be asserted for the same descriptor on the same edge. After `dp_column_fire`, cancellation is illegal and the fixed burst must finish. The datapath may not wait for a per-beat ready signal: a fixed-length SDRAM burst has no beat-level backpressure. It must have all four write words buffered before command acceptance and capture all four read beats at the defined edges.

At `dp_column_fire`, descriptor direction/bank/column must match the accepted command. A mismatch is a protocol error and must not silently launch a different burst. `dp_done` cannot precede `dp_column_fire`. For WRITE, `dp_write_burst_complete` is the fourth-beat event and occurs before `dp_done`; for READ, dp_done follows capture of beat 3. `dp_read_data` and `dp_error` are meaningful only with dp_done.

### WRITE cycle timing

Let edge `n` be the accepted WRITE command. The descriptor was accepted at or before edge `n-1`. Beat 0 and its DQM are already driven and satisfy setup at edge `n`.

```text
edge                 n-1             n              n+1            n+2            n+3             n+4
event                descriptor      WRITE + beat0  beat1          beat2          beat3           scheduler sees done
                                  accepted
DQ                   descriptor      word[15:0]     word[31:16]    word[47:32]    word[63:48]     released after hold
DQM                  descriptor      mask beat0     mask beat1     mask beat2     mask beat3
dp_write_burst_complete                                               low            HIGH before n+3 edge; sampled at n+3
dp_done                                                                          asserted after n+3; sampled at n+4
```

For -75 at CL2 operating conditions, Table 12 gives `tDS=1.5 ns` and `tDH=0.8 ns` for data-in; DQM setup/hold is also 1.5/0.8 ns. These are pin-level requirements around every beat edge. `dp_dq_oe` must be active early enough that beat 0 meets tDS. If the command is stalled, DQ data, DQM, bank, column, and descriptor remain stable; the beat counter advances only on the accepted command and following clock edges.

### READ timing analysis from Micron Rev. W

For the -75 part, Table 12 p.29 specifies `tCK(CL2) >= 10 ns`, `tAC(CL2) <= 6 ns`, `tOH >= 3 ns`, and `tHZ(CL2) <= 6 ns`. Figure 20 and its text on p.50 say that if READ is registered at edge `n`, with CL=`m`, output starts driving after `n+m-1` and is valid by `n+m`. Therefore, with CL2:

- READ is sampled at edge `n`.
- DQ begins driving after edge `n+1`.
- Beat 0 is valid by edge `n+2` and is captured on edge `n+2`.
- Beats 1, 2, and 3 are captured on edges `n+3`, `n+4`, and `n+5`.
- The datapath asserts dp_done after the beat-3 capture edge `n+5`; the scheduler samples it at `n+6`.

This is a same-clock synchronous capture contract, not capture on the READ edge. The nominal setup budget for beat 0 is `10 ns - 6 ns = 4 ns`, before subtracting controller setup time, output/input board delay, clock skew, jitter, and uncertainty. The hold check must include the datasheet's 3 ns minimum tOH, minimum board delay, receiver hold time, and skew. No board constraints or FPGA input-delay constraints are currently in the repository, so these equations do **not** establish electrical timing closure. Phase 7.3 must add/validate the actual constraint budget and check all four beats.

```text
edge                 n              n+1             n+2             n+3             n+4             n+5             n+6
event                READ command   CL2 latency     capture beat0   capture beat1   capture beat2   capture beat3   scheduler sees done
SDRAM DQ             Hi-Z           starts after    beat0 valid     beat1           beat2           beat3           burst complete/Hi-Z per device timing
                                     this edge       by this edge
dp_capture           armed          armed           sample          sample          sample          sample
dp_done              0              0               0               0               0               asserted after edge; 1 at n+6 sample
```

Micron Table 4 p.16 maps LDQM to DQ[7:0] and UDQM to DQ[15:8]. Table 13 p.30 gives two-clock DQM-to-READ-output-disable latency (`tDQZ=2 tCK`) and zero-clock WRITE input mask timing (`tDQM=0 tCK`); the read path therefore holds both DQM bits low for unmasked data.

### Reset, response storage, and latency

- Reset is only permitted by the system contract while the controller is quiescent: no accepted host operation, no active descriptor/burst, and no unconsumed response. This is the normal supported reset case. Following reset, host admission remains closed until `init_start` has run the complete initialization sequence and `initialization_done` is high.
- If reset nevertheless asserts mid-operation, the controller immediately releases DQ, clears local state, and produces no terminal response for the interrupted request. The SDRAM operation may be partial/unknown; a WRITE may have changed some bytes. There is no exactly-once guarantee across reset and host replay may duplicate a write.
- After reset release, the full initialization sequence must complete before host admission: power-up delay, PRECHARGE ALL, two AUTO REFRESH commands, LOAD MODE REGISTER, and tMRD wait. If reset interrupted a live burst, system/board sequencing must first ensure the device is again in a legal initialization condition (power-cycle or equivalent documented recovery). RTL reset alone is not a memory reset.
- A one-entry response register is **required to be decoupled from scheduler command arbitration**. On dp_done, the scheduler deposits the terminal result into the response slot and can return to refresh/maintenance arbitration independent of host response_ready. With one response slot and one host transaction slot, host request admission may remain blocked until the response is consumed; refresh and tRAS maintenance must not be blocked by that response stall.
- Bounded internal latency is conditional on: stable 100 MHz clock and legal SDRAM timing; reset released and CKE active; finite scheduler/timing waits; descriptor handshake within a specified maximum `L_desc`; no datapath stall once descriptor is accepted; a fixed four-beat burst with no per-beat backpressure; and a response slot available at completion. Host-visible response consumption is bounded only if the host asserts response_ready within a specified `L_rsp`.
- Under those assumptions, from the accepted column command edge, WRITE beat 3 is sampled at `n+3` and response_valid can be produced no later than the scheduler's `n+4` completion sample; READ beat 3 is sampled at `n+5` and response_valid can be produced no later than `n+6`. Request-to-response bounds additionally include row conflict/PRECHARGE/ACTIVE/tRCD waits, descriptor preparation, refresh arbitration, and timing approval. These bounds are contract targets, not measured or verified RTL results.
- No arbitrary timeout is specified. A timeout needs a safe SDRAM abort/reinitialization path; without it, it could signal an error while the physical burst or recovery is still in progress.
- The tRAS(max) proof must establish a finite bound `L_safe = L_desc_or_cancel + L_remaining_burst + L_read/write_recovery + L_scheduler_to_PRE + L_cmd_issue + margin`. The current eight-cycle warning lead cannot be compared to a numeric `L_safe`: descriptor acceptance has no implemented maximum, timing constants remain pending, the current scheduler still holds in host-response state, and no full integration/maintenance test exists. The response register and pre-command descriptor cancel are architecture requirements, not verified hardware today.
