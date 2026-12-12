function Assert-CFMutationReportScope($Report,[string]$RepoRoot,[string[]]$Scope,[string]$WorkingDirectory) {
    if($null -eq $Scope -or @($Scope).Count -eq 0){throw 'MUTATION_SCOPE_REQUIRED'}
    $RepoRoot=Get-CFFullPath $RepoRoot
    $comparison=if($IsWindows){[StringComparison]::OrdinalIgnoreCase}else{[StringComparison]::Ordinal}
    $comparer=if($IsWindows){[StringComparer]::OrdinalIgnoreCase}else{[StringComparer]::Ordinal}
    $expected=[Collections.Generic.Dictionary[string,string]]::new($comparer)
    foreach($path in $Scope){
        if([string]::IsNullOrWhiteSpace($path) -or [IO.Path]::IsPathRooted($path) -or $path -match '[\\:*?\[\]\x00-\x1f]' -or @($path.Split('/')|Where-Object {$_ -in @('','.','..')}).Count -gt 0){throw "MUTATION_SCOPE_INVALID:$path"}
        if($expected.ContainsKey($path)){throw "MUTATION_SCOPE_INVALID:$path"}
        $expected.Add($path,$path)
    }
    $projectRoot=[IO.Path]::GetFullPath([IO.Path]::Combine($RepoRoot,$WorkingDirectory))
    if($Report.ContainsKey('projectRoot')){
        if($Report.projectRoot -isnot [string] -or [string]::IsNullOrWhiteSpace($Report.projectRoot)){throw 'MUTATION_PROJECT_ROOT_INVALID'}
        $projectRoot=[IO.Path]::GetFullPath([IO.Path]::Combine($projectRoot,$Report.projectRoot))
    }
    $relativeRoot=[IO.Path]::GetRelativePath($RepoRoot,$projectRoot)
    if([IO.Path]::IsPathRooted($relativeRoot) -or $relativeRoot -eq '..' -or $relativeRoot.StartsWith('..'+[IO.Path]::DirectorySeparatorChar,$comparison)){throw 'MUTATION_PROJECT_ROOT_INVALID'}
    Assert-CFNoLinks $projectRoot
    $observed=[Collections.Generic.HashSet[string]]::new($comparer)
    foreach($key in $Report.files.Keys){
        if([string]::IsNullOrWhiteSpace($key) -or [IO.Path]::IsPathRooted($key) -or $key -match '[\\:*?\[\]\x00-\x1f]' -or @($key.Split('/')|Where-Object {$_ -in @('','.','..')}).Count -gt 0){throw "MUTATION_REPORT_PATH_INVALID:$key"}
        $full=[IO.Path]::GetFullPath([IO.Path]::Combine($projectRoot,$key))
        $relative=[IO.Path]::GetRelativePath($RepoRoot,$full).Replace([IO.Path]::DirectorySeparatorChar,'/')
        if(-not $expected.ContainsKey($relative)){throw "MUTATION_REPORT_OUTSIDE_SCOPE:$relative"}
        if(-not $observed.Add($relative)){throw "MUTATION_REPORT_DUPLICATE_FILE:$relative"}
        Assert-CFNoLinks $full
        if(-not [IO.File]::Exists($full)){throw "MUTATION_REPORT_SOURCE_MISSING:$relative"}
        $file=$Report.files[$key]
        if($file -isnot [Collections.IDictionary] -or -not $file.ContainsKey('source') -or $file.source -isnot [string]){throw "MUTATION_REPORT_SOURCE_MISSING:$relative"}
        # Preserve line endings and all text; only the encoding BOM is not source.
        $source=[IO.File]::ReadAllText($full,$script:Utf8)
        if($source -cne $file.source.TrimStart([char]0xfeff)){throw "MUTATION_REPORT_SOURCE_MISMATCH:$relative"}
    }
    foreach($path in $Scope){if(-not $observed.Contains($path)){throw "MUTATION_REPORT_SCOPE_MISSING:$path"}}
    return @($Scope)
}
function Read-CFQualityReportSnapshot([string]$Path) {
    $snapshot=@{exists=$false;bytes=[byte[]]@();length=$null;observed_bytes=0L;stamp=$null;error=$null}
    $stream=$null;$memory=$null
    try{
        $Path=Get-CFFullPath $Path;Assert-CFNoLinks $Path
        try{$stream=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)}
        catch [IO.FileNotFoundException]{return $snapshot}
        catch [IO.DirectoryNotFoundException]{return $snapshot}
        $snapshot.exists=$true;$snapshot.length=$stream.Length
        $snapshot.stamp=[IO.File]::GetLastWriteTimeUtc($stream.SafeFileHandle).Ticks
        if($snapshot.length -gt 33554432){$snapshot.error='REPORT_TOO_LARGE';return $snapshot}
        $memory=[IO.MemoryStream]::new();$buffer=[byte[]]::new(81920)
        while($snapshot.observed_bytes -le 33554432){
            $n=$stream.Read($buffer,0,[int][Math]::Min($buffer.Length,33554433-$snapshot.observed_bytes))
            if($n -eq 0){break}
            $snapshot.observed_bytes+=$n
            if($snapshot.observed_bytes -gt 33554432){$snapshot.error='REPORT_TOO_LARGE';return $snapshot}
            # Avoid MemoryStream's geometric growth allocating beyond the limit.
            $needed=[int]$memory.Length+$n
            if($memory.Capacity -lt $needed){$memory.Capacity=[int][Math]::Min(33554432,[Math]::Max($needed,[Math]::Max(4096,[long]$memory.Capacity*2)))}
            $memory.Write($buffer,0,$n)
        }
        $snapshot.bytes=$memory.ToArray()
    }catch{$snapshot.error=$_.Exception.Message}
    finally{if($stream){$stream.Dispose()};if($memory){$memory.Dispose()}}
    return $snapshot
}
function Read-ControlFlowQualityReport {
    param([string]$Path,[string]$Format,[ValidateRange(1,2147483647)][int]$MinimumTests=1,[Nullable[double]]$MinimumScore,[string]$RepoRoot,[string[]]$Scope,[string]$WorkingDirectory='.')
    if($null -ne $MinimumScore -and ($MinimumScore -lt 0 -or $MinimumScore -gt 100 -or [double]::IsNaN($MinimumScore))){throw 'INVALID_MINIMUM_SCORE'}
    if($Format -cnotin @('junit','nunit3','stryker-json')){return Read-CFQualityReportBytes -Bytes @() -Format $Format}
    $snapshot=Read-CFQualityReportSnapshot $Path
    $options=@{
        Format=$Format; MinimumTests=$MinimumTests; MinimumScore=$MinimumScore
        RepoRoot=$RepoRoot; Scope=$Scope; WorkingDirectory=$WorkingDirectory
    }
    return ConvertFrom-CFQualitySnapshot $snapshot $options
}
function ConvertFrom-CFQualitySnapshot($Snapshot,[hashtable]$Options) {
    # Use the same bytes for evaluation and archival, even if the file changes.
    $quality=Read-CFQualityReportBytes -Bytes $Snapshot.bytes @Options
    if($Snapshot.error){
        $quality.status='ERROR'
        $quality.error=$Snapshot.error
    }elseif(-not $Snapshot.exists){
        $quality.status='NOT_RUN'
        $quality.Remove('error')
    }
    return $quality
}
function Read-CFQualityReportBytes {
    param([byte[]]$Bytes,[string]$Format,[ValidateRange(1,2147483647)][int]$MinimumTests=1,[Nullable[double]]$MinimumScore,[string]$RepoRoot,[string[]]$Scope,[string]$WorkingDirectory='.')
    if($null -ne $MinimumScore -and ($MinimumScore -lt 0 -or $MinimumScore -gt 100 -or [double]::IsNaN($MinimumScore))){throw 'INVALID_MINIMUM_SCORE'}
    $q=@{status='ERROR';format=$Format;executed_tests=$null;assertion_count=$null;mutation_score=$null;counts=@{};limitations=@()}
    if($Format -cnotin @('junit','nunit3','stryker-json')){$q.status='UNSUPPORTED';return $q}
    try{
        if($Bytes.Length -gt 33554432){throw 'REPORT_TOO_LARGE'}
        if($Format -ceq 'stryker-json'){
            $q.scope_verified=$false;$q.acceptance_status='NOT_EVALUATED';$q.minimum_score=$MinimumScore
            $memory=[IO.MemoryStream]::new($Bytes,$false);$textReader=[IO.StreamReader]::new($memory,$script:Utf8,$true)
            try{$text=$textReader.ReadToEnd()}finally{$textReader.Dispose();$memory.Dispose()}
            $report=ConvertFrom-Json -InputObject $text -AsHashtable -Depth 80
            if($report -isnot [Collections.IDictionary] -or -not $report.ContainsKey('schemaVersion') -or -not $report.ContainsKey('files') -or $report.files -isnot [Collections.IDictionary]){throw 'INVALID_MUTATION_REPORT'}
            if($report.schemaVersion -isnot [string] -or $report.schemaVersion -cnotmatch '\A[12](\.(0|[1-9][0-9]*)){0,2}\z'){throw 'UNSUPPORTED_MUTATION_REPORT_VERSION'}
            if($RepoRoot){
                $q.verified_scope=@(Assert-CFMutationReportScope $report $RepoRoot $Scope $WorkingDirectory)
                $q.scope_verified=$true
            }elseif($null -ne $Scope -and @($Scope).Count -gt 0){throw 'MUTATION_REPOSITORY_REQUIRED'}
            $counts=@{};$count=0
            foreach($f in $report.files.Values){
                if($f -isnot [Collections.IDictionary] -or -not $f.ContainsKey('mutants') -or $f.mutants -isnot [array]){throw 'INVALID_MUTATION_REPORT'}
                $seen=Get-CFMap
                foreach($m in $f.mutants){
                    if($seen.ContainsKey($m.id)){throw 'DUPLICATE_MUTANT'};$seen[$m.id]=$true
                    if($m.status -cnotin @('Killed','Timeout','Survived','NoCoverage','CompileError','RuntimeError','Ignored','Pending')){throw 'UNKNOWN_MUTANT_STATUS'}
                    if(-not $counts.ContainsKey($m.status)){$counts[$m.status]=0};$counts[$m.status]++;$count++
                }
            }
            $q.counts=$counts
            if($count -eq 0){$q.status='FAIL';return $q}
            if($counts.ContainsKey('Pending')){$q.status='NOT_RUN';return $q}
            $detected=0;$undetected=0
            foreach($name in @('Killed','Timeout')){if($counts.ContainsKey($name)){$detected+=$counts[$name]}}
            foreach($name in @('Survived','NoCoverage')){if($counts.ContainsKey($name)){$undetected+=$counts[$name]}}
            if(($detected+$undetected) -eq 0){$q.status='FAIL';return $q}
            $q.mutation_score=100.0*$detected/($detected+$undetected)
            $q.status=if($null -ne $MinimumScore -and $q.mutation_score -lt $MinimumScore){'FAIL'}else{'PASS'}
            $q.acceptance_status=if($null -eq $MinimumScore){'UNCONFIGURED'}else{$q.status}
            $q.limitations=@('Stryker JSON report ingestion only; no language-tool capability inferred.','PASS records a completed report and configured threshold, not full correctness.','UNCONFIGURED acceptance is measurement only; source/scope consistency does not authenticate tool execution.')
            return $q
        }
        $settings=[Xml.XmlReaderSettings]::new();$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null
        $memory=[IO.MemoryStream]::new($Bytes,$false);$reader=$null
        try{$reader=[Xml.XmlReader]::Create($memory,$settings);$doc=[Xml.XmlDocument]::new();$doc.XmlResolver=$null;$doc.Load($reader)}finally{if($reader){$reader.Dispose()};$memory.Dispose()}
        $root=$doc.DocumentElement
        function CountAttr($Node,[string]$Name){$n=0;if(-not [int]::TryParse($Node.GetAttribute($Name),[ref]$n) -or $n -lt 0){throw 'INVALID_REPORT_COUNT'};return $n}
        if($Format -ceq 'junit'){
            # XML attributes/children such as name shadow CLR properties in PowerShell.
            if($root.get_Name() -cne 'testsuite' -or $root.SelectSingleNode(".//*[local-name()='testsuite' or local-name()='testsuites']")){throw 'UNSUPPORTED_JUNIT_SHAPE'}
            $cases=@($root.SelectNodes('./testcase'))
            if($cases.Count -ne $root.SelectNodes(".//*[local-name()='testcase']").Count){throw 'UNSUPPORTED_JUNIT_SHAPE'}
            $total=CountAttr $root tests;$fail=CountAttr $root failures;$errors=CountAttr $root errors;$skipped=CountAttr $root skipped
            if($root.HasAttribute('disabled') -and (CountAttr $root disabled) -gt 0){throw 'UNSUPPORTED_JUNIT_DISABLED'}
            foreach($case in $cases){
                if($case.HasAttribute('status') -and $case.GetAttribute('status') -cne 'run'){throw 'UNSUPPORTED_JUNIT_STATUS'}
                if($case.HasAttribute('result')){
                    $result=$case.GetAttribute('result')
                    if($result -cnotin @('completed','skipped')){throw 'UNSUPPORTED_JUNIT_RESULT'}
                    if(($result -ceq 'skipped') -ne ($case.SelectNodes('./skipped').Count -gt 0)){throw 'INCOMPLETE_REPORT'}
                }
            }
            if($total -ne $cases.Count -or $fail -ne @($root.SelectNodes('./testcase/failure')).Count -or $errors -ne @($root.SelectNodes('./testcase/error')).Count -or $skipped -ne @($root.SelectNodes('./testcase/skipped')).Count -or ($fail+$errors+$skipped) -gt $total){throw 'INCOMPLETE_REPORT'}
            $q.executed_tests=$total-$skipped;$q.status=if($q.executed_tests -lt $MinimumTests -or ($fail+$errors) -gt 0){'FAIL'}else{'PASS'}
            $q.counts=@{total=$total;failed=$fail;errors=$errors;skipped=$skipped}
            $q.limitations=@('JUnit test cases do not prove assertion count or semantic adequacy.')
        }else{
            if($root.get_Name() -cne 'test-run'){throw 'UNSUPPORTED_NUNIT_SHAPE'}
            $cases=@($root.SelectNodes('.//test-case'));$total=CountAttr $root total;$passed=CountAttr $root passed;$failed=CountAttr $root failed;$skipped=CountAttr $root skipped;$inc=CountAttr $root inconclusive;$asserts=CountAttr $root asserts
            if($total -ne $cases.Count -or $total -ne ($passed+$failed+$skipped+$inc)){throw 'INCOMPLETE_REPORT'}
            foreach($pair in @(@('Passed',$passed),@('Failed',$failed),@('Skipped',$skipped),@('Inconclusive',$inc))){if(@($cases|Where-Object {$_.GetAttribute('result') -ceq $pair[0]}).Count -ne $pair[1]){throw 'INCOMPLETE_REPORT'}}
            $q.executed_tests=$passed+$failed;$q.assertion_count=$asserts;$q.counts=@{total=$total;passed=$passed;failed=$failed;skipped=$skipped;inconclusive=$inc}
            $q.status=if($q.executed_tests -ge $MinimumTests -and $asserts -gt 0 -and $failed -eq 0 -and $inc -eq 0 -and $root.GetAttribute('result') -ceq 'Passed'){'PASS'}else{'FAIL'}
        }
    }catch{$q.status='ERROR';$q.error=$_.Exception.Message}
    return $q
}
