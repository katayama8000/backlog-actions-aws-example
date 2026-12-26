# 最初の push から結果を確認するまで

[ローカル環境](local/GUIDE.ja.md) または [AWS 環境](aws/GUIDE.ja.md) で、Worker の起動と Webhook の登録が済んだら、ここからは開発者の PC で作業します。

## 1. テスト用の3ファイルをコピーする

**Backlog Git の検証用リポジトリ**をクローンし、対象ブランチを開きます。以下では `main` を使います。同名のファイルがある場合は上書きせず、空の検証用リポジトリを用意してください。

| コピー元 | コピー先 |
| --- | --- |
| [ワークフロー](.backlog/workflows/ci.yml) | `.backlog/workflows/ci.yml` |
| [テスト](test.js) | `test.js` |
| [テスト対象](index.html) | `index.html` |

## 2. Backlog Git に push する

検証用リポジトリのルートで、まず送信先とブランチを確認します。

~~~sh
git remote get-url origin
git branch --show-current
~~~

送信先が指定した Backlog Git、ブランチが `main` なら実行します。

~~~sh
git add .backlog/workflows/ci.yml test.js index.html
git commit -m "Run the first Backlog Actions test"
git push origin main
git rev-parse HEAD
~~~

## 3. 同じコミットの結果を見る

[ローカル版の画面](http://127.0.0.1:18081/) または [AWS 版の画面](http://127.0.0.1:8081/) を更新します。AWS 版は管理者が開いた SSH トンネルが必要です。

最後のコマンドで表示されたコミット SHA と一致する実行を開きます。

| 操作 | 期待する結果 | ログに出る文字列 |
| --- | --- | --- |
| 3ファイルをそのまま push | `passed` | `Site checks passed` |
| `index.html` の `<h1>...</h1>` の行を削除してコミット・push | `failed` | `Expected a non-empty h1` |
| 見出しを戻してコミット・push | `passed` | `Site checks passed` |

毎回、結果が出てから次の変更を送ってください。短時間に続けて push すると、すでにブランチの先頭から外れたコミットはスキップされることがあります。

結果が出ない場合は、Webhook の通知対象が「Git プッシュ」か、リポジトリとブランチが設定どおりかを確認します。Webhook のテスト送信だけでは実際のコミットを検証できません。
