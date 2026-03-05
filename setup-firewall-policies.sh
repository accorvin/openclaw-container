#!/bin/bash
# Apply firewall policies for OpenClaw network security zones
# Run this inside the podman machine

set -e

CHAIN_PREFIX="PODMAN_ZONE"

# Network definitions
OPENCLAW_EXTERNAL_SUBNET="10.92.0.0/24"
INTERNAL_SERVICES_SUBNET="10.93.0.0/24"

# Telegram IP ranges
TELEGRAM_RANGES=(
    "149.154.160.0/20"
    "91.108.4.0/22"
)

# Google Cloud IP ranges (for Google APIs)
GOOGLE_RANGES=(
    "8.8.8.8/32"          # Google DNS
    "8.8.4.4/32"          # Google DNS
    "34.64.0.0/10"        # Google Cloud
    "35.184.0.0/13"       # Google Cloud
    "35.192.0.0/12"       # Google Cloud
    "35.208.0.0/12"       # Google Cloud
    "142.250.0.0/15"      # Google services
    "172.217.0.0/16"      # Google services
    "216.58.192.0/19"     # Google services
    "108.177.0.0/17"      # Google
    "172.253.0.0/16"      # Google
)

# Red Hat IP ranges (for Jira)
# Note: issues.redhat.com resolves to these
REDHAT_RANGES=(
    "52.200.0.0/13"       # AWS us-east-1 (Red Hat uses AWS)
    "54.144.0.0/12"       # AWS us-east-1
)

# Brave Search API (api.search.brave.com)
# Note: This uses Cloudflare, broad range
BRAVE_RANGES=(
    "104.16.0.0/12"       # Cloudflare
    "172.64.0.0/13"       # Cloudflare
)

# GitHub IP ranges (for GitHub CLI and git operations)
# Source: https://api.github.com/meta
GITHUB_RANGES=(
    "140.82.112.0/20"     # GitHub main
    "143.55.64.0/20"      # GitHub services
    "185.199.108.0/22"    # GitHub Pages/CDN
    "192.30.252.0/22"     # GitHub API
    "20.200.245.0/24"     # GitHub (Azure)
    "20.205.243.0/24"     # GitHub (Azure)
    "20.27.177.0/24"      # GitHub (Azure)
    "20.87.245.0/24"      # GitHub (Azure)
)

echo "=== Applying OpenClaw Network Policies ==="
echo ""

# === OpenClaw External Network ===
OPENCLAW_CHAIN="${CHAIN_PREFIX}_OPENCLAW"
echo "[1/2] Setting up openclaw-external network policy..."

# Create or flush chain
sudo iptables -N $OPENCLAW_CHAIN 2>/dev/null || sudo iptables -F $OPENCLAW_CHAIN

# Allow DNS
sudo iptables -A $OPENCLAW_CHAIN -p udp --dport 53 -j ACCEPT
sudo iptables -A $OPENCLAW_CHAIN -p tcp --dport 53 -j ACCEPT

# Allow established connections
sudo iptables -A $OPENCLAW_CHAIN -m state --state ESTABLISHED,RELATED -j ACCEPT

# Allow HTTPS to Telegram
for range in "${TELEGRAM_RANGES[@]}"; do
    sudo iptables -A $OPENCLAW_CHAIN -d "$range" -p tcp --dport 443 -j ACCEPT
done

# Allow HTTPS to Google
for range in "${GOOGLE_RANGES[@]}"; do
    sudo iptables -A $OPENCLAW_CHAIN -d "$range" -p tcp --dport 443 -j ACCEPT
done

# Allow HTTPS to Red Hat/Jira
for range in "${REDHAT_RANGES[@]}"; do
    sudo iptables -A $OPENCLAW_CHAIN -d "$range" -p tcp --dport 443 -j ACCEPT
done

# Allow HTTPS to Brave
for range in "${BRAVE_RANGES[@]}"; do
    sudo iptables -A $OPENCLAW_CHAIN -d "$range" -p tcp --dport 443 -j ACCEPT
done

# Allow HTTPS to GitHub
for range in "${GITHUB_RANGES[@]}"; do
    sudo iptables -A $OPENCLAW_CHAIN -d "$range" -p tcp --dport 443 -j ACCEPT
done

# Log and drop everything else
sudo iptables -A $OPENCLAW_CHAIN -j LOG --log-prefix "openclaw-blocked: " --log-level 4
sudo iptables -A $OPENCLAW_CHAIN -j DROP

# Apply to openclaw-external subnet
sudo iptables -D FORWARD -s $OPENCLAW_EXTERNAL_SUBNET -j $OPENCLAW_CHAIN 2>/dev/null || true
sudo iptables -I FORWARD -s $OPENCLAW_EXTERNAL_SUBNET -j $OPENCLAW_CHAIN

echo "  ✓ OpenClaw external network ($OPENCLAW_EXTERNAL_SUBNET) restricted"

# === Internal Services Network ===
INTERNAL_CHAIN="${CHAIN_PREFIX}_INTERNAL_SVC"
echo "[2/2] Setting up internal-services network policy..."

# Create or flush chain
sudo iptables -N $INTERNAL_CHAIN 2>/dev/null || sudo iptables -F $INTERNAL_CHAIN

# Allow traffic within the internal-services subnet
sudo iptables -A $INTERNAL_CHAIN -d 10.93.0.0/24 -j ACCEPT

# Allow established connections
sudo iptables -A $INTERNAL_CHAIN -m state --state ESTABLISHED,RELATED -j ACCEPT

# Log and drop everything else (no internet from this network)
sudo iptables -A $INTERNAL_CHAIN -j LOG --log-prefix "internal-svc-blocked: " --log-level 4
sudo iptables -A $INTERNAL_CHAIN -j DROP

# Apply to internal-services subnet
sudo iptables -D FORWARD -s $INTERNAL_SERVICES_SUBNET -j $INTERNAL_CHAIN 2>/dev/null || true
sudo iptables -I FORWARD -s $INTERNAL_SERVICES_SUBNET -j $INTERNAL_CHAIN

echo "  ✓ Internal services network ($INTERNAL_SERVICES_SUBNET) blocked from internet"

echo ""
echo "=== Policy Summary ==="
echo "openclaw-external:  Telegram, Brave, Jira, GitHub, Google APIs only"
echo "internal-services:  Container-to-container only, no internet"
echo ""
echo "View blocked traffic:"
echo "  sudo journalctl -k | grep 'blocked:'"
