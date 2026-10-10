---
name: orchestrating-features
description: Coordinate non-trivial features, behavior changes, APIs, integrations, and migrations through an approved contract, one implementation writer, independent correctness and architecture review, and final validation in any project.
metadata:
  version: "1.0.0"
---

# Orchestrating Features

## Purpose And Scope

Deliver the approved observable behavior with a sound, proportionate design. Correctness and architecture are separate acceptance gates: passing tests cannot compensate for misplaced responsibility, inappropriate dependencies, or needless complexity.

Use this workflow for non-trivial permanent changes. For a mechanical edit or a small bounded change that does not justify delegation, work inline under current host and project instructions; do not manufacture agents or artifacts. In the delegated workflow, the coordinator owns requirements, permissions, major decisions, evidence quality, and routing, but does not implement production changes.

Read current project instructions and any available skills relevant to the actual surface. This skill does not prescribe a language, framework, directory layout, architecture style, dependency, or toolchain command. Do not require absent skills. Host instructions and tool availability govern how roles are launched and resumed.

## Invariants

- Obtain user approval for a concise implementation plan before delegated production edits. An explicit request to execute an already agreed plan is approval.
- Preserve pre-existing work. One implementer owns all candidate edits, including tests, generated output, dependencies, configuration, and affected documentation. Never run parallel writers against one candidate.
- Investigators, reviewers, and validators do not edit the candidate. Their reports are evidence, not substitutes for source inspection or execution.
- Keep the same implementer and reviewer through rework by default. A design change or iteration count is not a reason to replace a session.
- Review correctness and design explicitly. The initial checklist is a minimum, not a ceiling on findings.
- Run the final validation ledger only after `READY_FOR_VALIDATION`. Commands sharing mutable toolchain or runtime state must not overlap.
- Freeze candidate edits during review and validation. Any subsequent edit creates a new candidate version and invalidates static acceptance and affected validation gates.
- Use logical candidate versions, not routine repository hashes, to track iterations. Do not repeatedly run Git or fingerprint the checkout merely to prove a stage transition.
- Report only observed evidence. Neither an implementation report nor green checks alone completes the feature.

## Roles And Context

| Role | Owns | Does not own |
| --- | --- | --- |
| Coordinator | User dialogue, concise contract and plan, permission boundaries, evidence index, candidate versions, session IDs, routing | Detailed implementation, a second code review, delegated production edits |
| `feature-investigator` | Source-linked facts for a bounded independent question | Edits, product choices, final design |
| `feature-implementer` | Complete candidate, internal design, generation, formatting, focused behavior proof, affected docs | Independent acceptance, unauthorized contract or scope changes |
| `feature-reviewer` | Checklist, correctness and design verdicts, final evidence verdict | Edits, final toolchain execution |
| `feature-validator` | Exact final command and runtime ledger | Edits, fixes, generation, formatting, design judgment |

Model selection belongs to role configuration, not this skill or task text.

Keep the coordinator's context small: observable requirements, material decisions, permissions, concise conclusions, and evidence links. Detailed code inspection belongs to the role using it. Read enough to scope and route work; do not duplicate each agent's investigation or demand a class-by-class plan.

For multi-stage delegated work, keep a short `local://feature-<slug>/state.md` with the approved contract and permissions, pre-existing changes, candidate version, agent IDs, current status, unresolved findings, and artifact links. Update it at stage boundaries. Role results live at `agent://<id>`, earlier exchanges at `history://<id>`, and large diffs or logs at `artifact://<id>`. Do not copy entire sources, diffs, transcripts, or logs into coordinator context. Memory and summaries are navigation aids, not current source authority.

## Permission Boundaries

Record protected contracts and any explicit permission to change them. An external contract is a real consumer boundary: a package or module API, service endpoint, protocol, serialized or persisted schema, or platform integration. A public symbol is not automatically external; inspect its consumers and compatibility obligations.

The implementer may repair internal design in the affected causal area without renewed approval when agreed behavior, protected contracts, scope, and material constraints remain intact. This includes moving behavior to its proper owner, splitting unrelated responsibilities, removing duplicated knowledge, and simplifying unnecessary abstraction.

User permission to change an affected API is part of the contract. Within that permission, migrate all affected consumers without asking again for each signature change. Permission to change one API does not authorize unrelated APIs, changed product behavior, new dependencies, destructive migration, or weakened security.

Renew approval only for changes outside granted permissions: observable behavior, protected contracts, scope, or material dependency, persistence, migration, security, platform, or architectural-boundary decisions. Internal decomposition is not automatically such a decision. If the boundary is genuinely unclear and cannot be established from source or instructions, ask one focused question before crossing it.

Existing design debt must be reported with source evidence. Repair debt needed by the feature within granted permissions; request approval for necessary repairs outside them. Report unrelated debt separately without silently expanding scope. Existing defective architecture is not a convention that must be copied.

## Stage 1: Contract And Starting State

1. Read applicable current instructions.
2. Inspect the starting state once. Record relevant pre-existing modifications and new files without overwriting or staging user work. Use version-control status/diff if appropriate, not as a recurring ritual.
3. Establish observable behavior: actor, trigger, inputs, outputs, applicable success/empty/failure states, transitions, and material lifecycle, concurrency, compatibility, security, and platform constraints. State scope and non-goals.
4. Record protected boundaries and explicit change permissions. Ask only for unresolved choices that materially affect them or acceptance.

A revision and dirty-file list are not a content baseline. Before changing a pre-modified file, retain its initial content or a recoverable snapshot so later review can distinguish existing work from this candidate. Include relevant new/untracked files. Do not hash the whole repository or collect unrelated file contents.

## Stage 2: Bounded Evidence

The coordinator performs a small initial map. Delegate investigators only for two or more genuinely independent questions that justify concurrent research; otherwise investigate the bounded question inline. Give each investigator a target, question, non-goals, and compact evidence shape.

Inspect the causal area: production entrypoint, behavior and state owners, direct dependencies and consumers, affected contracts, alternate paths, relevant tests, at most two useful existing patterns, and actual generation and validation commands. Use language-server references and implementations when available. Expand only for a named missing edge, contradiction, or material risk.

Investigators report facts, uncertainty, and existing debt with paths and symbols or line ranges. The coordinator makes material decisions without ingesting every implementation detail.

## Stage 3: Concise Plan And Approval

Present one proportionate plan containing:

- observable contract, acceptance criteria, scope, and non-goals;
- affected areas, high-level responsibilities and integration points;
- protected contracts, granted API-change permissions, and material decisions;
- short implementation sequence, evidence links, risks, and chosen tradeoffs;
- focused behavior proof and an exact final validation ledger appropriate to the surface.

Specify execution environment, command scope, and observable runtime expectations where needed. Do not prescribe every class, helper, method, or line. Add lifecycle, ownership, schema, or resource details only for actual risks; do not manufacture tables or `not applicable` sections.

Obtain approval. Subsequent internal design refinements within the permission boundaries do not invalidate it. A necessary decision outside those boundaries does.

## Stage 4: Reviewer Checklist

Start one reviewer with the observable contract, acceptance criteria, scope, permissions, applicable instructions, and neutral source-linked facts. First derive independent correctness and design checks without treating a proposed solution as the expected answer. Then consult material approved decisions where needed to check constraints; do not hide the permission boundary or require the reviewer to guess it.

Require `CHECKLIST_READY` before implementation. Resolve `NEEDS_APPROVAL` or `BLOCKED` first. The checklist must cover applicable behavioral risks and the Design Review Standard below. It is not an exhaustive architecture document or a request for the coordinator to inspect every class.

## Stage 5: Implementation

Start one implementer with the approved plan, permission boundaries, evidence links, starting state, checklist, candidate version, required generation/formatting, and focused checks. The implementer verifies facts where it changes or relies on them and owns detailed internal design.

Run required candidate-mutating steps before review. Prove the changed production behavior with a direct smoke/runtime scenario, not tests alone. Permanent tests must defend a realistic consumer-visible defect, boundary, or invariant; do not pin private decomposition or add tautological wiring tests. Update affected callers, contracts, and docs and remove obsolete in-scope paths.

Return `IMPLEMENTED` when the whole candidate and focused proof are ready; `PLAN_CONFLICT` before a necessary unauthorized change; or `BLOCKED` for an unavailable prerequisite. Include compact source-linked design decisions and existing-debt notices, not a narrative claimed as acceptance.

## Stage 6: Independent Static Review

Freeze edits and capture a neutral inventory and diff against the starting state, including new files and attribution of pre-existing changes. This may use version control or retained snapshots. The implementer's file list is a navigation aid, not the diff authority. Store large evidence in an artifact rather than coordinator context.

Resume the same reviewer with the candidate version, neutral delta, permissions, source links, changed tests, and focused behavior proof. Implementation rationale may be consulted as context, never as proof. Inspect relevant method bodies, consumers, and boundaries, not just declarations, summaries, or diff hunks.

Perform two explicit passes: correctness/completeness and architecture/code quality. Return:

- `READY_FOR_VALIDATION`: no required in-scope correction or unresolved approval remains;
- `REWORK`: required corrections fit granted permissions, including architectural corrections;
- `NEEDS_APPROVAL`: a necessary correction exceeds granted permissions;
- `BLOCKED`: unavailable evidence or overlapping changes prevent judgment.

Report unrelated debt as non-blocking `REPORT_ONLY`. An architectural defect introduced or materially compounded by the feature can block acceptance without a failing behavioral test. Do not suppress it merely because it was absent from the initial checklist.

## Design Review Standard

For every materially affected responsibility, inspect:

- **Cohesion:** independent reasons to change, unrelated responsibilities, and whether orchestration has absorbed domain, storage, transport, or presentation policy.
- **Behavior ownership:** whether a rule or operation belongs to the component holding its data, invariant, or policy rather than to consumers reconstructing it.
- **Dependency direction:** leaked implementation details, unnecessary knowledge of concrete variants, cycles, and inappropriate cross-boundary coupling.
- **Models and interfaces:** meaningful invariants, sufficient contracts, hidden mutation, ambiguous states, and callers forced to reconstruct common model behavior.
- **Duplicated knowledge:** repeated rules, type dispatch, conversions, or coordinated edits representing one concept; distinguish these from coincidentally similar code.
- **Proportionality:** necessary abstractions and extension points versus speculative frameworks, compatibility layers, redundant representations, or needless indirection.
- **Local code quality:** clear control flow and naming, explicit effects and errors, understandable state transitions, and justified resource work.
- **Project fit:** actual project constraints and sound conventions, without treating existing debt as authority or forcing a named architecture or pattern everywhere.

No line-count limit defines a god class. Show unrelated responsibilities and their coupling. A switch over variants is not inherently wrong: a common context-free model property may belong in its model contract, while presentation formatting or an operation requiring external policy may belong outside it. Judge semantics and ownership, not syntax.

Every blocking finding needs source evidence, current behavioral or maintenance impact, and a required outcome. Present coupling, misplaced responsibility, or duplicated knowledge is a valid maintenance impact even before a runtime bug appears. Speculative future requirements, taste, and pattern names alone are not blockers. Report design conclusions with source evidence even when no defect is found; an empty findings array is not evidence of a design review.

## Stage 7: Final Validation

Keep the accepted candidate frozen. Start the validator with its logical version, exact ordered ledger, environment, command scope, and runtime scenarios with explicit expected outcomes. Generation, formatting, dependency resolution, and other candidate mutations must already be settled.

The validator runs assigned commands sequentially and returns `VALIDATED`, `FAILED` for a candidate defect, or `BLOCKED` for an environment or attributable pre-existing failure. Builds, caches, logs, and disposable runtime fixtures may change; source, tests, generated source, dependencies, and configuration may not. Validation is not permission to modify the implementation.

Do not rerun an unchanged successful gate. Changes to a relevant source, test, dependency, generated artifact, configuration, or runtime prerequisite invalidate its affected gates. Suspected external edits require targeted comparison and attribution, not routine whole-checkout hashing. If external writers are expected, agree on a scoped snapshot/comparison procedure rather than claiming a logical version proves content identity.

## Stage 8: Final Verdict

Resume the same reviewer with the candidate version, confirmation that no authorized edits occurred since static acceptance, any observed external-change evidence, and the compact validation ledger. Reuse inspected evidence; do not repeat the entire review or command ledger.

Return `PASS` only when correctness and design are accepted, every acceptance criterion and material risk has appropriate evidence or an explicitly approved omission, required validation passed, and no actionable finding remains. An unexecuted runtime scenario is not a successful check.

## Rework And Session Routing

Route by ownership and permission, not by the size of a patch or the word "structural":

1. Implementation defects, design corrections, missing tests, or insufficient focused proof go to the same implementer with findings and required outcomes, not an unnecessarily prescribed patch.
2. A wrong or incomplete requirement or material coordinator decision is corrected by the coordinator first. Obtain approval only outside existing permissions, then resume the same implementer with the updated contract and resolved decisions.
3. Architectural corrections and approved API changes do not automatically create fresh sessions. The same reviewer updates applicable checks when the contract changes and reviews the new delta.
4. Every candidate edit increments its logical version, invalidates static acceptance, and returns to static review before affected final gates run again. Validation defects follow this same route; validators never fix them.
5. Replace a session only when it is unavailable or persistently fails to follow clarified requirements. Record the concrete reason. Rework count alone is insufficient, and replacing one role does not require replacing the other.

A replacement receives the current approved contract and permissions, latest candidate and neutral evidence, resolved decisions, outstanding findings, failed attempts relevant to them, and required next outcomes. Do not discard useful evidence or pass the previous author's rationale as truth. If native session resume is unavailable, use a replacement with this compact handoff and disclose the limitation.

The coordinator resolves factual disagreements from evidence. Ask the user for material product or permission decisions, not to arbitrate coding preferences. Necessary unauthorized corrections remain blockers until approved or the contract is explicitly revised.

## Completion Report

Report delivered behavior, material changed areas, architecture-review conclusions, focused runtime proof, final commands and results, reviewer `PASS`, and residual limitations or approved omissions. Distinguish non-blocking existing debt from waived requirements. Never claim that a schema-valid report, an implementation summary, or green tests alone proves completion.
