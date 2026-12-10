# Native hook integration

Codex CLI `0.174.0`, Codex `0.166.0-alpha.5.1` and Windows Desktop CLI
`0.169.0-alpha.11.1` skip bundled hooks for root AgentPlugin manifests. Explicitly
select the [NativeLegacy package flavor](release.md#explicit-native-compatibility-flavor-candidate)
to use the `.codex-plugin/plugin.json` loader path with bounded recursive
skill/MCP discovery. It does not grant hook trust. Exact native review/trust and
real callback smoke are still required; discovery alone is not callback PASS.

The supported adapter is a local PowerShell 7.4 or newer command hook;
7.6.9 is the tested version. Its definition is
`hooks/hooks.json`; command paths derive from the native `PLUGIN_ROOT` environment.
It consumes JSON on stdin and emits one JSON object on stdout. It does not parse
session transcripts or intercept commit command text.

The current native Interrupt callback supplies `turn_id`. The adapter accepts
older payloads without it. Mutable state, active pointers and the interrupt
mailbox use readers compatible with atomic generation replacement. On Windows,
existing files use `File.Replace`; transient sharing conflicts retry within
200 ms and persistent failures stay visible. This does not bypass native hook
trust or establish that a host delivered a callback.

Native callback `session_id` and `cwd` select an already active V4 run or an
existing V3 run with matching runtime and contract versions. Existing V3 runs
remain visibly `legacy_semantics`; a callback never creates a new legacy run. An absent
marker leaves the session unmanaged. A corrupt marker, invalid reference, wrong
binding, or missing identity is UNVERIFIABLE. No older v2 plan is adopted and no
foreign session is updated. A manual fallback run uses the sessionless storage
namespace. Previously saved manual runs with a native binding remain readable by
explicit run path and are ignored by native callbacks.

Markers and evidence live in the dedicated external ControlFlow state root,
not the callback's working directory. `CONTROLFLOW_STATE_ROOT`, when configured,
must be inherited by both tools and the native hook host; otherwise the default
`CODEX_HOME/controlflow` is used. Subdirectories resolve to the same physical
Git worktree; a sibling worktree or another session cannot adopt its marker.
The hook never creates project-local state or scans old project artifact folders.

Stop runs a fresh completion gate. PASS is required for completion; publishing
COMPLETED repeats the gate under the state transaction. A failed active gate
continues only within the persistent 3-identical/6-total bounds. The signature
uses contract identity, effective source identity, and sorted unmet reason codes.
Changing timestamps or wording cannot reset the repetition count.

Structured lawful stops have a reason and concrete evidence. They allow ending
the turn while keeping the task incomplete. SessionStart reloads context after
resume or compaction; it never treats reopening as a user decision to resume an
interrupted or blocked run. Interrupt stores interruption without a source scan
and never prevents cancellation or restarts the turn. A native pending-interrupt
notification persists even while a capture holds the evidence writer lock.
Readers treat an unacknowledged notification as INTERRUPTED. Explicit resumption
acknowledges that exact notification in the next atomic state revision; a later
interruption remains pending.

If a damaged ledger cannot safely receive a new revision, the adapter returns
`continue: false` with a visible BLOCKED/UNVERIFIABLE warning. It cannot certify
the model's final wording. Fix the observation/state problem and obtain an
explicit user decision before resuming; never label such a turn DONE.

Installation and enabling a plugin do not grant hook trust. Review the current
hooks in CLI `/hooks` or Desktop Settings > Hooks. Native Codex may require a
new review when bundled files change even if the hook declarations are unchanged.
The plugin does not change global feature flags, sandbox rules, permissions, or
trust lists. Missing/untrusted/disabled hooks require `-ManualFallback` at run
creation and a direct completion-gate call before final claims; report the weaker
automatic guarantee. Cloud orchestration does not support all local command
hooks, even when tools execute locally.

Deterministic protocol tests and actual native host integration are separate.
Tests can prove JSON decisions, state isolation, counters, and recovery. Actual
CLI/Desktop callback evidence must record the enabled definition, callback event,
session binding, native continuation, lawful stop, and interruption behavior.
An E2E run using manual fallback is not proof of automatic Stop enforcement.

For host acceptance, retain the archive checksum and file inventory, and
compare them with the actual installed package tree. Record the exact host kind
and build, flavor and the trust status shown by that host. After the operator's
native trust review, observe SessionStart and Stop on the same disposable
session and bound run. Record their outcomes separately, including a lawful
incomplete Stop. Treat a changed archive, installed tree or build as requiring
fresh verification. Package-side `callbacks=NOT_RUN` remains an archive fact.
The explicit storage smoke checks disposable state separately. The development
collector in [evals](../evals/V4-ADAPTER.md) records bounded metadata and leaves
callback provenance unverified.

## Plan Mode

Start and save the run outside native Plan Mode. For an active run, record an
authorized `PLAN_MODE` stop before switching, or plan in a separate native
thread. In Codex `0.169.0-alpha.11.1`, the [Stop payload builder](https://github.com/openai/codex/blob/rust-v0.169.0-alpha.11.1/codex-rs/core/src/hook_runtime.rs#L431-L443)
uses the [approval policy](https://github.com/openai/codex/blob/rust-v0.169.0-alpha.11.1/codex-rs/core/src/hook_runtime.rs#L1076-L1084)
for `permission_mode`; it does not identify collaboration Plan Mode. If a host
explicitly reports `permission_mode=plan`, the adapter pauses only an active run.
It preserves an existing lawful stop and leaves completed runs untouched in
that callback. Normal completion checks still detect changed evidence.

Sources: [Codex hooks](https://learn.chatgpt.com/docs/hooks) and
[portable plugin packaging](https://developers.openai.com/plugins/build/plugins).

## V4 assurance and host limits

V4 HUMAN_WAIT is a lawful incomplete stop; SessionStart cannot resume it. Manual
decisions bind exact current artifacts/epoch/intent/policy; verified mode blocks
without a trusted receipt verifier. Hashes, local human=true and app-server
serverRequest/resolved do not authenticate consent. Repeated valid completed Stop
callbacks are idempotent; stale completion becomes BLOCKED without reopening.

All matching native hooks are additive and may execute concurrently. Register
ControlFlow lifecycle hooks once per session. Copying the plugin handler into
user or project hooks can contend for the same ledger, and native Stop gives
`continue: false` precedence over other hooks' continuation requests. A Stop
continuation prompt is generated by the host and carries no user decision.
Cloud orchestration does not support local/plugin command hooks.
Adapter tests simulate payloads and do not prove actual host callback dispatch.

Pending human targets and first stop source persist across other stop reasons.
Repeated interrupt notices preserve the original unacknowledged boundary. The
fast path uses last-observed source and can conservatively reject unobserved
legitimate carried edits; it does not perform Git/source hashing inside Interrupt.
