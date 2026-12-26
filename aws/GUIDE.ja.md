# Backlog Git に push して AWS 上でテストを動かす

[概要](../README.md) ／ [ローカル版](../local/GUIDE.ja.md) ／ [初回 push](../FIRST_PUSH.ja.md)

開発者が Backlog Git に push すると、AWS 上の Worker が HTML のタイトルと見出しをテストします。ダッシュボードで対象コミットの合否を確認できます。

> [!WARNING]
> AWS の利用料金が発生します。実 AWS での通し検証は未実施です。ヌーラボの公式サポート対象外の技術プレビューです。信頼できるメンバーだけが変更できる検証用リポジトリを使ってください。

| 担当 | 作業場所 | 作業内容 |
| --- | --- | --- |
| 管理者 | AWS コンソール・DNS | ① EC2 を2台作成し、ホスト名を設定 |
| 管理者 | 両方の EC2 | ② Docker と配布パッケージを準備 |
| 管理者 | 受付サーバー | ③ トークンを発行し、HTTPS を設定 |
| 管理者 | Worker | ④ Git の読み取りと受付への接続を設定 |
| 管理者・開発者 | Backlog・手元の PC | ⑤ Webhook を登録し、[初回 push](../FIRST_PUSH.ja.md) を確認 |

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

### スタック作成後に控える値

| 出力 | 使い道 |
| --- | --- |
| `ServerPublicIP` | 受付用ホスト名の A レコード、管理者の SSH 接続 |
| `ServerPrivateIP` | 以下の `10.0.0.5` をこの値に置換 |
| `WorkerPublicIP` | Worker への管理者の SSH 接続 |

以下の `ci.example.com` は所有するホスト名に置き換えます。A レコードは受付の公開 IP に直接向け、プロキシや AAAA レコードは使いません。SSH は管理者 IP から両ホストの `ubuntu` ユーザーに接続します。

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

### 2種類のトークンを作る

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

### 対象リポジトリと HTTPS を設定する

`deploy/compose/server.env` の2項目を編集します。

| 変数 | 設定値 |
| --- | --- |
| `BACKLOG_SSH_URL` | Backlog の対象リポジトリからコピーした SSH URL |
| `BACKLOG_BRANCH` | `main` |

Caddy は公開 DNS と TCP 443 を使って証明書を取得します。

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

### Worker に配置するファイル

受付サーバーから安全な経路で転送するのは **worker_token だけ** です。Webhook のトークンは受付側に残します。

| パス | 内容 | 権限 |
| --- | --- | --- |
| `/etc/backlog-actions/worker_token` | 受付と共通の Worker 用トークン | `0400` |
| `/etc/backlog-actions/ssh/` | SSH 設定ディレクトリ | `0700` |
| `ssh/id_ed25519` | 対象リポジトリの読み取り専用鍵 | `0600` |
| `ssh/known_hosts` | 別経路で照合したホスト鍵 | `0600` |

すべての所有者を UID 10001 にします。表の相対パスの起点は `/etc/backlog-actions/` です。

### Worker を起動する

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

**[次へ → Backlog Git に push して結果を確認する](../FIRST_PUSH.ja.md)**

### 結果が出ないとき

| 確認場所 | 確認すること |
| --- | --- |
| Backlog | Webhook の URL、Git プッシュ、対象ブランチ |
| 受付サーバー | `sudo make server-logs` で通知の受信状況 |
| Worker | 手順 4 と同じシェルで `worker logs` を実行し、接続や Git 取得のエラーを確認 |

## 終了する

Webhook を無効にして実行中のジョブがなくなったら、Worker で worker down、受付で sudo make server-down を実行します。必要な履歴をバックアップしてから、DNS レコードと検証用 Git 鍵を削除し、CloudFormation スタックを削除します。**削除時に EC2 のルートボリュームと実行履歴も失われます。**

参考資料は [Backlog Actions の運用手順](https://github.com/katayama8000/backlog-actions/blob/v0.2.0/deploy/compose/README.md)、[AWS セキュリティグループ](https://docs.aws.amazon.com/vpc/latest/userguide/security-group-rules.html)、[Caddy の HTTPS](https://caddyserver.com/docs/automatic-https) です。
