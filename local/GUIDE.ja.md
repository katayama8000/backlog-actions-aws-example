# ローカルで Backlog Git の CI を試す

[概要](../README.md) ／ [AWS 版](../aws/GUIDE.ja.md) ／ [初回 push](../FIRST_PUSH.ja.md)

**AWS アカウントは不要です。** 1台の PC で Server と Worker を別々のコンテナとして動かし、実際の Backlog Git から通知を受け取ります。

| 目的 | 進み方 |
| --- | --- |
| push してテストを動かす | 下の手順 1〜3 を実行 |
| AWS テンプレートだけを確認する | [Floci の手順](#floci) へ。Backlog の設定は不要 |

> [!WARNING]
> Worker は Docker ソケット経由でホストを操作できます。専用の検証環境と信頼できるコードを使ってください。Webhook はプロジェクト単位なので、ほかのリポジトリの通知もトンネルを通ります。

## 構成

~~~mermaid
flowchart LR
  Git["Backlog Git"] -->|HTTPS| Tunnel["一時トンネル"]
  Tunnel -->|localhost 18080| Proxy["Caddy"]
  Proxy --> Server
  Worker -->|HTTPS 8443| Proxy
  Worker -->|SSH| Git
  Worker -->|act| Job["Docker · node test.js"]
  Server --> DB[("SQLite")]
  Dashboard["localhost 18081"] --> DB
~~~

ジョブの外部通信と外部 Actions は無効です。Worker は Git の取得と結果送信のために通信します。

## 1. 手元に用意する

- Git、Docker Compose v2、Bash、OpenSSL、cloudflared
- 検証用 Backlog プロジェクトと Webhook を登録できる権限
- `main` ブランチがある Backlog Git リポジトリ
- 読み取り専用の SSH 秘密鍵と、別経路でホスト鍵を確認した `known_hosts`

~~~sh
git clone https://github.com/katayama8000/backlog-actions-aws-example.git
cd backlog-actions-aws-example
~~~

## 2. Server と Worker を起動する

以下の SSH URL とファイルのパスを自分の環境に合わせて変更します。

~~~sh
export REPO='demo@demo.git.backlog.com:/DEMO/app.git'
export BRANCH=main
export SSH_KEY="$HOME/.ssh/backlog-demo"
export KNOWN_HOSTS="$HOME/.ssh/backlog-demo-known-hosts"
bash local/start.sh
~~~

最後に `コミットSHA  refs/heads/main` が表示されれば、Worker から Git を読み取れています。[ダッシュボード](http://127.0.0.1:18081/) は初回の実行まで空でも正常です。

秘密鍵とトークンのコピーは Docker ボリュームに、トークンは `local/.state` にも保存されます。同じ Docker ホストで複数の検証を同時に実行しないでください。

## 3. Backlog から通知を受け取る

別のターミナルでトンネルを起動し、検証中は開いたままにします。

~~~sh
cloudflared tunnel --url http://127.0.0.1:18080
~~~

| 設定先 | 指定する内容 |
| --- | --- |
| Backlog のプロジェクト設定 → Webhook | 新規追加 |
| 通知対象 | Git プッシュのみ |
| URL | 発行された HTTPS URL ＋ `/webhook/` ＋ `local/.state/webhook_token` の値 |

> [!CAUTION]
> URL 全体が秘密情報です。公開するのは受付用の `18080` だけです。画面用の `18081` は公開しないでください。

**[次へ → 3ファイルを push してテスト結果を見る](../FIRST_PUSH.ja.md)**

## 検証を終える

1. Backlog から今回追加した Webhook を削除します。
2. トンネルのターミナルで Ctrl+C を押します。
3. 手順 2 と同じターミナルで以下を実行します。

~~~sh
DOCKER_GID=0 docker compose -f local/compose.yaml down
~~~

停止後も履歴と鍵のコピーは残ります。検証環境を完全に破棄するときだけ、上のコマンドの末尾に `-v` を付けて実行し、`local/.state` を削除して専用鍵を失効させます。

<a id="floci"></a>

## 任意の検証 — Floci で AWS テンプレートを確認する

リポジトリ直下で Docker、Bash、curl、AWS CLI v2 を使います。

~~~sh
bash local/check-stack.sh
~~~

Floci を 127.0.0.1:24567 に一時起動し、ダミー認証情報と固定のローカル接続先で [stack.yaml](../aws/stack.yaml) を読み込みます。EC2 2台、セキュリティグループ2個、Elastic IP の作成記録を確認したら Floci を停止します。

**CREATE_COMPLETE は実機の起動を保証しません。** Docker ソケットを Floci に渡していないため、EC2 は API 上の記録です。このバージョンではインスタンスに default グループが表示され、EBS 設定や Elastic IP の関連付けも一部無視されます。実際の AMI、課金、経路、アクセス制御、永続化は AWS で確認してください。
