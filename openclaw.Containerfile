FROM node:22-bookworm-slim

# Install system dependencies and CLI tools in a single layer
RUN apt-get update && apt-get install -y \
    ca-certificates \
    gnupg \
    curl \
    wget \
    git \
    jq \
    rsync \
    ffmpeg \
    zip \
    unzip \
    python3 \
    python3-pip \
    && rm -rf /var/lib/apt/lists/*

# Install GitHub CLI
RUN mkdir -p -m 755 /etc/apt/keyrings && \
    wget -qO- https://cli.github.com/packages/githubcli-archive-keyring.gpg | tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null && \
    chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg && \
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | tee /etc/apt/sources.list.d/github-cli.list > /dev/null && \
    apt-get update && \
    apt-get install -y gh && \
    rm -rf /var/lib/apt/lists/*

# Install Google Cloud SDK
RUN echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" | tee -a /etc/apt/sources.list.d/google-cloud-sdk.list && \
    curl https://packages.cloud.google.com/apt/doc/apt-key.gpg | apt-key --keyring /usr/share/keyrings/cloud.google.gpg add - && \
    apt-get update && \
    apt-get install -y google-cloud-cli && \
    rm -rf /var/lib/apt/lists/*

# Install yq (YAML processor) - detect architecture
RUN ARCH=$(uname -m) && \
    if [ "$ARCH" = "aarch64" ]; then YQ_ARCH="arm64"; \
    elif [ "$ARCH" = "x86_64" ]; then YQ_ARCH="amd64"; \
    else echo "Unsupported architecture: $ARCH" && exit 1; fi && \
    wget -qO /usr/local/bin/yq "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${YQ_ARCH}" && \
    chmod +x /usr/local/bin/yq

# Install Jira CLI - detect architecture
RUN ARCH=$(uname -m) && \
    if [ "$ARCH" = "aarch64" ]; then JIRA_ARCH="arm64"; \
    elif [ "$ARCH" = "x86_64" ]; then JIRA_ARCH="amd64"; \
    else echo "Unsupported architecture: $ARCH" && exit 1; fi && \
    JIRA_VERSION=$(curl -s https://api.github.com/repos/ankitpokhrel/jira-cli/releases/latest | grep -oP '"tag_name": "\K(.*)(?=")') && \
    wget -qO jira.tar.gz "https://github.com/ankitpokhrel/jira-cli/releases/download/${JIRA_VERSION}/jira_${JIRA_VERSION#v}_linux_${JIRA_ARCH}.tar.gz" && \
    tar -xzf jira.tar.gz && \
    mv jira_*/bin/jira /usr/local/bin/jira && \
    rm -rf jira.tar.gz jira_* && \
    chmod +x /usr/local/bin/jira

# Install trash-cli via npm (safer than rm)
RUN npm install -g trash-cli

# Install openclaw globally (keep as last layer for better caching)
RUN npm install -g openclaw@2026.2.23

# Install whisper CLI wrapper (proxies to whisper-service HTTP API)
COPY whisper-wrapper.sh /usr/local/bin/whisper
RUN chmod +x /usr/local/bin/whisper

# Create data directory
RUN mkdir -p /app/openclaw-data

WORKDIR /app

# Security note: Runs as root for file access
# Container is isolated via:
# - Network policies (Telegram, Brave, Jira, GitHub, Google APIs only)
# - Selective read-only/read-write mounts
# - Rootless podman (runs in VM as non-root user)
# - Firewall enforced at network layer
#
# Credentials mounted:
# - Google Cloud credentials (~/.config/gcloud) - RW for token refresh
# - GitHub CLI auth (~/.config/gh) - RW for OAuth token refresh
# - Git config (~/.gitconfig) - RO (static configuration)
# - Jira CLI config (~/.config/.jira) - RO (static configuration)
#
# Note: SSH keys NOT mounted - port 22 blocked by firewall policy

# Set OpenClaw to read from mounted config location
ENV OPENCLAW_CONFIG_PATH=/app/openclaw-data/openclaw.json
ENV OPENCLAW_STATE_DIR=/app/openclaw-data

# Ensure all tools are in PATH
ENV PATH="/usr/local/bin:/usr/bin:/bin:${PATH}"

EXPOSE 18789

# Run openclaw-gateway
# Use --bind lan to bind to all interfaces (0.0.0.0) for container access
CMD ["openclaw", "gateway", "--bind", "lan"]
