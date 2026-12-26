# Backlog Git に push して AWS 上でテストを動かす

開発者が行うのは、普段どおりの git push です。Backlog が通知を送り、社内の管理者が AWS に設置した Backlog Actions がテストします。合格するとダッシュボードのログに **Site checks passed** と表示されます。この例で実行するのは HTML のタイトルと見出しのテストです。

個人開発の非公式プレビューです。ヌーラボの提供・サポート対象外です。信頼できるメンバーだけが変更できる検証用リポジトリでお試しください。AWS 実機での通し検証は未実施です。

## 全体図

~~~mermaid
flowchart TB
  Dev["開発者"] -->|1. git push| Git["Backlog Git · main"]
  Git -->|2. Git プッシュ通知 HTTPS 443| Proxy
  subgraph AWS["お客さまの AWS アカウント · 既存 VPC"]
    subgraph A["EC2 ① 受付サーバー"]
      Proxy["Caddy · HTTPS"] -->|localhost 8080| API["Backlog Actions Server"]
      API <--> DB[("SQLite · EBS")]
      UI["Dashboard · localhost 8081"] --> DB
    end
    subgraph B["EC2 ② テスト専用マシン"]
      W["Worker"] -->|3. ジョブ取得 · 結果送信 HTTPS 8443| Proxy
      W -->|5. act| Test["Docker 内で node test.js"]
    end
  end
  W -->|4. SSH でコード取得| Git
  Dev -->|6. 管理者の SSH トンネル| UI
~~~

受付サーバーには Git 秘密鍵も Docker ソケットもマウントしません。テスト専用マシンが自分から仕事を取りに行くため、Worker の API をインターネットに公開する必要はありません。テストは外部通信なしで実行します。ホストの外向き通信はこのテンプレートでは制限しません。

## 1. 管理者が AWS に2台用意する

[stack.yaml](stack.yaml) を CloudFormation の「スタックの作成」でアップロードします。対象は新規の検証用ホストです。次の項目を指定してください。

| 項目 | 指定するもの |
| --- | --- |
| Vpc / Subnet | 社内環境から隔離した既存 VPC と、インターネットゲートウェイへの経路がある同一 VPC のパブリックサブネット |
| UbuntuImage | 対象リージョンの Canonical 公式 Ubuntu Server 24.04 LTS amd64 AMI。ルートは /dev/sda1 |
| AdminIP | 管理者の固定グローバル IPv4 アドレス。末尾の /32 は不要 |
| AdminKey | 管理者の EC2 SSH キーペア名。Backlog の鍵とは分けます |

**料金が発生します。** t3.medium 2台、暗号化 gp3 各30 GiB、パブリック IPv4 2個（受付側は Elastic IP）、通信等が対象です。スタックはマシンとセキュリティグループを用意します。アプリと DNS は次の手順で設定します。冗長化や自動バックアップは含みません。

出力の ServerPublicIP に、所有するホスト名の A レコードを直接向けます。以下の ci.example.com はすべてその名前に、10.0.0.5 は ServerPrivateIP に置き換えます。プロキシや AAAA レコードは使いません。SSH は管理者 IP から両ホストの ubuntu ユーザーに接続します。

## 2. 両方の EC2 で共通の準備

各ホストに SSH で接続し、以下を実行します。初回だけ Docker と検証済みチェックサムの v0.2.0 配布パッケージを用意します。

~~~sh
git clone https://github.com/katayama8000/backlog-actions-aws-example.git
cd backlog-actions-aws-example
bash aws/prepare.sh
cd aws/backlog-actions-compose
~~~

以降のホスト上のコマンドはこのディレクトリから実行します。秘密情報を Git や CloudFormation に入力しないでください。

## 3. 受付サーバーだけで実行

~~~sh
make server-init
sudo install -d -m 0700 /etc/backlog-actions
sudo bash -euC -c '
  umask 077
  for name in webhook_token worker_token; do
    file=/etc/backlog-actions/$name
    openssl rand -hex 32 > "$file"
    chown 10001 "$file"
    chmod 0400 "$file"
  done'
~~~

deploy/compose/server.env の BACKLOG_SSH_URL を Backlog の対象リポジトリからコピーした SSH URL に、BACKLOG_BRANCH を main にします。次に HTTPS を設定します。Caddy は公開 DNS と TCP 443 を使って証明書を取得します。

~~~sh
sudo make server-up
sudo apt-get install -y caddy
sed -e 's/{$CI_HOST}/ci.example.com/g' -e 's/{$SERVER_PRIVATE_IP}/10.0.0.5/g' ../Caddyfile | sudo tee /etc/caddy/Caddyfile >/dev/null
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl enable --now caddy
sudo systemctl reload caddy
curl -sS -o /dev/null -w '%{http_code}\n' https://ci.example.com/worker/claim
~~~

証明書取得後に 404 が返ることを確認します。公開側は POST /webhook/* だけを転送します。アクセスログは有効にせず、URL に含まれるトークンを共有しないでください。

## 4. Worker だけで実行

受付サーバーの /etc/backlog-actions/worker_token **だけ**を安全な経路で同じパスに転送し、所有者 UID 10001、モード 0400 にします。/etc/backlog-actions/ssh に対象リポジトリを読み取れる専用の id_ed25519 と、別経路でホスト鍵を照合した known_hosts を配置します。ディレクトリと中のファイルは UID 10001 所有、ディレクトリは 0700、秘密鍵は 0600 にします。

~~~sh
make worker-init
stat -c %g /var/run/docker.sock
~~~

deploy/compose/worker.env の DOCKER_GID に表示された数値を設定します。SERVER_URL を次の値に変更し、残りの2行を追記します。JOB_NETWORK と JOB_ACTIONS は none のままにします。

~~~ini
SERVER_URL=https://ci.example.com:8443
CI_HOST=ci.example.com
SERVER_PRIVATE_IP=10.0.0.5
~~~

~~~sh
worker() {
  sudo docker compose --env-file deploy/compose/worker.env \
    -f deploy/compose/worker.yaml -f ../worker.private.yaml "$@"
}
worker pull worker
worker up -d --no-build --pull never --wait
worker ps
~~~

Worker コンテナだけが同じホスト名をプライベート IP に解決します。再起動・更新時も上記の2ファイルを使ってください。通常の make worker-up ではこの設定が外れます。8443 は Worker のセキュリティグループからのみ許可します。

## 5. Backlog を連携して結果を見る

1. 検証用の Backlog Git リポジトリに main ブランチを用意します。既存ならテスト用に複製し、対象 URL と鍵を確認します。
2. Backlog のプロジェクト設定で Webhook を追加し、通知対象を Git プッシュにします。URL は **https://ci.example.com/webhook/トークン** です。末尾を受付サーバーの webhook_token ファイルの値で置き換えます。
3. 管理者の PC で次のトンネルを開き、[ダッシュボード](http://127.0.0.1:8081/) を表示します。ServerPublicIP を実際の IP に置き換えます。認証のない 8081 を外部公開しないでください。

~~~sh
ssh -N -L 127.0.0.1:8081:127.0.0.1:8081 ubuntu@ServerPublicIP
~~~

4. 開発者はこのサンプルの [.backlog/workflows/ci.yml](../.backlog/workflows/ci.yml)、[test.js](../test.js)、[index.html](../index.html) の3ファイルを同じ配置で検証用リポジトリにコピーし、そのクローンで実行します。

~~~sh
git add .backlog/workflows/ci.yml test.js index.html
git commit -m "Run the first Backlog Actions test"
git push origin main
git rev-parse HEAD
~~~

5. 画面を更新し、同じ SHA の結果が passed になり、ログに Site checks passed があることを確認します。index.html の `<h1>...</h1>` の行を削除してコミット・push すると failed、戻して再度コミット・push すると passed になります。

結果が出ない場合は通知先とブランチ、受付側の sudo make server-logs、Worker 側の worker logs を順に確認します。Webhook のテスト送信だけでは実コミットを検証できません。テストに成功してもサイトは公開されません。

## 終了する

Webhook を無効にして実行中のジョブがなくなったら、Worker で worker down、受付で sudo make server-down を実行します。必要な履歴をバックアップしてから、DNS レコードと検証用 Git 鍵を削除し、CloudFormation スタックを削除します。**削除時に EC2 のルートボリュームと実行履歴も失われます。**

参考資料は [Backlog Actions の運用手順](https://github.com/katayama8000/backlog-actions/blob/v0.2.0/deploy/compose/README.md)、[AWS セキュリティグループ](https://docs.aws.amazon.com/vpc/latest/userguide/security-group-rules.html)、[Caddy の HTTPS](https://caddyserver.com/docs/automatic-https) です。
