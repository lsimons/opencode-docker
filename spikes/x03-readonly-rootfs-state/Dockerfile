# Throwaway spike image for X03. Not held to project gates.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
ARG OPENCODE_VERSION=2.7.0
ARG OPENCODE_SHA256=15ed34ebf68256a86b808ccbd99d32e9ab654186487c06d8199acb662edb498a
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl ripgrep git strace sqlite3 procps \
 && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL -o /tmp/oc.tgz "https://opencode.ai/files/bin/${OPENCODE_VERSION}/opencode-linux-arm64.tar.gz" \
 && echo "${OPENCODE_SHA256}  /tmp/oc.tgz" | sha256sum -c - \
 && tar -xzf /tmp/oc.tgz -C /usr/local/bin opencode \
 && chmod 0755 /usr/local/bin/opencode && rm /tmp/oc.tgz \
 && opencode --version
RUN groupadd -g 1000 agent && useradd -u 1000 -g 1000 -m -d /home/agent -s /bin/bash agent
RUN install -d -o 1000 -g 1000 -m 0700 /home/agent/.local /home/agent/.local/share /home/agent/.local/state /home/agent/.cache /home/agent/.config
USER 1000:1000
WORKDIR /workspace
ENTRYPOINT ["opencode"]
