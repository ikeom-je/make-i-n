#!/usr/bin/env bash
# tools/new-bolt.sh のテスト。フィクスチャの git リポジトリ上で実行し、
# gh は PATH 上のスタブに差し替えて実際の GitHub 通信をしない。
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/new-bolt.sh"
FAILED=0

assert() { # <desc> <expected_exit> <actual_exit> <output> [expected_substring]
  local desc="$1" expected="$2" actual="$3" output="$4" substr="${5:-}"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $desc (exit: expected=$expected actual=$actual)"; echo "--- output ---"; echo "$output"
    FAILED=1; return
  fi
  if [ -n "$substr" ] && ! printf '%s' "$output" | grep -qF "$substr"; then
    echo "FAIL: $desc (output missing: $substr)"; echo "--- output ---"; echo "$output"
    FAILED=1; return
  fi
  echo "PASS: $desc"
}

make_fixture_repo() { # $1 にフィクスチャの git リポジトリを作る
  local d="$1"
  mkdir -p "$d"
  git -C "$d" init -q -b main
  mkdir -p "$d/docs/work"
  cat > "$d/docs/work/README.md" <<'EOF'
## intent.md ミニテンプレート

```markdown
# intent: <topic>

プロファイル: standard(docs/process/workflows.md から選ぶ)

- 解きたい課題:(1〜3行。誰が何に困っているか)
- この bolt でやること:(スコープ。1トピックに絞る)
- やらないこと:
- 完了の定義:(何ができたらこの bolt を閉じるか)
```
EOF
  git -C "$d" add -A
  git -C "$d" -c user.email=t@t -c user.name=t commit -q -m init
}

# ケース1: issue番号ありでブランチ・worktree・intent.mdが作られる
t=$(mktemp -d); make_fixture_repo "$t/repo"
out=$(cd "$t/repo" && "$SCRIPT" my-topic 42 2>&1); code=$?
assert "issue番号ありで exit 0" 0 "$code" "$out"
assert "ブランチ名に issue番号を含む" 0 "$code" "$out" "bolt/42-my-topic"
[ -f "$t/repo/.worktree/42-my-topic/docs/work/my-topic/intent.md" ] && echo "PASS: intent.md 生成" || { echo "FAIL: intent.md 未生成"; FAILED=1; }
grep -q "Issue: #42" "$t/repo/.worktree/42-my-topic/docs/work/my-topic/intent.md" 2>/dev/null && echo "PASS: intent.md に Issue 番号記載" || { echo "FAIL: Issue 番号未記載"; FAILED=1; }
rm -rf "$t"

# ケース2: gh の無い環境(NEW_BOLT_NO_GH でシミュレート)ではローカル命名にフォールバックする
t=$(mktemp -d); make_fixture_repo "$t/repo"
out=$(cd "$t/repo" && NEW_BOLT_NO_GH=1 "$SCRIPT" local-topic 2>&1); code=$?
assert "gh 無し・issue番号無しで exit 0" 0 "$code" "$out"
assert "ブランチ名は日付・issue番号なし" 0 "$code" "$out" "bolt/local-topic"
[ -f "$t/repo/.worktree/local-topic/docs/work/local-topic/intent.md" ] && echo "PASS: フォールバック時も intent.md 生成" || { echo "FAIL: フォールバック時に intent.md 未生成"; FAILED=1; }
rm -rf "$t"

# ケース3: topic 省略は Usage を出して exit 1
t=$(mktemp -d); make_fixture_repo "$t/repo"
out=$(cd "$t/repo" && "$SCRIPT" 2>&1); code=$?
assert "topic 省略で exit 1" 1 "$code" "$out" "Usage"
rm -rf "$t"

# ケース4: topic に不正文字(空白・スラッシュ)は exit 1
t=$(mktemp -d); make_fixture_repo "$t/repo"
out=$(cd "$t/repo" && "$SCRIPT" "foo/bar" 2>&1); code=$?
assert "topic にスラッシュを含むと exit 1" 1 "$code" "$out"
out=$(cd "$t/repo" && "$SCRIPT" "foo bar" 2>&1); code=$?
assert "topic に空白を含むと exit 1" 1 "$code" "$out"
rm -rf "$t"

# ケース5: issue番号が数字以外は exit 1
t=$(mktemp -d); make_fixture_repo "$t/repo"
out=$(cd "$t/repo" && "$SCRIPT" my-topic abc 2>&1); code=$?
assert "issue番号が数字以外だと exit 1" 1 "$code" "$out"
rm -rf "$t"

# ケース6: gh がある(スタブ)が非対話環境(stdin が tty でない)では
# プロンプトでハングせずローカル命名にフォールバックする
t=$(mktemp -d); make_fixture_repo "$t/repo"
mkdir -p "$t/bin"
cat > "$t/bin/gh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$t/bin/gh"
out=$(cd "$t/repo" && PATH="$t/bin:$PATH" "$SCRIPT" noninteractive-topic < /dev/null 2>&1); code=$?
assert "gh ありでも非tty なら exit 0 でフォールバック" 0 "$code" "$out" "bolt/noninteractive-topic"
rm -rf "$t"

# ケース7: worktree の中から実行しても、メインのリポジトリ直下の .worktree/ に作る(入れ子にしない)
t=$(mktemp -d); make_fixture_repo "$t/repo"
(cd "$t/repo" && NEW_BOLT_NO_GH=1 "$SCRIPT" first-topic >/dev/null 2>&1)
out=$(cd "$t/repo/.worktree/first-topic" && "$SCRIPT" second-topic 7 2>&1); code=$?
assert "worktree 内からの実行で exit 0" 0 "$code" "$out"
[ -d "$t/repo/.worktree/7-second-topic" ] && echo "PASS: メインのリポジトリ基準で作成" || { echo "FAIL: メイン直下の .worktree に無い"; FAILED=1; }
[ ! -e "$t/repo/.worktree/first-topic/.worktree" ] && echo "PASS: .worktree が入れ子にならない" || { echo "FAIL: .worktree が入れ子になった"; FAILED=1; }
[ -f "$t/repo/.worktree/7-second-topic/docs/work/second-topic/intent.md" ] && echo "PASS: worktree 内から実行しても intent.md 生成" || { echo "FAIL: worktree 内からの実行で intent.md 未生成"; FAILED=1; }
rm -rf "$t"

# ケース8: .gitignore に無いリポジトリでも .worktree/ は未追跡に出ず、exclude への追記は1回だけ
t=$(mktemp -d); make_fixture_repo "$t/repo"
out=$(cd "$t/repo" && "$SCRIPT" a-topic 1 2>&1 && "$SCRIPT" b-topic 2 2>&1); code=$?
assert "2回続けて作成して exit 0" 0 "$code" "$out"
[ -d "$t/repo/.worktree/1-a-topic" ] && [ -d "$t/repo/.worktree/2-b-topic" ] && echo "PASS: 2つの worktree を作成" || { echo "FAIL: worktree が揃っていない"; FAILED=1; }
[ -z "$(git -C "$t/repo" status --porcelain)" ] && echo "PASS: .worktree が未追跡に出ない" || { echo "FAIL: git status に出る"; git -C "$t/repo" status --porcelain; FAILED=1; }
n=$(grep -cx '.worktree/' "$t/repo/.git/info/exclude")
[ "$n" = "1" ] && echo "PASS: exclude への追記は1回" || { echo "FAIL: exclude の .worktree/ 行数=$n"; FAILED=1; }
rm -rf "$t"

# ケース9: .gitignore に .worktree/ があれば exclude には足さない
t=$(mktemp -d); make_fixture_repo "$t/repo"
echo ".worktree/" > "$t/repo/.gitignore"
git -C "$t/repo" add .gitignore && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m ignore
out=$(cd "$t/repo" && "$SCRIPT" c-topic 3 2>&1); code=$?
assert ".gitignore 記載済みで exit 0" 0 "$code" "$out"
! grep -qxF '.worktree/' "$t/repo/.git/info/exclude" 2>/dev/null && echo "PASS: .gitignore 記載済みなら exclude に足さない" || { echo "FAIL: exclude に追記された"; FAILED=1; }
rm -rf "$t"

# ケース10: 末尾に改行の無い exclude でも既存の行と連結しない
t=$(mktemp -d); make_fixture_repo "$t/repo"
printf '*.tmp' > "$t/repo/.git/info/exclude"
out=$(cd "$t/repo" && "$SCRIPT" d-topic 4 2>&1); code=$?
assert "改行なし exclude で exit 0" 0 "$code" "$out"
grep -qx '\*\.tmp' "$t/repo/.git/info/exclude" && grep -qxF '.worktree/' "$t/repo/.git/info/exclude" && echo "PASS: 既存の行と別の行に追記" || { echo "FAIL: exclude が連結された"; cat "$t/repo/.git/info/exclude"; FAILED=1; }
rm -rf "$t"

# ケース11: bare リポジトリでは worktree を作らず exit 1
t=$(mktemp -d); git init -q --bare "$t/bare.git"
out=$(cd "$t/bare.git" && NEW_BOLT_NO_GH=1 "$SCRIPT" e-topic 2>&1); code=$?
assert "bare リポジトリは exit 1" 1 "$code" "$out" "bare"
rm -rf "$t"

# ケース12: メインにある gitignore 済みの個人ファイルは worktree にシンボリックリンクされ、
# 追跡済みのファイル(.env.example)とメインに無いファイルはリンクしない
t=$(mktemp -d); make_fixture_repo "$t/repo"
printf '.env\n.env.*\n!.env.example\n.claude/settings.local.json\n.agents/allowlist.txt\n' > "$t/repo/.gitignore"
echo "EXAMPLE=1" > "$t/repo/.env.example"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m ignore
echo "A=1" > "$t/repo/.env"; echo "B=1" > "$t/repo/.env.local"
mkdir -p "$t/repo/.claude"; echo "{}" > "$t/repo/.claude/settings.local.json"
out=$(cd "$t/repo" && NEW_BOLT_NO_GH=1 "$SCRIPT" f-topic 2>&1); code=$?
assert "個人ファイルありで exit 0" 0 "$code" "$out"
wt="$t/repo/.worktree/f-topic"
for f in .env .env.local .claude/settings.local.json; do
  [ -L "$wt/$f" ] && [ "$(cat "$wt/$f")" = "$(cat "$t/repo/$f")" ] && echo "PASS: $f をリンク" || { echo "FAIL: $f がリンクされていない"; FAILED=1; }
done
[ ! -L "$wt/.env.example" ] && [ -f "$wt/.env.example" ] && echo "PASS: 追跡済みの .env.example はリンクしない" || { echo "FAIL: .env.example がリンクされた"; FAILED=1; }
[ ! -e "$wt/.agents/allowlist.txt" ] && echo "PASS: メインに無いファイルはリンクしない" || { echo "FAIL: 無いファイルがリンクされた"; FAILED=1; }
! git -C "$wt" status --porcelain | grep -qE "\.env|settings\.local" && echo "PASS: リンクが未追跡に出ない" || { echo "FAIL: git status に出る"; git -C "$wt" status --porcelain; FAILED=1; }
rm -rf "$t"

# ケース13: 実行ディレクトリに別の .env.* があっても、リンク対象はメイン基準で探す
t=$(mktemp -d); make_fixture_repo "$t/repo"
printf '.env\n.env.*\n.agents/allowlist.txt\n' > "$t/repo/.gitignore"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m ignore
echo "B=1" > "$t/repo/.env.local"
mkdir -p "$t/repo/.agents"; echo "~/x" > "$t/repo/.agents/allowlist.txt"
mkdir -p "$t/repo/sub"; echo "Z=1" > "$t/repo/sub/.env.zz"
out=$(cd "$t/repo/sub" && NEW_BOLT_NO_GH=1 "$SCRIPT" g-topic 2>&1); code=$?
assert "サブディレクトリから実行して exit 0" 0 "$code" "$out"
[ -L "$t/repo/.worktree/g-topic/.agents/allowlist.txt" ] && echo "PASS: allowlist.txt をリンク" || { echo "FAIL: allowlist.txt がリンクされていない"; FAILED=1; }
[ -L "$t/repo/.worktree/g-topic/.env.local" ] && echo "PASS: 実行場所に関わらず .env.local をリンク" || { echo "FAIL: .env.local がリンクされていない"; FAILED=1; }
rm -rf "$t"

t=$(mktemp -d); make_fixture_repo "$t/repo"
printf '.agents/sensitive-terms.txt\n' > "$t/repo/.gitignore"
t=$(cd "$t" && pwd -P)
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m ignore
mkdir -p "$t/repo/.agents"
printf '%s\n' 'fixture-term' > "$t/repo/.agents/sensitive-terms.txt"
out=$(cd "$t/repo" && NEW_BOLT_NO_GH=1 "$SCRIPT" sensitive-topic 2>&1); code=$?
assert "登録語句ありで exit 0" 0 "$code" "$out"
wt="$t/repo/.worktree/sensitive-topic"
[ -L "$wt/.agents/sensitive-terms.txt" ] && [ "$(readlink "$wt/.agents/sensitive-terms.txt")" = "$t/repo/.agents/sensitive-terms.txt" ]
assert "sensitive-terms.txt をメイン側へリンク" 0 "$?" ''
printf '%s\n' 'updated-fixture' > "$t/repo/.agents/sensitive-terms.txt"
[ "$(cat "$wt/.agents/sensitive-terms.txt" 2>/dev/null)" = updated-fixture ]
assert "メイン側の登録語句の更新を共有" 0 "$?" ''
git -C "$wt" status --porcelain | grep -q 'sensitive-terms.txt'
assert "語句リンクは未追跡に出ない" 1 "$?" ''
rm -rf "$t"

t=$(mktemp -d); make_fixture_repo "$t/repo"
printf '.agent/allowlist.txt\n' > "$t/repo/.gitignore"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m ignore
mkdir -p "$t/repo/.agent"; echo "~/x" > "$t/repo/.agent/allowlist.txt"
out=$(cd "$t/repo" && NEW_BOLT_NO_GH=1 "$SCRIPT" legacy-topic 2>&1); code=$?
assert "旧パスの個人ファイルがあると警告する" 0 "$code" "$out" '.agents/allowlist.txt'
rm -rf "$t"

# make-i-n 固有 1: git 管理外の .env 系はメインの実体へのシンボリックリンクとして worktree に置く。
# テンプレート・管理下のファイル・.env 以外の無視ファイルはリンクしない
t=$(mktemp -d); make_fixture_repo "$t/repo"
printf '.env\n.env.*\n!.env.example\nsecret.txt\n' > "$t/repo/.gitignore"
printf 'X=1\n' > "$t/repo/.env.example"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m env
mkdir -p "$t/repo/data/private"
echo 'A=1' > "$t/repo/.env"; echo 'B=1' > "$t/repo/data/private/.env"; echo 'C=1' > "$t/repo/.env.local"
echo 'D=1' > "$t/repo/.env.sample"; echo 's' > "$t/repo/secret.txt"
mkdir -p "$t/repo/.worktree/old" "$t/repo/node_modules/pkg"
echo 'E=1' > "$t/repo/.worktree/old/.env"; echo 'F=1' > "$t/repo/node_modules/pkg/.env"
out=$(cd "$t/repo" && "$SCRIPT" env-topic 5 2>&1); code=$?
assert ".env がある状態で exit 0" 0 "$code" "$out" "リンク: .env"
w="$t/repo/.worktree/5-env-topic"
real=$(cd "$t/repo" && pwd -P)  # macOS の mktemp は /var → /private/var のシンボリックリンク経由になる
for f in .env data/private/.env .env.local; do
  [ -L "$w/$f" ] && [ "$(readlink "$w/$f")" = "$real/$f" ] && echo "PASS: $f はメインへのリンク" || { echo "FAIL: $f がリンクでない"; FAILED=1; }
done
[ ! -e "$w/.env.sample" ] && echo "PASS: テンプレートはリンクしない" || { echo "FAIL: .env.sample がある"; FAILED=1; }
[ ! -e "$w/secret.txt" ] && echo "PASS: .env 以外の無視ファイルはリンクしない" || { echo "FAIL: secret.txt がある"; FAILED=1; }
[ -f "$w/.env.example" ] && [ ! -L "$w/.env.example" ] && echo "PASS: 管理下の .env.example は通常ファイル" || { echo "FAIL: .env.example の扱い"; FAILED=1; }
[ ! -e "$w/.worktree" ] && echo "PASS: 他の worktree の中身はリンクしない" || { echo "FAIL: .worktree がある"; FAILED=1; }
[ ! -e "$w/node_modules" ] && echo "PASS: node_modules の中はリンクしない" || { echo "FAIL: node_modules がある"; FAILED=1; }
rm -rf "$t"

# make-i-n 固有 2: ignore 規則に載っていない未追跡の .env もリンクし、空白を含むパスも扱える
t=$(mktemp -d); make_fixture_repo "$t/repo"
mkdir -p "$t/repo/dir with space"
echo 'A=1' > "$t/repo/.env.local"; echo 'B=1' > "$t/repo/dir with space/.env"
out=$(cd "$t/repo" && "$SCRIPT" plain-topic 6 2>&1); code=$?
assert "ignore 規則なしで exit 0" 0 "$code" "$out"
w="$t/repo/.worktree/6-plain-topic"; real=$(cd "$t/repo" && pwd -P)
for f in .env.local "dir with space/.env"; do
  [ -L "$w/$f" ] && [ "$(readlink "$w/$f")" = "$real/$f" ] && echo "PASS: $f はメインへのリンク" || { echo "FAIL: $f がリンクでない"; FAILED=1; }
done
rm -rf "$t"

# make-i-n 固有 3: worktree に既にある同名のファイル・リンク切れのリンクは上書きしない
# (HEAD に残したまま index から外すと、メインでは未追跡・worktree では checkout される)
t=$(mktemp -d); make_fixture_repo "$t/repo"
echo 'HEAD=1' > "$t/repo/.env"; ln -s nowhere "$t/repo/.env.dev"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m tracked-env
git -C "$t/repo" rm -q --cached .env .env.dev
out=$(cd "$t/repo" && "$SCRIPT" keep-topic 7 2>&1); code=$?
assert "既存エントリがあっても exit 0" 0 "$code" "$out"
w="$t/repo/.worktree/7-keep-topic"
[ -f "$w/.env" ] && [ ! -L "$w/.env" ] && grep -qx 'HEAD=1' "$w/.env" && echo "PASS: 既存の通常ファイルを残す" || { echo "FAIL: 既存の .env が置き換わった"; FAILED=1; }
[ -L "$w/.env.dev" ] && [ "$(readlink "$w/.env.dev")" = "nowhere" ] && echo "PASS: 既存のリンク切れリンクを残す" || { echo "FAIL: 既存の .env.dev が置き換わった"; FAILED=1; }
rm -rf "$t"

# make-i-n 固有 4: リンクを作れないときは非ゼロで終わり、対象のパスを示す
# (worktree では cfg が通常ファイルとして checkout されるため cfg/.env を作れない)
t=$(mktemp -d); make_fixture_repo "$t/repo"
echo 'file' > "$t/repo/cfg"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m cfg-file
git -C "$t/repo" rm -q --cached cfg && rm "$t/repo/cfg" && mkdir "$t/repo/cfg" && echo 'A=1' > "$t/repo/cfg/.env"
out=$(cd "$t/repo" && "$SCRIPT" fail-topic 8 2>&1); code=$?
assert "リンク失敗で exit 1" 1 "$code" "$out" "cfg/.env"
rm -rf "$t"

# make-i-n 固有 5: worktree 側の途中のディレクトリがリンクなら、その先(worktree の外)には作らず非ゼロで終わる
t=$(mktemp -d); make_fixture_repo "$t/repo"; mkdir -p "$t/outside"
ln -s "$t/outside" "$t/repo/cfg"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m cfg-link
git -C "$t/repo" rm -q --cached cfg && rm "$t/repo/cfg" && mkdir "$t/repo/cfg" && echo 'A=1' > "$t/repo/cfg/.env"
out=$(cd "$t/repo" && "$SCRIPT" outside-topic 9 2>&1); code=$?
assert "途中がリンクなら exit 1" 1 "$code" "$out" "cfg/.env"
[ ! -e "$t/outside/.env" ] && [ ! -L "$t/outside/.env" ] && echo "PASS: worktree の外に作らない" || { echo "FAIL: worktree の外にリンクができた"; FAILED=1; }
rm -rf "$t"

# make-i-n 固有 6: .claude/settings.local.json と .agents/allowlist.txt もメインへのリンクにし、
# 同名でも別の場所にあるファイルはリンクしない
t=$(mktemp -d); make_fixture_repo "$t/repo"
printf '.claude/settings.local.json\n.agents/allowlist.txt\n' > "$t/repo/.gitignore"
git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -q -m ignore
mkdir -p "$t/repo/.claude" "$t/repo/.agents" "$t/repo/sub/.claude" "$t/repo/sub/.agents"
echo '{}' > "$t/repo/.claude/settings.local.json"; echo '~/x' > "$t/repo/.agents/allowlist.txt"
echo '{}' > "$t/repo/sub/.claude/settings.local.json"; echo '~/y' > "$t/repo/sub/.agents/allowlist.txt"
out=$(cd "$t/repo" && "$SCRIPT" personal-topic 10 2>&1); code=$?
assert "個人ファイルありで exit 0" 0 "$code" "$out"
w="$t/repo/.worktree/10-personal-topic"; real=$(cd "$t/repo" && pwd -P)
for f in .claude/settings.local.json .agents/allowlist.txt; do
  [ -L "$w/$f" ] && [ "$(readlink "$w/$f")" = "$real/$f" ] && echo "PASS: $f はメインへのリンク" || { echo "FAIL: $f がリンクでない"; FAILED=1; }
done
for f in sub/.claude/settings.local.json sub/.agents/allowlist.txt; do
  [ ! -e "$w/$f" ] && echo "PASS: 別の場所の $f はリンクしない" || { echo "FAIL: $f がある"; FAILED=1; }
done
rm -rf "$t"

[ $FAILED -eq 0 ] && echo "ALL TESTS PASSED" || { echo "TESTS FAILED"; exit 1; }
