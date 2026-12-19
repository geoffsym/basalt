# Local fork management for ~/Projects/basalt (excluded from git via .git/info/exclude).
# Rebuilds the throwaway `local` integration branch from `upstream/main` + active topic branches.

branches_file := ".agents/skills/local-fork/branches.txt"

default: list-topics

# List active topic branches configured for the `local` octopus merge
list-topics:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Current HEAD: $(git rev-parse --abbrev-ref HEAD) ($(git rev-parse --short HEAD))"
    echo "Active topic branches ({{branches_file}}):"
    while IFS= read -r br; do
        [[ -z "$br" || "$br" =~ ^[[:space:]]*# ]] && continue
        if git show-ref --verify --quiet "refs/heads/$br"; then
            printf "  %-28s %s\n" "$br" "$(git log -1 --oneline "$br")"
        else
            printf "  %-28s MISSING!\n" "$br" >&2
            exit 1
        fi
    done < "{{branches_file}}"

# Fetch upstream/main, recreate `local` via octopus merge of active topic branches, build libfp4q_cuda.so, and run sanity tests
sync-local:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! git diff --quiet || ! git diff --cached --quiet; then
        echo "error: working tree has uncommitted changes; commit or stash before running sync-local" >&2
        exit 1
    fi
    mapfile -t branches < <(grep -Ev '^[[:space:]]*(#|$)' "{{branches_file}}" || true)
    for br in "${branches[@]}"; do
        if ! git show-ref --verify --quiet "refs/heads/$br"; then
            echo "error: topic branch '$br' listed in {{branches_file}} does not exist locally" >&2
            exit 1
        fi
    done
    echo "== Fetching upstream..."
    git fetch upstream
    echo "== Resetting 'local' to upstream/main ($(git rev-parse --short upstream/main))..."
    git checkout -B local upstream/main
    for br in "${branches[@]}"; do
        echo "== Merging topic branch: $br"
        if ! git merge --no-edit "$br"; then
            if [[ -z "$(git diff --name-only --diff-filter=U)" ]]; then
                echo "== Applied recorded rerere resolution for $br"
                git commit --no-edit
            else
                echo "error: unresolved merge conflict merging '$br'; resolve, commit (rerere will record it), then re-run sync-local" >&2
                exit 1
            fi
        fi
    done
    if [[ -f tools/convert/fp4q_cuda.cu ]]; then
        echo "== Building tools/convert/libfp4q_cuda.so..."
        (cd tools/convert && nvcc -O3 -fmad=false -arch=sm_120 -I../../include -Xcompiler -fPIC --shared -o libfp4q_cuda.so fp4q_cuda.cu)
    fi
    echo "== Running converter parity & checkpoint sanity tests..."
    if [[ -f tools/convert/test_fp4q_cuda.py ]]; then
        python3 -m unittest discover -s tools/convert -p "test_fp4q_cuda.py"
    fi
    if [[ -f tools/convert/test_fp8_mxfp8_fp4q.py ]]; then
        python3 -m unittest discover -s tools/convert -p "test_fp8_mxfp8_fp4q.py"
    fi
    python3 -m unittest discover -s tools/convert -p "test_checkpoint.py"
    python3 -c 'import subprocess, sys; sys.path.insert(0, "tools"); import check_file_lines as c; diff = set(subprocess.check_output(["git", "diff", "--name-only", "--diff-filter=d", "upstream/main...HEAD"], text=True).splitlines()); bad = [x for x in c.problems(c.ROOT, c.tracked(c.ROOT), (c.ROOT / "THIRD_PARTY_LICENSES").read_text()) if x.split(":", 1)[0] in diff]; sys.exit("\n".join(bad) if bad else 0)'
    echo "== Ready: branch '$(git rev-parse --abbrev-ref HEAD)' at $(git rev-parse --short HEAD) (working tree clean)"

# Run the full converter unit test suite and repository lint checks
test-convert:
    #!/usr/bin/env bash
    set -euo pipefail
    tools/check_platform_boundary.sh
    tools/check_stderr_logging.sh
    tools/check_cu_includes.sh
    python3 tools/check_file_lines.py
    python3 tools/flags/gen.py --check
    python3 -m unittest discover -s tools/convert -p "test_*.py"
