# 11. Service: Pod に安定した入口を作る

Pod は作り直されるたびに **名前も IP も変わります**（レッスン 10 で確認しました）。
これでは他のアプリから接続先を決められません。
**Service** は、ラベルで選んだ Pod 群の前に立つ **変わらない名前と IP** で、届いたリクエストを Pod に振り分けます。

```
                         ┌──▶ Pod hello-xxx-a (app=hello)
クライアント ──▶ Service hello ──┼──▶ Pod hello-xxx-b (app=hello)
             (名前・IP 固定)     └──▶ Pod hello-xxx-c (app=hello)
```

| type | 届く範囲 | 用途 |
|------|---------|------|
| `ClusterIP`（既定） | クラスタ内だけ | アプリ同士の通信（Web → DB など） |
| `NodePort` | ノードのポート経由で外から | 学習・検証用の公開 |
| `LoadBalancer` | クラウドのロードバランサ経由で外から | 本番の公開（クラウド環境） |

## 1. ClusterIP

[hello.yaml](hello.yaml) は Deployment と Service を `---` で区切って 1 ファイルにまとめています。
Service の `selector: app: hello` が、Deployment の Pod のラベルと一致していることを確認しましょう。

```bash
cd lessons/11-services
kubectl apply -f hello.yaml
kubectl get svc hello                 # CLUSTER-IP が割り当てられる
kubectl get endpointslices -l kubernetes.io/service-name=hello   # 振り分け先の Pod IP 一覧
kubectl get pods -o wide              # ↑の IP と一致する
```

## 2. クラスタの中から名前で呼ぶ

使い捨ての Pod を作って、その中からアクセスしてみます。

```bash
kubectl run tmp --rm -it --restart=Never --image=busybox:1.37 -- sh
```

Pod のシェルの中で:

```sh
wget -qO- http://hello          # Service 名で届く（ポート 80 → Pod の 8000）
wget -qO- http://hello          # 何度か実行すると、応答する Pod 名が変わる
wget -qO- http://hello.default.svc.cluster.local   # 完全な名前（<Service>.<namespace>.svc.cluster.local）
cat /etc/resolv.conf            # クラスタの DNS（CoreDNS）が設定されている
exit
```

> レッスン 05 の「ユーザー定義ネットワークではコンテナ名で名前解決できる」と同じ発想です。
> Kubernetes では **Service 名** が DNS に登録されます。

## 3. 自己修復・スケールと Service

別のターミナルで振り分け先を見張ります。

```bash
kubectl get endpointslices -l kubernetes.io/service-name=hello -w
```

元のターミナルで:

```bash
kubectl scale deploy/hello --replicas=5    # 振り分け先が 5 つに増える
kubectl delete pod <Pod 名を 1 つ>          # 消えた Pod が外れ、新しい Pod が入る
kubectl scale deploy/hello --replicas=3
```

Pod がどれだけ入れ替わっても、使う側は `hello` という名前だけを知っていれば OK です。

## 4. NodePort でクラスタの外から

[nodeport.yaml](nodeport.yaml) はノードのポート `30080` を開ける Service です。
レッスン 08 の `kind-config.yaml` でこのポートをホストに公開してあるので、手元から届きます。

```bash
kubectl apply -f nodeport.yaml
kubectl get svc hello-nodeport             # PORT(S) が 80:30080/TCP
for i in 1 2 3 4 5 6; do curl -s localhost:30080; done
```

応答する Pod が分散しているはずです。
レッスン 06 で `--scale web=3` がポート衝突で失敗した問題は、こうして「入口は 1 つ、中身は複数」にすることで解決します。

## やってみよう

1. `hello.yaml` の Service の `selector` を `app: hello-typo` に変えて apply すると、何が起きる？ EndpointSlice を見て確かめよう
2. 同じ Service で、v1.0 の Deployment と v2.0 の Deployment の両方に振り分けるには？（カナリアリリースの考え方）
3. `kubectl expose` コマンドを使って、YAML を書かずに Service を作ってみよう

<details>
<summary>解答例</summary>

1. ラベルが一致する Pod がないので、EndpointSlice の ENDPOINTS が `<unset>` になり、`wget http://hello` は応答しません。
   「Service はあるのにつながらない」ときは、まずラベルと selector の不一致を疑いましょう。
   ```bash
   kubectl get endpointslices -l kubernetes.io/service-name=hello
   kubectl apply -f hello.yaml   # 元に戻す
   ```

2. Service の selector は `app: hello` だけを見ているので、同じラベルを持つ別の Deployment を作れば両方に振り分けられます。
   ```yaml
   apiVersion: apps/v1
   kind: Deployment
   metadata:
     name: hello-canary
   spec:
     replicas: 1
     selector:
       matchLabels:
         app: hello
         track: canary
     template:
       metadata:
         labels:
           app: hello        # Service が見るラベル
           track: canary     # Deployment 同士で Pod を取り合わないためのラベル
       spec:
         containers:
           - name: web
             image: study/hello:2.0
   ```
   v1.0 が 3 台、v2.0 が 1 台なら、およそ 4 回に 1 回 v2.0 が応答します。問題がなければ徐々に比率を上げていきます。
   （元の Deployment の selector は `app: hello` だけなので、本来は元の Deployment にも `track: stable` を付けて互いの Pod を区別するのが安全です）

3.
   ```bash
   kubectl expose deploy/hello --name=hello2 --port=80 --target-port=8000
   kubectl get svc hello2
   kubectl delete svc hello2
   ```
</details>

## 後片付け

```bash
kubectl delete -f hello.yaml -f nodeport.yaml
```
