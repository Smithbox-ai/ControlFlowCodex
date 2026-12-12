---
name: controlflow-audit
description: "Use when the user explicitly invokes $controlflow-codex:controlflow-audit for a read-only assessment of a repository or a named subsystem."
---

# ControlFlow Audit

Inspect the requested repository or subsystem without changing it. The default
scope is the current project. Follow applicable repository instructions and
use [progress](../controlflow/references/progress.md) for native `update_plan`
when allowed. Keep audit progress separate from any active implementation.

## Scope and evidence

1. Name the scope and revision or working tree inspected. Read the relevant
   project guidance, manifests, entry points and tests. Identify the expected
   behavior and operating conditions. Label unknowns.
2. Follow the main paths from input through processing and persistence to
   the observable result. Prioritize shared code, state transitions and
   changes whose failure would cost users the most. Sample large projects
   deliberately and name the paths left unexamined.
3. Compare behavior with documented contracts, callers and tests. Look for
   unreachable workflow steps, inconsistent outcomes, missing boundary cases
   and avoidable duplication. Verify a proposed simplification against real
   consumers and the project's existing helpers.
4. For each material finding, cite a file and line, explain how to reproduce
   the issue, identify its consequence and suggest a focused fix and check.
   Distinguish observed failures from deductions and untested hypotheses.
   Group related symptoms under their shared cause.

## Report and boundaries

Return a concise verdict, findings ordered by user impact, and a proposed
repair order. If no confirmed defects were found, say what was examined and
which gaps remain. Report only checks actually performed. A prior CI result
applies to its recorded revision.

Keep the audit read-only. Do not start a run, write evidence, install tools,
execute commands with side effects, commit or publish. Do not claim a delivery
gate result or approve an active implementation. Use the existing review
skill for conformance to a saved contract. Wait for authorization before
turning recommendations into edits.
