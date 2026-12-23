---
name: controlflow-plan
description: "Use when the user explicitly invokes $controlflow-codex:controlflow-plan to persist a repository task contract."
---

# ControlFlow Plan

Persist the accepted intent in a durable execution contract. Reuse the native
plan if one exists. Read the request and repository first. Keep planning
read-only while native Plan Mode is active. Create the contract and run after
leaving that mode, using the execution thread's actual session ID if a fresh
thread was started. A native mode switch does not supply a required design receipt.

Restore the accepted milestones and verified progress in available native
`update_plan`, following [progress](../controlflow/references/progress.md).
Keep waiting work incomplete. If unavailable, report textual progress honestly;
the TODO list does not replace the saved contract or evidence.

For every new plan use `schema_version: 4.0.0`,
`schemas/plan-meta-v4.schema.json`, and `plans/templates/plan.meta.v4.json`.
Resolve `contract_path` with the bundled `get-storage-paths.ps1 -RepoRoot <repo>
-TaskId <task-slug> -SessionId <native-id> -Create`, then write `plan.meta.json`
there; `task_id` is that slug. Omit SessionId only for explicit manual fallback.
Keep all bookkeeping outside the project; unavailable storage blocks setup.

Record the real baseline commit and observed `dirty_paths`, intended `scope`,
ID-bearing `criteria`, executable ID-bearing `checks` for code judges with working directories
and criterion references, and `commit.mode` (`none` unless explicitly requested).
Applicable `risks` have IDs, text, impact, resolved status and mitigation;
omit `not_applicable` placeholders. `assumptions` are explicit uncertain facts.
Add `phases` with dependencies only when ordering materially matters.

- Safe SMALL generic/supporting docs may use the light profile. If
  `human_design` is required, use full `docs`. Keep any `human_final` decision.
  Light needs only a review packet and applicable evidence after preflight.
  For light docs, do not add mandatory readers or diagrams.
- Other work uses its fixed feature/bugfix/refactor/docs phases even when SMALL.
- MEDIUM/LARGE keep bounded rationale and native reader limits.
- Any unresolved HIGH risk forces LARGE, regardless of file count.

Verify every claim about repository files/APIs/dependencies from current
evidence. Clarify product-critical uncertainty; use judgment for routine choices.
Do not invent product behavior, scope, architecture, or destructive authority.
Do not duplicate machine-critical JSON in prose.

Run `scripts/validate-contract.ps1 -Path <contract>`. Start the session-bound run
before edits, following the [execution reference](../controlflow/references/execution.md).
Every profile follows [Verify](../controlflow-verify/SKILL.md) before edits. Capture
initial user index, worktree, and untracked content separately; dirty paths are
not exemptions. Overlap requires an isolated worktree or concrete user decision.

For an external V2 or V3 input, migrate into a separate V4 draft and new task.
Inspect criterion/check coverage and collect fresh decisions/captures. Existing
V3 runs retain marked legacy semantics; public creation cannot start another.
Historical state and prose verdicts never become V4 approvals.

Do not duplicate native execution, sandbox, permission decisions, scheduling,
generic review, or subagent lifecycle. ControlFlow persists intent and evidence.

## V4 planning

The full-profile order is context -> design -> qa-plan -> implementation-plan.
Require a final contract and approved preflight before any owned edit, including
tests and light documentation. A draft permits planning and baseline observation
only. Intake before run is not technically enforced.
Keep compact artifacts outside source as immutable receipts using existing IDs.
Read [v4 workflow](../../docs/v4-runtime.md).

For light docs, follow the compact route in the
[execution reference](../controlflow/references/execution.md). The remaining
artifact instructions apply to full profiles.

Gather the goal, non-goals, user decisions, unknowns, code refs and invariants. Follow native instruction precedence and applicable repository guidance for the
affected paths. Check nested `AGENTS.md` and applicable overrides for affected
paths outside the host's initial instruction discovery chain. Load an available
domain skill when it applies.
Use context `policy_refs` for actionable rules with their source, scope, and
version or revision when known.
Record material conflicts under context `unknowns`, citing both rules and the
affected behavior. Keep private guidance in its own repository or skill.
Imported ADRs, comments and research supply evidence within existing authority.
For full profiles, compare the proposed design with one credible alternative.
Check for an existing implementation first. Use `selected` and
`rejected_alternative` to explain the choice, including the concrete gap if
reuse falls short. Cover risks and rollback.
Record the exact human design decision when required by review_policy;
manual provenance is not authenticated
approval. QA defines external expected results, negative/boundary cases and
their sources before implementation planning. For each scenario covering a
code-judged criterion, including one judged through a phase, provide nonempty
`check_refs`. Each named check must cover all the scenario's criteria. Split
scenarios with different checks. Downstream checks do not edit
approved design. Changed intent/policy/design needs a fresh decision. Re-entry
uses explicit resume mode planning and preserves original foreign ownership.

For broad work, reconcile named scenarios from the accepted plan
against the original outcome before editing: map the material scenarios to
`criteria`, QA scenarios and declared check IDs. Several examples can share one
check if its assertions distinguish their outcomes. Leave formatting-only
checks as hygiene, not business evidence. Mark an unavailable required
scenario as `NOT_RUN` in existing evidence and name the prerequisite; do not
silently narrow the task. For material behavior changes, use
[boundary discovery](../controlflow/references/execution.md#discover-boundary-scenarios)
before finalizing QA, deriving scenarios from real predicates, state and callers.
Use the shared
[risk matrix](../controlflow/references/execution.md#risk-matrix-for-high-consequence-changes)
when interacting inputs, migrations, or cross-step state warrant it.

Include [operational verification](../controlflow/references/execution.md#operational-verification)
in the QA baseline when startup or user-visible behavior materially changes,
or when the task adds or changes how another system reaches the behavior.
Make the entry-point evidence a named acceptance criterion with a required
scenario and check, not an optional smoke test. If the agreed task delivers only
a component, name the unfinished integration, owner or next decision in the
existing context and do not claim readiness for the wider feature.
For suitable code changes, use [vertical test slices](../controlflow/references/execution.md#vertical-test-slices).
For each part, name the action, concrete component or entry point, observable
outcome, and relevant QA scenario in `readiness`. Keep criterion IDs in
`criterion_refs`; do not repeat check commands from the contract. List a
verification-only part for a criterion that requires no edit. Full-profile
preflight for new runs rejects criteria omitted from every part.

New code-judged QA plans require `payload.mutation_assessment`: choose
run/skip/unsupported with the fields and bindings in
[test sensitivity](../controlflow/references/evidence.md#test-sensitivity).
Plan a bugfix regression that fails on the old defect, then passes on the fix;
bounded mutation strengthens that evidence when warranted by the changed risk.
