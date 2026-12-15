function Assert-CFForeignPreserved([string]$RepoRoot,[string]$RunPath,$Read) {
    $source=Get-CFRunSource $RepoRoot $RunPath $Read.state;$now=Get-ControlFlowGitSnapshot $RepoRoot $RunPath $Read.state.binding.session_id
    $oldEntries=Get-CFEntriesMap $Read.initial_snapshot.source.entries;$entries=Get-CFEntriesMap $source.entries
    $oldIndex=Get-CFEntriesMap $Read.initial_snapshot.index;$index=Get-CFEntriesMap $now.index
    foreach($path in $Read.initial_snapshot.dirty_paths){
        $a=if($oldEntries.ContainsKey($path)){$oldEntries[$path]}else{$null};$b=if($entries.ContainsKey($path)){$entries[$path]}else{$null}
        if((Get-CFEntryIdentity $a) -cne (Get-CFEntryIdentity $b)){throw 'FOREIGN_WORKTREE_CHANGED'}
        $a=if($oldIndex.ContainsKey($path)){$oldIndex[$path]}else{$null};$b=if($index.ContainsKey($path)){$index[$path]}else{$null}
        if((Get-CFIndexIdentity $a) -cne (Get-CFIndexIdentity $b)){throw 'FOREIGN_INDEX_CHANGED'}
    }
}
function Add-CFV4RepairAttempt($Read,$ContractRead,$Source,$Event,$Copy) {
    $state=$Read.state;$contract=$ContractRead.contract
    if($state.status -cne 'ACTIVE' -or $state.ContainsKey('repair_escalation')){throw 'RUN_NOT_ACTIVE'}
    Assert-CFV4Execution $Read $ContractRead
    $cause=$Event['cause_id'];$beforeId=$Event['before_capture_id'];$afterId=$Event['after_capture_id']
    if($cause -isnot [string] -or $cause -cnotmatch '\A[a-z0-9][a-z0-9-]{0,63}\z'){throw 'INVALID_REPAIR_CAUSE_ID'}
    if($Event['change'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Event['change'])){throw 'REPAIR_CHANGE_REQUIRED'}
    $change=$Event.change.Trim() -replace '\s+',' '
    if($beforeId -isnot [string] -or $afterId -isnot [string] -or $beforeId -cnotmatch '\A[a-f0-9]{32}\z' -or $afterId -cnotmatch '\A[a-f0-9]{32}\z'){throw 'REPAIR_CAPTURE_IDS_REQUIRED'}
    $after=@($Read.evidence.checks|Where-Object {$_.capture_id -ceq $afterId})
    if($after.Count -ne 1){throw 'REPAIR_CAPTURE_NOT_FOUND'}
    $after=$after[0];$checkId=$after.check_id
    $captures=@($Read.evidence.checks|Where-Object {$_.check_id -ceq $checkId})
    if($captures.Count -lt 2 -or $captures[-2].capture_id -cne $beforeId -or $captures[-1].capture_id -cne $afterId){throw 'REPAIR_CAPTURES_NOT_CURRENT_SEQUENCE'}
    $before=$captures[-2]
    $checks=@($contract.checks|Where-Object {$_.id -ceq $checkId})
    if($checks.Count -ne 1){throw 'UNKNOWN_CHECK'}
    $check=$checks[0];$commandDigest=Get-CFJsonHash $check
    if(-not (Test-CFV4RequiredCheck $contract $checkId)){
        $artifacts=Get-CFV4Artifacts $Read $contract -AllowStaleChecks
        if(-not $artifacts.ContainsKey('qa-plan') -or $checkId -cnotin @(Get-CFV4QACheckIds $artifacts['qa-plan'].artifact)){throw 'REPAIR_CHECK_NOT_BLOCKING'}
    }
    foreach($capture in @($before,$after)){
        if($capture['planning_epoch_id'] -ne $state.planning_epoch_id -or $capture.contract_digest -cne $ContractRead.digest){throw 'REPAIR_CAPTURE_STALE'}
        if($capture.status -cnotin @('FAIL','TIMEOUT') -or $capture.command_digest -cne $commandDigest -or $capture.source_before -cne $capture.source_after){throw 'REPAIR_CAPTURE_NOT_FAILED_OBSERVATION'}
    }
    if($after.source_after -cne $Source.digest){throw 'REPAIR_CAPTURE_STALE'}
    if(Test-CFCheckHasInputs $check){
        $inputs=Get-CFCheckInputDigest $state.binding.worktree_realpath $check
        if($null -eq $before['input_before'] -or $before['input_before'] -cne $before['input_after'] -or $after['input_before'] -cne $inputs -or $after['input_after'] -cne $inputs){throw 'REPAIR_CAPTURE_STALE'}
    }
    $attempts=@($Read.evidence.events|Where-Object {$_.type -ceq 'repair_attempt'})
    if(@($attempts|Where-Object {$_.after_capture_id -ceq $afterId}).Count -gt 0){throw 'REPAIR_CAPTURE_ALREADY_RECORDED'}
    $prior=@($attempts|Where-Object {$_.cause_id -ceq $cause -and $_.planning_epoch_id -eq $state.planning_epoch_id -and $_.contract_digest -ceq $ContractRead.digest})
    if(@($prior|Where-Object {$_.check_id -cne $checkId}).Count -gt 0){throw 'REPAIR_CAUSE_CHECK_CHANGED'}
    $lastSuccess=$captures|Where-Object {
        $_.status -ceq 'PASS' -and $_['planning_epoch_id'] -eq $state.planning_epoch_id -and $_.contract_digest -ceq $ContractRead.digest
    }|Select-Object -Last 1
    $lastSuccessId=if($null -ne $lastSuccess){$lastSuccess.capture_id}
    $series=@($prior|Where-Object {$_['last_success_capture_id'] -ceq $lastSuccessId})
    $round=1
    if($series.Count -gt 0 -and $series[-1].round -lt 3){
        $round=$series[-1].round+1
        if(@($series|Select-Object -Last ($round-1)|Where-Object {$_.change -ieq $change}).Count -gt 0){throw 'REPAIR_CHANGE_ALREADY_RECORDED'}
    }
    $Copy.change=$change;$Copy.check_id=$checkId;$Copy.round=$round;$Copy.last_success_capture_id=$lastSuccessId
    $Copy.contract_digest=$ContractRead.digest;$Copy.source_digest=$Source.digest
    if($round -eq 3){
        if($Event['question'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Event['question'])){throw 'REPAIR_ESCALATION_QUESTION_REQUIRED'}
        $Copy.question=$Event.question.Trim()
        $state.repair_escalation=@{id=$afterId;cause_id=$cause;check_id=$checkId;question=$Copy.question}
        $state.status='BLOCKED';$state.structured_reason=@{reason='BLOCKED';evidence='REPAIR_LIMIT';repair_escalation_id=$afterId}
    }
}
function Set-CFV4Preflight([string]$RepoRoot,[string]$RunPath,$Read,$ContractRead,$Source,$Copy) {
    $s=$Read.state
    $contract=$ContractRead.contract
    if($contract.contract_status -cne 'final'){throw 'FINAL_CONTRACT_REQUIRED'}
    if($s.preflight_digest -cne $ContractRead.digest -and @($Read.evidence.events|Where-Object {
        $_.type -ceq 'repair_attempt' -and $_.planning_epoch_id -eq $s.planning_epoch_id
    }).Count -gt 0){throw 'REPAIR_HISTORY_REPLAN_REQUIRED'}
    foreach($profile in $contract.quality_profiles){if($profile.required -and (Get-CFV4ProfileCapability $contract $profile) -cne 'available'){throw ('REQUIRED_PROFILE_UNSUPPORTED:'+$profile.id)}}
    if($contract.review_policy.assurance -ceq 'verified' -and ($contract.review_policy.human_design -or $contract.review_policy.human_final -or @($contract.review_policy.requirements|Where-Object {'human' -cin $_.judges}).Count -gt 0)){throw 'TRUSTED_DECISION_SOURCE_UNAVAILABLE'}
    if($source.digest -cne $s.planning_source_digest){throw 'PRODUCTION_EDIT_BEFORE_PREFLIGHT'}
    $protectedChecks=Get-CFMap
    foreach($check in $contract.checks){
        if($check.ContainsKey('baseline_inputs')){$protectedChecks[$check.id]=Get-CFJsonHash $check}
    }
    $previousPreflight=@($Read.evidence.events|Where-Object {
        $_.type -ceq 'preflight' -and $_.planning_epoch_id -eq $s.planning_epoch_id -and $_.ContainsKey('baseline_check_bindings')
    })
    if($previousPreflight.Count -gt 0){
        foreach($binding in $previousPreflight[-1].baseline_check_bindings){
            if(-not $protectedChecks.ContainsKey($binding.id) -or $protectedChecks[$binding.id] -cne $binding.sha256){throw "BASELINE_CHECK_CHANGED: $($binding.id)"}
        }
    }
    $Copy.Remove('baseline_check_bindings')
    if($protectedChecks.Count -gt 0){
        $Copy.baseline_check_bindings=@(foreach($id in (Get-CFSorted $protectedChecks.Keys)){
            [ordered]@{id=$id;sha256=$protectedChecks[$id]}
        })
    }
    Assert-CFForeignPreserved $RepoRoot $RunPath $Read
    $artifacts=Get-CFV4Artifacts $Read $contract
    foreach($kind in @('context','design','qa-plan','implementation-plan')){if($kind -cin $contract.workflow.required_artifacts -and -not $artifacts.ContainsKey($kind)){throw ('PHASE_PREREQUISITE_MISSING:'+$kind)}}
    if($artifacts.ContainsKey('qa-plan')){
        $qaPayload=$artifacts['qa-plan'].artifact.payload
        # A phase defined at finalization can add a code judge to an existing scenario.
        Assert-CFV4QAScenarios $contract $qaPayload.scenarios
        # A draft assessment can depend on the final quality profiles.
        # Historical QA plans without an assessment remain usable.
        if($qaPayload.ContainsKey('mutation_assessment')){Assert-CFV4MutationAssessment $contract $qaPayload}
        $covered=@($qaPayload.scenarios|ForEach-Object {$_.criterion_refs})
        foreach($criterion in $contract.criteria){if($criterion.id -cnotin $covered){throw 'QA_CRITERION_SCENARIO_MISSING'}}
    }
    if($s['implementation_coverage_required'] -eq $true -and $artifacts.ContainsKey('implementation-plan')){
        $planned=@($artifacts['implementation-plan'].artifact.payload.parts|ForEach-Object {$_.criterion_refs})
        $missing=@(Get-CFSorted @($contract.criteria|Where-Object {$_.id -cnotin $planned}|ForEach-Object {$_.id}))
        if($missing.Count -gt 0){throw ('IMPLEMENTATION_CRITERION_PART_MISSING:'+($missing -join ','))}
    }
    if($contract.review_policy.human_design -and (-not $artifacts.ContainsKey('design') -or -not (Test-CFV4Review $Read $ContractRead $artifacts.design.ref human design))){throw 'HUMAN_DESIGN_DECISION_REQUIRED'}
    $Copy.authorized_scope=@($contract.scope);$Copy.promoted_artifacts=@($artifacts.Values|ForEach-Object {$_.ref});$s.preflight_digest=$ContractRead.digest
}

function Update-CFV4Event([string]$RepoRoot,[string]$RunPath,$Read,$Event,$Copy) {
    $s=$Read.state;$c=Read-ControlFlowContract $s.contract_path;$contract=$c.contract
    if($contract.schema_version -cne $s.schema_version){throw 'RUNTIME_VERSION_MISMATCH'}
    $source=Get-CFRunSource $RepoRoot $RunPath $s
    $s.last_observed_source_digest=$source.digest
    $Copy.planning_epoch_id=$s.planning_epoch_id
    switch -CaseSensitive($Event.type){
        'artifact' {Add-CFV4Artifact $RepoRoot $RunPath $Read $c $source $Event $Copy}
        'phase_review' {
            if($s.status -notin @('ACTIVE','HUMAN_WAIT','BLOCKED') -or ($s.status -ceq 'BLOCKED' -and ($Event.judge -cne 'human' -or $Event.target_id -cnotin $s.human_wait_targets -or ($s.structured_reason.evidence -ceq 'CORRECTION_LIMIT')))){throw 'RUN_NOT_ACTIVE'}
            if($Event.judge -cnotin @('human','agent') -or $Event.verdict -cnotin @('APPROVED','REJECTED','UNKNOWN') -or $Event.assurance -cnotin @('manual','verified')){throw 'INVALID_PHASE_REVIEW'}
            if($Event.assurance -ceq 'verified'){throw 'TRUSTED_DECISION_SOURCE_UNAVAILABLE'}
            if($Event.judge -ceq 'human' -and [string]::IsNullOrWhiteSpace([string]$Event.user_decision_ref)){throw 'EXPLICIT_USER_DECISION_REQUIRED'}
            # A negative decision can document stale evidence without approving it.
            $artifacts=Get-CFV4Artifacts $Read $contract -Source $source -AllowStaleChecks:($Event.verdict -cne 'APPROVED')
            $a=Read-CFReference $RunPath $Event.artifact_ref
            if(-not $artifacts.ContainsKey($a.kind) -or $artifacts[$a.kind].ref.path -cne $Event.artifact_ref.path -or $artifacts[$a.kind].ref.sha256 -cne $Event.artifact_ref.sha256){throw 'REVIEW_ARTIFACT_STALE'}
            if($Event.target_id -cnotin (@('design','final')+@($contract.criteria|ForEach-Object {$_.id})+@($(if($contract.ContainsKey('phases')){$contract.phases|ForEach-Object {$_.id}})))){throw 'INVALID_REVIEW_TARGET'}
            if($Event.target_id -ceq 'design' -and $a.kind -cne 'design'){throw 'DESIGN_REVIEW_BINDING_REQUIRED'}
            if($Event.target_id -cne 'design' -and ($a.kind -cne 'review-packet' -or $a.source_digest -cne $source.digest)){throw 'FINAL_REVIEW_BINDING_REQUIRED'}
            $Copy.receipt_id=[guid]::NewGuid().ToString('N');$Copy.intent_digest=Get-CFIntentDigest $contract;$Copy.policy_digest=Get-CFPolicyDigest $contract
            $Copy.contract_digest=if($contract.contract_status -ceq 'final'){$c.digest}else{$null}
            if($Event.verdict -cne 'APPROVED'){
                if(-not $s.ContainsKey('corrections')){$s.corrections=@{total=0;targets=@{}}}
                $key=$Event.target_id;if(-not $s.corrections.targets.ContainsKey($key)){$s.corrections.targets[$key]=0}
                $s.corrections.total++;$s.corrections.targets[$key]++
                if($Event.judge -ceq 'human'){
                    if(-not $s.stop_source_digest){$s.stop_source_digest=$source.digest}
                    $s.human_wait_targets=@(Get-CFUniqueSorted (@($s.human_wait_targets)+@($Event.target_id)))
                    $s.status='HUMAN_WAIT';$s.structured_reason=@{reason='HUMAN_WAIT';evidence=$Copy.receipt_id}
                }
                if($s.corrections.total -ge 6 -or $s.corrections.targets[$key] -ge 3){$s.status='BLOCKED';$s.structured_reason=@{reason='BLOCKED';evidence='CORRECTION_LIMIT'}}
            }
        }
        'preflight' {Set-CFV4Preflight $RepoRoot $RunPath $Read $c $source $Copy}
        'repair_attempt' {Add-CFV4RepairAttempt $Read $c $source $Event $Copy}
        'resume' {
            if($s.ContainsKey('repair_escalation')){
                if($Event['repair_escalation_id'] -isnot [string] -or $Event.repair_escalation_id -cne $s.repair_escalation.id){throw 'EXACT_REPAIR_ESCALATION_REQUIRED'}
                if($Event['user_decision_ref'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Event['user_decision_ref'])){throw 'EXPLICIT_USER_DECISION_REQUIRED'}
            }elseif($Event.ContainsKey('repair_escalation_id')){throw 'STALE_REPAIR_ESCALATION_ID'}
            if($s.stop_source_digest -and $source.digest -cne $s.stop_source_digest){throw 'EDIT_DURING_LAWFUL_STOP'}
            if($Event.ContainsKey('mode') -and $Event.mode -ceq 'planning'){
                if([string]::IsNullOrWhiteSpace([string]$Event.user_decision_ref)){throw 'EXPLICIT_USER_DECISION_REQUIRED'}
                if(-not $s.preflight_digest){throw 'REPLAN_REQUIRES_AUTHORIZED_PREFLIGHT'}
                $previous=@($Read.evidence.events|Where-Object {$_.type -ceq 'preflight' -and $_.planning_epoch_id -eq $s.planning_epoch_id})[-1]
                $old=Get-CFEntriesMap $Read.initial_snapshot.source.entries;$now=Get-CFEntriesMap $source.entries;$paths=@(Get-CFUniqueSorted (@($old.Keys)+@($now.Keys)))
                foreach($path in $paths){$a=if($old.ContainsKey($path)){$old[$path]}else{$null};$b=if($now.ContainsKey($path)){$now[$path]}else{$null};if((Get-CFEntryIdentity $a) -cne (Get-CFEntryIdentity $b) -and -not (Test-ControlFlowScope $path $previous.authorized_scope)){throw 'UNAUTHORIZED_CARRIED_WORK'}}
                Assert-CFForeignPreserved $RepoRoot $RunPath $Read
                # The original initial_ref is never replaced. Only previously authorized
                # work is carried; changes during this epoch are compared to this boundary.
                $Copy.previous_preflight_digest=$s.preflight_digest;$Copy.carried_source_digest=$source.digest
                $Copy.superseded_wait_targets=@($s.human_wait_targets);$s.human_wait_targets=@()
                if($s.ContainsKey('corrections')){$Copy.previous_corrections=$s.corrections;$s.corrections=@{total=0;targets=@{}}}
                $s.planning_epoch_id++;$s.planning_source_digest=$source.digest;$s.preflight_digest=$null
                $Copy.planning_epoch_id=$s.planning_epoch_id
            }elseif($s.status -ceq 'HUMAN_WAIT' -or $s.human_wait_targets.Count -gt 0){
                $receipts=@();if($Event.ContainsKey('decision_receipt_id')){$receipts+=@($Event.decision_receipt_id)};if($Event.ContainsKey('decision_receipt_ids')){$receipts+=@($Event.decision_receipt_ids)}
                if($receipts.Count -eq 0){throw 'EXACT_DECISION_RECEIPT_REQUIRED'}
                $targets=@($s.human_wait_targets);if($targets.Count -eq 0){$targets=@('final')}
                foreach($target in $targets){
                    $decisions=@($Read.evidence.events|Where-Object {$_.type -ceq 'phase_review' -and $_.judge -ceq 'human' -and $_.target_id -ceq $target})
                    if($decisions.Count -eq 0 -or $decisions[-1].receipt_id -cnotin $receipts -or $decisions[-1].verdict -cne 'APPROVED'){throw 'STALE_DECISION_CANNOT_RESUME'}
                    $d=$decisions[-1];if(-not (Test-CFV4Review $Read $c $d.artifact_ref human $d.target_id)){throw 'STALE_DECISION_CANNOT_RESUME'}
                }
                $s.human_wait_targets=@()
            }
            [void]$s.Remove('repair_escalation')
            $s.stop_source_digest=$null
        }
        'stop' {
            if($Event.reason -ceq 'HUMAN_WAIT' -and $s.human_wait_targets.Count -eq 0){throw 'HUMAN_WAIT_REQUIRES_BOUND_DECISION'}
            if(-not $s.stop_source_digest){$s.stop_source_digest=$source.digest}
            if($Event.reason -ceq 'HUMAN_WAIT'){$s.status='HUMAN_WAIT';$s.structured_reason=$Copy}
        }
        'coverage' {Assert-CFV4Execution $Read $c}
        'review' {throw 'V4_REQUIRES_PHASE_REVIEW'}
    }
}
