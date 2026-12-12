#!/usr/bin/env bash
# Kubernetes レッスン（08〜15）のマニフェストが kind クラスタ上で期待どおり動くかを確認するスクリプト
#
# 必要なもの: docker, kind, kubectl
# クラスタ "study" が無ければ作成し、終了時に削除します（既にあればそのまま使い、残します）。
#
# 環境変数:
#   KIND_CONFIG         クラスタ作成時の設定ファイル（既定: lessons/08-k8s-cluster/kind-config.yaml）
#   DOCKER_BUILD_FLAGS  docker build に追加で渡すオプション（プロキシ環境など）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/lessons"

CLUSTER=study
KIND_CONFIG="${KIND_CONFIG:-$ROOT/lessons/08-k8s-cluster/kind-config.yaml}"
read -r -a BUILD_FLAGS <<< "${DOCKER_BUILD_FLAGS:-}"

pass() { printf '\033[32m✔ %s\033[0m\n' "$1"; }
fail() { printf '\033[31m✘ %s\033[0m\n' "$1"; exit 1; }
# retry <回数> <コマンド...>: 状態が変わるのを待つ
retry() { local n=$1; shift; for _ in $(seq "$n"); do "$@" && return 0; sleep 1; done; return 1; }
k() { kubectl --context "kind-$CLUSTER" "$@"; }

created=false
cleanup() {
  k delete -f 15-compose-to-k8s/k8s/ --ignore-not-found >/dev/null 2>&1 || true
  if $created; then kind delete cluster --name "$CLUSTER" >/dev/null 2>&1 || true; fi
}
trap cleanup EXIT

echo "== 08 cluster"
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  pass "既存のクラスタ $CLUSTER を使用"
else
  kind create cluster --name "$CLUSTER" --config "$KIND_CONFIG" >/dev/null 2>&1 || fail "08 クラスタ作成"
  created=true
fi
k wait --for=condition=Ready node --all --timeout=180s >/dev/null && pass "ノードが Ready"
docker build -q "${BUILD_FLAGS[@]}" -t study/hello:1.0 08-k8s-cluster/app >/dev/null
docker build -q "${BUILD_FLAGS[@]}" -t study/hello:2.0 --build-arg APP_VERSION=2.0 08-k8s-cluster/app >/dev/null
docker build -q "${BUILD_FLAGS[@]}" -t study/compose-web:1.0 06-compose/web >/dev/null
kind load docker-image study/hello:1.0 study/hello:2.0 study/compose-web:1.0 --name "$CLUSTER" >/dev/null 2>&1
pass "練習用イメージをクラスタに読み込み"

echo "== 09 pods"
k apply -f 09-pods/pod.yaml >/dev/null
k wait --for=condition=Ready pod/hello --timeout=90s >/dev/null || fail "09 Pod が Ready にならない"
[ "$(k exec hello -- whoami)" = appuser ] && pass "Pod が非 root で起動" || fail "09 whoami"
k delete -f 09-pods/pod.yaml --wait=true >/dev/null

echo "== 10 deployments"
k apply -f 10-deployments/deployment.yaml >/dev/null
k rollout status deploy/hello --timeout=120s >/dev/null
k delete "$(k get pods -l app=hello -o name | head -1)" >/dev/null
retry 60 sh -c "[ \$(kubectl --context kind-$CLUSTER get pods -l app=hello --field-selector=status.phase=Running --no-headers | wc -l) -eq 3 ]" \
  && pass "Pod を消しても 3 台に戻る" || fail "10 自己修復"
k set image deploy/hello web=study/hello:2.0 >/dev/null
k rollout status deploy/hello --timeout=120s >/dev/null
[ "$(k get deploy hello -o jsonpath='{.spec.template.spec.containers[0].image}')" = study/hello:2.0 ] && pass "v2.0 にローリングアップデート"
k rollout undo deploy/hello >/dev/null
k rollout status deploy/hello --timeout=120s >/dev/null
[ "$(k get deploy hello -o jsonpath='{.spec.template.spec.containers[0].image}')" = study/hello:1.0 ] && pass "ロールバック" || fail "10 undo"
k delete -f 10-deployments/deployment.yaml >/dev/null

echo "== 11 services"
k apply -f 11-services/hello.yaml -f 11-services/nodeport.yaml >/dev/null
k rollout status deploy/hello --timeout=120s >/dev/null
retry 30 sh -c 'curl -sf localhost:30080 | grep -q "Hello from hello-"' || fail "11 NodePort に届かない"
pods=$(for _ in $(seq 30); do curl -s localhost:30080; done | awk '{print $3}' | sort -u | wc -l)
[ "$pods" -ge 2 ] && pass "NodePort 経由で $pods 台の Pod に分散" || fail "11 分散せず"
k delete -f 11-services/hello.yaml -f 11-services/nodeport.yaml >/dev/null

echo "== 12 config"
k apply -f 12-config/configmap.yaml >/dev/null
k create secret generic hello-secret --from-literal=API_KEY=s3cr3t-token >/dev/null
k apply -f 12-config/deployment.yaml >/dev/null
k rollout status deploy/hello --timeout=120s >/dev/null
[ "$(k exec deploy/hello -- printenv GREETING)" = "こんにちは" ] && pass "ConfigMap → 環境変数" || fail "12 GREETING"
[ "$(k exec deploy/hello -- printenv API_KEY)" = "s3cr3t-token" ] && pass "Secret → 環境変数" || fail "12 API_KEY"
k exec deploy/hello -- cat /etc/hello/settings.ini | grep -q "max_items" && pass "ConfigMap → ファイル" || fail "12 settings.ini"
k delete -f 12-config/deployment.yaml -f 12-config/configmap.yaml >/dev/null
k delete secret hello-secret >/dev/null

echo "== 13 storage"
k apply -f 13-storage/redis.yaml >/dev/null
k rollout status deploy/redis --timeout=180s >/dev/null || fail "13 redis が起動しない"
k exec deploy/redis -- redis-cli set memo persisted >/dev/null
sleep 2   # appendfsync everysec の書き込みを待つ
k delete pod -l app=redis --wait=true >/dev/null
k rollout status deploy/redis --timeout=180s >/dev/null
retry 30 sh -c "[ \"\$(kubectl --context kind-$CLUSTER exec deploy/redis -- redis-cli get memo 2>/dev/null)\" = persisted ]" \
  && pass "Pod を作り直してもデータが残る" || fail "13 永続化"
k delete -f 13-storage/redis.yaml >/dev/null

echo "== 14 health & resources"
k wait --for=delete pod -l app=hello --timeout=120s >/dev/null 2>&1 || true   # 12 の Pod が消えきるのを待つ
k apply -f 14-health-resources/deployment.yaml >/dev/null
sleep 4
[ "$(k get pods -l app=hello -o jsonpath='{.items[0].status.containerStatuses[0].ready}')" = false ] \
  && pass "起動直後は readiness で Ready にならない" || fail "14 readiness"
k rollout status deploy/hello --timeout=120s >/dev/null
pod=$(k get pods -l app=hello -o jsonpath='{.items[0].metadata.name}')
k exec "$pod" -- python -c "import urllib.request as u; u.urlopen(u.Request('http://localhost:8000/break', method='POST'))"
retry 60 sh -c "[ \"\$(kubectl --context kind-$CLUSTER get pod $pod -o jsonpath='{.status.containerStatuses[0].restartCount}')\" -ge 1 ]" \
  && pass "liveness 失敗でコンテナが再起動" || fail "14 liveness"
k delete -f 14-health-resources/deployment.yaml >/dev/null

echo "== 15 compose to k8s"
k apply -f 15-compose-to-k8s/k8s/ >/dev/null
k rollout status deploy/redis --timeout=180s >/dev/null
k rollout status deploy/web --timeout=180s >/dev/null
retry 30 sh -c 'curl -sf localhost:30081 >/dev/null' || fail "15 web に届かない"
out=$(curl -sf localhost:30081)
echo "$out" | grep -q "2 回" && pass "カウンタが増加: $out" || fail "15: $out"

echo
pass "Kubernetes レッスン OK"
