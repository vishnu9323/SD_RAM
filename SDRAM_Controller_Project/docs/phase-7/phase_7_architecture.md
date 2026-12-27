# Phase 7.0 — SDRAM Data Path Architecture Audit

## Status and scope

This document records the Phase 7.0 audit. No RTL was modified and no data-path implementation is claimed. The Phase 1–6.6 regression baseline is 25,541 passing checks, as recorded by the Phase 6.6 baseline report. The new Phase 7.0 boundary test was executed separately; it checks the present top-level interface and deliberately does not model SDRAM data transfer.

## Device and project configuration

The target is Micron MT48LC16M16A2FG-75-IT, a 16-bit SDR SDRAM with four banks, 8,192 rows per bank, 512 columns per row, a 100 MHz project clock, BL4 sequential bursts, and CL2. A host payload is 64 bits, so it represents four 16-bit SDRAM words. The actual package definitions are in [`sdram_pkg.sv`](../rtl/common/sdram_pkg.sv). Timing values in [`sdram_timing_pkg.sv`](../rtl/common/sdram_timing_pkg.sv) remain marked `TIMING_PENDING`; this audit did not approve or change them.

## Existing architecture

```mermaid
flowchart LR
    H[Host request / response] --> S[Command scheduler]
    I[Initialization controller] -->|commands and CKE| S
    R[Periodic refresh controller] <-->|request / done| S
    S <-->|timing queries and accepted commands| T[Phase 5 timing controller]
    S <-->|row state and classification| B[Bank manager]
    P[Approval policy] -->|host / refresh / maintenance class gates| S
    S -->|command valid, bank, address| O[Command output stage]
    O -->|CS#, RAS#, CAS#, WE#, BA, A, CKE, CLK| M[SDRAM]
    S -. current dp_start / completion boundary .-> X[External datapath stub/interface]
    X -. current DQM input only .-> O
    M -. DQ is an undriven inout in this top .-> X
```

The scheduler is the command owner. It holds a selected command in its pending registers and uses `cmd_valid && cmd_ready` as the acceptance event. The top-level command stage is a zero-pipeline pin mapper: with reset released and CKE active, that same edge is the physical command sampling edge. Initialization, timing legality, bank state, refresh, and approval policy already exist. The missing piece is a datapath that drives and samples the SDRAM DQ bus.

The current top-level [`sdram_controller_top.sv`](../rtl/controller/sdram_controller_top.sv) exposes `sdram_dq` as `inout wire`, but contains no DQ driver, DQ input capture, burst counter, beat serializer, or datapath instance. Its `datapath_dqm` input is passed to the pin stage. The Phase 7.0 boundary test observes DQ as high impedance (`Z`) during the tested transaction; this is the expected current limitation.

## Current host transaction flow

1. The host holds `request_valid` and all request fields stable until `host_response.request_ready` is high on a rising edge. Acceptance is `request_valid && request_ready`.
2. The scheduler stores the accepted `host_request_t`, decodes `{bank,row,column}`, and asks the bank manager and timing controller whether it needs PRECHARGE, ACTIVE, or can issue the column command.
3. A selected SDRAM command is accepted on `cmd_valid && cmd_ready`. Phase 5 updates its timing state from this actual command handshake.
4. After a READ or WRITE command is accepted, the present scheduler enters `SCH_DP_START` and asserts `dp_start_valid`. It waits for `dp_start_ready`, then `dp_done`.
5. The scheduler captures `dp_read_data` and `dp_error` when it observes completion, asserts `response_valid`, and holds the response state until `host_request.response_ready`.

This describes scheduler boundary behavior, not physical read/write transfers. There is one scheduler transaction at a time and no transaction ID. A host must hold a request through backpressure and must consume a response before the scheduler returns to arbitration. Refresh is queued separately; it does not replace an already accepted host descriptor. It can be delayed by an active operation or a held host response.

## Proposed write architecture

```mermaid
sequenceDiagram
    participant Host
    participant Scheduler
    participant DP as Datapath
    participant SDRAM
    Host->>Scheduler: request_valid; accept and latch 64-bit data / 8 strobes
    Scheduler->>SDRAM: ACTIVE if needed; wait tRCD
    Scheduler->>DP: prepare descriptor and payload; wait ready
    Scheduler->>SDRAM: WRITE command at edge n
    DP->>SDRAM: beat 0 (16 bits) at edge n
    DP->>SDRAM: beats 1, 2, 3 at n+1, n+2, n+3
    DP-->>Scheduler: final-beat event starts Phase 5 tWR accounting
    DP-->>Scheduler: operation done / error
    Scheduler-->>Host: response_valid until response_ready
```

The data engine must be armed before the WRITE command edge. The Micron datasheet says the first write input is registered coincident with the WRITE command (tDWD = 0 clocks); four BL4 beats occupy consecutive clock edges. The existing `dp_start_valid` is asserted after that command edge, so it cannot by itself guarantee delivery of beat 0. The proposed boundary separates descriptor preparation from the command-aligned transfer-start event (the final signal names are not approved). The write payload is latched on host acceptance and remains stable while the engine is prepared.

Proposed mapping, pending host approval: beat `i` uses `write_data[16*i +: 16]`, low beat first; byte strobe `2*i` controls DQ[7:0] and `2*i+1` controls DQ[15:8]. If host strobes mean active-high byte enables, SDRAM DQM is the inverse mask for each byte because the Micron DQM input is active high to mask writes. The current project has not documented strobe polarity or byte ordering, so this is a proposal, not an established contract.

The eight-bit column field selects the starting column. Micron BL4 sequential mode wraps within a four-column aligned block. Therefore, a contiguous four-word host transaction should require `column[1:0] == 2'b00`, or the interface must explicitly define rotation/wrap behavior. This needs agreement before implementation.

`dp_write_burst_complete` must mean that beat 3 was actually accepted by SDRAM, exactly once, for the active bank. Phase 5 starts tWR tracking from this event. It must not mean merely that the WRITE command was issued or that a datapath descriptor was accepted.

## Proposed read architecture

The read engine must also be prepared before the READ command so that capture logic is active before SDRAM output data appears. After READ command edge `n`, CL2 determines the first data-output phase; the four BL4 output beats then advance on successive SDRAM clocks. At 100 MHz, the output timing must account for the datasheet's tAC(CL2) maximum of 6 ns, tOH minimum of 3 ns, and the actual board/input-delay budget. A same-edge RTL event label is not proof that a receiving register can sample data launched after that edge. The implementation must use an explicitly derived capture edge/phase and verify it against the device timing diagram and board constraints.

The proposed engine captures four x16 words in order and assembles the host result with beat 0 in bits `[15:0]`, beat 1 in `[31:16]`, beat 2 in `[47:32]`, and beat 3 in `[63:48]`. The host sees the 64-bit value only with `response_valid`. DQM is sampled differently for read-output masking than for write-input masking: the datasheet specifies two-clock READ output-mask latency. The read path should default to unmasked data unless an agreed read-strobe behavior is added.

## Proposed integrated block boundary

```mermaid
flowchart LR
    H[Host request / response] -->|request valid / ready| S[Scheduler / command owner]
    S -->|terminal result| R[One-entry response register]
    R -->|response valid / ready| H
    S -->|descriptor valid / ready| D[SDRAM data engine]
    S -. cancel before column command .-> D
    S -->|ACT / READ / WRITE / PRE / REF| C[Command pin stage]
    C --> M[SDRAM command pins]
    D -->|DQ output and output-enable| Q[DQ / DQM pad boundary]
    Q -->|DQ input| D
    Q <--> M
    D -->|write final beat, done, read data, error| S
```

The descriptor handshake says that the data engine has reserved state and is ready for the scheduled column command. The physical READ/WRITE command acceptance is the event that starts the SDRAM burst. The data engine owns the beat counter, DQ direction, DQM, read assembly, and completion. Phase 5 remains the timing-legality authority for command timing.

## Top-level integration assessment

Existing top-level command, bank, timing, refresh, and approval connections are present. The top has no physical data datapath. Future integration will need to:

- Add the data engine RTL and its testbench, after the interface is approved.
- Replace or close the current external `dp_*` boundary with an integrated descriptor/start/completion contract.
- Connect `sdram_dq` to separate internal input, output, and output-enable signals using a synthesis-supported pad/tri-state structure.
- Make the DQM source a datapath output with defined polarity and beat timing.
- Preserve the scheduler's command handshake as the only Phase 5 state-update event.
- Add interface and timing assertions without bypassing the approval or timing gates.

Likely files to review/modify in later milestones (not changed in Phase 7.0): `rtl/common/sdram_pkg.sv` if the agreed protocol changes; `rtl/controller/sdram_command_scheduler.sv` to coordinate pre-arm and column-command start; `rtl/controller/sdram_controller_top.sv` for datapath and DQ integration; new `rtl/datapath/sdram_data_path.sv` (or separate write/read blocks); new dedicated testbenches under `tb/datapath/`; and phase-specific runners under `sim/scripts/`. Exact module boundaries remain subject to Phase 7.1 approval.

## Timing evidence and tRAS maximum risk

The checked-in Micron Rev. W datasheet is [`micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf`](datasheets/micron/micron_technology_mt48lc16m16a2fg_75_it_d_tr.pdf). Its -75 AC table gives tRAS(max) = 120,000 ns, which is 12,000 cycles at the configured 10 ns period. The existing Phase 6.6 candidate warning age is 11,992 cycles, an eight-cycle lead. That lead is not proven sufficient.

Safe PRECHARGE may still depend on the remaining READ burst and read-to-precharge interval, or on the last WRITE beat and tWR. The scheduler also waits for datapath completion and host response consumption before it returns to arbitration. Those external waits have no finite contract. Thus the warning-to-safe-PRECHARGE bound is currently unbounded; no timing constant is changed and no tRAS(max) compliance claim is made. Phase 7.6 must either establish finite operation/response bounds and prove the margin, or change the architecture so maintenance can meet the deadline safely.

## Phase 7.0 evidence

- Boundary test: [`tb_phase7_0_architecture_audit.sv`](../tb/integration/tb_phase7_0_architecture_audit.sv)
- Runner: [`run_phase7_0.ps1`](../sim/scripts/run_phase7_0.ps1)
- Simulation log: [`phase7_0_architecture_audit_simulation.log`](../sim/logs/phase7_0_architecture_audit_simulation.log)
- Compile log: [`phase7_0_architecture_audit_compile.log`](../sim/logs/phase7_0_architecture_audit_compile.log)
- VCD: [`phase7_0_architecture_audit.vcd`](../sim/waveforms/phase7_0_architecture_audit.vcd)

The simulation completed with 35 checks and 7 physical command handshakes. It exercised the existing external datapath boundary and verified that DQ remains undriven. GTKWave did not expose a target window in this environment after launch; the VCD was generated but not visually inspected here. Open it with `gtkwave sim/waveforms/phase7_0_architecture_audit.vcd` from the project directory. Inspect `clk`, `reset_n`, `host_request`, `host_response`, `cmd_valid`, `cmd_ready`, `cmd_command`, `cmd_bank`, `cmd_address`, `command_issued`, `dp_start_valid`, `dp_start_ready`, `dp_done`, `dp_read_data`, `dp_error`, `dp_write_burst_complete`, `datapath_dqm`, `sdram_dqm`, `sdram_dq`, and `scheduler_state`.

## Phase 7.0 architectural decisions

The final signal-level contract, cycle diagrams, DQM truth mapping, reset policy, response decoupling, and conditional latency assumptions are in [`phase_7_interface_contract.md`](phase_7_interface_contract.md). The decisions are:

1. Accept only columns aligned to a four-word BL4 block (`column[1:0]==0`); accept an unaligned host request with one error response and no SDRAM command.
2. Treat host strobes as active-high byte enables; invert each byte enable into the corresponding active-high Micron DQM mask.
3. Accept and latch a datapath descriptor at least one full clock before READ/WRITE command acceptance. Command acceptance alone (`cmd_valid && cmd_ready`) launches the actual physical burst.
4. Require WRITE beat 0 to meet the WRITE edge; beats 1–3 follow on the next edges.
5. Capture READ beats at `n+2` through `n+5` for a CL2 READ sampled at `n`, subject to the 4 ns nominal tAC setup budget being closed with actual I/O and board constraints.
6. Support reset only while quiescent. Mid-burst reset produces an unknown/aborted host transaction, releases DQ, and requires device recovery and full reinitialization; exactly-once replay is not promised.
7. Use a one-entry response register decoupled from command arbitration so a host response stall cannot block scheduler maintenance/refresh.
8. Bound operation only under explicit finite descriptor, scheduler/timing, clock, and no-per-beat-stall assumptions. The host response consumption bound additionally assumes a bounded response_ready delay.
9. Allow the scheduler to cancel an armed but not yet commanded datapath descriptor when maintenance must run; retain the host request and re-offer it after maintenance. Once the column command is accepted, the burst is non-cancelable.

These are contract decisions only. Data-path RTL, board timing closure, reset recovery verification, and tRAS(max) proof remain open. A numeric safe-PRE bound must include descriptor acceptance or cancellation, remaining burst beats, read/write recovery, scheduler delay, command issue, and margin. No finite maximum for those terms has been implemented or verified yet; the eight-cycle lead therefore remains unproven.
