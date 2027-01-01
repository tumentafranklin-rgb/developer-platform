# Developer Platform

A small platform that lets a developer run an app on Kubernetes by adding one short file. The platform handles deployment, HTTPS and safety rules.

This is a personal project. The teams and apps are made up, and it runs on a local cluster.

## What a developer writes

```yaml
name: status
team: lending
image: hashicorp/http-echo:1.0.0
port: 5678
```
## From code to running app

`src/loan-calculator/` is a small Python app that I wrote to test the full path:

1. Each pull request runs its tests, builds the image and calls the app in a locked-down container.
2. Pushing a tag such as `loan-calculator-v1.0.0` publishes the image to GitHub's registry.
3. `apps/loan-calculator.yaml` tells the platform to run that version.

To release a new version, push a new tag, then change the version in that file.

They push the file to `apps/`, and the platform does the rest. In my test, this app was running about 10 seconds after the push. Argo CD checks for new files about once a minute, so it can take longer.

## How it works

```mermaid
flowchart LR
  A[Developer adds a file] --> B[GitHub]
  B --> C[Argo CD]
  C --> D[Shared Helm template]
  D --> E{Safety rules}
  E -->|safe| F[App runs with HTTPS]
  E -->|unsafe| G[Refused with a reason]
```

| Part | What it does |
|---|---|
| `chart/` | One template for every app. It checks the developer's file for mistakes |
| `argocd/apps.yaml` | Finds each file in `apps/` and deploys it to the team's namespace |
| `platform/issuer.yaml` | Creates certificates that last 24 hours and renew 8 hours before they end |
| `platform/traefik.yaml` | Receives HTTPS traffic and sends it to the right app |
| `platform/rules.yaml` | Refuses unsafe apps, even if someone skips the template |

## Safety rules

The cluster refuses an app that:

1. uses an image with no fixed version, or `latest`
2. runs as root
3. uses privileged containers
4. has no memory limit
5. can reach the host machine

`tests/rules.sh` tries one safe app and six unsafe ones. Before I added the rules, the cluster accepted all six unsafe apps. With the rules, it refused all six and still accepted the safe one.

I also pushed an app that used `nginx:latest`. Argo CD could not sync it, and the other apps stayed healthy:

![Argo CD showing the risky app out of sync and two healthy apps](docs/platform-refused.png)

## Other tests

- **Deleted a deployment by hand:** Argo CD put it back.
- **Called an app over HTTPS:** it worked when the client trusted the platform's certificate authority, and failed when it did not.

## Checks on every change

GitHub Actions checks every app file, starts a temporary cluster and runs the safety rule tests on each pull request.

It also checks that an app cannot use a reserved team name. The safety rules skip the platform's own namespaces, so a file with `team: traefik` could have avoided them. The template and Argo CD now both refuse those names.


## A problem I fixed

HTTPS did not work at first, even though the certificates were ready. Traefik had never been installed, because the download returned a 403 error and my command was hiding it. I installed the same version from Traefik's other official address, and stopped filtering the install output.

## Run it

You need Docker, kind, kubectl and Helm. To use your own copy, change the repository address in `argocd/apps.yaml`.

```bash
kind create cluster --config cluster.yaml

helm install cert-manager oci://quay.io/jetstack/charts/cert-manager --version v1.22.0 \
  -n cert-manager --create-namespace --set crds.enabled=true --wait
kubectl apply -f platform/issuer.yaml

helm install traefik traefik --repo https://traefik.github.io/charts --version 43.4.0 \
  -n traefik --create-namespace -f platform/traefik.yaml --wait

kubectl apply -f platform/rules.yaml
bash tests/rules.sh

kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml
kubectl wait -n argocd --for=condition=Ready pods --all --timeout=5m
kubectl apply -f argocd/apps.yaml
```

Then open an app:

```bash
kubectl -n cert-manager get secret platform-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/platform-ca.crt
curl --cacert /tmp/platform-ca.crt https://status.localhost:9443/
```

To watch a certificate renew after about two minutes, apply `platform/renewal-test.yaml`.

To remove everything: `kind delete cluster --name platform`

## Limits

- It is one local node, not a production cluster.
- The certificate authority is self-made, so browsers do not trust it.
- The platform tools and rules are installed by hand. Only the apps are managed by Argo CD.
- The rules cover pods and deployments. They do not check where an image comes from or scan it.
