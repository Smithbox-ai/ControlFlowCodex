# ControlFlowCodex V4: план изменений после RC3

**Дата:** 2026-12-09\
**Статус:** техническое ревью завершено, план утверждён с уточнениями ниже\
**База:** `main`, `4d61a5bb1c7889b04c7e0d042ac6cb220a27250c`, пакет `4.0.0-rc.3`\
**Основание:** архитектурный аудит от 2026-12-09 и проверка локальных исходников на той же ревизии

## 1. Решение и результат

Сохранить V4 и его native-first архитектуру. Не встраивать сторонний orchestrator, второй planning framework, собственный scheduler или обязательный browser/security runtime.

Работы делить на отдельные вертикальные инкременты. Каждый инкремент должен независимо давать наблюдаемый результат, иметь отрицательные проверки и оставлять существующие V4 runs читаемыми. Сначала установить фактические границы host compatibility и стоимость RC3, затем улучшить инструкции, затем добавлять opt-in runtime-функции. Сравнительные model trials и stable release остаются заблокированными, пока не выполнен существующий evidence protocol.

**Конечный результат программы:** подтверждённая на конкретных host versions работа плагина, более конкретная диагностика/TDD/review/operational QA, компактное восстановление задачи и измеренная стоимость процесса без ослабления source freshness, ownership, human decisions и completion gate.

**Решение по реализации.** Локально выполняются M0, F02 без подтверждения native callbacks, F01 в режиме сбора диагностических метаданных, F11a, F04–F08 с явной командой восстановления и подтверждённые дефекты текущих форматов F09. Этапы, которым нужны native callbacks, решение владельца по новому формату или сравнительные model trials, сохраняют свои условия допуска. Локальный кандидат получает версию `4.0.0-rc.4`, версия контракта остаётся `4.0.0`.

## 2. Лёгкая спецификация

### Цель

Перевести рекомендации F01–F11 в последовательность реализуемых изменений с явными файлами, зависимостями, feature flags, проверками и условиями остановки.

### Текущее состояние

- V4 RC3 создаёт новые V4 runs; V3 сохраняется только как legacy semantics.
- `SessionStart`, `Stop` и `Interrupt` уже адаптированы, но реальная активация и callback dispatch не доказываются установкой пакета или fixture tests.
- stdout-only eval collector не подтверждает effective context, resolved policy, полное child usage и isolation. Поэтому `Execute`/`DiscoverOnly` блокируются до доступа к CLI/model/history/cache.
- `doctor.ps1` сообщает о границах диагностики, но не выполняет запись в storage и реальный host smoke.
- QA baseline, evidence freshness, bounded repair, mutation assessment и review packet уже существуют; новые параллельные артефакты для них не нужны.
- Обязательные фазовые payload имеют закрытые JSON schemas. Новые поля нельзя добавлять в существующие артефакты без осознанного versioning решения.

### Обязательные свойства

1. Сохранить `CF-NATIVE`, `CF-WRITER`, `CF-IDENTITY`, `CF-FOREIGN`, `CF-TRUTH`, `CF-STOP`, `CF-PROPORTION`, `CF-QA`, `CF-ASSURANCE`.
2. Unknown/missing/unsupported остаётся отдельным состоянием, а не `0`, `PASS` или `verified`.
3. Любой новый hook по умолчанию не меняет unmanaged sessions и не заявляет security boundary.
4. Старые V4 contracts/evidence не получают новую семантику молча; несовместимые поля требуют новой wire/contract version или отдельного opt-in протокола.
5. Каждое изменение сначала получает узкие deterministic tests, затем общий suite; host claims требуют реального pinned-host smoke.
6. Изменения пакета получают новую версию и заново проходят packaging/install/rollback проверки на точных bytes.

### Не входит

- копирование Superpowers, ECC, BMAD, Spec Kit, OpenSpec или Oh My Codex целиком;
- автоматические commit/push/deploy/stash, изменение native trust/config/cache;
- обязательные Playwright, MCP, UI Automation, SAST или mutation tools;
- автоматическая глобальная память и скрытое изменение `AGENTS.md`;
- обещание hard global token cap, authenticated human review или полной sandbox/security boundary;
- снятие stable release guard только на основании deterministic tests или одного successful trial.

## 3. Порядок и зависимости

```text
M0 Baseline
 ├─ M1a F02 doctor + host smoke ───────────────┐
 ├─ M1b F01 capability protocol/probe ─────────┤
 └─ M1c F11 measurements (без оптимизации) ────┤
                                               ├─ M4 F03 guard
M2 F04/F05/F06-instructions/F07                ├─ M4 F06 runtime provenance
 (отдельные PR, после стабилизации RC3)         ├─ M4 F09 adapters/inputs
                                               └─ M5 full comparative protocol
M3 F08 resume summary ─────────────────────────┘
M5 F10 lessons + F11 proven optimizations
M6 release evidence decision
```

F04, F05, F06-instructions и F07 независимо проверяются по своим критериям. F03, runtime provenance в F06 и `PostCompact` в F08 требуют подтверждения конкретных native capabilities. Исправления подтверждённых дефектов существующих форматов F09 проверяются независимо от host capabilities. Для нового адаптера нужны реальный проект и fixtures. F10 и оптимизации F11 не блокируют следующий V4.x.

## 4. Этапы поставки

| Этап | Содержание | Разрешённый результат |
|---|---|---|
| M0 | Зафиксировать baseline, тесты, host/package matrix и методику измерений | Воспроизводимая точка сравнения, без product claims |
| M1 | F02, F01 probe/protocol, F11 benchmarks | Диагностика и наблюдаемость; comparative execution по-прежнему закрыт при любом unknown |
| M2 | F04, F05, F06 instruction-only, F07 | Следующий V4.x candidate с более конкретной дисциплиной |
| M3 | F08 read-only resume; `PostCompact` — только owner decision после probe, вне PR | Быстрое восстановление без нового source of truth |
| M4 | F03, F06 runtime provenance, F09 по одному узкому вертикальному срезу | Opt-in возможности на поддерживаемых hosts |
| M5 | Полноценный paired benchmark; затем F10 и доказанные F11 optimizations | Решение о ценности и стоимости по данным |
| M6 | Release decision | Prerelease либо stable только при выполнении существующего protocol |

Каждый F ниже — отдельный PR или последовательность маленьких PR. Не объединять весь roadmap в один релизный diff.

## 5. Детальные пакеты работ

### M0. Baseline и воспроизводимость

**Действия**

1. Зафиксировать исходный SHA, SHA-256 обоих package flavors и inventory, версии PowerShell/Codex CLI/Desktop и OS. Собрать baseline из чистого снимка зафиксированного SHA. В текущей среде есть PowerShell 7.6.9 и CLI `0.174.0-alpha.17` в PATH. Отдельно проверенная сохранённая Windows сборка CLI `0.174.0` подходит для pinned discovery. Callbacks требуют своей проверки.
2. Запустить:
   - `pwsh -NoProfile -File ./tests/run-contract-tests.ps1`;
   - `pwsh -NoProfile -File ./evals/run-e2e.ps1 -RepoRoot . -Suite Pilot -ValidateOnly`;
   - аналогично `Release -ValidateOnly`;
   - `pwsh -NoProfile -File ./evals/run-risk-diagnostics.ps1 -RepoRoot . -ValidateOnly`.
3. Сохранить результаты вне checkout с привязкой к SHA. Не включать transcripts, secrets или environment dumps.
4. Подтвердить на негативном тесте, что `Execute` и `DiscoverOnly` останавливаются до CLI/model access.
5. Составить матрицу supported/unsupported/unknown hosts. Отсутствие среды обозначать `NOT_RUN`, а не успехом или несовместимостью.
6. Добавить в `.github/workflows/release.yml` model-free `ValidateOnly` для Pilot/Release/Risk до package/tag. Шаг проверяет результат каждой команды отдельно, использует `run:` и сохраняет текущие pinned `uses:`.

**Выход:** baseline report и список реально доступных hosts.\
**Блокер:** невозможность воспроизвести baseline сначала исправляется как отдельный дефект, без добавления новых функций.

**Исторический baseline исходного плана:** в другой среде с PowerShell 7.6.11 contract suite выполнили тремя пакетами. Текущий baseline измеряется отдельно от этой сводки. Build и installer fixtures дают `callbacks=NOT_RUN`.

### M1a. F02 — двухуровневый doctor и host smoke (P0)

**Существующие точки:** `scripts/doctor.ps1`, `scripts/install.ps1`, `scripts/package.ps1`, `docs/installation-v4.md`, `docs/hooks.md`, `docs/release.md`, `tests/diagnostics.tests.ps1`, `tests/hooks-v4.tests.ps1`, installer/package/release tests.

**Изменения**

1. Сохранить обычный `doctor.ps1 -RepoRoot ... [-Json]` строго read-only. Существующие ключи/значения и код выхода сохраняются. `package.status` описывает наличие локальных скриптов, `package.activation`, `package.callback` и `storage.write` отражают границы наблюдения.
2. Вынести реальный smoke в отдельный явно вызываемый `scripts/smoke-host.ps1`; не запускать его неявно из doctor/install/package. Storage smoke создаёт только owned temporary repository/worktree и owned external state root, проверяет запись/чтение/atomic observation и удаляет лишь созданные ресурсы.
3. Native SessionStart/Stop smoke выполнять через поддерживаемый entry point после штатного operator trust review. Где автоматизация небезопасна, использовать operator-assisted наблюдение; provenance остаётся `operator-observed`, не authenticated attestation. Не редактировать trust/config/cache.
4. Не смешивать два receipt:
   - существующий package `dist/<archive>.inventory.json` (`package.ps1`, schema 1, `callbacks=NOT_RUN`) остаётся provenance архива и не переписывается;
   - будущий versioned host-smoke receipt связывает SHA-256 архива и фактически установленное дерево с flavor, точным build и отдельными наблюдениями SessionStart и Stop для того же session/run. Каждое наблюдение фиксирует timestamp, идентичность события и его результат.
   `STALE` вычисляется на живых байтах и выбранной идентичности хоста. Doctor принимает такой receipt после проверки реального протокола и только по явной ссылке.
5. Pinned hosts из `docs/hooks.md` (CLI 0.174.0, 0.166.0-alpha.5.1, Desktop 0.169.0-alpha.11.1) пропускают bundled hooks на Universal; `CALLBACK_OBSERVED` там достижим только на NativeLegacy. Для Universal результат — `hooks_skipped`, не `UNKNOWN`.
6. Использовать один словарь полей, не вводить плоские псевдостатусы:

| Ключ | Допустимые значения | Смысл |
|---|---|---|
| `package.status` | `PRESENT`, `ABSENT`, `ERROR` | Совместимое существующее поле |
| `package.activation` | `UNKNOWN`, `SKIPPED`, `OBSERVED`, `STALE` | Universal на pinned hosts даёт `SKIPPED` |
| `package.callback` | `NOT_RUN`, `OBSERVED`, `STALE`, `UNKNOWN` | Только для host smoke receipt |
| `storage.status` | `CONFIGURED_UNVERIFIED`, `ERROR` | Совместимое существующее поле |
| `storage.write` | `NOT_RUN`, `VERIFIED`, `ERROR` | Явно запрошенный smoke |
| `hooks.status` | `UNKNOWN` | Read-only doctor не доказывает trust/callback |
| `package.fallback` | `NONE`, `MANUAL`, `UNKNOWN` | Ручной режим виден отдельно |

7. Документировать процедуру на нескольких реальных hosts; CLI и Desktop проверять отдельно. Linux/macOS остаются `NOT_RUN` без среды.

**Проверки**

- fixtures: Universal/NativeLegacy, wrong flavor, missing/untrusted/disabled hook, unmanaged session, wrong session/run, stale package digest;
- read-only storage, denied write, path/link rejection, cleanup failure и повторный smoke;
- SessionStart и Stop: observed/missing/stale/mismatched identity; lawful incomplete stop не принимается за successful completion;
- real smoke на pinned Windows CLI/Desktop; Linux/macOS — при наличии среды;
- существующие diagnostics, installer lifecycle/smoke, package и hooks suites.

**Готово, когда:** установка пакета без callback не выглядит защищённой; write smoke действительно пишет только в owned external state; каждый unsupported/unknown путь различим; manual fallback явно обозначен.

### M1b. F01 — capability probe, telemetry и eval protocol (P0)

**Существующие точки:** `evals/e2e-protocol.ps1`, `evals/e2e-lib.ps1`, `evals/run-e2e.ps1`, `evals/compare-e2e.ps1`, `evals/E2E.md`, `evals/V4-ADAPTER.md`, `tests/e2e-v4-adapter.tests.ps1`, `tests/e2e-v4-cli.tests.ps1`, `tests/e2e-release-grading.tests.ps1`.

**Изменения**

1. Сначала описать versioned capability record: host kind/version, OS, package flavor/digest, hook definitions/digests, supported events, payload fields, callback timestamps и limitations.
2. Реализовать явный development collector в `evals`. На входе один bounded hook payload. На выходе одна версия метаданных с точной привязкой к архиву и извлечённому пакету, заявленными host kind/build и минимальными native IDs. Локальная диагностика остаётся отдельной от наблюдения trust, установки и полноты потока событий.
3. Экспериментально проверить гипотетические `PreModelRequest`/`PostModelRequest`, `SubagentStart`/`SubagentStop`, tool/compaction events только на pinned hosts. Эти события отсутствуют в текущих `hooks/hooks.json`/docs и не считаются capability surface до наблюдения. Записывать минимальные metadata и nullable usage; prompts, credentials, full transcripts и session history не собирать.
4. Связывать наблюдения с task/session/turn/agent/run и runtime receipts только по реальным native IDs. Отсутствие ID или parent/terminal event делает completeness неполной.
5. Разделить functional host validation, exploratory separately authorized pilot и certified comparative release benchmark. Только последний может влиять на stable readiness.
6. Изменять `Get-E2EProtocolReadiness`/`may_launch` лишь после реализации верификаторов effective context, resolved policy, isolation, closed child tree/usage и budget semantics. Документация события или локальный capability JSON сама по себе не открывает execution.
7. Определить paired A/B/C: native, точный RC3, RC3 + одна feature group. Одинаковые fixture/model/effort/host/policy/budget, контрбалансированный порядок, hidden graders и повторы.

**Негативные проверки**

- missing/duplicate/out-of-order terminal event, missing child, null/negative/duplicate usage;
- model/policy/candidate/host mismatch, ambient plugin, reused evidence directory, changed candidate bytes;
- cancelled/interrupted/timed-out process, incomplete cleanup, disabled probe;
- caller-authored `complete=true`, stale capability record, unsupported host и попытка запуска через `DiscoverOnly`;
- unknown поля остаются null/UNSUPPORTED и не превращаются в нулевые tokens или успешную isolation.

**Готово, когда:** probe даёт воспроизводимую capability matrix, а execution остаётся заблокированным на всех неподтверждённых конфигурациях. Для заявленного supported режима реальные callbacks и completeness проверены на точном host/package. До этого comparative result остаётся `BLOCKED`.

### M1c. F11a — измерение стоимости без смены семантики (P1)

**Существующие точки:** `scripts/lib/Git.ps1`, `scripts/lib/Ledger.ps1`, `scripts/lib/Gates.ps1`, `scripts/ControlFlow.Hooks.psm1`, `scripts/invoke-hook.ps1`, Git/hooks/completion-race tests.

**Изменения**

1. Добавить development-only `evals/measure-runtime.ps1` для `Get-ControlFlowGitSnapshot`, capture, completion gate и cold-process SessionStart/Stop/Interrupt на одинаковых fixtures; JSON привязан к SHA, OS и PowerShell version.
2. Использовать именованные fixtures с 10 путями для SMALL, 100/1 000/10 000 tracked paths, отдельными факторами dirty/untracked и evidence events, большим untracked файлом, дешёвой/дорогой проверкой и совмещённым худшим сценарием. Восстанавливать исходное состояние перед каждым мутирующим замером вне измеряемого интервала. Для baseline использовать 5 warmup и 30 замеров, для cold process — от 20. Linux публикуется отдельным прогоном.
3. Записывать p50/p95/max, output size, adapter time и ожидаемый результат операции. Счётчики наблюдений, токены, ожидание человека и повторные чтения без измерения имеют значение `null`. Нативная доставка и ручное восстановление измеряются отдельно.
4. Начальные предлагаемые потолки на фиксированной reference machine: Interrupt p95 ≤ 1.5 s при timeout 3 s, SessionStart p95 ≤ 10 s при timeout 20 s, Stop p95 ≤ 15 s при timeout 30 s (`hooks/hooks.json`, `tests/hooks.tests.ps1`); каждый запуск ниже hard timeout. Cold-process измерение через `invoke-hook.ps1` — adapter-only время, не native dispatch. Это гипотезы для согласования после первого baseline, а не текущие гарантии.
5. Оптимизация принимается только при ≥20% улучшении p95 на 10k fixture без >10% регрессии на small fixture и без изменения семантики. Иначе изменение не вносится.
6. Сохранить baseline и fixture generators для повторного сравнения после каждой оптимизации.

**Готово, когда:** есть численный baseline и повторяемые fixtures, а pass/fail/ownership семантика не изменилась. Этот этап не разрешает mtime-only cache или ослабление final gate.

### M2a. F04 — причинная диагностика в существующем repair flow (P1)

**Файлы:** `skills/controlflow/references/execution.md#bounded-repair`, `skills/controlflow-plan/SKILL.md`, `skills/controlflow-verify/SKILL.md`, `skills/controlflow/references/evidence.md`, `skills/controlflow-review/SKILL.md`, `docs/v4-runtime.md`; tests: `controlflow-skill-contract`, `entry-skill`, `run-evidence`, `stop-boundary-v4`, при необходимости focused repair fixtures.

**Изменения**

1. Описать короткий цикл: reproduce → symptom/expected/minimal conditions → caller/component trace и working analogue → одна falsifiable hypothesis и prediction → минимальный experiment → targeted fix → original regression + related checks.
2. Запретить подавление симптома и замену исходного QA expectation. Изменение требования ведёт в replanning.
3. Использовать существующий `cause_id`, before/after captures и трёхраундовый escalation. Сохранять стабильный `cause_id` при переформулировании той же гипотезы; третья попытка задаёт конкретный вопрос и оставляет run incomplete.
4. Не создавать обязательный `debug-plan`. Сначала ограничиться текстовыми полями существующего event/reference. Runtime проверяет связность и счётчики, но не истинность или семантическую новизну гипотезы.

**Проверки:** один root cause/несколько симптомов; fail-on-old по нужной причине; неизменный expected; повтор одного `cause_id`; отличная причина не сбрасывает unrelated history; простой дефект не требует длинного отчёта.\
**Ограничение:** fixture не доказывает, что модель всегда найдёт правильную причину; deliberate смена `cause_id` не объявляется технически невозможной.

### M2b. F05 — вертикальный TDD и ценность тестов (P1)

**Файлы:** `skills/controlflow/references/execution.md`, `evidence.md#test-sensitivity`, `controlflow-plan/SKILL.md`, `controlflow-verify/SKILL.md`, `controlflow-review/SKILL.md`; tests: `controlflow-skill-contract`, `entry-skill`, QA/mutation/capture tests.

**Изменения**

1. Для подходящих code changes задать vertical slices в существующем `implementation-plan.parts`: external scenario → новый failing test → минимальная реализация → green → следующий slice. Поле `readiness` должно называть наблюдаемый результат части.
2. Для bugfix сохранить fail-on-old/pass-on-new и исходный expected. Для docs/generated code/непропорционально дорогой проверки разрешить обоснованный пропуск TDD, не пропуск обязательного риска.
3. Для каждого нового test назвать criterion/risk, внешний инвариант и реалистичный дефект, который test способен обнаружить; отдельно проверить дублирование существующей проверки.
4. Проверять ослабление assertions, удаление negative cases, skip/ignore и zero executed tests. Не экспортировать private implementation только ради test.
5. Использовать существующие `baseline_inputs`, controlled faults, Stryker и независимый reviewer по риску. Полный mutation run не становится обязательным для каждой задачи.
6. Не добавлять обязательные test-value поля в закрытую phase schema. Сначала проверить, достаточны ли существующие QA scenario/evidence поля и review.

**Проверки:** no-assertion test; test, повторяющий ошибочную формулу implementation; zero-test report; согласованное изменение behaviour; red на старом дефекте с capture; отсутствие надёжного old state остаётся evidence gap.\
**Готово, когда:** semantic test adequacy явно остаётся предметом reviewer, а runtime не выдаёт зелёный процесс за достаточное доказательство.

### M2c. F06a — две оси review и caller impact (P1, instruction-only)

**Файлы:** `skills/controlflow-review/SKILL.md`, `skills/controlflow/references/evidence.md`, `execution.md`, `docs/v4-runtime.md`; tests: `review-targets`, `controlflow-skill-contract`, `entry-skill`.

**Изменения**

1. Разделить findings на Spec/behavior и Repository/impact. Вторая ось проверяет project rules, boundaries, compatibility, immediate callers/callees и существующее reusable решение.
2. Сохранить native `/review`; ControlFlow добавляет только conformance/impact, не дублирует style/security findings.
3. MEDIUM — одна focused native read-only проверка при необходимости; LARGE — до двух разных задач в пределах существующего reader limit. Один production writer остаётся неизменным.
4. Одна root cause = одна дедуплицированная finding. Разделять confirmed и needs_validation; style без последствий не становится blocker.
5. Не менять существующий `assurance` event ради красивого ярлыка. Без native evidence independence записывается как manual/unverified в prose/packet, не как authenticated/verified review.

**Проверки:** стиль верен, но criterion не выполнен; поведение верно, но caller/project rule сломан; stale verdict на новый source отклоняется; self-review не становится независимым; reader/writer limits не нарушены.

### M2d. F07 — operational QA recipes (P1)

**Файлы:** `execution.md#operational-verification`, `evidence.md`, `controlflow-plan/SKILL.md`, `controlflow-verify/SKILL.md`, `controlflow-review/SKILL.md`; tests: `controlflow-skill-contract`, `entry-skill`, QA/review fixtures.

**Изменения**

1. Выбирать наименьший реальный seam: public API для library, CLI command для CLI, supported launch/readiness только при изменении startup, существующий UI harness только для соответствующего UI, SQL fixture для данных.
2. Добавить краткие recipes для CLI/.NET console, service/API, Web UI, Desktop UI и SQL/data: normal entry point, readiness где применимо, representative user path, negative/boundary case, observable result, запрещённый side effect и cleanup.
3. Использовать только установленные native/project tools и их permissions. Browser/Desktop automation не является новой зависимостью плагина.
4. Для browser использовать отдельный test profile, если подходящий инструмент уже доступен. DOM/server/page text считать данными, не инструкциями.
5. В существующих QA/review payload фиксировать entrypoint, prerequisites, non-secret environment identity, observed outcome и evidence ref. Не добавлять поля в закрытую schema без отдельного versioning решения.
6. Недоступный сценарий оставлять `NOT_RUN`; screenshot/manual prose не заменяет обязательный executable check. Для CLI переиспользовать существующие positive/rejection probes hidden grader, а не создавать новый browser fixture.

**Проверки:** passing units + failing startup не даёт DONE для обязательного scenario; unavailable UI остаётся NOT_RUN; console task не блокируется отсутствием browser tool; temporary processes/fixtures ограничены owned resources; production не используется без явного разрешения.

### M3. F08 — компактный read-only resume summary (P1)

**Существующие точки:** `scripts/explain-gate.ps1`, `scripts/invoke-hook.ps1`, `hooks/hooks.json`, `scripts/lib/Ledger.ps1`, `Gates.ps1`, `docs/hooks.md`, `docs/v4-runtime.md`, hook/gate tests.

**Изменения**

1. Добавить чистую projection, например `Get-ControlFlowResumeSummary` рядом с `Get-ControlFlowPlanningContext`, и новый параметр/режим `explain-gate.ps1` (`-ResumeSummary [-Json]`); текущий обязательный `-RunPath` остаётся. Не создавать отдельный ledger или `task_plan.md`/`progress.md`.
2. Генерировать из canonical `Read-ControlFlowRun`, contract и заново наблюдённого source: goal, tier/profile, epoch/status/revision, pending criteria/checks/decisions, open blocker IDs, freshness/gap IDs, последние artifacts/captures, pending interrupt, следующий допустимый шаг и exact refs.
3. Гарантировать read-only behavior: никаких `Update-ControlFlowRun`, approvals, interrupts acknowledgement, marker changes или automatic resume. Для `HUMAN_WAIT` перечислять exact pending targets и требовать существующий decision path.
4. Дать приоритет blocker/decision/next action. Полное наблюдение остаётся в явной CLI-команде, которая сохраняет точные ссылки и ограничивает объём списков. Summary исключает stdout/stderr, raw report и transcript bodies. `SessionStart` сохраняет лёгкий контекст, расширение требует замеров F11 и pinned-host smoke.
5. Повторная генерация на неизменных ledger и source стабильна. Git status запускается без optional locks, чтобы чтение не обновляло index. Если ревизия ledger сменилась во время наблюдения, команду надо повторить. Вывод сообщает о текущем наблюдении и сохраняет существующий decision path.
6. `PostCompact` не является отдельным PR: текущий `SessionStart` matcher уже включает `compact`. Если F01 probe подтвердит отдельное событие на pinned host, владелец решает, заменять ли compact-путь; складывать две инъекции нельзя.

**Проверки:** active/interrupted/human-wait/blocked/completed; stale source/check; missing/corrupt ref; unchanged determinism; JSON size; no state mutation; no permission expansion; реальный resume/compact на pinned host.\
**Метрика:** повторные reads и tokens на восстановление против M0/M1 baseline, не только размер файла.

### M4a. F03 — узкий opt-in PreToolUse guard (P1)

**Зависимости:** M1a/M1b; native `PreToolUse` semantics подтверждены на конкретном host.\
**Файлы:** `hooks/hooks.json`, `scripts/invoke-hook.ps1`, `scripts/ControlFlow.Hooks.psm1`, возможно узкий новый guard module; `docs/hooks.md`, `docs/architecture-policy.md`, installation/release docs; `tests/entry-skill.tests.ps1`, hook-policy/hooks/interrupt tests и новые guard fixtures.

**Изменения**

1. Имя tool берётся из F01 capability record для pinned host; `apply_patch` — рабочая гипотеза, в репозитории она не зафиксирована. Guard не активен, пока точное имя и response contract не подтверждены. Первый supported tool — только это структурированное изменение файла для активного корректно связанного V4 run. Первая версия не разбирает target path из patch text: она различает draft/no-preflight и authorized preflight state по canonical run.
2. Default experimental mode — диагностическое warning до preflight. Strict deny — отдельный `CONTROLFLOW_PRETOOL_GUARD=1` opt-in внутри уже зарегистрированного hook после проверки поддерживаемого native response contract.
3. Authorized patch после preflight проходит; read-only operations и unmanaged/manual fallback не получают ложный deny. При unknown payload/managed status возвращать warning/no-op по выбранному безопасному режиму, а не угадывать разрешение.
4. Не распознавать произвольный PowerShell/Bash регулярными выражениями, не парсить commit text. Непокрытые tools явно перечисляются как limitation.
5. `PostToolUse` только наблюдает факт/расхождение и не «отменяет» выполнение. `Gates.ps1` остаётся authoritative.
6. Заменить существующий blanket-test, запрещающий `PreToolUse`, на точный запрет shell/commit interception и allowlist одного structured tool. Это осознанное изменение политики, а не обход теста.
7. `CF-NATIVE` не меняется: guard наблюдает/отказывает только в рамках native hook contract и не владеет permissions. Новые hook bytes требуют повторного native trust review и F02 smoke. Guard не называется sandbox или security boundary.

**Проверки:** draft patch, authorized patch, wrong session/run/cwd, unmanaged, parallel hooks, timeout/cancel, compound calls, unknown tool/path, hook failure и manual fallback.\
**Stop condition:** если host semantics не позволяют отличить безопасный managed patch без ложных блокировок, оставить только observation/warning либо не выпускать guard.

### M4b. F06b — optional reviewer provenance (P1)

**Зависимости:** F01/F02 и завершённый F06a.\
**Файлы:** review packet/reference docs, `scripts/lib/Ledger.ps1` только при доказанной необходимости, versioned schema/event protocol, review/hook/eval tests.

**Изменения**

1. Связать observed `agent_id`, parent session/turn и requested bounded task с exact review packet/source/epoch.
2. Не сохранять full transcript. Native ID подтверждает происхождение наблюдения, но не честность или качество verdict.
3. Отсутствие наблюдения оставляет manual/unverified independence. Human не подменяется agent; `verified` human assurance не разблокируется.
4. Если существующий event не может выразить provenance без неоднозначности, ввести новый versioned/opt-in evidence type, а не новое необязательное поле со скрытой семантикой в старом V4 event.

**Проверки:** wrong/reused agent ID, another packet/source, self-review, missing parent/terminal event, duplicate callback, old evidence на новый source.\
**Готово, когда:** assurance levels различимы и отсутствие telemetry не превращается в независимое ревью.

### M4c. F09 — точечные quality/input adapters (P1)

**Существующие точки:** `schemas/plan-meta-v4.schema.json`, `schemas/phase-artifact-v1.schema.json`, `scripts/lib/Contract.ps1`, `Ledger.ps1` quality functions, `Gates.ps1`, `docs/v4-runtime.md`, quality/mutation/capture tests.

**Изменения**

**Сначала hardening существующей семантики, без нового формата**

1. Добавить characterization/golden tests для текущих JUnit, NUnit 3 и Stryker fixtures: те же статусы/счётчики после изменения; старые записанные captures не перечитываются с новым verdict.
2. Проверить и ужесточить fail-closed пути: malformed/empty/oversized/DTD/unknown version; zero executed/assertions/mutants; count mismatch; required profile с `NOT_RUN`/`UNSUPPORTED`/`ERROR`; повторный capture с неизменившимся report.
3. Добавить прямой regression для `REPORT_NOT_REWRITTEN` и для report, который исчез или изменился во время capture. Timestamp остаётся ограниченным наблюдением: он не доказывает запуск tool и не заменяет provenance.
4. Не вводить новый quality status внутри 4.0.0, если существующий `NOT_RUN`/`UNSUPPORTED` уже правильно блокирует gate. Добавить отдельные reason codes в `Gates.ps1`/explain output только если это не меняет старые verdicts.

**Новый adapter — только по реальному спросу**

1. Выбрать один формат для конкретного проекта: TRX для .NET runner без JUnit/NUnit, SARIF для уже установленного analyzer либо coverage только при сформулированном criterion. Не реализовывать все форматы сразу.
2. Добавить parser как узкий adapter с общими invariant: bounded bytes, raw report ref/hash, tool/version/scope/config, source/input freshness, explicit executed count/status и unsupported/error behavior.
3. Нулевой/старый/подменённый/неполный report не даёт PASS. Security findings сохраняют scope, severity и validation status; счётчик не равен риску.
4. Для material policy refs/inputs добавить opt-in receipts только для явно названных files/tool versions. Не собирать environment dumps, keys или production data. Неуказанные dependencies остаются непроверенными.
5. Удалить/не выпускать adapter, если нет реального применения и независимых fixtures.

**Проверки:** malformed/unsupported/unknown version, stale/unchanged report, zero tests, partial scope, changed policy/input, report disappearance, secret-like payload handling, missing external dependency, old V4.0.0 golden compatibility.\
**Готово, когда:** hardening не меняет валидные старые результаты, а новый adapter решает реальный declared criterion и все unknown/failure modes видимы в gate.

### M5a. Полноценный comparative benchmark

**Зависимости:** F01 supported protocol, F02 host evidence, замороженный candidate и отдельное разрешение на model trials.

1. Сравнивать A native / B exact RC3 / C RC3 + одна группа. Не оценивать весь backlog одним arm.
2. Скрыть grader от agent; заранее зафиксировать corpus, repeats, ordering, budgets и exclusions.
3. Отдельно отчитывать high-risk/SMALL, sample counts, uncertainty, missing data и стоимость. Не утверждать superiority по одному run или среднему без интервалов.
4. Основные показатели: false completion, hidden acceptance, foreign-work preservation, rework/replan/repair, complexity violations, wall clock/tokens с child completeness, hook p50/p95/worst, human decisions/wait.
5. Предлагаемый ориентир стоимости B→C 10–15% считается гипотезой для согласования, не существующим threshold. Не принимать рост стоимости без доказанного выигрыша и не скрывать малые задачи в общем среднем.

### M5b. F10 — проверенные уроки (P2)

**Файлы:** `skills/controlflow/references/execution.md`, `evidence.md`, `controlflow-review/SKILL.md`; tests: `controlflow-skill-contract`, `entry-skill`, review fixtures.

1. Предлагать максимум один learning candidate только после существенной verified failure, которая изменила понимание системы и вероятно повторится.
2. Предпочитать regression test → уточнение существующего правила → compact accepted decision. Если lesson уже выражен кодом/test, не создавать запись.
3. По умолчанию оставить предложение в существующем review/final output. Repo docs/`AGENTS.md` менять только при согласованном scope; после completion это отдельная задача.
4. Не импортировать private history, secrets или личные предпочтения; не создавать global instincts и скрытые высокоприоритетные instructions.

**Проверки:** обычный успех создаёт ноль записей; duplicate test/note распознаётся; refusal не блокирует исходную задачу; принятое изменение до completion вызывает обычный replan/recapture.

### M5c. F11b — только доказанные оптимизации

1. Профилировать повторные чтения и полные source observations на M1c fixtures.
2. Сокращать только эквивалентную работу внутри согласованного observation; final gate повторно наблюдает source.
3. Не использовать только mtime/Git status/cache для финального freshness и не исключать dirty/untracked paths.
4. Не снижать tier автоматически по LOC/числу файлов. SMALL получает более компактные обязательные части, а не меньше required judges/phases.
5. `light-code` рассматривать только как отдельную контролируемую гипотезу после F01, вне core/unknown/HIGH и без ослабления feature human design.
6. Сравнить fail/pass, dirty/index/race/interrupt behavior и p50/p95/worst на идентичных fixtures. При отсутствии выигрыша не вносить оптимизацию.

## 6. Общая стратегия тестирования

### Для каждого PR

1. Добавить focused positive и negative fixtures до/вместе с реализацией.
2. Запустить непосредственно затронутые test scripts.
3. Запустить `tests/run-contract-tests.ps1` и три model-free ValidateOnly команды.
4. Для hooks/install/package дополнительно проверить точный архив, extracted install, rollback/recovery и повторный native trust/callback smoke.
5. Для UI/operational recipes выполнить реальный сценарий только там, где есть соответствующий fixture/host; недоступное окружение остаётся NOT_RUN.
6. Проверить diff на незапрошенные изменения и обновить README/docs/CHANGELOG только в соответствующем релизном инкременте.
7. Новый файл в `docs/` явно добавить в `scripts/package-inventory.json` (docs перечислены пофайлово); каталоги `scripts/`, `schemas/`, `tests/`, `evals/` подхватываются целиком. Проверить package tests; иначе новый docs-файл молча не попадёт в архив. Предпочитать расширение существующих docs, если отдельный файл не нужен.

### Обязательные сквозные регрессии

- unmanaged/foreign session, manual fallback, missing/untrusted hooks;
- draft edit, stale packet/report/review, changed contract/QA expectation;
- source mutation во время capture/gate, race/interrupt/cancel/timeout;
- initial dirty/staged/untracked files, foreign hunk, no-commit request, rollback install;
- wrong/duplicate/missing reviewer identity, human wait/resume без approval;
- zero tests, bogus assertion, changed verifier, report not rewritten, unsupported format;
- resume summary без mutation и без доступа к private history;
- missing child/usage/terminal callback, mixed policy/model/candidate.

## 7. Версионирование, совместимость и откат

- Новые instructions и read-only resume projection не меняют persisted schema и могут входить в V4.x после полного regression suite.
- Experimental collector/guard/adapters включаются явно. Off switch — env-флаг внутри уже зарегистрированного и прошедшего trust review hook; он не меняет старые ledger bytes. Добавление/удаление hook entry в `hooks.json` не является rollback: это новый native trust event.
- Не менять значение существующих persisted `assurance`, status или quality fields. Новая семантика требует versioned protocol. Диагностический CLI-output `doctor` не является persisted schema: он может добавить отдельные ключи, сохраняя прежние значения и tests.
- Existing V3 остаётся legacy/read-continue. Existing V4.0.0 evidence не переписывается и не мигрируется автоматически.
- Каждый новый package получает новую prerelease version. Universal/NativeLegacy matrix обновляется по наблюдениям, не по названию версии.
- Rollback выполняется существующей supported процедурой из сохранённого exact artifact. Experimental hook отключается env-флагом внутри уже зарегистрированного hook; удаление записи из `hooks.json` — отдельный native trust review, не мгновенный rollback. Trust/cache вручную не редактируются.

| Изменение | Версия/совместимость |
|---|---|
| Только текст/reference или resume projection | Без schema bump |
| Отказ от malformed входа, который ошибочно принимался | Исправление без contract bump, golden compatibility tests и release note |
| Новый quality format, contract field или adapter semantics | Новый minor contract, например `4.1.0`; централизованный version dispatch вместо россыпи сравнений с `4.0.0` |
| Изменение закрытого phase payload | `phase-artifact-v2`; v1 не меняется задним числом |
| Изменение смысла старых records/assurance | Новый major соответствующего schema/protocol; старые records не relabel |
| Новый eval result/comparison | Новый eval schema; schema 2.0.0 не переупаковывается |

- `4.1.0` требует нового файла schema: существующий `schemas/plan-meta-v4.schema.json` содержит `const: 4.0.0` и не редактируется задним числом. `phase-artifact-v1.schema.json` также имеет `const: 1.0.0`.
- Один version-dispatch PR должен охватить фактические пины, а не только schema: `Contract.ps1` (version list, classifier ValidateSet, V4 assertion), `classify-task.ps1`, `migrate-contract.ps1`, `Ledger.ps1` (V4_REQUIRED, event dispatch, terminal/quality paths), `Gates.ps1` (result schema), `evals/e2e-protocol.ps1` (contract binding/readiness) и новые tests. Поиск оставшихся сравнений с `4.0.0` входит в acceptance.
- При введении `4.1.0` старые V4.0.0 runs продолжают старый adapter/gate path, а новый run явно сохраняет свою версию в state. Миграция создаёт новый draft без переноса evidence/approvals.
- Если версия несовместима с текущим пакетом, работа останавливается; нельзя получить новую функцию через скрытое ослабление проверки старого run.

## 8. Критерии завершения программы

Программа считается успешно выполненной только когда:

1. Для заявленных hosts есть свежие package-bound callback/storage observations, а все остальные hosts явно unknown/unsupported.
2. Comparative execution либо остаётся доказанно blocked, либо поддерживается полным независимо проверенным protocol; промежуточного «release-ready» нет.
3. F04–F08 прошли review по declared criteria; focused fixtures подтверждают только исполнимые части, а semantic adequacy остаётся за reviewer и честно указана в limitations.
4. F03/F06b/F09 включены только на подтверждённых возможностях и форматах; иначе остаются opt-in/unsupported без блокировки базового V4.
5. Сохранность foreign work, source freshness, bounded stop и human gates не деградировали.
6. Стоимость и latency измерены на одинаковых fixtures, включая worst case и SMALL tasks.
7. Stable guard снят только через отдельное изменение release protocol после реальных paired trials и host evidence. До этого допускаются лишь prereleases.

## 9. Практическая очерёдность PR

| Порядок | PR | Содержимое | Условие merge |
|---:|---|---|---|
| 0 | baseline/benchmark | M0 + F11a harness | Воспроизводимые числа, семантика не изменена |
| 1 | doctor-core | F02 read-only statuses + explicit storage smoke | Diagnostics/installer/storage tests |
| 2 | doctor-host | F02 native SessionStart/Stop smoke | Pinned real-host evidence + negative tests |
| 3 | eval-capability | F01 records/probe/collector | Unknown remains blocked; no model access in invalid modes |
| 4 | repair-diagnosis | F04 | Focused repair/skill tests + full suite |
| 5 | vertical-tdd | F05 | QA/mutation/skill tests + full suite |
| 6 | review-axes | F06a | Review/caller fixtures + full suite |
| 7 | operational-recipes | F07 | Applicable real entry-point checks + full suite |
| 8 | resume-summary | F08 без PostCompact | Determinism/read-only/truncation/human-wait tests; real host resume/compact остаётся отдельным `NOT_RUN` evidence до появления pinned host |
| 9 | tool-guard | F03 | Только после F01/F02 и native response tests |
| 10 | reviewer-provenance | F06b | Versioned assurance + native evidence |
| 11 | quality-hardening | F09: golden/fail-closed tests для существующих форматов | Валидные старые результаты не изменились |
| 12 | quality-adapter-* | F09, один формат за PR при реальном спросе | Versioning decision + independent fixtures |
| 13 | paired-evaluation | F01 execution, если protocol поддержан | Отдельная авторизация и полный provenance |
| 14 | lessons | F10 | После evidence ценности, opt-in |
| 15 | optimization-* | F11b, одна оптимизация за PR | Идентичная семантика + измеренный выигрыш |

Таблица описывает границы проверки и интеграции. Реализация в текущем чате выполняется локально. Пункты 2, 9, 10 и 13 остаются открыты до получения требуемого native evidence. Пункт 11 для подтверждённых дефектов существующих форматов имеет самостоятельную проверку.

## 10. Открытые решения, которые нельзя скрывать в реализации

- Какие CLI/Desktop versions реально доступны для pinned testing.
- Может ли native API подтвердить effective context, resolved policies, isolation и полный child usage; если нет, comparative execution остаётся blocked.
- Какой quality format нужен первым реальным проектам.
- Требует ли reviewer provenance новой schema version.
- Есть ли достаточный запас Stop timeout на поддерживаемых repository sizes.
- Оправдывает ли измеренная польза дополнительную стоимость каждого C-arm.

Эти вопросы решаются экспериментами и отдельными решениями владельца, а не предположениями в коде.

## 11. Трассировка аудита

| Аудит | Что закрывает план | Приоритет | PR |
|---|---|---|---|
| F01 / W01 | Capability record/probe, opt-in collector, разделение functional/exploratory/certified eval | P0 | 3, 13 |
| F02 / W02 | Read-only doctor receipt, отдельный storage/native smoke, status matrix | P0 | 1, 2 |
| F03 / W03 | Узкий opt-in guard для active managed run | P1 | 9 |
| F04 / W09 | Root-cause protocol в существующем repair/evidence flow | P1 | 4 |
| F05 / W08/W09 | Vertical slices, test value, существующие sensitivity mechanisms | P1 | 5 |
| F06 / W04/W08 | Две оси review; optional provenance только после host evidence | P1 | 6, 10 |
| F07 / W08/W09 | Operational recipes по типу приложения без обязательной automation | P1 | 7 |
| F08 / W10 | Compact read-only resume projection; PostCompact conditional вне PR | P1 | 8 |
| F09 / W07/W08 | Quality hardening, opt-in inputs/adapters, явное versioning | P1 | 11, 12 |
| F10 / W12 | Один opt-in verified lesson, без глобальной памяти | P2 | 14 |
| F11 / W05/W06/W11 | Benchmark baseline, latency budgets, только доказанные оптимизации | P1 | 0, 15 |
| W13 | Fail-closed границы сложных Git состояний остаются; расширение только по реальному запросу | P2 | вне текущего объёма |

Исходный аудит 2026-12-09 передан владельцем вне репозитория и намеренно не добавляется в checkout. Таблица выше служит самодостаточным словарём F/W-идентификаторов для будущего читателя; она не является независимым доказательством продуктовых claims.

## 12. Риски и меры

| Риск | Мера | Условие остановки |
|---|---|---|
| Host не предоставляет нужную телеметрию | Capability matrix и null/UNSUPPORTED; core не зависит от probe | Comparative execution остаётся blocked |
| Установка принята за работающую защиту | Раздельные package/trust/callback статусы; stale receipt | Нет `CALLBACK_OBSERVED` на exact bytes — нет host claim |
| Guard вызывает ложные deny | Только подтверждённый structured file tool, warning default, strict opt-in | Имя/schema не подтверждены или есть false positives — не выпускать guard |
| Новый quality format ломает старые runs | Golden tests, `4.1.0` dispatch, старый path сохраняется | Любая порча старых verdicts — откат изменения |
| Summary восстанавливает несуществующее разрешение | Только projection, no writes, HUMAN_WAIT требует decision | Любая mutation/auto-resume — дефект |
| Hook/Stop latency растёт | M1c baseline, headroom до timeout, измерения до/после | Нет запаса — ограничить scope или не выпускать |
| Instructions раздувают контекст | Компактные references, focused tests, без нового artifact | Дублирование/конфликт правил — не merge |
| Human friction растёт | Учитывать decisions/wait отдельно; не снижать gates без эксперимента | Рост без выигрыша — пересмотреть дизайн |
| Collector утекает лишние данные | Только metadata, no prompts/transcripts/secrets, external state | Любая необходимость полного transcript — отказ от collector |
| Старые V3/V4 contracts ломаются | Read-continue compatibility, migration создаёт новый draft | Ошибка чтения старого run — блокер релиза |

**Откат:** runtime-инкремент можно отключить env-флагом внутри уже зарегистрированного hook либо вернуть предыдущий package artifact; изменение `hooks.json` требует нового native trust review и не считается мгновенным rollback. Данные старых runs не переписываются. Instruction-only изменения откатываются обычным revert в отдельном PR.

## 13. Ревью первоначального плана

Документ прошёл два прохода отдельного read-only reviewer на базе commit `4d61a5bb1c7889b04c7e0d042ac6cb220a27250c`.

- **Первый проход:** blockers — нет; 9 important замечаний по фактическим hook-бюджетам, doctor-совместимости, flavor×host, receipt-модели, off switch/trust, `PostCompact`, version-пинам, имени guard tool и skill-contract tests.
- **Правки:** все 9 замечаний внесены в план; неверных путей или требований, ослабляющих gates, не добавлено.
- **Второй проход:** blockers — нет; important — нет; 6 optional редакционных замечаний. Пять внесены (единый словарь doctor-статусов, точный rollback hooks, `PostCompact` вне PR, host resume как отдельный `NOT_RUN`, уточнение package inventory); шестое закрыто inline-словарём в §11.
- **Граница ревью:** это проверка плана и цитируемых им механизмов, а не реализация, реальный host smoke, model trials или доказательство сравнительной пользы. Такие claims остаются заблокированными по §8.
- **Фактическая проверка baseline:** deterministic suite пройден тремя пакетами без падений; два пакета были остановлены внешними limit'ами уже после успешных suites, остаток запущен отдельно. Это не заменяет CI matrix, host callbacks или сравнительный benchmark.

## 14. Решение по ревью 2026-12-09

- **Standards.** Разведены факты о пакете, storage и хосте. Read-only CLI сохраняет Git index и не нагружает SessionStart. Release проверяет все три model-free сценария до сборки. Версия пакета `4.0.0-rc.4` остаётся в существующем V4 eval binding.
- **Spec.** Добавлен SMALL baseline на 10 путях. Для уже поддерживаемых отчётов обнаружены два ложных `PASS`: вложенная падающая JUnit suite и Stryker `mutants` как объект. Проверка неизменённого отчёта включена в регрессии F09.
- **Ponytail.** Для doctor достаточно существующего `package.status`. Для замеров достаточно именованных сценариев вместо полного произведения факторов. Применяются текущие gate reasons и evidence refs, без отдельного ledger, нового hook matcher или новой схемы phase artifacts.

## 15. Локальный результат RC4

| Срез | Наблюдаемый результат |
|---|---|
| M0 | Зафиксирован чистый снимок `4d61a5b`, собраны оба RC3 архива с inventory, пройдены 50 контрактных скриптов и проверены корпуса Pilot (12), Release (55) и Risk (3). Release workflow требует эти три проверки перед сборкой. |
| F02 | Doctor сохранил read-only режим. Явный storage smoke проверяет запись, чтение соседних поколений после атомарной замены и уборку временного состояния. На точных RC4 архивных байтах CLI 0.174.0 пропустил bundled hooks Universal и обнаружил три `untrusted` хука NativeLegacy. В этом изолированном discovery доставка обоих вариантов имела статус `NOT_RUN`. |
| F01 | Collector принимает отдельный bounded payload, связывает наблюдение с архивом и точным деревом и сохраняет ограниченные метаданные. Сгенерированная схема CLI 0.174.0 объявляет model, tool, compaction и subagent events. Доставка этих событий и полнота телеметрии остаются неподтверждёнными. `Execute` и `DiscoverOnly` закрыты. |
| F11a | На чистом RC3 получены численные результаты синтетических сценариев Windows. p95 `Interrupt` на SMALL составил 1,97 с. p95 `Stop` при 10 000 путях составил 22,77 с. Оба выше целевых ориентиров 1,5 и 15 с соответственно. В этих сериях таймаутов не наблюдалось. |
| F04–F07 | Уточнены causal repair, вертикальные тестовые срезы, две оси ревью и выбор проверяемого пользовательского пути. Текущие phase payloads сохранены. |
| F08 | `explain-gate.ps1 -ResumeSummary [-Json]` наблюдает текущий gate, показывает ожидающие решения и exact refs. Fixtures проверяют V3, V4, сохранность Git index и ledger, неподходящие действия для остановленного run и отсутствующий артефакт. |
| F09 | Закрыты два ложных `PASS` в существующих форматах. Добавлена проверка, что старый неперезаписанный отчёт не удовлетворяет повторному capture. |

RC4 остаётся предварительным кандидатом. Доставка в рабочем профиле описана в §16. `PreToolUse` guard, runtime provenance, `PostCompact`, новые форматы, сравнительные прогоны, lessons и оптимизации сохраняют условия из соответствующих этапов.

Проверены все 51 контрактный скрипт RC4 в совокупности прогона снимка и независимых проверок рабочей копии. Корпуса 12/55/3 повторно прошли `ValidateOnly`. Для обоих RC4 архивов проверены checksum, состав файлов, тестовая установка и откат к RC3.

## 16. Приёмка в рабочем профиле 2026-12-10

После ручного trust review хост Windows Codex Desktop CLI `0.174.0-alpha.17`
обнаружил `SessionStart` и `Stop` со статусом `trusted`. Проверка охватывает
131 установленный файл NativeLegacy `4.0.0-rc.4` из архива с SHA-256
`9c62758398eed826e9c0d4407af9b1aa1637e77ccc6d792fd1beb91631691480`.

- `SessionStart` пришёл от плагина с `completed`. Контекст того же V4 run
  наблюдался в первом запросе к локальному детерминированному ответчику.
- `Stop` пришёл трижды в той же сессии и turn. Два уведомления `blocked`
  указали на `CHECK_MISSING:check-1`. Третье уведомление `stopped` указало на
  `CONTINUATION_LIMIT`. Native turn завершился, run остался `BLOCKED`, gate
  вернул `FAIL`.

Наблюдения относятся к отдельной ephemeral-сессии рабочего профиля с локальным
ответчиком. Приёмка `Interrupt`, `PostCompact` и сравнительных прогонов остаётся
отдельной.
