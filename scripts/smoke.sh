#!/usr/bin/env bash
set -euo pipefail
image=${1:?usage: smoke.sh IMAGE [amd64|arm64]}
arch=${2:-amd64}
version=$(jq -r '.dependencies["@earendil-works/pi-roam"]' package.json)
name="roam-smoke-$(openssl rand -hex 8)"
volume=$(docker volume create)
cleanup() {
  docker rm -f "$name" >/dev/null 2>&1 || true
  docker volume rm "$volume" >/dev/null
}
trap cleanup EXIT

start() {
  docker run -d --platform "linux/$arch" --name "$name" --read-only --cap-drop ALL \
    --security-opt no-new-privileges --tmpfs /tmp:mode=1777 \
    -v "$volume:/home" -p 127.0.0.1::8080 "$image" >/dev/null
  local url="http://$(docker port "$name" 8080)/"
  for _ in {1..120}; do
    if curl --max-time 3 -fs -H 'Host: localhost:8799' "$url" -o /dev/null; then
      [[ $(curl -sS -H 'Host: blocked.invalid' -o /dev/null -w '%{http_code}' "$url") == 403 ]]
      return
    fi
    [[ $(docker inspect -f '{{.State.Running}}' "$name") == true ]] || break
    sleep 1
  done
  echo 'Roam did not become ready' >&2
  exit 1
}
stop() {
  docker stop -t 30 "$name" >/dev/null
  [[ $(docker inspect -f '{{.State.ExitCode}}' "$name") == 0 ]]
  if docker logs "$name" 2>&1 | grep 'sign-in/owner' >/dev/null; then
    echo 'Owner link leaked to logs' >&2
    exit 1
  fi
  docker rm "$name" >/dev/null
}
check_plugin() {
  docker exec "$name" pi-roam plugin list --json | jq -e '
    any(.plugins[]; .name == "example.smoke" and .state == "loaded") and
    all(.plugins[]; .state == "loaded" or .state == "off")' >/dev/null
}

start
[[ $(docker exec "$name" pi-roam --version) == "$version" ]]
docker exec -i "$name" bash -eu <<'SH'
[[ $(id -u) == 1000 && ! -w /opt/roam ]]
for tool in node npm git ssh scp ssh-agent ssh-keygen ssh-keyscan tar gzip which bash rg; do
  command -v "$tool" >/dev/null
done
[[ -s /etc/ssl/certs/ca-certificates.crt ]]
node_modules/@earendil-works/pi-env/bin/pi-env-linux-$(node -p process.arch)/pi-env --version
umask 077
dir="$HOME/.config/pi/server/default/plugins/smoke"
mkdir -p "$dir"
echo '{"name":"example.smoke","title":"Persistence","description":"Smoke test","version":"0.1.0"}' > "$dir/plugin.json"
echo 'import { defineFacet } from "@earendil-works/pi-roam/v1"; export default defineFacet(() => {});' > "$dir/server.ts"
pi-roam apply
SH
check_plugin
identity=$(docker exec "$name" sha256sum /home/node/.local/share/pi/pis/default/backup-device.json)
stop
start
check_plugin
[[ $(docker exec "$name" sha256sum /home/node/.local/share/pi/pis/default/backup-device.json) == "$identity" ]]
stop
echo "Pi Roam $version ($arch): HTTP, tools, live plugin, persistence and shutdown passed"
