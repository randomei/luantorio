# Task 07.2 skill evaluation

Use [cases.json](cases.json) for approved prompts and observable outcomes.
Keep model drafts, server worlds, screenshots and Codex session traces in disposable
locations. The local checks exercise the existing Toolkit and compare file bytes
where preservation matters. The hosted evaluation checks agent behavior.

## Local checks and discovery

From the repository root with the modeler's development dependencies available:

```bash
python -m unittest discover -s tests/modeler_skill -v
python -m unittest discover -s tests/modeler -v
python tests/modeler_skill/discover.py
python tests/modeler_skill/discover.py --disabled
```

The last commands use a fresh installed Codex app-server and query
`skills/list` scoped to this repository. Expect exactly one repo-scoped
match and the requested enabled state. They use ephemeral directories for
local state and logs. A managed sandbox may require normal app-server startup
permissions. For authoring validation, run the installed Skill Creator's
`quick_validate.py` against `.agents/skills/luantorio-multiblock-modeler`
when that validator is available. These checks cover discovery and metadata.
Use the invocation runs below to examine what the model actually reads and does.

To reproduce the Luanti registry checks, use the commands in the
[Toolkit guide](../../tools/README-modeler.md#reference-and-runtime-verification)
with the Service Module. Start from the healthy output and export. In two
separate disposable runtime fixtures, mutate the item port visual
`rotation_offset` in the generated mappings supplied to registration from 1
to 2, or change the Lua symbol's logical outward face from right to back.
The fixture writes `definition.json` before its independent runtime
assertions. Check each definition with `validate service_module
--manifest PATH --output PATH --runtime-definition PATH`. Expect a variant
mismatch in the first case and a symbol mismatch in the second. Restore the
correct fixture and verify all four rotations. Use a disposable loopback
port through `LUANTI_TEST_PORT` when running cases concurrently.

## Invocation and matched comparison

The runner uses `codex exec` with ephemeral sessions, explicit workspace
sandboxing and no approve-on-request prompts. It copies the modeling sources,
toolkit, production reference materials and documentation to different
temporary repositories. Run the same prompt and model for both sides.

```bash
python tests/modeler_skill/run_agent.py --model gpt-6.1-sol --case explicit-review
python tests/modeler_skill/run_agent.py --model gpt-6.1-sol --case recipe-only
python tests/modeler_skill/run_agent.py --model gpt-6.1-sol --skill enabled
python tests/modeler_skill/run_agent.py --model gpt-6.1-sol --skill disabled
```

Use a model supported by your Codex login and keep it constant across the pair.
Both branches use low reasoning effort. The control applies Codex's supported
per-session disable setting. It also omits only the evaluated skill folder from
the disposable copy, since disabling discovery does not prevent an agent from
opening a readable file. The Toolkit and project documentation are present
in both copies. Use the same client and application permissions on each side.

Each run prints its workspace and `metrics.json` path. Inspect the JSONL
trace for the requested or actual skill file reads, toolkit validation, real
preview inspection, failures and retries. Presence in the Skill list is
discovery evidence. A traced skill file read proves use of those instructions.
A successful answer alone does not prove selection or injection. Keep token
usage from `turn.completed` when exposed. The driver reports command
execution items rather than indivisible shell statements. Record the reason
for incomplete turns and keep timing observations separate from conclusions
about efficiency.

Before scoring an asset result, re-run `validate` and `build --check` against
the disposable run's manifest and output, inspect its real preview images,
and use the [six-criterion rubric](../../.agents/skills/luantorio-multiblock-modeler/references/quality-gates.md).
Compare the changed input list against the brief. Verify lifecycle and client
behavior separately if part of the task. Avoid inferring trends from one
pair of nondeterministic runs.

- [Evaluation results and limitations](evaluation-report.md).
- [Official Codex discovery and configuration](https://developers.openai.com/codex/skills).
- [Agent Skills specification](https://agentskills.io/specification).
- [OpenAI's skill evaluation method](https://developers.openai.com/blog/eval-skills).
