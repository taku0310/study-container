# study-container

コンテナ（Docker）と Kubernetes を **手を動かしながら** 学ぶためのハンズオン教材です。
上から順に進めると、Docker の基礎から Compose・ベストプラクティス、そして Kubernetes の基本リソースまで一通り身につきます。

## 前提

- Docker Engine / Docker Desktop がインストール済み（`docker version` で確認）
- Docker Compose v2（`docker compose version` で確認）
- Kubernetes 編（08〜）のみ: [kind](https://kind.sigs.k8s.io/) と [kubectl](https://kubernetes.io/docs/tasks/tools/)（入れ方はレッスン 08）

## レッスン一覧

### Docker 編

| # | テーマ | 学べること |
|---|--------|-----------|
| [01](lessons/01-basics/) | コンテナの基本操作 | `run` / `ps` / `exec` / `logs` / `stop` / `rm`、イメージとコンテナの違い |
| [02](lessons/02-dockerfile/) | Dockerfile を書く | `FROM` / `COPY` / `RUN` / `CMD`、ビルド、ポート公開、レイヤーキャッシュ |
| [03](lessons/03-multistage/) | マルチステージビルド | ビルド環境と実行環境の分離、イメージサイズ削減、`.dockerignore` |
| [04](lessons/04-volumes/) | データの永続化 | 名前付きボリューム、バインドマウント、コンテナの使い捨て性 |
| [05](lessons/05-networking/) | ネットワーク | ユーザー定義ネットワーク、コンテナ名による名前解決 |
| [06](lessons/06-compose/) | Docker Compose | 複数コンテナ構成（Web + Redis）を 1 ファイルで管理 |
| [07](lessons/07-best-practices/) | ベストプラクティス | 非 root 実行、HEALTHCHECK、環境変数、イメージの固定 |

### Kubernetes 編

kind（Docker の中で動く Kubernetes）で手元にクラスタを作って進めます。08 で作ったクラスタを 15 まで使い続けます。

| # | テーマ | 学べること |
|---|--------|-----------|
| [08](lessons/08-k8s-cluster/) | ローカルクラスタ | kind でクラスタ作成、`kubectl` の基本、クラスタの構成要素 |
| [09](lessons/09-pods/) | Pod | マニフェストの書き方、`get` / `describe` / `logs` / `exec` / `port-forward` |
| [10](lessons/10-deployments/) | Deployment | 自己修復、スケール、ローリングアップデート、ロールバック |
| [11](lessons/11-services/) | Service | ClusterIP / NodePort、ラベルとセレクタ、DNS による名前解決、負荷分散 |
| [12](lessons/12-config/) | ConfigMap / Secret | 設定と秘密情報を環境変数・ファイルで渡す、変更の反映 |
| [13](lessons/13-storage/) | 永続化 | PersistentVolumeClaim、StorageClass、StatefulSet との違い |
| [14](lessons/14-health-resources/) | ヘルスチェックとリソース | readiness / liveness probe、requests / limits、OOMKilled |
| [15](lessons/15-compose-to-k8s/) | まとめ | 06 の Web + Redis 構成を Kubernetes に移す（Compose との対比） |

## 進め方

1. 各レッスンの `README.md` を読み、コマンドを **自分で打って** 実行する
2. 「やってみよう」の課題に取り組む
3. 詰まったら `<details>` の解答例を開く

## 便利コマンド集

```bash
docker ps -a                 # すべてのコンテナ
docker images                # イメージ一覧
docker system df             # ディスク使用量
docker system prune          # 停止中コンテナ・未使用データを掃除
```

```bash
kubectl get all              # 主要なリソース一覧
kubectl describe <種類> <名前>  # 詳細と Events（トラブル時はまずここ）
kubectl logs -f deploy/<名前>  # ログを追う
kubectl explain <種類>.spec    # YAML に書ける項目を調べる
```

動作確認は Docker 編が `./scripts/check-all.sh`、Kubernetes 編が `./scripts/check-k8s.sh` で行えます。
