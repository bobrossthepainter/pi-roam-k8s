#!/usr/bin/env bash
set -euo pipefail
chart=charts/pi-roam
version=$(jq -r '.dependencies["@earendil-works/pi-roam"]' package.json)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
jq -e --arg v "$version" '.packages["node_modules/@earendil-works/pi-roam"].version == $v' package-lock.json >/dev/null
helm lint --strict "$chart"
rendered=$(helm template roam "$chart" --set persistence.storageClass=fast)
for expected in "pi-roam-k8s:$version\"" 'replicas: 1' 'type: Recreate' 'type: ClusterIP' \
  'helm.sh/resource-policy: keep' 'storageClassName: "fast"' 'mountPath: /home' \
  'readOnlyRootFilesystem: true' 'automountServiceAccountToken: false'; do
  grep -Fq "$expected" <<<"$rendered" || { echo "Missing $expected" >&2; exit 1; }
done
digest="sha256:$(printf 'a%.0s' {1..64})"
existing=$(helm template roam "$chart" --set persistence.existingClaim=restore --set image.digest="$digest")
[[ $existing != *'kind: PersistentVolumeClaim'* && $existing == *'claimName: "restore"'* ]]
[[ $existing == *"pi-roam-k8s@$digest"* ]]
