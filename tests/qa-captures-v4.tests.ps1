. "$PSScriptRoot/v4-test-helpers.ps1"
LoadCore
function RejectsQAEvidence([scriptblock]$Body,[string]$Message) {
 $errorCode=$null
 try{& $Body|Out-Null}catch{$errorCode=$_.Exception.Message}
 Assert ($errorCode -ceq 'QA_EVIDENCE_MISSING') $Message
}
$r=NewFixture
try {
$p=V4Contract $r;$v=Get-Content $p -Raw|ConvertFrom-Json -AsHashtable
$v.checks[0].command=@'
$mode=if(Test-Path -LiteralPath '.cache/report-mode'){[IO.File]::ReadAllText('.cache/report-mode')}else{'pass'}
if($mode -ceq 'missing'){[IO.File]::Delete('.cache/report.xml');exit 0}
if($mode -ceq 'no-rewrite'){exit 0}
$xml=switch -CaseSensitive($mode){
 'zero' {'<test-run total="0" passed="0" failed="0" skipped="0" inconclusive="0" asserts="0" result="Passed"/>'}
 'failure' {'<test-run total="1" passed="0" failed="1" skipped="0" inconclusive="0" asserts="1" result="Failed"><test-case name="fixture" result="Failed" asserts="1"/></test-run>'}
 default {'<test-run total="1" passed="1" failed="0" skipped="0" inconclusive="0" asserts="1" result="Passed"><test-case name="fixture" result="Passed" asserts="1"/></test-run>'}
}
[IO.File]::WriteAllText('.cache/report.xml',$xml)
'@
$v.checks+=@(
 @{id='build';command="if(Test-Path -LiteralPath '.cache/build-fail'){throw 'fixture build failed'}; if(-not (Test-Path -LiteralPath 'owned.txt' -PathType Leaf)){throw 'fixture source missing'}";working_directory='.';criteria=@('C1');inputs=@('.cache/build-input')},
 @{id='diff';command='git diff --check';working_directory='.';criteria=@('C1')},
 @{id='optional-smoke';command="if(Test-Path -LiteralPath '.cache/smoke-fail'){throw 'optional fixture smoke failed'}";working_directory='.';criteria=@();inputs=@('.cache/smoke-input')}
)
$v.review_policy.human_final=$true
[IO.File]::WriteAllText($p,($v|ConvertTo-Json -Depth 40))
File $r '.cache/build-input' 'initial input'
File $r '.cache/smoke-input' 'initial smoke input'
$run=Start-ControlFlowRun $r $p -ManualFallback;$rp=$run.run_path
$ctx=Artifact $r $rp context;$design=Artifact $r $rp design @($ctx);ReviewArtifact $r $rp $design|Out-Null
$qa=Artifact $r $rp qa-plan @($design) @{scenarios=@(@{id='S1';inputs='fixture';expected='External requested behavior';expectation_source='user:implement';criterion_refs=@('C1');check_refs=@('build','diff','check-1');negative='Invalid input fails';boundary='Empty input'});mutation_assessment=@{decision='skip';method='none';rationale='This fixture tests mixed process/report capture freshness; source mutation sensitivity is outside its scope';scope=@();criterion_refs=@();check_refs=@()}}
$impl=Artifact $r $rp implementation-plan @($qa)
$payload=@{baseline_ref=$qa;dispositions=@(@{scenario_id='S1';status='PASS';expected='External requested behavior';evidence_refs=@('build','diff','check-1');drift='none'})}
$v.contract_status='final';[IO.File]::WriteAllText($p,($v|ConvertTo-Json -Depth 40))
Update-ControlFlowRun $r $rp @{type='preflight';status='APPROVED'}|Out-Null
File $r 'owned.txt' 'authorized implementation'
Capture-ControlFlowCheck $r $rp check-1|Out-Null
$diff=Capture-ControlFlowCheck $r $rp diff
RejectsQAEvidence {Artifact $r $rp qa-recheck @($qa,$impl) $payload} 'MissingPlainCaptureCannotSatisfyQARecheck'
Assert ('QA_CAPTURE_MISSING_OR_STALE:build' -cin (Test-ControlFlowGate $r $rp Completion).reasons) 'MissingPlainCaptureBlocksCompletion'
Capture-ControlFlowCheck $r $rp build|Out-Null
File $r '.cache/build-fail' 'fail'
Capture-ControlFlowCheck $r $rp build|Out-Null
RejectsQAEvidence {Artifact $r $rp qa-recheck @($qa,$impl) $payload} 'LatestFailedPlainCaptureCannotReuseEarlierPass'
[IO.File]::Delete((Join-Path $r '.cache/build-fail'))
Capture-ControlFlowCheck $r $rp build|Out-Null
File $r '.cache/build-input' 'changed input'
RejectsQAEvidence {Artifact $r $rp qa-recheck @($qa,$impl) $payload} 'StaleDeclaredInputRejectsPlainQACapture'
Assert ('QA_CAPTURE_MISSING_OR_STALE:build' -cin (Test-ControlFlowGate $r $rp Completion).reasons) 'StalePlainInputBlocksCompletion'
$build=Capture-ControlFlowCheck $r $rp build
File $r '.cache/report-mode' 'no-rewrite'
$unchanged=Capture-ControlFlowCheck $r $rp check-1
Assert ($unchanged.exit_code -eq 0 -and $unchanged.status -ceq 'FAIL' -and $unchanged.quality.status -ceq 'NOT_RUN' -and $unchanged.quality.error -ceq 'REPORT_NOT_REWRITTEN') 'UnchangedReportCannotSatisfyRecapture'
RejectsQAEvidence {Artifact $r $rp qa-recheck @($qa,$impl) $payload} 'UnchangedReportRejectsQARecheck'
foreach($case in @(@{mode='missing';quality='NOT_RUN'},@{mode='zero';quality='FAIL'},@{mode='failure';quality='FAIL'})){
 File $r '.cache/report-mode' $case.mode
 $capture=Capture-ControlFlowCheck $r $rp check-1
 Assert ($capture.exit_code -eq 0 -and $capture.status -ceq 'FAIL' -and $capture.quality.status -ceq $case.quality) ('DeclaredReportOverridesExitZero:'+ $case.mode)
 RejectsQAEvidence {Artifact $r $rp qa-recheck @($qa,$impl) $payload} ('InvalidDeclaredReportRejectsQARecheck:'+ $case.mode)
}
File $r '.cache/report-mode' 'pass'
Capture-ControlFlowCheck $r $rp check-1|Out-Null
Assert ($build.status -ceq 'PASS' -and $diff.status -ceq 'PASS' -and -not $build.ContainsKey('quality') -and -not $diff.ContainsKey('quality')) 'PlainBuildAndDiffHaveProcessEvidenceWithoutQualityReports'
$recheck=$null
try{$recheck=Artifact $r $rp qa-recheck @($qa,$impl) $payload}catch{if($_.Exception.Message -cne 'QA_EVIDENCE_MISSING'){throw}}
Assert ($null -ne $recheck) 'FreshPlainAndReportCapturesSatisfyQARecheck'
$packet=Artifact $r $rp review-packet @($recheck)
ReviewArtifact $r $rp $packet human APPROVED manual final|Out-Null
Update-ControlFlowRun $r $rp @{type='coverage';criterion_id='C1';check_ids=@('build','diff','check-1')}|Out-Null
Assert ((Test-ControlFlowGate $r $rp Completion).status -ceq 'PASS') 'MixedPlainAndReportQACapturesPermitCompletion'

File $r 'owned.txt' 'new authorized source without recapture'
Assert (-not (Get-ControlFlowPlanningContext $r $rp).artifacts.ContainsKey('qa-recheck')) 'ChangedSourceStalesQARecheckInPlanningContext'
Throws {Artifact $r $rp review-packet @($recheck) -Revision 2} 'SourceStaleQARecheckCannotSupportNewPacket'
File $r 'owned.txt' 'authorized implementation'
File $r '.cache/build-input' 'new ignored required input without recapture'
Assert (-not (Get-ControlFlowPlanningContext $r $rp).artifacts.ContainsKey('qa-recheck')) 'ChangedIgnoredQAInputStalesRecheckInPlanningContext'
Throws {Artifact $r $rp review-packet @($recheck) -Revision 2} 'InputStaleQARecheckCannotSupportNewPacket'
Throws {ReviewArtifact $r $rp $packet human APPROVED manual final} 'InputStaleQARecheckCannotSupportApproval'
File $r '.cache/build-input' 'changed input'

$recapture=Capture-ControlFlowCheck $r $rp build
Assert ($recapture.status -ceq 'PASS' -and $recapture.capture_id -cne $build.capture_id -and $recapture.source_after -ceq $build.source_after) 'RecaptureHasSameSourceAndDistinctEvidence'
$gate=Test-ControlFlowGate $r $rp Completion
Assert ($gate.status -ceq 'FAIL' -and 'ARTIFACT_MISSING_OR_STALE:qa-recheck' -cin $gate.reasons -and 'ARTIFACT_MISSING_OR_STALE:review-packet' -cin $gate.reasons) 'SameSourceRequiredRecaptureStalesQAAndApprovedPacket'
Throws {Artifact $r $rp review-packet @($recheck) -Revision 2} 'PacketCannotUseSupersededQARecheck'
$recheck=Artifact $r $rp qa-recheck @($qa,$impl) $payload -Revision 2
$packet=Artifact $r $rp review-packet @($recheck) -Revision 2
Assert ('HUMAN_FINAL_REQUIRED' -cin (Test-ControlFlowGate $r $rp Completion).reasons) 'OldApprovalCannotApproveRefreshedPacket'
ReviewArtifact $r $rp $packet human APPROVED manual final|Out-Null
Assert ((Test-ControlFlowGate $r $rp Completion).status -ceq 'PASS') 'RefreshedAndApprovedReviewPasses'

File $r '.cache/smoke-fail' 'force optional failure'
$optional=Capture-ControlFlowCheck $r $rp optional-smoke
Assert ($optional.status -ceq 'FAIL' -and $optional.source_after -ceq $recapture.source_after) 'OptionalFailureHasSameSource'
$gate=Test-ControlFlowGate $r $rp Completion
Assert ($gate.status -ceq 'FAIL' -and 'ARTIFACT_MISSING_OR_STALE:review-packet' -cin $gate.reasons -and 'ARTIFACT_MISSING_OR_STALE:qa-recheck' -cnotin $gate.reasons) 'OptionalFailureStalesPacketWithoutInvalidatingQA'
Throws {ReviewArtifact $r $rp $packet human APPROVED manual final} 'StalePacketCannotReceiveNewApproval'
$negative=ReviewArtifact $r $rp $packet agent UNKNOWN manual C1
Assert ($negative.evidence.events[-1].verdict -ceq 'UNKNOWN' -and $negative.state.status -ceq 'ACTIVE') 'NegativeReviewCanDocumentCaptureDrift'
$packet=Artifact $r $rp review-packet @($recheck) -Revision 3
$saved=Get-Content -LiteralPath (Join-Path $rp $packet.path) -Raw|ConvertFrom-Json -AsHashtable
$summary=@($saved.evidence_summary|Where-Object {$_.check_id -ceq 'optional-smoke'})
Assert ($summary.Count -eq 1 -and $summary[0].status -ceq 'FAIL') 'RefreshedPacketDisclosesOptionalFailure'
ReviewArtifact $r $rp $packet human APPROVED manual final|Out-Null
Assert ((Test-ControlFlowGate $r $rp Completion).status -ceq 'PASS') 'DisclosedOptionalFailureRemainsOptional'

[IO.File]::Delete((Join-Path $r '.cache/smoke-fail'))
$optional=Capture-ControlFlowCheck $r $rp optional-smoke
$packet=Artifact $r $rp review-packet @($recheck) -Revision 4
ReviewArtifact $r $rp $packet human APPROVED manual final|Out-Null
$gate=Test-ControlFlowGate $r $rp Completion
Assert ($optional.status -ceq 'PASS' -and $gate.status -ceq 'PASS') 'OptionalPassCanBeReviewed'
File $r '.cache/smoke-input' 'changed ignored smoke input'
$gate=Test-ControlFlowGate $r $rp Completion
Assert ($gate.source_digest -ceq $optional.source_after -and 'ARTIFACT_MISSING_OR_STALE:review-packet' -cin $gate.reasons -and 'ARTIFACT_MISSING_OR_STALE:qa-recheck' -cnotin $gate.reasons) 'ChangedIgnoredOptionalInputStalesReviewedPass'
$packet=Artifact $r $rp review-packet @($recheck) -Revision 5
ReviewArtifact $r $rp $packet human APPROVED manual final|Out-Null
Assert ((Test-ControlFlowGate $r $rp Completion).status -ceq 'PASS') 'ReviewedStaleOptionalResultRemainsOptional'
}finally{RemoveFixture $r}

# Release proof follows the shipped entry point; a deliberately green direct
# handler check exercises a different boundary. No models or external services.
$r=NewFixture
try {
File $r 'owned.txt' 'unregistered'
File $r 'handler.ps1' 'function Get-Distance($InputData,$Mode){if($Mode -ceq "stored"){return $InputData.stored}; return $InputData.road}'
File $r 'host.ps1' @'
param([int]$RoadMeters,[int]$StoredMeters)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/handler.ps1"
$mode=[IO.File]::ReadAllText("$PSScriptRoot/owned.txt")
$inputData=@{road=$RoadMeters;stored=$StoredMeters}
if($mode -ceq 'unregistered'){[Console]::WriteLine('{"ready":true,"claimed":false}');return}
@{ready=$true;claimed=$true;reference=(Get-Distance $inputData $mode);candidate=(Get-Distance $inputData $mode)}|ConvertTo-Json -Compress
'@
Git $r @('add','--','owned.txt','handler.ps1','host.ps1')|Out-Null
Git $r @('commit','-qm','Baseline host and directly callable handler')|Out-Null
$p=V4Contract $r
$v=Get-Content $p -Raw|ConvertFrom-Json -AsHashtable
$v.goal='The normal worker claims the request and reports a fresh road-backed reference and candidate'
$v.criteria[0].text='The launched worker claims the request and both distances match independently specified road results'
$v.checks[0].id='component'
$v.checks[0].criteria=@()
$v.checks[0].Remove('report')
$v.checks[0].command='. ./handler.ps1; if((Get-Distance @{road=9000;stored=9000} road) -ne 9000){throw "component calculation is broken"}'
$v.checks+=@{id='operational';working_directory='.';criteria=@('C1');command=@'
$ErrorActionPreference='Stop'
function Check-Worker([int]$Road,[int]$Stored,[int]$Expected) {
    $json=& pwsh -NoProfile -File ./host.ps1 -RoadMeters $Road -StoredMeters $Stored
    if($LASTEXITCODE -ne 0){throw 'HOST_PROCESS_FAILED'}
    $receipt=$json|ConvertFrom-Json -AsHashtable
    if($receipt.ready -ne $true){throw 'HOST_NOT_READY'}
    if($receipt.claimed -ne $true){throw 'HEALTHY_HOST_DID_NOT_CLAIM'}
    if($receipt.reference -ne $Expected -or $receipt.candidate -ne $Expected){
        throw "WRONG_ROAD_RESULT expected=$Expected reference=$($receipt.reference) candidate=$($receipt.candidate)"
    }
}
Check-Worker 9000 9000 9000
Check-Worker 15000 9000 15000
Check-Worker 15000 12345 15000
'@}
[IO.File]::WriteAllText($p,($v|ConvertTo-Json -Depth 40))
$rp=(Start-ControlFlowRun $r $p -ManualFallback).run_path
$ctx=Artifact $r $rp context
$design=Artifact $r $rp design @($ctx)
ReviewArtifact $r $rp $design|Out-Null
$expected='Worker claims the input and both distances are 9000 then 15000 m when road data changes'
$qa=Artifact $r $rp qa-plan @($design) @{
    scenarios=@(@{id='S1';inputs='Normal host command with fixed order, varied road leg and stored totals';expected=$expected;expectation_source='Fixture spec: one traveled leg in meters';criterion_refs=@('C1');check_refs=@('operational');negative='Healthy host without registration must not pass';boundary='Wrong stored totals cannot stand in for the road result'})
    mutation_assessment=@{decision='skip';method='none';rationale='Fixture exercises known counterexamples directly as assertions, not a mutation profile';scope=@();criterion_refs=@();check_refs=@()}
}
$impl=Artifact $r $rp implementation-plan @($qa)
$payload=@{baseline_ref=$qa;dispositions=@(@{scenario_id='S1';status='PASS';expected=$expected;evidence_refs=@('operational');drift='none'})}
$v.contract_status='final'
[IO.File]::WriteAllText($p,($v|ConvertTo-Json -Depth 40))
Update-ControlFlowRun $r $rp @{type='preflight';status='APPROVED'}|Out-Null

foreach($case in @(
    @{mode='unregistered';reason='HEALTHY_HOST_DID_NOT_CLAIM'}
    @{mode='stored';reason='WRONG_ROAD_RESULT expected=15000 reference=9000 candidate=9000'}
)){
    File $r 'owned.txt' $case.mode
    $component=Capture-ControlFlowCheck $r $rp component
    $operational=Capture-ControlFlowCheck $r $rp operational
    $stderr=[IO.File]::ReadAllText((Join-Path $rp $operational.stderr_ref.path))
    Assert ($component.status -ceq 'PASS' -and $operational.status -ceq 'FAIL' -and $stderr.Contains($case.reason)) "False-green fixture fails for the named reason: $($case.mode)"
    RejectsQAEvidence {Artifact $r $rp qa-recheck @($qa,$impl) $payload} "Component PASS cannot satisfy operational QA: $($case.mode)"
    $gate=Test-ControlFlowGate $r $rp Completion
    Assert ($gate.status -ceq 'FAIL' -and 'CHECK_FAILED:operational' -cin $gate.reasons) "Claimed completion is blocked by the operational failure: $($case.mode)"
}
File $r 'owned.txt' 'road'
Capture-ControlFlowCheck $r $rp component|Out-Null
$operational=Capture-ControlFlowCheck $r $rp operational
Assert ($operational.status -ceq 'PASS') 'Restored host registration and independently correct result pass the same check'
$recheck=Artifact $r $rp qa-recheck @($qa,$impl) $payload
$packet=Artifact $r $rp review-packet @($recheck)
Update-ControlFlowRun $r $rp @{type='coverage';criterion_id='C1';check_ids=@('operational')}|Out-Null
Assert ($null -ne $packet -and (Test-ControlFlowGate $r $rp Completion).status -ceq 'PASS') 'Fresh normal-entry evidence permits completion together with component evidence'
Write-Output "qa-captures-v4 including operational proof: $script:Count assertions passed"
}finally{RemoveFixture $r}
$global:LASTEXITCODE=0
