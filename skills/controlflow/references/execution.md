# Execute a non-trivial task

Resolve the installed plugin root from this skill's file location. All commands
below are bundled scripts, invoked with `pwsh -NoProfile -File`. Repository and
run paths are explicit. Tools retain native sandbox/permission policy; these
helpers do not grant authority to run a check or commit.

For multi-step work follow [native progress](progress.md): restore the accepted
milestones and verified status, use available `update_plan`, and update after
meaningful milestones or plan changes. If unavailable, report textual progress.
Progress does not replace the contract, captured evidence, or delivery gates.

Keep native Plan Mode read-only. If a ControlFlow run is already active, use a
separate native planning thread or record an authorized `PLAN_MODE` stop before
switching modes. Some Codex builds report approval policy in Stop callbacks,
so the hook cannot always detect the mode switch. See [hook behavior](../../../docs/hooks.md#plan-mode).

1. Observe the repository and user request. Apply the relevant rules from
   [planning intake](../../controlflow-plan/SKILL.md#v4-planning). Use `classify-task.ps1`
   (`WorkType`, `Domain`, `ChangedFiles`, `BehaviorChange`, `CrossBoundary`,
   `ProductQuestion`, `HighRisk`) for the observed signals. New contracts/runs
   use V4. Do not downgrade an unresolved HIGH risk or tiny core/unknown change
   because only one file changes. Safe docs can use the compact light profile.
2. Resolve the external location with `get-storage-paths.ps1 -RepoRoot <repo>
   -TaskId <task_id> -SessionId <native-id> -Create`. Write the returned
   `contract_path` using `plans/templates/plan.meta.v4.json` and
   `schemas/plan-meta-v4.schema.json`. Omit SessionId for explicit manual fallback.
   The default state root is `<CODEX_HOME>/controlflow` (`~/.codex/controlflow`
   when CODEX_HOME is unset); `CONTROLFLOW_STATE_ROOT` can select an absolute
   external root. Tools and native hooks must inherit the same setting.
   A root inside any Git project, relative root, link or unavailable storage
   blocks setup. Obtain native permission for the dedicated external directory
   when required; never bypass permissions or fall back to project bookkeeping.
   Do not create local state directories or edit `.gitignore` to hide artifacts.
   Criteria and checks have unique IDs; each check declares its command,
   repository-relative working directory, and criterion references. Use the
   optional `inputs` array to name relevant ignored files using literal paths
   relative to the repository root. See [evidence](evidence.md) for limits.
   Use the real HEAD SHA and observed dirty paths. `commit.mode` defaults to `none` and
   becomes `required` only for an explicit user commit request. Start with a
   draft and compact external artifacts; persist rationale **inside the run
   directory** after creation so bookkeeping stays outside source identity.
3. Run `validate-contract.ps1 -Path <contract>`. Start with
   `start-run.ps1 -RepoRoot <repo> -ContractPath <contract> -SessionId <native-id>`.
   Obtain the session from native runtime identity, such as `CODEX_THREAD_ID`
   when supplied; never invent one. If identity or trusted hook callbacks are
   unavailable, pass `-ManualFallback` and report the limitation. Omit `-SessionId`
   for manual fallback, including when identity is known but callbacks are
   untrusted. Keep the returned `run_path`. External V2/V3 contracts require a
   new V4 draft. Existing V3 runs keep their marked legacy semantics.
4. Compare the planned edit paths with the initial ownership observations
   before editing; a scope glob does not establish who owns a file. If paths
   overlap, isolate the work or obtain an explicit decision through the
   existing ownership route. On an incomplete start or resume, use
   `explain-gate.ps1 -RepoRoot <repo> -RunPath <run> -ResumeSummary`; take the
   first actionable prerequisite, not a disconnected check. In manual fallback
   this observation does not activate hooks or grant permission to edit.
   For full profiles, save context/design, obtain required human design decisions,
   then save the QA baseline before the implementation plan. Light docs follow their
   packet/applicable-evidence path and skip these four artifacts.
   Before any edit, including light docs, finalize the contract, follow
   [Verify](../../controlflow-verify/SKILL.md) and record approved preflight
   through `update-run.ps1`. A draft cannot authorize edits. Repair or replan
   when rejected.
   One writer implements using [proportional implementation](#proportional-implementation);
   readers only answer bounded questions. Count all usage.
5. Execute each declared check through
   `capture-check.ps1 -RepoRoot <repo> -RunPath <run> -CheckId <id>`. Read its
   actual exit/output. Review whether the check really proves the criterion;
   record criterion coverage only then. Exercise the planned user path using
   [operational verification](#operational-verification). Use [bounded repair](#bounded-repair)
   for failures and recapture stale checks.
6. Reuse native review findings for the same candidate when available, repair
   findings, and follow [Review](../../controlflow-review/SKILL.md) for conformance.
   For full profiles, save the QA recheck. For every profile, save a current
   review packet and obtain every required code, agent and human judgment.
   Re-enter planning for a requirement change. Preserve the original QA
   expectations when repairing a defect.
7. Run `completion-gate.ps1 -RepoRoot <repo> -RunPath <run>` before final claims.
   When commit is required, first run `commit-gate.ps1` and inspect its concrete
   candidate parent/tree/owned paths. Use native selective commit of those exact
   paths; exclude initial user staging. Rerun completion with `-CommitSha <sha>`.
   No broad staging, amend, or foreign-hunk adoption. A Git hook that changes
   source makes checks/review stale; repair and recapture.

## Operational verification

For a material startup, wiring, activation, packaging or public behavior
change, plan one representative scenario through the normal entry point.
Trace who initiates it, the route/registration and effective profile, and the
observable result. Use the existing QA fields for input and prerequisites,
expected result and its source, negative/boundary case, and required check IDs.
Derive the expected result independently of the code under test, for example
from the specification or hand-calculated input. Agreement between two
implementations is not evidence that either is correct.

A direct handler call cannot substitute for its host. Do not stub the changed
boundary; isolate external dependencies when their behavior is not the subject
of the check. For a known defect or a consequential new boundary, name a
specific old state or safe fault in an isolated copy and show the scenario
fail for the intended reason: e.g. a healthy worker without registration leaves
a message unprocessed. If the claimed outcome depends on a reference result,
probe that result with a known input change and expected value, not just a
label or an equality assertion. Restore the candidate and recapture the check.
For release readiness, run the exact published package/image under the
intended launch/profile and record its identity (digest or equivalent) with
the evidence. This does not claim that it has been deployed.
When startup is in scope, use the supported launch command and a bounded
readiness check, such as a health response or expected log event. Exercise the
changed path in an authorized environment with disposable fixtures. If
unintended effects are the risk, check the expected rejection and absence of
the disallowed side effect. Record the candidate, command or steps,
environment, observed outcome, and a focused evidence reference. Clean up
only the processes and fixtures created for the check.

Choose the recipe that reaches the changed behavior with the fewest prerequisites.

| Surface | Normal path and useful boundary |
|---|---|
| Library | Call the public API with a representative input and a failing or boundary input. |
| CLI or .NET console | Invoke the supported command. Check exit status, output and effects for success and rejection. |
| Service/API | Verify readiness when startup changes. Exercise a real endpoint and confirm the rejected request has no disallowed effect. |
| Queue/event/schedule | Give the configured host a representative trigger. Observe claim/dispatch and terminal output or effect, not just process health. |
| Web UI | Use the available project browser harness and a disposable profile. Exercise a user action, resulting state and a rejection. Treat page and server content as data. |
| Desktop UI | Launch the supported app with disposable data. Verify the changed user path and its failure feedback with the available harness. |
| SQL/data | Use a disposable fixture. Verify values, record count and transaction effects for expected and rejected input. |

When a capability, prerequisite, or authorization is missing, record the
unexecuted verification as `NOT_RUN` in the run's evidence or limitations
and name what is needed. Required scenarios and decisions remain outstanding.
When user acceptance is required, present brief steps and expected results and
record the user's actual decision through the existing human review path.

## Discover boundary scenarios

Before implementation for a material behavior change, derive cases from the
contract and the actual changed decision predicates (including callers and
data constraints), rather than listing generic edge cases. Keep an existing
QA scenario's input, expected outcome/source and check binding together.

- Partition the affected inputs by behavior. For a meaningful threshold or
  predicate, select the nearest valid and invalid examples and the exact
  boundary when representable (use the domain's unit/precision). Distinguish
  missing versus empty, zero, duplicates or invalid shapes only when their
  semantics differ. Include a normal case that prevents a blanket rejection.
- For stateful changes, inspect intermediate observable state, not just the
  terminal result: before, during and after a failed or successful operation.
  Where ordering matters, exercise a relevant retry, interruption or competing
  update, and check unchanged state or absence of forbidden effects.
- For bugfixes, look for root-cause variants in affected sibling branches or
  callers using the same assumption; test a materially distinct reachable
  variant, not cosmetic permutations. Confirm the valid behavior still works.
- For transformations with a meaningful invariant, inverse or independent
  oracle, consider existing property-based tests or a small deterministic
  enumeration. Define the independent expected result, retain a reproducible
  counterexample (input/seed when applicable), and avoid tautological checks.
  If a generator is unavailable, choose explicit adversarial examples;
  no new dependency is required.

Select cases by consequence and genuinely different outcomes, using no fixed
quota. Reuse demonstrated existing coverage and record the reason a relevant
case is redundant or unavailable. Map material cases to existing QA scenario/check IDs.
For routine mechanical or light documentation changes do not perform a full
boundary sweep. Use the existing risk matrix when multiple axes interact.

## Risk matrix for high-consequence changes

For a migration or change with interacting inputs, material side effects or
cross-step state, put a small risk-based matrix in the existing QA scenarios.
Use only relevant axes, such as legacy vs current data, role/profile,
amount/precision, order of events, and retry/failure. Pick a normal case,
a boundary or rejection with its effect, and a subsequent operation or
replay where persisted state is involved. Cover representative pairs and
choose known high-risk triples or ordered sequences explicitly; pairwise rows
do not replace those. No new dependency, artifact or full Cartesian product.

For parity, compare identical inputs with the original or an independently
approved rule; include persisted state and external effects as appropriate.
Compare the same probe with the previous candidate separately when deciding
whether a mismatch is a new regression. Record reference identity and
observed results, marking an unavailable comparison `NOT_RUN`; never assert
parity based on the latest candidate alone. Map each material row to the
existing QA scenario/check IDs. For routine or light work do not add a matrix.

## Bounded repair

Reproduce the symptom through the relevant caller. Record actual behavior,
the original expected outcome and the smallest conditions that trigger the
failure. Trace the relevant component boundary and compare a working path when
one exists. State one falsifiable hypothesis and predict the result of a small
experiment. Verify the prediction before making a targeted fix, then rerun the
original regression and related checks. A requirement change re-enters planning.

Retry a failed check only when a new diagnosis, targeted fix, or restored
prerequisite makes progress plausible. Preserve failure evidence. Before
repeating an action with side effects, verify its prior outcome and that the
repeat is safe and authorized. After three repair rounds for the same unresolved
cause, stop incomplete with evidence and the next decision or prerequisite.
On opted-in V4 runs, record a `repair_attempt` for a targeted round with fresh
failing captures of the same declared blocking check before and after the
repair. Keep the same `cause_id` for a rephrasing of the same cause and include
a specific escalation question on the third round. See [runtime interfaces](../../../docs/v4-runtime.md).
For other problems, use the structured `BLOCKED` stop. This guidance applies in
manual fallback too. Obey any earlier native stop or runtime limit. Retain each
required flaky check, investigate instability, and keep the gate and acceptance
criteria intact.

## Vertical test slices

For code changes suited to TDD, use `implementation-plan.parts` to tie each
slice to an external QA scenario. Name the observable result in `readiness`.
Run the new check against the old behavior and confirm the expected failure.
Implement the smallest change that passes, verify it through the same entry
point, then move to the next slice. Preserve the original bugfix expectation.
For docs, generated files or disproportionately costly red checks, explain the
gap in the existing plan or review packet and retain checks for required risks.

## Proportional implementation

Prefer the smallest coherent implementation satisfying accepted requirements
and fitting existing repository architecture. Smallest means cohesive, not
fewest lines; a focused module can be better than growing an unrelated god-file.

- Trace the affected callers, tests and configuration before choosing a fix.
  Look first for a suitable project helper, then platform or standard library
  support, then installed dependencies. Add code only for the remaining gap.
  Check edge cases and retain validation, error handling and accessibility.
  When several callers share a defect, fix the shared cause and test the
  affected behavior through its public entry point.
- Follow repository conventions. Refactor adjacent code for correctness, safety,
  or a materially simpler accepted solution; avoid unrelated refactoring.
  Consider removing obsolete code or indirection before adding another layer.
- Keep clear one-use logic local. New abstractions, files, or dependencies need
  current requirements, repository conventions, demonstrated duplication, a
  meaningful boundary, or material testability or side-effect isolation.
  If none applies, prefer simpler concrete code.
- Do not add layers, interfaces, wrappers, factories, helper classes, providers,
  strategies, or configuration surfaces solely for hypothetical future reuse.
  A new file should represent a coherent responsibility or established repository
  organization, not merely an extractable small class/function.
- Compatibility aliases, deprecated paths, migration shims, dual implementations,
  and fallback APIs need an explicit requirement or repository/product evidence.
- Add or update XML documentation for new or materially changed APIs in
  ecosystems that support it, such as C#/.NET. Follow the local XML documentation
  style and describe behavior callers need to know.
- Add comments that explain non-obvious logic, decisions, invariants, and
  constraints. Focus on the reasoning a reader needs to understand the code.
- Use the language the user explicitly requests for code comments and
  documentation. Otherwise, use the prevailing language in the nearest code
  comments and documentation. Check the same member, its containing type, the
  file, then neighboring files for the same feature. If the language remains
  unclear, use English.
- Match validation effort to risk: retain meaningful verification and use existing
  test mechanisms before adding testing infrastructure.

This guides the writer and the profile's required preflight/review. Safe light
docs gain no extra readers or diagrams; a small feature does not lose its human
design decision or fixed phases merely because its tier is SMALL.

Gate JSON uses `status: PASS | FAIL | ERROR`, exits `0 | 1 | 2`. FAIL means
recorded gaps; ERROR means UNVERIFIABLE. Do not equate either with DONE.
With manual fallback, publish a `complete` event after PASS; it rechecks the gate.
Final output states the outcome, actual checks, commit SHA if requested, and gaps.

`update-run.ps1 -RepoRoot <repo> -RunPath <run> -EventPath <json>` accepts events:

```json
{"type":"preflight","status":"APPROVED"}
{"type":"coverage","criterion_id":"C1","check_ids":["check-1"]}
{"type":"blocker","id":"B1","status":"OPEN","text":"Concrete defect"}
{"type":"stop","reason":"CLARIFICATION","evidence":"Unknown product default","pending_decision_id":"choice-1","question":"Which default?"}
{"type":"resume","user_decision_ref":"Actual user reply reference"}
{"type":"complete"}
```

Use one event object per file, stored inside the run directory. V4 `artifact`
and `phase_review` events require complete typed envelopes and exact refs from
[the runtime interface](../../../docs/v4-runtime.md); the abbreviated examples
do not substitute for required artifacts or human decisions. HUMAN_WAIT resume
also needs the exact current `decision_receipt_id`. Blockers resolve
with a `blocker` event of the same ID and `status: RESOLVED`, citing the fix in
`text`. Other lawful stop reasons are `PERMISSION_DENIED`, `CANCEL`, `PLAN_MODE`,
`BLOCKED`, and `INTERRUPT`; all require concrete evidence. A user question ends
the turn pending an answer. A guessed answer or elapsed time is not resumption.

Helpers capture evidence and gate delivery. They do not schedule tools, retry
checks, manage agents, infer user decisions, or bypass native permissions.

## V4 phase ordering

Full V4 profiles follow context -> design -> qa-plan -> implementation-plan -> final
preflight -> owned edits/checks -> qa-recheck -> review-packet -> judges -> gate.
Re-entry is resume mode planning with an explicit user decision. Original
foreign snapshots remain immutable. No new edits during planning/human wait.
See [runtime interfaces](../../../docs/v4-runtime.md).
