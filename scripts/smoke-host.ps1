#requires -Version 7.4
param(
    [Parameter(Mandatory)][switch]$StorageOnly,
    [string]$ScratchRoot = [IO.Path]::GetTempPath(),
    [switch]$Json
)
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/ControlFlow.Package.psm1" -Force
$core = Import-Module "$PSScriptRoot/ControlFlow.Core.psm1" -Force -DisableNameChecking -PassThru
$report = [ordered]@{
    storage = [ordered]@{write='NOT_RUN'; cleanup='NOT_RUN'; detail='Disposable external state'}
    package = [ordered]@{status='PRESENT'; activation='UNKNOWN'; callback='NOT_RUN'; fallback='UNKNOWN'}
}
$previousRoot = $env:CONTROLFLOW_STATE_ROOT
$owned = $null
try {
    if (-not $StorageOnly) { throw 'Select -StorageOnly to run the disposable write test.' }
    $base = Resolve-ControlFlowExternalDirectory $ScratchRoot
    $scratch = Assert-ControlFlowContained (Join-Path $base ('controlflow-storage-smoke-' + [guid]::NewGuid().ToString('N'))) $base
    $owned = (New-Item -ItemType Directory -Path $scratch).FullName
    $repo = Join-Path $owned 'repo'
    # Make the smallest empty Git repository without consulting user templates or running hooks.
    [void][IO.Directory]::CreateDirectory((Join-Path $repo '.git/objects'))
    [void][IO.Directory]::CreateDirectory((Join-Path $repo '.git/refs'))
    [IO.File]::WriteAllText((Join-Path $repo '.git/HEAD'), "ref: refs/heads/main`n")
    $env:CONTROLFLOW_STATE_ROOT = Join-Path $owned 'state'
    $identity = (Get-ControlFlowStoragePaths -RepoRoot $repo -TaskId 'storage-smoke').binding
    if ($identity.worktree_realpath -ne $repo -or $identity.git_dir_realpath -ne (Join-Path $repo '.git')) { throw 'Unexpected disposable Git identity.' }
    $paths = Get-ControlFlowStoragePaths -RepoRoot $repo -TaskId 'storage-smoke' -Create
    & $core {
        param($TaskPath)
        $current = Join-Path $TaskPath 'observation.json'
        $next = Join-Path $TaskPath 'replacement.tmp'
        Write-CFFlushed $current $script:Utf8.GetBytes('{"generation":1}')
        Write-CFFlushed $next $script:Utf8.GetBytes('{"generation":2}')
        $reader = [IO.StreamReader]::new((Open-CFMutableRead $current),$script:Utf8)
        try {
            Move-CFMutableFile $next $current
            if ($reader.ReadToEnd() -cne '{"generation":1}' -or (Read-CFMutableText $current) -cne '{"generation":2}') {
                throw 'Storage generations could not be observed intact.'
            }
        } finally { $reader.Dispose() }
    } $paths.task_path
    $report.storage.write = 'VERIFIED'
} catch {
    $report.storage.write = 'ERROR'
    $report.storage.detail = $_.Exception.Message
} finally {
    $env:CONTROLFLOW_STATE_ROOT = $previousRoot
    if ($owned) {
        try {
            Remove-ControlFlowTree $owned $base
            $report.storage.cleanup = 'VERIFIED'
        } catch {
            $report.storage.cleanup = 'ERROR'
            $report.storage.detail = "Cleanup failed for $owned. $($_.Exception.Message)"
        }
    }
}
if ($Json) { $report | ConvertTo-Json -Depth 5 }
else {
    Write-Output "STORAGE.WRITE: $($report.storage.write) - $($report.storage.detail)"
    Write-Output "STORAGE.CLEANUP: $($report.storage.cleanup)"
    Write-Output 'PACKAGE.CALLBACK: NOT_RUN'
}
if ($report.storage.write -ne 'VERIFIED' -or $report.storage.cleanup -ne 'VERIFIED') { exit 2 }
exit 0
