#!/usr/bin/env bash
# Run from a fresh checkout with no node_modules (keep optional deps for both CPUs).
set -euo pipefail
current=$(jq -r '.dependencies["@earendil-works/pi-roam"]' package.json)
version=$(npm view @earendil-works/pi-roam dist-tags.latest)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
if [[ $version == "$current" ]]; then
  echo "Already at Pi Roam $current"
  exit 0
fi
[[ $(printf '%s\n' "$current" "$version" | sort -V | tail -1) == "$version" ]] || {
  echo "Refusing downgrade from $current to $version" >&2
  exit 1
}
gh api "repos/earendil-works/pi/releases/tags/v$version" | jq -e --arg tag "v$version" \
  '.tag_name == $tag and (.draft or .prerelease | not)' >/dev/null
[[ ! -d node_modules ]] || { echo 'Use a clean checkout' >&2; exit 1; }
npm install --package-lock-only --save-exact --ignore-scripts --no-audit --no-fund \
  "@earendil-works/pi-roam@$version"
sed -i "s/^appVersion:.*/appVersion: \"$version\"/" charts/pi-roam/Chart.yaml
