# Phase 6.5 Micron Timing Audit and Sign-Off

## Scope and Source

Inspected the repository's local copy of the exact Micron MT48LC16M16A2FG-75-IT datasheet, Rev. W (05/15 EN):
[`micron-technology-mt48lc16m16a2fg-75-it-d-tr.pdf`](datasheets/micron/micron-technology-mt48lc16m16a2fg-75-it-d-tr.pdf).

Table 12 is on printed page 29 (PDF page 29); Table 13 and note 21 are on printed page 30–31 (PDF pages 30–31). Figure 43 is on printed page 73 (PDF page 73) and explicitly describes BL=4, CL=2 READ followed by manual PRECHARGE. Figure 45 is a BL=1 single READ example and is not the correct reference for the current BL4 constant. Earlier Phase 6 audit text citing Figure 45 for BL4 was incorrect and is corrected in the Phase 6 audit record.

## Conversion Rules

The project target is 100 MHz, with `TARGET_CLOCK_PERIOD_PS=10,000` (10 ns). Minimum time constraints use ceiling division so the programmed cycle count is not shorter than the datasheet minimum. Maximum interval constraints use floor division so the programmed interval is not longer than the datasheet maximum. Clock-count requirements remain clock counts. The refresh period derives from the 64 ms/8192-row standard refresh window; the datasheet separately lists 16 ms for automotive conditions.

| Parameter | Datasheet basis for -75 | Conversion at 100 MHz | Existing package candidate | Sign-off |
|---|---:|---:|---:|---|
| tRCD | 20 ns minimum | ceil(20/10) = 2 | 2 | MATCH, project approval pending |
| tRP | 20 ns minimum | ceil(20/10) = 2 | 2 | MATCH, project approval pending |
| tRAS minimum | 44 ns minimum | ceil(44/10) = 5 | 5 | MATCH, project approval pending |
| tRAS maximum | 120,000 ns maximum | floor(120,000/10) = 12,000 | 12,000 | MATCH, maximum enforcement remains unproven |
| tRC | 66 ns minimum | ceil(66/10) = 7 | 7 | MATCH, project approval pending |
| tRFC | 66 ns minimum | ceil(66/10) = 7 | 7 | MATCH, project approval pending |
| tRRD | 15 ns minimum | ceil(15/10) = 2 | 2 | MATCH, project approval pending |
| tWR manual PRECHARGE | 15 ns minimum, Table 12 note 14 | ceil(15/10) = 2 | 2 | MATCH, project approval pending |
| tWR auto PRECHARGE | 1 tCK + 7.5 ns, Table 12 note 13 | ceil((10+7.5)/10) = 2 | 2 | MATCH as a cycle count; auto-precharge is not used by current scheduler |
| tMRD | Table 13 gives 2 tCK; note 21 states JEDEC and PC100 specify 3 clocks | 2 from table, but 3 may govern protocol profile | 2 | CONFLICT / approval required |
| Refresh interval | 64 ms / 8192 rows = 7.8125 us | floor(781.25) = 781 | 781 | MATCH to standard window; project refresh/temperature approval pending |
| Power-up pause | 100 us, Table 12 note 2 | 100 us / 10 ns = 10,000 | 10,000 | MATCH, board clock startup assumptions pending |
| BL4/CL2 READ-to-manual-PRECHARGE | Figure 43 shows READ at T2 and PRECHARGE at T6 | T6 - T2 = 4 | 4 | MATCH, project approval pending |

The tWR manual conversion is based on Table 12's distinct manual PRECHARGE value (note 14), not the auto-PRECHARGE formula. For auto PRECHARGE the fractional minimum is 17.5 ns at 100 MHz and therefore rounds up to two clocks. The READ/PRECHARGE cycle gap is read from the command timeline in Figure 43 for the project's BL4/CL2 mode; Figure 45 is not used.

## Timing Status

No RTL timing value is changed by this audit. Package status flags remain `TIMING_PENDING`. The tMRD table/note conflict, refresh temperature/policy choice, exact part operating-condition confirmation, board clock implementation, and system-level approval remain open sign-off items. The timing table is an audit of current candidates, not a declaration that they are approved for hardware.
