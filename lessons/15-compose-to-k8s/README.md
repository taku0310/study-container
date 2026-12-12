# 15. まとめ: Compose の構成を Kubernetes に移す

レッスン 06 の「Web（Flask）＋ Redis」アクセスカウンタを Kubernetes で動かします。
08〜14 で学んだリソースを組み合わせるだけで、Compose より強い構成が作れます。

```
                localhost:30081
ブラウザ ──────────▶ Service web (NodePort) ──┬──▶ Pod web ×3 ──"redis:6379"──▶ Service redis ──▶ Pod redis ── PVC redis-data
                                            （3 台に分散）                      （ClusterIP）
```

## 1. compose.yaml と見比べる

[../06-compose/compose.yaml](../06-compose/compose.yaml) と [k8s/](k8s/) を並べて読みましょう。

| compose.yaml | Kubernetes | 学んだレッスン |
|-------------|-----------|--------------|
| `services.web` / `services.redis` | Deployment | 10 |
| `build: ./web` | 事前に `docker build` → レジストリ（ここでは `kind load`） | 08 |
| `ports: "5000:5000"` | Service（NodePort） | 11 |
| サービス名 `redis` で接続 | Service（ClusterIP）の名前 | 11 |
| `environment` | ConfigMap + `envFrom` | 12 |
| `volumes: redis-data` | PersistentVolumeClaim | 13 |
| `healthcheck` | readinessProbe / livenessProbe | 14 |
| `depends_on` | **該当なし**（下記） | — |
| `--scale web=3`（ポート衝突） | `replicas: 3`（衝突しない） | 10, 11 |

> **`depends_on` がない理由**: Kubernetes では Pod はいつでも作り直され、起動順序も保証されません。
> 「相手がまだいなければ待つ・やり直す」のはアプリ側の責任で、
> つながるまで readinessProbe を失敗させておけば、準備のできていない Pod にリクエストは届きません。
> 06 のアプリはリクエストのたびに Redis へ接続するので、Redis が後から起動しても動きます。

YAML は Compose の数倍の長さになりますが、そのぶん **自己修復・無停止更新・複数ノードへの分散** が手に入ります。

## 2. イメージを用意する

Kubernetes はイメージをビルドしません。06 の Web アプリをビルドしてクラスタに入れます。

```bash
cd lessons/15-compose-to-k8s
docker build -t study/compose-web:1.0 ../06-compose/web
kind load docker-image study/compose-web:1.0 --name study
```

## 3. まとめて適用する

`kubectl apply -f <ディレクトリ>` で、中の YAML をすべて適用できます（`docker compose up` に相当）。

```bash
kubectl apply -f k8s/
kubectl rollout status deploy/redis
kubectl rollout status deploy/web
kubectl get all,pvc,configmap
```

```bash
curl localhost:30081   # => このページは 1 回表示されました
curl localhost:30081   # => このページは 2 回表示されました
```

3 台の web Pod のどれが応答しても、カウンタは 1 つの Redis で共有されているので正しく増えていきます。

## 4. 学んだことを確かめる

```bash
# 自己修復（10）: web の Pod を全部消しても戻ってくる
kubectl delete pod -l app=web
kubectl get pods -w

# 永続化（13）: Redis の Pod を作り直してもカウントは続きから
kubectl rollout restart deploy/redis
kubectl rollout status deploy/redis
curl localhost:30081

# スケール（10）とロードバランス（11）
kubectl scale deploy/web --replicas=5
kubectl get endpointslices -l kubernetes.io/service-name=web

# 名前解決（11）: web の Pod の中から redis が引ける
kubectl exec deploy/web -- python -c "import socket; print(socket.gethostbyname('redis'))"
kubectl get svc redis   # ↑ と同じ CLUSTER-IP
```

| Compose | Kubernetes |
|---------|-----------|
| `docker compose up -d` | `kubectl apply -f k8s/` |
| `docker compose ps` | `kubectl get all` |
| `docker compose logs -f web` | `kubectl logs -f deploy/web`（`-l app=web --prefix` で全 Pod） |
| `docker compose exec redis redis-cli` | `kubectl exec -it deploy/redis -- redis-cli` |
| `docker compose down` | `kubectl delete -f k8s/`（PVC も消える点に注意） |

## やってみよう

1. どの Pod が応答したか分かるように、`../06-compose/web/app.py` の応答に `socket.gethostname()` を加え、タグ `1.1` でビルド → `kind load` → `k8s/web.yaml` の `image` を書き換えて `apply` しよう（無停止で入れ替わるはず）
2. `curl` を繰り返しながら Redis の Pod を消すと、web の応答はどうなる？ 何秒くらいで戻る？
3. **Kustomize**（`kubectl` に内蔵）を使って、同じ YAML を `study-app` namespace に、web を 2 台にして適用してみよう。`k8s/kustomization.yaml` を作り、`kubectl apply -k k8s/` で適用します

<details>
<summary>解答例</summary>

1.
```python
import socket
...
    return f"このページは {count} 回表示されました（{socket.gethostname()}）\n"
```
```bash
docker build -t study/compose-web:1.1 ../06-compose/web
kind load docker-image study/compose-web:1.1 --name study
# k8s/web.yaml の image を study/compose-web:1.1 に変更してから
kubectl apply -f k8s/
kubectl rollout status deploy/web
for i in 1 2 3 4 5; do curl -s localhost:30081; done
```
終わったら `app.py` の変更は元に戻しておきましょう（レッスン 06 でも使うため）。

2. Redis の Pod が作り直されるまでの数秒間、web は Redis に接続できず `500 Internal Server Error` を返します。
   `strategy: Recreate` で 1 台しかないので、その間は止まります。カウントはディスクに残っているので、戻ると続きから増えます。
   本当に止めたくない場合は、Redis のレプリケーション構成（StatefulSet で複数台）や、クラウドのマネージドサービスを使います。

3.
```yaml
# k8s/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: study-app       # すべてのリソースをこの namespace に入れる
resources:
  - redis.yaml
  - web.yaml
replicas:
  - name: web
    count: 2
```
```bash
kubectl kustomize k8s/            # 適用される YAML を確認
kubectl delete -f k8s/            # default namespace の分を先に消す（NodePort 30081 が重複するため）
kubectl create namespace study-app
kubectl apply -k k8s/
kubectl get pods -n study-app
curl localhost:30081
kubectl delete namespace study-app   # namespace ごと全部消える
```
Kustomize を使うと、共通の YAML に「開発用は 1 台」「本番用は 10 台」のような差分を重ねられます。
（`kustomization.yaml` を置いたままだと `kubectl apply -f k8s/` がそれもリソースとして読もうとしてエラーになるので、終わったら消しましょう）
</details>

## 次に学ぶこと

このコースで Kubernetes の基本的なリソースは一通り触りました。次のステップの候補です。

| テーマ | 内容 |
|-------|------|
| Ingress / Gateway API | URL のパスやホスト名で複数の Service に振り分ける、HTTP の入口 |
| Helm | YAML 一式をパッケージとして配布・インストールする仕組み |
| HorizontalPodAutoscaler | CPU 使用率などに応じて replicas を自動で増減 |
| RBAC | 誰が何を操作・閲覧できるかの権限管理 |
| マネージド Kubernetes | GKE / EKS / AKS などクラウドで本番クラスタを動かす |

## 後片付け

```bash
kubectl delete -f k8s/
kind delete cluster --name study     # クラスタごと削除（コース終了）
```
