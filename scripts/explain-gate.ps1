[CmdletBinding(DefaultParameterSetName='Explain')]
param(
    [Parameter(Mandatory)][string]$RepoRoot,
    [Parameter(Mandatory)][string]$RunPath,
    [string]$CommitSha,
    [Parameter(Mandatory,ParameterSetName='Resume')][switch]$ResumeSummary,
    [Parameter(ParameterSetName='Resume')][switch]$Json
)
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot/ControlFlow.Core.psm1" -Force -DisableNameChecking
$r=Test-ControlFlowGate -RepoRoot $RepoRoot -RunPath $RunPath -CommitSha $CommitSha -Kind Completion -ResumeSummary:$ResumeSummary
if($ResumeSummary){
    $summary=$r.resume_summary
    if($null -eq $summary){
        $action=if('RESUME_OBSERVATION_CHANGED' -cin $r.reasons){'Repeat the observation after changes settle.'}else{'Run explain-gate without ResumeSummary for error details.'}
        $summary=[ordered]@{run_path=$RunPath;gate_status='ERROR';gaps=@{items=@($r.reasons);count=$r.reasons.Count};next_action=$action}
    }
    if($Json){$summary | ConvertTo-Json -Depth 10 -Compress}
    else {
        Write-Output "ControlFlow $($summary.task_id) $($summary.run_status) (completion $($summary.gate_status))"
        if($summary.goal){Write-Output $summary.goal}
        Write-Output $summary.next_action
        if($summary.pending_decisions.count){Write-Output "Pending decisions: $($summary.pending_decisions.items -join ', ') ($($summary.pending_decisions.count) total)"}
        if($summary.pending_interrupt_id){Write-Output "Pending interrupt: $($summary.pending_interrupt_id)"}
        if($summary.blockers.count){Write-Output "Open blockers: $($summary.blockers.items -join ', ') ($($summary.blockers.count) total)"}
        foreach($gap in $summary.gaps.items){Write-Output $gap}
        Write-Output "Run: $($summary.run_path)"
        if($summary.contract_path){Write-Output "Contract: $($summary.contract_path)"}
    }
    if($r.status -ceq 'PASS'){exit 0}
    if($r.status -ceq 'FAIL'){exit 1}
    exit 2
}
Write-Output ("Completion gate: {0}" -f $r.status)
if($r.status -eq 'PASS') {
    Write-Output 'Current recorded evidence satisfies the completion gate. This does not verify inputs that were not recorded or the semantic truth of assessments.'
    exit 0
}
# Preserve every reason but give one actionable prerequisite before check-level advice.
$blocked=if('RUN_NOT_ACTIVE' -cin $r.reasons){'RUN_NOT_ACTIVE'}
         elseif('DRAFT_CANNOT_COMPLETE' -cin $r.reasons){'DRAFT_CANNOT_COMPLETE'}
         elseif('V4_PREFLIGHT_MISSING_OR_STALE' -cin $r.reasons){'V4_PREFLIGHT_MISSING_OR_STALE'}
foreach($reason in $r.reasons) {
    if($blocked -and $reason -cne $blocked){Write-Output $reason;continue}
    $code=($reason -split ':',2)[0]
    $action=switch -Regex ($code) {
        '^RUN_NOT_ACTIVE$' {'Inspect the recorded stop with -ResumeSummary. Resume only with an explicit user decision.';break}
        '^DRAFT_CANNOT_COMPLETE$' {'Finalize the contract and pass preflight before editing or running checks.';break}
        '^V4_PREFLIGHT_MISSING_OR_STALE$' {'Verify planning artifacts and decisions, then record preflight for the current final contract.';break}
        '^CHECK_MISSING$' {'Run and capture the declared check.';break}
        '^CHECK_FAILED$' {'Inspect the captured output, fix the failure, then run the check again.';break}
        '^CHECK_STALE$' {'Run the declared check again against the current inputs.';break}
        '^CRITERION_UNCOVERED$' {'Record coverage using a fresh check for this criterion.';break}
        '^(PREFLIGHT|REVIEW)_MISSING$' {'Obtain and record the required assessment.';break}
        '^(PREFLIGHT|REVIEW)_STALE$' {'Repeat and record the assessment against the current contract and source.';break}
        '^OPEN_BLOCKER$' {'Resolve or explicitly retain the blocker before completion.';break}
        '^(ARTIFACT_MISSING_OR_STALE|ARTIFACT_SOURCE_STALE)$' {'Refresh the named artifact and its prerequisites for the current source.';break}
        '^QA_CAPTURE_MISSING_OR_STALE$' {'Recapture the named check before QA recheck.';break}
        '^HUMAN_DESIGN_REQUIRED$' {'Obtain the human decision for the current design.';break}
        '^HUMAN_FINAL_REQUIRED$' {'Obtain the final human decision on the current review packet.';break}
        '^JUDGE_MISSING$' {'Record the named judge decision on the current packet for this target.';break}
        '^CODE_JUDGE_MISSING$' {'Capture the declared checks for this target and record criterion coverage.';break}
        '^OPEN_PACKET_DECISIONS$' {'Resolve the outstanding decisions and refresh the review packet.';break}
        '^UNVERIFIABLE$' {'Inspect the error and restore trustworthy observations before retrying.';break}
        default {'Inspect the reason and the current contract and evidence before retrying.'}
    }
    Write-Output ("{0}: {1}" -f $reason,$action)
}
if($r.ContainsKey('error')){Write-Output ("Detail: {0}" -f $r.error)}
if($r.status -eq 'FAIL'){exit 1}
exit 2
