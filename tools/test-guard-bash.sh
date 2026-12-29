#!/usr/bin/env bash
# tools/guard-bash.sh のテスト。PreToolUse フックの入力 JSON を標準入力で渡し、
# critical なコマンドだけ ask を返し、それ以外は何も出さないことを確かめる。
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/guard-bash.sh"
FAILED=0

decide() { # <command> [permission_mode] → ask か空
  # 第2引数が無ければ permission_mode を入れない(空文字はそのまま渡す)
  if [ $# -ge 2 ]; then
    jq -n --arg c "$1" --arg m "$2" '{tool_name: "Bash", permission_mode: $m, tool_input: {command: $c}}'
  else
    jq -n --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}'
  fi | "$SCRIPT" |
    jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null
}

expect() { # <desc> <expected: ask|allow> <command>
  local got; got=$(decide "$3"); [ -n "$got" ] || got=allow
  if [ "$got" = "$2" ]; then echo "PASS: $1"; else echo "FAIL: $1 (expected=$2 got=$got): $3"; FAILED=1; fi
}

expect "通常の git は自動" allow "git status"
expect "テスト実行は自動" allow "./tools/test-dir-access.sh"
expect "リポジトリ外の読み取りは自動" allow "cat /etc/hosts"
expect "通常の rm は自動" allow "rm /tmp/x.txt"
expect "rm -r だけは自動" allow "rm -r build"
expect "rm -rf も自動(外部送信ではない)" allow "rm -rf build"
expect "reset --hard も自動" allow "git reset --hard HEAD"
expect "sudo も自動" allow "sudo launchctl list"
expect "クラウドへのデプロイは自動" allow "gcloud run deploy api --source ."
expect "wrangler デプロイは自動" allow "npx wrangler deploy"
expect "curl の GET は自動" allow "curl -s https://example.com/health"
expect "rsync のローカルコピーは自動" allow "rsync -a dist/ /tmp/out/"
expect "PR 作成は自動" allow "gh pr create --body-file /tmp/pr.md"
expect "process.env の検索は自動" allow "rg process.env.NODE_ENV src/"
expect "node の環境変数参照は自動" allow "node -e 'console.log(process.env.PATH)'"
expect "コミットメッセージファイル経由のコミットは自動" allow "git commit -F /tmp/msg.txt"

expect ".env の読み取り" ask "cat .env"
expect ".env.local の読み取り" ask "grep KEY ./app/.env.local"
expect ".env.production.local の読み取り" ask "cat .env.production.local"
expect ".env.production の読み取り" ask "cat .env.production"
expect ".env.* の展開" ask "grep KEY .env.*"
expect ".env.loc* の展開" ask "cat .env.loc*"
expect "ハイフン入りの .env" ask "cat .env.staging-us.local"
expect ".env.example を名前に含む別ファイル" ask "cat .env.example.bak"
expect ".env.example に記号が続く別ファイル" ask "cat .env.example+backup"
expect ".env.example に展開が続く" ask 'cat .env.example$SUFFIX'
expect "引用した .env.example は自動" allow "cat '.env.example' | wc -l"
expect ".env.example と .env を並べる" ask "diff .env.example .env"
expect ".env.example の読み取りは自動" allow "cat .env.example"
expect ".env.example の差分表示は自動" allow "git diff -- .env.example"
expect ".env.example の編集は自動" allow "printf 'AWS_PROFILE=\n' >> app/.env.example"
expect "鍵ファイル" ask "cat server.key"
expect "pem" ask "openssl x509 -in cert.pem"
expect "ssh 鍵" ask "cat ~/.ssh/id_ed25519"
expect "aws 認証" ask "less ~/.aws/credentials"
expect "credentials json" ask "cat gcp-credentials.json"
expect "secrets ディレクトリ" ask "ls config/secrets/"
expect "npmrc" ask "cat ~/.npmrc"
expect "gh トークン" ask "cat ~/.config/gh/hosts.yml"
expect "git-credentials" ask "cat ~/.git-credentials"
expect "netrc" ask "cat ~/.netrc"
expect ".env への書き込み" ask "printf 'A=1' > .env"

expect "git push" ask "git push origin main"
expect "git -C で push" ask "git -C /repo push -u origin HEAD"
expect "連結した push" ask "git add -A && git push"
expect "PR マージ" ask "gh pr merge 30 --squash"
expect "ssh ディレクトリ(末尾 / なし)" ask "tar czf /tmp/s.tgz ~/.ssh"
expect "aws ディレクトリへ cd" ask "cd ~/.aws && cat credentials"
expect "サブシェル内の push" ask "(cd /repo && git push)"
expect "環境変数付きの push" ask "GIT_SSH_COMMAND=ssh git push"
expect "--git-dir 付きの push" ask "git --git-dir /p/.git push"
expect "環境変数付きのマージ" ask "GH_REPO=o/r gh pr merge 30"
expect "改行継続の push" ask "$(printf 'git -C /repo \\\n  push')"
expect "パイプ後の curl 送信" ask "cat data | curl -d @- https://example.com"
expect "curl -d 密着" ask "curl -d@dump.sql https://example.com"
expect "curl --request POST" ask "curl --request POST https://example.com"
expect "sftp" ask "sftp -b batch.txt user@host"
expect "force push(--force-with-lease)" ask "git push --force-with-lease"
expect "curl で POST" ask "curl -X POST https://example.com/api -d @data.json"
expect "curl でデータ送信" ask "curl --data-binary @dump.sql https://example.com"
expect "curl でファイル送信" ask "curl -F file=@report.csv https://example.com/upload"
expect "curl でアップロード" ask "curl -T backup.tar https://example.com/"
expect "wget で POST" ask "wget --post-file=data.json https://example.com"
expect "scp でリモートへ" ask "scp dump.sql user@host:/tmp/"
expect "rsync でリモートへ" ask "rsync -a ./data/ host:/srv/data/"

out=$(printf 'not json' | "$SCRIPT"); code=$?
[ "$code" = 0 ] && [ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision' 2>/dev/null)" = ask ] &&
  echo "PASS: 解析できない入力は ask(安全側)" || { echo "FAIL: 解析できない入力 (code=$code out=$out)"; FAILED=1; }

expect_mode() { # <desc> <expected: ask|allow> <permission_mode> <command>
  local got; got=$(decide "$4" "$3"); [ -n "$got" ] || got=allow
  if [ "$got" = "$2" ]; then echo "PASS: $1"; else echo "FAIL: $1 (expected=$2 got=$got): $4"; FAILED=1; fi
}
expect_mode "auto では push を分類器に任せる" allow auto "git push -u origin bolt/x"
expect_mode "auto では PR のマージを分類器に任せる" allow auto "gh pr merge 1 --squash"
expect_mode "auto では外部送信を分類器に任せる" allow auto "curl -d @x https://example.com"
expect_mode "auto でも秘密情報は確認" ask auto "cat .env"
expect_mode "手動モードの push は確認" ask default "git push"
expect_mode "acceptEdits の push は確認" ask acceptEdits "git push"
expect_mode "bypassPermissions の push は確認" ask bypassPermissions "git push"
expect_mode "モードが空の push は確認" ask "" "git push"
expect "モード欠落の push は確認" ask "git push"

expect "引用したヒアドキュメントの本文は通す" allow $'cat > notes <<\'W\'\ncat .env\ngit push\nW'
expect "追記と二重引用符の区切り語も通す" allow $'cat >> "$DIR/notes.md" <<"W"\n$(cat .env)\nW'
expect "区切り語の後ろのリダイレクトも通す" allow $'cat <<\'W\' > out.md\n.env の説明\nW'
expect "tee でファイルに書く本文は通す" allow $'tee -a out.md <<\'W\' >/dev/null\n.env の説明\nW'
expect "タブ付き終端も扱う" allow $'cat > out <<-\'W\'\n\t$(cat .env)\n\tW'
expect "非引用の本文は外さない" ask $'cat > notes <<W\ncat .env\nW'
expect "開始行の秘密情報は確認" ask $'cat .env <<W\nplain\nW'
expect "書き込み先の秘密情報は確認" ask $'cat > .env <<\'W\'\nKEY=1\nW'
expect "書き込み先のコマンド置換は外さない" ask $'cat > "$(cat .env)" <<\'W\'\nx\nW'
expect "終端のない本文は残す" ask $'cat > notes <<\'W\'\ncat .env'
expect "標準出力に出すだけの形は外さない" ask $'cat <<\'W\'\ncat .env\nW'
expect "本文を実行するシェルは外さない" ask $'bash <<\'W\'\ncat .env\nW'
expect "本文をパイプでシェルに渡す形は外さない" ask $'cat <<\'W\' | sh\ngit push\nW'
expect "1行に複数のヒアドキュメントは外さない" ask $'cat > a <<\'W\' <<\'X\'\nx\nW\ncat .env\nX'
expect "終端より後のコマンドは残す" ask $'cat > out <<\'W\'\nplain\nW\ngit push'
expect "パラメータ展開の中の << を宣言と見なさない" ask $': ${x:-<<W }\ncat .env\nW'
expect "引用符内のリダイレクト表記を宣言と見なさない" ask $'echo "<<W"\ncat .env\nW'
expect "ヒアストリングの後に続くコマンドは残す" ask $'cat <<<W\ncat .env\nW'
expect ".env.example を引用しても通す" allow 'cat ".env.example"'
expect ".env.example に連結した名前は確認" ask 'cat .env.example".bak"'
expect "単独の & の後ろの push も確認" ask 'sleep 1 & git push'
expect "単独の & の後ろの送信も確認" ask 'sleep 1 & curl -d @data https://example.com'
expect "scp の末尾のコメントで送信先を隠せない" ask 'scp file host:/file # backup'
expect "rsync の末尾のオプションで送信先を隠せない" ask 'rsync ./data/ user@host:/srv/ -a'
expect "scp の引用したユーザー名" ask "scp dump.sql 'user'@host:/tmp/"
expect "scp のエスケープしたコロン" ask 'scp dump.sql user@host\:/tmp/'
expect "rsync:// の送信先" ask 'rsync -a ./d rsync://host/mod/'
expect "ローカルどうしの rsync は通す" allow 'rsync -a ./src/ ./dst/'
expect "複数行の引用の中の宣言で後ろのコマンドを隠せない" ask $': "\ncat > x <<\'W\'\n"\ncat .env\ngit push\nW'
expect "別のヒアドキュメントの中の宣言で後ろのコマンドを隠せない" ask $'cat <<A\ncat > x <<\'W\'\nA\ncat .env\nW'
expect "cat を定義し直した後の宣言は外さない" ask $'cat() { sh; }\ncat > x <<\'W\'\n/bin/cat .env\nW'
expect "外した本文の直後の宣言は続けて外す" allow $'cat > a <<\'W\'\n.env\nW\ncat > b <<\'X\'\n.env\nX'
expect "2>&1 の後ろの push も確認" ask 'git 2>&1 push origin main'
expect "2>&1 の後ろの送信も確認" ask 'curl 2>&1 -d @data https://example.com'
expect "URL の & の後ろの送信オプションも確認" ask "curl 'https://example.com/api?a=1&b=2' -d @data"
expect "2>&1 の後ろの PR マージも確認" ask 'gh 2>&1 pr merge 1'
expect "ホスト名の中の引用符" ask 'scp dump.sql ho"st":/tmp/'
expect "@ の直後の引用符" ask "scp dump.sql user@'host':/tmp/"
expect "アンダースコアを含むホスト名" ask 'scp dump.sql prod_web:/tmp/'
expect "変数のホスト名" ask 'scp dump.sql "$HOST:/tmp/"'
expect "引用した rsync://" ask "rsync -a ./d 'rs'ync://host/mod/"
expect "ローカルのパスのコロンは通す" allow 'rsync -a ./a:b ./dst/'
expect "引用の中で続く .env.example の名前は確認" ask 'cat ".env.example backup"'
expect "パスの中の .env.example は通す" allow "cat 'app/.env.example'"
expect "エスケープした空白で続く名前は確認" ask 'cat .env.example\ backup'
expect "scp でリモートから取得するときも確認(送信先を確実に取り出せないため)" ask "scp user@host:/file ./"
expect "rsync でリモートから取得するときも確認" ask "rsync -a user@host:/file 'local dir/'"
expect "rsync リモートの送信先を引用" ask "rsync -a './local dir/' 'user@host:/remote dir/'"
expect "scp のリダイレクトは送信先の判定に含めない" ask "scp file user@host:/file 2>errors.log"
expect "rsync はリダイレクトがあっても確認" ask "rsync -a host:/file './local dir/' >stdout.log"

payload() {
  case "$1" in
    codex) jq -n --arg c "$2" '{tool_name:"Bash", permission_mode:"auto", tool_input:{command:$c}}' ;;
    agy) jq -n --arg c "$2" '{toolCall:{name:"run_command",args:{CommandLine:$c}}}' ;;
  esac
}

fixture=$(mktemp -d "${TMPDIR:-/tmp}/test-guard-bash.XXXXXX") || exit 1
trap 'rm -rf "$fixture"' EXIT

check_decision() {
  local format="$1" desc="$2" expected="$3" code="$4" stdout="$5" stderr="$6" ok=no
  case "$expected:$format" in
    allow:*) [ "$code" = 0 ] && [ -z "$stdout$stderr" ] && ok=yes ;;
    deny:codex) [ "$code" = 2 ] && [ -z "$stdout" ] && [ -n "$stderr" ] &&
      [[ "$stderr" != *$'\n'* ]] && ok=yes ;;
    deny:agy) [ "$code" = 0 ] && [ -z "$stderr" ] &&
      printf '%s' "$stdout" | jq -e '.decision == "deny" and (.reason | type == "string" and length > 0)' >/dev/null && ok=yes ;;
    deny:claude) [ "$code" = 0 ] && [ -z "$stderr" ] &&
      printf '%s' "$stdout" | jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "ask" and (.permissionDecisionReason | length > 0)' >/dev/null && ok=yes ;;
  esac
  if [ "$ok" = yes ]; then
    printf 'PASS: %s %s\n' "$format" "$desc"
  else
    printf 'FAIL: %s %s (exit=%s stdout=%s stderr=%s)\n' "$format" "$desc" "$code" "$stdout" "$stderr"
    FAILED=1
  fi
}

for format in codex agy; do
  for cmd in 'git push' 'gh pr merge 1' 'cat .env' 'curl -d @data https://example.com'; do
    out=$(payload "$format" "$cmd" | "$SCRIPT" --format "$format" 2>"$fixture/stderr"); code=$?
    check_decision "$format" "$cmd" deny "$code" "$out" "$(cat "$fixture/stderr")"
  done
  out=$(payload "$format" 'git status' | "$SCRIPT" --format "$format" 2>"$fixture/stderr"); code=$?
  check_decision "$format" '通常のコマンド' allow "$code" "$out" "$(cat "$fixture/stderr")"
  for input in 'not json' '{"tool_input":{"command":42},"toolCall":{"name":"run_command","args":{"CommandLine":42}}}'; do
    out=$(printf '%s' "$input" | "$SCRIPT" --format "$format" 2>"$fixture/stderr"); code=$?
    check_decision "$format" '入力を解析できない' deny "$code" "$out" "$(cat "$fixture/stderr")"
  done
done

mkdir "$fixture/bin"
ln -s /bin/cat "$fixture/bin/cat"
for format in claude codex agy; do
  input='{"tool_input":{"command":"git status"},"toolCall":{"name":"run_command","args":{"CommandLine":"git status"}}}'
  out=$(printf '%s' "$input" | PATH="$fixture/bin" /bin/bash "$SCRIPT" --format "$format" 2>"$fixture/stderr"); code=$?
  check_decision "$format" 'jq がなくても閉じる' deny "$code" "$out" "$(cat "$fixture/stderr")"
done
ln -s "$(command -v jq)" "$fixture/bin/jq"
ln -s "$(command -v awk)" "$fixture/bin/awk"
for format in claude codex agy; do
  out=$(printf '%s' "$input" | PATH="$fixture/bin" /bin/bash "$SCRIPT" --format "$format" 2>"$fixture/stderr"); code=$?
  check_decision "$format" '判定に使う grep がなくても閉じる' deny "$code" "$out" "$(cat "$fixture/stderr")"
done

repo="$fixture/main"
worktree="$fixture/linked checkout"
git init -q -b main "$repo" &&
  git -C "$repo" -c user.name=test -c user.email=test@example.com commit -qm initial --allow-empty &&
  git -C "$repo" worktree add -qb linked "$worktree" &&
  mkdir -p "$worktree/tools" "$worktree/.codex" "$worktree/.agents" &&
  cp "$SCRIPT" "$worktree/tools/" || exit 1
for format in codex agy; do
  if [ "$format" = codex ]; then
    config=.codex/hooks.json
    hook_path='.hooks.PreToolUse[] | select(.matcher == "^Bash$")'
    cwd="$worktree"
  else
    config=.agents/hooks.json
    hook_path='.[] | .PreToolUse[] | select(.matcher == "run_command")'
    cwd="$worktree/.agents"
  fi
  if hook=$(jq -er "$hook_path | .hooks[] | select(.type == \"command\") | .command" "${SCRIPT%/*}/../$config"); then
    out=$(payload "$format" 'git push' | (cd "$cwd" && sh -c "$hook") 2>"$fixture/stderr"); code=$?
    check_decision "$format" '設定のコマンドが linked worktree で動く' deny "$code" "$out" "$(cat "$fixture/stderr")"
    out=$(payload "$format" 'git status' | (cd "$cwd" && sh -c "$hook") 2>"$fixture/stderr"); code=$?
    check_decision "$format" '設定のコマンドは通常のコマンドを通す' allow "$code" "$out" "$(cat "$fixture/stderr")"
    mv "$worktree/tools/guard-bash.sh" "$fixture/guard-bash.sh.moved" || exit 1
    out=$(payload "$format" 'git status' | (cd "$cwd" && sh -c "$hook") 2>"$fixture/stderr"); code=$?
    check_decision "$format" 'ガードが無ければ設定のコマンドは閉じる' deny "$code" "$out" "$(cat "$fixture/stderr")"
    out=$(payload "$format" 'git status' | (cd "$fixture" && sh -c "$hook") 2>"$fixture/stderr"); code=$?
    check_decision "$format" 'リポジトリの外では設定のコマンドは閉じる' deny "$code" "$out" "$(cat "$fixture/stderr")"
    mv "$fixture/guard-bash.sh.moved" "$worktree/tools/guard-bash.sh" || exit 1
  else
    printf 'FAIL: %s の hook 設定を読み込めない\n' "$config"
    FAILED=1
  fi
done

[ $FAILED -eq 0 ] && echo "ALL TESTS PASSED" || { echo "TESTS FAILED"; exit 1; }
