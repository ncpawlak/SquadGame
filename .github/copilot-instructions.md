# Copilot instructions

## 3D animation and movement QA before a PR

Before opening a PR, run `./tools/anim-qa.ps1` when the change touches any path in `tools/anim_qa_paths.json` (3D soldier
models, animation clips and their build tools, the rifle rig, pilot/AI movement, combat, the 3D arena or match viewer). Run it
from a desktop session so it can render the frame sheets and clips.

- The script decides from the changed paths (vs `main`) and skips itself on unrelated work such as franchise UI, sim or data
  changes; don't force it there.
- It fails on pose findings not in `tests/baselines/anim_qa_baseline.json`. Look at the frame sheets in
  `results/anim_qa/<stamp>/shots/` (new findings come first, the bad frame is framed in red) and fix the cause.
- Only accept a finding with `-UpdateBaseline` when it is intended or a known issue tracked elsewhere, and write why in the
  baseline entry's `note`.
- Mention the result in the PR description (pass, or which findings were accepted and why). It can't judge feel: say so when
  the change is about timing or weight rather than broken poses.
