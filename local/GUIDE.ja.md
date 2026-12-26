# AWS 契約なしで Backlog Git からの CI を試す

この検証では AWS アカウントを使いません。Backlog の実プロジェクトを使う場合、プロジェクト管理者の協力が必要です。外部サービスに送ってよい検証専用プロジェクトと、信頼できるコードだけを使ってください。

## 1. AWS テンプレートを確認する

リポジトリ直下で Docker、Bash、curl、AWS CLI v2 を使います。

~~~sh
bash local/check-stack.sh
~~~

Floci を 127.0.0.1:24567 に一時起動し、ダミー認証情報と固定のローカル接続先で [stack.yaml](../aws/stack.yaml) を読み込みます。EC2 2台、セキュリティグループ2個、Elastic IP の作成記録を確認したら Floci を停止します。

**CREATE_COMPLETE は実機の起動を保証しません。** Docker ソケットを Floci に渡していないため、EC2 は API 上の記録です。このバージョンではインスタンスに default グループが表示され、EBS 設定や Elastic IP の関連付けも一部無視されます。実際の AMI、課金、経路、アクセス制御、永続化は AWS で確認してください。

## 2. Server と Worker を実際に動かす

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

ここからは Floci とは独立した Docker Compose 環境です。EC2 の役割を同一 Docker ホスト上の別コンテナで再現します。Worker は Docker ソケットを通じてホストを操作できるため、専用の検証環境を使います。ジョブの通信は none、外部 Actions は無効です。

Docker Compose v2、OpenSSL と、対象リポジトリを読み取れる専用 SSH 秘密鍵、別経路でサーバー鍵を確認済みの known_hosts を用意します。以下はリポジトリ直下で実行します。

~~~sh
export REPO='demo@demo.git.backlog.com:/DEMO/app.git'
export BRANCH=main
export SSH_KEY="$HOME/.ssh/backlog-demo"
export KNOWN_HOSTS="$HOME/.ssh/backlog-demo-known-hosts"
bash local/start.sh
~~~

実際の SSH URL とファイルのパスに変更してください。起動時に Worker の TLS・認証と Git ブランチの読み取りを確認します。秘密鍵とトークンは専用 Docker ボリュームにコピーされ、トークンは local/.state にも保存されます。同じ Docker ホストで別の検証を同時に実行しないでください。

## 3. 実際の push を確認する

1. cloudflared をインストールし、別ターミナルで `cloudflared tunnel --url http://127.0.0.1:18080` を実行します。テスト用の一時 URL です。ダッシュボードや Docker ソケットは公開しません。
2. Backlog プロジェクトの Webhook に Git プッシュだけを指定し、発行された HTTPS URL の末尾に `/webhook/` と local/.state/webhook_token の値を付けます。URL は秘密情報です。プロジェクト内の他リポジトリの通知もトンネルを通るため、専用プロジェクトを推奨します。
3. [導入ガイド](../aws/GUIDE.ja.md) の手順5にある3ファイルを対象ブランチに push します。[ダッシュボード](http://127.0.0.1:18081/) でコミット SHA、passed、Site checks passed を確認します。
4. **先に今回の Webhook を Backlog から削除**し、トンネルを終了します。ダッシュボードはローカルで引き続き利用できます。

## 終了

上記の REPO を設定したシェルで `DOCKER_GID=0 docker compose -f local/compose.yaml down` を実行します。これは履歴と鍵のボリュームを残します。不要になったら、この検証の履歴と秘密鍵コピーが消えることを確認してから down に -v を付け、local/.state も削除してください。専用鍵の失効も忘れずに行ってください。
