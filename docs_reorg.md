# Luantorio Documentation Modularization and Context Optimization

## Objective

Reorganize the existing Luantorio technical documentation to reduce unnecessary context consumption in single-agent and multi-agent Codex workflows.

This is a documentation-only refactoring task. Do not change gameplay, architecture contracts, runtime behavior, registered identifiers, recipes, assets, or test behavior.

## Requirements

### 1. Analyze the existing documentation

Inspect:

- `AGENTS.md`
- `Luantorio Technical Architecture.md`
- Existing task specifications and verification reports
- Repository documentation references
- Custom agent definitions and orchestration policies
- The repository-local modeling skill

Identify duplicated information, subsystem boundaries, cross-references, and global invariants.

### 2. Modularize the architecture documentation

Create `docs/architecture/` with a concise `README.md` serving as the architecture index.

Use the following proposed subsystem structure, adjusting boundaries where justified by the existing implementation:

- `core.md`
- `storage.md`
- `transport.md`
- `energy.md`
- `fluids.md`
- `multiblock.md`
- `machines.md`
- `materials.md`
- `metallurgy.md`
- `tools.md`
- `mining.md`
- `agriculture.md`
- `modeling.md`
- `warfare.md`
- `verification.md`

Preserve all existing technical information, API contracts, numerical values, examples, compatibility requirements, verification evidence, and limitations.

Split large subsystem documents further only when necessary.

Maintain a clear canonical source for each architectural contract. Avoid duplicating complete contracts across documents.

### 3. Optimize AGENTS.md

Keep AGENTS.md focused on:

- Global coding conventions.
- Mandatory architectural invariants.
- Resource ownership and conservation.
- Persistence and compatibility requirements.
- Protection and automation requirements.
- Verification rules.
- Agent orchestration and escalation policies.
- Documentation navigation and selective loading instructions.

Move subsystem-specific implementation details into the appropriate architecture documents.

Target approximately 8–12 KiB, but do not sacrifice important global instructions merely to reach the target.

Preserve all existing multi-agent configuration and orchestration rules.

### 4. Enable selective context loading

The architecture index must identify:

- Each document's responsibilities.
- Relevant implementation files.
- Public APIs.
- Subsystem dependencies.
- Related verification reports.

Instruct agents to read only the architecture documents relevant to their assigned task and follow additional references when needed.

Do not require every agent to load the entire architecture documentation.

Update custom agent instructions only where necessary to support this workflow.

### 5. Preserve documentation compatibility

Replace the original monolithic architecture document with a concise compatibility index linking to the new canonical documents.

Update repository references, relative paths, section links, screenshot links, and modeling skill references as necessary.

Preserve externally referenced legacy section anchors where practical.

Do not maintain a duplicate full copy of the monolithic documentation.

### 6. Verification

Verify that:

- All original architectural sections are accounted for.
- No technical contracts or numerical values were lost or unintentionally changed.
- All relevant local documentation links resolve.
- Existing verification evidence remains accessible.
- Custom agent configurations remain valid.
- No production code, generated assets, or test behavior changed.

Use deterministic scripts for document inventory, link validation, and migration coverage checks where practical.

Follow the existing agent orchestration policy. Avoid unnecessary delegation and expensive model escalation.

## Deliverables

Report:

- Final documentation structure.
- Mapping of original sections to new documents.
- Before-and-after file sizes.
- AGENTS.md size reduction.
- Estimated context reduction for representative tasks.
- Updated documentation references.
- Verification results.
- Unresolved issues and migration limitations.

Distinguish measured file sizes and token counts from estimates. Do not claim subscription usage savings without actual usage evidence.
