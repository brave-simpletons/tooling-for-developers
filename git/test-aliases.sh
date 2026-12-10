#!/usr/bin/env bash
set -eu

config_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config_file="$config_dir/gitconfig.txt"
if command -v cygpath >/dev/null 2>&1; then
    config_file=$(cygpath -w "$config_file")
fi

printf 'Preparing temporary test directory...\n'
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/git-alias-tests.XXXXXXXX")
if command -v cygpath >/dev/null 2>&1; then
    test_dir=$(cygpath -w "$test_dir")
fi
trap 'rm -rf -- "$test_dir"' EXIT
repo="$test_dir/repo"
stdout="$test_dir/stdout"
stderr="$test_dir/stderr"
failures=0

printf 'Isolating Git configuration...\n'
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_CONFIG \
    GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_OBJECT_DIRECTORY \
    GIT_ALTERNATE_OBJECT_DIRECTORIES
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$config_file"

printf 'Initializing temporary Git repository...\n'
git -c init.defaultBranch=main init -q "$repo"
if [ ! -d "$repo/.git" ]; then
    printf 'Failed to initialize the test repository at %s\n' "$repo" >&2
    exit 1
fi

run_git() {
    status=0
    git -C "$repo" "$@" >"$stdout" 2>"$stderr" || status=$?
}

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    printf 'exit status: %s\nstdout:\n' "$status" >&2
    cat "$stdout" >&2
    printf 'stderr:\n' >&2
    cat "$stderr" >&2
    exit 1
}

record_failure() {
    printf 'FAIL: %s (exit status: %s)\n' "$1" "$status" >&2
    cat "$stderr" >&2
    failures=$((failures + 1))
}

printf 'Testing default branch lookup and logging...\n'
run_git get-default-branch
[ "$status" -eq 0 ] && [ "$(cat "$stdout")" = main ] && [ ! -s "$stderr" ] ||
    fail 'get-default-branch should return main without a warning'

run_git default-branch
[ "$status" -eq 0 ] && [ "$(cat "$stdout")" = main ] &&
    [ "$(cat "$stderr")" = '[Using Default Branch]' ] ||
    fail 'default-branch should log its use'

run_git remove-branch-override
[ "$status" -ne 0 ] || fail 'remove-branch-override should report a missing override'
git -C "$repo" config --local overrides.defaultBranch ''
run_git get-default-branch
[ "$status" -eq 0 ] && [ "$(cat "$stdout")" = main ] && [ ! -s "$stderr" ] ||
    fail 'get-default-branch should treat an empty override as unset'
git -C "$repo" config --local --unset overrides.defaultBranch

printf 'Testing branch override and warning...\n'
run_git override-default-branch integration
[ "$status" -eq 0 ] && [ "$(git -C "$repo" config --local --get overrides.defaultBranch)" = integration ] ||
    fail 'override-default-branch should set the local override'

run_git get-default-branch
[ "$status" -eq 0 ] && [ "$(cat "$stdout")" = integration ] &&
    grep -Fq '[Override: integration]' "$stderr" ||
    fail 'get-default-branch should return and warn about the override'

run_git default-branch
[ "$status" -eq 0 ] && [ "$(cat "$stdout")" = integration ] &&
    grep -Fq '[Using Default Branch]' "$stderr" &&
    grep -Fq '[Override: integration]' "$stderr" ||
    fail 'default-branch should log its use and the override'

printf 'Testing missing and empty branch names...\n'
for argument in missing empty; do
    if [ "$argument" = missing ]; then
        run_git override-default-branch
    else
        run_git override-default-branch ""
    fi
    [ "$status" -ne 0 ] && grep -Fq 'Branch name is required' "$stderr" &&
        [ "$(git -C "$repo" config --local --get overrides.defaultBranch)" = integration ] ||
        fail "override-default-branch should reject a $argument branch without changing the override"
done

printf 'Testing override removal...\n'
run_git remove-branch-override
[ "$status" -eq 0 ] || fail 'remove-branch-override should remove the override'
run_git get-default-branch
[ "$status" -eq 0 ] && [ "$(cat "$stdout")" = main ] && [ ! -s "$stderr" ] ||
    fail 'get-default-branch should return main after the override is removed'

printf 'Testing implicit and explicit branches in pullitch...\n'
run_git override-default-branch override-missing
[ "$status" -eq 0 ] || fail 'setting the branch override should succeed'
run_git pullitch
[ "$status" -ne 0 ] && grep -Fq 'override-missing' "$stderr" &&
    grep -Fq '[Using Default Branch]' "$stderr" ||
    fail 'pullitch should use the overridden branch'

run_git pullitch explicit-missing
[ "$status" -ne 0 ] && grep -Fq 'explicit-missing' "$stderr" &&
    ! grep -Fq '[Using Default Branch]' "$stderr" ||
    fail 'pullitch should use an explicit branch without resolving the default'

for alias in pullitch quick-merge quick-rebase delete-merged delete-squashed \
    clean-merged clean-squashed tidy push-up-to; do
    printf 'Testing default branch lookup failure in %s...\n' "$alias"
    run_git -c 'alias.default-branch=!exit 37' "$alias"
    [ "$status" -eq 37 ] || fail "$alias should stop when default branch lookup fails"
done

printf 'Preparing commits and a local remote...\n'
run_git remove-branch-override
[ "$status" -eq 0 ] || fail 'removing the test override should succeed'
export GIT_AUTHOR_NAME='Alias Test' GIT_AUTHOR_EMAIL='alias-test@example.invalid'
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
git init --bare -q "$test_dir/origin.git"
git -C "$repo" remote add origin "$test_dir/origin.git"
printf 'initial\n' >"$repo/tracked.txt"
git -C "$repo" add tracked.txt

printf 'Testing commit, append, reword, and shorten...\n'
run_git c
[ "$status" -ne 0 ] || fail 'c should reject a missing commit message'
run_git c 'initial commit'
[ "$status" -eq 0 ] && [ "$(git -C "$repo" log -1 --format=%s)" = 'initial commit' ] ||
    fail 'c should commit with the supplied message'
run_git c 'amended commit' --amend
[ "$status" -eq 0 ] && [ "$(git -C "$repo" log -1 --format=%s)" = 'amended commit' ] ||
    fail 'c should forward additional commit arguments'
printf 'appended\n' >>"$repo/tracked.txt"
git -C "$repo" add tracked.txt
run_git append
[ "$status" -eq 0 ] && [ "$(git -C "$repo" log -1 --format=%s)" = 'amended commit' ] &&
    [ "$(git -C "$repo" show HEAD:tracked.txt)" = "$(printf 'initial\nappended')" ] ||
    fail 'append should add staged changes without changing the commit message'
run_git reword 'new message'
[ "$status" -eq 0 ] && [ "$(git -C "$repo" log -1 --format=%s)" = 'new message' ] ||
    fail 'reword should change the commit message'
run_git reword ''
[ "$status" -ne 0 ] && [ "$(git -C "$repo" log -1 --format=%s)" = 'new message' ] ||
    fail 'reword should reject an empty message without changing the commit'
commit=$(git -C "$repo" rev-parse HEAD)
run_git shorten "$commit"
[ "$status" -eq 0 ] && [ "$(cat "$stdout")" = "$(git -C "$repo" rev-parse --short "$commit")" ] ||
    fail 'shorten should return the abbreviated commit hash'
run_git shorten not-a-commit
[ "$status" -ne 0 ] || fail 'shorten should reject an invalid revision'

printf 'Testing rename, including spaces and case-only changes...\n'
mkdir "$repo/original folder"
printf 'file\n' >"$repo/original folder/name.txt"
git -C "$repo" add 'original folder/name.txt'
git -C "$repo" commit -qm 'add rename target'
run_git rename 'original folder/name.txt' 'original folder/NAME.txt'
[ "$status" -eq 0 ] && [ -f "$repo/original folder/NAME.txt" ] &&
    [ "$(git -C "$repo" show :original\ folder/NAME.txt)" = file ] ||
    fail 'rename should support case-only changes and spaces'
run_git rename 'original folder' 'renamed folder'
[ "$status" -eq 0 ] && [ -f "$repo/renamed folder/NAME.txt" ] ||
    fail 'rename should support directories with spaces'
run_git rename missing-file destination
[ "$status" -ne 0 ] || fail 'rename should reject a missing source'
git -C "$repo" commit -qm 'rename files'

printf 'Testing push, debug, switch, and back...\n'
run_git p missing-remote
[ "$status" -ne 0 ] || fail 'p should report a missing remote'
run_git p -u origin main
[ "$status" -eq 0 ] &&
    [ "$(git -C "$repo" rev-parse HEAD)" = "$(git --git-dir="$test_dir/origin.git" rev-parse refs/heads/main)" ] ||
    fail 'p should forward arguments and push to the local remote'
run_git p
[ "$status" -eq 0 ] || fail 'p should use the configured upstream'
run_git debug status --short
[ "$status" -eq 0 ] && grep -Fq 'trace:' "$stderr" ||
    fail 'debug should enable Git tracing and execute the command'
run_git debug not-a-git-command
[ "$status" -ne 0 ] || fail 'debug should propagate command failures'
run_git back
[ "$status" -ne 0 ] || fail 'back should fail when there is no previous branch'
git -C "$repo" branch integration main
git -C "$repo" push -qu origin integration
run_git s integration
[ "$status" -eq 0 ] && [ "$(git -C "$repo" branch --show-current)" = integration ] ||
    fail 's should switch branches'
run_git back
[ "$status" -eq 0 ] && [ "$(git -C "$repo" branch --show-current)" = main ] ||
    fail 'back should switch to the previous branch'
run_git s missing-branch
[ "$status" -ne 0 ] || fail 's should reject a missing branch'

printf 'Testing pullitch with a local remote...\n'
run_git override-default-branch integration
[ "$status" -eq 0 ] || fail 'setting the branch override should succeed'
run_git pullitch
[ "$status" -eq 0 ] && [ "$(git -C "$repo" branch --show-current)" = integration ] ||
    fail 'pullitch should switch to and pull the overridden branch'
run_git pullitch main
[ "$status" -eq 0 ] && [ "$(git -C "$repo" branch --show-current)" = main ] ||
    fail 'pullitch should switch to and pull an explicit branch'
run_git remove-branch-override
[ "$status" -eq 0 ] || fail 'removing the branch override should succeed'

printf 'Testing quick-merge and quick-rebase...\n'
git -C "$repo" switch -qc merge-topic
printf 'topic\n' >"$repo/merge-topic.txt"
git -C "$repo" add merge-topic.txt
git -C "$repo" commit -qm 'merge topic'
git -C "$repo" switch -q main
printf 'main\n' >"$repo/main-change.txt"
git -C "$repo" add main-change.txt
git -C "$repo" commit -qm 'advance main'
git -C "$repo" push -q origin main
git -C "$repo" switch -q merge-topic
run_git quick-merge
[ "$status" -eq 0 ] && [ "$(git -C "$repo" branch --show-current)" = merge-topic ] &&
    git -C "$repo" merge-base --is-ancestor main HEAD ||
    fail 'quick-merge should return to the original branch and merge the default branch'
git -C "$repo" switch -qc rebase-topic main^
printf 'rebase\n' >"$repo/rebase-topic.txt"
git -C "$repo" add rebase-topic.txt
git -C "$repo" commit -qm 'rebase topic'
run_git quick-rebase main
[ "$status" -eq 0 ] && [ "$(git -C "$repo" branch --show-current)" = rebase-topic ] &&
    git -C "$repo" merge-base --is-ancestor main HEAD ||
    fail 'quick-rebase should return to the original branch and rebase on the specified branch'

printf 'Testing merged and squashed branch deletion...\n'
git -C "$repo" switch -q main
git -C "$repo" branch merged-candidate main
git -C "$repo" switch -qc unmerged-candidate
printf 'unmerged\n' >"$repo/unmerged.txt"
git -C "$repo" add unmerged.txt
git -C "$repo" commit -qm 'unmerged change'
git -C "$repo" switch -q main
run_git delete-merged main
[ "$status" -eq 0 ] && ! git -C "$repo" show-ref --verify --quiet refs/heads/merged-candidate &&
    git -C "$repo" show-ref --verify --quiet refs/heads/unmerged-candidate ||
    fail 'delete-merged should delete merged branches and retain unmerged branches'
git -C "$repo" switch -qc squash-candidate
printf 'squashed\n' >"$repo/squashed.txt"
git -C "$repo" add squashed.txt
git -C "$repo" commit -qm 'squashed change'
git -C "$repo" switch -q main
git -C "$repo" merge --squash squash-candidate >"$stdout" 2>"$stderr"
git -C "$repo" commit -qm 'squash change'
run_git delete-squashed main
! git -C "$repo" show-ref --verify --quiet refs/heads/squash-candidate &&
    git -C "$repo" show-ref --verify --quiet refs/heads/unmerged-candidate ||
    fail 'delete-squashed should delete squashed branches and retain unmerged branches'
[ "$status" -eq 0 ] || record_failure 'delete-squashed should succeed after deleting a squashed branch'

printf 'Testing clean-merged, clean-squashed, and tidy...\n'
git -C "$repo" push -q origin main
git -C "$repo" branch clean-merged-candidate main
run_git clean-merged main
[ "$status" -eq 0 ] && ! git -C "$repo" show-ref --verify --quiet refs/heads/clean-merged-candidate ||
    fail 'clean-merged should pull and delete merged branches'
for alias in clean-squashed tidy; do
    git -C "$repo" switch -qc "$alias-candidate"
    printf '%s\n' "$alias" >"$repo/$alias.txt"
    git -C "$repo" add "$alias.txt"
    git -C "$repo" commit -qm "$alias change"
    git -C "$repo" switch -q main
    git -C "$repo" merge --squash "$alias-candidate" >"$stdout" 2>"$stderr"
    git -C "$repo" commit -qm "squash $alias"
    git -C "$repo" push -q origin main
    run_git "$alias" main
    ! git -C "$repo" show-ref --verify --quiet "refs/heads/$alias-candidate" ||
        fail "$alias should pull and delete squashed branches"
    [ "$status" -eq 0 ] || record_failure "$alias should succeed after deleting a squashed branch"
done

printf 'Testing push-up-to against the local remote...\n'
git -C "$repo" switch -qc publish
printf 'publish\n' >"$repo/publish.txt"
git -C "$repo" add publish.txt
git -C "$repo" commit -qm 'publish change'
run_git push-up-to
[ "$status" -eq 0 ] &&
    [ "$(git --git-dir="$test_dir/origin.git" rev-parse refs/heads/publish)" = "$(git -C "$repo" rev-parse main)" ] ||
    fail 'push-up-to should push the default branch to the current branch on the remote'
run_git push-up-to HEAD
[ "$status" -eq 0 ] &&
    [ "$(git --git-dir="$test_dir/origin.git" rev-parse refs/heads/publish)" = "$(git -C "$repo" rev-parse HEAD)" ] ||
    fail 'push-up-to should push an explicitly supplied reference'
run_git push-up-to missing-ref
[ "$status" -ne 0 ] || fail 'push-up-to should reject a missing reference'

printf 'Testing explicit branch arguments without default lookup...\n'
for alias in pullitch quick-merge quick-rebase delete-merged delete-squashed \
    clean-merged clean-squashed tidy push-up-to; do
    run_git -c 'alias.default-branch=!exit 37' "$alias" explicit-missing
    [ "$status" -ne 37 ] && grep -Fq 'explicit-missing' "$stderr" ||
        fail "$alias should use an explicit argument without resolving the default"
done

printf 'Testing untracked stash diffs and dangling commit cleanup...\n'
printf 'first untracked\n' >"$repo/first-untracked.txt"
git -C "$repo" stash push -qu
printf 'second untracked\n' >"$repo/second-untracked.txt"
git -C "$repo" stash push -qu
run_git diff-untracked-stashed
[ "$status" -eq 0 ] && grep -Fq 'second untracked' "$stdout" ||
    fail 'diff-untracked-stashed should show untracked files from the latest stash'
run_git diff-untracked-stashed 1
[ "$status" -eq 0 ] && grep -Fq 'first untracked' "$stdout" ||
    fail 'diff-untracked-stashed should accept an explicit stash index'
run_git diff-untracked-stashed 99
[ "$status" -ne 0 ] || fail 'diff-untracked-stashed should reject a missing stash'
dangling=$(printf 'dangling\n' | git -C "$repo" commit-tree 'HEAD^{tree}')
run_git purge-dangling
[ "$status" -eq 0 ] && ! git -C "$repo" cat-file -e "$dangling" 2>/dev/null ||
    fail 'purge-dangling should remove unreachable commits'

printf 'Testing branch deletion with no candidates...\n'
repo="$test_dir/no-candidates"
git -c init.defaultBranch=main init -q "$repo"
git -C "$repo" commit --allow-empty -qm 'initial commit'
run_git delete-merged main
[ "$status" -eq 0 ] || record_failure 'delete-merged should succeed when there are no branches to delete'
run_git delete-squashed main
[ "$status" -eq 0 ] || record_failure 'delete-squashed should succeed when there are no branches to delete'

printf 'Testing deletion errors and unrelated histories...\n'
GIT_AUTHOR_NAME='' GIT_COMMITTER_NAME='' run_git delete-squashed main
[ "$status" -ne 0 ] || fail 'delete-squashed should report commit-tree failures'
git -C "$repo" switch -q --orphan unrelated
git -C "$repo" commit --allow-empty -qm 'unrelated commit'
git -C "$repo" switch -q main
run_git delete-squashed main
[ "$status" -eq 0 ] && git -C "$repo" show-ref --verify --quiet refs/heads/unrelated ||
    fail 'delete-squashed should retain branches with unrelated histories'
git -C "$repo" worktree add -q -b checked-out-merged "$test_dir/other-worktree" main
run_git delete-merged main
[ "$status" -ne 0 ] && git -C "$repo" show-ref --verify --quiet refs/heads/checked-out-merged ||
    fail 'delete-merged should report failures to delete a branch'

[ "$failures" -eq 0 ] || { printf '%s Git alias test(s) failed.\n' "$failures" >&2; exit 1; }
printf 'Git alias tests passed.\n'
