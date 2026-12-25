# Phase 7.0 — Architecture Risk Register

Phase 7.0 changed no RTL and granted no electrical, timing, or functional sign-off. The Phase 7.0 interface contract is approved and is authoritative for Phase 7.1. Status meanings: **Resolved** means the architecture/specification ambiguity is closed with cited evidence; implementation can still be pending. **Accepted** means the limitation is explicitly stated in the approved contract and is not claimed away. **Open** means closure evidence is absent.

| ID | Risk | Status | Evidence / residual risk |
|---|---|---|---|
| R7-01 | No physical DQ datapath | **Open** | The Phase 7.0 boundary test reports DQ=`Z`; no serializer, capture, pad OE, or integrated data path exists. |
| R7-02 | WRITE beat 0 / command alignment | **Resolved at specification level** | Micron Rev. W Table 13 p.30 says tDWD=0 clocks and p.61 says first data-in is registered coincident with WRITE. Final contract requires preaccepted descriptor and beat 0 at command edge. RTL verification remains open. |
| R7-03 | READ capture edge and electrical margin | **Open** | Figure 20 p.50 defines output start after n+1 and valid by n+2 for CL2; Table 12 gives -75 tAC(max)=6 ns and tOH(min)=3 ns. Cycle edge is specified, but no FPGA/board input-delay budget exists to prove setup/hold. |
| R7-04 | tRAS(max) margin | **Open** | 120 us is 12,000 cycles at 100 MHz; age 11,992 leaves 8 cycles. No verified finite operation/maintenance bound exists. |
| R7-05 | Host alignment and BL4 wrap | **Resolved at specification level** | Table 18 p.49 and text p.48 define BL4 wrap within an aligned four-column block. Final contract accepts only column[1:0]=0; other accepted requests return error without SDRAM command. RTL test remains open. |
| R7-06 | Strobe polarity and DQM lane mapping | **Resolved at specification level** | Host strobe is declared active-high byte-enable; Table 4 p.16 maps LDQM to DQ[7:0] and UDQM to DQ[15:8], with DQM high masking writes. Final truth mapping is in the interface contract. RTL tests remain open. |
| R7-07 | Host response stalls scheduler maintenance | **Resolved as architecture decision** | Final contract requires one-entry response storage decoupled from command arbitration. The current RTL still waits in response state; implementation/integration test remain open. |
| R7-08 | Reset during a burst | **Accepted limitation (approval pending)** | Supported reset is quiescent-only. Mid-burst reset releases DQ and discards local transaction state; memory contents/operation outcome are unknown and replay may duplicate a write. System reinitialization/recovery is required; no exactly-once-across-reset claim. |
| R7-09 | DQ tri-state and DQM physical integration | **Open** | Current top has external DQM input and undriven DQ; no FPGA pad primitive or board timing constraints were found. |
| R7-10 | Timing candidates and operating conditions | **Open** | Timing package values remain `TIMING_PENDING`. This audit did not change or approve timing constants; automotive refresh condition and other table/footnote reconciliations remain. |
| R7-11 | GTKWave visual review | **Open** | VCD exists and test passed, but GTKWave did not expose a target window. The waveform has not been visually inspected. |
| R7-12 | Bounded operation latency | **Open** | Contract now lists the finite environmental assumptions required, but no datapath exists and no maximum `L_desc` or host `L_rsp` is implemented/tested. |
| R7-13 | Maintenance while a descriptor is armed | **Resolved at specification level** | Contract defines `dp_cancel` before column-command acceptance; scheduler retains and reoffers the host request. No RTL or interleaving test exists yet, so implementation closure remains open. |

## Release gates

- Phase 7.1 implements only the approved interface protocol; no data transfer is included.
- Phase 7.2 WRITE implementation remains blocked until explicit Phase 7.1 approval.
- No tRAS(max) compliance statement is allowed until the bound is finite, mathematically derived, and verified against worst-case tests.
- No board-level DQ timing sign-off is allowed without the actual I/O and board timing budget.
- No baseline result is considered preserved if prior assertions or tests are weakened or removed.
- “Resolved at specification level” is not implementation sign-off; the corresponding Phase 7 tests and integration remain required.
