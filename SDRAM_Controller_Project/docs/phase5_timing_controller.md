# Phase 5 Timing Controller

## Scope and Authority

The timing controller is a command-legality checker. It does not drive SDRAM pins or choose commands. A scheduler may present a command only after `command_allowed` is asserted for that command. Timing history updates only on `command_accepted` or the actual `write_burst_complete` event.

Phase 6 drives `command_accepted` from the shared downstream event:

```systemverilog
command_fire = cmd_valid && cmd_ready;
```

## Timing Rules

The package values used by the checker remain project candidates pending device-grade and datasheet sign-off. Phase 6 does not change or promote their verification status.

| Timing | Current package value |
|---|---:|
| tRCD | 2 cycles |
| tRP | 2 cycles |
| tRAS minimum | 5 cycles |
| tRC | 7 cycles |
| tRRD | 2 cycles |
| tRFC | 7 cycles |
| tMRD | 2 cycles |
| tWR | 2 cycles after the final write-data beat |
| tREFI | 781 cycles |
| tRAS maximum | 12,000 cycles |

tRRD applies to ACTIVE commands to different banks. Same-bank ACTIVE spacing is covered by tRC in addition to the PRECHARGE/tRP sequence. No separate DDR-style tRTP parameter was introduced; the current SDR BL4/CL2 READ-to-PRECHARGE candidate is `TREAD_PRECHARGE_CYCLES=4` and remains pending approval.

## tRAS Maximum Status

The checker keeps a separate 14-bit elapsed-active counter per bank. At 100 MHz, `ceil(120,000 ns / 10 ns) = 12,000 cycles`. The implemented warning asserts at age 11,992, eight cycles before the deadline, and the deadline asserts at age 12,000. Both indications are masked when a bank is inactive.

The status does not change command legality. In particular, Phase 5 does not reject PRECHARGE at or after the tRAS maximum. The scheduler must still respect tRAS minimum, tWR, READ-to-PRECHARGE, and other timing restrictions.

The 8-cycle warning is not a guaranteed margin. The external datapath does not bound `dp_start_ready`, `dp_done`, or final write-beat timing. Phase 6 completes accepted datapath work before maintenance and never forces an illegal PRECHARGE. Without a bounded completion contract or a defined abort/recovery policy, guaranteed precharge before tRAS maximum cannot be claimed.

For an accepted ACTIVE at edge N, age is zero at that edge and increments on each later active edge. A new ACTIVE starts a new age interval. Accepted single-bank or all-bank PRECHARGE clears the corresponding age and status.

## Refresh-Recovery Status

`refresh_recovery_done` is a level output for tRFC after the most recently accepted AUTO REFRESH. It clears asynchronously on reset and synchronously on accepted AUTO REFRESH. At that acceptance edge age restarts at zero. The signal stays low until age reaches `TRFC_CYCLES`, then remains high until the next accepted AUTO REFRESH or reset.

At the current 7-cycle value, Phase 5 reports low at age 6 and high immediately after the edge that reaches age 7. Phase 6 uses this dedicated status after its AUTO REFRESH handshake; a NOP legality query is not a recovery indication.

## Interface Status Outputs

| Signal | Meaning |
|---|---|
| `bank_tras_max_age_vector` | Four packed 14-bit elapsed-active ages; bank 0 is bits `[13:0]`. |
| `bank_tras_max_warning` | Per-bank warning at age 11,992. |
| `bank_tras_max_deadline` | Per-bank deadline at age 12,000. |
| `refresh_recovery_done` | Level status for completion of the tRFC interval. |

These outputs do not reset or otherwise control the external SDRAM device.

## Verification

The timing-controller testbench uses an independent timestamp-based reference model. It updates that model only for accepted commands and completed write data. Directed coverage includes tRCD, tRP, tRAS minimum, same-bank tRC, cross-bank tRRD, tWR, READ-to-PRECHARGE, tRFC, tMRD, tREFI, rejected-command history, independent bank tRAS warning/deadline ages, and PRECHARGE at the maximum-duration deadline. It checks `refresh_recovery_done` low at age 6 and high at age 7. The regression also runs 500 deterministic randomized events.

Latest run:

```text
PASS: SDRAM timing controller tests completed: 621 checks, 500 random events
```

Run from the project root:

```powershell
powershell -ExecutionPolicy Bypass -File sim/scripts/run_phase5.ps1
```

Logs and waveform:

- `sim/logs/phase5_compile.log`
- `sim/logs/phase5_simulation.log`
- `sim/waveforms/phase5_timing_controller.vcd`

Icarus emits array-sensitivity notices for the four-bank arrays. They are non-fatal; compilation and simulation exit codes and the self-checking PASS result determine regression status. No Verilator or formal run was performed.

## Approval and Integration Limits

The checker implements the package's current timing values, but the timing package marks them pending. In particular, tMRD is currently 2 cycles while an earlier Phase 2 document reported a 3-cycle wait, and the 4-cycle READ-to-PRECHARGE candidate remains pending. Those values require explicit project approval and datasheet sign-off. This Phase 5 test does not approve timing values or cover physical SDRAM reset/pin behavior.
