# 13. 永続化: PersistentVolumeClaim でデータを残す

Pod もコンテナと同じく **使い捨て** です。Pod が作り直されると、中に書いたデータは消えます。
レッスン 04 で Docker のボリュームを使ったように、Kubernetes でもデータを Pod の外に置きます。

| 登場人物 | 役割 | 例え |
|---------|------|------|
| **PersistentVolumeClaim (PVC)** | 「1Gi のディスクがほしい」という **要求**。アプリ側が書く | 注文書 |
| **PersistentVolume (PV)** | 実際のディスク | 届いた品物 |
| **StorageClass** | PVC を見て PV を自動で用意する仕組み | 発注先の業者 |

アプリは「どこの、どんなディスクか」を知らなくてよく、PVC で必要な量を頼むだけです。
同じ YAML が、kind ではノードのディレクトリ、クラウドではそのクラウドのディスクになります。

## 1. StorageClass を確認

```bash
kubectl get storageclass
# => standard (default)   rancher.io/local-path   ...
```

kind には、ノード内のディレクトリを PV として払い出す `local-path` が既定で入っています。

## 2. Redis を PVC 付きで動かす

[redis.yaml](redis.yaml) には PVC・Deployment・Service の 3 つが入っています。

- Deployment の `volumes[].persistentVolumeClaim` で PVC を指定し、`/data` にマウント
- `strategy: Recreate` … 古い Pod を消してから新しい Pod を作る（1 つのディスクを 2 つの Pod で取り合わないため）

```bash
cd lessons/13-storage
kubectl apply -f redis.yaml
kubectl rollout status deploy/redis
kubectl get pvc,pv
```

PVC の STATUS が `Bound`（PV と結び付いた）になり、PV が **自動で作られている** ことを確認しましょう。

> `VOLUMEBINDINGMODE` が `WaitForFirstConsumer` の StorageClass では、PVC を使う Pod が作られるまで PV は用意されません（Pending のままでも正常）。

## 3. Pod を消してもデータが残る

```bash
kubectl exec deploy/redis -- redis-cli set memo "大事なメモ"
kubectl exec deploy/redis -- redis-cli get memo

kubectl delete pod -l app=redis     # Pod を消す → Deployment が作り直す
kubectl rollout status deploy/redis
kubectl get pods -l app=redis       # 新しい Pod 名になっている

kubectl exec deploy/redis -- redis-cli get memo
# => 大事なメモ（残っている！）
kubectl exec deploy/redis -- ls /data
```

## 4. PVC を消すと…

```bash
kubectl delete deploy redis
kubectl delete pvc redis-data
kubectl get pv          # PV も消えている
```

StorageClass の `RECLAIMPOLICY` が `Delete` なので、PVC を消すと PV（中のデータ）も消えます。
大事なデータでは `Retain`（PVC を消しても PV を残す）の StorageClass を使うこともあります。

## 5. Deployment と StatefulSet

今回は分かりやすさのため Deployment を使いましたが、データベースのように
「1 台 1 台が自分専用のディスクと固定の名前を持つ」アプリには **StatefulSet** が向いています。

| | Deployment | StatefulSet |
|--|-----------|-------------|
| Pod 名 | ランダム（`redis-5f5d...`） | 連番で固定（`redis-0`, `redis-1`） |
| ディスク | 全 Pod で同じ PVC を共有 | Pod ごとに専用の PVC を自動作成 |
| 向いているもの | Web アプリなど状態を持たないもの | DB、メッセージキューなど |

## やってみよう

1. `redis.yaml` の `volumes` を `emptyDir: {}` に置き換えて同じ実験をしてみよう。Pod を消すとデータはどうなる？
2. PVC の `storage: 1Gi` を `100Gi` にしても作成できるのはなぜ？ kind の local-path の仕組みから考えよう
3. （発展）[StatefulSet のドキュメント](https://kubernetes.io/ja/docs/concepts/workloads/controllers/statefulset/) を読み、`volumeClaimTemplates` を使って Redis を StatefulSet で書いてみよう

<details>
<summary>解答例</summary>

1.
```yaml
      volumes:
        - name: data
          emptyDir: {}
```
`emptyDir` は **Pod と寿命を共にする** 一時領域です。コンテナが再起動しても残りますが、Pod が消えると消えます。
同じ Pod 内のコンテナ同士でファイルを受け渡す用途などに使います。

2. local-path はノード上のディレクトリを渡すだけなので、容量の上限を実際には強制しません（要求値は目安として記録されるだけ）。
   クラウドのディスクでは、要求した容量のディスクが実際に作られ、その分の料金がかかります。

3.
```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: redis
spec:
  serviceName: redis
  replicas: 1
  selector:
    matchLabels:
      app: redis
  template:
    metadata:
      labels:
        app: redis
    spec:
      containers:
        - name: redis
          image: redis:7-alpine
          args: ["redis-server", "--appendonly", "yes"]
          volumeMounts:
            - name: data
              mountPath: /data
  volumeClaimTemplates:      # Pod ごとに PVC（data-redis-0, data-redis-1, ...）が作られる
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]
        resources:
          requests:
            storage: 1Gi
```
Pod は `redis-0` という固定の名前で作られます。StatefulSet を消しても PVC は自動では消えないので、`kubectl delete pvc data-redis-0` で片付けます。
</details>

## 後片付け

```bash
kubectl delete -f redis.yaml
```
