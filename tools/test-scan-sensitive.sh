#!/usr/bin/env bash
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/scan-sensitive.sh"
FAILED=0
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/scan-sensitive.XXXXXX") || exit 1
trap 'rm -rf "$TEST_ROOT"' EXIT
export SCAN_SENSITIVE_DIR="$TEST_ROOT/lists"
mkdir -p "$SCAN_SENSITIVE_DIR"

assert() {
  local desc="$1" expected="$2" actual="$3" output="$4" substr="${5:-}"
  if [ "$actual" != "$expected" ] || { [ -n "$substr" ] && [[ "$output" != *"$substr"* ]]; }; then
    printf 'FAIL: %s (exit: expected=%s actual=%s)\n%s\n' "$desc" "$expected" "$actual" "$output"
    FAILED=1
  else
    printf 'PASS: %s\n' "$desc"
  fi
}
equal() {
  local code=0
  [ "$2" = "$3" ] || code=1
  assert "$1" 0 "$code" "$3"
}
run() {
  OUT=$(/bin/bash "$SCRIPT" "$@" 2>"$TEST_ROOT/stderr"); CODE=$?
  ERR=$(cat "$TEST_ROOT/stderr")
}
sample() {
  local kind="$1" value="$2"
  printf '%s\n' "$value" > "$TEST_ROOT/input"
  run scan "$TEST_ROOT/input"
  assert "$kind を検出" 1 "$CODE" "$OUT" ":1: $kind (len="
  [[ "$OUT$ERR" != *"$value"* ]]; assert "$kind の値を出力しない" 0 "$?" "$OUT$ERR"
  run sanitize "$TEST_ROOT/input"
  assert "$kind を置換" 0 "$CODE" "$OUT" "[REDACTED:$kind]"
  [[ "$OUT" != *"$value"* ]]; assert "$kind を残さない" 0 "$?" "$OUT"
}
clean_sample() {
  local kind="$1" value="$2"
  printf '%s\n' "$value" > "$TEST_ROOT/input"
  run scan "$TEST_ROOT/input"
  assert "$kind の非検出例" 0 "$CODE" "$OUT$ERR"
  equal "$kind の非検出例は出力なし" '' "$OUT"
  run sanitize "$TEST_ROOT/input"
  equal "$kind の非検出例を維持" "$value" "$OUT"
}

aws='AK''IAABCDEFGHIJKLMNOP'
github='gh''p_abcdefghijklmnopqrstuvwxyz01234''56789'
sample AWS_KEY "$aws"
sample GITHUB_TOKEN "$github"
sample GITHUB_TOKEN 'github''_pat_abcdefghijklmnopqrstuv'
sample SLACK_TOKEN 'xox''b-abcdefghij'
sample ANTHROPIC_KEY 'sk-''ant-abcdefghijklmnopqrst'
sample OPENAI_KEY 'sk-''abcdefghijklmnopqrst'
sample OPENAI_KEY 'sk-''proj-abcdefghijklmnopqrst'
sample GOOGLE_KEY 'AI''zaabcdefghijklmnopqrstuvwxyz01234''5678'
sample JWT 'ey''Jabcdefgh.abcdefgh.abcdefgh'
email_domain=mail.acme.jp
sample EMAIL "someone@$email_domain"
sample PHONE_JP '090''-1234-5678'
sample PHONE_JP '+81''-90-1234-5678'
sample CREDIT_CARD '4111'' 1111 1111 1111'
sample IPV4 '8.8''.'"8.8"
sample PHONE_JP '090''-1234-5678.'
sample CREDIT_CARD '4111''-1111-1111-1111.'
clean_sample AWS_KEY 'AK''IAABCDEFGHIJKLMNO'
clean_sample GITHUB_TOKEN 'gh''p_abcdefghijklmnopqrstuvwxy'
clean_sample GITHUB_TOKEN 'github''_pat_abcdefghijklmnopqrstu'
clean_sample SLACK_TOKEN 'xox''b-abcdefghi'
clean_sample ANTHROPIC_KEY 'sk-''ant-abcdefgh'
clean_sample OPENAI_KEY 'sk-''abcdefghijklmnopqrs'
clean_sample GOOGLE_KEY 'AI''zaabcdefghijklmnopqrstuvwxy'
clean_sample JWT 'ey''Jabcdefg.abcdefgh.abcdefgh'
clean_sample EMAIL 'user@example.com'
clean_sample PHONE_JP '090''123456'
clean_sample CREDIT_CARD '4111''-1111-1111-1112'
clean_sample MY_NUMBER '123456''789012'
clean_sample IPV4 '1.2.3.999'
clean_sample PRIVATE_KEY '-----E''ND RSA PRIVATE KEY-----'
clean_sample SECRET_ASSIGN 'process.env.TOKEN'
clean_sample URL_CREDENTIAL 'https://host.invalid/path'

url_user='https://user'
printf '%s = "%s"\n%s: %s\n%s:%s@host.invalid/x\n個人番号: %s\n' password 'abcdefgh' access_key 'abcdefgh' "$url_user" 'abcdefgh' '123456''789012' > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "引用値・非引用値・URL・個人番号を検出" 1 "$CODE" "$OUT" ':1: SECRET_ASSIGN (len=8)'
assert "非引用値の範囲" 1 "$CODE" "$OUT" ':2: SECRET_ASSIGN (len=8)'
assert "URL のパスワード範囲" 1 "$CODE" "$OUT" ':3: URL_CREDENTIAL (len=8)'
assert "個人番号の範囲" 1 "$CODE" "$OUT" ':4: MY_NUMBER (len=12)'
run sanitize "$TEST_ROOT/input"
equal "値だけを置換" "$(printf '%s = "%s"\n%s: %s\n%s:%s@host.invalid/x\n個人番号: %s' password '[REDACTED:SECRET_ASSIGN]' access_key '[REDACTED:SECRET_ASSIGN]' "$url_user" '[REDACTED:URL_CREDENTIAL]' '[REDACTED:MY_NUMBER]')" "$OUT"

printf '%s=%s\n' password '${VALUE}' token '<placeholder>' secret xxxxxxxx api_key changeme apikey example > "$TEST_ROOT/input"
printf '%s\n' 'process.env.TOKEN' \
  'a@example.com b@example.org c@example.net d@host.invalid e@host.test f@localhost noreply@acme.jp a@users.noreply.github.com' \
  '10.1.2.3 172.16.0.1 172.31.0.1 192.168.1.1 127.0.0.1 0.0.0.0 192.0.2.1 198.51.100.1 203.0.113.1' \
  'v1234.1.2.3 1.2.3.999 1.2.3.4.5 4111-1111-1111-1112 123456789012' >> "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "プレースホルダー・参照・予約ドメイン・非公開IP・不正番号を除外" 0 "$CODE" "$OUT$ERR"
equal "非検出時は出力なし" '' "$OUT"

begin='-----BE''GIN RSA PRIVATE KEY-----'
end='-----E''ND RSA PRIVATE KEY-----'
printf 'before\n%s\nbody\n%s\nafter\n' "$begin" "$end" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "秘密鍵は開始行で1件" 1 "$CODE" "$OUT" ':2: PRIVATE_KEY (len='
equal "秘密鍵の検出件数" 1 "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
run sanitize "$TEST_ROOT/input"
equal "秘密鍵ブロック全体を置換" "$(printf 'before\n[REDACTED:PRIVATE_KEY]\nafter')" "$OUT"
printf '%s\nbody\n' "$begin" > "$TEST_ROOT/input"
run sanitize "$TEST_ROOT/input"
equal "END がない秘密鍵も末尾まで置換" '[REDACTED:PRIVATE_KEY]' "$OUT"

term='z''qx'
printf '# comment\n%s\na.b\n日本語\n' "$term" > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
printf 'ZQX a.b 日本語\n' > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "固定文字列・大小文字・3文字の語句" 1 "$CODE" "$OUT" 'TERM (len=3)'
[[ "$OUT$ERR" != *"$term"* ]]; assert "短い語句を漏らさない" 0 "$?" "$OUT$ERR"
run sanitize "$TEST_ROOT/input"
equal "登録語句をすべて置換" '[REDACTED:TERM] [REDACTED:TERM] [REDACTED:TERM]' "$OUT"
clean_sample TERM 'axb'
printf '%s\n' "$aws" > "$TEST_ROOT/$term.txt"
run scan "$TEST_ROOT/$term.txt"
assert "パスの語句をマスク" 1 "$CODE" "$OUT" '/[REDACTED:TERM].txt:1: AWS_KEY'
[[ "$OUT$ERR" != *"$term"* ]]; assert "パスから語句を漏らさない" 0 "$?" "$OUT$ERR"

printf '# comment\n%s\n' "$aws" > "$SCAN_SENSITIVE_DIR/sensitive-allow.txt"
printf '%s %s\n' "$aws" "$github" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
equal "除外は同じ行の別の検出に影響しない" "$TEST_ROOT/input:1: GITHUB_TOKEN (len=40)" "$OUT"
run sanitize "$TEST_ROOT/input"
equal "sanitize も一致値だけ除外" "$aws [REDACTED:GITHUB_TOKEN]" "$OUT"
printf '%s\n' 'AKIA' > "$SCAN_SENSITIVE_DIR/sensitive-allow.txt"
run scan "$TEST_ROOT/input"
assert "部分一致では除外しない" 1 "$CODE" "$OUT" AWS_KEY
printf '%s # sensitive-scan:allow\n' "$aws" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "行コメントで全検出を除外" 0 "$CODE" "$OUT"
run sanitize "$TEST_ROOT/input"
equal "sanitize も行コメントを尊重" "$aws # sensitive-scan:allow" "$OUT"
: > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
: > "$SCAN_SENSITIVE_DIR/sensitive-allow.txt"

printf '%s' "$aws" > "$TEST_ROOT/input"
/bin/bash "$SCRIPT" sanitize "$TEST_ROOT/input" > "$TEST_ROOT/actual"
printf '%s' '[REDACTED:AWS_KEY]' > "$TEST_ROOT/expected"
cmp -s "$TEST_ROOT/expected" "$TEST_ROOT/actual"
assert "sanitize は末尾改行を追加しない" 0 "$?" ''
printf 'unchanged' > "$TEST_ROOT/input"
run sanitize --in-place "$TEST_ROOT/input"
printf 'unchanged' > "$TEST_ROOT/expected"
cmp -s "$TEST_ROOT/expected" "$TEST_ROOT/input"
assert "未検出ファイルはバイト単位で維持" 0 "$?" ''
printf '%s:%s@%s/x\n' "$url_user" 'abcdefgh' "$email_domain" > "$TEST_ROOT/input"
run sanitize "$TEST_ROOT/input"
equal "公開ドメインのURLもパスワードだけ置換" "$url_user:[REDACTED:URL_CREDENTIAL]@$email_domain/x" "$OUT"
printf '%s\n' '+8.8''.'"8.8" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "IPの数字・ドット以外の境界を許容" 1 "$CODE" "$OUT" 'IPV4 (len=7)'

printf '%s\n' 'abc' 'bcd' > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
printf '%s\n' "$aws" > "$TEST_ROOT/abcd"
run scan "$TEST_ROOT/abcd"
equal "パス内の重なる語句をすべてマスク" "$TEST_ROOT/[REDACTED:TERM]:1: AWS_KEY (len=20)" "$OUT"
: > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"

OUT=$(printf '%s\n' "$aws" | /bin/bash "$SCRIPT" scan); CODE=$?
assert "stdin を検査" 1 "$CODE" "$OUT" '-:1: AWS_KEY (len=20)'
OUT=$(printf '%s\n' "$aws" | /bin/bash "$SCRIPT" sanitize); CODE=$?
equal "stdin を置換" '[REDACTED:AWS_KEY]' "$OUT"
printf '%s\n' "$aws" > "$TEST_ROOT/input"
chmod 640 "$TEST_ROOT/input"
run sanitize --in-place "$TEST_ROOT/input"
assert "in-place の終了値" 0 "$CODE" "$OUT$ERR"
equal "in-place の内容" '[REDACTED:AWS_KEY]' "$(cat "$TEST_ROOT/input")"
equal "in-place は標準出力に出さない" '' "$OUT"
mode=$(ls -ld "$TEST_ROOT/input"); mode=${mode%% *}
mode=${mode:0:10}
equal "in-place はファイル権限を維持" '-rw-r-----' "$mode"
printf 'plain\000%s\n' "$aws" > "$TEST_ROOT/binary"
run scan "$TEST_ROOT/binary"
assert "バイナリを検査しない" 0 "$CODE" "$OUT"
for arguments in '' unknown 'scan --diff' 'scan --staged extra' 'sanitize --in-place' 'sanitize a b'; do
  run $arguments
  assert "不正引数は2: $arguments" 2 "$CODE" "$ERR"
done
run scan "$TEST_ROOT/missing"
assert "不存在ファイルは2" 2 "$CODE" "$ERR"
run sanitize --in-place "$TEST_ROOT/missing"
assert "失敗した in-place で新規ファイルを作らない" 2 "$CODE" "$ERR"
[ ! -e "$TEST_ROOT/missing" ]; assert "不存在のまま" 0 "$?" ''
printf '%s\n' '[' > "$SCAN_SENSITIVE_DIR/sensitive-allow.txt"
printf '%s\n' "$aws" > "$TEST_ROOT/input"
run sanitize --in-place "$TEST_ROOT/input"
assert "不正EREは2" 2 "$CODE" "$ERR"
equal "失敗時は元ファイルを維持" "$aws" "$(cat "$TEST_ROOT/input")"
: > "$SCAN_SENSITIVE_DIR/sensitive-allow.txt"

mkdir -p "$TEST_ROOT/$term"
printf '%s\n' "$aws" > "$TEST_ROOT/$term/input"
chmod 500 "$TEST_ROOT/$term"
run sanitize --in-place "$TEST_ROOT/$term/input"
chmod 700 "$TEST_ROOT/$term"
assert "一時ファイル作成失敗は2" 2 "$CODE" "$ERR"
equal "書き込み失敗でも元ファイルを維持" "$aws" "$(cat "$TEST_ROOT/$term/input")"
[[ "$ERR" != *"$term"* ]]; assert "エラーにも対象のパスを漏らさない" 0 "$?" "$ERR"

run scan "${SCRIPT%/*}/test-scan-sensitive.sh"
assert "テストの検出例を自己検出しない" 0 "$CODE" "$OUT$ERR"

mkdir -p "$TEST_ROOT/repo"
git -C "$TEST_ROOT/repo" init -q -b main
printf '%s\nplain\n' "$aws" > "$TEST_ROOT/repo/file"
git -C "$TEST_ROOT/repo" add .
git -C "$TEST_ROOT/repo" -c user.name=test -c user.email=test@example.com commit -qm initial
printf 'plain\n%s\n' "$github" > "$TEST_ROOT/repo/file"
git -C "$TEST_ROOT/repo" add .
printf 'plain\n%s\n%s\n' "$github" "$aws" > "$TEST_ROOT/repo/file"
printf '%s\n' "$aws" > "$TEST_ROOT/repo/untracked space"
cd "$TEST_ROOT/repo" || exit 1
run scan --staged
equal "staged は index の追加行だけ検査" 'file:2: GITHUB_TOKEN (len=40)' "$OUT"
assert "staged の終了値" 1 "$CODE" "$ERR"
run scan --diff HEAD
assert "diff は未ステージの変更を含む" 1 "$CODE" "$OUT" 'file:3: AWS_KEY (len=20)'
assert "diff は未追跡ファイルを含む" 1 "$CODE" "$OUT" 'untracked space:1: AWS_KEY (len=20)'
run scan --diff missing-ref
assert "不正baseは2" 2 "$CODE" "$ERR"
git add file
git -c user.name=test -c user.email=test@example.com commit -qm change
run scan --diff HEAD~1
assert "diff はコミット済み変更を含む" 1 "$CODE" "$OUT" 'file:2: GITHUB_TOKEN (len=40)'
mkdir -p .agents
printf '%s\n' "$term" > .agents/sensitive-terms.txt
git worktree add -q "$TEST_ROOT/linked" -b linked
printf '%s\n' "$term" > "$TEST_ROOT/linked/input"
cd "$TEST_ROOT/linked" || exit 1
OUT=$(unset SCAN_SENSITIVE_DIR; /bin/bash "$SCRIPT" scan input); CODE=$?
assert "worktree はメイン側の語句を読む" 1 "$CODE" "$OUT" 'TERM (len=3)'

# 2往復目レビューで確定した規定(R13〜R18)
cd "$TEST_ROOT" || exit 1
: > "$SCAN_SENSITIVE_DIR/sensitive-allow.txt"
printf 'acme.co.jp\n' > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
clean_sample REDACTED 'password="[REDACTED:SECRET_ASSIGN]" url=https://u:[REDACTED:URL_CREDENTIAL]@h'
printf 'mail taro@''acme.co.jp\n' > "$TEST_ROOT/input"
run sanitize "$TEST_ROOT/input"
equal "重なった TERM と EMAIL は EMAIL で全体を置換" 'mail [REDACTED:EMAIL]' "$OUT"
: > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
sample SECRET_ASSIGN 'DB_PASSWORD=Sup3r''S3cretValue'
sample SECRET_ASSIGN '"password": "Sup3r''S3cretValue"'
printf '"api_key": "Sup3r''S3cretValue"\n' > "$TEST_ROOT/input"
run sanitize "$TEST_ROOT/input"
equal "SECRET_ASSIGN は値だけ置換し引用符を残す" '"api_key": "[REDACTED:SECRET_ASSIGN]"' "$OUT"
clean_sample SECRET_ASSIGN 'token: 認証に使うトークン'
clean_sample SECRET_ASSIGN 'password=""'
clean_sample SECRET_ASSIGN 'TOKEN=process.env.TOKEN'
clean_sample SECRET_ASSIGN 'API_KEY=your_api_key_here'
clean_sample URL_CREDENTIAL '{"url":"http://localhost:3000","email":"dev@example.com"}'
clean_sample CREDIT_CARD 'ts=1700000000004'
clean_sample PHONE_JP 'id=0000000000'
clean_sample PHONE_JP 'v=0.0123456789'
sample PHONE_JP '+81'' 90 1234 5678'
sample PHONE_JP '+81''-3-1234-5678'
printf 'x\n' > "$TEST_ROOT/input"
run sanitize --in-place
assert "--in-place はファイル必須" 2 "$CODE" "$ERR"
run sanitize "$TEST_ROOT/input"
assert "置換なしの sanitize は 0" 0 "$CODE" "$ERR"

clean_sample EMAIL 'sftp -b batch.txt user@host'
clean_sample EMAIL 'curl -d@dump.sql https://x.invalid'
clean_sample EMAIL 'curl -F file=@report.csv https://x.invalid/upload'
sample EMAIL 'contact: hanako.yamada@''corp-mail.co.jp'

# 実装レビュー(Neon)の指摘
cd "$TEST_ROOT" || exit 1
: > "$SCAN_SENSITIVE_DIR/sensitive-allow.txt"; : > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
printf '%s\n%s\n' "$begin" "$aws" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "END のない鍵ブロック内でも他の秘密を検出" 1 "$CODE" "$OUT" ':2: AWS_KEY (len=20)'
printf '%s sensitive-scan:allow\nbody\n%s\n%s\n' "$begin" "$end" "$aws" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "BEGIN 行の除外コメントは後続行を除外しない" 1 "$CODE" "$OUT" ':4: AWS_KEY (len=20)'
printf '{"k":"%s xyz %s","a":"%s"}\n' "$begin" "$end" "$aws" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "1行の鍵ブロックと同じ行の別の秘密も検出" 1 "$CODE" "$OUT" ':1: AWS_KEY (len=20)'
run sanitize "$TEST_ROOT/input"
equal "1行の鍵ブロックはマーカーの範囲だけ置換" '{"k":"[REDACTED:PRIVATE_KEY]","a":"[REDACTED:AWS_KEY]"}' "$OUT"
printf 'x [REDACTED:EMAIL]\n%s\nbody\n' "$begin" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "置換済み表記が前にあっても鍵を検出" 1 "$CODE" "$OUT" ':2: PRIVATE_KEY (len='
printf 'k=v\n%s\nbody\n%s\nafter\n' "$begin" "$end" > "$TEST_ROOT/input"
run sanitize "$TEST_ROOT/input"
assert "sanitize は件数を標準エラーに出す" 0 "$CODE" "$ERR" 'sanitized: 1'
url_user2='https://admin'
printf '%s:%s@h.invalid\n個人番号 %s\n' "$url_user2" 'pa55w0rdXyz' '987654''321098' > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
[[ "$OUT$ERR" != *pa55w0rdXyz* && "$OUT$ERR" != *987654321098* ]]; assert "URL_CREDENTIAL と MY_NUMBER の値を出力しない" 0 "$?" "$OUT$ERR"
printf 'mail taro@''acme.co.jp\n' > "$TEST_ROOT/input"
printf 'acme.co.jp\n' > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
run scan "$TEST_ROOT/input"
equal "scan も重なりを1件にまとめ高い優先度で報告" "$TEST_ROOT/input:1: EMAIL (len=15)" "$OUT"
: > "$SCAN_SENSITIVE_DIR/sensitive-terms.txt"
sample EMAIL 'EMAIL=hanako@''corp-mail.co.jp'
sample EMAIL 'https://x.invalid/?email=taro@''corp-mail.co.jp'
sample EMAIL 'alice@''company.sh'
sample SECRET_ASSIGN 'DB_PASSWORD=MySe''cret!9999'
printf 'DB_PASSWORD=MySe''cret!9999\n' > "$TEST_ROOT/input"
run sanitize "$TEST_ROOT/input"
equal "記号を含む値も全体を置換" 'DB_PASSWORD=[REDACTED:SECRET_ASSIGN]' "$OUT"
sample SECRET_ASSIGN 'DB_PASSWORD=p@ss''w0rd123'
sample SECRET_ASSIGN 'password = "\a1b2c3''d4"'
clean_sample PHONE_JP '+81'' 123456'
clean_sample OPENAI_KEY 'sk-''ant-abcdefghijklmnopqrs'
printf 'x\n' > "$TEST_ROOT/-dash.txt"
(cd "$TEST_ROOT" && /bin/bash "$SCRIPT" sanitize -- -dash.txt >/dev/null 2>&1); assert "sanitize -- でハイフン始まりのファイル" 0 "$?" ''
git init -q -b main "$TEST_ROOT/repo2"
cd "$TEST_ROOT/repo2" || exit 1
printf '%s\nplain\n' "$aws" > file
git add file; git -c user.name=t -c user.email=t@example.com commit -qm i
printf 'plain\n' > file
ln -s "$TEST_ROOT/no-such-target" dangling
mkdir -p realdir; ln -s realdir dirlink
run scan --diff HEAD
assert "削除行とリンクは検査せず 0" 0 "$CODE" "$OUT$ERR"
cd "$TEST_ROOT" || exit 1

begin_ec='-----BE''GIN EC PRIVATE KEY-----'
end_ec='-----E''ND EC PRIVATE KEY-----'
printf '例: %s sensitive-scan:allow\nmemo\n%s\nbody\n%s\n' "$begin" "$begin_ec" "$end_ec" > "$TEST_ROOT/input"
run scan "$TEST_ROOT/input"
assert "除外した BEGIN 行の後ろの本物の鍵を検出" 1 "$CODE" "$OUT" ':3: PRIVATE_KEY (len='
printf '%s\n' "$aws" > "$TEST_ROOT/env=prod.txt"
(cd "$TEST_ROOT" && /bin/bash "$SCRIPT" scan env=prod.txt < /dev/null > /dev/null 2>&1); assert "= を含むファイル名もファイルとして検査" 1 "$?" ''
(cd "$TEST_ROOT" && /bin/bash "$SCRIPT" sanitize --in-place env=prod.txt < /dev/null 2>/dev/null)
[ -s "$TEST_ROOT/env=prod.txt" ] && grep -q 'REDACTED:AWS_KEY' "$TEST_ROOT/env=prod.txt"; assert "= を含むファイル名を壊さず置換" 0 "$?" ''

legacy="$TEST_ROOT/legacy"
git init -q -b main "$legacy"
mkdir -p "$legacy/.agent"; printf 'zq''x\n' > "$legacy/.agent/sensitive-terms.txt"
printf 'x\n' > "$legacy/f"
OUT="$(cd "$legacy" && unset SCAN_SENSITIVE_DIR && /bin/bash "$SCRIPT" scan f 2>&1)"; CODE=$?
assert "旧パスの語句リストだけがあると止める" 2 "$CODE" "$OUT" '.agents/sensitive-terms.txt'
cd "$TEST_ROOT" || exit 1

git init -q -b main "$TEST_ROOT/commits" || exit 1
cd "$TEST_ROOT/commits" || exit 1
git config user.name test && git config user.email test@example.com || exit 1
printf '%s\n' '*.dat binary' > .gitattributes
printf '%s\n' "$aws" > 'root [sample].dat'
printf '%s sensitive-scan:allow\nbody\n%s\n' "$begin" "$end" > key.txt
git add . && git commit -qm initial || exit 1
run scan --commits HEAD
assert "commits は初回コミットのバイナリ属性付きテキストも検査" 1 "$CODE" "$OUT" 'root [sample].dat:1: AWS_KEY'
run scan --commits HEAD ^HEAD
assert "commits は除外されたコミットを検査しない" 0 "$CODE" "$OUT$ERR"
for option in '' missing-ref; do
  if [ -n "$option" ]; then run scan --commits "$option"
  else run scan --commits
  fi
  assert "commits の不正な指定は2 ($option)" 2 "$CODE" "$ERR"
done

printf '%s\n' "$github" > staged.dat
git add staged.dat || exit 1
run scan --staged
assert "staged はバイナリ属性付きテキストも検査" 1 "$CODE" "$OUT" 'staged.dat:1: GITHUB_TOKEN'
printf '%s\n' "$begin" >> key.txt
git add key.txt && git commit -qm add-begin || exit 1
printf '%s sensitive-scan:allow\nbody\n%s\n%s\nnew body\n%s\n' "$begin" "$end" "$begin" "$end" > key.txt
git add key.txt && git commit -qm complete-key || exit 1
printf 'clean\n' > key.txt
git add key.txt && git commit -qm remove-key || exit 1
run scan --commits HEAD~1 ^HEAD~2
assert "commits は追加行を含む鍵ブロックを当時のファイルで検査" 1 "$CODE" "$OUT" 'key.txt:5: PRIVATE_KEY'
run scan --commits HEAD ^HEAD~1
assert "commits は削除行を検査しない" 0 "$CODE" "$OUT$ERR"

[ "$FAILED" -eq 0 ] && echo 'ALL TESTS PASSED' || { echo 'TESTS FAILED'; exit 1; }
