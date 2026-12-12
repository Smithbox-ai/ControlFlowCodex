$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$entry=Join-Path $root 'skills/controlflow/SKILL.md'
if(-not (Test-Path -LiteralPath $entry)){throw 'Missing current entry skill'}
$text=Get-Content -LiteralPath $entry -Raw
$words=@($text -split '\s+'|Where-Object {$_}).Count
if($words -gt 250){throw "Entry exceeds progressive disclosure budget: $words words"}
foreach($needle in @('V4','light','SMALL','MEDIUM','LARGE','HIGH','commit','one writer','ManualFallback','BLOCKED','execution.md')) {
    if($text -notmatch [regex]::Escape($needle)){throw "Entry lacks required behavior: $needle"}
}
$yaml=Get-Content -LiteralPath (Join-Path $root 'skills/controlflow/agents/openai.yaml') -Raw
if($yaml -notmatch 'allow_implicit_invocation: false'){throw 'Entry must be explicit only'}
if($yaml -notmatch '\$controlflow-codex:controlflow\b' -or $text -notmatch '\$controlflow-codex:<skill-name>'){throw 'Native explicit invocation must use a qualified plugin skill name'}
foreach($reference in @('execution.md','evidence.md','review.md','progress.md')) {
    $path=Join-Path $root "skills/controlflow/references/$reference"
    if(-not (Test-Path -LiteralPath $path)){throw "Missing progressive reference: $reference"}
}
$progress=Get-Content -LiteralPath (Join-Path $root 'skills/controlflow/references/progress.md') -Raw
foreach($behavior in @('update_plan','pending','in_progress','completed','accepted','resume','checks','review','stale','BLOCKED','textual','native list was not updated','completion gate')) {
    if($progress -notmatch [regex]::Escape($behavior)){throw "Native progress policy omits $behavior"}
}
if($text -notmatch 'update_plan' -or $text -notmatch 'progress.md'){throw 'Explicit entry does not reach native progress policy'}
foreach($skill in @('controlflow-plan','controlflow-verify','controlflow-review','controlflow-audit')) {
    $manualYaml=Get-Content -LiteralPath (Join-Path $root "skills/$skill/agents/openai.yaml") -Raw
    if($manualYaml -notmatch [regex]::Escape('$controlflow-codex:'+$skill)){throw "Native manual default prompt uses an unresolved short alias: $skill"}
    $manual=Get-Content -LiteralPath (Join-Path $root "skills/$skill/SKILL.md") -Raw
    if($manual -notmatch 'update_plan' -or $manual -notmatch '../controlflow/references/progress.md'){throw "Manual skill bypasses shared native progress policy: $skill"}
}
function Assert-EntryPrompts($Prompts,[string]$ManifestPath) {
    if($Prompts -isnot [array] -or $Prompts.Count -eq 0){throw "Missing default prompts in $ManifestPath"}
    foreach($prompt in $Prompts){
        if($prompt -isnot [string] -or [string]::IsNullOrWhiteSpace($prompt)){throw "Invalid default prompt in $ManifestPath"}
        if($prompt -match '\$controlflow(?!-codex:)'){throw "Unresolved short skill alias in $ManifestPath"}
    }
}
# Both flavors ship the Codex manifest. Universal also exposes the portable extension.
$compat=Get-Content -LiteralPath (Join-Path $root '.codex-plugin/plugin.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 40
Assert-EntryPrompts $compat.interface.defaultPrompt '.codex-plugin/plugin.json'
$portablePath=Join-Path $root 'plugin.json'
if(Test-Path -LiteralPath $portablePath){
    $portable=Get-Content -LiteralPath $portablePath -Raw | ConvertFrom-Json -AsHashtable -Depth 40
    Assert-EntryPrompts $portable.extensions.'com.openai'.interface.defaultPrompt 'plugin.json'
}
if(Test-Path -LiteralPath (Join-Path $root 'scripts/update-plan.ps1')){throw 'Native progress must not introduce a parallel TODO runtime'}
$hook=Get-Content -LiteralPath (Join-Path $root 'hooks/hooks.json') -Raw|ConvertFrom-Json -AsHashtable
foreach($event in @('Stop','SessionStart','Interrupt')){
    if(-not $hook.hooks.ContainsKey($event)){throw "Missing native adapter: $event"}
}
if($hook.hooks.ContainsKey('PreToolUse')){throw 'No custom commit parser or runtime interceptor belongs in ControlFlow'}
Write-Output "VALID explicit V4 entry, native progress/fallback policy and progressive references: $words entry words"
