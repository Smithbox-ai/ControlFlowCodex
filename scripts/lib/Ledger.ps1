function Assert-CFNoLinks([string]$Path) {
    $cursor=Get-CFFullPath $Path
    while($cursor){$item=[IO.FileInfo]::new($cursor);if($null -ne $item.LinkTarget -or (([IO.File]::Exists($cursor) -or [IO.Directory]::Exists($cursor)) -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))){throw 'ARTIFACT_LINK_FORBIDDEN'};$next=[IO.Path]::GetDirectoryName($cursor);if($next -eq $cursor){break};$cursor=$next}
}
function Write-CFFlushed([string]$Path,[byte[]]$Bytes) {
    Assert-CFNoLinks $Path
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($Bytes,0,$Bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}
function Write-CFImmutable([string]$RunPath,[string]$Folder,[byte[]]$Bytes,[string]$Extension='json') {
    $relative="$Folder/$([guid]::NewGuid().ToString('N')).$Extension";$path=[IO.Path]::Combine($RunPath,$relative)
    Assert-CFNoLinks $path;[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))|Out-Null
    Write-CFFlushed $path $Bytes
    return @{path=$relative;sha256=(Get-CFHash $Bytes)}
}
function Read-CFReference([string]$RunPath,$Reference,[switch]$Binary) {
    if($Reference.path -cnotmatch '^(initial|evidence|output|artifacts)/[a-f0-9]{32}\.(json|stdout\.bin|stderr\.bin)$' -or $Reference.sha256 -cnotmatch '^[a-f0-9]{64}$'){throw 'INVALID_LEDGER_REFERENCE'}
    $path=[IO.Path]::Combine($RunPath,$Reference.path);Assert-CFNoLinks $path
    $bytes=[IO.File]::ReadAllBytes($path)
    if((Get-CFHash $bytes) -cne $Reference.sha256){throw 'CORRUPT_LEDGER_REFERENCE'}
    if($Binary){return ,$bytes}
    return ConvertFrom-Json -InputObject $script:Utf8.GetString($bytes) -AsHashtable -Depth 80
}
function Publish-CFState([string]$RunPath,$State,$Evidence) {
    $State.evidence_ref=Write-CFImmutable $RunPath 'evidence' $script:Utf8.GetBytes(($Evidence|ConvertTo-Json -Depth 80 -Compress))
    $tmp=[IO.Path]::Combine($RunPath,([guid]::NewGuid().ToString('N')+'.tmp'))
    Write-CFFlushed $tmp $script:Utf8.GetBytes(($State|ConvertTo-Json -Depth 80 -Compress))
    $target=[IO.Path]::Combine($RunPath,'state.json');Assert-CFNoLinks $target
    Move-CFMutableFile $tmp $target
}
function Get-CFActivePath([string]$RepoRoot,[string]$SessionId) { (Get-CFStorageContext $RepoRoot $SessionId).active_path }
function Test-CFV4TerminalState($State) {
    return $State.schema_version -ceq '4.0.0' -and ($State.status -cin @('COMPLETED','CANCELLED') -or ($State.ContainsKey('lifecycle_closed') -and $State.lifecycle_closed))
}
function Start-ControlFlowRun {
    param([Parameter(Mandatory)][string]$RepoRoot,[Parameter(Mandatory)][string]$ContractPath,[string]$SessionId,[switch]$ManualFallback)
    if(-not $SessionId -and -not $ManualFallback){throw 'TRUSTED_SESSION_REQUIRED'}
    if($SessionId -and $ManualFallback){throw 'MANUAL_FALLBACK_REQUIRES_NO_SESSION'}
    $identity=Get-CFIdentity $RepoRoot;$RepoRoot=$identity.worktree_realpath
    $read=Read-ControlFlowContract $ContractPath;$contract=$read.contract
    if($contract.schema_version -cne '4.0.0'){throw 'NEW_RUN_REQUIRES_V4: migrate the legacy contract to a fresh V4 draft; existing runs are unchanged'}
    $paths=Get-ControlFlowStoragePaths $RepoRoot $contract.task_id $SessionId
    $canonical=$paths.contract_path
    if((Get-CFFullPath $ContractPath) -cne (Get-CFFullPath $canonical)){throw 'CONTRACT_PATH_BINDING_MISMATCH'}
    Assert-CFNoLinks $canonical
    Assert-CFBaseline $RepoRoot $contract.baseline.commit|Out-Null
    $id=[guid]::NewGuid().ToString('N');$runPath=[IO.Path]::Combine($paths.task_path,'runs',$id)
    $initial=Get-ControlFlowGitSnapshot $RepoRoot
    $source=Get-ControlFlowSourceDigest $RepoRoot $contract.baseline.commit $runPath $SessionId
    $initial.source=$source
    Assert-CFNoLinks $runPath;[IO.Directory]::CreateDirectory($runPath)|Out-Null
    $identity.session_id=$SessionId
    $state=@{schema_version=$contract.schema_version;task_id=$contract.task_id;run_id=$id;binding=$identity;revision=0;status='ACTIVE';contract_path=$canonical;initial_contract_digest=$read.digest;baseline_commit=$contract.baseline.commit;manual_fallback=[bool]$ManualFallback;continuations=@{total=0;signature='';repeated=0};structured_reason=$null;acknowledged_interrupt_id=$null;initial_ref=(Write-CFImmutable $runPath 'initial' $script:Utf8.GetBytes(($initial|ConvertTo-Json -Depth 80 -Compress)));evidence_ref=$null}
    if($contract.schema_version -ceq '4.0.0'){$state.planning_epoch_id=0;$state.planning_source_digest=$source.digest;$state.preflight_digest=$null;$state.last_observed_source_digest=$source.digest;$state.stop_source_digest=$null;$state.human_wait_targets=@()}
    # Keep the preflight policy of existing V4 runs; enable stricter coverage for new runs only.
    $state.implementation_coverage_required=$true
    Publish-CFState $runPath $state @{events=@();checks=@();candidate=$null}
    if($SessionId){
        $active=Get-CFActivePath $RepoRoot $SessionId;Assert-CFNoLinks $active;[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($active))|Out-Null
        Assert-CFNoLinks ($active+'.lock')
        $activeLock=[IO.File]::Open($active+'.lock',[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        try {
            if([IO.File]::Exists($active)) {
                $prior=Get-ControlFlowActiveRun $RepoRoot $SessionId -IgnoreManualFallback
                if($null -ne $prior -and $prior.state.status -notin @('COMPLETED','CANCELLED') -and -not (Test-CFV4TerminalState $prior.state)){throw 'SESSION_ALREADY_ACTIVE'}
            }
            $pointer=@{schema_version=$contract.schema_version;run_path=$runPath;run_id=$id;task_id=$contract.task_id;binding=$identity}
            $tmp=$active+'.'+[guid]::NewGuid().ToString('N')+'.tmp';Write-CFFlushed $tmp $script:Utf8.GetBytes(($pointer|ConvertTo-Json -Depth 20 -Compress))
            Move-CFMutableFile $tmp $active
        }finally{$activeLock.Dispose()}
    }
    return @{run_path=$runPath;run_id=$id;state=$state}
}
function Read-ControlFlowRun {
    param([Parameter(Mandatory)][string]$RepoRoot,[Parameter(Mandatory)][string]$RunPath,[string]$SessionId)
    $header=Read-CFRunHeader $RepoRoot $RunPath $SessionId
    $state=$header.state;$RunPath=$header.run_path
    $contractVersion=(Read-ControlFlowContract $state.contract_path).contract.schema_version
    if($contractVersion -cne $state.schema_version){throw 'RUNTIME_VERSION_MISMATCH'}
    $initial=Read-CFReference $RunPath $state.initial_ref;$evidence=Read-CFReference $RunPath $state.evidence_ref
    foreach($check in $evidence.checks){Read-CFReference $RunPath $check.stdout_ref -Binary|Out-Null;Read-CFReference $RunPath $check.stderr_ref -Binary|Out-Null;if($check.ContainsKey('quality') -and $check.quality.ContainsKey('raw_report_ref')){Read-CFReference $RunPath $check.quality.raw_report_ref -Binary|Out-Null}}
    if($state.schema_version -ceq '4.0.0'){foreach($event in $evidence.events){if($event.type -ceq 'artifact'){Read-CFReference $RunPath $event.artifact_ref|Out-Null}}}
    if($state.schema_version -ceq '4.0.0' -and -not (Test-CFV4TerminalState $state)){
        # Older V4 publishers could collapse case-distinct wait targets. Their
        # immutable review events still retain each unresolved human decision.
        $latestHuman=Get-CFMap
        foreach($event in $evidence.events){
            if($event.type -ceq 'phase_review' -and $event.judge -ceq 'human' -and $event.planning_epoch_id -eq $state.planning_epoch_id){$latestHuman[$event.target_id]=$event}
        }
        $unresolved=@($latestHuman.Values|Where-Object {$_.verdict -cne 'APPROVED'})
        $state.human_wait_targets=@(Get-CFUniqueSorted (@($state.human_wait_targets)+@($unresolved|ForEach-Object {$_.target_id})))
        if($unresolved.Count -gt 0 -and $state.status -ceq 'ACTIVE'){
            $state.status='HUMAN_WAIT';$state.structured_reason=@{reason='HUMAN_WAIT';evidence=$unresolved[0].receipt_id}
            if(-not $state.stop_source_digest){$state.stop_source_digest=(Read-CFReference $RunPath $unresolved[0].artifact_ref).source_digest}
        }
    }
    $pending=Read-CFPendingInterrupt $RunPath $state
    $ack=if($state.ContainsKey('acknowledged_interrupt_id')){$state.acknowledged_interrupt_id}else{$null}
    if($null -ne $pending -and $pending.interrupt_id -cne $ack -and -not (Test-CFV4TerminalState $state)){
        if($state.schema_version -ceq '4.0.0' -and -not $state.stop_source_digest){$state.stop_source_digest=$pending.observed_source_digest}
        $state.status='INTERRUPTED'
        $state.structured_reason=@{reason='INTERRUPT';evidence='NATIVE_PENDING_INTERRUPT';interrupt_id=$pending.interrupt_id;native_evidence=$pending.native_evidence}
    }
    return @{state=$state;evidence=$evidence;initial_snapshot=$initial;run_path=$RunPath;pending_interrupt=$pending;legacy_semantics=($state.schema_version -ceq '3.0.0')}
}
function Get-ControlFlowActiveRun {
    param([Parameter(Mandatory)][string]$RepoRoot,[Parameter(Mandatory)][string]$SessionId,[switch]$IgnoreManualFallback)
    $header=Resolve-CFActiveHeader $RepoRoot $SessionId
    if($null -eq $header -or ($IgnoreManualFallback -and $header.state.manual_fallback)){return $null}
    return Read-ControlFlowRun $header.state.binding.worktree_realpath $header.run_path $SessionId
}
function Get-CFRunSource([string]$RepoRoot,[string]$RunPath,$State) { Get-ControlFlowSourceDigest $RepoRoot $State.baseline_commit $RunPath $State.binding.session_id }
function Open-CFWriter([string]$RunPath,[string]$RepoRoot) {
    $identity=Get-CFIdentity $RepoRoot
    Get-CFRunLocation $RepoRoot $RunPath $identity|Out-Null
    $lockPath=[IO.Path]::Combine($RunPath,'writer.lock');Assert-CFNoLinks $lockPath
    return [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
}
function Update-ControlFlowRun {
    param([Parameter(Mandatory)][string]$RepoRoot,[Parameter(Mandatory)][string]$RunPath,[Parameter(Mandatory)]$Event,[Nullable[int]]$ExpectedRevision)
    if($Event -isnot [Collections.IDictionary]){$Event=$Event|ConvertTo-Json -Depth 40|ConvertFrom-Json -AsHashtable}
    $lock=Open-CFWriter $RunPath $RepoRoot
    try {
        $read=Read-ControlFlowRun $RepoRoot $RunPath;$s=$read.state;$e=$read.evidence
        $RepoRoot=$s.binding.worktree_realpath
        if($null -ne $ExpectedRevision -and $s.revision -ne $ExpectedRevision){throw 'REVISION_CONFLICT'}
        $eventCopy=$Event|ConvertTo-Json -Depth 40|ConvertFrom-Json -AsHashtable
        $eventCopy.recorded_at=[DateTime]::UtcNow.ToString('o')
        # A Plan Mode stop records a new pause. Preserve any earlier stop,
        # including a pending interrupt observed while acquiring the writer lock.
        if($Event.type -ceq 'stop' -and $Event.reason -ceq 'PLAN_MODE' -and $Event['evidence'] -and $s.status -cne 'ACTIVE'){return $read}
        if((Test-CFV4TerminalState $s) -and -not ($s.status -ceq 'COMPLETED' -and $Event.type -ceq 'stop' -and $Event.reason -ceq 'BLOCKED')){throw 'TERMINAL_RUN_IMMUTABLE'}
        if($s.schema_version -ceq '4.0.0'){Update-CFV4Event $RepoRoot $RunPath $read $Event $eventCopy}
        switch -CaseSensitive ($Event.type) {
            {$_ -in @('artifact','phase_review') -or $_ -ceq 'repair_attempt'} {if($s.schema_version -cne '4.0.0'){throw 'UNSUPPORTED_EVENT'}}
            {$_ -in @('preflight','review','coverage')} {
                if($s.status -ne 'ACTIVE'){throw 'RUN_NOT_ACTIVE'}
                $c=Read-ControlFlowContract $s.contract_path;$source=Get-CFRunSource $RepoRoot $RunPath $s
                if($s.schema_version -ceq '4.0.0' -and $Event.type -ceq 'preflight'){
                    # Publish only the contract and source observed by V4 preflight.
                    if($c.digest -cne $s.preflight_digest -or $source.digest -cne $s.last_observed_source_digest){throw 'PREFLIGHT_OBSERVATION_CHANGED'}
                    $baselineReasons=@(Get-CFV4BaselineInputReasons $read $c.contract.checks $source)
                    if($baselineReasons.Count -gt 0){throw ($baselineReasons -join ',')}
                }
                $eventCopy.contract_digest=$c.digest;$eventCopy.source_digest=$source.digest
                if($Event.type -in @('preflight','review')){if($Event.status -cne 'APPROVED'){throw 'APPROVAL_REQUIRED'}}
                else {
                    if($Event.criterion_id -cnotin @($c.contract.criteria.id)){throw 'INVALID_CRITERION_REFERENCE'}
                    if(-not $Event.ContainsKey('check_ids') -or @($Event.check_ids).Count -eq 0){throw 'CAPTURE_COVERAGE_REQUIRED'}
                    foreach($id in $Event.check_ids){if($id -cnotin @($c.contract.checks.id)){throw 'INVALID_CHECK_REFERENCE'}}
                }
            }
            'blocker' {if(-not $Event.id -or $Event.status -cnotin @('OPEN','RESOLVED') -or -not $Event.text){throw 'INVALID_BLOCKER_EVENT'}}
            'stop' {
                if($Event.reason -cnotin @('CLARIFICATION','PERMISSION_DENIED','CANCEL','PLAN_MODE','BLOCKED','INTERRUPT','HUMAN_WAIT') -or -not $Event.evidence){throw 'INVALID_STOP_REASON'}
                $s.status=switch($Event.reason){'CANCEL'{'CANCELLED'};'INTERRUPT'{'INTERRUPTED'};default{$Event.reason}}
                $s.structured_reason=$eventCopy
            }
            'resume' {
                if(-not $Event.ContainsKey('user_decision_ref') -or [string]::IsNullOrWhiteSpace($Event.user_decision_ref)){throw 'EXPLICIT_USER_DECISION_REQUIRED'}
                if($s.status -eq 'COMPLETED'){throw 'COMPLETED_RUN_IMMUTABLE'}
                if($null -ne $read.pending_interrupt){$s.acknowledged_interrupt_id=$read.pending_interrupt.interrupt_id}
                $s.status='ACTIVE';$s.structured_reason=$null;$s.continuations=@{total=0;signature='';repeated=0}
            }
            'continuation' {
                if($s.status -ne 'ACTIVE' -or -not $Event.signature){throw 'INVALID_CONTINUATION'}
                $s.continuations.total++;$s.continuations.repeated=if($s.continuations.signature -ceq $Event.signature){$s.continuations.repeated+1}else{1};$s.continuations.signature=$Event.signature
                if($s.continuations.total -ge 6 -or $s.continuations.repeated -ge 3){$s.status='BLOCKED';$s.structured_reason=@{reason='BLOCKED';evidence='CONTINUATION_LIMIT';signature=$Event.signature}}
            }
            'complete' {
                $sha=if($Event.ContainsKey('commit_sha')){$Event.commit_sha}else{''}
                $gate=Test-ControlFlowGate $RepoRoot $RunPath 'Completion' -CommitSha $sha
                if($gate.status -ne 'PASS'){throw ('COMPLETION_GATE_REJECTED: '+($gate.reasons -join ','))}
                $publishSource=Get-CFRunSource $RepoRoot $RunPath $s
                $publishContract=Read-ControlFlowContract $s.contract_path
                if($publishSource.digest -cne $gate.source_digest -or $publishContract.digest -cne $gate.contract_hash){throw 'COMPLETION_OBSERVATION_CHANGED'}
                foreach($id in $gate.input_digests.Keys){
                    $definition=@($publishContract.contract.checks|Where-Object {$_.id -ceq $id})[0]
                    if((Get-CFCheckInputDigest $RepoRoot $definition) -cne $gate.input_digests[$id]){throw ('COMPLETION_INPUT_CHANGED:'+$id)}
                }
                $pending=Read-CFPendingInterrupt $RunPath $s
                $ack=if($s.ContainsKey('acknowledged_interrupt_id')){$s.acknowledged_interrupt_id}else{$null}
                if($null -ne $pending -and $pending.interrupt_id -cne $ack){throw 'COMPLETION_INTERRUPT_PENDING'}
                $s.status='COMPLETED';if($s.schema_version -ceq '4.0.0'){$s.lifecycle_closed=$true};$eventCopy.gate=$gate
            }
            default {throw 'UNSUPPORTED_EVENT'}
        }
        # Every persisted lawful stop pins its first source boundary, including
        # implicit continuation/correction limits that do not emit a stop event.
        if($s.schema_version -ceq '4.0.0' -and $s.status -in @('CLARIFICATION','PERMISSION_DENIED','CANCELLED','PLAN_MODE','BLOCKED','INTERRUPTED','HUMAN_WAIT') -and -not $s.stop_source_digest){$s.stop_source_digest=$s.last_observed_source_digest}
        $e.events=@($e.events)+@($eventCopy);$s.revision++;Publish-CFState $RunPath $s $e
        return Read-ControlFlowRun $RepoRoot $RunPath
    }finally{$lock.Dispose()}
}
