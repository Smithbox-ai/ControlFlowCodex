$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. "$repo/evals/e2e-lib.ps1"
Import-Module "$repo/scripts/ControlFlow.Package.psm1" -Force
function Assert($Condition,[string]$Message) { if (-not $Condition) { throw "ASSERT: $Message" } }

$probeScript = Join-Path $repo 'evals/collect-hook-capability.ps1'
$measureScript = Join-Path $repo 'evals/measure-runtime.ps1'
Assert ([IO.File]::Exists($probeScript)) 'development hook probe has an explicit entry point'
Assert ([IO.File]::Exists($measureScript)) 'benchmark has an explicit entry point'
$base = Resolve-ControlFlowPath ([IO.Path]::GetTempPath())
$temp = (New-Item -ItemType Directory -Path (Assert-ControlFlowContained (Join-Path $base ('cf-observe-' + [guid]::NewGuid().ToString('N'))) $base)).FullName
$pwsh = (Get-Process -Id $PID).Path
try {
    $tree = Join-Path $temp 'controlflow-codex'
    $flavor = if ([IO.File]::Exists((Join-Path $repo 'plugin.json'))) { 'Universal' } else { 'NativeLegacy' }
    Copy-ControlFlowPackage $repo $tree -Flavor $flavor
    $archive = Join-Path $temp 'candidate.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($tree,$archive,[IO.Compression.CompressionLevel]::Fastest,$true)
    $arguments = @('-NoProfile','-File',$probeScript,'-ArchivePath',$archive,'-PackageRoot',$tree,'-Flavor',$flavor,'-HostKind','CLI','-HostVersion','0.174.0-alpha.17')
    $payload = '{"hook_event_name":"Stop","session_id":"fixture-session","turn_id":"fixture-turn","cwd":"private-cwd","prompt":"private-prompt","transcript_path":"private-transcript","complete":true,"usage":{"input_tokens":0}}'
    $run = Invoke-E2EProcess $pwsh $arguments $temp 45 -InputText $payload
    Assert ($run.exit_code -eq 0 -and $run.cleanup_verified -and $run.streams_complete) 'probe produces bounded metadata'
    $record = $run.stdout | ConvertFrom-Json -AsHashtable
    Assert ($record.event -ceq 'Stop' -and $record.native_ids.session_id -ceq 'fixture-session' -and $record.native_ids.turn_id -ceq 'fixture-turn') 'exact native event and IDs are retained'
    Assert ($record.package.archive_sha256 -ceq (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -and $record.package.file_inventory_sha256 -cmatch '^[a-f0-9]{64}$') 'probe binds archive and extracted bytes'
    Assert (-not $record.completeness_verified -and $null -eq $record.usage -and $record.callback -ceq 'UNVERIFIED' -and $run.stdout -notmatch 'private-') 'caller metadata never verifies authority or records private payloads'

    foreach ($eventValue in @('["Stop","SessionStart"]','"Stop\n"')) {
        $malformed = Invoke-E2EProcess $pwsh $arguments $temp 45 -InputText ('{"hook_event_name":' + $eventValue + '}')
        Assert ($malformed.exit_code -ne 0 -and $malformed.stderr -match 'INVALID_HOOK_EVENT') 'events must be a single exact name'
    }

    $oversized = Invoke-E2EProcess $pwsh $arguments $temp 45 -InputText (' ' * 65537)
    Assert ($oversized.exit_code -ne 0 -and $oversized.stderr -match 'PAYLOAD_TOO_LARGE') 'probe fails closed on oversized input'
    [IO.File]::AppendAllText((Join-Path $tree 'hooks/hooks.json'),' ')
    $stale = Invoke-E2EProcess $pwsh $arguments $temp 45 -InputText $payload
    Assert ($stale.exit_code -ne 0 -and $stale.stderr -match 'PACKAGE_BYTES_MISMATCH') 'changed package bytes cannot be bound to the archive'

    if (Test-Path -LiteralPath (Join-Path $repo '.git')) {
        $priorGit=@{}
        foreach ($key in 'GIT_CONFIG_GLOBAL','GIT_CONFIG_NOSYSTEM','GIT_CONFIG_COUNT','GIT_CONFIG_PARAMETERS') {
            $priorGit[$key]=[Environment]::GetEnvironmentVariable($key)
        }
        # A previous Capture must not change the seed for the Completion observation.
        $benchmark = & $measureScript -RepoRoot $repo -ScratchRoot $temp -Scenario SMALL -Operation Snapshot,Capture,Completion -Warmup 0 -Iterations 1
        Assert ($LASTEXITCODE -eq 0) 'benchmark succeeds on a disposable SMALL case'
        foreach ($key in $priorGit.Keys) {
            Assert ([object]::Equals($priorGit[$key],[Environment]::GetEnvironmentVariable($key))) "benchmark restores $key exactly"
        }
        $report = $benchmark | ConvertFrom-Json -AsHashtable
        Assert ($report.source_sha -cmatch '^[a-f0-9]{40,64}$' -and $report.native_dispatch -ceq 'NOT_RUN') 'report names its source and adapter-only boundary'
        Assert ($report.results.Count -eq 3 -and @($report.results | Where-Object { $_.tracked_paths -ne 10 -or $_.samples -ne 1 -or $_.p95_ms -le 0 -or $_.errors }).Count -eq 0) 'SMALL benchmark measures each operation against the same seed'
        $cold = Invoke-E2EProcess $pwsh @('-NoProfile','-File',$measureScript,'-RepoRoot',$repo,'-ScratchRoot',$temp,'-Operation','SessionStart','-Warmup','0','-Iterations','1') $temp 90
        Assert ($cold.exit_code -eq 0 -and $cold.cleanup_verified) 'fresh PowerShell can measure a managed cold adapter invocation'
        $coldReport = $cold.stdout | ConvertFrom-Json -AsHashtable
        Assert ($coldReport.results[0].samples -eq 1 -and $coldReport.results[0].max_output_bytes -gt 0 -and $coldReport.native_dispatch -ceq 'NOT_RUN') 'cold measurement records the managed adapter response only'
    } else { Write-Output 'SKIP benchmark checkout provenance in extracted archive' }
    Write-Output 'VALID development observability (model-free fixtures)'
} finally { Remove-ControlFlowTree $temp $base }
$global:LASTEXITCODE=0
