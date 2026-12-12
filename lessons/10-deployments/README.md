# 10. Deployment: 台数を保ち、無停止で入れ替える

レッスン 09 で見たとおり、Pod は消えたらそれっきりです。
**Deployment** は「この Pod を常に N 個動かす」という宣言で、次のことを自動でやってくれます。

- Pod が消えたら作り直す（**自己修復**）
- 台数を増減する（**スケール**）
- 新しいイメージに少しずつ入れ替える（**ローリングアップデート**）と、元に戻す（**ロールバック**）

```
Deployment hello ──管理──▶ ReplicaSet hello-xxxx ──管理──▶ Pod × 3
  （更新の方針）              （台数を保つ）                （実際のコンテナ）
```

## 1. 作成する

[deployment.yaml](deployment.yaml) の `template:` から下が、レッスン 09 の Pod の YAML とほぼ同じことを確認しましょう。
Deployment は `selector` のラベルを手がかりに「自分の Pod」を見つけます。

```bash
cd lessons/10-deployments
kubectl apply -f deployment.yaml
kubectl rollout status deploy/hello       # 準備完了まで待つ
kubectl get deploy,rs,pods
```

Pod 名が `hello-<ReplicaSet のハッシュ>-<ランダム>` になっていることに注目してください。

## 2. 自己修復

別のターミナルで変化を見張っておきましょう。

```bash
kubectl get pods -w        # -w = watch。変化があるたびに 1 行出る（Ctrl+C で終了）
```

元のターミナルで Pod を 1 つ消します。

```bash
kubectl delete pod <Pod 名を 1 つ>
kubectl get pods
```

すぐに新しい Pod が作られ、3 つに戻ります。
誰かが命令したのではなく、**「3 つあるべき」と「今 2 つ」の差** をコントローラーが埋めたのです。

## 3. スケール

```bash
kubectl scale deploy/hello --replicas=5
kubectl get pods
kubectl scale deploy/hello --replicas=3
```

> レッスン 06 の `docker compose up --scale web=3` ではポートが衝突しました。
> Kubernetes では Pod ごとに IP があるので衝突しません。まとめて受ける入口はレッスン 11 で作ります。

## 4. ローリングアップデート

v1.0 → v2.0 に更新します。`-w` で見張りながらやると入れ替わる様子がよく分かります。

```bash
kubectl set image deploy/hello web=study/hello:2.0
kubectl annotate deploy/hello kubernetes.io/change-cause="v2.0 にアップデート"
kubectl rollout status deploy/hello
kubectl get rs        # 古い ReplicaSet は 0 台で残り、新しい ReplicaSet が 3 台
```

YAML の `strategy` で、`maxUnavailable: 0`（常に 3 台は動かす）・`maxSurge: 1`（一時的に 4 台まで増やしてよい）
と指定しているので、**新しい Pod が 1 つ動いてから古い Pod を 1 つ消す** を繰り返します。サービスは止まりません。

```bash
kubectl port-forward deploy/hello 8080:8000
# 別ターミナルで
curl localhost:8080   # => ... (v2.0) ...
```

## 5. 失敗した更新とロールバック

存在しないタグに更新してみます。

```bash
kubectl set image deploy/hello web=study/hello:9.9
kubectl annotate deploy/hello kubernetes.io/change-cause="存在しない 9.9 に更新" --overwrite
kubectl get pods
```

新しい Pod は `ErrImagePull` で起動しませんが、`maxUnavailable: 0` なので **v2.0 の Pod 3 つは動いたまま** です。
ローリングアップデートは「壊れたものを全台に広げない」安全装置でもあります。

```bash
kubectl rollout history deploy/hello   # 履歴
kubectl rollout undo deploy/hello      # 1 つ前（v2.0）に戻す
kubectl rollout status deploy/hello
kubectl get pods
```

> `kubectl set image` や `rollout undo` は手軽ですが、YAML ファイルとクラスタの状態がずれてしまいます。
> 本番では **YAML を書き換えて `kubectl apply`** するのが基本です（課題 1）。

## やってみよう

1. `deployment.yaml` の `image` を `study/hello:2.0`、`replicas` を `4` に書き換えて `kubectl apply -f deployment.yaml` してみよう。`kubectl diff -f deployment.yaml` を先に実行すると何が分かる？
2. ReplicaSet を直接消すとどうなる？（`kubectl delete rs <名前>`）
3. `maxSurge: 3`、`maxUnavailable: 0` に変えて v1.0 ↔ v2.0 を更新し、入れ替わり方の違いを `-w` で観察しよう

<details>
<summary>解答例</summary>

1. `kubectl diff` は「apply したら何が変わるか」を差分で表示します。apply 前の確認に便利です。
   手順 5 のロールバック直後なら、クラスタはすでに v2.0 なので差分は `replicas` だけになります（手で変えた状態が YAML に戻ったわけです）。
   apply すると Pod が 4 つ、すべて v2.0 になります。YAML がそのまま「今の正しい状態」の記録になるのが宣言的管理の良さです。

2. Deployment がすぐに ReplicaSet を作り直し、Pod も作り直されます。上位のリソースが下位を見守る、という構造です。
   Deployment ごと消したいときは `kubectl delete deploy hello` です。

3. 一度に 3 つの新しい Pod が作られ（一時的に 6 台）、そろってから古い 3 つが消えます。更新は速いですが、一時的に多くの資源を使います。
   `maxUnavailable` を増やすと、資源は節約できる代わりに更新中の台数が減ります。
</details>

## 後片付け

```bash
kubectl delete -f deployment.yaml
```
