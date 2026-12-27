param(
    [ValidateRange(1, 3600)]
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $scriptDir "..\..")).Path
Set-Location -LiteralPath $projectRoot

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
    (Join-Path $projectRoot "rtl\controller\sdram_controller_top_legacy.sv"),
    (Join-Path $projectRoot "tb\integration\tb_sdram_controller_top_integration.sv")
)

$compileLog = Join-Path $logDir "phase6_5_top_level_compile.log"
$simulationLog = Join-Path $logDir "phase6_5_top_level_simulation.log"
$stderrLog = Join-Path $logDir "phase6_5_top_level_simulation_stderr.log"
$waveform = Join-Path $waveDir "phase6_5_top_level_integration.vcd"
$vvpOutput = Join-Path $buildDir "phase6_5_top_level_integration.vvp"

$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue
if (-not $iverilog -or -not $vvp) {
    "BLOCKED: Icarus Verilog or VVP is unavailable." |
        Set-Content -LiteralPath $compileLog -Encoding utf8
    throw "Install Icarus Verilog and ensure iverilog/vvp are on PATH."
}

foreach ($source in $sources) {
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        "FAIL: Required Phase 6.5 source is missing: $source" |
            Set-Content -LiteralPath $compileLog -Encoding utf8
        throw "Required Phase 6.5 source is missing: $source"
    }
}

foreach ($oldArtifact in @($compileLog, $simulationLog, $stderrLog, $waveform)) {
    if (Test-Path -LiteralPath $oldArtifact) {
        Remove-Item -LiteralPath $oldArtifact -Force
    }
}

$compileArgs = @("-g2012", "-Wall", "-s", "tb_sdram_controller_top_integration",
                 "-o", $vvpOutput) + $sources
$ErrorActionPreference = "Continue"
& $iverilog.Source @compileArgs *> $compileLog
$compileExit = $LASTEXITCODE
$ErrorActionPreference = "Stop"
if ($compileExit -ne 0) {
    throw "Icarus compilation failed with exit code $compileExit. See $compileLog"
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
    throw "Phase 6.5 integration simulation exceeded $TimeoutSeconds seconds."
}
$simProcess.WaitForExit()
$stdoutTask.Result | Set-Content -LiteralPath $simulationLog -Encoding utf8
$stderrTask.Result | Set-Content -LiteralPath $stderrLog -Encoding utf8

if ($simProcess.ExitCode -ne 0) {
    throw "Phase 6.5 integration simulation failed with exit code $($simProcess.ExitCode). See $simulationLog"
}
$simulationText = Get-Content -LiteralPath $simulationLog -Raw
if ($simulationText -match "(?im)^\s*(FAIL:|FATAL:)") {
    throw "Phase 6.5 integration bench reported failure. See $simulationLog"
}
$passMatch = [regex]::Match($simulationText,
    "PASS: Phase 6\.5 top-level integration tests completed: (\d+) checks")
if (-not $passMatch.Success -or [int]$passMatch.Groups[1].Value -lt 1) {
    throw "Phase 6.5 integration bench did not report a PASS count. See $simulationLog"
}
if (-not (Test-Path -LiteralPath $waveform -PathType Leaf) -or
    (Get-Item -LiteralPath $waveform).Length -eq 0) {
    throw "Phase 6.5 integration passed without a non-empty waveform."
}

Write-Output "PASS: Phase 6.5 top-level integration completed with $($passMatch.Groups[1].Value) checks."
Write-Output "  Compile: $compileLog"
Write-Output "  Simulation: $simulationLog"
Write-Output "  Waveform: $waveform"
exit 0
