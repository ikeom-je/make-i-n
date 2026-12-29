#!/usr/bin/env bash
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/dir-access.sh"
FAILED=0
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/dir-access.XXXXXX") || exit 1
TEST_ROOT=$(cd "$TEST_ROOT" && pwd -P)
trap 'rm -rf "$TEST_ROOT"' EXIT
export HOME="$TEST_ROOT/home"
export DIR_ACCESS_DIR="$TEST_ROOT/lists"
export DIR_ACCESS_CLAUDE_SETTINGS="$TEST_ROOT/settings/settings.local.json"
mkdir -p "$HOME/x" "$DIR_ACCESS_DIR" "$TEST_ROOT/settings" \
  "$TEST_ROOT/app/private" "$TEST_ROOT/app-x" "$TEST_ROOT/other" "$TEST_ROOT/日本語"
MANAGED="$TEST_ROOT/settings/dir-access.managed.json"

assert() {
  local desc="$1" expected="$2" actual="$3" output="$4" substr="${5:-}"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $desc (exit: expected=$expected actual=$actual)"
    printf '%s\n' "$output"
    FAILED=1
    return
  fi
  if [ -n "$substr" ] && [[ "$output" != *"$substr"* ]]; then
    echo "FAIL: $desc (output missing: $substr)"
    printf '%s\n' "$output"
    FAILED=1
    return
  fi
  echo "PASS: $desc"
}

equal() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$actual" = "$expected" ]; then
    assert "$desc" 0 0 "$actual"
  else
    assert "$desc (expected: $expected)" 0 1 "$actual"
  fi
}

run() {
  OUT=$(/bin/bash "$SCRIPT" "$@" 2>"$TEST_ROOT/stderr")
  CODE=$?
  ERR=$(cat "$TEST_ROOT/stderr")
}

reset_lists() {
  : > "$DIR_ACCESS_DIR/allowlist.txt"
  : > "$DIR_ACCESS_DIR/denylist.txt"
}

json_assert() {
  local desc="$1" filter="$2" file="${3:-$DIR_ACCESS_CLAUDE_SETTINGS}" code
  jq -e "$filter" "$file" >"$TEST_ROOT/jq-output" 2>&1
  code=$?
  assert "$desc" 0 "$code" "$(cat "$TEST_ROOT/jq-output")"
}

run
assert "引数なしは使い方" 1 "$CODE" "$ERR" Usage
run unknown
assert "不明なサブコマンドは使い方" 1 "$CODE" "$ERR" Usage
run args unknown
assert "不明なCLIは使い方" 1 "$CODE" "$ERR" Usage
run allowed
assert "allowed の引数不足" 3 "$CODE" "$ERR"
run check extra
assert "余分な引数は拒否" 1 "$CODE" "$ERR"

run check
assert "存在しないリストは空" 0 "$CODE" "$OUT"
equal "空の check 出力" "" "$OUT"
reset_lists
for invalid in relative /x/../y / '~' '~/' '///' "$HOME" "$HOME/" \
  '/a/*' '/a/)' '/a/space here' '/a/ok rx' '/a/ok rw extra' \
  '/a/~/x' '/a/$x' '/a/!' '/a/\\x' '/a/[x]' '/a/;x' '/a/`x`' $'/a/\001' $'/a/\177'; do
  printf '# heading\n%s\n' "$invalid" > "$DIR_ACCESS_DIR/allowlist.txt"
  run check
  assert "不正な allow: $invalid" 1 "$CODE" "$ERR" "allowlist.txt:2:"
  run allowed "$TEST_ROOT/app"
  assert "リスト不正なら allowed は3: $invalid" 3 "$CODE" "$ERR"
done
printf '# heading\n%s/app\000 rw\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run check
assert "NUL文字を黙って取り除かない" 1 "$CODE" "$ERR" 'allowlist.txt:2:'
reset_lists
printf '%s rw\n' "$TEST_ROOT/app" > "$DIR_ACCESS_DIR/denylist.txt"
run check
assert "deny の第2欄は禁止" 1 "$CODE" "$ERR" "denylist.txt:1:"
reset_lists
printf '~/x\n' > "$DIR_ACCESS_DIR/allowlist.txt"
for bad_home in '' relative '/tmp/space here' '/tmp/~bad'; do
  OUT=$(HOME="$bad_home" /bin/bash "$SCRIPT" check 2>"$TEST_ROOT/stderr"); CODE=$?
  assert "不正な HOME: $bad_home" 1 "$CODE" "$(cat "$TEST_ROOT/stderr")"
done

reset_lists
printf ' \t## app\n\t~/x/\t # comment\n%s//./x rw\n%s/app/./ rw\n%s/日本語\n' \
  "$HOME" "$TEST_ROOT" "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run check
assert "コメント・タブ・非ASCII・正規化" 0 "$CODE" "$OUT"
equal "重複はrwにまとめる" "$(printf 'allow-rw %s/x\nallow-rw %s/app\nallow-read %s/日本語' "$HOME" "$TEST_ROOT" "$TEST_ROOT")" "$OUT"
run allowed "$HOME//./x/new/"
equal "allowed も正規化する" rw "$OUT"
assert "正規化した allowed の終了値" 0 "$CODE" "$ERR"
OUT=$(HOME="$HOME/" /bin/bash "$SCRIPT" check 2>"$TEST_ROOT/stderr"); CODE=$?
assert "HOME 末尾スラッシュ" 0 "$CODE" "$OUT" "allow-rw $HOME/x"
mkdir -p "$TEST_ROOT/v1..v2"
printf '%s/v1..v2' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run check
assert "要素内の .. と改行なし最終行" 0 "$CODE" "$OUT" "allow-read $TEST_ROOT/v1..v2"

reset_lists
printf '%s/app rw\n%s/app/private\n%s/app-x\n%s/missing\n%s/plain\n' \
  "$TEST_ROOT" "$TEST_ROOT" "$TEST_ROOT" "$TEST_ROOT" "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
printf 'fixture\n' > "$TEST_ROOT/plain"
printf '%s/app\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run check
assert "deny優先と存在しないallowは警告のみ" 0 "$CODE" "$ERR" '警告'
equal "同一と配下を除外し要素境界を守る" "$(printf 'allow-read %s/app-x\ndeny %s/app' "$TEST_ROOT" "$TEST_ROOT")" "$OUT"
equal "check の標準出力に警告を混ぜない" "${OUT#*警告}" "$OUT"
run allowed "$TEST_ROOT/app/new/deep"
assert "未作成のdeny配下" 2 "$CODE" "$ERR"
equal "deny 表示" deny "$OUT"
run allowed "$TEST_ROOT/app-x/new"
assert "denyと似た名前のallow" 0 "$CODE" "$ERR"
equal "read 表示" read "$OUT"
run allowed "$TEST_ROOT/other"
assert "リスト外の終了値" 1 "$CODE" "$ERR"
equal "none 表示" none "$OUT"
for invalid in relative / '~/' '/x/../y' '/x/*'; do
  run allowed "$invalid"
  assert "allowed の不正な入力: $invalid" 3 "$CODE" "$ERR"
done

reset_lists
ln -s loop "$TEST_ROOT/loop"
printf '%s/loop\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run check
assert "循環リンクのallowは警告して除外" 0 "$CODE" "$ERR" '警告'
equal "循環リンクのallowは出力しない" "" "$OUT"
reset_lists
ln -s "$TEST_ROOT/app" "$TEST_ROOT/alias"
printf '%s/alias rw\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
printf '%s/app\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run check
equal "実パスのdenyでsymlink allowを除外" "deny $TEST_ROOT/app" "$OUT"
run allowed "$TEST_ROOT/alias/new/deep"
assert "未作成パスもsymlinkを解決してdeny" 2 "$CODE" "$ERR"
printf '%s/alias\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run allowed "$TEST_ROOT/app/new"
assert "deny側のsymlinkも実パスで比較" 2 "$CODE" "$ERR"
ln -s "$TEST_ROOT/plain" "$TEST_ROOT/file-alias"
printf '%s/plain\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run allowed "$TEST_ROOT/file-alias"
assert "ファイルのsymlinkもdeny" 2 "$CODE" "$ERR"
ln -s "$TEST_ROOT/not-created" "$TEST_ROOT/dangling"
printf '%s/not-created\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run allowed "$TEST_ROOT/dangling/new"
assert "リンク先が未作成でもdeny" 2 "$CODE" "$ERR"

reset_lists
printf '%s/app\n%s/app/private rw\n' "$TEST_ROOT" "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run allowed "$TEST_ROOT/app/private/new"
equal "該当allowにrwがあればrw" rw "$OUT"
printf '%s/app/private\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run args codex
assert "denyがallowの配下なら警告" 0 "$CODE" "$ERR" 'Codex'
equal "無効なrwエントリをargsに含めない" "" "$OUT"
printf '%s/other rw\n' "$TEST_ROOT" >> "$DIR_ACCESS_DIR/allowlist.txt"
run args codex
equal "codexはrwのみ" "--add-dir $TEST_ROOT/other" "$OUT"
run args agy
equal "agyは全allow" "--add-dir $TEST_ROOT/app --add-dir $TEST_ROOT/other" "$OUT"
reset_lists
for cli in codex agy; do
  run args "$cli"
  assert "空args $cli の終了値" 0 "$CODE" "$ERR"
  equal "空args $cli は改行も出さない" 0 "$(/bin/bash "$SCRIPT" args "$cli" | wc -c | tr -d ' ')"
done

reset_lists
printf '~/x rw\n%s/app\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
printf '%s/app/private\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
printf '{"other":{"keep":true},"permissions":{"allow":["Bash(custom)","Read(~/x)"],"deny":["Edit(manual)"],"additionalDirectories":["/manual"],"ask":["Bash(ask)"]}}\n' > "$DIR_ACCESS_CLAUDE_SETTINGS"
run sync
assert "sync 成功と再起動案内" 0 "$CODE" "$OUT" '/permissions'
json_assert "手書きルールと他キー保持" '.other.keep and .permissions.ask == ["Bash(ask)"] and (.permissions.allow | index("Bash(custom)")) and (.permissions.deny | index("Edit(manual)"))'
json_assert "~/ と // のRead/Edit書式" "(.permissions.allow | index(\"Read(~/x/**)\")) != null and (.permissions.allow | index(\"Edit(~/x)\")) != null and (.permissions.allow | index(\"Edit(~/x/**)\")) != null and (.permissions.allow | index(\"Read(/$TEST_ROOT/app)\")) != null and (.permissions.allow | index(\"Read(/$TEST_ROOT/app/**)\")) != null and ([.permissions.allow[] | select(startswith(\"Edit(/$TEST_ROOT/app\"))] | length) == 0"
json_assert "rwのみadditionalDirectories" ".permissions.additionalDirectories == [\"/manual\",\"$HOME/x\"]"
json_assert "denyはRead/Editと配下" "(.permissions.deny | index(\"Read(/$TEST_ROOT/app/private)\")) != null and (.permissions.deny | index(\"Read(/$TEST_ROOT/app/private/**)\")) != null and (.permissions.deny | index(\"Edit(/$TEST_ROOT/app/private)\")) != null and (.permissions.deny | index(\"Edit(/$TEST_ROOT/app/private/**)\")) != null"
json_assert "手書きと同じルールは管理しない" '(.allow | index("Read(~/x)")) == null and (.deny | length) == 4 and (.additionalDirectories | length) == 1' "$MANAGED"
before=$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")
managed_before=$(cat "$MANAGED")
run sync
equal "再syncで設定に重複なし" "$before" "$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")"
equal "再syncで管理記録も不変" "$managed_before" "$(cat "$MANAGED")"
mkdir -p "$TEST_ROOT/bin"
REAL_MV=$(command -v mv)
export REAL_MV
cat > "$TEST_ROOT/bin/mv" <<'EOF'
#!/usr/bin/env bash
if [[ "${2:-}" = */new.managed ]]; then exit 1; fi
exec "$REAL_MV" "$@"
EOF
chmod +x "$TEST_ROOT/bin/mv"
printf '%s/other rw\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
OUT=$(PATH="$TEST_ROOT/bin:$PATH" /bin/bash "$SCRIPT" sync 2>"$TEST_ROOT/stderr"); CODE=$?
assert "管理記録の反映失敗は終了1" 1 "$CODE" "$(cat "$TEST_ROOT/stderr")"
equal "途中失敗で設定を復元" "$before" "$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")"
equal "途中失敗で管理記録を復元" "$managed_before" "$(cat "$MANAGED")"
printf '%s/other rw\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run sync
json_assert "前回の生成分を入れ替える" "(.permissions.allow | index(\"Read(~/x/**)\")) == null and (.permissions.allow | index(\"Read(~/x)\")) != null and (.permissions.allow | index(\"Read(/$TEST_ROOT/other)\")) != null and .permissions.additionalDirectories == [\"/manual\",\"$TEST_ROOT/other\"]"
: > "$DIR_ACCESS_DIR/allowlist.txt"
run sync
json_assert "allowを空にすると管理分だけ削除しdenyを保持" '.permissions.allow == ["Bash(custom)","Read(~/x)"] and .permissions.additionalDirectories == ["/manual"] and (.permissions.deny | length) == 5'
before=$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")
managed_before=$(cat "$MANAGED")
OUT=$(DIR_ACCESS_JQ="$TEST_ROOT/no-jq" /bin/bash "$SCRIPT" sync 2>"$TEST_ROOT/stderr"); CODE=$?
assert "jqが無ければ失敗" 1 "$CODE" "$(cat "$TEST_ROOT/stderr")" jq
equal "jq失敗で設定不変" "$before" "$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")"
equal "jq失敗で管理記録不変" "$managed_before" "$(cat "$MANAGED")"
printf '{invalid\n' > "$DIR_ACCESS_CLAUDE_SETTINGS"
run sync
assert "不正JSONではsync失敗" 1 "$CODE" "$ERR"
equal "不正JSONは上書きしない" '{invalid' "$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")"
equal "不正JSONでも管理記録不変" "$managed_before" "$(cat "$MANAGED")"
for invalid_json in '' null '[]' '{"permissions":false}' '{"permissions":{"allow":false}}' '{} {}'; do
  printf '%s' "$invalid_json" > "$DIR_ACCESS_CLAUDE_SETTINGS"
  run sync
  assert "不正な設定形式を拒否: $invalid_json" 1 "$CODE" "$ERR"
  equal "不正な設定を保持: $invalid_json" "$invalid_json" "$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")"
  equal "不正な設定で管理記録不変: $invalid_json" "$managed_before" "$(cat "$MANAGED")"
done
printf '%s\n' "$before" > "$DIR_ACCESS_CLAUDE_SETTINGS"
for invalid_json in '' null '[]' '{"deny":[1]}' '{} {}'; do
  printf '%s' "$invalid_json" > "$MANAGED"
  run sync
  assert "不正な管理記録を拒否: $invalid_json" 1 "$CODE" "$ERR"
  equal "不正な管理記録で設定不変" "$before" "$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")"
  equal "不正な管理記録を保持" "$invalid_json" "$(cat "$MANAGED")"
done
export DIR_ACCESS_CLAUDE_SETTINGS="$TEST_ROOT/new-settings/settings.local.json"
reset_lists
run sync
assert "設定がなければ新規作成" 0 "$CODE" "$ERR"
json_assert "新規設定はJSONオブジェクト" 'type == "object"'

mkdir -p "$TEST_ROOT/settings-link" "$TEST_ROOT/settings-target"
printf '{"model":"keep"}\n' > "$TEST_ROOT/settings-target/settings.local.json"
ln -s ../settings-target/settings.local.json "$TEST_ROOT/settings-link/settings.local.json"
export DIR_ACCESS_CLAUDE_SETTINGS="$TEST_ROOT/settings-link/settings.local.json"
printf '%s/app rw\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run sync
assert "リンク設定へのsync" 0 "$CODE" "$ERR"
equal "設定の相対symlinkを保持" ../settings-target/settings.local.json "$(readlink "$DIR_ACCESS_CLAUDE_SETTINGS")"
json_assert "リンク先の設定を更新" ".model == \"keep\" and .permissions.additionalDirectories == [\"$TEST_ROOT/app\"]" "$TEST_ROOT/settings-target/settings.local.json"
json_assert "管理記録はリンク先と同じ場所" ".additionalDirectories == [\"$TEST_ROOT/app\"]" "$TEST_ROOT/settings-target/dir-access.managed.json"
equal "リンク元に管理記録を作らない" no "$([ -e "$TEST_ROOT/settings-link/dir-access.managed.json" ] && echo yes || echo no)"
before=$(cat "$DIR_ACCESS_CLAUDE_SETTINGS")
managed_before=$(cat "$TEST_ROOT/settings-target/dir-access.managed.json")
printf '%s/other rw\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
OUT=$(PATH="$TEST_ROOT/bin:$PATH" /bin/bash "$SCRIPT" sync 2>"$TEST_ROOT/stderr"); CODE=$?
assert "リンク先更新も途中失敗を検知" 1 "$CODE" "$(cat "$TEST_ROOT/stderr")"
equal "途中失敗でもsymlinkを保持" ../settings-target/settings.local.json "$(readlink "$DIR_ACCESS_CLAUDE_SETTINGS")"
equal "途中失敗でリンク先を復元" "$before" "$(cat "$TEST_ROOT/settings-target/settings.local.json")"
equal "途中失敗でリンク先管理記録を復元" "$managed_before" "$(cat "$TEST_ROOT/settings-target/dir-access.managed.json")"
: > "$DIR_ACCESS_DIR/allowlist.txt"
run sync
json_assert "リンク経由の再syncで管理分を除去" '.model == "keep" and .permissions.additionalDirectories == []' "$TEST_ROOT/settings-target/settings.local.json"
ln -s "$TEST_ROOT/not-yet/settings.local.json" "$TEST_ROOT/settings-link/new.json"
export DIR_ACCESS_CLAUDE_SETTINGS="$TEST_ROOT/settings-link/new.json"
run sync
assert "未作成リンク先に設定を作る" 0 "$CODE" "$ERR"
equal "未作成リンク先でもsymlink保持" "$TEST_ROOT/not-yet/settings.local.json" "$(readlink "$DIR_ACCESS_CLAUDE_SETTINGS")"
json_assert "未作成リンク先のJSON" 'type == "object"' "$TEST_ROOT/not-yet/settings.local.json"

repo="$TEST_ROOT/repo"
mkdir -p "$repo/.agents"
git -C "$repo" init -q
git -C "$repo" -c user.email=test@example.invalid -c user.name=test -c commit.gpgsign=false commit -q --allow-empty -m fixture
printf '%s/app rw\n' "$TEST_ROOT" > "$repo/.agents/allowlist.txt"
git -C "$repo" worktree add -q -b fixture "$TEST_ROOT/linked"
mkdir -p "$TEST_ROOT/linked/.agents"
printf '%s/other\n' "$TEST_ROOT" > "$TEST_ROOT/linked/.agents/denylist.txt"
printf '%s/app\n' "$TEST_ROOT" > "$repo/.agents/denylist.txt"
OUT=$(unset DIR_ACCESS_DIR DIR_ACCESS_CLAUDE_SETTINGS; cd "$TEST_ROOT/linked" && /bin/bash "$SCRIPT" check 2>"$TEST_ROOT/stderr"); CODE=$?
assert "worktree既定のリスト配置" 0 "$CODE" "$OUT"
equal "allowはメイン・denyは現在のworktree" "$(printf 'allow-rw %s/app\ndeny %s/other' "$TEST_ROOT" "$TEST_ROOT")" "$OUT"
OUT=$(unset DIR_ACCESS_DIR DIR_ACCESS_CLAUDE_SETTINGS; cd "$TEST_ROOT/linked" && /bin/bash "$SCRIPT" sync 2>"$TEST_ROOT/stderr"); CODE=$?
assert "worktree既定の設定配置" 0 "$CODE" "$(cat "$TEST_ROOT/stderr")"
json_assert "設定は現在のworktreeに作る" ".permissions.additionalDirectories == [\"$TEST_ROOT/app\"]" "$TEST_ROOT/linked/.claude/settings.local.json"
equal "メインの設定を作らない" no "$([ -e "$repo/.claude/settings.local.json" ] && echo yes || echo no)"
/bin/mv -f "$repo/.agents/allowlist.txt" "$TEST_ROOT/allow.bak"
mkdir -p "$repo/.agent"; printf '%s/app rw\n' "$TEST_ROOT" > "$repo/.agent/allowlist.txt"
OUT=$(unset DIR_ACCESS_DIR DIR_ACCESS_CLAUDE_SETTINGS; cd "$TEST_ROOT/linked" && /bin/bash "$SCRIPT" check 2>&1); CODE=$?
assert "旧パスの allowlist だけがあると止める" 1 "$CODE" "$OUT" '.agents/allowlist.txt'
/bin/rm -r "$repo/.agent"; /bin/mv -f "$TEST_ROOT/allow.bak" "$repo/.agents/allowlist.txt"

reset_lists
mkdir -p "$TEST_ROOT/linkapp"
ln -s "$TEST_ROOT/other" "$TEST_ROOT/linkapp/out"
printf '%s/linkapp\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run allowed "$TEST_ROOT/linkapp/out/file"
equal "allowlist 内のリンクが外を指すと none" none "$OUT"
assert "リンクで外へ出る allowed の終了値" 1 "$CODE" "$ERR"
run allowed "$TEST_ROOT/linkapp/file"
equal "allowlist 内の通常パスは read" read "$OUT"
ln -s "$TEST_ROOT/other" "$TEST_ROOT/alias2"
printf '%s/alias2\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run allowed "$TEST_ROOT/other/file"
equal "リンクの allow エントリは実パス側の直接指定を許可しない" none "$OUT"
run allowed "$TEST_ROOT/alias2/file"
equal "リンクの allow エントリ経由は read" read "$OUT"

reset_lists
ln -s "$HOME" "$TEST_ROOT/homelink"
printf '%s/homelink\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run check
assert "HOME を指すリンクの allow はエラー" 1 "$CODE" "$ERR"

reset_lists
ln -s "$HOME" "$TEST_ROOT/homesym"
mkdir -p "$HOME/.ssh"
printf '~/.ssh\n' > "$DIR_ACCESS_DIR/denylist.txt"
OUT=$(HOME="$TEST_ROOT/homesym" /bin/bash "$SCRIPT" allowed "$HOME/.ssh/id" 2>"$TEST_ROOT/stderr"); CODE=$?
equal "HOME がリンク経由でも実パスで deny" deny "$OUT"
assert "リンク経由 HOME の deny 終了値" 2 "$CODE" "$(cat "$TEST_ROOT/stderr")"

reset_lists
mkdir -p "$TEST_ROOT/seq"
export DIR_ACCESS_CLAUDE_SETTINGS="$TEST_ROOT/seq/settings.local.json"
printf '{}\n' > "$DIR_ACCESS_CLAUDE_SETTINGS"
printf '%s/app\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
run sync; assert "連続 sync の1回目" 0 "$CODE" "$ERR"
run sync; assert "連続 sync の2回目" 0 "$CODE" "$ERR"
json_assert "連続 sync 後にルールが入っている" "(.permissions.allow // []) | map(select(contains(\"$TEST_ROOT/app\"))) | length == 2"
: > "$DIR_ACCESS_DIR/allowlist.txt"
run sync; assert "エントリ削除後の sync" 0 "$CODE" "$ERR"
json_assert "連続 sync 後に消したエントリのルールが残らない" "(.permissions.allow // []) | map(select(contains(\"$TEST_ROOT/app\"))) | length == 0"

reset_lists
mkdir -p "$TEST_ROOT/sub/secret-dir"
ln -s "$TEST_ROOT/sub/./secret/" "$TEST_ROOT/sub/bypass"
printf '%s/sub\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/allowlist.txt"
printf '%s/sub/secret\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run allowed "$TEST_ROOT/sub/bypass"
equal "リンク先の . と末尾 / を正規化して deny" deny "$OUT"

reset_lists
mkdir -p "$TEST_ROOT/locked"; chmod 000 "$TEST_ROOT/locked"
printf '%s/locked\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run allowed "$TEST_ROOT/locked/file"
equal "検索権限の無い deny ディレクトリでも判定できる" deny "$OUT"
chmod 755 "$TEST_ROOT/locked"

reset_lists
rm -f "$DIR_ACCESS_DIR/denylist.txt"; ln -s "$TEST_ROOT/missing-list" "$DIR_ACCESS_DIR/denylist.txt"
run check
assert "リンク切れの denylist はエラー" 1 "$CODE" "$ERR"
rm -f "$DIR_ACCESS_DIR/denylist.txt"

reset_lists
run allowed "$HOME"
assert "allowed に HOME 全体は不正" 3 "$CODE" "$ERR"

reset_lists
ln -s "$TEST_ROOT/not-created/" "$TEST_ROOT/dangling-slash"
printf '%s/dangling-slash\n' "$TEST_ROOT" > "$DIR_ACCESS_DIR/denylist.txt"
run allowed "$TEST_ROOT/not-created/secret"
equal "末尾 / 付きのリンク切れ deny も実パスで効く" deny "$OUT"

reset_lists
export DIR_ACCESS_CLAUDE_SETTINGS="$TEST_ROOT/seq/perm.json"
printf '{}\n' > "$DIR_ACCESS_CLAUDE_SETTINGS"; chmod 600 "$DIR_ACCESS_CLAUDE_SETTINGS"
run sync
equal "sync は設定ファイルのパーミッションを保つ" 600 "$(stat -f %Lp "$DIR_ACCESS_CLAUDE_SETTINGS" 2>/dev/null || stat -c %a "$DIR_ACCESS_CLAUDE_SETTINGS")"

[ "$FAILED" -eq 0 ] && echo "ALL TESTS PASSED" || { echo "TESTS FAILED"; exit 1; }
