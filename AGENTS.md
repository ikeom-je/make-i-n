# AGENTS.md — 全エージェント共通の基本ルール

dot-agent は、指揮者(オーケストレーター)と奏者(worker)が issue 単位の小さなサイクル(**bolt**)で
開発を回すためのテンプレート。ここには**どのハーネスでも守る基本だけ**を書き、詳しい手順はスキルと
docs を必要なときに読む。プロジェクト固有の情報は末尾の「プロジェクト固有」に書く。

## 自分のハーネスの固有事項

モデルの指定方法・スキルやプラグインの仕組み・権限はハーネスごとに違うので、自分の固有ファイルも読む。

| ハーネス | 固有ファイル | 既定役割 |
|---|---|---|
| Claude Code | [.agents/harness/claude-code.md](.agents/harness/claude-code.md)(CLAUDE.md から自動で読まれる) | 指揮者 |
| Codex | [.agents/harness/codex.md](.agents/harness/codex.md)(作業前に読む) | 奏者 |
| Antigravity(agy)・Gemini CLI | [.agents/harness/antigravity.md](.agents/harness/antigravity.md)(agy は GEMINI.md として自動で読む。Gemini CLI は作業前に読む) | 奏者 |
| その他(DeepSeek Harness など) | [.agents/harness/other.md](.agents/harness/other.md)(作業前に読む) | 奏者 |

subagent・委譲先として起動されたときは、エージェント定義と委譲プロンプトの役割がこの既定より優先する。

## 役割

- **指揮者**: 計画・判断・委譲・検証・グリーン判定・レビューの最終採否を担う(委譲しない)。委譲先の
  自己申告 GREEN は使わず、テストは自分でクリーンな状態で実行する。レビュー指摘は自分で確かめて採否を決める。
- **奏者**: 渡された spec / plan の範囲だけで作業し、結果をダイジェスト(変更ファイル・要約・実行した検証と
  結果・未解決事項)で返す。範囲外の変更はしない。GREEN を断定しない。一次レビューでは指摘だけを返す。
  Web 調査には出典 URL を添える。
- 誰に何を任せ、どのモデルで動かすかは [roster.md](docs/process/roster.md)、委譲の判断と呼び出し方は
  [cli-routing](.agents/skills/cli-routing/SKILL.md)。迷ったら指揮者が自分でやる。

## 基本ワークフロー(どのプロジェクトでも守る)

1 トピック = 1 issue = 1 ブランチ = 1 worktree。進め方の詳細は [bolt](.agents/skills/bolt/SKILL.md) スキル。

1. **issue** — 課題・やること・やらないこと・完了の定義を書く
2. **worktree** — `tools/new-bolt.sh <topic> <issue番号>` でブランチ・worktree・`docs/work/<topic>/intent.md` を作り、
   規模(標準/軽量修正。条件は [roster.md](docs/process/roster.md))を書く
3. **spec** — spec を書いてレビューしてから実装する(規模が軽量修正なら intent.md で兼ねてよい)
4. **テストと実装** — テストを先に書いて失敗を確かめ、実装する。正式グリーン判定(下の「プロジェクト固有」)を
   指揮者が自分で実行する
5. **レビュー** — 作成者と別のモデルにレビューさせる(使えなければ同じモデルの cross-reviewer で、その旨を記録する。
   [cross-review](.agents/skills/cross-review/SKILL.md))
6. **外に出す前** — コミット・push・PR・委譲プロンプトの前に [sanitize](.agents/skills/sanitize/SKILL.md)
7. **収束** — 知見を [docs/knowledge/](docs/knowledge/README.md) に残し(無ければ PR に「なし」)、`docs/work/<topic>/` を消す
8. **マージ** — コミット(Why を書く)→ PR(`Closes #<番号>` と検証記録)→ squash merge →
   **MERGED を確かめてから**ブランチと worktree を消す

同じ原因の修正やレビューの往復が上限([lifecycle.md の収束パラメータ](docs/process/lifecycle.md))を
超えたら、記録して人間に戻す。大きすぎる bolt は分ける。

## 原則

1. **表現** — コード=How / テストコード=What / コミットログ=Why / コードコメント=Why not
2. **証拠** — 成功の主張ではなく、実行したコマンドと結果を残す(PR の検証記録)
3. **小さく** — 1 bolt は1セッションで終わる大きさにする。intent.md に無い変更は混ぜずに分ける

## 禁止事項

- 検証していない変更をコミットする
- テストを弱める修正(skip・アサーション緩和・無断モック化・環境の書き換え)で通す
- 秘密情報(.env・鍵・トークン・顧客データ)を読む・コミットする・成果物や委譲プロンプトに貼る
  (credentials はアプリに環境変数で渡し、値は `.env` に置く。変数名とデフォルト値だけを `.env.example` で
  git 管理し、こちらは自由に読み書きしてよい。`.env.example` 以外の `.env.*` は秘密情報として扱う)
- `.agents/denylist.txt` のパスを読む・書く(判定は `tools/dir-access.sh allowed`)
- 外部スキル・エージェント定義を、検査と人間の承認なしに導入する([skill-install](.agents/skills/skill-install/SKILL.md))

## スキルと文書(該当する作業のときに読む)

| いつ | 読むもの |
|---|---|
| bolt を始める・再開する | [bolt](.agents/skills/bolt/SKILL.md)、全体のフェーズは [lifecycle.md](docs/process/lifecycle.md)、進め方の型は [workflows.md](docs/process/workflows.md) |
| 委譲する・CLI を使い分ける・権限で止まらないコマンドを書く | [cli-routing](.agents/skills/cli-routing/SKILL.md)、担当とモデルは [roster.md](docs/process/roster.md) |
| issue・ブランチ・worktree・マージ | [git.md](docs/process/git.md) |
| テスト | [test.md](docs/process/test.md) |
| レビュー | [review.md](docs/process/review.md)(運用)+ [cross-review](.agents/skills/cross-review/SKILL.md)(手順) |
| 外に出す前 | [sanitize](.agents/skills/sanitize/SKILL.md) |
| 知見を残す・探す | [docs/knowledge/README.md](docs/knowledge/README.md)。検索は `tools/search-knowledge.sh <キーワード>` |
| リリース | [release.md](docs/process/release.md) |
| 企画・UX(PRFAQ・UX調査・ユーザーストーリー・UX設計) | [prfaq](.agents/skills/prfaq/SKILL.md) / [ux-research](.agents/skills/ux-research/SKILL.md) / [user-story](.agents/skills/user-story/SKILL.md) / [ux-design](.agents/skills/ux-design/SKILL.md) |
| 編成の見直し・外部スキルの導入 | [roster-review](.agents/skills/roster-review/SKILL.md) / [skill-install](.agents/skills/skill-install/SKILL.md) |
| 各ハーネスのベストプラクティス | [cli-best-practices.md](docs/process/cli-best-practices.md) |
| 作業・設計のテンプレート | [docs/work/README.md](docs/work/README.md) / [docs/design/templates/](docs/design/templates/)(プロジェクトの方針は steering/) |
| プロダクト成果物のテンプレート | [docs/product/templates/](docs/product/templates/) |

## 記述言語

日本語主体。コード識別子・コマンド・技術用語は英語のまま。

## プロジェクト固有

### 必ず守ること

- **言語は日本語** — 会話・進捗報告・計画・コミットメッセージ・issue / PR・ドキュメント・コードコメントに加え、
  subagent や委譲先からの報告も日本語で書く(コード識別子・コマンド・技術用語は英語のまま。アプリの日英の文言は対象外)。
  委譲先は会話の言語設定を引き継がないので、委譲プロンプトに「報告も、作る文書・コメントも日本語で書く」と必ず書く。
- **変更するのは make-i-n だけ** — ファイルの編集・git 操作・デプロイは、このリポジトリ(と `.worktree/` 配下)の中だけで行う。
  dot-agent を含む他のリポジトリと、ホーム配下の設定(`~/.claude` など)は参照だけにする(一時ファイルと、ハーネスの memory は除く)。
  - 権限があることは許可ではない。`allowlist.txt` の `rw`・`--add-dir`・`additionalDirectories` で書ける状態でも変えない。
    この規則はスキルや docs の一般的な手順より優先し、委譲プロンプトにも「make-i-n の外は変更しない」と書く。
  - 他のリポジトリで直すべきことが見つかったら、指揮者が状況・原因・対応案を書いた issue をそのリポジトリに作って報告し、
    そこで終える(本文は出す前に [sanitize](.agents/skills/sanitize/SKILL.md) を通す)。外に書いてよいのはこの issue だけで、奏者は issue を作らず指揮者に報告する。
  - ユーザーが他のリポジトリの変更を明示して頼んだときだけ、頼まれた範囲で例外とする。

### プロダクトとコマンド

- プロダクト概要: 自己紹介フレームワーク(1 profile × talk 定義 × web/slides/print/PPTX、GenMedia 連携)。
  詳細は [docs/product.md](docs/product.md) / [docs/architecture.md](docs/architecture.md)
- 技術スタック: Node.js 24(ESM・フレームワークなし)/ `node:http` / `yaml` / `pptxgenjs`(ローカル同梱配信)/
  テスト `node:test` + Playwright(e2e、インストール済み Chrome を使用)
- ビルド: 不要 / 起動: `npm start` / テスト: `npm test`(グリーン判定の正式コマンド)/ 検証: `npm run validate`
- e2e(任意・サーバー起動中): `BASE_URL=http://127.0.0.1:8080 npm run test:e2e`
- ドキュメント・スキルの検証: `./tools/check-links.sh && ./tools/test-check-links.sh && ./tools/link-agents.sh check`
- マージ先ブランチ: `dev`(bolt の PR は `dev` へ squash merge し、`dev` から既定ブランチ `main` へは別の PR で merge commit にする。
  `Closes #<番号>` で issue が閉じるのは `main` に入ったとき)

### データと進め方

- **分離原則**: リポジトリはフレームワーク(パーツ・表現・ビュー・言語)のみ。個人データ・credentials・非公開データは
  すべて `data/private/`(git 管理外。`.env` も `data/private/.env`。テンプレートは .env.example)
- **認証は環境変数で**: credentials は `.env` に集め、プログラムが環境変数として読む。エージェントは `.env` の
  中身を読まず、コマンド経由で参照させる。worktree の `.env`(`data/private/.env` のような下位のものも含む)は
  メインの実体へのシンボリックリンク(`tools/new-bolt.sh` が作る。コピーしない)
- 自己紹介の内容を本人と対話して集めるとき: [docs/intake.md](docs/intake.md)([intro-intake](.agents/skills/intro-intake/SKILL.md) スキル)。
  `npm run intake -- init|note|check` / `npm run intake:build`
- worktree には `node_modules` が無いので、最初に `npm ci` してからグリーン判定する。レビューの委譲には
  「テストは指揮者が実行済み。`npm test` などは実行しない」と書き、agy には差分を本文に埋め込んで「シェルを使わない」と書く
  (agy が `npm test` を起動してタイムアウトした、`git diff` の許可が出ず空応答になった — [insights](docs/knowledge/insights.md))
- 運用は issue ベース(1 bolt = 1 issue、[git.md](docs/process/git.md))。日付ベースの
  ドキュメントは作らない(記録は issue / PR、知見は [docs/knowledge/](docs/knowledge/README.md))
- **dot-agent の更新**: dot-agent のクローンから `init.sh <make-i-n の worktree> --update` を実行する(導入記録は
  `.agents/dot-agent.json`)。クローンが古ければ、`git pull` は自分でせずユーザーに頼む。`.dot-agent.new` ができたら手で統合して消す。make-i-n 固有の事項はこの節に書き、
  配布元のあるファイル(スキル・docs/process など)はなるべく変えない。
