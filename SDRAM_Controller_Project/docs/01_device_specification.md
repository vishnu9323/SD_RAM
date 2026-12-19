# 01 Device Specification

## Approved Target

- Project: Design and Verification of a Parameterized SDR SDRAM Controller Using SystemVerilog and UVM
- Device: Micron MT48LC16M16A2FG-75-IT
- Memory type: SDR SDRAM
- Capacity: 256 Mbits
- Data width: 16 bits
- Banks: 4
- Rows per bank: 8192
- Columns per row: 512
- Row address width: 13 bits
- Column address width: 9 bits
- Bank address width: 2 bits

## Approved Initial Configuration

- Clock: 100 MHz
- Clock period: 10 ns
- Burst length: 4
- CAS latency: 2
- Burst type: sequential
- Mode register: `13'h022`
- RTL language: SystemVerilog
- Verification: self-checking SystemVerilog testbench followed by UVM

STATUS: PENDING DATASHEET VALIDATION

