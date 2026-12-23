# Paired V4 adapter: offline preparation and explicit limits

The current adapter uses V4 by default, stdout-only collection and explicit
`native`/`v4` identities. Results and comparisons use schema 2.0.0. Retired V3
generation, rollout/history collection and cache provisioning are not execution
fallbacks. Existing historical JSON and cache data are not rewritten or deleted.

## Unpaid preparation

Run with PowerShell 7, replacing the paths with new local directories:

```powershell
pwsh -NoProfile -File ./evals/run-e2e.ps1 -RepoRoot $repo `
  -PrepareOnly `
  -CaseIds readme-title -OutDir $newEvidenceDirectory
```

This creates an ordinary fixture repository, an external state root, a pinned
candidate inventory digest, and a treatment request bound to the fixture's
initial source/baseline and task ID. It performs no Codex CLI calls, model turns,
installation, hook trust changes, or session-history reads. Do not reuse the
output directory. Treat this output as preparation, not completed trials.

`New-E2EV4Treatment` returns the V4 prompt and only the
`CONTROLFLOW_STATE_ROOT` environment override. It never overrides identity/auth
homes. The treatment requires the actual native thread ID; it does not create
manual fallback runs or supply human approvals. Keep the referenced candidate
bytes unchanged. Rebuild preparation if that candidate changes.

`Read-E2EV4RuntimeReceipt` uses the candidate's existing public runtime APIs to
validate active task/run/thread identity, initial source, exact contract,
intent/policy, immutable artifacts, freshness and completion gate. Its assurance
is **local runtime integrity**. Draft, rejection, human-wait, and missing evidence
remain visible. A local receipt, hash, or manual human record never authenticates
native context or human identity. The receipt does not grant external authority.

## Collectors and execution block

`Get-E2ECollectedUsage -Collector stdout-jsonl -Capture $capture` accepts captured
stdout and process status only. It never falls back to a session directory.
Recognized root events are validated for sequence, terminal usage, nonnegative
counts, unique item identity, completed items, and process collection/cleanup.
Missing or invalid root accounting is not zero. Observed root usage is reported
separately from total trial usage.

The currently implemented native protocol does not establish:

- Actual injected plugin/skill catalog and exact selected entry.
- Resolved native model, approval/reviewer/sandbox policies.
- A closed child execution tree with complete child usage.
- Isolation from all ambient plugin/managed sources.
- A hard in-flight token budget including children.

Consequently `Get-E2EProtocolReadiness` returns `UNSUPPORTED` and `may_launch=false`
for stdout-only collection. `Invoke-E2ETrial` and `run-e2e.ps1 -Execute` block
**before any CLI/model/session access** for both stdout arms. There is no local
boolean, capability JSON, model statement, or approval flag that bypasses this
check. `-DiscoverOnly` has the same early block; the current adapter does not
install/authenticate a CLI, provision caches or inspect session history first.
Future support requires an implemented, independently validated native source
and new negative tests. Model-trial authorization alone does not supply that
technical capability.

## Comparisons

```powershell
pwsh -NoProfile -File ./evals/compare-e2e.ps1 `
  -NativeDirectory $nativeEvidence -V4Directory $v4Evidence `
  -OutputPath $newComparisonPath
```

Native/V4 records must explicitly use schema 2.0.0. V3 records cannot be relabeled
as V4. Duplicate identities and mismatched paired settings/budgets/provenance
are rejected. Until native capability is implemented, V4 comparisons remain
`BLOCKED`, metrics incomplete, deltas null, and `production_ready=false`, even if
caller-authored fields claim `complete=true`. Missing measurements are not zero.

## Deterministic validation

```powershell
pwsh -NoProfile -File ./tests/e2e-v4-adapter.tests.ps1
pwsh -NoProfile -File ./tests/e2e-v4-cli.tests.ps1
pwsh -NoProfile -File ./tests/run-contract-tests.ps1
```

These tests use fixture events and real isolated runtime receipts, never model
trials or real native callbacks. They cannot demonstrate host hook trust,
effective context isolation, comparative benefit, or production readiness.
## Bounded parity pilot (EPS-shaped fixture)

Run `pwsh -NoProfile -File ./tests/parity-risk-v4.tests.ps1` from the root.
This offline model-free fixture uses fictional amounts and a disposable host;
it does not use POK source, data, credentials, or external systems. Compare the
same seed under a narrow direct check and the planned caller/sequence checks.
Independently assert the expected end state, the rejection without a cash
document, and idempotency on replay. Report whether each seeded fault is
detected for its intended reason and whether the corrected control passes.
This is evidence of test sensitivity, not evidence that an agent will select
the plan, reduce review turns, or match financial behavior in POK.

The same pilot also includes an independent quota fixture for boundary discovery:
exact upper limit, absent versus empty input, a sibling caller that bypasses
validation, and loss of previous state during enqueue. A typical successful
terminal check misses these four seeded faults; the derived probes detect each
for its intended reason and the corrected control must pass. This remains a
model-free demonstration, not proof that the new skill changes agent behavior.
For a later paired agent trial score whether the agent discovers these cases
without being told which fault exists, and distinguishes transient state from
final state. Retain the same bounded effort for both versions.

For a later paired agent trial use identical synthetic source, request, model,
effort, speed, permissions and budget. Vary only the pinned ControlFlow build;
record the exact skill activation, package/profile, candidate and evidence.
Keep the fault labels and scoring oracle outside both agent inputs. Score
faults caught before first final response, manual re-prompts, checked outcomes,
premature readiness claims, time and token counts separately; repeat with
alternate seeds if making a general claim. Do not count missing telemetry as
zero, or shortcut the adapter's independent native provenance gate.

Design references: [Superpowers review focus](https://github.com/obra/superpowers/blob/main/skills/executing-plans/SKILL.md)
for checking unexercised risks, [Open GSD milestone verification](https://github.com/open-gsd/gsd-core/blob/next/docs/how-to/verify-and-ship.md)
for checking cross-phase integration, and [Microsoft PICT](https://github.com/microsoft/pict/blob/main/doc/pict.md)
for compact interaction coverage. The pilot imports none of these tools or
workflows.

## Development observations

`collect-hook-capability.ps1` accepts one UTF-8 JSON callback on stdin. Pass
`-ArchivePath`, `-PackageRoot` for an exact extracted tree, `-Flavor`,
`-HostKind CLI|Desktop` and `-HostVersion`. The version `1.0.0` record contains
the declared host, archive and sorted file inventory hashes, packaged hook
definition hash, timestamp, event and recognized native IDs. Unknown or invalid
IDs and usage are `null`. The record omits prompts, transcripts, paths from the
payload and arbitrary fields. With an explicit physical external
`-RecordDirectory`, it writes a new record and emits an empty hook response.
Each record has `callback=UNVERIFIED` and `completeness_verified=false`.
Use the collector only in an explicitly selected development hook under existing
host trust. The eval runner does not consume these records to authorize a trial.

`measure-runtime.ps1 -RepoRoot <checkout>` times the SMALL fixture by default.
Use `-Scenario` for tracked path counts, foreign work, history, a large untracked
file, a slower check or their combined worst case. Use `-Operation` to select
individual measurements. The JSON reports p50/p95/max for valid samples, error
and timeout counts, source HEAD and runtime file hash, PowerShell and OS.
Measure a clean pinned checkout for a baseline. Each cold hook measurement
runs the PowerShell adapter directly with an isolated run; native dispatch and
model calls are outside these measurements. Use the same scenarios and
iterations for comparisons.
