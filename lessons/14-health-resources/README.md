# 14. ヘルスチェック（probe）とリソース管理

Pod が `Running` でも、アプリが **本当にリクエストを処理できる** とは限りません。
起動直後の準備中かもしれないし、固まって応答しなくなっているかもしれません。
レッスン 07 の `HEALTHCHECK` と同じ発想で、Kubernetes は **probe** でアプリの状態を確かめ、自動で対処します。

| probe | 質問 | 失敗したら |
|-------|------|-----------|
| **readinessProbe** | リクエストを受けてよい？ | Service の振り分け先から **外す**（再起動はしない） |
| **livenessProbe** | 生きている？ | コンテナを **再起動** する |
| startupProbe | 起動し終わった？ | 起動完了まで他の probe を止めておく（起動が遅いアプリ向け） |

> Docker の `HEALTHCHECK` は状態を `unhealthy` と表示するだけでした。Kubernetes は結果を見て **行動** します。

## 1. マニフェストを読む

[deployment.yaml](deployment.yaml) では、練習用アプリの 2 つのエンドポイントを使っています。

- `/ready` … 起動から `STARTUP_DELAY`（10 秒）経つまでは 503 を返す → **readinessProbe**
- `/health` … `POST /break` されると 500 を返すようになる → **livenessProbe**

## 2. readiness: 準備ができるまで振り分けない

別のターミナルで見張りながら作成します。

```bash
kubectl get pods -w
```

```bash
cd lessons/14-health-resources
kubectl apply -f deployment.yaml
kubectl get endpointslices -l kubernetes.io/service-name=hello
```

最初の約 10 秒間、Pod は `Running` なのに READY が `0/1` で、EndpointSlice にも入っていません。
準備中の Pod にリクエストが届いてエラーになる、という事故を防げます。

ローリングアップデートでも、新しい Pod が Ready になるまで古い Pod は消されません。

```bash
kubectl rollout restart deploy/hello
kubectl rollout status deploy/hello     # 1 台あたり 10 秒以上かかるのが分かる
```

## 3. liveness: 壊れたら再起動する

1 つの Pod をわざと壊します。

```bash
kubectl get pods                         # Pod 名を 1 つ選ぶ
kubectl port-forward pod/<Pod 名> 8080:8000
```

別のターミナルで:

```bash
curl -X POST localhost:8080/break
# => hello-xxxx を壊しました。/health が 500 を返します
```

10 秒ほどで、`kubectl get pods -w` の RESTARTS が `1` になります。

```bash
kubectl describe pod <Pod 名>
# Events:
#   Warning  Unhealthy  ...  Liveness probe failed: HTTP probe failed with statuscode: 500
#   Normal   Killing    ...  Container web failed liveness probe, will be restarted
```

再起動でアプリは元に戻ります（`port-forward` は切れるので `Ctrl+C` で止めます）。
夜中にアプリが固まっても、人が起きる前に Kubernetes が直してくれる、というわけです。

> liveness probe に「DB につながるか」などの外部チェックを入れるのは危険です。
> DB が落ちると全 Pod が再起動を繰り返してしまいます。liveness は「このプロセス自身が生きているか」だけを見ましょう。

## 4. resources: requests と limits

| | 意味 | 使われ方 |
|--|-----|---------|
| `requests` | 最低限確保してほしい量 | スケジューラが「空きのあるノード」を選ぶのに使う |
| `limits` | 使ってよい上限 | CPU は超えると **絞られる**（遅くなる）、メモリは超えると **強制終了**（OOMKilled） |

CPU の単位 `m` はミリコアで、`1000m` = 1 コアです。メモリは `Mi`（メビバイト）、`Gi` で書きます。

```bash
kubectl describe node study-control-plane | grep -A6 "Allocated resources"
```

ノード上の Pod の requests / limits の合計が表示されます。requests の合計がノードの容量を超えるような Pod は **配置されません**（課題 2）。

> requests を書かないと、スケジューラはその Pod が軽いのか重いのか分からず、1 つのノードに詰め込みすぎることがあります。
> 本番では **すべてのコンテナに requests を書く** のが基本です。

## やってみよう

1. メモリの limits を `10Mi` にするとどうなる？ `kubectl set resources deploy/hello --limits=memory=10Mi --requests=memory=10Mi` で試そう
2. CPU の requests を `100`（100 コア）にするとどうなる？ `describe` の Events を読もう
3. readinessProbe を消して `kubectl rollout restart` したとき、起動直後の Pod にリクエストが届くことを確かめよう（ヒント: `kubectl run` で busybox を起動し、`wget -qO- http://hello/ready` を繰り返す）

<details>
<summary>解答例</summary>

1. Pod が起動直後にメモリ上限を超えて `OOMKilled` になり、再起動を繰り返して `CrashLoopBackOff` になります。
   ```bash
   kubectl get pods
   kubectl get pod <Pod 名> -o jsonpath='{.status.containerStatuses[0].lastState}'
   # => {"terminated":{"exitCode":137,"reason":"OOMKilled",...}}
   ```
   終了コード 137 は「SIGKILL（9）で強制終了された」（128 + 9）という意味です。

2. limits より大きい requests は指定できないので、limits も合わせて変えます。
   ```bash
   kubectl set resources deploy/hello --requests=cpu=100 --limits=cpu=100
   kubectl get pods            # 新しい Pod が Pending のまま
   kubectl describe pod <Pending の Pod 名>
   # => FailedScheduling ... 0/1 nodes are available: 1 Insufficient cpu.
   ```
   `maxUnavailable` の既定値は 25%（3 台なら切り捨てで 0 台）なので、古い Pod は止まらずに動き続けます。
   `kubectl apply -f deployment.yaml` で元に戻しましょう。

3.
   ```bash
   kubectl run tmp --rm -it --restart=Never --image=busybox:1.37 -- \
     sh -c 'while true; do wget -qO- http://hello/ready 2>&1; sleep 0.5; done'
   ```
   readinessProbe があるときは `ready` だけが返りますが、外して `rollout restart` すると、
   `server returned error: HTTP/1.1 503` や `Connection refused` が混ざります。準備中の Pod に振り分けられているためです。
</details>

## 後片付け

```bash
kubectl delete -f deployment.yaml
```
