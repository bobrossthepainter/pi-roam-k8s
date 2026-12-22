#!/usr/bin/env bash
set -euo pipefail
: "${IMAGE:?}" "${GITHUB_RUN_NUMBER:?}" "${GH_TOKEN:?}"
version=$(jq -r '.dependencies["@earendil-works/pi-roam"]' package.json)
revision=$(git rev-parse HEAD)
tag="$version-${revision:0:12}"
if [[ $(gh api "repos/$GITHUB_REPOSITORY/commits/main" --jq .sha) != "$revision" ]]; then
  echo 'A newer revision is on main; skipping publication.'
  exit 0
fi
if [[ $(gh release list --limit 1 --json tagName --jq '.[0].tagName // ""') == "v$tag" ]]; then
  echo "Already published v$tag"
  exit 0
fi
printf '%s' "$GH_TOKEN" | docker login ghcr.io -u "$GITHUB_ACTOR" --password-stdin
trap 'docker logout ghcr.io' EXIT
for arch in amd64 arm64; do
  docker load -i "pi-roam-$arch.tar.gz"
  ref="$IMAGE:$tag-$arch"
  [[ $(docker image inspect -f '{{.Architecture}}' "$ref") == "$arch" ]]
  # GHCR can transiently return "unknown blob" during a large layer upload.
  # Retry the same tested image; already committed layers are reused.
  for attempt in 1 2 3; do
    if docker push "$ref"; then break; fi
    if [[ $attempt == 3 ]]; then exit 1; fi
    sleep $((attempt * 10))
  done
done
docker buildx imagetools create -t "$IMAGE:$tag" -t "$IMAGE:$version" -t "$IMAGE:latest" \
  "$IMAGE:$tag-amd64" "$IMAGE:$tag-arm64"
docker buildx imagetools inspect "$IMAGE:$tag" --raw > index.json
jq -e '[.manifests[].platform | select(.os == "linux").architecture] | sort == ["amd64", "arm64"]' index.json
digest=$(docker buildx imagetools inspect "$IMAGE:$tag" --format '{{.Manifest.Digest}}')
[[ $digest =~ ^sha256:[a-f0-9]{64}$ ]]
sed -i "s/^  digest: .*/  digest: $digest/" charts/pi-roam/values.yaml
chart_version="0.1.$GITHUB_RUN_NUMBER"
chart_repo="oci://$IMAGE/charts"
chart="pi-roam-$chart_version.tgz"
helm package charts/pi-roam --version "$chart_version"
helm template roam "$chart" > rendered.yaml
grep -F "$IMAGE@$digest" rendered.yaml
# Use the job's existing GHCR login. The release asset and OCI layer must match.
export HELM_REGISTRY_CONFIG="${DOCKER_CONFIG:-$HOME/.docker}/config.json"
helm push "$chart" "$chart_repo"
verify=$(mktemp -d)
helm pull "$chart_repo/pi-roam" --version "$chart_version" --destination "$verify"
cmp "$chart" "$verify/$chart"
sha256sum pi-roam-*.tar.gz pi-roam-*.tgz > SHA256SUMS
gh release create "v$tag" --target "$revision" --title "Pi Roam $version · ${revision:0:12}" \
  --notes "Image: \`$IMAGE@$digest\` (linux/amd64, linux/arm64). Helm: \`$chart_repo/pi-roam\` version \`$chart_version\` pins this index. The two compressed docker-save archives are also available directly below for docker load." \
  pi-roam-*.tar.gz pi-roam-*.tgz SHA256SUMS
