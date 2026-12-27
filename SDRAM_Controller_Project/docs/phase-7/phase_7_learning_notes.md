# Phase 7 Learning Notes — Step 7.0

> **Reconciliation note:** The interface policy, signal meanings, alignment rule, strobe mapping, READ sample edges, reset behavior, response decoupling, and cancellation behavior below now follow the approved `phase_7_interface_contract.md`. Earlier exploratory descriptions of `dp_start_valid` occurring after the column command describe the old RTL only; they are superseded as the target interface. The old RTL behavior remains relevant only as a before-implementation finding.

## 1. Why the datapath is a separate block

The scheduler decides *which SDRAM command* may happen and *when* it is legal. A datapath decides *which bits* travel on the 16-bit DQ bus, in which beat, and whether the controller is driving or sampling. Keeping these responsibilities separate makes command timing easier to review and data-bus behavior easier to test.

## 2. The width conversion

The host transfers 64 bits per request while this SDRAM transfers 16 bits per clock beat. Therefore `64 / 16 = 4` beats are needed. A small beat counter selects the four slices for WRITE and the inverse assembly positions for READ. The counter must advance only on the real beat event, not merely when a command or descriptor is accepted.

## 3. What an edge means

At a rising SDRAM clock edge, the device samples command, address, bank, DQM, and write data subject to setup/hold requirements. For BL4 WRITE, beat 0 is sampled on the WRITE command edge; the remaining three beats follow on the next edges. For READ with CL2, output data appears later than the command. The output transition and the controller's safe capture edge are distinct concepts: device tAC is measured after a clock edge, so a receiving flop cannot be assumed to capture new data at that same edge. Use the datasheet waveform and a real timing budget to choose the sampling phase.

## 4. Handshakes are different events

- Host request acceptance stores one transaction.
- Command acceptance changes SDRAM command/timing state.
- Datapath descriptor acceptance reserves/arms transfer resources.
- Final write beat starts tWR accounting.
- Datapath completion creates a terminal result.
- Host response acceptance releases the result slot.

Treating all of these as one “done” event causes lost first beats, premature responses, or incorrect recovery timing.

## 5. Current limitations to remember

- DQ is not driven or captured by the current RTL.
- `dp_start_valid` currently follows READ/WRITE command acceptance, too late to guarantee WRITE beat 0.
- There is no finite datapath completion or host response latency.
- The eight-cycle tRAS warning lead is unproven; it cannot cover unbounded stalls.
- Column alignment, byte-lane/strobe polarity, reset during a burst, and timeout recovery need explicit contracts.
- Existing timing values are still marked pending; do not silently treat candidate constants as timing sign-off.

## 6. Waveform-reading method

Start with `clk` and `reset_n`. Then find host request acceptance (`request_valid && request_ready`), command acceptance (`cmd_valid && cmd_ready`), and response acceptance (`response_valid && response_ready`). Add the command enum/address/bank and datapath valid/ready/done. Check that payload/descriptor fields remain stable while valid is stalled. For a future WRITE waveform, inspect WRITE command and DQ beat 0 at the same SDRAM edge, then three sequential beats and one final-beat event. For a future READ waveform, compare READ edge, CL2 output phase, four DQ words, capture enables, assembly, and response. The current Phase 7.0 VCD has no physical DQ beats; it proves the boundary is incomplete.

## 7. Phase 7.0 interview practice

### 30-second explanation

“The controller already owns command scheduling, bank tracking, timing legality, initialization, refresh, and pin encoding. The missing subsystem is the x16 data path. A 64-bit host request maps to four SDRAM beats. The WRITE engine has to be ready before the WRITE command because SDRAM samples the first write word on the command edge. The READ engine must be armed before the command and capture four beats after CL2 using a phase derived from tAC and the board timing. Today the DQ bus is undriven, completion/response latency is unbounded, and the eight-cycle tRAS warning margin is not proven.”

### Detailed explanation

The host handshake stores one request. The scheduler may issue PRECHARGE or ACTIVE before a column command, respecting Phase 5 and approval gates. Command acceptance is the precise state-update event. The datapath should separately accept a descriptor and reserve state before the READ/WRITE edge. The READ/WRITE command then starts physical transfer. For WRITE, data and DQM must meet setup at that same edge; beats advance once per clock. For READ, CL2 delays output data and tAC means the external receiver needs a justified sampling phase. The engine assembles four x16 words, reports exact final-write-beat timing for tWR, and returns one terminal result. Host response backpressure must not corrupt that result. A finite tRAS(max) guarantee also needs a finite bound on any operation and response delay that can postpone a safe PRECHARGE.

### Questions to answer before Phase 7.1

1. Why is `dp_start_valid` after the WRITE command not enough to guarantee the first data beat?
2. What is the difference between accepting a host request and accepting an SDRAM command?
3. Why does `dp_write_burst_complete` need to identify the actual fourth data beat?
4. Why is a same-edge RTL sample not automatically safe for a CL2 READ output?
5. What happens to the tRAS(max) proof if `response_ready` can stay low forever?
6. How does BL4 sequential wrapping affect an unaligned 64-bit host request?
7. Which signal/data fields must stay stable while a ready/valid source is stalled?
8. What recovery is needed if reset asserts during an SDRAM burst?

The following earlier wording is superseded by the approval and contract above: “These are learning prompts only. They do not approve the proposed signal naming or policy. The next milestone remains blocked on explicit Phase 7.0 approval.” Phase 7.0 has since been approved; this note does not authorize Phase 7.2.

## Phase 7.0 closure decisions

- An x16 BL4 transaction starts on a four-column boundary. Reject an unaligned request with an error response and issue no SDRAM command.
- Host strobe bits are byte enables (`1=write this byte`). For beat `i`, the low byte uses strobe `[2*i]` and DQM[0]; the high byte uses `[2*i+1]` and DQM[1]. DQM is a mask, so invert the enables.
- Descriptor handshake reserves and arms the data engine before the SDRAM column command. `dp_column_fire` is the accepted READ/WRITE command edge and starts the physical burst. Descriptor fields stay stable until descriptor handshake, and the handshake occurs at least one full clock before that edge.
- An armed descriptor can be canceled only before the column command so refresh or tRAS maintenance can proceed. Canceling the datapath descriptor does not cancel the accepted host request; the scheduler keeps it and may reoffer it later. After the SDRAM command edge, the four-beat burst cannot be canceled.
- WRITE beat 0 is sampled at the WRITE command edge. Because tDS is 1.5 ns and tDH 0.8 ns for the -75 part, data and DQM need valid setup/hold around that exact edge.
- CL2 READ at edge `n`: DQ starts after `n+1`, beat 0 is valid by and captured at `n+2`, beats 1–3 are captured at `n+3..n+5`. The nominal setup budget is only 4 ns (`10 ns - 6 ns tAC`) before board, skew, jitter, and receiver setup are subtracted. That timing still needs real constraints.
- A one-entry response register is separate from scheduler arbitration. A stalled host response may block new host admission, but it must not block refresh/tRAS maintenance selection.
- Reset is supported only when quiescent. Mid-transaction reset is an abort with unknown SDRAM-side outcome; host retry can duplicate a write. After a safe device recovery condition, full initialization must run again.
- Internal latency bounds need finite scheduler and descriptor acceptance, a continuously running clock, valid timing, and no physical per-beat stalls. Response consumption additionally needs a bounded host response_ready delay.

The Phase 7.0 choices close interface questions only. DQ implementation, board timing closure, reset recovery verification, bounded-latency measurements, and tRAS(max) proof remain open.
