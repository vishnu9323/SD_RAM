# 14 SDRAM Bank Manager

## Purpose and Scope

The bank manager tracks bank open/idle state and each bank's currently open row. It classifies requests but does not generate commands or enforce SDRAM timing.

The SDRAM has four independent banks, each with 8192 rows. Each bank has an independent `bank_state_t` and row register.

## Classification

`bank_request_result_t` is separate from the bank state enum. Its literals are `BANK_CLASS_IDLE`, `BANK_CLASS_ROW_HIT`, and `BANK_CLASS_ROW_CONFLICT`; the `BANK_CLASS_` prefix avoids collision with the existing `BANK_IDLE` bank-state literal.

- Idle bank request -> `BANK_CLASS_IDLE`.
- Active bank and requested row equals open row -> `BANK_CLASS_ROW_HIT`.
- Active bank and requested row differs -> `BANK_CLASS_ROW_CONFLICT`.

The result is combinational and does not change bank state. `request_result_valid` follows `request_valid`. When no request is valid, result defaults to idle, selected state defaults to `BANK_IDLE`, selected row and active flag are zero, while all-bank outputs continue to reflect tracked records.

`ROW_HIT` only identifies an open-row match; it does not mean READ or WRITE is immediately timing-legal.

## Interface

Inputs:

- `clk`, active-low asynchronous `reset_n`
- Request valid, bank, and row from the address decoder
- One accepted-command event per cycle: `command_accepted`, `accepted_command`, `accepted_bank`, and the 13-bit `accepted_address`

Outputs:

- Request result valid and classification
- Selected bank state, open row, and active flag
- Four-bit `bank_active_vector`, indexed by bank number
- Packed `bank_open_rows`; each row occupies `bank * SDRAM_ROW_ADDR_WIDTH +: SDRAM_ROW_ADDR_WIDTH`

The command event must represent a command actually accepted by the centralized scheduler/generator handshake. A merely requested command must not assert `command_accepted`.

## State Updates

- Accepted ACTIVE: opens `accepted_bank` and stores `accepted_address[12:0]`.
- Accepted PRECHARGE with A10 low: idles only `accepted_bank` and clears its row.
- Accepted PRECHARGE with A10 high: idles all banks and clears every row.
- Accepted NOP, COMMAND INHIBIT, READ, WRITE, AUTO REFRESH, LOAD MODE REGISTER, and BURST TERMINATE: no bank-state change.
- Unaccepted command fields: no state change.
- Reset: clears all internal bank states to `BANK_IDLE` and all open rows to zero. This resets only controller tracking state and does not physically reset the SDRAM.

For simultaneous request classification and accepted command, classification before the active edge uses the pre-edge bank records. The accepted event updates records at that edge; combinational classification then reflects the new state.

## Responsibility Boundary

The bank manager does not enforce tRCD, tRP, tRAS, tRC, tRFC, or other timing. It does not perform arbitration, buffering, command generation, READ/WRITE execution, refresh scheduling, auto-precharge, or bank interleaving.

The future scheduler may consume the classification and bank records when deciding which command request to issue. Timing legality remains another module's responsibility.

## Verification

`tb/bank_management/tb_sdram_bank_manager.sv` includes directed checks for reset, ACTIVE, hit/conflict classification, independent bank rows, single PRECHARGE, PRECHARGE ALL, ignored commands, unaccepted commands, back-to-back events, and row boundaries 0/8191 for every bank. It also executes 1,000 deterministic randomized request/command events against an independent reference model. The executed Icarus Verilog 12.0 run passed 21,721 checks with no failures.

Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File sim/scripts/run_phase4.ps1
```

## Waveform

The run creates `sim/waveforms/phase4_bank_manager.vcd`. Inspect request fields/classification and accepted-command inputs alongside `bank_active_vector`, `bank_open_rows`, and the internal per-bank state/row records. The waveform includes directed examples of ACTIVE, row hit/conflict, single PRECHARGE, PRECHARGE ALL, and independent open rows.
