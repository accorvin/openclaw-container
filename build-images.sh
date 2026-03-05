#!/bin/bash
# Build OpenClaw and Whisper container images

set -e

cd "$(dirname "$0")"

echo "=== Building Container Images ==="
echo ""

# Build whisper service
echo "[1/2] Building whisper-service..."
podman build -t localhost/whisper-service:latest -f whisper.Containerfile .
echo "  ✓ whisper-service built"
echo ""

# Build openclaw-gateway
echo "[2/2] Building openclaw-gateway..."
podman build -t localhost/openclaw-gateway:latest -f openclaw.Containerfile .
echo "  ✓ openclaw-gateway built"
echo ""

echo "=== Images Built Successfully ==="
podman images | grep -E "whisper-service|openclaw-gateway"
