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

$rtlBase = @(
    (Join-Path $projectRoot "rtl\common\sdram_pkg.sv"),
    (Join-Path $projectRoot "rtl\common\sdram_timing_pkg.sv")
)
$schedulerSources = $rtlBase + @(
    (Join-Path $projectRoot "rtl\frontend\sdram_address_decoder.sv"),
    (Join-Path $projectRoot "rtl\bank_management\sdram_bank_manager.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_timing_controller.sv"),
    (Join-Path $projectRoot "rtl\controller\sdram_command_scheduler.sv")
)
$topSources = $rtlBase + @(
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
    (Join-Path $projectRoot "rtl\controller\sdram_controller_top.sv")
)

$runs = @(
    @{
        Name = "phase6_6_approval_policy"
        Top = "tb_sdram_command_approval_policy"
        Sources = @((Join-Path $projectRoot "rtl\controller\sdram_command_approval_policy.sv"),
                    (Join-Path $projectRoot "tb\unit\tb_sdram_command_approval_policy.sv"))
        Testbench = (Join-Path $projectRoot "tb\unit\tb_sdram_command_approval_policy.sv")
        PassPattern = "PASS: Phase 6\.6 approval policy tests completed: (\d+) checks"
        Waveform = (Join-Path $waveDir "phase6_6_approval_policy.vcd")
    },
    @{
        Name = "phase6_6_command_output_stage"
        Top = "tb_sdram_command_output_stage"
        Sources = $rtlBase + @((Join-Path $projectRoot "rtl\controller\sdram_command_output_stage.sv"),
                               (Join-Path $projectRoot "tb\unit\tb_sdram_command_output_stage.sv"))
        Testbench = (Join-Path $projectRoot "tb\unit\tb_sdram_command_output_stage.sv")
        PassPattern = "PASS: Phase 6\.6 command output stage tests completed: (\d+) checks"
        Waveform = (Join-Path $waveDir "phase6_6_command_output_stage.vcd")
    },
    @{
        Name = "phase6_6_approval_scheduler_smoke"
        Top = "tb_sdram_approval_scheduler_smoke"
        Sources = $schedulerSources + @((Join-Path $projectRoot "rtl\controller\sdram_command_approval_policy.sv"),
                                        (Join-Path $projectRoot "rtl\controller\sdram_command_output_stage.sv"),
                                        (Join-Path $projectRoot "tb\unit\tb_sdram_approval_scheduler_smoke.sv"))
        Testbench = (Join-Path $projectRoot "tb\unit\tb_sdram_approval_scheduler_smoke.sv")
        PassPattern = "PASS: approval-policy scheduler smoke completed"
        Waveform = (Join-Path $waveDir "phase6_6_approval_scheduler_smoke.vcd")
    },
    @{
        Name = "phase6_6_integration"
        Top = "tb_phase6_6_integration"
        Sources = $topSources + @((Join-Path $projectRoot "tb\integration\tb_phase6_6_integration.sv"))
        Testbench = (Join-Path $projectRoot "tb\integration\tb_phase6_6_integration.sv")
        PassPattern = "PASS: Phase 6\.6 integrated top tests completed: (\d+) checks, (\d+) physical commands, (\d+) AUTO REFRESH"
        Waveform = (Join-Path $waveDir "phase6_6_integration.vcd")
    }
)

$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue
if (-not $iverilog -or -not $vvp) {
    throw "Icarus Verilog or VVP is unavailable."
}

$totalExplicitChecks = 0
foreach ($run in $runs) {
    $compileLog = Join-Path $logDir ($run.Name + "_compile.log")
    $simulationLog = Join-Path $logDir ($run.Name + "_simulation.log")
    $stderrLog = Join-Path $logDir ($run.Name + "_simulation_stderr.log")
    $vvpOutput = Join-Path $buildDir ($run.Name + ".vvp")

    foreach ($source in $run.Sources) {
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
            "FAIL: Required Phase 6.6 source is missing: $source" |
                Set-Content -LiteralPath $compileLog -Encoding utf8
            throw "Required Phase 6.6 source is missing: $source"
        }
    }
    foreach ($artifact in @($compileLog, $simulationLog, $stderrLog, $run.Waveform)) {
        if (Test-Path -LiteralPath $artifact) {
            Remove-Item -LiteralPath $artifact -Force
        }
    }

    $compileArgs = @("-g2012", "-Wall", "-s", $run.Top, "-o", $vvpOutput) + $run.Sources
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
        $stderrTask.Result | Set-Content -LiteralPath $stderrLog -Encoding utf8
        throw "$($run.Top) exceeded $TimeoutSeconds seconds. See $simulationLog"
    }
    $simProcess.WaitForExit()
    $stdoutTask.Result | Set-Content -LiteralPath $simulationLog -Encoding utf8
    $stderrTask.Result | Set-Content -LiteralPath $stderrLog -Encoding utf8
    if ($simProcess.ExitCode -ne 0) {
        throw "$($run.Top) failed with exit code $($simProcess.ExitCode). See $simulationLog"
    }

    $simulationText = Get-Content -LiteralPath $simulationLog -Raw
    if ($simulationText -match "(?im)^\s*(FAIL:|FATAL:)") {
        throw "$($run.Top) reported a failure. See $simulationLog"
    }
    $passMatch = [regex]::Match($simulationText, $run.PassPattern)
    if (-not $passMatch.Success) {
        throw "$($run.Top) did not report its expected PASS result. See $simulationLog"
    }
    if (-not (Test-Path -LiteralPath $run.Waveform -PathType Leaf) -or
        (Get-Item -LiteralPath $run.Waveform).Length -eq 0) {
        throw "$($run.Top) completed without a non-empty waveform."
    }

    if ($passMatch.Groups.Count -gt 1 -and $passMatch.Groups[1].Value -match '^\d+$') {
        $totalExplicitChecks += [int]$passMatch.Groups[1].Value
    }
    Write-Output "PASS: $($run.Top)"
    Write-Output "  Simulation: $simulationLog"
    Write-Output "  Waveform: $($run.Waveform)"
}

Write-Output "Phase 6.6 added explicit checks: $totalExplicitChecks (scheduler smoke also passed)."
exit 0
