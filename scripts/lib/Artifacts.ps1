function Get-CFV4QACheckIds($Artifact) {
    Get-CFUniqueSorted @($Artifact.payload.scenarios|ForEach-Object {$_.check_refs})
}
function Get-CFV4LatestCaptures($Read) {
    $latest=Get-CFMap
    foreach($capture in $Read.evidence.checks){$latest[$capture.check_id]=$capture}
    return ,$latest
}
function Test-CFV4CaptureBindings($Bindings,[string[]]$CheckIds,$Latest,[switch]$Packet) {
    if($null -eq $Bindings){return $CheckIds.Count -eq 0}
    if($Bindings.Count -ne $CheckIds.Count){return $false}
    for($i=0;$i -lt $CheckIds.Count;$i++){
        $binding=$Bindings[$i];$id=$CheckIds[$i]
        if($binding['check_id'] -cne $id){return $false}
        $recordedId=if($Packet){if($null -ne $binding['capture']){$binding.capture['capture_id']}}else{$binding['capture_id']}
        $currentId=if($Latest.ContainsKey($id)){$Latest[$id].capture_id}
        if($recordedId -cne $currentId){return $false}
    }
    return $true
}
function Test-CFV4PacketInputs($Packet,$Checks,[string]$RepoRoot,$InputDigests) {
    for($i=0;$i -lt $Checks.Count;$i++){
        $check=$Checks[$i];$observation=$Packet.evidence_summary[$i]
        if($null -eq $observation.capture -or -not (Test-CFCheckHasInputs $check)){continue}
        # Older packets already carry the observed digest for passing captures.
        $expected=if($observation.ContainsKey('input_digest')){$observation.input_digest}
            elseif($observation.status -ceq 'PASS'){$observation.capture['input_after']}
        if($null -eq $expected){continue}
        try{
            $actual=if($InputDigests.ContainsKey($check.id)){$InputDigests[$check.id]}else{Get-CFCheckInputDigest $RepoRoot $check}
        }catch{return $false}
        if($actual -cne $expected){return $false}
        if($null -ne $InputDigests){$InputDigests[$check.id]=$actual}
    }
    return $true
}
function Get-CFQABindings($Contract,$Artifact) {
    $criterionIds=@(Get-CFUniqueSorted @($Artifact.payload.scenarios|ForEach-Object {$_.criterion_refs}))
    $checkIds=@(Get-CFV4QACheckIds $Artifact)
    $criteria=@(foreach($id in $criterionIds){$defs=@($Contract.criteria|Where-Object {$_.id -ceq $id});if($defs.Count -ne 1){throw 'INVALID_QA_CRITERION'};[ordered]@{id=$id;sha256=(Get-CFJsonHash $defs[0])}})
    $checks=@(foreach($id in $checkIds){$defs=@($Contract.checks|Where-Object {$_.id -ceq $id});if($defs.Count -ne 1){throw 'INVALID_QA_CHECK'};[ordered]@{id=$id;sha256=(Get-CFJsonHash $defs[0])}})
    return [ordered]@{criteria=$criteria;checks=$checks}
}
function Get-CFV4Artifacts($Read,$Contract,$InputDigests=$null,$Source=$null,[switch]$AllowStaleChecks) {
    $currentContractDigest=(Read-ControlFlowContract $Read.state.contract_path).digest
    if($null -eq $InputDigests){$InputDigests=Get-CFMap}
    $latest=Get-CFMap
    foreach($event in $Read.evidence.events){
        if($event.type -cne 'artifact' -or $event.planning_epoch_id -ne $Read.state.planning_epoch_id){continue}
        $a=Read-CFReference $Read.run_path $event.artifact_ref
        if($a.task_id -cne $Read.state.task_id -or $a.run_id -cne $Read.state.run_id -or $a.planning_epoch_id -ne $Read.state.planning_epoch_id){throw 'ARTIFACT_IDENTITY_MISMATCH'}
        $latest[$a.kind]=@{artifact=$a;ref=$event.artifact_ref;contract_digest=$event.contract_digest}
    }
    $valid=Get-CFMap;$captures=Get-CFV4LatestCaptures $Read
    :kind foreach($kind in @('context','design','qa-plan','implementation-plan','qa-recheck','review-packet')){
        if(-not $latest.ContainsKey($kind)){continue};$entry=$latest[$kind];$a=$entry.artifact
        if($null -ne $entry.contract_digest -and $entry.contract_digest -cne $currentContractDigest){continue}
        $promotions=@($Read.evidence.events|Where-Object {$_.type -ceq 'preflight' -and $_.planning_epoch_id -eq $Read.state.planning_epoch_id -and @($_.promoted_artifacts|Where-Object {$_.path -ceq $entry.ref.path}).Count -gt 0})
        if($promotions.Count -gt 0 -and $promotions[0].contract_digest -cne $currentContractDigest){continue}
        if($a.intent_digest -cne (Get-CFIntentDigest $Contract) -or $a.policy_digest -cne (Get-CFPolicyDigest $Contract)){continue}
        if($kind -ceq 'qa-plan'){
            try{$bindings=Get-CFQABindings $Contract $a}catch{if($_.Exception.Message -in @('INVALID_QA_CHECK','INVALID_QA_CRITERION')){continue};throw}
            if(-not $a.ContainsKey('qa_bindings') -or (Get-CFJsonHash $a.qa_bindings) -cne (Get-CFJsonHash $bindings)){continue}
        }
        $ok=$true
        foreach($inputRef in $a.inputs){
            $input=Read-CFReference $Read.run_path $inputRef
            if(-not $valid.ContainsKey($input.kind) -or $valid[$input.kind].ref.sha256 -cne $inputRef.sha256 -or $valid[$input.kind].ref.path -cne $inputRef.path){$ok=$false}
        }
        if(-not $ok){continue}
        if(-not $AllowStaleChecks -and $kind -ceq 'qa-recheck'){
            if(-not $valid.ContainsKey('qa-plan')){continue}
            $ids=@(Get-CFV4QACheckIds $valid['qa-plan'].artifact)
            # Completed runs from older runtimes retain their historical QA receipt.
            if(($Read.state.status -cne 'COMPLETED' -or $a.ContainsKey('evidence_summary')) -and
                -not (Test-CFV4CaptureBindings $a['evidence_summary'] $ids $captures)){continue}
            if($null -ne $Source){
                if($a.source_digest -cne $Source.digest){continue}
                $contractRead=@{contract=$Contract;digest=$currentContractDigest}
                foreach($id in $ids){
                    try{$fresh=Test-CFV4Capture $Read $contractRead $Source $id -InputDigests $InputDigests}catch{$fresh=$false}
                    if(-not $fresh){continue kind}
                }
            }
        }
        if(-not $AllowStaleChecks -and $kind -ceq 'review-packet'){
            $ids=@($Contract.checks|ForEach-Object {$_.id})
            if(-not (Test-CFV4CaptureBindings $a['evidence_summary'] $ids $captures -Packet)){continue}
            if(-not (Test-CFV4PacketInputs $a $Contract.checks $Read.state.binding.worktree_realpath $InputDigests)){continue}
        }
        $valid[$kind]=$entry
    }
    return ,$valid
}
function Get-ControlFlowPlanningContext {
    param([string]$RepoRoot,[string]$RunPath)
    $read=Read-ControlFlowRun $RepoRoot $RunPath;$c=Read-ControlFlowContract $read.state.contract_path
    if($read.state.schema_version -cne '4.0.0' -or $c.contract.schema_version -cne '4.0.0'){throw 'V4_REQUIRED'}
    $source=Get-CFRunSource $RepoRoot $RunPath $read.state
    $refs=Get-CFMap;$artifacts=Get-CFV4Artifacts $read $c.contract -Source $source
    foreach($kind in $artifacts.Keys){$refs[$kind]=$artifacts[$kind].ref}
    return @{task_id=$read.state.task_id;run_id=$read.state.run_id;planning_epoch_id=$read.state.planning_epoch_id;source_digest=$source.digest;intent_digest=(Get-CFIntentDigest $c.contract);policy_digest=(Get-CFPolicyDigest $c.contract);contract_digest=$c.digest;artifacts=$refs}
}
function Test-CFV4Review($Read,$ContractRead,$Ref,[string]$Judge,[string]$Target,$Artifacts=$null,$Source=$null) {
    $artifact=Read-CFReference $Read.run_path $Ref
    if($artifact.kind -ceq 'review-packet'){
        if($null -eq $Source){$Source=Get-CFRunSource $Read.state.binding.worktree_realpath $Read.run_path $Read.state}
        if($artifact.source_digest -cne $Source.digest){return $false}
    }
    if($null -eq $Artifacts){$Artifacts=Get-CFV4Artifacts $Read $ContractRead.contract -Source $Source}
    if(-not $Artifacts.ContainsKey($artifact.kind) -or $Artifacts[$artifact.kind].ref.path -cne $Ref.path -or $Artifacts[$artifact.kind].ref.sha256 -cne $Ref.sha256){return $false}
    $events=@($Read.evidence.events|Where-Object {$_.type -ceq 'phase_review' -and $_.target_id -ceq $Target -and $_.judge -ceq $Judge -and $_.artifact_ref.path -ceq $Ref.path -and $_.artifact_ref.sha256 -ceq $Ref.sha256 -and $_.planning_epoch_id -eq $Read.state.planning_epoch_id})
    if($events.Count -eq 0){return $false};$review=$events[-1]
    if($review.verdict -cne 'APPROVED' -or $review.intent_digest -cne (Get-CFIntentDigest $ContractRead.contract) -or $review.policy_digest -cne (Get-CFPolicyDigest $ContractRead.contract)){return $false}
    if($ContractRead.contract.review_policy.assurance -ceq 'verified' -and $Judge -ceq 'human'){return $false}
    if($null -ne $review.contract_digest -and $review.contract_digest -cne $ContractRead.digest){return $false}
    return $true
}
function Assert-CFV4Execution($Read,$ContractRead) {
    if($ContractRead.contract.schema_version -cne $Read.state.schema_version){throw 'RUNTIME_VERSION_MISMATCH'}
    if($ContractRead.contract.contract_status -cne 'final'){throw 'DRAFT_CANNOT_AUTHORIZE_EXECUTION'}
    $pre=@($Read.evidence.events|Where-Object {$_.type -ceq 'preflight' -and $_.planning_epoch_id -eq $Read.state.planning_epoch_id})
    if($pre.Count -eq 0 -or $pre[-1].contract_digest -cne $ContractRead.digest -or $Read.state.preflight_digest -cne $ContractRead.digest){throw 'V4_PREFLIGHT_REQUIRED'}
}
function Add-CFV4Artifact([string]$RepoRoot,[string]$RunPath,$Read,$ContractRead,$Source,$Event,$Copy) {
    $s=$Read.state
    $contract=$ContractRead.contract
    if($s.status -notin @('ACTIVE','HUMAN_WAIT')){throw 'RUN_NOT_ACTIVE'}
    $a=$Event.artifact;if($a.kind -in @('context','design','qa-plan','implementation-plan') -and $s.preflight_digest){throw 'PLANNING_EPOCH_REQUIRED'}
    if($a.kind -ceq 'review-packet'){
        $captures=Get-CFV4LatestCaptures $Read;$observedInputs=Get-CFMap
        $a.evidence_summary=@(foreach($check in $contract.checks){
            $id=$check.id;$last=if($captures.ContainsKey($id)){$captures[$id]}
            $status=if($null -eq $last){'NOT_RUN'}elseif(Test-CFV4Capture $Read $ContractRead $source $id -InputDigests $observedInputs){'PASS'}else{'FAIL'}
            $summary=[ordered]@{check_id=$id;status=$status;capture=$last}
            if($null -ne $last -and (Test-CFCheckHasInputs $check)){
                if(-not $observedInputs.ContainsKey($id)){
                    # A failed capture may have no readable input digest to bind.
                    try{$observedInputs[$id]=Get-CFCheckInputDigest $RepoRoot $check}catch{}
                }
                if($observedInputs.ContainsKey($id)){$summary.input_digest=$observedInputs[$id]}
            }
            $summary
        })
        $a.profile_summary=@($contract.quality_profiles|ForEach-Object {Get-CFV4ProfileSummary $Read $ContractRead $source $_})
    }
    $text=ConvertTo-Json -InputObject $a -Depth 80 -Compress
    if(-not (Test-Json -Json $text -SchemaFile (Join-Path $script:CoreModuleRoot '../schemas/phase-artifact-v1.schema.json') -ErrorAction Stop)){throw 'INVALID_ARTIFACT_SCHEMA'}
    foreach($key in @('task_id','run_id','planning_epoch_id')){if($a[$key] -cne $s[$key]){throw 'ARTIFACT_IDENTITY_MISMATCH'}}
    if($a.source_digest -cne $source.digest -or $a.intent_digest -cne (Get-CFIntentDigest $contract) -or $a.policy_digest -cne (Get-CFPolicyDigest $contract)){throw 'ARTIFACT_BINDING_MISMATCH'}
    if($a.kind -cnotin $contract.workflow.required_artifacts){throw 'ARTIFACT_NOT_IN_WORKFLOW'}
    foreach($id in $a.criterion_refs){if($id -cnotin @($contract.criteria|ForEach-Object {$_.id})){throw 'INVALID_CRITERION_REFERENCE'}}
    if($a.kind -ceq 'qa-plan'){
        Assert-CFV4MutationAssessment $contract $a.payload
        Assert-CFV4QAScenarios $contract $a.payload.scenarios
    }
    if($a.kind -ceq 'implementation-plan'){
        $ids=Get-CFMap
        foreach($part in $a.payload.parts){
            if($ids.ContainsKey($part.id)){throw 'DUPLICATE_IMPLEMENTATION_PART'}
            foreach($dependency in $part.depends_on){if(-not $ids.ContainsKey($dependency)){throw 'IMPLEMENTATION_DEPENDENCY_NOT_READY'}}
            foreach($id in $part.criterion_refs){if($id -cnotin @($contract.criteria|ForEach-Object {$_.id})){throw 'INVALID_IMPLEMENTATION_CRITERION'}}
            $ids[$part.id]=$true
        }
    }
    $artifacts=Get-CFV4Artifacts $Read $contract -Source $source
    $allArtifacts=@($Read.evidence.events|Where-Object {$_.type -ceq 'artifact'})
    foreach($previous in $allArtifacts){$old=Read-CFReference $RunPath $previous.artifact_ref;if($old.artifact_id -ceq $a.artifact_id){throw 'ARTIFACT_ID_REUSED'};if($old.kind -ceq $a.kind -and $old.planning_epoch_id -eq $s.planning_epoch_id -and $old.revision -ge $a.revision){throw 'ARTIFACT_REVISION_NOT_INCREASING'}}
    $required=@(switch($a.kind){'context'{};'design'{'context'};'qa-plan'{'design'};'implementation-plan'{'qa-plan'};'qa-recheck'{'qa-plan';'implementation-plan'};'review-packet'{if($contract.workflow.profile -cne 'light'){'qa-recheck'}}})
    foreach($kind in $required){
        if(-not $artifacts.ContainsKey($kind)){throw ('PHASE_PREREQUISITE_MISSING:'+$kind)}
        if(@($a.inputs|Where-Object {$_.path -ceq $artifacts[$kind].ref.path -and $_.sha256 -ceq $artifacts[$kind].ref.sha256}).Count -ne 1){throw 'EXACT_INPUT_REQUIRED'}
    }
    foreach($ref in $a.inputs){$input=Read-CFReference $RunPath $ref;if(-not $artifacts.ContainsKey($input.kind) -or $artifacts[$input.kind].ref.path -cne $ref.path -or $artifacts[$input.kind].ref.sha256 -cne $ref.sha256){throw 'FOREIGN_OR_STALE_INPUT'}}
    if($a.kind -in @('qa-plan','implementation-plan') -and $contract.review_policy.human_design){if(-not $artifacts.ContainsKey('design') -or -not (Test-CFV4Review $Read $ContractRead $artifacts.design.ref human design $artifacts $source)){throw 'HUMAN_DESIGN_DECISION_REQUIRED'}}
    if($a.kind -in @('qa-recheck','review-packet')){
        Assert-CFV4Execution $Read $ContractRead
        if($a.kind -ceq 'qa-recheck'){
            $qa=$artifacts['qa-plan'];if($a.payload.baseline_ref.path -cne $qa.ref.path -or $a.payload.baseline_ref.sha256 -cne $qa.ref.sha256){throw 'EXACT_QA_BASELINE_REQUIRED'}
            Assert-CFV4QAScenarios $contract $qa.artifact.payload.scenarios
            foreach($scenario in $qa.artifact.payload.scenarios){
                $ds=@($a.payload.dispositions|Where-Object {$_.scenario_id -ceq $scenario.id})
                if($ds.Count -ne 1 -or $ds[0].expected -cne $scenario.expected){throw 'QA_EXPECTATION_CHANGED'}
                if($ds[0].status -cne 'PASS' -or $ds[0].drift -cne 'none'){throw 'QA_RECHECK_UNRESOLVED'}
                foreach($id in $scenario.check_refs){if($id -cnotin $ds[0].evidence_refs -or -not (Test-CFV4Capture $Read $ContractRead $source $id)){throw 'QA_EVIDENCE_MISSING'}}
            }
            if($a.payload.dispositions.Count -ne $qa.artifact.payload.scenarios.Count){throw 'QA_DISPOSITION_SET_MISMATCH'}
            $captures=Get-CFV4LatestCaptures $Read
            $a.evidence_summary=@(foreach($id in (Get-CFV4QACheckIds $qa.artifact)){
                [ordered]@{check_id=$id;capture_id=$captures[$id].capture_id}
            })
        }
    }
    if($a.kind -ceq 'qa-plan'){$a.qa_bindings=Get-CFQABindings $contract $a}
    $text=ConvertTo-Json -InputObject $a -Depth 80 -Compress
    $Copy.Remove('artifact');$Copy.artifact_ref=Write-CFImmutable $RunPath artifacts $script:Utf8.GetBytes($text)
    $Copy.contract_digest=if($contract.contract_status -ceq 'final'){$ContractRead.digest}else{$null}
}
