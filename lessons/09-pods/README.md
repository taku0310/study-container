# 09. Pod: Kubernetes でコンテナを動かす

**Pod** は Kubernetes がコンテナを動かす最小単位です。
1 つの Pod には 1 つ以上のコンテナが入り、IP アドレスとストレージを共有します
（ほとんどの場合は「1 Pod = 1 コンテナ」です）。

> 前提: レッスン 08 のクラスタ `study` が動いていて、`study/hello:1.0` を `kind load` 済み

## 1. YAML（マニフェスト）を読む

[pod.yaml](pod.yaml) を開いてみましょう。Kubernetes の YAML はほぼ必ずこの 4 つで始まります。

| キー | 意味 |
|-----|------|
| `apiVersion` | API のバージョン（Pod は `v1`） |
| `kind` | リソースの種類 |
| `metadata` | 名前やラベル |
| `spec` | **あるべき状態**（どのイメージを、どう動かすか） |

## 2. 作成して確認する

```bash
cd lessons/09-pods
kubectl apply -f pod.yaml
kubectl get pods              # STATUS が Running になるまで待つ
kubectl get pods -o wide      # Pod の IP や、どのノードで動いているか
```

`docker` のコマンドとほぼ同じ感覚で中を覗けます。

| Docker | Kubernetes |
|--------|-----------|
| `docker ps` | `kubectl get pods` |
| `docker inspect web` | `kubectl describe pod hello` |
| `docker logs web` | `kubectl logs hello` |
| `docker exec -it web sh` | `kubectl exec -it hello -- sh` |

```bash
kubectl describe pod hello    # 一番下の Events に「何が起きたか」が時系列で出る
kubectl logs hello            # gunicorn の起動ログ
kubectl exec hello -- whoami  # => appuser（07 で学んだ非 root 実行）
kubectl exec hello -- env | grep APP_
```

`describe` の **Events** はトラブル時に真っ先に見る場所です。

## 3. アクセスしてみる

Pod の IP はクラスタの中でしか使えません。手元から試すには `port-forward` を使います。

```bash
kubectl port-forward pod/hello 8080:8000
```

別のターミナルで:

```bash
curl localhost:8080
# => Hello from hello (v1.0) API_KEY=未設定
```

`hello` の部分はコンテナのホスト名＝ **Pod 名** です。確認したら `Ctrl+C` で止めます。

> `port-forward` はデバッグ用の一時的な穴です。きちんと公開する方法はレッスン 11（Service）で学びます。

## 4. Pod を消すと…

```bash
kubectl delete pod hello
kubectl get pods
# => No resources found
```

消した Pod は **戻ってきません**。ノードが故障したときも同じです。
「常に動いていてほしい」ものを Pod だけで作らないのはこのためで、
次のレッスンの **Deployment** が Pod を見守る役を担います。

## 5. 命令的なやり方（imperative）

YAML を書かずにコマンドだけで作ることもできます。

```bash
kubectl run quick --image=study/hello:1.0
kubectl get pods
kubectl delete pod quick
```

手軽ですが、何をしたかが手元に残りません。**チームで運用するなら YAML を Git で管理する**（宣言的）のが基本です。

## やってみよう

1. `kubectl run` に `--dry-run=client -o yaml` を付けると、実際には作らずに YAML だけを出力できます。これを使って、ラベル `app=hello` と `tier=front` を持つ Pod `hello2` の YAML を作り、`apply` してみよう
2. Pod を 2 つ作り（`pod.yaml` と 1. の `hello2`）、`-l`（ラベルセレクタ）で `tier=front` の Pod だけを表示してみよう
3. イメージを `study/hello:latest` にした Pod を作るとどうなる？ `describe` の Events を読んで理由を考えよう

<details>
<summary>解答例</summary>

1.
```bash
kubectl run hello2 --image=study/hello:1.0 --labels=app=hello,tier=front \
  --dry-run=client -o yaml > hello2.yaml
kubectl apply -f hello2.yaml
```

2.
```bash
kubectl apply -f pod.yaml
kubectl get pods --show-labels
kubectl get pods -l tier=front      # hello2 だけ
kubectl get pods -l app=hello       # 両方
kubectl delete pod hello hello2
```
ラベルは Kubernetes の「つなぎ目」です。レッスン 10・11 で Deployment や Service が Pod を見つけるのもラベルです。

3. `ErrImagePull` → `ImagePullBackOff` になります。
タグが `latest`（または省略）のとき、`imagePullPolicy` の既定値が **`Always`**（毎回レジストリから取る）になるため、
`kind load` で入れたローカルのイメージを使わずに Docker Hub へ探しに行き、見つからずに失敗します。
`kubectl get pod <名前> -o yaml | grep imagePullPolicy` で確認できます。
タグを固定すると既定値は `IfNotPresent` になります（07 の「イメージを固定する」はここでも効きます）。
```bash
kubectl delete pod <作った Pod 名>
```
</details>
