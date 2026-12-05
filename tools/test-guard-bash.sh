#!/usr/bin/env bash
# tools/guard-bash.sh のテスト。PreToolUse フックの入力 JSON を標準入力で渡し、
# critical なコマンドだけ ask を返し、それ以外は何も出さないことを確かめる。
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/guard-bash.sh"
FAILED=0

decide() { # <command> → ask か空
  jq -n --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}' | "$SCRIPT" |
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

[ $FAILED -eq 0 ] && echo "ALL TESTS PASSED" || { echo "TESTS FAILED"; exit 1; }
