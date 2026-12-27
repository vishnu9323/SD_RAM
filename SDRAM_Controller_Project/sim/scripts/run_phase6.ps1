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

$commonFiles = @(
    (Join-Path $projectRoot "rtl\common\sdram_pkg.sv"),
    (Join-Path $projectRoot "rtl\common\sdram_timing_pkg.sv"),
    (Join-Path $projectRoot "rtl\frontend\sdram_address_decoder.sv"),
    (Join-Path $projectRoot "rtl\bank_management\sdram_bank_manager.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_timing_controller.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_command_scheduler.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_periodic_refresh_controller.sv")
)

$runs = @(
    @{
        Name = "phase6"
        Top = "tb_sdram_command_scheduler"
        Testbench = (Join-Path $projectRoot "tb\unit\tb_sdram_command_scheduler.sv")
        Waveform = (Join-Path $waveDir "phase6_command_scheduler.vcd")
        PassPattern = "PASS: Phase 6 scheduler tests completed: (\d+) checks"
        MinimumChecks = 1132
    },
    @{
        Name = "phase6_refresh_integration"
        Top = "tb_sdram_refresh_integration"
        Testbench = (Join-Path $projectRoot "tb\unit\tb_sdram_refresh_integration.sv")
        Waveform = (Join-Path $waveDir "phase6_refresh_integration.vcd")
        PassPattern = "PASS: Phase 6 refresh integration tests completed: (\d+) checks"
        MinimumChecks = 1
    },
    @{
        Name = "phase6_scheduler_arch_audit"
        Top = "tb_sdram_scheduler_arch_audit"
        Testbench = (Join-Path $projectRoot "tb\unit\tb_sdram_scheduler_arch_audit.sv")
        Waveform = (Join-Path $waveDir "phase6_scheduler_arch_audit.vcd")
        PassPattern = "PASS: Phase 6 scheduler architectural audit tests completed: (\d+) checks"
        MinimumChecks = 1
    }
)

$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue
if (-not $iverilog -or -not $vvp) {
    "BLOCKED: Icarus Verilog or VVP is unavailable." |
        Set-Content -LiteralPath (Join-Path $logDir "phase6_compile.log") -Encoding utf8
    throw "Install Icarus Verilog and ensure iverilog/vvp are on PATH."
}

foreach ($run in $runs) {
    $compileLog = Join-Path $logDir ($run.Name + "_compile.log")
    $simulationLog = Join-Path $logDir ($run.Name + "_simulation.log")
    $simulationErrorLog = Join-Path $logDir ($run.Name + "_simulation_stderr.log")
    $vvpOutput = Join-Path $buildDir ($run.Name + ".vvp")

    $files = $commonFiles + @($run.Testbench)
    foreach ($file in $files) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            "FAIL: Required Phase 6 source is missing: $file" |
                Set-Content -LiteralPath $compileLog -Encoding utf8
            throw "Required Phase 6 source is missing: $file"
        }
    }

    foreach ($oldArtifact in @(
        $run.Waveform, $compileLog, $simulationLog, $simulationErrorLog
    )) {
        if (Test-Path -LiteralPath $oldArtifact) {
            Remove-Item -LiteralPath $oldArtifact -Force
        }
    }

    $compileArgs = @(
        "-g2012", "-Wall",
        "-s", $run.Top,
        "-o", $vvpOutput
    ) + $files

    $ErrorActionPreference = "Continue"
    & $iverilog.Source @compileArgs *> $compileLog
    $compileExit = $LASTEXITCODE
    $ErrorActionPreference = "Stop"
    if ($compileExit -ne 0) {
        throw "Icarus compilation failed for $($run.Top) with exit code $compileExit. See $compileLog"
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
        $stderrTask.Result | Set-Content -LiteralPath $simulationErrorLog -Encoding utf8
        throw "$($run.Top) exceeded the $TimeoutSeconds-second wall-clock timeout."
    }
    $simProcess.WaitForExit()
    $stdoutTask.Result | Set-Content -LiteralPath $simulationLog -Encoding utf8
    $stderrTask.Result | Set-Content -LiteralPath $simulationErrorLog -Encoding utf8

    $stderr = Get-Content -LiteralPath $simulationErrorLog -Raw
    if (-not [string]::IsNullOrWhiteSpace($stderr)) {
        Add-Content -LiteralPath $simulationLog -Value $stderr
    }

    if ($simProcess.ExitCode -ne 0) {
        throw "VVP simulation failed for $($run.Top) with exit code $($simProcess.ExitCode). See $simulationLog"
    }

    $simulationText = Get-Content -LiteralPath $simulationLog -Raw
    if ($simulationText -match "(?im)^\s*(FAIL:|FATAL:)|PHASE6_.*(FAILURE|TIMEOUT)") {
        throw "$($run.Top) reported a failure. See $simulationLog"
    }
    $passMatch = [regex]::Match($simulationText, $run.PassPattern)
    if (-not $passMatch.Success -or
        [int]$passMatch.Groups[1].Value -lt $run.MinimumChecks) {
        throw "$($run.Top) did not report the expected PASS/check count. See $simulationLog"
    }
    if (-not (Test-Path -LiteralPath $run.Waveform -PathType Leaf) -or
        (Get-Item -LiteralPath $run.Waveform).Length -eq 0) {
        throw "$($run.Top) passed without a non-empty VCD: $($run.Waveform)"
    }

    Write-Output "PASS: $($run.Top) completed with $($passMatch.Groups[1].Value) checks."
    Write-Output "  Compile: $compileLog"
    Write-Output "  Simulation: $simulationLog"
    Write-Output "  Waveform: $($run.Waveform)"
}

Write-Output "Known Icarus array-sensitivity and constant-select notices are non-fatal."
exit 0
