#!/usr/bin/env bash
# Tries one safe app and six unsafe ones. Nothing is really created.
cd "$(dirname "$0")/.." || exit 1
fail=0
safe=$(helm template probe chart -f apps/hello.yaml -s templates/deployment.yaml) || exit 1

try() { # name, expected rule (or "allowed"), sed change
  out=$(sed -E "$3" <<<"$safe" | kubectl -n default apply --dry-run=server -f - 2>&1)
  if [ "$2" = allowed ]; then grep -q 'created (server dry run)' <<<"$out"; else grep -q "$2:" <<<"$out"; fi
  if [ $? -eq 0 ]; then echo "PASS  $1 -> $2"; else echo "FAIL  $1 -> wanted $2, got: $out"; fail=1; fi
}

try "safe app"                 allowed  ''
try "image tagged latest"      "Rule 1" 's/(image: ).*/\1nginx:latest/'
try "image with no version"    "Rule 1" 's/(image: ).*/\1nginx/'
try "runs as root"             "Rule 2" 's/runAsNonRoot: true/runAsNonRoot: false/'
try "privileged container"     "Rule 3" 's/allowPrivilegeEscalation: false/privileged: true/'
try "no memory limit"          "Rule 4" 's/memory: 128Mi/cpu: 500m/'
try "reads the host's files"   "Rule 5" 's/emptyDir: \{\}/hostPath: {path: \/etc}/'
[ $fail -eq 0 ] && echo "All rules work."
exit $fail
