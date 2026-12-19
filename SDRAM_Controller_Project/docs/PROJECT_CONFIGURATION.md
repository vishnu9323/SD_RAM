# PROJECT CONFIGURATION

## APPROVED

- Project title: Design and Verification of a Parameterized SDR SDRAM Controller Using SystemVerilog and UVM
- Target SDRAM: Micron MT48LC16M16A2FG-75-IT
- Memory organization: 256 Mbits, 16-bit data, 4 banks, 8192 rows, 512 columns
- Address widths: 13-bit row, 9-bit column, 2-bit bank
- SDRAM clock: 100 MHz
- Clock period: 10 ns
- Burst length: 4
- CAS latency: 2
- Burst type: sequential
- Mode register: `13'h022`
- RTL language: SystemVerilog
- Verification methodology: simulation-first, self-checking testbenches, then UVM
- Centralized command scheduler: APPROVED
- Manual precharge baseline: APPROVED
- Open-page policy: APPROVED
- FPGA board: NOT SELECTED

## PENDING

- Datasheet timing details: STATUS: PENDING DATASHEET VALIDATION
- Address mapping concept: STATUS: PENDING DATASHEET VALIDATION
- Host interface concept: STATUS: PENDING DATASHEET VALIDATION
- FPGA board selection: STATUS: PENDING BOARD SELECTION

## NOT YET IMPLEMENTED

- SDRAM RTL
- Initialization FSM
- Address decoder
- Bank manager
- Timing controller
- READ/WRITE datapath
- Refresh logic
- Command generation
- UVM components

