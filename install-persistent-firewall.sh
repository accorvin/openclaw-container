#!/bin/bash
# Install persistent firewall rules for OpenClaw (and update existing litellm rules)
# This combines both litellm and openclaw firewall policies into one persistent setup

set -e

echo "=== Installing Persistent Firewall Service (OpenClaw + LiteLLM) ==="
echo ""

# First, apply the current policies to ensure they're active
echo "[1/5] Applying current network policies..."
podman machine ssh podman-machine-default < "$(dirname "$0")/setup-firewall-policies.sh" > /dev/null 2>&1

# Also apply litellm policies
if [ -f "/Users/acorvin/dev/litellm/apply-network-policies.sh" ]; then
    podman machine ssh podman-machine-default < "/Users/acorvin/dev/litellm/apply-network-policies.sh" > /dev/null 2>&1
fi

# Create the restore script inside the VM
echo "[2/5] Creating firewall restore script in VM..."
podman machine ssh podman-machine-default "sudo tee /etc/podman-firewall-rules-restore.sh > /dev/null" <<'EOF'
#!/bin/bash
# Restore all podman network security policies
# This runs on boot via systemd

set -e

IPTABLES_RULES_FILE="/etc/podman-firewall-rules.v4"

if [ ! -f "$IPTABLES_RULES_FILE" ]; then
    echo "ERROR: Firewall rules file not found: $IPTABLES_RULES_FILE"
    exit 1
fi

# Restore iptables rules
/usr/bin/iptables-restore < "$IPTABLES_RULES_FILE"

echo "Podman firewall rules restored successfully"
EOF

# Make script executable
podman machine ssh podman-machine-default "sudo chmod +x /etc/podman-firewall-rules-restore.sh"

# Save current iptables rules (includes both litellm and openclaw)
echo "[3/5] Saving current iptables rules..."
podman machine ssh podman-machine-default "sudo iptables-save > /tmp/podman-firewall-rules.v4"
podman machine ssh podman-machine-default "sudo mv /tmp/podman-firewall-rules.v4 /etc/podman-firewall-rules.v4"

# Create/update systemd service
echo "[4/5] Creating systemd service..."
podman machine ssh podman-machine-default "sudo tee /etc/systemd/system/podman-firewall.service > /dev/null" <<'EOF'
[Unit]
Description=Podman Network Security Firewall Rules (LiteLLM + OpenClaw)
After=network-pre.target local-fs.target
Before=network.target podman.service
DefaultDependencies=no

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'if [ -f /etc/podman-firewall-rules.v4 ]; then /usr/bin/iptables-restore < /etc/podman-firewall-rules.v4 && echo "Podman firewall rules restored"; else echo "Rules file not found"; exit 1; fi'
RemainAfterExit=yes
StandardOutput=journal

[Install]
WantedBy=multi-user.target
EOF

# Enable and start the service
echo "[5/5] Enabling systemd service..."
podman machine ssh podman-machine-default "sudo systemctl daemon-reload"
podman machine ssh podman-machine-default "sudo systemctl enable podman-firewall.service"
podman machine ssh podman-machine-default "sudo systemctl restart podman-firewall.service"

echo ""
echo "=== Installation Complete! ==="
echo ""
echo "Firewall rules will now persist across reboots automatically."
echo ""
echo "Policies included:"
echo "  - LiteLLM: Google Cloud/Vertex AI only"
echo "  - OpenClaw: Telegram, Brave, Jira, Google APIs"
echo "  - Internal Services: No internet access"
echo ""
echo "Verify installation:"
echo "  podman machine ssh 'sudo systemctl status podman-firewall.service'"
echo ""
echo "View saved rules:"
echo "  podman machine ssh 'sudo cat /etc/podman-firewall-rules.v4'"
echo ""
echo "Update rules (after making changes):"
echo "  Run this script again to save new rules"
