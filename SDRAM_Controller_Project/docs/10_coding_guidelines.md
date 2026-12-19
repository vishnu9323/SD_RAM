# 10 Coding Guidelines

## RTL Rules

- Use synthesizable SystemVerilog.
- Use `logic` for RTL signals.
- Use `always_ff` for sequential logic.
- Use `always_comb` for combinational logic.
- Use nonblocking assignments in sequential blocks.
- Use blocking assignments in combinational blocks.
- Avoid inferred latches.
- Use explicit reset behavior.
- Use named parameters and `localparam`.
- Avoid unexplained numeric constants.
- Avoid arbitrary delays in synthesizable RTL.
- Avoid multiple drivers.
- Use clear module interfaces.
- Follow single-responsibility module design.

## Verification Rules

- Every module must have an independent testbench.
- Every testbench must check expected results.
- Every testbench must generate a clear PASS/FAIL report.
- Verify reset behavior.
- Verify boundary conditions.
- Verify timing conditions.
- Use waveform inspection.
- Maintain regression logs.
- Compilation alone is not functional verification.

