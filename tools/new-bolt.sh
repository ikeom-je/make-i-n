#!/usr/bin/env bash
# bolt 開始手順(worktree作成・work dir・intent.mdひな形)を1コマンド化する。
# 使い方: tools/new-bolt.sh <topic> [issue番号]
#   issue番号を省略し gh が使え、標準入力が端末なら issue 作成の下書きを表示して
#   番号入力を促す。非対話・gh 無し・NEW_BOLT_NO_GH=1 のいずれかならローカル命名
#   bolt/<topic> にフォールバックする。
#   NEW_BOLT_ISSUE=<番号> で issue番号を非対話に指定できる(テスト・自動化用)。
set -u

TOPIC="${1:-}"
ISSUE="${2:-${NEW_BOLT_ISSUE:-}}"

if [ -z "$TOPIC" ]; then
  echo "Usage: tools/new-bolt.sh <topic> [issue番号]" >&2
  exit 1
fi

case "$TOPIC" in
  *[!A-Za-z0-9-]*)
    echo "エラー: topic は英数字とハイフンのみで指定してください: '$TOPIC'" >&2
    exit 1
    ;;
esac

if [ -z "$ISSUE" ] && [ -z "${NEW_BOLT_NO_GH:-}" ] && [ -t 0 ] && command -v gh >/dev/null 2>&1; then
  echo "--- issue 下書き ---"
  echo "## 課題"
  echo "(この bolt で解きたい課題)"
  echo "## やること"
  echo "(スコープ)"
  echo "## 完了の定義"
  echo "--------------------"
  printf "issue 番号を入力(Enter でスキップしローカル命名): " >&2
  read -r ISSUE
fi

if [ -n "$ISSUE" ]; then
  case "$ISSUE" in
    *[!0-9]*)
      echo "エラー: issue番号は数字で指定してください: '$ISSUE'" >&2
      exit 1
      ;;
  esac
  BRANCH="bolt/${ISSUE}-${TOPIC}"
else
  BRANCH="bolt/${TOPIC}"
fi

# worktree の中から実行しても .worktree を入れ子にしないよう、メインの作業ツリーを基準にする。
# --show-toplevel は実行中の worktree を返し、git-common-dir の親は --separate-git-dir や
# submodule で作業ツリーと一致しないため、worktree 一覧の先頭(メイン)を使う。
WT_LIST=$(git worktree list --porcelain 2>/dev/null) || { echo "エラー: git リポジトリ内で実行してください" >&2; exit 1; }
REPO_ROOT=$(printf '%s\n' "$WT_LIST" | sed -n '1s/^worktree //p')
if printf '%s\n' "$WT_LIST" | sed -n '2,/^$/p' | grep -qx 'bare'; then
  echo "エラー: bare リポジトリには対応していません(作業ツリーのあるリポジトリで実行してください)" >&2
  exit 1
fi
COMMON_DIR=$(cd "$REPO_ROOT" && cd "$(git rev-parse --git-common-dir)" && pwd) || { echo "エラー: git ディレクトリを特定できません" >&2; exit 1; }

# 置き場所はリポジトリ内の .worktree/<ブランチ名から bolt/ を除いたもの>。リポジトリ外に置くと、
# 各 CLI のサンドボックス・権限設定で作業ディレクトリ外への読み書きになるため。
WORKTREE="${REPO_ROOT}/.worktree/${BRANCH#bolt/}"

# .gitignore に無いプロジェクトでも worktree がコミットに混ざらないよう、ローカルの exclude に足す
# (既に行があれば足さない: .gitignore の否定規則で無視されない場合に毎回増えるのを防ぐ)
EXCLUDE="$COMMON_DIR/info/exclude"
if ! git -C "$REPO_ROOT" check-ignore -q .worktree/ && ! grep -qxF '.worktree/' "$EXCLUDE" 2>/dev/null; then
  mkdir -p "$COMMON_DIR/info"
  # 末尾に改行の無い exclude に足すと既存の行と連結されるため、先に改行を補う
  if [ -s "$EXCLUDE" ] && [ -n "$(tail -c 1 "$EXCLUDE")" ]; then
    echo >> "$EXCLUDE"
  fi
  echo ".worktree/" >> "$EXCLUDE"
fi

git worktree add "$WORKTREE" -b "$BRANCH" || { echo "エラー: worktree の作成に失敗しました" >&2; exit 1; }

HOOKS_PATH=$(git -C "$WORKTREE" config --get core.hooksPath)
case "$?" in
  0)
    if [ "$HOOKS_PATH" != .githooks ]; then
      echo "案内: core.hooksPath の設定を維持し、既存の hook から .githooks/pre-commit と .githooks/pre-push を呼び出してください。" >&2
      echo "pre-push の呼び出しには Git から受け取った引数と標準入力を渡してください。" >&2
    else
      for HOOK in pre-commit pre-push; do
        [ -x "$WORKTREE/.githooks/$HOOK" ] || echo "警告: 作成した worktree に実行可能な .githooks/$HOOK がありません。" >&2
      done
    fi
    ;;
  1)
    # core.hooksPath を設定すると .git/hooks/ の hook は動かなくなるので、使っていれば切り替えを勧めない
    EXISTING_HOOKS=$(find -L "$(git rev-parse --git-common-dir)/hooks" -maxdepth 1 -type f -perm -u+x ! -name '*.sample' 2>/dev/null | head -1)
    if [ -n "$EXISTING_HOOKS" ]; then
      echo "案内: .git/hooks/ の既存の hook から .githooks/pre-commit と .githooks/pre-push を呼び出してください(core.hooksPath を設定すると既存の hook が動かなくなります)。" >&2
    else
      echo "案内: Git hook を有効にするには、リポジトリで git config core.hooksPath .githooks を実行してください。" >&2
    fi
    ;;
  *)
    echo "警告: core.hooksPath の設定を確認できませんでした。" >&2
    ;;
esac

# git 管理外の個人ファイル(.env 系・.claude/settings.local.json・.agents/allowlist.txt・
# .agents/sensitive-terms.txt)は worktree に引き継がれないので、メインの実体へのシンボリックリンクで置く。認証などは .env に集めた環境変数で行う。
# コピーしないのは、内容の分岐と秘密情報の複製を避けるため。中身は読まない。
# --exclude-standard を付けないのは、ignore 規則に載っていない未追跡の .env も対象にするため。
# 一覧は一時ファイル経由で読む(パイプにすると while が子シェルで動き、失敗を親に返せない)。
ENV_LIST=$(mktemp) || { echo "エラー: 一時ファイルを作成できません" >&2; exit 1; }
if ! git -C "$REPO_ROOT" ls-files -z --others > "$ENV_LIST"; then
  rm -f "$ENV_LIST"
  echo "エラー: 未追跡ファイルの一覧を取得できません" >&2; exit 1
fi
LINK_FAILED=0
while IFS= read -r -d '' f; do
  case "/$f" in
    */.worktree/*|*/node_modules/*) continue ;;
    */.env|*/.env.*|/.claude/settings.local.json|/.agents/allowlist.txt|/.agents/sensitive-terms.txt) ;;
    *) continue ;;
  esac
  case "$f" in *.example|*.sample|*.template) continue ;; esac
  dest="$WORKTREE/$f"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    continue
  fi
  # 途中のディレクトリがリンクだと mkdir・ln がその先(worktree の外)に書き込むので作らない
  cur="$WORKTREE"; via_link=0
  OLD_IFS=$IFS; IFS=/; set -f
  for part in $(dirname "$f"); do
    [ "$part" = "." ] && continue
    cur="$cur/$part"
    if [ -L "$cur" ]; then via_link=1; break; fi
  done
  set +f; IFS=$OLD_IFS
  if [ "$via_link" -eq 1 ]; then
    echo "エラー: リンク先の途中がシンボリックリンクのため作成しません: $f" >&2
    LINK_FAILED=1
    continue
  fi
  if mkdir -p "$(dirname "$dest")" && ln -s "$REPO_ROOT/$f" "$dest"; then
    echo "リンク: $f -> メインの作業ツリー"
  else
    echo "エラー: 個人ファイルのリンクを作成できません: $f" >&2
    LINK_FAILED=1
  fi
done < "$ENV_LIST"
rm -f "$ENV_LIST"
[ "$LINK_FAILED" -eq 0 ] || exit 1

for rel in allowlist.txt sensitive-terms.txt; do
  if [ -f "$REPO_ROOT/.agent/$rel" ] && [ ! -e "$REPO_ROOT/.agents/$rel" ]; then
    echo "警告: .agent/$rel は読まれません。.agents/$rel に移してください" >&2
  fi
done

WORK_DIR="$WORKTREE/docs/work/$TOPIC"
mkdir -p "$WORK_DIR" || { echo "エラー: work ディレクトリの作成に失敗しました: $WORK_DIR" >&2; exit 1; }

{
  echo "# intent: $TOPIC"
  echo
  echo "プロファイル: standard(docs/process/workflows.md から選ぶ)"
  if [ -n "$ISSUE" ]; then
    echo "Issue: #$ISSUE"
  fi
  echo
  echo "- 解きたい課題:(1〜3行。誰が何に困っているか)"
  echo "- この bolt でやること:(スコープ。1トピックに絞る)"
  echo "- やらないこと:"
  echo "- 完了の定義:(何ができたらこの bolt を閉じるか)"
} > "$WORK_DIR/intent.md" || { echo "エラー: intent.md の作成に失敗しました" >&2; exit 1; }

echo "worktree を作成しました: $WORKTREE"
echo "ブランチ: $BRANCH"
echo "次: cd $WORKTREE && \$EDITOR docs/work/$TOPIC/intent.md"
