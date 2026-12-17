$ErrorActionPreference='Stop'
. "$PSScriptRoot/v4-test-helpers.ps1"
LoadCore
$r=NewFixture
try {
    $doctor=Join-Path $script:CoreRoot 'scripts/doctor.ps1'
    $explain=Join-Path $script:CoreRoot 'scripts/explain-gate.ps1'
    # A stale approval is not an open planning epoch: attempting to save a
    # new artifact first would fail with PLANNING_EPOCH_REQUIRED.
    $replanRoot=NewFixture
    try {
        $p=V4Contract $replanRoot
        $run=(Start-ControlFlowRun $replanRoot $p -ManualFallback).run_path
        $null=Planning $replanRoot $run
        $c=Get-Content -LiteralPath $p -Raw|ConvertFrom-Json -AsHashtable
        $c.contract_status='final'
        [IO.File]::WriteAllText($p,($c|ConvertTo-Json -Depth 40))
        Update-ControlFlowRun $replanRoot $run @{type='preflight';status='APPROVED'}|Out-Null
        $c.goal='Changed material acceptance outcome'
        [IO.File]::WriteAllText($p,($c|ConvertTo-Json -Depth 40))
        $stale=& $explain -RepoRoot $replanRoot -RunPath $run -ResumeSummary -Json|ConvertFrom-Json -AsHashtable
        $staleExit=$LASTEXITCODE
        $staleGate=Test-ControlFlowGate $replanRoot $run Completion
        Assert ($staleExit -eq 1 -and 'V4_PREFLIGHT_MISSING_OR_STALE' -cin $staleGate.reasons -and
            $stale.next_action -match 'explicit user decision' -and $stale.next_action -match 'planning mode' -and
            $stale.next_action -notmatch 'Save or refresh') 'stale approved contract requires authorized replanning before saving artifacts'
        Update-ControlFlowRun $replanRoot $run @{type='resume';mode='planning';user_decision_ref='user:approve replan fixture'}|Out-Null
        $reopened=& $explain -RepoRoot $replanRoot -RunPath $run -ResumeSummary -Json|ConvertFrom-Json -AsHashtable
        Assert ($LASTEXITCODE -eq 1 -and $reopened.next_action -match 'Save or refresh context') 'authorized new epoch restores normal planning guidance'
    } finally {RemoveFixture $replanRoot}

    $before=Git $r @('status','--porcelain=v1','--untracked-files=all')
    $paths=Get-ControlFlowStoragePaths $r 'doctor-test'
    $report=& $doctor -RepoRoot $r -Json | ConvertFrom-Json -AsHashtable
    Assert ($report.repository.status -eq 'OK') 'doctor identifies the repository'
    Assert ($report.storage.status -eq 'CONFIGURED_UNVERIFIED') 'doctor does not claim to have tested storage writes'
    Assert ($report.storage.write -ceq 'NOT_RUN') 'doctor exposes the unrun write smoke'
    Assert ($report.package.activation -ceq 'UNKNOWN' -and $report.package.callback -ceq 'NOT_RUN') 'local package bytes do not establish native activation or callback delivery'
    Assert ($report.hooks.status -eq 'UNKNOWN') 'doctor does not infer hook trust or callbacks'
    Assert (-not [IO.Directory]::Exists($paths.root)) 'doctor does not create state'
    Assert ((Git $r @('status','--porcelain=v1','--untracked-files=all')) -ceq $before) 'doctor leaves repository unchanged'

    $outside=Split-Path $paths.root -Parent
    $noRepo=& $doctor -RepoRoot $outside -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 2 -and $noRepo.repository.status -ceq 'ERROR' -and $noRepo.repository.detail -match 'GIT_WORKTREE_BOUNDARY_REQUIRED') 'missing Git repository is diagnosed at the repository stage'
    Assert ($noRepo.storage.status -ceq 'NOT_RUN' -and $noRepo.storage.write -ceq 'NOT_RUN') 'Git failure does not imply a storage failure'
    $savedRoot=$env:CONTROLFLOW_STATE_ROOT
    try {
        $env:CONTROLFLOW_STATE_ROOT='relative-root'
        $invalidRoot=& $doctor -RepoRoot $r -Json | ConvertFrom-Json -AsHashtable
        Assert ($LASTEXITCODE -eq 2 -and $invalidRoot.repository.status -ceq 'OK') 'valid repository remains verified when storage is invalid'
        Assert ($invalidRoot.storage.status -ceq 'ERROR' -and $invalidRoot.storage.detail -match 'INVALID_STATE_ROOT' -and $invalidRoot.storage.write -ceq 'NOT_RUN') 'invalid storage is diagnosed separately'
    } finally { $env:CONTROLFLOW_STATE_ROOT=$savedRoot }
    $smokeScript=Join-Path $script:CoreRoot 'scripts/smoke-host.ps1'
    $smoke=& $smokeScript -StorageOnly -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 0 -and $smoke.storage.write -ceq 'VERIFIED' -and $smoke.package.callback -ceq 'NOT_RUN') 'explicit smoke verifies only the disposable storage write'
    Assert (-not [IO.Directory]::Exists($paths.root)) 'storage smoke leaves configured state untouched'
    $rejected=& $smokeScript -StorageOnly -ScratchRoot $r -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 2 -and $rejected.storage.write -ceq 'ERROR') 'storage smoke rejects a project-owned scratch root'

    $p=LegacyContract $r 'SMALL' 'none' 'Write-Output ok' 'diagnostics'
    $run=New-HistoricalV3RunFixture $r $p 'diagnostics'
    $failure=(& $explain -RepoRoot $r -RunPath $run.run_path | Out-String)
    Assert ($LASTEXITCODE -eq 1 -and $failure -match 'CHECK_MISSING:check-1' -and $failure -match 'run') 'missing check has a reason and an action'
    $summary=& $explain -RepoRoot $r -RunPath $run.run_path -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 1 -and $summary.legacy_semantics -and 'CHECK_MISSING:check-1' -cin $summary.gaps.items) 'resume summary preserves the legacy run and current check gap'
    Capture-ControlFlowCheck $r $run.run_path 'check-1' | Out-Null
    Update-ControlFlowRun $r $run.run_path @{type='coverage';criterion_id='C1';check_ids=@('check-1')} | Out-Null
    $success=(& $explain -RepoRoot $r -RunPath $run.run_path | Out-String)
    Assert ($LASTEXITCODE -eq 0 -and $success -match 'PASS') 'pass is explained with the gate exit code'
    $invalid=(& $explain -RepoRoot $r -RunPath (Join-Path $r 'bad') | Out-String)
    Assert ($LASTEXITCODE -eq 2 -and $invalid -match 'UNVERIFIABLE') 'errors are not treated as success'
    Update-ControlFlowRun $r $run.run_path @{type='stop';reason='PLAN_MODE';evidence='Fixture suspended execution'} | Out-Null
    $paused=& $explain -RepoRoot $r -RunPath $run.run_path -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 1 -and $paused.run_status -ceq 'PLAN_MODE' -and $paused.next_action -match 'explicit decision') 'lawful stop never recommends executing a check'

    # A light task has no design or QA artifacts. It still needs authority to
    # edit and an explicit final decision when the contract asks for one.
    $lightPath=V4Contract $r final
    $light=Get-Content -LiteralPath $lightPath -Raw | ConvertFrom-Json -AsHashtable
    $light.work_type='docs'
    $light.workflow=@{profile='light';required_artifacts=@('review-packet')}
    $light.review_policy.human_design=$false
    $light.review_policy.human_final=$true
    [IO.File]::WriteAllText($lightPath,($light|ConvertTo-Json -Depth 40))
    $lightRun=(Start-ControlFlowRun $r $lightPath -ManualFallback).run_path
    $beforeApproval=& $explain -RepoRoot $r -RunPath $lightRun | Out-String
    Assert ($LASTEXITCODE -eq 1 -and $beforeApproval -match 'V4_PREFLIGHT_MISSING_OR_STALE: Verify' -and $beforeApproval -notmatch 'Run and capture') 'preflight takes precedence over missing checks'
    $lightResume=& $explain -RepoRoot $r -RunPath $lightRun -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 1 -and $lightResume.next_action -match 'approved preflight' -and $lightResume.next_action -notmatch 'context|design|qa-plan') 'light resume does not fabricate full-profile prerequisites'
    Update-ControlFlowRun $r $lightRun @{type='preflight';status='APPROVED'}|Out-Null
    Capture-ControlFlowCheck $r $lightRun check-1|Out-Null
    Update-ControlFlowRun $r $lightRun @{type='coverage';criterion_id='C1';check_ids=@('check-1')}|Out-Null
    $packet=Artifact $r $lightRun review-packet
    $decisionText=& $explain -RepoRoot $r -RunPath $lightRun | Out-String
    Assert ($LASTEXITCODE -eq 1 -and $decisionText -match 'HUMAN_FINAL_REQUIRED: Obtain' -and $decisionText -notmatch 'qa-recheck') 'light asks for only the outstanding final decision'
    ReviewArtifact $r $lightRun $packet human APPROVED manual final|Out-Null
    Assert ((Test-ControlFlowGate $r $lightRun Completion).status -ceq 'PASS') 'light can finish after the required human decision'

    $contract=V4Contract $r
    $v4=Start-ControlFlowRun $r $contract -ManualFallback
    $startup=& $explain -RepoRoot $r -RunPath $v4.run_path -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 1 -and $startup.next_action -match 'context' -and $startup.next_action -match 'ManualFallback' -and $startup.next_action -match 'before editing') 'manual draft names first missing planning artifact before writes'
    $context=Artifact $r $v4.run_path context
    $next=& $explain -RepoRoot $r -RunPath $v4.run_path -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 1 -and $next.next_action -match 'design' -and $next.next_action -notmatch 'run the check') 'manual recovery advances to the next missing planning artifact'
    $design=Artifact $r $v4.run_path design @($context)
    $draft=& $explain -RepoRoot $r -RunPath $v4.run_path -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
    Assert ('design' -cin $draft.pending_decisions.items -and 'final' -cnotin $draft.pending_decisions.items) 'active draft reports only an available design decision'
    $draftText=& $explain -RepoRoot $r -RunPath $v4.run_path | Out-String
    Assert ($LASTEXITCODE -eq 1 -and $draftText -match 'DRAFT_CANNOT_COMPLETE: Finalize') 'V4 draft has an actionable explanation'
    Assert ($draftText -notmatch 'Run and capture') 'draft advice does not request unauthorized execution'
    ReviewArtifact $r $v4.run_path $design human REJECTED | Out-Null
    $stoppedText=& $explain -RepoRoot $r -RunPath $v4.run_path | Out-String
    Assert ($LASTEXITCODE -eq 1 -and $stoppedText -match 'RUN_NOT_ACTIVE: Inspect' -and $stoppedText -notmatch 'Finalize the contract|Run and capture') 'a stopped draft prioritizes an explicit resume decision'
    $index=Join-Path $r '.git/index'
    [IO.File]::SetLastWriteTimeUtc((Join-Path $r 'foreign.txt'),[DateTime]::UtcNow.AddMinutes(-3))
    File $r 'owned.txt' 'changed source'
    $indexBefore=(Get-FileHash -LiteralPath $index).Hash
    $ledgerBefore=(Get-ChildItem -LiteralPath $v4.run_path -File -Recurse | Get-FileHash | ConvertTo-Json -Compress)
    $first=& $explain -RepoRoot $r -RunPath $v4.run_path -ResumeSummary -Json
    Assert ($LASTEXITCODE -eq 1) 'human wait remains an incomplete gate'
    $wait=$first | ConvertFrom-Json -AsHashtable
    Assert ($wait.run_status -ceq 'HUMAN_WAIT' -and 'design' -cin $wait.pending_decisions.items -and $wait.next_action -match 'decision') 'resume names the pending decision without resuming the run'
    Assert ($wait.source_changed_since_recorded -and $wait.artifacts.design.sha256 -ceq $design.sha256) 'summary binds current source and identifies the recorded design'
    $again=& $explain -RepoRoot $r -RunPath $v4.run_path -ResumeSummary -Json
    Assert ($again -ceq $first -and $first.Length -lt 16384) 'summary is repeatable and compact'
    Assert ((Get-FileHash -LiteralPath $index).Hash -ceq $indexBefore) 'summary does not refresh the Git index'
    Assert ((Get-ChildItem -LiteralPath $v4.run_path -File -Recurse | Get-FileHash | ConvertTo-Json -Compress) -ceq $ledgerBefore) 'summary does not update ledger files'
    [IO.File]::Delete((Join-Path $v4.run_path $design.path))
    $missing=& $explain -RepoRoot $r -RunPath $v4.run_path -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
    Assert ($LASTEXITCODE -eq 2 -and $missing.gate_status -ceq 'ERROR' -and 'UNVERIFIABLE' -cin $missing.gaps.items) 'missing evidence yields an unverifiable summary'
    $overlapRoot=NewFixture
    try {
        File $overlapRoot 'owned.txt' 'initial user modification'
        $p=V4Contract $overlapRoot
        $c=Get-Content -LiteralPath $p -Raw | ConvertFrom-Json -AsHashtable
        $c.baseline.dirty_paths=@('owned.txt')
        [IO.File]::WriteAllText($p,($c|ConvertTo-Json -Depth 40))
        $overlapRun=(Start-ControlFlowRun $overlapRoot $p -ManualFallback).run_path
        File $overlapRoot 'owned.txt' 'second modification to foreign file'
        $overlap=& $explain -RepoRoot $overlapRoot -RunPath $overlapRun -ResumeSummary -Json | ConvertFrom-Json -AsHashtable
        Assert ($LASTEXITCODE -eq 1 -and 'FOREIGN_OWNERSHIP_OVERLAP:owned.txt' -cin $overlap.gaps.items -and $overlap.next_action -match 'isolate|isolated' -and $overlap.next_action -notmatch 'capture') 'known foreign overlap comes before draft/check advice and does not grant ownership'
    } finally {RemoveFixture $overlapRoot}
    Write-Output "VALID diagnostics ($script:Count assertions)"
} finally {RemoveFixture $r}
$global:LASTEXITCODE=0
