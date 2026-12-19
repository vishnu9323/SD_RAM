param(
    [Parameter(Mandatory = $false)]
    [string[]]$Sources = @(),

    [Parameter(Mandatory = $false)]
    [string]$Top = "environment_smoke_test",

    [Parameter(Mandatory = $false)]
    [string]$BuildDir = "../icarus",

    [Parameter(Mandatory = $false)]
    [string]$LogDir = "../logs"
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectDir = Resolve-Path (Join-Path $scriptDir "..\..")
$buildDir = [System.IO.Path]::GetFullPath((Join-Path $scriptDir $BuildDir))
$logDir = [System.IO.Path]::GetFullPath((Join-Path $scriptDir $LogDir))

New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

$compileLog = Join-Path $logDir "icarus_compile.log"
$simulationLog = Join-Path $logDir "icarus_simulation.log"
$vvpOutput = Join-Path $buildDir "simulation.vvp"
$vcdOutput = Join-Path $buildDir "waveform.vcd"

if ($Sources.Count -eq 0) {
    $Sources = @((Join-Path $scriptDir "environment_smoke_test.sv"))
}

$compileArgs = @("-g2012", "-s", $Top, "-o", $vvpOutput) + $Sources
& iverilog @compileArgs 2>&1 | Tee-Object -FilePath $compileLog
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

$null = & vvp $vvpOutput 2>&1 | Tee-Object -FilePath $simulationLog
$simulationExit = $LASTEXITCODE

if (Test-Path (Join-Path (Get-Location) "environment_smoke_test.vcd")) {
    Move-Item -Force (Join-Path (Get-Location) "environment_smoke_test.vcd") $vcdOutput
}

exit $simulationExit

