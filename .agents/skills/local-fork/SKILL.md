---
name: local-fork
description: >-
  Workflow and safety rules for managing Geoff's throwaway `local` integration branch and single-topic
  upstream PR branches in `~/Projects/basalt`. Activate whenever fixing a conversion blocker reported by
  `basalt-convert`, adding or retiring a converter topic branch, or rebuilding the `local` branch via `just sync-local`.
---

# Basalt Local Converter Fork & Topic-Branch Workflow

`~/Projects/basalt` serves two distinct roles that must stay cleanly separated:

1. **Routine conversions (external, read-only):** `~/Projects/basalt-convert` runs `tools/convert/convert.py` directly from this checkout and requires `HEAD` to be on a clean **`local`** branch. When a conversion fails, that pipeline stops immediately without modifying this repository.
2. **Intentional fixes & upstream PRs (here in Antigravity):** Each fix or optimization lives on its own single-topic branch cut from `upstream/main` (one topic per upstream PR), and `local` is rebuilt from scratch as a throwaway octopus merge of `upstream/main` + [branches.txt](./branches.txt) via `just sync-local`.

> **Note:** `/.agents/` and `/justfile` are intentionally untracked and excluded via `.git/info/exclude` so they survive branch switches and never appear in `git status`, upstream PR diffs, or `tools/check_file_lines.py`.

---

## Hard Safety Admission Bar (Zero Quality-Degradation Rule)

Converted packs published from `local` serve **112k+ monthly Hugging Face downloads** without per-pack KLD runs (`llmswap bench` catches crashes, NaNs, tier fallbacks, and draft-acceptance collapse, **not** subtle precision loss).

A topic branch may **ONLY** be added to [branches.txt](./branches.txt) and merged into `local` if it is suitable for upstreaming and fits one of two **provably quality-neutral** categories:

1. **Bit-identical speedups** (e.g., `convert-cuda-fp4q`): Verified byte-for-byte identical (`np.testing.assert_array_equal` / full-pack SHA-256) against upstream's reference path. Zero bytes changed = zero quality risk.
2. **Fail-closed format / shard-layout readers** (e.g., `convert-hc-side-file`): Admits a valid community checkpoint layout that previously raised a hard `ConvertError`, while preserving every upstream `ck.need(...)` name, dtype, shape, and completeness assertion.
   - **NEVER** silently skip, drop, zero-pad, or guess missing/unexpected tensors.
   - **NEVER** carry experimental quantization math, altered scale selection, or lossy rounding tweaks in `local`.

---

## Procedure: Adding or Updating a Fix

1. **Never commit directly on `local`.** `just sync-local` resets `local` with `git checkout -B local upstream/main` on every run; any commit made only on `local` will be orphaned.
2. **Check upstream first** (per `AGENTS.md` / `CONTRIBUTING.md`):
   - Search open issues and PRs on `jesdga95/basalt` (`gh pr list -R jesdga95/basalt`, `gh issue list -R jesdga95/basalt`) to avoid duplicate work.
   - Fetch latest upstream (`git fetch upstream`).
3. **Work on a single-topic branch off `upstream/main`:**
   ```bash
   git checkout -b convert-<short-topic> upstream/main
   ```
   - Follow `CONTRIBUTING.md` (stateless comments, no hardware/personal names in comments or commit messages, commit title `convert: what it does`, never amend or force-push shared PR branches).
   - Add or extend a unit test in `tools/convert/test_*.py` proving the fix (and bit-exact parity if touching any data path).
   - Run `just test-convert` (or the relevant unit tests + `tools/check_*.sh` + `python3 tools/check_file_lines.py`).
4. **Register the branch (if new) in [branches.txt](./branches.txt):**
   Add `convert-<short-topic>` on its own line.
5. **Always leave the repo back on `local` via `just sync-local`:**
   ```bash
   just sync-local
   ```
   This resets `local` to `upstream/main`, merges all branches in [branches.txt](./branches.txt), compiles `tools/convert/libfp4q_cuda.so`, and runs `test_fp4q_cuda.py`, `test_checkpoint.py`, and `check_file_lines.py`. Once it prints `Ready: branch 'local'`, Geoff can immediately retry the waiting conversion session.

---

## Procedure: Retiring a Merged or Dropped Branch

When an upstream PR merges into `jesdga95/basalt` (or you decide to drop a topic branch):

1. Remove its line from [branches.txt](./branches.txt).
2. Run `just sync-local` (fetches `upstream/main`, which now includes the merged PR, and rebuilds `local` from the remaining branches).
3. Delete the retired local branch (`git branch -d convert-<short-topic>`).
