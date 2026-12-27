param()

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $scriptDir "..\..")).Path
$logDir = Join-Path $projectRoot "sim\logs"
$buildDir = Join-Path $projectRoot "sim\icarus"
$waveDir = Join-Path $projectRoot "sim\waveforms"

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
New-Item -ItemType Directory -Force -Path $waveDir | Out-Null

$timingPackage = Join-Path $projectRoot "rtl\common\sdram_timing_pkg.sv"
$sdramPackage = Join-Path $projectRoot "rtl\common\sdram_pkg.sv"
$initRtl = Join-Path $projectRoot "rtl\initialization\sdram_init.sv"
$testbench = Join-Path $projectRoot "tb\initialization\tb_sdram_init.sv"
$vvpOutput = Join-Path $buildDir "phase2_init.vvp"
$compileLog = Join-Path $logDir "phase2_compile.log"
$simulationLog = Join-Path $logDir "phase2_simulation.log"
$waveform = Join-Path $waveDir "phase2_init.vcd"

$requiredFiles = @($timingPackage, $sdramPackage, $initRtl, $testbench)
foreach ($file in $requiredFiles) {
    if (-not (Test-Path -LiteralPath $file)) {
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
    "-s", "tb_sdram_init",
    "-o", $vvpOutput,
    $timingPackage,
    $sdramPackage,
    $initRtl,
    $testbench
)

Push-Location $projectRoot
try {
    & $iverilog.Source @compileArgs *>&1 |
        Out-File -FilePath $compileLog -Encoding ascii
    $compileExit = $LASTEXITCODE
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
    if ($simulationExit -ne 0) {
        Write-Error "Phase 2 simulation failed with exit status $simulationExit"
        exit $simulationExit
    }
} finally {
    Pop-Location
}

if (-not (Test-Path -LiteralPath $waveform -PathType Leaf) -or
    (Get-Item -LiteralPath $waveform).Length -eq 0) {
    Write-Error "Phase 2 simulation completed without a non-empty waveform: $waveform"
    exit 3
}

Write-Output "PASS: Phase 2 initialization testbench completed successfully"
Write-Output "Waveform: $waveform"
exit 0
