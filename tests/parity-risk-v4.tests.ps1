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
