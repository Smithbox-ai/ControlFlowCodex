#requires -Version 7.4
param(
    [Parameter(Mandatory)][string]$ArchivePath,
    [Parameter(Mandatory)][string]$PackageRoot,
    [Parameter(Mandatory)][ValidateSet('Universal','NativeLegacy')][string]$Flavor,
    [Parameter(Mandatory)][ValidateSet('CLI','Desktop')][string]$HostKind,
    [Parameter(Mandatory)][ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]{1,60})?$')][string]$HostVersion,
    [string]$RecordDirectory
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/../scripts/ControlFlow.Package.psm1" -Force

function Read-ProbeBytes([IO.Stream]$Stream,[byte[]]$Buffer) {
    $count = 0
    while ($count -lt $Buffer.Length) {
        $read = $Stream.Read($Buffer,$count,$Buffer.Length-$count)
        if ($read -eq 0) { break }
        $count += $read
    }
    return $count
}

# Read at most one bounded callback and discard fields beyond the metadata allowlist.
$utf8 = [Text.UTF8Encoding]::new($false,$true)
$payloadBytes = [byte[]]::new(65537)
$inputStream = [Console]::OpenStandardInput()
$length = Read-ProbeBytes $inputStream $payloadBytes
if ($length -ge $payloadBytes.Length) { throw 'PAYLOAD_TOO_LARGE' }
try { $payload = ConvertFrom-Json -InputObject $utf8.GetString($payloadBytes,0,$length) -AsHashtable -Depth 20 -NoEnumerate }
catch { throw 'INVALID_HOOK_PAYLOAD' }
if ($payload -isnot [Collections.IDictionary]) { throw 'INVALID_HOOK_EVENT' }
$event = $payload['hook_event_name']
if ($event -isnot [string] -or $event -cnotmatch '\A[A-Za-z][A-Za-z0-9]{0,39}\z') { throw 'INVALID_HOOK_EVENT' }
$ids = [ordered]@{}
$fields = @('hook_event_name')
foreach ($key in @('session_id','turn_id','agent_id','parent_session_id','parent_turn_id','parent_agent_id')) {
    $value = $payload[$key]
    $ids[$key] = if ($value -is [string] -and $value -cmatch '\A[A-Za-z0-9_.-]{1,128}\z') { $value }
    if ($null -ne $ids[$key]) { $fields += $key }
}

$root = Resolve-ControlFlowPath $PackageRoot
$manifest = Assert-ControlFlowPackage $root -Flavor $Flavor
$expected = @(Get-ControlFlowPackageFiles $root -Flavor $Flavor)
Assert-ControlFlowTree $root
$actual = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | ForEach-Object { [IO.Path]::GetRelativePath($root,$_.FullName).Replace('\','/') })
if (@(Compare-Object $expected $actual -CaseSensitive).Count -ne 0) { throw 'PACKAGE_INVENTORY_MISMATCH' }
$archive = [IO.File]::OpenRead((Resolve-ControlFlowPath $ArchivePath))
try {
    if ($archive.Length -gt 67108864) { throw 'PACKAGE_ARCHIVE_TOO_LARGE' }
    $archiveHash = (Get-FileHash -InputStream $archive).Hash.ToLowerInvariant()
    $archive.Position = 0
    $zip = [IO.Compression.ZipArchive]::new($archive,[IO.Compression.ZipArchiveMode]::Read,$true)
    try {
        $entries = [Collections.Generic.Dictionary[string,IO.Compression.ZipArchiveEntry]]::new([StringComparer]::Ordinal)
        foreach ($entry in $zip.Entries) {
            if ($entry.Name -ceq '') { continue }
            if (-not $entries.TryAdd($entry.FullName,$entry)) { throw 'PACKAGE_INVENTORY_MISMATCH' }
        }
        if ($entries.Count -ne $expected.Count) { throw 'PACKAGE_INVENTORY_MISMATCH' }
        $totalBytes = 0L
        $files = @(foreach ($path in $expected) {
            $key = "$($manifest.name)/$path"
            if (-not $entries.ContainsKey($key)) { throw 'PACKAGE_INVENTORY_MISMATCH' }
            $entry = $entries[$key]
            $live = Assert-ControlFlowContained (Join-Path $root $path) $root
            $size = [IO.FileInfo]::new($live).Length
            $totalBytes += $size
            if ($totalBytes -gt 134217728 -or $size -gt 33554432 -or $size -ne $entry.Length) { throw 'PACKAGE_BYTES_MISMATCH' }
            $bytes = [byte[]]::new([int]$size+1)
            $stream = $entry.Open()
            try {
                if ((Read-ProbeBytes $stream $bytes) -ne $size) { throw 'PACKAGE_BYTES_MISMATCH' }
            }
            finally { $stream.Dispose() }
            $sha256 = [Security.Cryptography.SHA256]::Create()
            try { $hash = [Convert]::ToHexString($sha256.ComputeHash($bytes,0,[int]$size)).ToLowerInvariant() }
            finally { $sha256.Dispose() }
            if ((Get-FileHash -LiteralPath $live).Hash.ToLowerInvariant() -cne $hash) { throw 'PACKAGE_BYTES_MISMATCH' }
            [ordered]@{path=$path; sha256=$hash}
        })
    } finally { $zip.Dispose() }
} finally { $archive.Dispose() }
$inventoryJson = ConvertTo-Json -InputObject $files -Depth 3 -Compress
$record = [ordered]@{
    schema_version = '1.0.0'
    observed_at = [DateTime]::UtcNow.ToString('o')
    host = [ordered]@{kind=$HostKind; version=$HostVersion; os=[Runtime.InteropServices.RuntimeInformation]::OSDescription; provenance='DECLARED'}
    package = [ordered]@{
        flavor=$Flavor; version=$manifest.version; archive_sha256=$archiveHash
        file_inventory_sha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($utf8.GetBytes($inventoryJson))).ToLowerInvariant()
        hook_definition_sha256=($files | Where-Object { $_.path -ceq 'hooks/hooks.json' }).sha256
    }
    event = $event
    payload_fields = $fields
    native_ids = $ids
    callback = 'UNVERIFIED'
    usage = $null
    completeness_verified = $false
    limitations = @('Callback input is unauthenticated.','Installed hook execution, resolved policy, context, isolation and child usage are unverified.')
}
$json = $record | ConvertTo-Json -Depth 8 -Compress
if ($RecordDirectory) {
    $destination = Resolve-ControlFlowExternalDirectory $RecordDirectory
    $file = Assert-ControlFlowContained (Join-Path $destination ('hook-' + [guid]::NewGuid().ToString('N') + '.json')) $destination
    $stream = [IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($utf8.GetBytes($json)); $stream.Flush($true) }
    finally { $stream.Dispose() }
    '{}'
} else { $json }
