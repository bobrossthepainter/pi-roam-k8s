FROM node:26-bookworm-slim@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214

# Keep the client and the bundled pi-env binaries for *all* remote platforms.
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates git openssh-client ripgrep tini \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/roam
COPY --chmod=644 package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund \
    && npm cache clean --force \
    && ln -s /opt/roam/node_modules/.bin/pi-roam /usr/local/bin/pi-roam
COPY --chmod=644 start.mjs ./
ENV HOME=/home/node
USER 1000:1000
EXPOSE 8080
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["node", "/opt/roam/start.mjs"]
