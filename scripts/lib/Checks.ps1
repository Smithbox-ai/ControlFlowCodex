function Get-CFV4ProtectedPathRecords([string]$RepoRoot,[string[]]$Paths) {
    $index=Invoke-CFGit $RepoRoot (@('--literal-pathspecs','ls-files','--stage','-z','--')+$Paths)
    $head=Invoke-CFGit $RepoRoot (@('--literal-pathspecs','ls-tree','-rz','--full-tree','HEAD','--')+$Paths)
    [ordered]@{
        index=@(Get-CFSorted @(Get-CFNul $index))
        head=@(Get-CFSorted @(Get-CFNul $head))
    }
}
function Get-CFV4BaselineInputReasons($Read,$Checks,$Source,$InputDigests=$null) {
    $protected=@($Checks|Where-Object {$_.ContainsKey('baseline_inputs')})
    if($protected.Count -eq 0){return}
    $root=$Read.state.binding.worktree_realpath
    $baseline=Get-CFTree $root $Read.state.baseline_commit
    $initial=$Read.initial_snapshot
    $initialIndex=Get-CFEntriesMap $initial.index
    $initialWorking=Get-CFEntriesMap $initial.working
    $initialSource=Get-CFEntriesMap $initial.source.entries
    $currentSource=Get-CFEntriesMap $Source.entries
    $reasons=[Collections.Generic.List[string]]::new()
    foreach($check in $protected){
        $observations=Get-CFV4ProtectedPathRecords $root $check.baseline_inputs
        $indexRecords=[Collections.Generic.HashSet[string]]::new([string[]]$observations.index,[StringComparer]::Ordinal)
        $headRecords=[Collections.Generic.HashSet[string]]::new([string[]]$observations.head,[StringComparer]::Ordinal)
        $previousCount=$reasons.Count
        foreach($path in $check.baseline_inputs){
            if(-not $baseline.ContainsKey($path) -or $baseline[$path].mode -cnotin @('100644','100755')){
                $reasons.Add("BASELINE_INPUT_NOT_TRACKED_REGULAR_FILE: $path");continue
            }
            $expected=$baseline[$path]
            if(-not $initialIndex.ContainsKey($path) -or -not $initialSource.ContainsKey($path) -or -not $initialWorking.ContainsKey($path)){
                $reasons.Add("BASELINE_INPUT_NOT_CLEAN: $path");continue
            }
            $startIndex=$initialIndex[$path];$startFile=$initialSource[$path]
            if($startIndex.oid -cne $expected.oid -or $startIndex.mode -cne $expected.mode -or
               $startFile.mode -cne $expected.mode -or $path -cin $initial.dirty_paths -or
               (Get-CFEntryIdentity $initialWorking[$path]) -cne (Get-CFEntryIdentity $startFile)){
                $reasons.Add("BASELINE_INPUT_NOT_CLEAN: $path");continue
            }
            $indexRecord="$($expected.mode) $($expected.oid) 0`t$path"
            $headRecord="$($expected.mode) blob $($expected.oid)`t$path"
            if(-not $indexRecords.Contains($indexRecord) -or -not $headRecords.Contains($headRecord) -or
               (Get-CFEntryIdentity $currentSource[$path]) -cne (Get-CFEntryIdentity $startFile)){
                $reasons.Add("BASELINE_INPUT_CHANGED: $path");continue
            }
            try{Assert-CFNoLinks ([IO.Path]::Combine($root,$path))}catch{$reasons.Add("BASELINE_INPUT_CHANGED: $path")}
        }
        if($reasons.Count -eq $previousCount -and $null -ne $InputDigests -and -not $InputDigests.ContainsKey($check.id)){
            $InputDigests[$check.id]=Get-CFCheckInputDigest $root $check -ObservedProtectedPaths $observations
        }
    }
    Get-CFUniqueSorted $reasons
}
function Test-CFV4Capture($Read,$ContractRead,$Source,[string]$CheckId,[switch]$RequireReport,$InputDigests=$null) {
    $defs=@($ContractRead.contract.checks|Where-Object {$_.id -ceq $CheckId});if($defs.Count -ne 1){return $false};$def=$defs[0]
    $captures=@($Read.evidence.checks|Where-Object {$_.check_id -ceq $CheckId});if($captures.Count -eq 0){return $false};$capture=$captures[-1]
    if($capture.status -cne 'PASS' -or $capture.exit_code -ne 0 -or $capture.timed_out -or $capture.process_incomplete -or $capture.contract_digest -cne $ContractRead.digest -or $capture.command_digest -cne (Get-CFJsonHash $def) -or $capture.source_before -cne $Source.digest -or $capture.source_after -cne $Source.digest){return $false}
    if($RequireReport -or $def.ContainsKey('report')){if(-not $capture.ContainsKey('quality') -or $capture.quality.status -cne 'PASS' -or -not $capture.quality.ContainsKey('raw_report_ref')){return $false}}
    if(-not (Test-CFV4MutationScope $def $capture)){return $false}
    if(Test-CFCheckHasInputs $def){
        $inputDigest=if($null -ne $InputDigests -and $InputDigests.ContainsKey($CheckId)){$InputDigests[$CheckId]}else{Get-CFCheckInputDigest $Read.state.binding.worktree_realpath $def}
        if(-not $capture.ContainsKey('input_before') -or -not $capture.ContainsKey('input_after') -or $capture.input_before -cne $inputDigest -or $capture.input_after -cne $inputDigest){return $false}
        if($null -ne $InputDigests){$InputDigests[$CheckId]=$inputDigest}
    }
    return $true
}
function Get-CFCheckReportPath([string]$RepoRoot,$Check) {
    $path=$Check.report.path
    if([IO.Path]::IsPathRooted($path) -or $path.Contains('\') -or $path -match '[:*?]' -or @($path.Split('/')|Where-Object {$_ -in @('','.','..')}).Count -gt 0){throw 'INVALID_REPORT_PATH'}
    $full=[IO.Path]::GetFullPath([IO.Path]::Combine($RepoRoot,$path));Assert-CFNoLinks $full;return $full
}
function Test-CFCheckHasInputs($Check) {
    return $Check.ContainsKey('inputs') -or $Check.ContainsKey('baseline_inputs') -or ($Check.ContainsKey('report') -and $Check.report.format -ceq 'stryker-json')
}
function Get-CFCheckInputPaths($Check) {
    $paths=Get-CFMap
    if($Check.ContainsKey('inputs')){foreach($path in $Check.inputs){$paths[$path]=$true}}
    if($Check.ContainsKey('baseline_inputs')){foreach($path in $Check.baseline_inputs){$paths[$path]=$true}}
    if($Check.ContainsKey('report') -and $Check.report.format -ceq 'stryker-json'){
        if(-not $Check.report.ContainsKey('scope') -or @($Check.report.scope).Count -eq 0){throw 'MUTATION_SCOPE_REQUIRED'}
        foreach($path in $Check.report.scope){
            if($path -isnot [string] -or [string]::IsNullOrWhiteSpace($path) -or [IO.Path]::IsPathRooted($path) -or $path -match '[\\:*?\[\]\x00-\x1f]' -or @($path.Split('/')|Where-Object {$_ -in @('','.','..')}).Count -gt 0){throw "MUTATION_SCOPE_INVALID:$path"}
            $paths[$path]=$true
        }
    }
    return Get-CFSorted $paths.Keys
}
function Get-CFCheckInputDigest([string]$RepoRoot,$Check,$ObservedProtectedPaths=$null) {
    $RepoRoot=(Get-CFIdentity $RepoRoot).worktree_realpath
    $entries=@(foreach($path in (Get-CFCheckInputPaths $Check)){
        $full=[IO.Path]::GetFullPath([IO.Path]::Combine($RepoRoot,$path))
        Assert-CFNoLinks $full
        $missing=$false
        try{$attributes=[IO.File]::GetAttributes($full)}catch [IO.FileNotFoundException]{$missing=$true}catch [IO.DirectoryNotFoundException]{$missing=$true}
        if(-not $missing -and ($attributes -band [IO.FileAttributes]::ReparsePoint)){throw "CHECK_INPUT_LINK_FORBIDDEN: $path"}
        if(-not $missing -and ($attributes -band [IO.FileAttributes]::Directory)){throw "CHECK_INPUT_NOT_FILE: $path"}
        if(-not $missing){
            [ordered]@{path=$path;state='file';hash=(Get-CFHash ([IO.File]::ReadAllBytes($full)))}
        }else{
            [ordered]@{path=$path;state='missing';hash=''}
        }
    })
    if($Check.ContainsKey('baseline_inputs')){
        if($null -eq $ObservedProtectedPaths){$ObservedProtectedPaths=Get-CFV4ProtectedPathRecords $RepoRoot $Check.baseline_inputs}
        return Get-CFJsonHash ([ordered]@{files=$entries;baseline_paths=$ObservedProtectedPaths})
    }
    return Get-CFJsonHash $entries
}
function Capture-ControlFlowCheck {
    param([Parameter(Mandatory)][string]$RepoRoot,[Parameter(Mandatory)][string]$RunPath,[Parameter(Mandatory)][string]$CheckId)
    $RepoRoot=(Get-CFIdentity $RepoRoot).worktree_realpath
    $lock=Open-CFWriter $RunPath $RepoRoot
    try {
        $read=Read-ControlFlowRun $RepoRoot $RunPath;$state=$read.state
        if($state.status -ne 'ACTIVE'){throw 'RUN_NOT_ACTIVE'}
        $c=Read-ControlFlowContract $state.contract_path;if($state.schema_version -ceq '4.0.0'){Assert-CFV4Execution $read $c}
        $check=@($c.contract.checks|Where-Object {$_.id -ceq $CheckId})
        if($check.Count -ne 1){throw 'UNKNOWN_CHECK'};$check=$check[0]
        $cwd=[IO.Path]::GetFullPath((Join-Path $RepoRoot $check.working_directory));$rel=[IO.Path]::GetRelativePath($RepoRoot,$cwd)
        if([IO.Path]::IsPathRooted($rel) -or $rel -eq '..' -or $rel.StartsWith('../') -or $rel.StartsWith('..\')){throw 'CHECK_CWD_OUTSIDE_REPOSITORY'}
        Assert-CFNoLinks $cwd
        $before=Get-CFRunSource $RepoRoot $RunPath $state
        $inputBefore=$null
        if($check.ContainsKey('baseline_inputs')){
            $inputDigests=Get-CFMap
            $baselineReasons=@(Get-CFV4BaselineInputReasons $read @($check) $before $inputDigests)
            if($baselineReasons.Count -gt 0){throw ($baselineReasons -join ',')}
            $inputBefore=$inputDigests[$CheckId]
        }elseif(Test-CFCheckHasInputs $check){$inputBefore=Get-CFCheckInputDigest $RepoRoot $check}
        $reportPath=$null;$reportStamp=$null;if($check.ContainsKey('report')){$reportPath=Get-CFCheckReportPath $RepoRoot $check;if([IO.File]::Exists($reportPath)){$reportStamp=[IO.File]::GetLastWriteTimeUtc($reportPath).Ticks}}
        $timeout=if($check.ContainsKey('timeout_seconds')){[int]$check.timeout_seconds}else{120}
        $command='& { '+$check.command+"`n"+' }; if (-not $?) { exit 1 }; if ($null -ne $LASTEXITCODE) { exit $LASTEXITCODE }'
        $outputLimit=if($state.schema_version -ceq '4.0.0'){33554432}else{0}
        $result=Invoke-CFProcess (Join-Path $PSHOME $(if($IsWindows){'pwsh.exe'}else{'pwsh'})) @('-NoProfile','-NonInteractive','-Command',$command) $cwd @{} $timeout $true -OutputLimitBytes $outputLimit
        $after=Get-CFRunSource $RepoRoot $RunPath $state;$afterContract=Read-ControlFlowContract $state.contract_path
        $inputAfter=if(Test-CFCheckHasInputs $check){Get-CFCheckInputDigest $RepoRoot $check}else{$null}
        $status=if($result.output_limit_exceeded){'FAIL'}
            elseif($result.timed_out){'TIMEOUT'}
            elseif($result.process_incomplete){'FAIL'}
            elseif($before.digest -cne $after.digest -or $c.digest -cne $afterContract.digest -or $inputBefore -cne $inputAfter){'STALE'}
            elseif($result.exit_code -ne 0){'FAIL'}
            else{'PASS'}
        $capture=@{
            capture_id=[guid]::NewGuid().ToString('N')
            check_id=$CheckId
            status=$status
            exit_code=$result.exit_code
            timed_out=$result.timed_out
            command=$check.command
            working_directory=$check.working_directory
            command_digest=(Get-CFJsonHash $check)
            contract_digest=$c.digest
            source_before=$before.digest
            source_after=$after.digest
            recorded_at=[DateTime]::UtcNow.ToString('o')
            stdout_ref=(Write-CFImmutable $RunPath 'output' $result.stdout 'stdout.bin')
            stderr_ref=(Write-CFImmutable $RunPath 'output' $result.stderr 'stderr.bin')
        }
        $capture.process_incomplete=$result.process_incomplete
        if($state.schema_version -ceq '4.0.0'){
            $capture.planning_epoch_id=$state.planning_epoch_id
            foreach($key in @('output_limit_bytes','output_limit_exceeded','stdout_observed_bytes','stderr_observed_bytes')){$capture[$key]=$result[$key]}
            if($result.output_limit_exceeded){$capture.error='OUTPUT_LIMIT_EXCEEDED'}
        }
        if($state.schema_version -ceq '4.0.0'){$state.last_observed_source_digest=$after.digest}
        if($check.ContainsKey('report')){
            $min=if($check.report.ContainsKey('minimum_tests')){[int]$check.report.minimum_tests}else{1}
            $score=if($check.report.ContainsKey('minimum_score')){[double]$check.report.minimum_score}else{$null}
            $snapshot=Read-CFQualityReportSnapshot $reportPath
            $options=@{
                Format=$check.report.format; MinimumTests=$min; MinimumScore=$score
                RepoRoot=$RepoRoot; Scope=$check.report.scope; WorkingDirectory=$check.working_directory
            }
            $quality=ConvertFrom-CFQualitySnapshot $snapshot $options
            $quality.report_bytes=$snapshot.length
            foreach($key in @('tool','version','scope','config','baseline','exclusions')){$quality[$key]=$check.report[$key]}
            if($snapshot.exists -and -not $snapshot.error){
                $quality.raw_report_ref=Write-CFImmutable $RunPath 'output' $snapshot.bytes 'stdout.bin'
                if($null -ne $reportStamp -and $snapshot.stamp -le $reportStamp){$quality.status='NOT_RUN';$quality.error='REPORT_NOT_REWRITTEN'}
            }
            $capture.quality=$quality
            if($capture.status -ceq 'PASS' -and $quality.status -cne 'PASS'){$capture.status='FAIL'}
        }
        if(Test-CFCheckHasInputs $check){$capture.input_before=$inputBefore;$capture.input_after=$inputAfter}
        $read.evidence.checks=@($read.evidence.checks)+@($capture);$state.revision++;Publish-CFState $RunPath $state $read.evidence
        return $capture
    }finally{$lock.Dispose()}
}
