[CmdletBinding()]
param(
    [string[]]$Test = @(),
    [switch]$Smoke,
    [switch]$Import,
    [string]$GodotPath,
    [ValidateRange(1, 1800)]
    [int]$TimeoutSeconds = 180,
    [ValidateRange(0, 1000)]
    [int]$FixedFps,
    [switch]$Native,
    [string]$RenderingMethod,
    [string[]]$UserArguments = @()
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path $root 'tests'
$explicitFps = $PSBoundParameters.ContainsKey('FixedFps')

if ($Test.Count -eq 0 -and -not $Smoke -and -not $Import) {
    throw 'Select tests explicitly with -Test, -Smoke or -Import.'
}

if (-not $GodotPath) {
    $GodotPath = $env:GODOT_PATH
}
if (-not $GodotPath) {
    $command = Get-Command godot -CommandType Application -ErrorAction SilentlyContinue
    if ($command) { $GodotPath = $command.Source }
}
if (-not $GodotPath) {
    $engines = @(Get-ChildItem -LiteralPath (Split-Path -Parent $root) -Filter 'Godot*win64.exe' -File)
    if ($engines.Count -eq 1) { $GodotPath = $engines[0].FullName }
}
if (-not $GodotPath -or -not (Test-Path -LiteralPath $GodotPath -PathType Leaf)) {
    throw 'Provide the Godot executable using -GodotPath or the GODOT_PATH environment variable.'
}
$GodotPath = (Resolve-Path -LiteralPath $GodotPath).Path

# Resolve and validate all selections before starting anything.
$jobs = @()
if ($Import) {
    $jobs += [pscustomobject]@{ Name = 'import'; Flags = @('--headless', '--editor', '--import', '--quit') }
}
foreach ($name in $Test) {
    $relative = $name -replace '^res://', '' -replace '^tests[/\\]', ''
    if (-not $relative.EndsWith('.gd', [StringComparison]::OrdinalIgnoreCase)) { $relative += '.gd' }
    $path = [IO.Path]::GetFullPath((Join-Path $testRoot $relative))
    if (-not $path.StartsWith($testRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or
        -not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Unknown test under tests/: $name"
    }

    $resource = [IO.Path]::GetRelativePath($root, $path).Replace('\', '/')
    $flags = @()
    if (-not $Native) { $flags += '--headless' }
    if ($RenderingMethod) { $flags += @('--rendering-method', $RenderingMethod) }
    $flags += @('--script', "res://$resource")
    $fps = $FixedFps
    if (-not $explicitFps) {
        $header = Get-Content -Encoding UTF8 -LiteralPath $path -TotalCount 1
        if ($header -match '^#.*--fixed-fps\s+(\d+)') { $fps = [int]$Matches[1] }
    }
    if ($fps -gt 0) { $flags += @('--fixed-fps', "$fps") }
    if ($UserArguments.Count -gt 0) { $flags += @('--') + $UserArguments }
    $jobs += [pscustomobject]@{ Name = $resource.Replace('/', '_'); Flags = $flags }
}
if ($Smoke) {
    foreach ($scene in @('main', 'village_simulation_map')) {
        $jobs += [pscustomobject]@{ Name = "smoke_$scene"; Flags = @(
            '--headless', '--fixed-fps', '60', '--quit-after', '90', "res://scenes/$scene.tscn"
        ) }
    }
}

$logDir = Join-Path ([IO.Path]::GetTempPath()) ("monster-validation-" + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $logDir)
Write-Output "Godot: $GodotPath"
Write-Output "Logs: $logDir"

function Invoke-Validation($Job, [int]$Index) {
    $log = Join-Path $logDir ("{0:D2}_{1}.log" -f $Index, $Job.Name)
    $engineLog = $log + '.engine.log'
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $GodotPath
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.CreateNoWindow = $Job.Flags -contains '--headless'
    foreach ($argument in (@('--path', $root, '--log-file', $engineLog) + $Job.Flags)) {
        $info.ArgumentList.Add($argument)
    }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $info

    try {
        [void]$process.Start()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $timedOut = -not $process.WaitForExit($TimeoutSeconds * 1000)
        if ($timedOut) {
            # Only terminate this invocation and its child processes.
            if (-not $process.HasExited) { $process.Kill($true) }
            $process.WaitForExit()
        }
        $standard = $stdout.GetAwaiter().GetResult()
        $errors = $stderr.GetAwaiter().GetResult()
        [IO.File]::WriteAllText($log, "STDOUT`n$standard`nSTDERR`n$errors")

        $lines = @($standard -split '\r?\n') + @($errors -split '\r?\n')
        $summary = @($lines | Where-Object {
            $_ -match '(?i)\b\d+\s*/\s*\d+\b|\bfailures\s*:\s*\d+'
        } | Select-Object -Last 3)
        $diagnostics = @($lines | Where-Object {
            $_ -match '^\s*(SCRIPT ERROR|ERROR|WARNING|FAIL)\s*:'
        })
        $failed = $timedOut -or $process.ExitCode -ne 0 -or
            @($diagnostics | Where-Object { $_ -match '^\s*(SCRIPT ERROR|FAIL)\s*:' }).Count -gt 0
        $state = if ($timedOut) { 'TIMEOUT' } elseif ($failed) { 'FAIL' } elseif ($diagnostics.Count) {
            'EXIT 0 WITH DIAGNOSTICS'
        } else { 'EXIT 0' }

        return [pscustomobject]@{
            Name = $Job.Name
            State = $state
            ExitCode = $process.ExitCode
            Summary = $summary
            Diagnostics = $diagnostics
            Failed = $failed
            Log = $log
        }
    }
    finally {
        $process.Dispose()
    }
}

$failedJobs = 0
for ($i = 0; $i -lt $jobs.Count; $i++) {
    $result = Invoke-Validation $jobs[$i] ($i + 1)
    Write-Output ("`n{0}: {1} (exit {2})" -f $result.Name, $result.State, $result.ExitCode)
    $result.Summary | ForEach-Object { Write-Output "  $_" }
    if ($result.Diagnostics.Count) {
        Write-Output "  Diagnostics ($($result.Diagnostics.Count), first 5):"
        $result.Diagnostics | Select-Object -First 5 | ForEach-Object { Write-Output "  $_" }
    }
    Write-Output "  Log: $($result.Log)"
    if ($result.Failed) { $failedJobs++ }
}

Write-Output "`nCompleted: $($jobs.Count - $failedJobs)/$($jobs.Count) without a failing exit or script error. Review reported diagnostics."
exit [int]($failedJobs -gt 0)
