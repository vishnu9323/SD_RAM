# PHASE 1 CONFIGURATION

## Purpose

Phase 1 establishes shared SystemVerilog packages and the fixed-BL4 host interface contract only. It does not implement SDRAM RTL, initialization, address decoding, bank management, timing control, datapaths, refresh, or UVM.

## Classification

- **PROJECT CONFIGURATION:** 100 MHz, 10 ns period, -75 speed grade, industrial temperature grade, BL4, sequential burst, CAS latency 2, 16-bit DQ, four banks.
- **EXTRACTED FROM SUPPLIED TIMING DOCUMENT:** Candidate tRCD, tRP, tRAS, tRC, tRFC, tRRD, manual-precharge tWR, tMRD, tREFI, and tRAS maximum values.
- **VERIFIED FROM ORIGINAL DATASHEET:** The physical SDRAM command pin encodings remain represented by the datasheet-compatible `{CS_N,RAS_N,CAS_N,WE_N}` values.
- **DESIGN DECISION:** 64-bit BL4 host payloads, active-high byte strobes, 24-bit logical address, handshake contract, and beat ordering.
- **PENDING VALIDATION:** Final original-datasheet page/footnote and speed-grade verification of every extracted timing candidate and the mode-register value.

## Device Configuration

- Device: Micron MT48LC16M16A2FG-75-IT
- SDRAM: 256 Mbits / 32 MBytes
- Data: DQ[15:0]
- Banks: four, BA[1:0]
- Rows: 8192 per bank
- Columns: 512 per row
- Row address: 13 bits
- Column address: 9 bits
- Address pins: A[12:0]
- DQM: DQM[1:0]

## Fixed BL4 Host Transaction

One host request represents one complete four-beat SDRAM burst.

### Request Structure

`host_request_t` is packed as 99 bits:

| Field | Width | Direction/meaning |
|---|---:|---|
| request_valid | 1 | Host requests a transaction |
| read_not_write | 1 | 1 = READ, 0 = WRITE |
| address | 24 | Packed `{bank[1:0], row[12:0], column[8:0]}` |
| write_data | 64 | Four 16-bit write beats |
| write_strobe | 8 | Active-high byte enables |
| response_ready | 1 | Host can accept a response |

Width calculation: `1 + 1 + 24 + 64 + 8 + 1 = 99`.

### Response Structure

`host_response_t` is packed as 67 bits:

| Field | Width | Direction/meaning |
|---|---:|---|
| request_ready | 1 | Controller can accept a new request |
| response_valid | 1 | Controller presents a valid response |
| read_data | 64 | Four 16-bit read beats |
| error_status | 1 | 1 indicates an error |

Width calculation: `1 + 1 + 64 + 1 = 67`.

### Handshake Contract

- Request acceptance: `request_valid && request_ready`
- Response acceptance: `response_valid && response_ready`
- The host holds request fields stable until request acceptance.
- The controller holds response fields stable while `response_valid` is asserted and `response_ready` is low.

No handshake logic is implemented in Phase 1.

## BL4 Beat Ordering

- Beat 0: `write_data[15:0]` or `read_data[15:0]`
- Beat 1: `write_data[31:16]` or `read_data[31:16]`
- Beat 2: `write_data[47:32]` or `read_data[47:32]`
- Beat 3: `write_data[63:48]` or `read_data[63:48]`

Beat 0 corresponds to the starting SDRAM column. Subsequent beats correspond to sequential burst locations.

## Byte-Strobe Ordering

The host byte strobe is active-high:

| Strobe bit | Payload byte |
|---|---|
| 0 | write_data[7:0] |
| 1 | write_data[15:8] |
| 2 | write_data[23:16] |
| 3 | write_data[31:24] |
| 4 | write_data[39:32] |
| 5 | write_data[47:40] |
| 6 | write_data[55:48] |
| 7 | write_data[63:56] |

For each beat:

- DQM[0] = inverse of the lower-byte host enable.
- DQM[1] = inverse of the upper-byte host enable.

No DQM datapath logic is implemented in Phase 1.

## Address Mapping

The logical address remains `{bank[1:0], row[12:0], column[8:0]}`.

- ACTIVE presents bank and row on BA/A.
- READ or WRITE presents bank and the starting column on BA/A.
- Fixed BL4 is a four-word transaction.
- Alignment and boundary handling are reserved for the later address-decoder design.

## Timing Configuration

All extracted values are candidate values and remain pending original-datasheet verification.

| Parameter | Supplied value | Integer representation | Status |
|---|---:|---|---|
| tRCD | 20 ns | 2 cycles | PENDING |
| tRP | 20 ns | 2 cycles | PENDING |
| tRAS minimum | 44 ns | 5 cycles | PENDING |
| tRAS maximum | 120 us | 120 us | PENDING |
| tRC | 66 ns | 7 cycles | PENDING |
| tRFC | 66 ns | 7 cycles | PENDING |
| tRRD | 15 ns | 2 cycles | PENDING |
| tWR manual precharge | 15 ns | 2 cycles | PENDING |
| tMRD | Table/footnote clarification | 3 cycles | PENDING |
| tREFI | 7.8125 us | 781 cycles | PENDING |
| tRTP | No separately named minimum | No constant | PENDING |

Minimum timing conversion uses ceiling division:

```text
required_cycles = CEILING(required_time_ps / 10,000 ps)
```

The 64 ms industrial refresh window requires 8192 AUTO REFRESH commands.

tWR is the manual-precharge value and is not an auto-precharge recovery value. tRAS maximum does not implement row timeout logic.

tRTP is not populated as an arbitrary constant. It will be derived later from the original READ timing diagrams and command rules.

## Mode-Register Discrepancy

The supplied timing document contains an inconsistency: its field table yields CAS latency 2 and burst length 4, while the same document's `0x042` statement is not consistent with that field table.

Derived field value:

- Reserved A[12:10]: `000`
- Write burst A[9]: `0`
- Operating mode A[8:7]: `00`
- CAS latency A[6:4]: `010`
- Burst type A[3]: `0`
- Burst length A[2:0]: `010`

Calculation: `32 + 2 = 34 decimal = 13'h022`.

`BA[1:0]` for LOAD MODE REGISTER is `00`.

STATUS: PENDING ORIGINAL-DATASHEET PAGE VALIDATION

## Package Dependencies

`rtl/common/sdram_timing_pkg.sv` contains clock and timing definitions. `rtl/common/sdram_pkg.sv` contains device geometry, commands, states, and host structures. The smoke test imports both.

## Smoke Test

Run with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File sim/scripts/run_phase1.ps1
```

The test executes under Icarus Verilog and verifies widths, beat slices, strobe patterns, command encodings, extracted timing constants, status values, and derived mode-register fields.

