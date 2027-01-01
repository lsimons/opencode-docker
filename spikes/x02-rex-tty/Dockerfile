# Throwaway spike image: OpenCode 2.7.0 TUI for TTY testing. No network needed.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS fetch
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl && rm -rf /var/lib/apt/lists/*
ARG OC_SHA256=15ed34ebf68256a86b808ccbd99d32e9ab654186487c06d8199acb662edb498a
RUN curl -fsSL -o /tmp/oc.tgz https://opencode.ai/files/bin/2.7.0/opencode-linux-arm64.tar.gz \
 && echo "${OC_SHA256}  /tmp/oc.tgz" | sha256sum -c - \
 && mkdir /tmp/oc && tar -xzf /tmp/oc.tgz -C /tmp/oc && find /tmp/oc -maxdepth 3 | head -20

FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates ripgrep git ncurses-bin procps && rm -rf /var/lib/apt/lists/*
COPY --from=fetch /tmp/oc/ /opt/opencode/
RUN ln -s "$(find /opt/opencode -type f -name opencode | head -1)" /usr/local/bin/opencode && opencode --version
RUN useradd -m -u 1000 agent && mkdir /workspace && chown agent /workspace
COPY keylog.sh /usr/local/bin/keylog
USER agent
WORKDIR /workspace
ENV TERM=xterm-256color
CMD ["opencode"]
