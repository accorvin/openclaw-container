#!/bin/bash
# Stop and remove OpenClaw containers

set -e

echo "=== Stopping OpenClaw Containers ==="
echo ""

echo "Stopping containers..."
podman stop whisper-service openclaw-gateway 2>/dev/null || echo "Containers already stopped"

echo "Removing containers..."
podman rm whisper-service openclaw-gateway 2>/dev/null || echo "Containers already removed"

echo ""
echo "✓ OpenClaw containers stopped and removed"
echo ""
echo "To restart: ./start-containers.sh"
