#!/bin/bash
# Setup networks for OpenClaw containerization

set -e

echo "=== Setting up OpenClaw Container Networks ==="
echo ""

# Create openclaw-external network
echo "[1/2] Creating openclaw-external network..."
podman network create \
  --subnet=10.92.0.0/24 \
  --gateway=10.92.0.1 \
  openclaw-external 2>/dev/null && echo "  ✓ Created openclaw-external network" || echo "  ! openclaw-external network already exists"

# Create internal-services network
echo "[2/2] Creating internal-services network..."
podman network create \
  --subnet=10.93.0.0/24 \
  --gateway=10.93.0.1 \
  internal-services 2>/dev/null && echo "  ✓ Created internal-services network" || echo "  ! internal-services network already exists"

echo ""
echo "Network zones created:"
echo "  openclaw-external (10.92.0.0/24)  - Telegram, Brave, Jira, Google APIs"
echo "  internal-services (10.93.0.0/24)  - Container-to-container only"
echo ""
echo "Next: Run setup-firewall-policies.sh to apply network restrictions"
