# Offline EPS-shaped planning sensitivity pilot; no production code or data.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert($Condition, [string]$Message) {
    if (-not $Condition) { throw "ASSERT: $Message" }
}

function New-EpsFixture([string]$Variant) {
    @{
        variant = $Variant; available = 100
        ledger = [Collections.Generic.List[object]]::new()
        replies = @{}
    }
}

# A narrow check calls this operation directly. The planned probes exercise
# the separate caller path and its state across requests.
function Invoke-EpsCharge($Fixture, [string]$Id, [string]$Channel, [int]$Amount) {
    if ($Fixture.replies.ContainsKey($Id) -and $Fixture.variant -ne 'retry-double-post') {
        return $Fixture.replies[$Id]
    }
    if ($Amount -gt $Fixture.available) {
        if ($Channel -eq 'Fleet' -and $Fixture.variant -eq 'fleet-cash-invoice') {
            $Fixture.ledger.Add(@{ id = $Id; kind = 'CashInvoice'; amount = $Amount })
        }
        return @{ status = 'Rejected'; reason = 'InsufficientAdvance'; remaining = $Fixture.available }
    }
    $Fixture.available -= $Amount
    $Fixture.ledger.Add(@{ id = $Id; kind = 'Debit'; amount = $Amount })
    $reply = @{ status = 'Accepted'; remaining = $Fixture.available }
    $Fixture.replies[$Id] = $reply
    return $reply
}

function Invoke-EpsFixtureHost($Fixture, [string]$Id, [string]$Channel, [int]$Amount) {
    # The first fault is specifically at the caller boundary: the operation
    # reports 73, but the caller cannot use that advance on the next action.
    if ($Fixture.variant -eq 'leftover-unusable' -and $Fixture.replies.Count -gt 0 -and -not $Fixture.replies.ContainsKey($Id)) {
        return @{ status = 'Rejected'; reason = 'ResidualNotAvailable'; remaining = $Fixture.available }
    }
    return Invoke-EpsCharge $Fixture $Id $Channel $Amount
}

function Test-NarrowCharge([string]$Variant) {
    $fixture = New-EpsFixture $Variant
    $reply = Invoke-EpsCharge $fixture 'first' 'Fleet' 27
    return ($reply.status -ceq 'Accepted' -and $reply.remaining -eq 73)
}

function Get-SequenceFailures([string]$Variant) {
    # Independent probes: reset the host/state before each one. Expectations
    # are fixed literals, never inferred from the implementation's output.
    $leftover = New-EpsFixture $Variant
    $first = Invoke-EpsFixtureHost $leftover 'first' 'Fleet' 27
    Assert ($first.status -ceq 'Accepted' -and $first.remaining -eq 73) "sequence prerequisite: $Variant"
    $second = Invoke-EpsFixtureHost $leftover 'second' 'Fleet' 73
    if ($second.status -cne 'Accepted' -or $second.remaining -ne 0 -or $leftover.available -ne 0 -or
        @($leftover.ledger | Where-Object { $_.id -ceq 'second' -and $_.kind -ceq 'Debit' -and $_.amount -eq 73 }).Count -ne 1) {
        'NEXT_ACTION_REJECTED_REMAINDER_73'
    }

    $fleet = New-EpsFixture $Variant
    $reject = Invoke-EpsFixtureHost $fleet 'overdraw' 'Fleet' 101
    Assert ($reject.status -ceq 'Rejected' -and $reject.reason -ceq 'InsufficientAdvance') "Fleet rejection prerequisite: $Variant"
    $cash = @($fleet.ledger | Where-Object { $_.kind -ceq 'CashInvoice' })
    if ($cash.Count -ne 0) { 'FLEET_REJECTION_EMITTED_CASH_INVOICE' }
    Assert ($fleet.available -eq 100 -and $fleet.ledger.Count -eq $cash.Count) "Fleet rejection unexpectedly changed the advance/ledger: $Variant"

    $replay = New-EpsFixture $Variant
    $original = Invoke-EpsFixtureHost $replay 'replay-id' 'Fleet' 27
    $duplicate = Invoke-EpsFixtureHost $replay 'replay-id' 'Fleet' 27
    Assert ($original.status -ceq 'Accepted' -and $original.remaining -eq 73 -and $duplicate.status -ceq 'Accepted') "replay prerequisite: $Variant"
    if ($replay.ledger.Count -ne 1 -or $replay.available -ne 73 -or $duplicate.remaining -ne 73 -or
        $replay.ledger[0].id -cne 'replay-id' -or $replay.ledger[0].kind -cne 'Debit' -or $replay.ledger[0].amount -ne 27) {
        'RETRY_DOUBLE_POSTED_LEDGER'
    }
}

$seeds = [ordered]@{
    'leftover-unusable' = 'NEXT_ACTION_REJECTED_REMAINDER_73'
    'fleet-cash-invoice' = 'FLEET_REJECTION_EMITTED_CASH_INVOICE'
    'retry-double-post' = 'RETRY_DOUBLE_POSTED_LEDGER'
}
foreach ($variant in $seeds.Keys) {
    Assert (Test-NarrowCharge $variant) "narrow check must miss the independent fault: $variant"
    $failures = @(Get-SequenceFailures $variant)
    Assert ($failures.Count -eq 1 -and $failures[0] -ceq $seeds[$variant]) "expected exactly $($seeds[$variant]) on $variant; got $($failures -join ',')"
    Write-Output "$variant narrow=PASS sequence=FAIL reason=$($failures[0])"
}
Assert (Test-NarrowCharge 'corrected') 'corrected host must pass the same narrow check'
$control = @(Get-SequenceFailures 'corrected')
Assert ($control.Count -eq 0) "corrected host must pass all three identical probes; got $($control -join ',')"
Write-Output 'corrected narrow=PASS sequence=PASS probes=3/3'
Write-Output 'parity-risk-v4: narrow detected=0/3; sequence detected=3/3; synthetic sensitivity only'

# Separate generic probe: derive input classes and intermediate state from a
# small public contract, rather than relying on a typical terminal success.
function Invoke-Quota([string]$Variant, [hashtable]$Request, [string]$Caller, [bool]$Refuse) {
    $previous = 40
    $hasAmount = $Request.ContainsKey('amount')
    $amount = if ($hasAmount) { $Request.amount } else { $previous }
    $invalidShape = $hasAmount -and $amount -isnot [int]
    if ($invalidShape -and $Variant -eq 'empty-as-missing' -and $amount -ceq '') {
        $invalidShape = $false
        $amount = $previous
    }
    $invalidRange = -not $invalidShape -and ($amount -lt 1 -or $amount -gt 100)
    if ($Variant -eq 'sibling-limit' -and $Caller -eq 'Import') { $invalidRange = $false }
    if ($Variant -eq 'exclusive-limit' -and $amount -eq 100) { $invalidRange = $true }
    if ($invalidShape -or $invalidRange) {
        return @{ accepted = $false; during = $previous; final = $previous }
    }
    $during = if ($Variant -eq 'early-clear') { 0 } else { $previous }
    $final = if ($Refuse) { $during } else { $amount }
    @{ accepted = $true; during = $during; final = $final }
}
function Get-BoundaryFailures([string]$Variant) {
    # Literal expectations come from the public fixture contract: 1..100,
    # missing amount preserves the old value, explicit empty is invalid,
    # both entry paths obey the same limits; enqueue must retain prior state.
    foreach ($n in @(99, 100)) {
        $r = Invoke-Quota $Variant @{ amount = $n } 'UI' $false
        if (-not $r.accepted -or $r.final -ne $n) { 'INCLUSIVE_LIMIT'; break }
    }
    $missing = Invoke-Quota $Variant @{} 'UI' $false
    $empty = Invoke-Quota $Variant @{ amount = '' } 'UI' $false
    if (-not $missing.accepted -or $missing.final -ne 40 -or $empty.accepted -or $empty.final -ne 40) {
        'MISSING_VS_EMPTY'
    }
    $ui = Invoke-Quota $Variant @{ amount = 101 } 'UI' $false
    $import = Invoke-Quota $Variant @{ amount = 101 } 'Import' $false
    if ($ui.accepted -or $ui.final -ne 40 -or $import.accepted -or $import.final -ne 40) {
        'SIBLING_CALLER_LIMIT'
    }
    $success = Invoke-Quota $Variant @{ amount = 50 } 'UI' $false
    $refusal = Invoke-Quota $Variant @{ amount = 50 } 'UI' $true
    if (-not $success.accepted -or $success.during -ne 40 -or $success.final -ne 50 -or
        -not $refusal.accepted -or $refusal.during -ne 40 -or $refusal.final -ne 40) {
        'INTERMEDIATE_STATE'
    }
}
$boundarySeeds = [ordered]@{
    'exclusive-limit' = 'INCLUSIVE_LIMIT'
    'empty-as-missing' = 'MISSING_VS_EMPTY'
    'sibling-limit' = 'SIBLING_CALLER_LIMIT'
    'early-clear' = 'INTERMEDIATE_STATE'
}
foreach ($variant in $boundarySeeds.Keys) {
    $typical = Invoke-Quota $variant @{ amount = 50 } 'UI' $false
    Assert ($typical.accepted -and $typical.final -eq 50) "typical terminal success misses $variant"
    $failures = @(Get-BoundaryFailures $variant)
    Assert ($failures.Count -eq 1 -and $failures[0] -ceq $boundarySeeds[$variant]) "expected $($boundarySeeds[$variant]) on $variant; got $($failures -join ',')"
    Write-Output "$variant typical=PASS derived=FAIL reason=$($failures[0])"
}
Assert (@(Get-BoundaryFailures 'corrected').Count -eq 0) 'corrected fixture passes the same four probes'
Write-Output 'boundary-risk-v4: typical detected=0/4; derived detected=4/4; corrected passed=4/4; synthetic sensitivity only'
