# Node.js LTS line; Renovate keeps the tag/digest current (majors wait for review).
FROM node:26-slim@sha256:d1bc497dd8ceb2b022365a924f667bca16d1cfe64079911ede70f426a8346818 AS node

FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016

# Both versions are updated by Renovate (renovate.json, custom regex managers),
# together in one PR so they always satisfy mcp-proxy's own mcp requirement.
ARG MCP_PROXY_VERSION=0.15.2
ARG MCP_VERSION=1.30.0

# git/curl (and Node.js below) are needed by the stdio servers launched via uvx / npx.
RUN apt-get update \
    && apt-get install -y --no-install-recommends git curl ca-certificates libatomic1 tini \
    && rm -rf /var/lib/apt/lists/*

# Node.js from the official image: Debian's nodejs (20.x) is too old for current
# MCP servers (e.g. @modelcontextprotocol/server-filesystem needs util.getSystemErrorMessage, Node >= 22.12).
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
    && node --version && npm --version

COPY --from=ghcr.io/astral-sh/uv:0.13.13@sha256:b22461f453ec935bce4a4c3f81f6a0b108868936a28d19ba268187a561bb27af /uv /uvx /bin/

RUN uv tool install "mcp-proxy==${MCP_PROXY_VERSION}" --with "mcp==${MCP_VERSION}"
ENV PATH="/root/.local/bin:${PATH}"

# Smoke test: fail the build if mcp-proxy cannot import, and record versions
# (entrypoint.sh prints them at startup).
RUN set -e; \
    mcp-proxy --help > /dev/null; \
    /root/.local/share/uv/tools/mcp-proxy/bin/python -c \
      "import importlib.metadata as m; print('mcp-proxy', m.version('mcp-proxy'), '| mcp', m.version('mcp'))" \
      > /etc/mcp-proxy.versions; \
    cat /etc/mcp-proxy.versions

COPY entrypoint.sh /entrypoint.sh
COPY mcp-supervise.py /usr/local/bin/mcp-supervise
COPY mcp-manager.py /usr/local/bin/mcp-manager
RUN chmod +x /entrypoint.sh /usr/local/bin/mcp-supervise /usr/local/bin/mcp-manager

# 8000: mcp-proxy, 8001: mcp-manager admin page (MCP_MANAGER=true)
EXPOSE 8000 8001
# tini: reaps orphaned server processes and forwards stop signals.
ENTRYPOINT ["/usr/bin/tini", "--", "/entrypoint.sh"]
