# Throwaway spike image: OpenCode 2.7.0 linux-arm64 from the official
# release tarball, sha256 verified. Build has network; runtime does not.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
ARG OPENCODE_VERSION=2.7.0
ARG OPENCODE_SHA256=15ed34ebf68256a86b808ccbd99d32e9ab654186487c06d8199acb662edb498a
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl ripgrep git \
 && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL -o /tmp/oc.tgz "https://opencode.ai/files/bin/${OPENCODE_VERSION}/opencode-linux-arm64.tar.gz" \
 && echo "${OPENCODE_SHA256}  /tmp/oc.tgz" | sha256sum -c - \
 && tar -xzf /tmp/oc.tgz -C /usr/local/bin opencode \
 && rm /tmp/oc.tgz \
 && /usr/local/bin/opencode --version
# Optional bake step for the models.dev catalog (variant "baked").
ARG BAKE_MODELS=0
RUN mkdir -p /opt/opencode \
 && if [ "$BAKE_MODELS" = "1" ]; then curl -fsSL -o /opt/opencode/models.json "https://models.opencode.ai/experimental/v2.0/api.json?type=chat,decision,image,video,realtime,embedding,transcription,speech&include=openai-codex,openai-chatgpt"; ls -l /opt/opencode/models.json; fi
RUN useradd -m -u 1000 agent
USER agent
WORKDIR /work
# Optional: pre-install an npm plugin into the agent's cache at build time
# (variant "plugin-baked"). Build has network; runtime does not.
ARG BAKE_PLUGIN=
RUN if [ -n "$BAKE_PLUGIN" ]; then opencode plugin add "$BAKE_PLUGIN" && opencode plugin list && ls ~/.cache/opencode/npm; fi
