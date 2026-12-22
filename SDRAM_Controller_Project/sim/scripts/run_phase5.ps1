param()

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $scriptDir "..\.." )).Path
$logDir = Join-Path $projectRoot "sim\logs"
$buildDir = Join-Path $projectRoot "sim\icarus"
$waveDir = Join-Path $projectRoot "sim\waveforms"

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
New-Item -ItemType Directory -Force -Path $waveDir | Out-Null

$commonPackage = Join-Path $projectRoot "rtl\common\sdram_pkg.sv"
$timingPackage = Join-Path $projectRoot "rtl\common\sdram_timing_pkg.sv"
$timingController = Join-Path $projectRoot "rtl\controller\sdram_timing_controller.sv"
$testbench = Join-Path $projectRoot "tb\unit\tb_sdram_timing_controller.sv"
$vvpOutput = Join-Path $buildDir "phase5_timing_controller.vvp"
$compileLog = Join-Path $logDir "phase5_compile.log"
$simulationLog = Join-Path $logDir "phase5_simulation.log"
$waveform = Join-Path $waveDir "phase5_timing_controller.vcd"

foreach ($file in @($commonPackage, $timingPackage, $timingController, $testbench)) {
    if (-not (Test-Path -LiteralPath $file)) {
        "FAIL: Required source file not found: $file" |
            Out-File -FilePath $compileLog -Encoding ascii
        Write-Error "Required source file not found: $file"
        exit 2
    }
}

$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue
if (-not $iverilog -or -not $vvp) {
    "BLOCKED: Icarus Verilog or VVP is unavailable." |
        Out-File -FilePath $compileLog -Encoding ascii
    exit 127
}

$compileArgs = @(
    "-g2012",
    "-Wall",
    "-s", "tb_sdram_timing_controller",
    "-o", $vvpOutput,
    $commonPackage,
    $timingPackage,
    $timingController,
    $testbench
)

Push-Location $projectRoot
try {
    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    & $iverilog.Source @compileArgs *>&1 |
        Out-File -FilePath $compileLog -Encoding ascii
    $compileExit = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    if ($compileExit -ne 0) {
        Write-Error "Icarus compilation failed with exit status $compileExit"
        exit $compileExit
    }

    if (Test-Path -LiteralPath $waveform) {
        Remove-Item -LiteralPath $waveform -Force
    }

    & $vvp.Source $vvpOutput *>&1 |
        Out-File -FilePath $simulationLog -Encoding ascii
    $simulationExit = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    if ($simulationExit -ne 0) {
        Write-Error "Timing controller simulation failed with exit status $simulationExit"
        exit $simulationExit
    }
} finally {
    Pop-Location
}

if (-not (Test-Path -LiteralPath $waveform)) {
    Write-Error "Simulation completed without generating the expected waveform: $waveform"
    exit 3
}

Write-Output "PASS: Timing controller simulation completed successfully"
Write-Output "Compile log: $compileLog"
Write-Output "Simulation log: $simulationLog"
Write-Output "Waveform: $waveform"
exit 0
