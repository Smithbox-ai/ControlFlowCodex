#requires -Version 7.4
param(
    [Parameter(Mandatory)][string]$RepoRoot,
    [ValidateSet('SMALL','Tracked100','Tracked1000','Tracked10000','Foreign','History100','History','LargeUntracked','SlowCheck','Worst')][string[]]$Scenario = @('SMALL'),
    [ValidateSet('Snapshot','Capture','Completion','SessionStart','Stop','Interrupt')][string[]]$Operation = @('Snapshot','Capture','Completion','SessionStart','Stop','Interrupt'),
    [ValidateRange(0,100)][int]$Warmup = 5,
    [ValidateRange(1,100)][int]$Iterations = 30,
    [string]$ScratchRoot = [IO.Path]::GetTempPath()
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$global:LASTEXITCODE = 0
. "$PSScriptRoot/e2e-lib.ps1"
Import-Module "$PSScriptRoot/../scripts/ControlFlow.Package.psm1" -Force
$source = Resolve-ControlFlowPath $RepoRoot
$core = Import-Module "$source/scripts/ControlFlow.Core.psm1" -PassThru -Force -DisableNameChecking
$git = & $core { param($Path) Resolve-CFGitExecutable $Path } $source
$pwsh = (Get-Process -Id $PID).Path
$base = Resolve-ControlFlowExternalDirectory $ScratchRoot
foreach ($key in @('GIT_DIR','GIT_WORK_TREE','GIT_COMMON_DIR','GIT_INDEX_FILE','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_CONFIG')) {
    if ([Environment]::GetEnvironmentVariable($key)) { throw "Unset $key for an isolated benchmark." }
}
$cases = @{
    SMALL          = @{paths=10;    foreign=0;   events=10;   large_bytes=0;    check_delay_ms=0}
    Tracked100     = @{paths=100;   foreign=0;   events=10;   large_bytes=0;    check_delay_ms=0}
    Tracked1000    = @{paths=1000;  foreign=0;   events=10;   large_bytes=0;    check_delay_ms=0}
    Tracked10000   = @{paths=10000; foreign=0;   events=10;   large_bytes=0;    check_delay_ms=0}
    Foreign        = @{paths=100;   foreign=100; events=10;   large_bytes=0;    check_delay_ms=0}
    History100     = @{paths=100;   foreign=0;   events=100;  large_bytes=0;    check_delay_ms=0}
    History        = @{paths=100;   foreign=0;   events=1000; large_bytes=0;    check_delay_ms=0}
    LargeUntracked = @{paths=100;   foreign=0;   events=10;   large_bytes=16MB; check_delay_ms=0}
    SlowCheck      = @{paths=100;   foreign=0;   events=10;   large_bytes=0;    check_delay_ms=250}
    Worst          = @{paths=10000; foreign=100; events=1000; large_bytes=16MB; check_delay_ms=250}
}
$timeout = @{SessionStart=20; Stop=30; Interrupt=3}
$previousRoot = $env:CONTROLFLOW_STATE_ROOT
$scratch = (New-Item -ItemType Directory -Path (Assert-ControlFlowContained (Join-Path $base ('controlflow-measure-' + [guid]::NewGuid().ToString('N'))) $base)).FullName
$gitEnvironment = @{GIT_CONFIG_NOSYSTEM='1'; GIT_CONFIG_GLOBAL=(Join-Path $scratch 'empty-git-config'); GIT_CONFIG_COUNT='0'; GIT_CONFIG_PARAMETERS=''}
$previousGit = @{}

function Invoke-BenchmarkGit([string]$Directory,[string[]]$Arguments) {
    & $core {
        param($Executable,$Root,$Command)
        $process = Invoke-CFProcess $Executable (@('-C',$Root) + $Command) $Root @{} 60
        if ($process.exit_code -ne 0 -or $process.timed_out) { throw "Benchmark Git command failed: $($Command[0])" }
        $script:Utf8.GetString($process.stdout).TrimEnd("`r","`n")
    } $git $Directory $Arguments
}
function Get-BenchmarkRuntimeDigest {
    $files = @(Get-ChildItem -LiteralPath (Join-Path $source 'scripts/lib') -File | Sort-Object Name | ForEach-Object { 'scripts/lib/' + $_.Name })
    $files += @('scripts/ControlFlow.Core.psm1','scripts/ControlFlow.Hooks.psm1','scripts/invoke-hook.ps1','hooks/hooks.json','plans/templates/plan.meta.v4.json')
    $files += @(Get-ChildItem -LiteralPath (Join-Path $source 'schemas') -File | Sort-Object Name | ForEach-Object { 'schemas/' + $_.Name })
    $hashes = @(foreach ($path in $files) { "$path $((Get-FileHash -LiteralPath (Join-Path $source $path)).Hash)" })
    return Get-E2EHash ($hashes -join "`n")
}

try {
    # Read source status with that checkout's Git settings, including line endings.
    $sourceSha = Invoke-BenchmarkGit $source @('rev-parse','--verify','HEAD^{commit}')
    $sourceClean = -not (Invoke-BenchmarkGit $source @('--no-optional-locks','status','--porcelain=v1','--untracked-files=all'))
    $runtimeDigest = Get-BenchmarkRuntimeDigest
    # Benchmark-owned Git writes use no user templates, hooks or signing configuration.
    foreach ($key in $gitEnvironment.Keys) {
        $previousGit[$key] = [Environment]::GetEnvironmentVariable($key)
        [Environment]::SetEnvironmentVariable($key,$gitEnvironment[$key])
    }
    $results = [Collections.Generic.List[object]]::new()
    foreach ($name in $Scenario) {
        $case = $cases[$name]
        $fixture = Join-Path $scratch ([guid]::NewGuid().ToString('N'))
        $repo = Join-Path $fixture 'repo'
        [void][IO.Directory]::CreateDirectory($repo)
        $env:CONTROLFLOW_STATE_ROOT = Join-Path $fixture 'state'
        $gitOptions = @('-c','core.longpaths=true','-c','core.autocrlf=false','-c','commit.gpgsign=false','-c',('core.hooksPath=' + (Join-Path $fixture 'no-hooks')))
        Invoke-BenchmarkGit $repo ($gitOptions + @('init','-q','--template=')) | Out-Null
        for ($i=0; $i -lt $case.paths; $i++) { [IO.File]::WriteAllText((Join-Path $repo "tracked-$i.txt"),'synthetic baseline') }
        Invoke-BenchmarkGit $repo ($gitOptions + @('add','--all')) | Out-Null
        Invoke-BenchmarkGit $repo ($gitOptions + @('-c','user.name=ControlFlow Benchmark','-c','user.email=benchmark@example.invalid','commit','-qm','Fixture baseline')) | Out-Null
        $baseline = Invoke-BenchmarkGit $repo @('rev-parse','HEAD')
        for ($i=0; $i -lt ($case.foreign / 2); $i++) {
            [IO.File]::WriteAllText((Join-Path $repo "tracked-$i.txt"),'synthetic foreign edit')
            [IO.File]::WriteAllText((Join-Path $repo "untracked-$i.txt"),'synthetic foreign file')
        }
        if ($case.large_bytes) {
            $large = [IO.File]::Create((Join-Path $repo 'large-untracked.txt'))
            try { $large.SetLength($case.large_bytes) } finally { $large.Dispose() }
        }

        $snapshot = Get-ControlFlowGitSnapshot $repo
        if ($snapshot.binding.worktree_realpath -ne $repo -or $snapshot.binding.git_dir_realpath -ne (Join-Path $repo '.git')) { throw 'Unexpected benchmark repository identity.' }
        $expectedDirty = $case.foreign + [int]($case.large_bytes -gt 0)
        if ($snapshot.index.Count -ne $case.paths -or $snapshot.dirty_paths.Count -ne $expectedDirty) { throw 'Unexpected benchmark fixture size.' }
        $session = 'benchmark-' + [guid]::NewGuid().ToString('N')
        $contractPath = (Get-ControlFlowStoragePaths $repo 'runtime-benchmark' $session -Create).contract_path
        $command = "Start-Sleep -Milliseconds $($case.check_delay_ms); Write-Output 'fixture check'"
        $contract = Get-Content -LiteralPath "$source/plans/templates/plan.meta.v4.json" -Raw | ConvertFrom-Json -AsHashtable
        $contract.task_id='runtime-benchmark'; $contract.goal='Measure a disposable synthetic run.'; $contract.contract_status='final'
        $contract.baseline=@{commit=$baseline; dirty_paths=$snapshot.dirty_paths}; $contract.scope=@('tracked-0.txt')
        $contract.work_type='docs'; $contract.domain=@{classification='supporting'; rationale='Synthetic fixture'; refs=@('tracked-0.txt')}
        $contract.workflow=@{profile='light'; required_artifacts=@('review-packet')}
        $contract.review_policy.human_design=$false; $contract.review_policy.human_final=$false
        $contract.checks[0].command=$command
        Write-E2EText $contractPath ($contract | ConvertTo-Json -Depth 40)
        $run = Start-ControlFlowRun $repo $contractPath $session
        Update-ControlFlowRun $repo $run.run_path @{type='preflight'; status='APPROVED'} | Out-Null
        # Seed closed synthetic history in one publication. The run is private to this benchmark.
        & $core {
            param($Repo,$RunPath,$EventCount)
            $read = Read-ControlFlowRun $Repo $RunPath
            $read.evidence.events += @(for ($n=1; $n -le $EventCount; $n++) { @{type='blocker'; id="benchmark-$n"; status='RESOLVED'} })
            Publish-CFState $RunPath $read.state $read.evidence
        } $repo $run.run_path $case.events
        $statePath = Join-Path $run.run_path 'state.json'
        $savedState = [IO.File]::ReadAllBytes($statePath)
        $pendingPath = Join-Path $run.run_path 'pending-interrupt.json'
        $callback = @{session_id=$session; turn_id='benchmark-turn'; cwd=$repo} | ConvertTo-Json -Compress

        foreach ($kind in $Operation) {
            $times = [Collections.Generic.List[double]]::new()
            $errors = 0; $timeouts = 0; $maxOutput = $null
            for ($n=0; $n -lt ($Warmup+$Iterations); $n++) {
                # Restore the same header and mailbox outside the timed interval.
                [IO.File]::WriteAllBytes($statePath,$savedState)
                [IO.File]::Delete($pendingPath)
                $watch = [Diagnostics.Stopwatch]::StartNew()
                $value = switch ($kind) {
                    'Snapshot' { Get-ControlFlowGitSnapshot $repo }
                    'Capture' { Capture-ControlFlowCheck $repo $run.run_path $contract.checks[0].id }
                    'Completion' { Test-ControlFlowGate $repo $run.run_path Completion }
                    default { Invoke-E2EProcess $pwsh @('-NoProfile','-File',"$source/scripts/invoke-hook.ps1",'-Event',$kind) $repo $timeout[$kind] -InputText $callback }
                }
                $watch.Stop()
                $outputBytes = $null; $timedOut = $false
                $valid = switch ($kind) {
                    'Snapshot' { $value.index.Count -eq $case.paths -and $value.dirty_paths.Count -eq $expectedDirty }
                    'Capture' { $outputBytes=$value.stdout_observed_bytes; $value.status -ceq 'PASS' -and $value.exit_code -eq 0 }
                    'Completion' { $value.status -ceq 'FAIL' -and ('CHECK_MISSING:' + $contract.checks[0].id) -cin $value.reasons }
                    default {
                        $timedOut = $value.timed_out
                        $outputBytes = [Text.Encoding]::UTF8.GetByteCount($value.stdout)
                        if ($value.exit_code -ne 0 -or $timedOut -or -not $value.streams_complete -or -not $value.cleanup_verified) { $false; break }
                        try { $response = $value.stdout | ConvertFrom-Json -AsHashtable } catch { $false; break }
                        switch ($kind) {
                            'SessionStart' { $response['hookSpecificOutput'] -and $response.hookSpecificOutput.additionalContext.Contains($run.run_id) }
                            'Stop' { $response['decision'] -ceq 'block' -and $response['reason'] -like '*completion gate failed*' }
                            'Interrupt' { $response['systemMessage'] -like '*ControlFlow INTERRUPTED*' -and [IO.File]::Exists($pendingPath) }
                        }
                    }
                }
                if (-not $valid) {
                    if ($timedOut) { $timeouts++ } else { $errors++ }
                    continue
                }
                if ($n -lt $Warmup) { continue }
                $times.Add($watch.Elapsed.TotalMilliseconds)
                if ($null -ne $outputBytes) { $maxOutput = [Math]::Max([long]$maxOutput,[long]$outputBytes) }
            }
            $sorted = @($times | Sort-Object)
            $results.Add([ordered]@{
                scenario=$name; operation=$kind; tracked_paths=$case.paths; dirty_paths=$snapshot.dirty_paths.Count; seeded_events=$case.events
                large_untracked_bytes=$case.large_bytes; check_delay_ms=$case.check_delay_ms; samples=$sorted.Count; errors=$errors; timeouts=$timeouts
                p50_ms=$(if ($sorted.Count) { [Math]::Round($sorted[[int][Math]::Ceiling($sorted.Count*0.50)-1],2) })
                p95_ms=$(if ($sorted.Count) { [Math]::Round($sorted[[int][Math]::Ceiling($sorted.Count*0.95)-1],2) })
                max_ms=$(if ($sorted.Count) { [Math]::Round($sorted[-1],2) }); max_output_bytes=$maxOutput
            })
        }
    }
    if ((Get-BenchmarkRuntimeDigest) -cne $runtimeDigest) { throw 'Benchmark runtime files changed during measurement.' }
    [ordered]@{
        schema_version='1.0.0'; source_sha=$sourceSha; source_clean=$sourceClean; runtime_sha256=$runtimeDigest
        harness_sha256=(Get-FileHash -LiteralPath $PSCommandPath).Hash.ToLowerInvariant()
        powershell=$PSVersionTable.PSVersion.ToString(); os=[Runtime.InteropServices.RuntimeInformation]::OSDescription
        warmup=$Warmup; iterations=$Iterations; native_dispatch='NOT_RUN'; token_usage=$null; human_wait_ms=$null
        source_observations=$null; repeated_reads=$null; results=@($results.ToArray())
    } | ConvertTo-Json -Depth 6
    if (@($results | Where-Object { $_.errors -or $_.timeouts }).Count) { exit 1 }
} finally {
    $env:CONTROLFLOW_STATE_ROOT = $previousRoot
    foreach ($key in $previousGit.Keys) {
        # An empty GIT_CONFIG_GLOBAL hides the caller's config. Preserve absence.
        [Environment]::SetEnvironmentVariable($key,($previousGit[$key] ?? [NullString]::Value))
    }
    Remove-ControlFlowTree $scratch $base
}
exit 0
