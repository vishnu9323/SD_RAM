@echo off
setlocal

REM Placeholder infrastructure only. Vivado/XSim validation will be enabled
REM after the RTL and testbench sources exist and Vivado is available.

set "SCRIPT_DIR=%~dp0"
set "LOG_DIR=%SCRIPT_DIR%..\logs"
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"

echo PLACEHOLDER: XSim is not invoked for SDRAM RTL in Phase 0.> "%LOG_DIR%\xsim_placeholder.log"
echo PLACEHOLDER: Required future operations: SV compile, elaboration, simulation, XSim waveform, and log generation.>> "%LOG_DIR%\xsim_placeholder.log"

exit /b 0

