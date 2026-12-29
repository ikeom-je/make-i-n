# make-i-n — 自己紹介フレームワーク

人物データ(profile)を1か所に書き、talk 定義で「どのパーツをどの順に並べるか」を書くだけで、
**Web(スクロール)/ Slides(16:9・矢印キー・全画面)/ PDF / PPTX** の自己紹介を日英で出せます。
舞台裏カードから Vertex AI の画像・動画・音楽・音声合成をその場で生成してページに差し込めます。

- 設計: [docs/architecture.md](docs/architecture.md) / プロダクト: [docs/product.md](docs/product.md)
- 開発ルール: [AGENTS.md](AGENTS.md)(dot-agent 由来)

## ローカル起動

前提: Node.js 24.24.0 以上(24 系のセキュリティ修正の入った版。nvm なら `nvm install` で 24 系の最新を入れて使う。満たさない版では `npm install` が止まる)。GenMedia を使う場合のみ gcloud CLI(`gcloud auth login` 済み)。
gcloud は `brew install --cask gcloud-cli` で入れ、`gcloud auth login` と `gcloud config set project <ID>` を実行します。
サーバーは PATH に加えて Homebrew や SDK の既定の場所でも gcloud を探します。別の場所にある場合は `GCLOUD_BIN` で指定してください。
準備ができていないと、舞台裏カードに理由が表示されます(`/api/genmedia/status` の `authenticated`)。

```bash
npm install
```

```bash
mkdir -p data/private && cp .env.example data/private/.env   # GOOGLE_CLOUD_PROJECT 等を記入(GenMedia を使う場合のみ)
```

```bash
npm start             # → http://127.0.0.1:8080/
```

- `data/private/` があればそれを、無ければサンプル `data/example/` を表示します(`DATA_DIR=...` で上書き可)。
- URL パラメータ: `?talk=<id>&view=web|slides|print&lang=ja|en&slide=<n>`
- Slides: `→ / Space / PageDown` で次、`← / PageUp` で前、`Home / End`、`f` で全画面、`Esc` で Web に戻る。
- PDF: 右上「PDF」→ ブラウザの印刷ダイアログで「PDF に保存」(16:9 で1枚1ページ)。
- PPTX: 右上「PPTX」でダウンロード。CLI でも書き出せます:

```bash
npm run export:pptx -- lab-reunion-2026 en out.pptx
```

## 個人データとフレームワークの分離

- リポジトリが管理するのは **フレームワーク(パーツ・表現・ビュー・言語・GenMedia アダプタ)だけ**です。
- 自己紹介する人のデータ・認証情報・非公開データは **すべて `data/private/` 以下**に置きます
  (profile / talks / media / generated / exports / screenshots / `.env`)。`data/private/` は .gitignore 済み。
- データ形式は YAML / JSON / JSONL / Markdown。
  - `profile.(yaml|json|md)` と `profile/` ディレクトリ(ファイル名がキー。例 `profile/timeline.jsonl` → 経歴、`profile/narration.md` → 原稿)
  - JSONL は1行1項目(空行・`//` 行は無視)。Markdown は frontmatter + 本文で、本文の `# ja` / `# en` 見出しで日英を分けられる
  - 任意の名前のファイルは `"@file:profile/career.jsonl"` のように値として読み込める(データディレクトリ内のみ)
  - `talks/<id>.(yaml|json|md)`(id はファイル名)
- `data/example/` は動作確認用の架空人物サンプルです。

## AI エージェントと対話してデータを作る

Claude Code / Codex / Gemini などに「自己紹介を作りたい」と話しかけると、エージェントが
[docs/intake.md](docs/intake.md) の手順で質問し、答えを `data/private/` に書き出します。

- `profile.yaml`(基本情報・リンク・顔写真)、`profile/timeline.jsonl`(学歴・職歴のキーワード)
- `context/requests.jsonl`(要望・表現の希望を1行ずつ)
- `brief.md`(上を整理した構造化 Markdown。frontmatter の `plan` から talk を生成)

```bash
npm run intake -- init
```

```bash
npm run intake -- check
```

```bash
npm run intake:build
```

`check` は TODO のまま残っている項目や、顔写真・リンクの不足を一覧にします。`build` は持ち時間を超えていれば警告します。

## 自分のデータを作る

1. `data/example/` を `data/private/` にコピーし、`profile.yaml` を書き換える(`data/private/` は git 管理外)。
2. `data/private/talks/<id>.yaml` に並べ方を書く。参照は `$.highlights.tokens` のように profile のパス。
3. 既存素材は `data/private/media/` に置き、`profile.yaml` の `media.<slot>.file` で指定。無ければプレースホルダー表示。
   顔写真は `media.photo` に指定し、talk の title(または profile-card)に `photo: photo` と書くと丸枠で表示されます(無ければ枠だけ)。PPTX で歪まないよう `aspectRatio`(例 `"3:4"`)も書きます。
   経歴の各項目に `image: <スロット名>` と書くと写真やロゴを添えられます(ロゴはスロットに `fit: contain`)。
4. 検証:

```bash
npm run validate
```

YAML のフローマップ `{ ja: ..., en: ... }` で値にカンマを含めるときは `"..."` で囲んでください(validate が検出します)。

## リンク / QR

`profile.links` に SNS や Web の URL を書くと、`links` パーツが QR とリンクを表示します。
QR はローカルで生成するので、URL が外部サービスに送られることはありません。

```yaml
links:
  github: { type: github, url: "https://github.com/you/repo" }
  linkedin: { type: linkedin, url: "https://www.linkedin.com/in/you" }
```

`type` に指定できるのは linkedin / facebook / x / orcid / eight / github / url です。
表示は variant で選びます: `both`(QR+リンク)/ `qr` / `link`。
talk から一部だけ出すときは `items: [$.links.github]` のように書きます。
項目ごとに `show: qr | link | both` を書くと、その項目だけ表示方法を変えられます(variant より優先)。

## テスト

```bash
npm test
```

ブラウザ e2e(サーバー起動中に実行。インストール済み Google Chrome を使用。スクショは `data/private/screenshots/`、無ければ `test-e2e/screenshots/`):

```bash
BASE_URL=http://127.0.0.1:8080 npm run test:e2e
```

## AI エージェントの権限設定(開発用)

開発ルールは [AGENTS.md](AGENTS.md)(dot-agent 由来)。スキルとエージェント定義の正本は `.agents/` にあり、
Claude Code は `.claude/` のリンクから読みます(足したら `./tools/link-agents.sh sync`)。
ハーネスごとの事項は `.agents/harness/`、担当とモデルは [docs/process/roster.md](docs/process/roster.md) にあります。

Claude Code のファイル操作は `.claude/settings.json` で、**秘密情報のファイルの読み書きだけを確認**し、それ以外は自動実行に
しています。確認の対象は、設定の `ask` に並べたパス(`.env`・`.env.local` などの代表的な `.env.*`・鍵・credentials・`~/.ssh` など)です。
`data/private/` の自己紹介データは対話で読み書きする前提なので、これらのパスに当たるもの以外は確認しません。

シェルのコマンドは、PreToolUse フック `tools/guard-bash.sh` が文字列で判定します(MCP や専用のファイルツールは対象外)。

| フックが検出するコマンド | Claude Code(auto モード) | Claude Code(それ以外) | Codex・agy |
|---|---|---|---|
| 秘密情報のファイル名を含む | 確認 | 確認 | 拒否 |
| `git push`・`gh pr merge`・`curl -d` などのデータ送信・`scp` / `rsync` でのリモートとの転送(取得も含む) | 分類器に任せる | 確認 | 拒否 |

- コミット・push 時の秘密情報の検査は、clone したあとに `git config core.hooksPath .githooks` を実行すると有効になります。
- 認証情報は `.env` 系(`data/private/.env` を含む)に集め、プログラムが環境変数として読みます。
  エージェントは `.env` の中身を読みません。
- リポジトリ外の権限は `.agents/denylist.txt`(コミット済み)と `.agents/allowlist.txt`
  (`.agents/allowlist.example.txt` をコピーして作る。gitignore 済み)に1行1パスで登録し、
  clone 直後とリストを変えたとき(手動で作った worktree ではその中でも)`./tools/dir-access.sh sync` で
  `.claude/settings.local.json` に反映します。
- `tools/new-bolt.sh` で作った worktree には、`.env` 系・`.claude/settings.local.json`・`.agents/allowlist.txt`・
  `.agents/sensitive-terms.txt` がメインへのシンボリックリンクで置かれるので、メインで反映済みなら worktree での sync は要りません。

## 構成

```
src/core/        i18n・参照解決・talk 検証・メディア解決・HTML 描画・PPTX(ブラウザ/Node 共通)
src/components/  パーツ(title, career-timeline, big-number, quote, media-hero, genmedia-studio, cta, links, cover, profile-card)
src/client/      画面(ビュー切替・JP|EN・スライド操作・PPTX・GenMedia フォーム)
src/themes/      base.css(ビューの仕組み)/ google.css(テーマ)
server/          ローカルサーバー(127.0.0.1)・GenMedia アダプタ(Vertex AI)
scripts/         validate / export-pptx
data/example/    サンプル(架空人物)  ※ data/private/ は git 管理外
test/ test-e2e/  単体テスト(node:test)/ ブラウザ確認(Playwright)
```
