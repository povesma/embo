# 016-RLM-PATH-EXCLUSION - Task List

PRD and tech-design in this folder. `rlm_repl init-repo` can leave out
paths, via `.rlmignore` or flags. Code: `plugin/rlm_scripts/rlm_repl.py`;
tests: `tests/rlm/` (run with `pytest`).

## Facts to keep

- Pattern syntax is a gitignore subset: `*`, `?`, `**`, `[abc]`,
  `[!x]`, leading `/` or an inner `/` anchors to the repo root, a bare
  name matches at any depth, trailing `/` means a directory, `\`
  escapes, leading `!` negates. The last matching rule wins.
- `.rlmignore` is found by walking up from the current directory, then
  at the repo root. `--exclude-from FILE` replaces it;
  `--no-rlmignore` turns it off.
- Flags: `--exclude`, `--include` (allowlist, applied after excludes;
  an exclude always wins), `--exclude-from`, `--no-rlmignore`.
- The summary shows per-pattern counts with their source (`cli`,
  `exclude-from:<path>`, `rlmignore:<path>`).
- With no flags and no `.rlmignore`, output and state file are unchanged
  from before the feature.
- `rlm_repl.py` stays stdlib-only and must run on Python ≤ 3.12 (no
  `Path.full_match`); `pytest` is a development-only dependency.

## Done (2026-04-17)

- [X] 1.0 Pattern matcher (55 tests).
- [X] 2.0 `.rlmignore` discovery and parsing, with errors naming the
  file and line.
- [X] 3.0 The four flags, with examples in `--help`.
- [X] 4.0 One filter step for both the git and the non-git file
  discovery paths.
- [X] 5.0 Per-pattern counts in the summary.
- [X] 6.0 No change without flags (structure checks; byte-exact snapshot
  not possible because paths and times differ per run).
- [X] 7.0 README and CLAUDE.md describe `.rlmignore` and the flags.
- [X] 8.0 PRD scenarios pass on fixture repos (vendor-heavy scaled to
  1,000 files for test speed).
