## OpenClaw Containerization

Secure, isolated OpenClaw deployment using Podman with network-level security restrictions.

### Architecture

**Three Containers:**
- `openclaw-gateway`: Main OpenClaw service (Node.js)
- `whisper-service`: Audio transcription API (Python + whisper.cpp)
- `litellm-proxy`: Claude API proxy (already deployed)

**Three Networks:**
- `openclaw-external` (10.92.0.0/24): OpenClaw's primary network
  - Allowed: Telegram, Brave API, Red Hat Jira, Google APIs
  - Blocked: Everything else
- `internal-services` (10.93.0.0/24): Container-to-container communication
  - No internet access, only inter-container traffic
- `google-vertex` (10.89.0.0/24): Litellm's existing network
  - Allowed: Google Cloud/Vertex AI only

**Network Topology:**
```
                         Internet
                             |
        ┌────────────────────┴─────────────────────┐
        |                    |                     |
  Telegram APIs      Google APIs            Jira/Brave
        |                    |                     |
        └────────────────────┬─────────────────────┘
                             |
                    ┌────────▼─────────┐
                    │ openclaw-external│
                    │   (10.92.0/24)   │
                    └────────┬─────────┘
                             |
                    ┌────────▼──────────┐
                    │ openclaw-gateway  │
                    │  (dual-homed)     │
                    └────────┬──────────┘
                             |
                    ┌────────▼──────────┐
                    │internal-services  │
                    │   (10.93.0/24)    │
                    └───┬────────────┬──┘
                        |            |
              ┌─────────▼──┐    ┌───▼──────────┐
              │whisper-svc │    │litellm-proxy │
              │(no internet)│    │(dual-homed) │
              └────────────┘    └───┬──────────┘
                                    |
                            ┌───────▼────────┐
                            │  google-vertex │
                            │  (10.89.0/24)  │
                            └───────┬────────┘
                                    |
                            Google Vertex AI
```

### File Structure

```
/Users/acorvin/dev/openclaw-container/
├── README.md                          # This file
├── MIGRATION-GUIDE.md                 # Step-by-step migration instructions
├── openclaw.Containerfile             # OpenClaw gateway image
├── whisper.Containerfile              # Whisper service image
├── whisper-api.py                     # Whisper HTTP API
├── setup-networks.sh                  # Create podman networks
├── setup-firewall-policies.sh         # Apply iptables rules (run in VM)
├── build-images.sh                    # Build container images
├── start-containers.sh                # Start all containers
└── stop-containers.sh                 # Stop all containers
```

### Quick Start

**Prerequisites:**
- litellm-proxy container already running
- podman machine running
- `~/.openclaw/` directory with your config
- `LITELLM_API_KEY` environment variable set

**Setup (one-time):**

```bash
cd /Users/acorvin/dev/openclaw-container

# 1. Create networks
./setup-networks.sh

# 2. Apply firewall policies
podman machine ssh podman-machine-default < setup-firewall-policies.sh

# 3. Update ~/.openclaw/openclaw.json
#    Change litellm baseUrl: "http://litellm-proxy:4000"
#    Change whisper to HTTP: "http://whisper-service:8080/transcribe"
#    See MIGRATION-GUIDE.md for details

# 4. Build images
./build-images.sh

# 5. Stop native OpenClaw
pkill -f openclaw-gateway

# 6. Start containers
export LITELLM_API_KEY="your-key"
./start-containers.sh
```

**Daily Use:**

Containers auto-start with podman machine. No manual intervention needed!

```bash
# Check status
podman ps | grep -E "openclaw|whisper"

# View logs
podman logs openclaw-gateway --tail 50
podman logs whisper-service

# Restart if needed
podman restart openclaw-gateway
```

### Configuration Changes Required

**Before migration**, edit `~/.openclaw/openclaw.json`:

**Change 1: Litellm URL**
```json
"models": {
  "providers": {
    "litellm": {
      "baseUrl": "http://litellm-proxy:4000",  // was: http://localhost:4000
      ...
    }
  }
}
```

**Change 2: Whisper Tool**
```json
"tools": {
  "media": {
    "audio": {
      "enabled": true,
      "models": [
        {
          "type": "http",                                    // was: "cli"
          "url": "http://whisper-service:8080/transcribe",  // new
          "method": "POST"
        }
      ]
    }
  }
}
```

### Security Features

**Network Isolation:**
- ✅ OpenClaw can only reach: Telegram, Brave, Jira, Google APIs
- ✅ Whisper has no internet access (internal-only)
- ✅ Litellm restricted to Google Cloud (existing policy)
- ✅ All unauthorized traffic blocked and logged

**File Mounts:**
- ✅ Config and credentials: read-only
- ✅ Workspace, logs, skills, cron, memories: read-write
- ✅ All data persists on host at `~/.openclaw/`

**Auto-Start:**
- ✅ Containers set to `--restart=always`
- ✅ Podman machine starts on login (existing setup)
- ✅ Containers auto-start with machine

### Deferred Features (Phase 2)

**Browser Tool:**
- Currently disabled in container
- Requires Chrome/Chromium installation (~500MB)
- Will be added in future phase if needed

**Google OAuth Re-auth:**
- Current setup uses existing tokens from `~/.openclaw/identity/`
- Refresh tokens should auto-renew
- If full re-auth needed, will address in Phase 2

### Monitoring

**Check blocked traffic:**
```bash
podman machine ssh "sudo journalctl -k --since '10 minutes ago' | grep openclaw-blocked"
```

**Check container health:**
```bash
curl http://localhost:18789/health                         # OpenClaw gateway
podman exec openclaw-gateway curl http://whisper-service:8080/health
podman exec openclaw-gateway curl http://litellm-proxy:4000/health
```

**View network connections:**
```bash
podman inspect openclaw-gateway | jq '.NetworkSettings.Networks | keys'
# Should show: ["internal-services", "openclaw-external"]
```

### Troubleshooting

See `MIGRATION-GUIDE.md` for detailed troubleshooting steps.

**Quick checks:**
```bash
# Container won't start
podman logs openclaw-gateway

# Can't reach other containers
podman network inspect internal-services

# Port not accessible
lsof -i :18789

# Firewall blocking too much
podman machine ssh "sudo iptables -L PODMAN_ZONE_OPENCLAW -n -v"
```

### Files and Directories

**Container Mounts:**
```
Host                              Container                        Mode
~/.openclaw/openclaw.json    →    /app/openclaw-data/openclaw.json    ro
~/.openclaw/identity/        →    /app/openclaw-data/identity/        ro
~/.openclaw/credentials/     →    /app/openclaw-data/credentials/     ro
~/.openclaw/workspace/       →    /app/openclaw-data/workspace/       rw
~/.openclaw/logs/            →    /app/openclaw-data/logs/            rw
~/.openclaw/agents/          →    /app/openclaw-data/agents/          rw
~/.openclaw/cron/            →    /app/openclaw-data/cron/            rw
~/.openclaw/memory/          →    /app/openclaw-data/memory/          rw
~/.openclaw/subagents/       →    /app/openclaw-data/subagents/       rw
~/.openclaw/telegram/        →    /app/openclaw-data/telegram/        rw
~/.openclaw/scripts/         →    /app/openclaw-data/scripts/         rw
~/.openclaw/settings/        →    /app/openclaw-data/settings/        rw
~/.openclaw/devices/         →    /app/openclaw-data/devices/         rw
~/.openclaw/delivery-queue/  →    /app/openclaw-data/delivery-queue/  rw
~/.openclaw/media/           →    /app/openclaw-data/media/           rw

~/.local/share/whisper-cpp/  →    /app/models/                        ro
```

### Success Criteria

After containerization:
- [ ] Desktop app connects to containerized gateway
- [ ] Telegram messages work
- [ ] Claude models accessible via litellm
- [ ] Audio transcription functional
- [ ] Skills persist and execute
- [ ] Cron jobs run
- [ ] Memories saved and accessible
- [ ] Can create new skills
- [ ] Network isolation verified
- [ ] Auto-starts on reboot

---

**Status**: Ready for migration
**Next Step**: Follow `MIGRATION-GUIDE.md`
