param()

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $scriptDir "..\..")).Path
$logDir = Join-Path $projectRoot "sim\logs"
$buildDir = Join-Path $projectRoot "sim\icarus"
$waveDir = Join-Path $projectRoot "sim\waveforms"

New-Item -ItemType Directory -Force -Path $logDir, $buildDir, $waveDir | Out-Null

$timingPackage = Join-Path $projectRoot "rtl\common\sdram_timing_pkg.sv"
$sdramPackage = Join-Path $projectRoot "rtl\common\sdram_pkg.sv"
$smokeTest = Join-Path $projectRoot "tb\common\tb_package_smoke.sv"
$compileOutput = Join-Path $buildDir "phase1_package_smoke.vvp"
$compileLog = Join-Path $logDir "phase1_compile.log"
$simulationLog = Join-Path $logDir "phase1_simulation.log"
$waveform = Join-Path $waveDir "phase1_package_smoke.vcd"

$requiredFiles = @($timingPackage, $sdramPackage, $smokeTest)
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
        Tee-Object -FilePath $compileLog
    exit 127
}

$compileArgs = @(
    "-g2012",
    "-Wall",
    "-s", "tb_package_smoke",
    "-o", $compileOutput,
    $timingPackage,
    $sdramPackage,
    $smokeTest
)

& $iverilog.Source @compileArgs *>&1 | Out-File -FilePath $compileLog -Encoding ascii
$compileExit = $LASTEXITCODE
if ($compileExit -ne 0) {
    Write-Error "Icarus compilation failed with exit status $compileExit"
    exit $compileExit
}

if (Test-Path -LiteralPath $waveform) {
    Remove-Item -LiteralPath $waveform -Force
}

Push-Location $projectRoot
try {
    & $vvp.Source $compileOutput *>&1 |
        Out-File -FilePath $simulationLog -Encoding ascii
    $simulationExit = $LASTEXITCODE
} finally {
    Pop-Location
}
if ($simulationExit -ne 0) {
    Write-Error "Package smoke simulation failed with exit status $simulationExit"
    exit $simulationExit
}
if (-not (Test-Path -LiteralPath $waveform -PathType Leaf) -or
    (Get-Item -LiteralPath $waveform).Length -eq 0) {
    Write-Error "Package smoke simulation completed without a non-empty waveform: $waveform"
    exit 3
}

Write-Output "PASS: Package smoke simulation completed successfully"
Write-Output "Waveform: $waveform"
exit 0
