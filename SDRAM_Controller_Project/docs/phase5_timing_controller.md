# Phase 5 Timing Controller Review

## Scope

The timing controller is a command-legality checker only. It does not drive SDRAM pins or issue commands. The scheduler presents a query and may issue the corresponding command only when `command_allowed` is asserted. Timing history changes only from `command_accepted` events and `write_burst_complete` events.

## Review Corrections

### tRRD

The controller stores the bank of the most recently accepted ACTIVE command. tRRD is checked only when a proposed ACTIVE targets a different bank. Same-bank ACTIVE spacing remains governed by tRC, in addition to the required PRECHARGE/tRP sequence.

### tRAS Maximum Monitoring

The existing 8-bit minimum-timing age remains unchanged. A separate 14-bit per-bank active-duration counter represents the 12,000-cycle tRAS maximum:

```text
ceil(120,000 ns / 10 ns) = 12,000 cycles
```

The current RTL warning predicate asserts at 11,999 cycles, one cycle before the 12,000-cycle deadline. That lead is not sufficient for a scheduler that may need to finish an outstanding BL4 operation and wait for recovery. The required architecture target is an 8-cycle lead, warning at age 11,992, subject to the bounded-datapath limitation below. `bank_tras_max_deadline[n]` asserts at 12,000 cycles. `bank_tras_max_age_vector` exposes each bank's 14-bit age. These are scheduler status indications only: the checker never rejects PRECHARGE because of the tRAS maximum, allowing the scheduler to close the bank even at or beyond the deadline.

Candidate warning-lead calculation at the current, still-pending values:

```text
lead = max(BL4 remaining transfer + tWR, READ-to-PRECHARGE) + scheduler response
	= max(4 + 2, 4) + 2
	= 8 controller cycles
warning age = 12,000 - 8 = 11,992 cycles
```

The 4-cycle BL4 term conservatively permits a full four-beat transfer to remain; tWR is measured from the final input beat. The 4-cycle READ-to-PRECHARGE value is itself an unapproved candidate. The two scheduler cycles reserve time to select maintenance and register/present the PRECHARGE command. This is a proposed warning margin, not a new SDRAM timing parameter, and must be recalculated if approved timing values or scheduler latency differ.

**Guarantee limitation:** the current datapath contract does not bound `dp_start_ready` latency or guarantee when `dp_done` and `write_burst_complete` arrive. Therefore no fixed warning threshold can guarantee PRECHARGE before tRAS maximum for every possible datapath stall. The 8-cycle margin is sufficient only if integration guarantees the BL4 transfer starts promptly and finishes within the assumed four-cycle remaining-burst bound. Otherwise the scheduler can prioritize PRECHARGE and prevent new work, but cannot guarantee the deadline without a bounded datapath contract or an explicit recovery/abort policy. No illegal PRECHARGE may be forced to meet the deadline.

PRECHARGE ALL monitors every bank independently. The warning/deadline outputs are masked when a bank is inactive.

## Interface Additions

The existing query, accepted-command, and write-completion interface is retained. The following outputs were added:

| Signal                     | Meaning                                                                                                                                               |
| -------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `bank_tras_max_age_vector` | Four packed 14-bit bank active-duration ages; bank 0 occupies bits `[13:0]`.                                                                          |
| `bank_tras_max_warning`    | Current RTL asserts at 11,999 cycles; required architecture target is 11,992 cycles (8-cycle lead), subject to the bounded-datapath limitation above. |
| `bank_tras_max_deadline`   | Per-bank maximum-duration indication, asserted at 12,000 elapsed cycles.                                                                              |
| `refresh_recovery_done`    | Required new level output: indicates tRFC elapsed since the most recently accepted AUTO REFRESH.                                                      |

These outputs do not change command legality and do not reset or otherwise control the external SDRAM.

## Cycle Convention

For an accepted ACTIVE command at edge `N`, the per-bank tRAS-max age is zero at that edge. Each subsequent rising edge while the bank is active increments the age by one. The current RTL warning is asserted one cycle before the configured 12,000-cycle deadline; the architecture target is to assert it eight cycles before the deadline. The monitor saturates and is cleared by accepted PRECHARGE or PRECHARGE ALL; a new accepted ACTIVE starts a new age interval.

The existing timing checker counters retain their existing cycle convention. This review does not change candidate timing values.

### Refresh Recovery Status Cycle Convention

`refresh_recovery_done` is a level indication, not a pulse. It clears asynchronously on reset and synchronously on every accepted AUTO REFRESH. At that acceptance edge the refresh age is zero and the output remains LOW. It remains LOW while elapsed age is less than `TRFC_CYCLES`; it asserts on the first rising edge at which the age reaches `TRFC_CYCLES`, and remains HIGH until the next accepted AUTO REFRESH or reset.

For the current 7-cycle tRFC candidate, the boundary test must observe LOW one cycle before the boundary (age 6) and HIGH immediately after the boundary edge (age 7). The scheduler must use this status after its accepted AUTO REFRESH; a NOP legality query is not evidence that recovery completed. This is a required interface/test change and is not yet implemented in Phase 5 RTL.

## Approval-Gated Timing Values

The timing package contains candidate cycle values, but these remain subject to project approval and datasheet sign-off:

| Timing            |          Current package value | Status                                                                                                     |
| ----------------- | -----------------------------: | ---------------------------------------------------------------------------------------------------------- |
| tMRD              |                       2 cycles | Approval pending; Phase 2 previously used/reported 3 cycles, so integration requires an explicit decision. |
| READ-to-PRECHARGE | 4 cycles for BL4/CL2 candidate | Approval pending; not declared datasheet-verified by this review.                                          |
| tRTP              |     No implementation constant | No generic DDR-style tRTP was introduced.                                                                  |

The local Micron PDF is `docs/datasheets/micron/micron-technology-mt48lc16m16a2fg-75-it-d-tr.pdf`. Its READ-to-PRECHARGE prose and Figure 26 were used in the earlier design discussion to derive the 4-cycle candidate, but this controller's candidate is explicitly not approved or signed off here. Package timing status fields remain pending. Other timing values were not changed in this review.

## Verification

The self-checking testbench uses timestamp records, independently of the RTL age counters. It stores the most recent ACTIVE bank and applies tRRD only when the proposed bank differs. The reference model updates command history only when its accepted-event input is asserted. A directed rejected-ACTIVE test verifies the bank remains active and its prior ACTIVE age advances normally instead of restarting.

Added/retained coverage includes:

- Same-bank reactivation at the tRC boundary.
- Different-bank ACTIVE attempts one cycle too early and at the tRRD boundary.
- Independent bank tRAS-max warnings and deadlines at 11,999 and 12,000 cycles.
- Required future tRAS warning-margin checks at age 11,991, 11,992, and deadline age 12,000.
- Required future `refresh_recovery_done` checks at age `TRFC_CYCLES-1` and exactly `TRFC_CYCLES`.
- PRECHARGE ALL remains allowed at the maximum-duration indication.
- No history restart after a rejected command query.
- Existing tRCD, tRP, tRAS(min), tWR, READ-to-PRECHARGE candidate, tRFC, tMRD, refresh-deadline, reset, and 500 randomized events.

Latest Icarus result:

```text
PASS: SDRAM timing controller tests completed: 612 checks, 500 random events
```

Compile and run from the project root:

```powershell
iverilog -g2012 -Wall -s tb_sdram_timing_controller -o sim/icarus/phase5_timing_controller.vvp rtl/common/sdram_pkg.sv rtl/common/sdram_timing_pkg.sv rtl/controller/sdram_timing_controller.sv tb/unit/tb_sdram_timing_controller.sv
vvp sim/icarus/phase5_timing_controller.vvp
```

Waveform: `sim/waveforms/phase5_timing_controller.vcd`.

Icarus emits its `constant selects in always_* processes are not currently supported` notice for the combinational block; simulation completes successfully. No Verilator/SVA formal run was performed.

## Review Status and Limitations

The tRRD bank qualification and tRAS maximum monitor are implemented and covered by directed tests. The existing RTL still uses the one-cycle warning threshold; the 8-cycle warning and `refresh_recovery_done` are required follow-up changes, not implemented behavior. The testbench passed 612 checks, including 500 pseudorandom query/acceptance events. This is not a claim that Phase 5 is fully approved: tMRD and READ-to-PRECHARGE remain approval-gated, and the tMRD candidate conflicts with the earlier Phase 2 report. No scheduler integration or physical-device reset behavior is included.
