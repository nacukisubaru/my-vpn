FROM debian:bookworm-slim
ARG TARGETARCH
ARG XRAY_VERSION=v26.10.31
ARG SINGBOX_VERSION=1.14.4
RUN apt-get update -qq && \
    apt-get install -y -qq --no-install-recommends \
      curl ca-certificates unzip tar iproute2 python3 bash && \
    rm -rf /var/lib/apt/lists/*
RUN A="${TARGETARCH:-$(uname -m)}"; \
    case "$A" in \
      amd64|x86_64) XA=Xray-linux-64.zip; SB=sing-box-${SINGBOX_VERSION}-linux-amd64.tar.gz ;; \
      arm64|aarch64) XA=Xray-linux-arm64-v8a.zip; SB=sing-box-${SINGBOX_VERSION}-linux-arm64.tar.gz ;; \
      *) echo "unsupported arch $A" >&2; exit 1 ;; \
    esac; \
    curl -fsSL -o /tmp/x.zip "https://github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/${XA}" && \
    unzip -q /tmp/x.zip -d /usr/local/bin && chmod +x /usr/local/bin/xray && rm -f /tmp/x.zip && \
    curl -fsSL -o /tmp/sb.tar.gz "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VERSION}/${SB}" && \
    tar xzf /tmp/sb.tar.gz -C /tmp && \
    cp /tmp/sing-box-${SINGBOX_VERSION}-linux-*/sing-box /usr/local/bin/sing-box && \
    chmod +x /usr/local/bin/sing-box && rm -rf /tmp/sb.tar.gz /tmp/sing-box-*
CMD ["bash"]
