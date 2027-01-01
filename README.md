cd ~/developer-platform && { git switch readme-team-isolation 2>/dev/null || git switch -c readme-team-isolation; }
cat > README.md <<'EOF'
# Developer Platform

[![CI](https://github.com/tumentafranklin-rgb/developer-platform/actions/workflows/ci.yaml/badge.svg)](https://github.com/tumentafranklin-rgb/developer-platform/actions/workflows/ci.yaml)

A small platform that lets a developer run an app on Kubernetes by adding one short file. The platform handles deployment, HTTPS, safety rules and team isolation.

This is a personal project. The teams and apps are made up, and it runs on a local cluster.

## What a developer writes

```yaml
name: loan-calculator
team: lending
image: ghcr.io/tumentafranklin-rgb/loan-calculator:1.1.0
port: 8080
```

They add the file to `apps/` in a pull request. Once it is merged, the platform does the rest. Argo CD checks for new files about once a minute.

The result, running on the platform over HTTPS:

<img src="docs/loan-calculator.png" alt="Loan calculator page showing a monthly payment of $386.66" width="400">

## How it works

```mermaid
flowchart LR
  A[Developer adds a file] --> B[Pull request and CI]
  B --> C[GitHub main]
  C --> D[Argo CD]
  D --> E[Shared Helm template]
  E --> F{Safety rules}
  F -->|safe| G[App runs with HTTPS]
  F -->|unsafe| H[Refused with a reason]
```

| Part | What it does |
|---|---|
| `apps/` | One short file for each app |
| `chart/` | One template for every app. It checks the developer's file for mistakes |
| `teams/` | Gives each team a namespace, a private network and a limit |
| `argocd/apps.yaml` | Deploys each file in `apps/` to its team's namespace, and the team settings |
| `platform/issuer.yaml` | Creates certificates that last 24 hours and renew 8 hours before they end |
| `platform/traefik.yaml` | Receives HTTPS traffic and sends it to the right app |
| `platform/rules.yaml` | Refuses unsafe apps, even if someone skips the template |
| `src/loan-calculator/` | A small Python app that I wrote to test the full path |
| `up.sh` | Builds the whole platform with one command |

## From code to running app

1. Each pull request runs the loan calculator's tests, builds its image and calls it in a locked-down container.
2. Pushing a tag such as `loan-calculator-v1.0.0` publishes the image to GitHub's registry.
3. `apps/loan-calculator.yaml` tells the platform to run that version.

To release a new version, push a new tag, then change the version in that file.

## Safety rules

The cluster refuses an app that:

1. uses an image with no version, or `latest`
2. is not set to run as a non-root user
3. uses privileged containers
4. has no memory limit
5. uses the host's network, processes or files

`tests/rules.sh` tries one safe app and six unsafe ones. Before I added the rules, the cluster accepted all six unsafe apps. With the rules, it refused all six and still accepted the safe one.

I also pushed an app that used `nginx:latest`. Argo CD could not sync it, and the other apps stayed healthy:

![Argo CD showing the risky app out of sync and two healthy apps](docs/platform-refused.png)

## Team isolation

Each team in `teams/values.yaml` gets its own namespace with:

- **A private network:** only the team's own apps and Traefik can reach its apps.
- **A limit:** at most 10 pods and 1280 MiB of memory limits in total.

`tests/isolation.sh` checks this with two temporary teams. Before the policy, one team could reach the other's app. With it, the connection was blocked, while the team's own traffic and Traefik still worked. Pods over the limit were refused.

## Checks on every change

Changes to `main` need a pull request, and GitHub Actions must pass before merging. It:

- tests the loan calculator and its image
- checks every app file, and that its team is listed
- starts a temporary cluster and runs the safety rule and team isolation tests

## Other tests

- **Deleted a deployment by hand:** Argo CD put it back.
- **Called an app over HTTPS:** it worked when the client trusted the platform's certificate authority, and failed when it did not.
- **Deleted the whole cluster:** `up.sh` rebuilt it, and Argo CD brought the apps back from Git.

## Problems I fixed

**HTTPS did not work, even though the certificates were ready.** Traefik had never been installed, because the download returned a 403 error and my command was hiding it. I installed the same version from Traefik's other official address, and stopped filtering the install output.

**A team name could avoid the safety rules.** The rules skip the platform's own namespaces, so a file with `team: traefik` could have avoided them. The template and Argo CD now both refuse those names, and CI checks that the template does.

**The branch protection was not protecting anything.** The ruleset was active but targeted no branches. I found this by asking GitHub's API which rules applied to `main`, then fixed the target.

## Run it

You need Docker, kind, kubectl and Helm. To use your own copy, change the repository address in `argocd/apps.yaml`.

```bash
./up.sh
```

Then open an app:

```bash
kubectl -n cert-manager get secret platform-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/platform-ca.crt
curl --cacert /tmp/platform-ca.crt "https://loan-calculator.localhost:9443/payment?amount=20000&rate=6&months=60"
```

It returns `{"monthly_payment": 386.66}`.

To run the tests:

```bash
bash tests/rules.sh
bash tests/isolation.sh
```

To see the Argo CD dashboard, run this and open https://localhost:8081. The user is `admin`, and the first command prints the password.

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n argocd port-forward svc/argocd-server 8081:443
```

To watch a certificate renew after about two minutes, apply `platform/renewal-test.yaml`.

To remove everything: `kind delete cluster --name platform`

## Limits

- It is one local node, not a production cluster.
- The certificate authority is self-made, so browsers do not trust it.
- `up.sh` installs the platform tools and safety rules. Argo CD manages only the apps and the team settings.
- The safety rules do not check where an image comes from or scan it.
- The network policy covers incoming traffic only. Apps can still call out to the internet.
EOF
git diff --stat