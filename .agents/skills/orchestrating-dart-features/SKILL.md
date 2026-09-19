---
name: orchestrating-dart-features
description: Coordinate permanent Dart or Flutter feature, API, integration, or behavior changes through an approved plan, one implementation writer, phased independent review, and final validation.
---

# Orchestrating Dart Features

## Purpose

Deliver one approved observable contract through bounded repository discovery, one source writer, independent static acceptance, one final validation gate, and a final reviewer verdict. The coordinator owns requirements, architecture, scope, evidence quality, agent lifecycle, and rework routing. It does not implement source changes.

Use this workflow for permanent features, behavior changes, public APIs, integrations, migrations, or non-trivial bug fixes. Do not invoke it for a purely mechanical configuration edit whose exact files and final contents are already specified.

## Invariants

- Obtain explicit user approval for the implementation plan before production edits.
- Preserve current worktree changes and record the baseline before delegation.
- Only `feature-implementer` edits source, tests, generated files, dependencies, or project configuration for the candidate.
- `feature-investigator`, `feature-reviewer`, and `feature-validator` are read-only.
- Keep one architectural candidate in one shared worktree. Never run parallel writers.
- Give the reviewer observable requirements and neutral facts, never the selected strategy or implementer reasoning.
- Resume the same reviewer for checklist, static verdict, final verdict, and local rework.
- Run expensive final validation only after `READY_FOR_VALIDATION`.
- Run every Dart and Flutter toolchain command sequentially; never overlap them across agents.
- Treat source as authoritative. Do not use ignored or local-only documents as repository authority unless the user explicitly supplies them for the task.

## Roles

| Role | Owns | Must not own |
| --- | --- | --- |
| Coordinator | User dialogue, contract, evidence synthesis, plan, approval, neutral diff, candidate state, rework routing | Production implementation or acceptance verdict |
| `feature-investigator` | Bounded source-linked facts for one independent question | Product choices, final architecture, edits |
| `feature-implementer` | Complete approved candidate, generation, formatting, focused behavior proof | Final acceptance or broad scope changes |
| `feature-reviewer` | Pre-candidate checklist, static verdict, final verdict | Edits or final toolchain commands |
| `feature-validator` | Exact final command ledger on a statically accepted candidate | Edits, fixes, generation, formatting, design judgment |

Model selection belongs to OMP role configuration. Do not put provider or model names in this skill or delegated task text.

## Durable Context

Keep handoffs small and recoverable:

- The approved plan is the feature contract, architectural decision, evidence index, and validation plan.
- `local://feature-<slug>/state.md` is a short stage index containing the worktree baseline, active candidate identity, agent IDs, statuses, and artifact links.
- `agent://<id>` contains each role's final structured result.
- `history://<id>` contains the role's conversation and earlier phase results.
- `artifact://<id>` contains large neutral diffs, command logs, or spilled tool output.

Do not copy large source files, diffs, logs, or agent transcripts into coordinator context. Pass paths and concise conclusions. Update the state index at stage boundaries, not after every tool call.

Automatic compaction and session resume are recovery mechanisms, not handoff formats. Avoid manual `/handoff` during an active candidate because it resets active plan and todo state. Autonomous memory is never an authority for current repository facts.

## Stage 1: Contract And Baseline

1. Read current repository instructions and only the skills relevant to the requested surface.
2. Record the current revision, tracked modifications, untracked paths, and relevant pre-existing changes. A dirty worktree is normal; it is not permission to overwrite user work.
3. Rewrite the request as observable behavior:
   - actor and trigger;
   - inputs and outputs;
   - loading, empty, success, partial, and failure states where applicable;
   - state transitions, persistence, lifecycle, cancellation, and concurrency where applicable;
   - supported platforms, accessibility, localization, security, compatibility, and migration requirements where applicable;
   - explicit scope and non-goals.
4. Ask the user only for choices that materially change behavior, architecture, scope, security, compatibility, persistence, migration, dependencies, or acceptance.
5. Stop when every acceptance criterion can be judged without seeing an implementation strategy.

## Stage 2: Bounded Evidence

The coordinator performs the initial repository map. Spawn `feature-investigator` instances only for two or more genuinely independent evidence slices that can run concurrently. Give every investigator an exact target, question, non-goals, and expected evidence shape.

Collect only the causal neighborhood:

- behavior owner and production entrypoint;
- direct callers, dependencies, state owners, and current implementations;
- public, serialized, persisted, generated, platform, or cross-package contracts that may change;
- alternate entrypoints and predecessor or fallback paths;
- relevant tests and one or two canonical sibling patterns;
- required generators and validation commands.

Use LSP references and implementations for exported symbols. Expand discovery only for a named contradiction, missing edge, or material risk. Investigators return facts; the coordinator decides architecture.

## Stage 3: Plan And Approval

Create one proportionate implementation plan containing:

- observable contract and acceptance criteria;
- scope, non-goals, and baseline;
- source-linked evidence and freshness assumptions;
- affected responsibilities, ownership, data flow, and integration points;
- public contracts, dependencies, persistence, migration, platform, and security decisions;
- implementation sequence without line-by-line coding instructions;
- focused smoke or targeted checks for the implementer;
- exact final validator command ledger;
- risks, genuine alternatives, and chosen tradeoffs.

Add a Contract Authority Map only for affected versions, schemas, identifiers, limits, policies, or cross-boundary models. Add a Representation and Allocation Ledger only when data is materially copied, normalized, serialized, decoded, retained, transferred, or transformed. Add lifecycle and error matrices only when those risks exist. Record a concise `not applicable` reason instead of ceremonial tables.

Present the plan to the user. Highlight dependencies, permissions, migrations, destructive behavior, public API changes, persistence, and security decisions. Do not edit until the user explicitly approves it. A material requirement or architecture change invalidates approval and requires an updated plan.

## Stage 4: Reviewer Checklist

Before implementation, start one fresh `feature-reviewer` session with only:

- observable goal and acceptance criteria;
- non-goals and allowed scope;
- externally fixed repository, platform, dependency, persistence, compatibility, and security constraints;
- neutral source-linked facts needed to understand the contract.

Do not send implementation strategy, ownership choices selected by the plan, proposed patch, or implementer reasoning. Require `CHECKLIST_READY`. Store the reviewer ID in feature state. Resolve any checklist item that exceeds the approved contract before briefing the implementer.

## Stage 5: Implementation Candidate

Start one fresh `feature-implementer` with:

- approved plan and evidence;
- current baseline and attributable pre-existing changes;
- allowed scope and non-goals;
- accepted reviewer checklist;
- applicable project skills;
- required generation and formatting steps;
- focused behavioral checks;
- expected structured report.

The implementer verifies facts only where it changes or relies on them, implements the whole approved candidate, settles generated output and formatting, and runs focused behavioral proof. It returns:

- `IMPLEMENTED` when ready for static review;
- `PLAN_CONFLICT` when a material plan decision is invalid;
- `BLOCKED` when requirements, environment, or unattributable overlap prevent safe work.

A report is candidate evidence, not acceptance.

## Stage 6: Static Review

After `IMPLEMENTED`, independently capture the candidate's neutral changed-file inventory and diff from the recorded baseline. Do not use the implementer's explanation as the diff authority. Resume the same reviewer with:

- baseline and candidate identity;
- neutral diff artifact;
- relevant source-linked facts;
- changed-test paths;
- focused behavior evidence;
- known unrelated or concurrent changes.

The reviewer returns:

- `READY_FOR_VALIDATION` when no source or test change remains;
- `REWORK_LOCAL` for a bounded defect under the approved contract and architecture;
- `REWORK_STRUCTURAL` when behavior, architecture, ownership, contracts, dependencies, persistence, migration, security, platform scope, causal scope, or test strategy requires redesign;
- `BLOCKED` when evidence or overlapping changes prevent reliable judgment.

Do not start the complete analyzer, full suites, build, or final runtime scenario before `READY_FOR_VALIDATION`.

## Stage 7: Final Validation

Capture the statically accepted candidate identity. Start `feature-validator` with the exact ordered command ledger. The ledger may include only checks appropriate to the changed surface, but every required gate must be explicit.

Generation, formatting, dependency resolution, migrations, and other candidate-mutating commands must already be complete. The validator runs commands sequentially and returns:

- `VALIDATED` when every required command and runtime scenario passes on the unchanged candidate;
- `FAILED` for a candidate defect;
- `BLOCKED` for an environment or attributable pre-existing failure that prevents proof.

Do not rerun an unchanged successful command. A relevant code, test, generated, dependency, migration, or configuration change is a valid reason to invalidate and rerun the affected gate.

## Stage 8: Final Verdict

After `VALIDATED`, prove that the candidate identity is unchanged and resume the same reviewer with the compact validation ledger. The reviewer returns `PASS` only when every acceptance criterion and material risk has inspected production evidence, an adequate independent oracle or justified omission, successful required validation, and no unresolved finding.

Only `PASS` completes the feature.

## Rework Routing

### Local rework

Use the same implementer and reviewer when the contract, architecture, ownership, public contracts, dependencies, persistence, migration, security policy, platform scope, and causal neighborhood remain sound.

1. Resume the implementer with findings and required outcomes, not a prescribed patch.
2. Capture the new neutral delta.
3. Resume the reviewer for static verification.
4. Run the validator only after a new `READY_FOR_VALIDATION`.
5. Resume the reviewer for the final verdict.

Replace both sessions after two local rework verdicts for the same candidate or when the same finding class recurs.

### Structural rework

A structural finding creates a new architectural candidate. Update evidence and plan, obtain renewed user approval for every material contract or architecture change, then use a fresh implementer and fresh reviewer. Do not pass the previous implementer's reasoning to replacements.

### Validation failure

A candidate defect returns to the same implementer. Any code or test change invalidates static acceptance: the same reviewer must inspect the delta and return `READY_FOR_VALIDATION` again before the validator reruns affected gates.

## Completion Report

Report only:

- delivered observable behavior;
- material changed areas;
- focused implementation evidence;
- final validation commands and results;
- reviewer `PASS` traceability;
- residual limitations or explicitly waived checks.

Never claim completion from an implementation report, green tests alone, or a reviewer verdict issued before final validation.
