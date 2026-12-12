# 12. ConfigMap と Secret: 設定をイメージの外に出す

レッスン 07 で「設定は環境変数で渡し、イメージに焼き込まない」ことを学びました。
Kubernetes ではその設定自体を **リソースとしてクラスタに置き**、Pod から参照します。

| リソース | 入れるもの | 例 |
|---------|-----------|-----|
| **ConfigMap** | 機密でない設定 | 表示文言、環境名、設定ファイル |
| **Secret** | 機密情報 | API キー、パスワード、証明書 |

同じイメージのまま、ConfigMap / Secret を差し替えるだけで開発・ステージング・本番を切り替えられます。

## 1. ConfigMap を作る

[configmap.yaml](configmap.yaml) には 2 種類の値が入っています。

- `GREETING`, `APP_ENV` … 環境変数として渡す 1 行の値
- `settings.ini` … ファイルとしてマウントする複数行の値

```bash
cd lessons/12-config
kubectl apply -f configmap.yaml
kubectl get configmap hello-config -o yaml
```

## 2. Secret を作る

Secret は **YAML ファイルに書いて Git に入れない** のが鉄則なので、コマンドで作ります。

```bash
kubectl create secret generic hello-secret --from-literal=API_KEY=s3cr3t-token
kubectl get secret hello-secret -o yaml
```

`data.API_KEY` に `czNjcjN0LXRva2Vu` のような値が入っています。これは **暗号化ではなく base64 エンコード** です。

```bash
kubectl get secret hello-secret -o jsonpath='{.data.API_KEY}' | base64 -d
# => s3cr3t-token（誰でも戻せる）
```

> Secret が ConfigMap より安全なのは、「権限（RBAC）で読める人を絞れる」「`describe` などで値が表示されない」
> といった **扱いの違い** があるからです。本番では etcd の暗号化や、
> 外部のシークレット管理（クラウドの Secret Manager など）と組み合わせます。

## 3. Pod から使う

[deployment.yaml](deployment.yaml) で、Pod に渡しているところを読みましょう。

| 書き方 | 意味 |
|-------|------|
| `env[].valueFrom.configMapKeyRef` | ConfigMap の 1 キー → 環境変数 |
| `env[].valueFrom.secretKeyRef` | Secret の 1 キー → 環境変数 |
| `volumes[].configMap` + `volumeMounts` | ConfigMap のキー → ファイル |

```bash
kubectl apply -f deployment.yaml
kubectl rollout status deploy/hello

kubectl exec deploy/hello -- env | grep -E "GREETING|APP_ENV|API_KEY"
kubectl exec deploy/hello -- cat /etc/hello/settings.ini
```

```bash
kubectl port-forward deploy/hello 8080:8000
# 別ターミナルで
curl localhost:8080
# => こんにちは from hello-xxxx (v1.0) API_KEY=************
```

アプリのコード（[../08-k8s-cluster/app/app.py](../08-k8s-cluster/app/app.py)）は環境変数を読んでいるだけで、Kubernetes のことは何も知りません。

## 4. 設定を変更する

ConfigMap を書き換えてみます。

```bash
kubectl edit configmap hello-config
# GREETING を「やあ」に、settings.ini の max_items を 50 に変えて保存
```

```bash
kubectl exec deploy/hello -- printenv GREETING        # => こんにちは（変わらない！）
kubectl exec deploy/hello -- cat /etc/hello/settings.ini   # 1 分ほど待つと max_items = 50 に変わる
```

| 渡し方 | ConfigMap を変更すると |
|-------|---------------------|
| 環境変数 | **変わらない**（環境変数はプロセス起動時に決まるため） |
| ファイルのマウント | しばらくすると **自動で更新** される（アプリが読み直す必要はある） |

環境変数を反映するには Pod を作り直します。

```bash
kubectl rollout restart deploy/hello     # ローリングアップデートと同じ方法で入れ替える
kubectl rollout status deploy/hello
kubectl exec deploy/hello -- printenv GREETING        # => やあ
```

## やってみよう

1. `envFrom` を使うと、ConfigMap のキーを全部まとめて環境変数にできます。`deployment.yaml` の `GREETING` と `APP_ENV` の 2 つの指定を `envFrom` に置き換えてみよう
2. 存在しない Secret（`hello-secret-typo`）を参照すると Pod はどうなる？ `describe` で確かめよう
3. ファイル（例: `api-key.txt`）から Secret を作ってみよう

<details>
<summary>解答例</summary>

1.
```yaml
          envFrom:
            - configMapRef:
                name: hello-config
          env:
            - name: API_KEY
              valueFrom:
                secretKeyRef:
                  name: hello-secret
                  key: API_KEY
```
キー名がそのまま環境変数名になります。手軽な反面、`settings.ini` のようなファイル用のキーまで環境変数（`settings.ini=[feature]...`）になってしまうので、
環境変数用とファイル用で ConfigMap を分けておくと扱いやすくなります。

2. Pod は `CreateContainerConfigError` になり起動しません。Events に `secret "hello-secret-typo" not found` と出ます。
   設定が揃わないまま中途半端に起動しないので、かえって安全です。

3.
```bash
printf 'file-token' > api-key.txt
kubectl create secret generic hello-secret-file --from-file=API_KEY=api-key.txt
kubectl get secret hello-secret-file -o jsonpath='{.data.API_KEY}' | base64 -d
rm api-key.txt
kubectl delete secret hello-secret-file
```
`--dry-run=client -o yaml` を付ければ YAML も作れますが、その YAML を Git に入れないよう注意しましょう。
</details>

## 後片付け

```bash
kubectl delete -f deployment.yaml -f configmap.yaml
kubectl delete secret hello-secret
```
