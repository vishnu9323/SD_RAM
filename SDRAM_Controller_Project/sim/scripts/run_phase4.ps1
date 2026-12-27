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

$package = Join-Path $projectRoot "rtl\common\sdram_pkg.sv"
$bankManager = Join-Path $projectRoot "rtl\bank_management\sdram_bank_manager.sv"
$testbench = Join-Path $projectRoot "tb\bank_management\tb_sdram_bank_manager.sv"
$vvpOutput = Join-Path $buildDir "phase4_bank_manager.vvp"
$compileLog = Join-Path $logDir "phase4_compile.log"
$simulationLog = Join-Path $logDir "phase4_simulation.log"
$waveform = Join-Path $waveDir "phase4_bank_manager.vcd"

foreach ($file in @($package, $bankManager, $testbench)) {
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
    "-s", "tb_sdram_bank_manager",
    "-o", $vvpOutput,
    $package,
    $bankManager,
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
        Write-Error "Bank manager simulation failed with exit status $simulationExit"
        exit $simulationExit
    }
} finally {
    Pop-Location
}

if (-not (Test-Path -LiteralPath $waveform -PathType Leaf) -or
    (Get-Item -LiteralPath $waveform).Length -eq 0) {
    Write-Error "Bank manager simulation completed without a non-empty waveform: $waveform"
    exit 3
}

Write-Output "PASS: Bank manager simulation completed successfully"
Write-Output "Waveform: $waveform"
exit 0
