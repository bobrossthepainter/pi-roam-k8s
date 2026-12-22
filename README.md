# pi-roam-k8s

Unofficial container and Helm chart for [Pi Roam](https://docs.earendil.com/pi/latest/roam). One always-on server, one persistent home, remote workspaces over SSH. No cluster credentials or separate privileged host agent required.

[Images and chart](https://github.com/bobrossthepainter/pi-roam-k8s/releases/latest) · [Builds](https://github.com/bobrossthepainter/pi-roam-k8s/actions/workflows/images.yml) · [Upstream](https://github.com/earendil-works/pi/tree/main/apps/roam)

## Run with Docker

```sh
docker run -d --name roam --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:mode=1777 -v roam-home:/home -p 127.0.0.1:8799:8080 \
  ghcr.io/bobrossthepainter/pi-roam-k8s:latest
# Once started, request a one-time owner link privately:
docker exec roam pi-roam
```

Open the printed link on the same machine. **Treat it as a password.** Startup stdout is suppressed to keep this link out of container logs. The public GitHub release also includes `pi-roam-amd64.tar.gz` and `pi-roam-arm64.tar.gz`: verify `SHA256SUMS`, run `docker load -i pi-roam-amd64.tar.gz` (or arm64), and use the exact tag printed by Docker instead of `latest`.

## Kubernetes

The [latest release](https://github.com/bobrossthepainter/pi-roam-k8s/releases/latest) lists the OCI chart version. Each chart pins the multi-platform image digest and is also available as an identical `.tgz` release asset. Use a short DNS-compatible Helm release name.

```sh
# Add --version 0.1.N to pin a specific chart release.
helm upgrade --install roam oci://ghcr.io/bobrossthepainter/pi-roam-k8s/charts/pi-roam \
  --namespace roam --create-namespace --wait
kubectl -n roam port-forward service/roam 8799:8799
# In another terminal:
kubectl -n roam exec deploy/roam -- pi-roam
```

The chart installs one non-root Deployment (`Recreate`), a ClusterIP Service and a retained ReadWriteOnce PVC. The root filesystem is read-only. No Ingress, TLS, NetworkPolicy or RBAC is installed. Restrict network access to the intended private gateway and administrative clients; ClusterIP alone is not access control. Restrict `pods/exec` to owners.

- Override `persistence.storageClass` and `persistence.size` or set `persistence.existingClaim` to reuse a claim (e.g. `roam-home` after uninstall). Storage must support POSIX permissions, SQLite locking, Unix sockets and executable files. `/home` must be writable by UID/GID 1000; use storage supporting `fsGroup` or pre-provision permissions. Do not mount the same home in two servers.
- See [values.yaml](charts/pi-roam/values.yaml) for scheduling and image overrides. `image.digest` wins over `image.tag`; clear the digest to select a tag. The source chart defaults to the upstream version tag.
- **Phone access:** sign in locally first. In Roam's Public address settings add the exact private HTTPS hostname. Forward that hostname and WebSockets unchanged to Service port 8799 via your private gateway. Use **Sign in another device** for the phone. The container's port 8080 is a plain TCP relay to Roam's loopback-only `127.0.0.1:8799`; it does not add authentication or TLS. It preserves Host and Origin checks, but Roam sees a loopback peer. Do not expose it directly to the internet.

## Plugins and tools

The image includes Node/npm, Bash, Git, CA certificates, OpenSSH client tools, ripgrep, tini and upstream's bundled pi-env helpers. It does **not** install Java, build toolchains, a container engine or cloud CLIs.

**Example: a plugin needs Java.** Add a machine with a JDK under Settings → Machines → SSH host. Test the connection, verify the host key, grant Work only where needed and select the remote project folder. Session commands such as `./mvnw test` run there, against that machine's files. A custom plugin must explicitly use Roam's machine-aware execution APIs or a remote service. A direct Node `spawn('java')` in a server or worker plugin still runs inside this container. For a local-only dependency, build a derived image instead. There is no implicit file synchronization or fallback when a machine sleeps. See [SSH hosts](https://github.com/earendil-works/pi/blob/main/apps/roam/plugins/ssh/README.md) and [plugin APIs](https://github.com/earendil-works/pi/blob/main/apps/roam/docs/target-api.md).

The volume at `/home` includes the server user's entire home `/home/node`:

- `.config/pi/plugins/` and `.config/pi/server/default/plugins/`: user-authored code; use `pi-roam apply` after editing.
- `.local/share/pi/pis/`: stores, installed sources, copies, identities and the adjacent file-vault key directory.
- Skills, prompts, local plugin repositories and their dependencies **if kept under the home**. Store folder sources at stable paths. Keep original plugin code in version control. Changes outside the volume are not durable.

Only install trusted plugins. Server plugins and agents with unrestricted execution on **This device** can act as the server user. Back up the entire home securely before upgrades, ideally with the server stopped. Keep the vault recovery key separately; [Roam's built-in backup](https://github.com/earendil-works/pi/blob/main/apps/roam/plugins/backup/README.md) does not include that key. Test restoration on an isolated volume. Retaining a PVC is not a backup.

## Updates and validation

- Twice daily, Actions compares the latest stable `@earendil-works/pi-roam` npm version with its corresponding non-prerelease Pi GitHub release. When newer, it commits the exact dependency, lockfile and chart appVersion on `main` and tests that commit. It tracks the current stable channel, not every intermediate or preview tag. The scheduler needs write access to `main`.
- Dependabot opens PRs for the pinned Node base image digest and Actions. Node major upgrades are manual. PRs test only. On `main`, native Linux amd64 and arm64 runners build and smoke-test each image. Only the tested archives are published. No automatic cluster deployment.
- GHCR tags: `<upstream-version>-<12-char-commit>`, moving `<upstream-version>` and `latest`. GitHub Releases include both native archives, checksums and a digest-pinned chart, versioned `0.1.<workflow-run-number>`. The workflow pushes the chart to GHCR and compares the pulled archive to the release asset. Check public visibility separately for both GHCR packages.

Local validation (Docker, Helm, Bash, curl, jq, OpenSSL):

```sh
scripts/check-chart.sh
docker build -t roam:test .
scripts/smoke.sh roam:test amd64  # or arm64 on an ARM host
```

The smoke test checks the HTTP interface and Host rejection, bundled tools, live server plugin loading, graceful shutdown, and plugin and server identity persistence after replacing the container. It uses a disposable Docker volume, not a live Kubernetes cluster.
