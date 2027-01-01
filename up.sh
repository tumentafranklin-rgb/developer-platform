#!/usr/bin/env bash
# Builds the whole platform on a local kind cluster. Safe to run again.
set -euo pipefail
cd "$(dirname "$0")"

for tool in docker kind kubectl helm; do
  command -v "$tool" > /dev/null || { echo "Please install $tool first."; exit 1; }
done

echo "==> Cluster"
kind get clusters | grep -qx platform || kind create cluster --config cluster.yaml --wait 2m
kubectl config use-context kind-platform

echo "==> Certificates"
helm upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager --version v1.22.0 \
  -n cert-manager --create-namespace --set crds.enabled=true --wait
kubectl apply -f platform/issuer.yaml

echo "==> Traefik"
helm upgrade --install traefik traefik --repo https://traefik.github.io/charts --version 43.4.0 \
  -n traefik --create-namespace -f platform/traefik.yaml --wait

echo "==> Safety rules"
kubectl apply -f platform/rules.yaml

echo "==> Argo CD"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml
kubectl -n argocd wait --for=condition=Available deployment --all --timeout=5m
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=5m
kubectl apply -f argocd/apps.yaml

echo "Done. Apps appear in a minute or two: https://hello.localhost:9443"
