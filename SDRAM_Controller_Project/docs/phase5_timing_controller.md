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

`bank_tras_max_warning[n]` asserts at 11,999 cycles while bank `n` remains active. `bank_tras_max_deadline[n]` asserts at 12,000 cycles. `bank_tras_max_age_vector` exposes each bank's 14-bit age. These are scheduler status indications only: the checker never rejects PRECHARGE because of the tRAS maximum, allowing the scheduler to close the bank even at or beyond the deadline.

PRECHARGE ALL monitors every bank independently. The warning/deadline outputs are masked when a bank is inactive.

## Interface Additions

The existing query, accepted-command, and write-completion interface is retained. The following outputs were added:

| Signal | Meaning |
|---|---|
| `bank_tras_max_age_vector` | Four packed 14-bit bank active-duration ages; bank 0 occupies bits `[13:0]`. |
| `bank_tras_max_warning` | Per-bank early warning, asserted at 11,999 elapsed cycles. |
| `bank_tras_max_deadline` | Per-bank maximum-duration indication, asserted at 12,000 elapsed cycles. |

These outputs do not change command legality and do not reset or otherwise control the external SDRAM.

## Cycle Convention

For an accepted ACTIVE command at edge `N`, the per-bank tRAS-max age is zero at that edge. Each subsequent rising edge while the bank is active increments the age by one. The early warning is asserted one cycle before the configured 12,000-cycle deadline. The monitor saturates and is cleared by accepted PRECHARGE or PRECHARGE ALL; a new accepted ACTIVE starts a new age interval.

The existing timing checker counters retain their existing cycle convention. This review does not change candidate timing values.

## Approval-Gated Timing Values

The timing package contains candidate cycle values, but these remain subject to project approval and datasheet sign-off:

| Timing | Current package value | Status |
|---|---:|---|
| tMRD | 2 cycles | Approval pending; Phase 2 previously used/reported 3 cycles, so integration requires an explicit decision. |
| READ-to-PRECHARGE | 4 cycles for BL4/CL2 candidate | Approval pending; not declared datasheet-verified by this review. |
| tRTP | No implementation constant | No generic DDR-style tRTP was introduced. |

The local Micron PDF is `docs/datasheets/micron/micron-technology-mt48lc16m16a2fg-75-it-d-tr.pdf`. Its READ-to-PRECHARGE prose and Figure 26 were used in the earlier design discussion to derive the 4-cycle candidate, but this controller's candidate is explicitly not approved or signed off here. Package timing status fields remain pending. Other timing values were not changed in this review.

## Verification

The self-checking testbench uses timestamp records, independently of the RTL age counters. It stores the most recent ACTIVE bank and applies tRRD only when the proposed bank differs. The reference model updates command history only when its accepted-event input is asserted. A directed rejected-ACTIVE test verifies the bank remains active and its prior ACTIVE age advances normally instead of restarting.

Added/retained coverage includes:

- Same-bank reactivation at the tRC boundary.
- Different-bank ACTIVE attempts one cycle too early and at the tRRD boundary.
- Independent bank tRAS-max warnings and deadlines at 11,999 and 12,000 cycles.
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

The tRRD bank qualification and tRAS maximum monitor are implemented and covered by directed tests. The testbench passed 612 checks, including 500 pseudorandom query/acceptance events. This is not a claim that Phase 5 is fully approved: tMRD and READ-to-PRECHARGE remain approval-gated, and the tMRD candidate conflicts with the earlier Phase 2 report. No scheduler integration or physical-device reset behavior is included.
