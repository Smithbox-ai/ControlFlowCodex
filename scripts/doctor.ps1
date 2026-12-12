param([Parameter(Mandatory)][string]$RepoRoot,[switch]$Json)
$ErrorActionPreference='Stop'
$core=Import-Module "$PSScriptRoot/ControlFlow.Core.psm1" -Force -DisableNameChecking -PassThru
$report=[ordered]@{
    runtime=@{status='OK';detail="PowerShell $($PSVersionTable.PSVersion)"}
    package=@{status='PRESENT';activation='UNKNOWN';callback='NOT_RUN';fallback='UNKNOWN';detail='ControlFlow scripts are present at this location. This does not prove host installation or activation.'}
    repository=@{status='ERROR';detail='Repository not verified.'}
    storage=@{status='NOT_RUN';detail='Storage configuration not checked.'}
    hooks=@{status='UNKNOWN';detail='Host enablement, trust and callbacks cannot be determined here. Review docs/hooks.md and use manual fallback until verified.'}
}
try {
    $identity=& $core {param($Root) Get-CFIdentity $Root} $RepoRoot
    $report.repository=@{status='OK';detail=$identity.worktree_realpath}
    $paths=& $core {param($Root,$Binding) Get-CFStorageContext $Root -Identity $Binding} $RepoRoot $identity
    $report.storage=@{status='CONFIGURED_UNVERIFIED';detail="Validated path: $($paths.root). No write test was performed."}
} catch {
    $message=$_.Exception.Message
    if($report.repository.status -ne 'OK' -or $message -cmatch '^(?:GIT_|UNTRUSTED_GIT_)'){
        # Keep Git's raw stderr and any suggested configuration changes out of the report.
        $code=if($message -cmatch '^((?:GIT_|UNTRUSTED_GIT_)[A-Z_]+)\b'){$Matches[1]}else{'REPOSITORY_UNVERIFIED'}
        $hint=if($message -match 'dubious ownership'){'Check the repository owner and the current operating system account.'}
              else{'Check the worktree path and Git availability.'}
        $report.repository=@{status='ERROR';detail="$code. $hint"}
    } else {
        $report.storage=@{status='ERROR';detail=$message}
    }
}
$report.storage.write='NOT_RUN'
if($Json){$report|ConvertTo-Json -Depth 10}
else {
    foreach($name in @('runtime','package','repository','storage','hooks')) {
        $item=$report[$name]; Write-Output ("{0}: {1} - {2}" -f $name.ToUpperInvariant(),$item.status,$item.detail)
    }
    Write-Output "PACKAGE.ACTIVATION: $($report.package.activation)"
    Write-Output "PACKAGE.CALLBACK: $($report.package.callback)"
    Write-Output "PACKAGE.FALLBACK: $($report.package.fallback)"
    Write-Output "STORAGE.WRITE: $($report.storage.write)"
}
if($report.repository.status -eq 'ERROR' -or $report.storage.status -eq 'ERROR'){exit 2}
exit 0
