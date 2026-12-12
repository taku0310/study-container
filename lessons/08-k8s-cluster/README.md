# 08. Kubernetes 入門: ローカルクラスタを作る

ここからは **Kubernetes（k8s）** を学びます。
Docker が「1 台のマシンでコンテナを動かす道具」だとすると、Kubernetes は
「たくさんのマシンにまたがって、コンテナを **あるべき状態に保ち続ける** 仕組み」です。

| やりたいこと | Docker / Compose | Kubernetes |
|-------------|------------------|------------|
| コンテナを動かす | `docker run` | Pod（レッスン 09） |
| 落ちたら起動し直す、台数を保つ | `restart: always`（1 台の中だけ） | Deployment（レッスン 10） |
| 名前でつなぐ、負荷分散 | ネットワーク + サービス名 | Service（レッスン 11） |
| 設定・秘密情報 | `environment` / `.env` | ConfigMap / Secret（レッスン 12） |
| データを残す | ボリューム | PersistentVolumeClaim（レッスン 13） |
| 生きているか確認 | `HEALTHCHECK` | probe（レッスン 14） |

いちばん大きな違いは **宣言的（declarative）** であることです。
「コンテナを 3 つ起動しろ」と命令するのではなく、「3 つ動いている状態であるべき」と
YAML に書いて渡すと、Kubernetes が現実をその状態に近づけ続けます。

## 0. 道具を入れる

このコースでは **kind**（Kubernetes IN Docker）を使います。
Docker コンテナを Kubernetes の「ノード（マシン）」として使うので、Docker さえあれば動きます。

| ツール | 役割 | インストール |
|-------|------|-------------|
| `kind` | ローカルにクラスタを作る | https://kind.sigs.k8s.io/docs/user/quick-start/#installation |
| `kubectl` | クラスタを操作するコマンド | https://kubernetes.io/docs/tasks/tools/ |

```bash
# macOS (Homebrew) の例
brew install kind kubectl

# Linux (x86_64) の例
curl -Lo ./kind https://github.com/kubernetes-sigs/kind/releases/latest/download/kind-linux-amd64
chmod +x ./kind && sudo mv ./kind /usr/local/bin/
curl -LO "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x ./kubectl && sudo mv ./kubectl /usr/local/bin/

kind version
kubectl version --client
```

<details>
<summary>Docker Desktop の Kubernetes を使う場合</summary>

Docker Desktop の Settings → Kubernetes → Enable Kubernetes でもクラスタが手に入ります。
その場合は次の点だけ読み替えてください。

- 手順 1 の `kind create cluster` は不要。`kubectl config use-context docker-desktop` で切り替える
- 手順 3 の `kind load docker-image` は不要（Docker Desktop のイメージがそのまま使える）
- NodePort（レッスン 11, 15）は `localhost:<ポート>` でそのまま届く
</details>

## 1. クラスタを作る

```bash
cd lessons/08-k8s-cluster
kind create cluster --config kind-config.yaml
```

[kind-config.yaml](kind-config.yaml) ではクラスタ名を `study` にし、
後のレッスンで使うポート（30080, 30081）をホストに公開しています。

```bash
kubectl cluster-info          # API サーバーの場所
kubectl get nodes             # ノード一覧（STATUS が Ready になるまで少し待つ）
docker ps                     # ノードの正体は Docker コンテナ！
```

`kubectl` は `~/.kube/config` に書かれた接続先（**context**）に対して命令を送ります。

```bash
kubectl config get-contexts   # kind-study に * が付いているはず
```

## 2. クラスタの中身を見る

```bash
kubectl get pods -A           # -A = 全 namespace
```

`kube-system` namespace に Kubernetes 自身の部品が Pod として動いています。

| Pod | 役割 |
|-----|------|
| `kube-apiserver` | 窓口。`kubectl` の命令はすべてここに届く |
| `etcd` | クラスタの「あるべき状態」を保存するデータベース |
| `kube-scheduler` | 新しい Pod をどのノードに置くか決める |
| `kube-controller-manager` | 現実をあるべき状態に近づけ続ける（台数の維持など） |
| `kubelet`（Pod ではなくノード上のプロセス） | 各ノードで実際にコンテナを起動する |
| `coredns` | クラスタ内の名前解決（レッスン 11） |

**namespace** はクラスタ内の区画です。何も指定しなければ `default` が使われます。

```bash
kubectl get namespaces
```

## 3. 練習用イメージをクラスタに入れる

レッスン 09〜14 では [app/](app/) の小さな Web アプリを使います。
応答に **Pod 名とバージョン** が含まれるので、何が起きているかが目で見えます。

```bash
docker build -t study/hello:1.0 app
docker build -t study/hello:2.0 --build-arg APP_VERSION=2.0 app

# kind のノードはホストとは別のコンテナなので、イメージを「運び込む」必要がある
kind load docker-image study/hello:1.0 study/hello:2.0 --name study
```

> 実際の運用では、イメージはレジストリ（Docker Hub, GHCR, ECR など）に push し、
> Kubernetes がそこから pull します。`kind load` はローカル学習用の近道です。

> ⚠️ タグに `latest` を使わないのには理由があります（レッスン 09 の課題で確かめます）。

## 4. kubectl の基本の形

```
kubectl <動詞> <リソースの種類> [名前] [オプション]

kubectl get     pods                 # 一覧
kubectl describe pod  hello          # 詳細とイベント
kubectl apply   -f    pod.yaml       # YAML の状態にする（作成・更新）
kubectl delete  -f    pod.yaml       # 削除
```

## やってみよう

1. `kubectl api-resources` で、クラスタが扱えるリソースの種類を眺めてみよう。`pods` の SHORTNAMES は何？
2. `kubectl explain pod.spec.containers` で、Pod の YAML に書ける項目を調べてみよう
3. `docker exec -it study-control-plane crictl ps` で、ノードの中で動いているコンテナを見てみよう

<details>
<summary>解答例</summary>

1. `po`。`kubectl get po` と短く書けます。他にも `deploy`（Deployment）、`svc`（Service）、`cm`（ConfigMap）、`ns`（Namespace）などがよく使われます。
2. `image`、`ports`、`env`、`resources` などが出てきます。`--recursive` を付けると全項目をツリー表示します。
3. `crictl` は Kubernetes 用のコンテナ操作コマンドです。`kube-apiserver` や `etcd` が「普通のコンテナ」として動いているのが分かります。Kubernetes も結局はコンテナの上に作られています。
</details>

## 後片付け

レッスン 15 まで同じクラスタを使い続けます。最後に消すときは:

```bash
kind delete cluster --name study
```
