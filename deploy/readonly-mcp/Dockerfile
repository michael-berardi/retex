# --- Stage 1: build native Clack Retex for Linux ---------------------------
FROM ubuntu:24.04 AS build
ARG CLACK_REF=0a150fdae226a2beb575cac65b2e83d157f1925a
ARG RETEX_REF=v1.12.2
WORKDIR /build
RUN apt-get update && apt-get install -y --no-install-recommends \
      gcc libc6-dev git ca-certificates binutils \
    && rm -rf /var/lib/apt/lists/*
RUN git clone --filter=blob:none https://github.com/michael-berardi/clack.git /build/clack \
    && git -C /build/clack checkout --detach "${CLACK_REF}" \
    && /build/clack/build.sh
RUN git clone --filter=blob:none https://github.com/michael-berardi/retex.git /build/retex \
    && git -C /build/retex checkout --detach "${RETEX_REF}" \
    && /build/clack/build/clack build --release -o /build/retex-bin /build/retex/clack \
    && strip -s /build/retex-bin \
    && /build/retex-bin --version

# --- Stage 2: minimal serving layer ----------------------------------------
FROM ubuntu:24.04
LABEL description="Retex read-only MCP — token-authenticated, curated knowledge only"
RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 python3-pip curl ca-certificates git \
    && rm -rf /var/lib/apt/lists/* \
    && pip install --no-cache-dir --break-system-packages \
      "fastmcp==2.12.5" "mcp==1.16.0" "pydantic==2.11.7"

COPY --from=build /build/retex-bin /usr/local/bin/retex
COPY --from=build /build/retex/deploy/readonly-mcp/gateway.py /app/gateway.py
COPY --from=build /build/retex/deploy/readonly-mcp/validate_vault.py /app/validate_vault.py
COPY knowledge /data/seed-vault
COPY --from=build /build/retex/deploy/readonly-mcp/refresh_vault.py /app/refresh_vault.py

ENV RETEX_BIN=/usr/local/bin/retex \
    RETEX_VAULT=/data/vault \
    RETEX_SEED_VAULT=/data/seed-vault \
    PORT=8080

# The baked vault is copied into the writable serving path at startup; when
# RETEX_VAULT_REPO is set the refresher swaps /data/vault atomically to
# freshly validated revisions.
# /data itself must be writable to publish new volumes; volume contents stay
# root-owned and read-only.
RUN python3 /app/validate_vault.py /data/seed-vault \
  && useradd -r -u 10001 retex \
  && mkdir -p /data/volumes \
  && chown retex:retex /data /data/volumes \
  && chmod -R a-w /data/seed-vault \
  && find /data/seed-vault -type d -exec chmod u+rwx {} + \
  && chmod a+rwx /data /data/volumes
USER retex

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
    CMD python3 -c 'import json; \
import os; \
from urllib.request import Request, urlopen; \
legacy = (os.environ.get("RETEX_MCP_TOKEN") or "").strip(); \
configured = json.loads(os.environ.get("RETEX_MCP_TOKENS_JSON") or "{}"); \
first = next(iter(configured.values()), "") if isinstance(configured, dict) else (configured[0] if configured else ""); \
token = legacy or first; \
request = Request("http://127.0.0.1:" + os.environ.get("PORT", "8080") + "/health", headers={"Authorization": "Bearer " + token}); \
urlopen(request, timeout=3).read()'
CMD ["python3", "/app/gateway.py"]
