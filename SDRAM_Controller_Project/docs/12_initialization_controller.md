# 12 SDRAM Initialization Controller

## Datasheet Power-Up Sequence

The Micron MT48LC16M16A2 datasheet, page 44, requires the SDRAM clock to be stable and at least 100 us to elapse before issuing any command other than NOP or COMMAND INHIBIT. One or more NOP or COMMAND INHIBIT commands must be applied during this interval and continue through its end; PRECHARGE ALL follows only after the interval completes.

The initialization controller uses system-level `init_start` as the indication that:

- Power supplies are valid.
- The SDRAM clock is stable.
- The reference point for the initialization power-up counter has arrived.

The 100 MHz target clock has a 10 ns period. The required 100 microsecond power-up interval is:

```text
100 us / 10 ns = 10,000 clock periods
```

The RTL uses `POWERUP_DELAY_CYCLES = 10,000`.
The interval is counted from the rising clock edge on which `init_start` is sampled in `INIT_IDLE`. In the testbench, the first PRECHARGE ALL acceptance occurs exactly 10,000 active clock edges after that `init_start` acceptance edge.

## CKE Policy

- Reset and `INIT_IDLE`: CKE is LOW.
- On the clock edge that accepts `init_start`, the FSM enters `INIT_POWERUP_WAIT`; CKE is HIGH during that state, including throughout the countdown.
- PRECHARGE and later initialization states: CKE remains HIGH.
- `INIT_COMPLETE`: CKE remains HIGH.

This deterministic transition occurs without attempting to detect supply or clock analog validity. `init_start` must not be asserted until both are valid.

## FSM States

- `INIT_IDLE`
- `INIT_POWERUP_WAIT`
- `INIT_PRECHARGE_ALL`
- `INIT_WAIT_TRP`
- `INIT_AUTO_REFRESH_1`
- `INIT_WAIT_TRFC_1`
- `INIT_AUTO_REFRESH_2`
- `INIT_WAIT_TRFC_2`
- `INIT_LOAD_MODE_REG`
- `INIT_WAIT_TMRD`
- `INIT_COMPLETE`

## Command-Request Interface

The initialization controller does not drive physical pins. It presents command requests for the future centralized command generator.

| Signal | Direction | Meaning |
|---|---|---|
| clk | input | 100 MHz controller clock |
| reset_n | input | Active-low reset |
| init_start | input | System-level initialization permission |
| cmd_ready | input | Future scheduler can accept command |
| cke | output | SDRAM CKE control |
| cmd_valid | output | Command request is valid |
| cmd | output | Existing `sdram_command_t` command |
| cmd_addr | output | 13-bit command address |
| cmd_ba | output | 2-bit bank address |
| init_busy | output | Initialization is in progress |
| init_done | output | tMRD wait completed |

A command is accepted only when `cmd_valid && cmd_ready`. A command is not superseded until the handshake occurs.

### Power-Up Command Integration Requirement

The current initialization request interface intentionally has `cmd_valid=0` during `INIT_POWERUP_WAIT`. This means only that the initialization controller has no command request to transfer. It does **not** prove that the SDRAM receives legal NOP or COMMAND INHIBIT values on its physical CS#, RAS#, CAS#, and WE# pins.

The future centralized command generator must satisfy this integration contract:

- While CKE is LOW, drive a legal COMMAND INHIBIT combination.
- From the `init_start` reference through the full 10,000-cycle wait, drive legal NOP or COMMAND INHIBIT control-pin values on every SDRAM clock, including after CKE is raised.
- Do not drive PRECHARGE ALL or another non-NOP/non-INHIBIT command before the power-up interval completes.
- When `cmd_valid=0` during initialization wait states, the generator must continue to drive a legal idle command rather than treating the absence of a request as permission to leave command pins undefined.
- Accept and forward PRECHARGE ALL only after the initialization controller presents it following completion of the wait.

The existing command request interface alone cannot guarantee or verify these physical-pin requirements because it has no physical command-pin outputs and no explicit indication that the controller is in the power-up sub-interval. `cmd_valid=0` is not a physical SDRAM command.

**Minimal future interface improvement proposal (not implemented here):** add a `powerup_active` output, asserted from acceptance of `init_start` until the 10,000-cycle wait completes. The centralized command generator can use it to force NOP or COMMAND INHIBIT while leaving the single physical command-pin driver in that generator. This adds one control signal but no second pin driver and does not change the command handshake. Until that signal is approved/added, the integrating scheduler must obtain equivalent phase information or conservatively emit legal NOP/COMMAND INHIBIT whenever no command is accepted during initialization.

## Initialization Command Sequence

1. PRECHARGE ALL:
   - `COMMAND_PRECHARGE`
   - A10 = 1
   - `BA = 00`
2. Wait tRP.
3. AUTO REFRESH #1.
4. Wait tRFC.
5. AUTO REFRESH #2.
6. Wait tRFC.
7. LOAD MODE REGISTER:
   - Address `13'h022`
   - `BA = 00`
8. Wait tMRD.
9. Assert `init_done`.

## Counter Convention

At command acceptance edge X, the controller enters the corresponding wait state and loads the counter with `N-1`. The wait counter is decremented on subsequent rising edges. The wait state transitions after the Nth clock edge relative to the accepting edge, and the next command can be accepted at edge X+N.

Verification measures command-to-command intervals using the monitor's active-edge acceptance cycle numbers. Therefore the exact expected differences are:

- PRECHARGE acceptance to AUTO REFRESH #1 acceptance: 2 cycles.
- AUTO REFRESH #1 to AUTO REFRESH #2 acceptance: 7 cycles.
- AUTO REFRESH #2 to LOAD MODE REGISTER acceptance: 7 cycles.
- LOAD MODE REGISTER acceptance to `init_done`: 3 cycles.
- `init_start` acceptance to PRECHARGE acceptance: 10,000 cycles.

The command request may become valid before the accepting edge; it is not issued/accepted until `cmd_valid && cmd_ready` at that rising edge. No command is accepted before the complete configured wait.

No wait counter underflows because decrements stop at zero.

## Timing Values

- Power-up: 10,000 cycles
- tRP: 2 cycles
- tRFC: 7 cycles
- tMRD: follows the current 2-cycle timing-package candidate. Earlier Phase 2 documentation recorded 3 cycles; approval and datasheet reconciliation remain pending.

The values are parameter defaults. All counters are parameterized and use the approved Phase 1 timing package for tRP, tRFC, and tMRD.

## Reset Behavior

Asynchronous reset clears the FSM to `INIT_IDLE`, CKE low, `cmd_valid` low, `init_done` low, `init_busy` low, and the wait counter clear.

Controller reset is not an SDRAM power-on reset and does not guarantee that the SDRAM has lost its prior state. Reset does not restart controller initialization unless `init_start` is asserted again. If the controller is restarted while the SDRAM remains powered, a defined recovery strategy is required before normal initialization commands are issued; that strategy must account for the SDRAM's retained/unknown state and datasheet command timing. This phase does not define or implement that recovery behavior.

## Central Scheduler Integration

The future scheduler will consume `cmd_valid/cmd/cmd_addr/cmd_ba` and return `cmd_ready`. Only the scheduler will arbitrate normal-controller commands and drive the future physical command pins.

## Testbench and Waveform

The directed testbench synchronizes to the internal `dut.state` enum for reset testing; it checks that each target state is active before asserting reset. Stimulus is driven on falling edges, while command acceptance and cycle logging are sampled on rising edges.

Reset is applied and verified in each of `INIT_POWERUP_WAIT`, `INIT_WAIT_TRP`, `INIT_WAIT_TRFC_1`, `INIT_WAIT_TRFC_2`, and `INIT_WAIT_TMRD`. Backpressure is tested for PRECHARGE ALL and AUTO REFRESH #1, verifying stable `cmd_valid` and payload, no acceptance while `cmd_ready` is low, and one acceptance when ready returns high.

The directed testbench also checks exact timing deltas, their minimum constraints, busy/done behavior, idle before start, no command request during wait states, no duplicate command, and no post-completion command. Since no physical command-pin generator is present in this phase, the testbench cannot verify that NOP/COMMAND INHIBIT reaches the SDRAM pins during power-up; that requirement is an explicit integration obligation.

The generated VCD is `sim/waveforms/phase2_init.vcd`. Open it in GTKWave and inspect:

- `clk`
- `reset_n`
- `init_start`
- `cke`
- `state`
- `cmd_valid`
- `cmd_ready`
- `cmd`
- `cmd_addr`
- `cmd_ba`
- `wait_counter`
- `init_busy`
- `init_done`
