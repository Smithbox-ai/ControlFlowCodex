---
name: controlflow-review
description: "Use when the user explicitly invokes $controlflow-codex:controlflow-review for conformance of a repository implementation to its saved contract."
---

# ControlFlow Review

After implementation, reuse native `/review` findings for the same candidate
when available. Apply the saved ControlFlow criteria and the
[review rules](../controlflow/references/review.md), including the check against
the original requested outcome before accepting component evidence.

After review/repair milestones, synchronize available native `update_plan`
under [progress](../controlflow/references/progress.md). Reopen work when checks
or review invalidate completion. If unavailable, use honest textual progress;
TODO completion does not satisfy the delivery gate.

## V4 evidence

Read the active V4 run, current `plan.meta.json`, immutable phase snapshots and
captures. Review the source-bound packet after repairs. Full profiles also
require a current QA recheck. Use `completion-gate.ps1 -RepoRoot <repo> -RunPath <run>` for current scope,
ownership, provenance/freshness, coverage, and blockers. A required commit adds
candidate and actual SHA/tree checks; commit only on explicit user request.
Record the actual required agent/human phase decisions after deterministic
checks; missing or unknown required verdicts keep completion blocked.

Assess whether each executable check really proves its criterion. The ledger
cannot establish semantic truth of an LLM's PROVEN claim. A permitted independent
native reviewer can satisfy an agent judge by assessing the exact current packet
and criteria when the contract permits that reviewer. If the contract requires
a specific reviewer or review mode, keep it blocked until that review is
available or the user authorizes a contract revision. Write concise rationale
inside the run, then record the supported `phase_review` event against the
exact current packet/target through `update-run.ps1`. Do not supply a human
decision unless the user actually made it. Runtime binds decisions to the current
artifact/intent/policy/source; later
code edits require checks and final review again. Resolve blockers only with
actual repair evidence. Run completion-gate again before final claims.

Do not modify immutable state/captures or reuse an old prose verdict to satisfy
a gate. Existing V3 runs stay visibly legacy; do not create a new V3 run or
reuse legacy evidence for V4. A structured clarification, denial, cancel,
interruption, Plan Mode, or BLOCKED ends the turn without DONE.

## Input

- Read the approved external `state.contract_path` and its active
  run. MEDIUM/LARGE also have a brief rationale inside the run directory.
- Read the authorized aggregate diff.

## Five checks

1. **Actual scope vs approved scope** — inspect the current completion gate's
   scope and ownership observations. Initial dirty files are not exemptions;
   new edits in them and out-of-scope implementation require resolution.
2. **Success criteria vs evidence** - do meaningful executable checks pass for
   code targets, and exact bound reviews/decisions satisfy agent/human targets?
   Follow the declared judge policy: mixed targets are all-required, without
   dummy checks for human-only criteria or substitution between judges.
3. **Unplanned externally visible behavior** — any change to APIs, endpoints, or
   persisted schema not in the approved scope?
4. **Promised rollback / operability** — if the plan promised rollback, dual-read,
   or an operability guarantee, is it actually in place?
5. **Implementation proportionality** — did the change add material layers,
   indirection, dependencies, file/class fragmentation, speculative extensibility,
   compatibility machinery, or unrelated refactoring beyond accepted requirements
   or repository conventions? Apply the
   [implementation policy](../controlflow/references/execution.md#proportional-implementation).

Report proportionality with concrete evidence connecting unjustified complexity
to accepted scope, repository conventions, maintenance burden, or unnecessary
behavioral surface. Current requirements, demonstrated duplication, meaningful
boundaries, testability, side-effect isolation, and established conventions can
justify structure. Do not report minor naming/style preferences, subjective
clean-code opinions, raw line counts, or arbitrary file/class size thresholds.

Native code review covers general correctness, security and style.

## Findings

**Spec and behavior** compares the approved criteria and original QA
expectations to the observed behavior, including negative and boundary cases.
**Repository and impact** traces the changed entry points to their immediate
callers and callees, current repository rules, compatibility contracts and
applicable existing helpers. Reuse native `/review` findings for this source.

When behavior or a signature changes, find all affected callers, including
unchanged consumers. Trace a representative input through the changed boundary.
For numeric limits, compare values below, at and above the limit when relevant.
Compare the original QA against affected paths using
[boundary discovery](../controlflow/references/execution.md#discover-boundary-scenarios).
For a newly discovered material scenario, verify its expected outcome against
the accepted intent and obtain current evidence before completion; re-enter
planning if scope or required expectations change. Do not silently drop it.
For each material finding, give a reproducing case, the observed or predicted
impact, the smallest correction and a check that would confirm the repair.

Order findings by severity with file/line evidence and confidence. Distinguish
validated blockers from hypotheses and state validation gaps. Report a root
cause once, with the affected axes. An optional MEDIUM reader can check one
focused question. LARGE can use two distinct questions inside the reader limit.
When independence cannot be observed, describe it as manual or unverified in
the packet, following the contract's existing judge requirements.

Halt for: security, authorization, secret-handling, destructive-action, or
data-integrity defects; failed core behavior or acceptance criteria;
migration/schema/contract changes without rollback or compatibility evidence;
or scope drift that prevents comparison to the approved plan.

Separate what you observed (file/line, command output, tests) from what you
inferred. Mark inference as inference; do not present it as verified fact.

## Boundary

- Do not duplicate native `/review`'s mechanical, style, or security findings.
- Do not skip plan comparison when an approved plan exists.

## V4 QA and decision packet

Light docs omit qa-recheck and use the packet with applicable evidence.
For full profiles, use qa-recheck to compare each original QA expected result
with current changes and captured evidence. Preserve the expected results.
Fix defects or re-enter planning for a real requirement change. Missing,
zero-test, unsupported and incomplete reports remain visible gaps. Counts do
not prove semantic quality. Assemble the compact review-packet from saved
evidence: behavior/invariants, diff, results, limitations, rollback and open
decisions. Inspect its generated evidence_summary.

For a deliberate simplification with a known limit, put the limit and the
trigger for revisiting it in the packet's `limitations`. Use a concrete condition
such as a new consumer or a measured capacity threshold. Keep unmet acceptance
criteria open as blockers.

For planned startup or user-path verification, identify the observed outcome
and its capture or reproducible steps. List unexecuted checks with the missing
prerequisite. Required user acceptance needs the user's actual decision.

When a QA plan includes `mutation_assessment`, inspect its sensitivity evidence under
[test sensitivity](../controlflow/references/evidence.md#test-sensitivity).
For bugfixes, require the regression to fail on the old defect and pass on the
fixed source. Report survivors, unsupported methods and skipped work honestly;
a score or green suite cannot establish semantic quality.

Satisfy all required code/agent/human judges. A contract's human_final requirement
applies even when the profile omits it. A different native model is optional and does not
prove independence. Findings cite rule, source, consequence and evidence.
Re-run the gate on current source. PASS grants no external-effect authority.
Read [v4 workflow](../../docs/v4-runtime.md).
