param(
    [ValidateRange(1, 3600)]
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $scriptDir "..\..")).Path
$logDir = Join-Path $projectRoot "sim\logs"
$buildDir = Join-Path $projectRoot "sim\icarus"
$waveDir = Join-Path $projectRoot "sim\waveforms"
New-Item -ItemType Directory -Force -Path $logDir, $buildDir, $waveDir | Out-Null

$sources = @(
    (Join-Path $projectRoot "rtl\common\sdram_pkg.sv"),
    (Join-Path $projectRoot "rtl\common\sdram_timing_pkg.sv"),
    (Join-Path $projectRoot "rtl\initialization\sdram_init.sv"),
    (Join-Path $projectRoot "rtl\frontend\sdram_address_decoder.sv"),
    (Join-Path $projectRoot "rtl\bank_management\sdram_bank_manager.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_timing_controller.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_command_scheduler.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_periodic_refresh_controller.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_command_approval_policy.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_command_output_stage.sv"),
    (Join-Path $projectRoot "rtl\datapath\sdram_datapath_descriptor.sv"),
    (Join-Path $projectRoot "rtl\datapath\sdram_datapath.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_controller_top.sv"),
    (Join-Path $projectRoot "tb\integration\tb_phase7_0_architecture_audit.sv")
)
$compileLog = Join-Path $logDir "phase7_0_architecture_audit_compile.log"
$simulationLog = Join-Path $logDir "phase7_0_architecture_audit_simulation.log"
$stderrLog = Join-Path $logDir "phase7_0_architecture_audit_simulation_stderr.log"
$waveform = Join-Path $waveDir "phase7_0_architecture_audit.vcd"
$vvpOutput = Join-Path $buildDir "phase7_0_architecture_audit.vvp"

$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue
if (-not $iverilog -or -not $vvp) {
    throw "Icarus Verilog or VVP is unavailable."
}
foreach ($source in $sources) {
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Required Phase 7.0 audit source is missing: $source"
    }
}
foreach ($artifact in @($compileLog, $simulationLog, $stderrLog, $waveform)) {
    if (Test-Path -LiteralPath $artifact) {
        Remove-Item -LiteralPath $artifact -Force
    }
}

$compileArgs = @("-g2012", "-Wall", "-s", "tb_phase7_0_architecture_audit",
                 "-o", $vvpOutput) + $sources
$ErrorActionPreference = "Continue"
& $iverilog.Source @compileArgs *> $compileLog
$compileExit = $LASTEXITCODE
$ErrorActionPreference = "Stop"
if ($compileExit -ne 0) {
    throw "Phase 7.0 audit compile failed with exit code $compileExit. See $compileLog"
}

$processInfo = New-Object System.Diagnostics.ProcessStartInfo
$processInfo.FileName = $vvp.Source
$processInfo.Arguments = '"' + $vvpOutput + '"'
$processInfo.WorkingDirectory = $projectRoot
$processInfo.UseShellExecute = $false
$processInfo.CreateNoWindow = $true
$processInfo.RedirectStandardOutput = $true
$processInfo.RedirectStandardError = $true
$simProcess = New-Object System.Diagnostics.Process
$simProcess.StartInfo = $processInfo
[void]$simProcess.Start()
$stdoutTask = $simProcess.StandardOutput.ReadToEndAsync()
$stderrTask = $simProcess.StandardError.ReadToEndAsync()
if (-not $simProcess.WaitForExit($TimeoutSeconds * 1000)) {
    $simProcess.Kill()
    $simProcess.WaitForExit()
    $stdoutTask.Result | Set-Content -LiteralPath $simulationLog -Encoding utf8
    $stderrTask.Result | Set-Content -LiteralPath $stderrLog -Encoding utf8
    throw "Phase 7.0 audit simulation exceeded $TimeoutSeconds seconds."
}
$simProcess.WaitForExit()
$stdoutTask.Result | Set-Content -LiteralPath $simulationLog -Encoding utf8
$stderrTask.Result | Set-Content -LiteralPath $stderrLog -Encoding utf8
if ($simProcess.ExitCode -ne 0) {
    throw "Phase 7.0 audit simulation failed with exit code $($simProcess.ExitCode). See $simulationLog"
}

$simulationText = Get-Content -LiteralPath $simulationLog -Raw
if ($simulationText -match "(?im)^\s*(FAIL:|FATAL:)") {
    throw "Phase 7.0 audit testbench reported a failure. See $simulationLog"
}
$passMatch = [regex]::Match($simulationText,
    "PASS: Phase 7\.0/7\.2 datapath integration audit completed: (\d+) checks, (\d+) physical commands")
if (-not $passMatch.Success) {
    throw "Phase 7.0 audit testbench did not report PASS. See $simulationLog"
}
if (-not (Test-Path -LiteralPath $waveform -PathType Leaf) -or
    (Get-Item -LiteralPath $waveform).Length -eq 0) {
    throw "Phase 7.0 audit testbench completed without a non-empty waveform."
}

Write-Output "PASS: Phase 7.0 architecture audit completed with $($passMatch.Groups[1].Value) checks and $($passMatch.Groups[2].Value) physical commands."
Write-Output "  Compile: $compileLog"
Write-Output "  Simulation: $simulationLog"
Write-Output "  Waveform: $waveform"
exit 0
