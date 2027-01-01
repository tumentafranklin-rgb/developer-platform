#!/usr/bin/env bash
# Checks that teams cannot reach each other or use unlimited pods.
# Uses two temporary teams, probe-a and probe-b, and removes them at the end.
set -euo pipefail
cd "$(dirname "$0")/.."

cleanup() {
  kubectl delete namespace probe-a probe-b --ignore-not-found --wait=false > /dev/null
  kubectl -n traefik delete pod isolation-probe --ignore-not-found --wait=false > /dev/null
}
trap cleanup EXIT

reach() { # namespace, pod, address
  kubectl -n "$1" exec "$2" -- timeout 5 wget -qO- "$3" > /dev/null 2>&1
}
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; exit 1; }

for team in probe-a probe-b; do
  kubectl create namespace "$team"
  helm template hello chart -f apps/hello.yaml --set team="$team" \
    -s templates/deployment.yaml -s templates/service.yaml | kubectl -n "$team" apply -f -
done
kubectl get namespace traefik > /dev/null 2>&1 || kubectl create namespace traefik
kubectl -n traefik run isolation-probe --image=nginxinc/nginx-unprivileged:stable-alpine
for team in probe-a probe-b; do
  kubectl -n "$team" rollout status deployment/hello --timeout=3m
done
kubectl -n traefik wait --for=condition=Ready pod/isolation-probe --timeout=3m

reach probe-b deploy/hello http://hello.probe-a || fail "before: other team should be reachable"
pass "before: another team can reach the app"

helm template teams teams --set 'teams={probe-a,probe-b}' | kubectl apply -f -
sleep 10

for _ in 1 2 3; do
  if reach probe-b deploy/hello http://hello.probe-a; then fail "after: another team can still reach the app"; fi
done
pass "after: another team is blocked"
reach probe-b deploy/hello http://hello.probe-b || fail "after: a team should reach its own app"
pass "after: a team can reach its own app"
reach traefik isolation-probe http://hello.probe-a || fail "after: Traefik's namespace should reach the app"
pass "after: Traefik's namespace can reach the app"

kubectl -n probe-a scale deployment/hello --replicas=12
kubectl -n probe-a wait --for=condition=ReplicaFailure deployment/hello --timeout=60s
reason=$(kubectl -n probe-a get deployment hello -o jsonpath='{.status.conditions[?(@.type=="ReplicaFailure")].message}')
[[ $reason == *"exceeded quota"* ]] || fail "quota: got $reason"
pass "quota: pods over the limit are refused"
echo "Teams are isolated."
