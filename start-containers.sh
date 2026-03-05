#!/bin/bash
# Start OpenClaw containers

set -e

echo "=== Starting OpenClaw Containers ==="
echo ""

OPENCLAW_DATA_DIR="$HOME/.openclaw"
WHISPER_MODEL_DIR="$HOME/.local/share/whisper-cpp"

# Check directories exist
if [ ! -d "$OPENCLAW_DATA_DIR" ]; then
    echo "Error: OpenClaw data directory not found: $OPENCLAW_DATA_DIR"
    exit 1
fi

if [ ! -f "$WHISPER_MODEL_DIR/ggml-small.bin" ]; then
    echo "Error: Whisper model not found: $WHISPER_MODEL_DIR/ggml-small.bin"
    exit 1
fi

# Start whisper-service
echo "[1/3] Starting whisper-service..."
podman run -d \
    --name whisper-service \
    --network internal-services \
    --restart=always \
    -e TZ=America/New_York \
    -v "$WHISPER_MODEL_DIR:/app/models:ro" \
    localhost/whisper-service:latest

echo "  ✓ whisper-service started on internal-services network"

# Add litellm-proxy to internal-services network (if not already)
echo "[2/3] Connecting litellm-proxy to internal-services network..."
if podman network connect internal-services litellm-proxy 2>/dev/null; then
    echo "  ✓ litellm-proxy connected to internal-services"
else
    echo "  ! litellm-proxy already connected or not running"
fi

# Start openclaw-gateway
echo "[3/3] Starting openclaw-gateway..."

# Check if LITELLM_API_KEY is set
if [ -z "$LITELLM_API_KEY" ]; then
    echo "Warning: LITELLM_API_KEY not set"
    echo "Set it with: export LITELLM_API_KEY='your-key'"
fi

# Build volume mount arguments
# Strategy: Mount entire data dir as rw, then overlay specific files as ro
VOLUME_ARGS=(
    # Mount entire OpenClaw data directory (read-write)
    -v "$OPENCLAW_DATA_DIR:/app/openclaw-data:rw,z"

    # Overlay read-only mounts for protected files
    -v "$OPENCLAW_DATA_DIR/openclaw.json:/app/openclaw-data/openclaw.json:ro,z"
    -v "$OPENCLAW_DATA_DIR/credentials:/app/openclaw-data/credentials:ro,z"
    -v "$OPENCLAW_DATA_DIR/exec-approvals.json:/app/openclaw-data/exec-approvals.json:ro,z"
)

# Optional credential mounts (for CLI tools)
# These are mounted to /root because container runs as root
# OAuth token stores (gh, gcloud) are RW to allow token refresh
# Static configs (git, jira) are RO
echo "Checking for optional credential directories..."

if [ -d "$HOME/.config/gcloud" ]; then
    echo "  ✓ Found Google Cloud credentials"
    VOLUME_ARGS+=(-v "$HOME/.config/gcloud:/root/.config/gcloud:rw")
else
    echo "  - Google Cloud credentials not found (gcloud CLI won't work)"
fi

if [ -d "$HOME/.config/gh" ]; then
    echo "  ✓ Found GitHub CLI credentials"
    VOLUME_ARGS+=(-v "$HOME/.config/gh:/root/.config/gh:rw")
else
    echo "  - GitHub CLI credentials not found (gh CLI won't work)"
fi

if [ -f "$HOME/.gitconfig" ]; then
    echo "  ✓ Found git config"
    VOLUME_ARGS+=(-v "$HOME/.gitconfig:/root/.gitconfig:ro")
else
    echo "  - Git config not found"
fi

if [ -d "$HOME/.config/.jira" ]; then
    echo "  ✓ Found Jira CLI config"
    VOLUME_ARGS+=(-v "$HOME/.config/.jira:/root/.config/.jira:ro")
else
    echo "  - Jira CLI config not found (jira CLI won't work)"
    echo "    Create with: mkdir -p $HOME/.config/.jira"
fi

# OpenClaw plugin credentials (static API keys/tokens)
if [ -d "$HOME/.config/jira" ]; then
    echo "  ✓ Found Jira credentials"
    VOLUME_ARGS+=(-v "$HOME/.config/jira:/root/.config/jira:ro")
else
    echo "  - Jira credentials not found"
fi

if [ -d "$HOME/.config/notion" ]; then
    echo "  ✓ Found Notion credentials"
    VOLUME_ARGS+=(-v "$HOME/.config/notion:/root/.config/notion:ro")
else
    echo "  - Notion credentials not found"
fi

if [ -d "$HOME/.config/todoist" ]; then
    echo "  ✓ Found Todoist credentials"
    VOLUME_ARGS+=(-v "$HOME/.config/todoist:/root/.config/todoist:ro")
else
    echo "  - Todoist credentials not found"
fi

# Note: SSH keys NOT mounted
# - Firewall blocks port 22 (SSH connections impossible)
# - GitHub CLI uses HTTPS/OAuth, not SSH
# - Git will use HTTPS, not git@github.com

echo ""

podman run -d \
    --name openclaw-gateway \
    --network openclaw-external \
    --restart=always \
    -p 127.0.0.1:18789:18789 \
    "${VOLUME_ARGS[@]}" \
    -e LITELLM_API_KEY="${LITELLM_API_KEY}" \
    -e TZ=America/New_York \
    localhost/openclaw-gateway:latest

echo "  ✓ openclaw-gateway started on openclaw-external network"

# Connect openclaw-gateway to internal-services network (for litellm/whisper access)
echo ""
echo "Connecting openclaw-gateway to internal-services network..."
podman network connect internal-services openclaw-gateway
echo "  ✓ openclaw-gateway connected to internal-services"

echo ""
echo "=== Containers Started ==="
podman ps --filter name=openclaw --filter name=whisper
echo ""
echo "Next steps:"
echo "  1. Check logs: podman logs openclaw-gateway"
echo "  2. Test endpoint: curl http://localhost:18789/health"
echo "  3. Update desktop app to use containerized gateway (if needed)"
