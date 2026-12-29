#!/usr/bin/env bash
set -u

TOOLS=$(cd "$(dirname "$0")" && pwd) || exit 1
fixture=$(mktemp -d "${TMPDIR:-/tmp}/test-git-hooks.XXXXXX") || exit 1
trap 'rm -rf "$fixture"' EXIT
export SCAN_SENSITIVE_DIR="$fixture/lists"
mkdir "$SCAN_SENSITIVE_DIR" || exit 1
repo="$fixture/repo"
git init -q -b main "$repo" &&
  git init -q --bare "$fixture/remote" &&
  cd "$repo" &&
  git config user.name test &&
  git config user.email test@example.com &&
  git config core.hooksPath .githooks &&
  git remote add fixture "$fixture/remote" &&
  mkdir -p .githooks tools &&
  cp "$TOOLS/scan-sensitive.sh" tools/ || exit 1

FAILED=0
assert() {
  if [ "$2" = "$3" ] && [[ "$4" = *"${5:-}"* ]]; then
    printf 'PASS: %s\n' "$1"
  else
    printf 'FAIL: %s (expected=%s actual=%s)\n%s\n' "$1" "$2" "$3" "$4"
    FAILED=1
  fi
}
for hook in pre-commit pre-push; do
  if [ -x "$TOOLS/../.githooks/$hook" ]; then
    cp "$TOOLS/../.githooks/$hook" .githooks/ || exit 1
  else
    printf 'FAIL: 実行可能な %s がない\n' "$hook"
    FAILED=1
  fi
done

sample='AK''IAABCDEFGHIJKLMNOP'
printf '%s\n' "$sample" > data
git add data || exit 1
out=$(git commit -qm sensitive 2>&1); code=$?
assert 'pre-commit は検出時にコミットを拒否する' 1 "$code" "$out" 'data:1: AWS_KEY'
[[ "$out" != *"$sample"* ]]
assert 'pre-commit は検出値を出さない' 0 "$?" ''
printf 'clean\n' > data
git add data || exit 1
mkdir "$SCAN_SENSITIVE_DIR/sensitive-allow.txt" || exit 1
out=$(git commit -qm invalid 2>&1); code=$?
assert 'pre-commit は検査エラーでもコミットを拒否する' 1 "$code" "$out" 'scan-sensitive:'
rmdir "$SCAN_SENSITIVE_DIR/sensitive-allow.txt" || exit 1
out=$(git commit --allow-empty -qm initial 2>&1); code=$?
assert 'pre-commit は検出なしならコミットを許可する' 0 "$code" "$out"

out=$(git push -q fixture main:trunk 2>&1); code=$?
assert 'pre-push は origin/main がなくても最初の push を許可する' 0 "$code" "$out"
git branch clean || exit 1
printf '%s\n' "$sample" > data
git add data && git commit --no-verify -qm sensitive || exit 1
printf 'clean\n' > data
git add data && git commit -qm remove || exit 1
out=$(git push -q fixture main:trunk 2>&1); code=$?
assert 'pre-push は途中で追加から削除された検出値も拒否する' 1 "$code" "$out" 'data:1: AWS_KEY'
[[ "$out" != *"$sample"* ]]
assert 'pre-push は検出値を出さない' 0 "$?" ''
out=$(git push -q fixture main:new-sensitive-branch 2>&1); code=$?
assert 'pre-push は検出値を含む新規ブランチも拒否する' 1 "$code" "$out" 'data:1: AWS_KEY'
out=$(git push -q fixture clean:clean 2>&1); code=$?
assert 'pre-push は検出なしの新規ブランチを許可する' 0 "$code" "$out"
mkdir "$SCAN_SENSITIVE_DIR/sensitive-allow.txt" || exit 1
out=$(git push -q fixture clean:scan-error 2>&1); code=$?
assert 'pre-push は検査エラーでも push を拒否する' 1 "$code" "$out" 'scan-sensitive:'
rmdir "$SCAN_SENSITIVE_DIR/sensitive-allow.txt" || exit 1
out=$(git push -q fixture clean:multi-a main:multi-b 2>&1); code=$?
assert 'pre-push は同時に送る2つ目の ref も検査する' 1 "$code" "$out" 'data:1: AWS_KEY'
out=$(git push -q fixture clean:update 2>&1); code=$?
assert 'pre-push は検出なしのブランチを作れる' 0 "$code" "$out"
git update-ref refs/remotes/fixture/stale main || exit 1
out=$(git push -q fixture main:update 2>&1); code=$?
assert 'pre-push は古い追跡 ref があっても送信先の位置から検査する' 1 "$code" "$out" 'data:1: AWS_KEY'
git update-ref -d refs/remotes/fixture/stale || exit 1
mkdir "$SCAN_SENSITIVE_DIR/sensitive-allow.txt" || exit 1
out=$(git push -q fixture :clean 2>&1); code=$?
assert 'pre-push はブランチ削除を検査せず通す' 0 "$code" "$out"
rmdir "$SCAN_SENSITIVE_DIR/sensitive-allow.txt" || exit 1

git checkout -q clean &&
  git add .githooks &&
  git commit --allow-empty -qm hooks || exit 1
out=$("$TOOLS/new-bolt.sh" hooks-active 42 2>&1); code=$?
assert 'hook が有効な worktree の作成は成功する' 0 "$code" "$out"
[[ "$out" != *core.hooksPath* ]] || FAILED=1
git config --local --unset core.hooksPath || exit 1
out=$("$TOOLS/new-bolt.sh" hooks-unset 42 2>&1); code=$?
assert 'hooksPath が未設定なら有効化を案内する' 0 "$code" "$out" 'git config core.hooksPath .githooks'
printf '#!/bin/sh\nexit 0\n' > "$(git rev-parse --git-common-dir)/hooks/pre-commit" &&
  chmod +x "$(git rev-parse --git-common-dir)/hooks/pre-commit" || exit 1
out=$("$TOOLS/new-bolt.sh" hooks-legacy 42 2>&1); code=$?
assert '.git/hooks を使っていれば既存の hook から呼ぶ案内をする' 0 "$code" "$out" '既存の hook'
[[ "$out" != *'git config core.hooksPath .githooks'* ]] || FAILED=1
/bin/rm -f "$(git rev-parse --git-common-dir)/hooks/pre-commit"
git config --local core.hooksPath custom-hooks || exit 1
out=$("$TOOLS/new-bolt.sh" hooks-custom 42 2>&1); code=$?
assert '別の hooksPath があれば既存 hook から呼ぶ案内をする' 0 "$code" "$out" '既存の hook'
[[ "$out" != *'git config core.hooksPath .githooks'* ]] || FAILED=1
assert '別の hooksPath を維持する' custom-hooks "$(git config core.hooksPath)" ''

[ "$FAILED" -eq 0 ] && echo 'ALL TESTS PASSED' || { echo 'TESTS FAILED'; exit 1; }
