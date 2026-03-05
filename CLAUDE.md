# CLAUDE.md - OpenClaw Container Deployment

This document provides context for AI assistants working in this repository.

---

## Project Overview

**Purpose**: Containerized deployment of OpenClaw using Podman with network security and audio transcription.

**Platform**: macOS with Podman (rootless containers via libkrun VM)

**Key Components**:
- `openclaw-gateway` - Main OpenClaw service with CLI tools
- `whisper-service` - Audio transcription service (whisper.cpp)
- Network isolation with iptables firewall
- Persistent data mounts from `~/.openclaw/`

---

## Architecture

### Container Structure

```
┌─────────────────────────────────────────────────────┐
│  Host (macOS)                                       │
│                                                     │
│  ┌──────────────────────────────────────────────┐  │
│  │ Podman VM (Fedora CoreOS)                    │  │
│  │                                               │  │
│  │  ┌──────────────┐    ┌──────────────┐       │  │
│  │  │ openclaw-    │    │ whisper-     │       │  │
│  │  │ gateway      │───▶│ service      │       │  │
│  │  │              │    │              │       │  │
│  │  │ - OpenClaw   │    │ - whisper.cpp│       │  │
│  │  │ - CLI tools  │    │ - HTTP API   │       │  │
│  │  │ - whisper    │    │ - ffmpeg     │       │  │
│  │  │   wrapper    │    │              │       │  │
│  │  └──────────────┘    └──────────────┘       │  │
│  │         │                                    │  │
│  │         ▼                                    │  │
│  │  ┌──────────────┐                           │  │
│  │  │ litellm-     │                           │  │
│  │  │ proxy        │                           │  │
│  │  │ (external)   │                           │  │
│  │  └──────────────┘                           │  │
│  └──────────────────────────────────────────────┘  │
│         │                                          │
│         ▼                                          │
│  ~/.openclaw/ (persistent data)                   │
└─────────────────────────────────────────────────────┘
```

### Networks

1. **openclaw-external** (10.92.0.0/24)
   - openclaw-gateway primary network
   - Restricted internet access via iptables
   - Port 18789 exposed to host (127.0.0.1:18789)

2. **internal-services** (10.93.0.0/24)
   - openclaw-gateway ↔ whisper-service communication
   - openclaw-gateway ↔ litellm-proxy communication
   - No external internet access

3. **google-vertex** (10.89.0.0/24)
   - litellm-proxy ↔ Google Vertex AI only
   - Whitelisted Google IP ranges

### Firewall Policies

Located in: `setup-firewall-policies.sh`

**Allowed from openclaw-external**:
- HTTPS to GitHub (for gh CLI, git)
- HTTPS to Red Hat/Jira (issues.redhat.com)
- HTTPS to Google Vertex AI (via separate network)
- DNS queries
- Internal container communication

**Blocked**:
- Port 22 (SSH) - no SSH keys mounted
- All other outbound traffic

---

## Important Files

### Container Definitions
- **openclaw.Containerfile** - Main OpenClaw container
  - Base: node:22-bookworm-slim
  - Includes: gh, gcloud, jira, yq, trash-cli
  - CMD: `openclaw gateway --bind lan` (binds to 0.0.0.0 for container access)

- **whisper.Containerfile** - Whisper transcription service
  - Base: python:3.11-slim
  - Includes: whisper.cpp, ffmpeg
  - Exposes: HTTP API on port 8080

- **whisper-wrapper.sh** - CLI wrapper for whisper
  - Intercepts whisper CLI calls
  - Proxies to whisper-service HTTP API
  - Returns plain text transcription

### Deployment Scripts
- **build-images.sh** - Builds both container images
- **start-containers.sh** - Starts all containers (main deployment script)
- **stop-containers.sh** - Stops and removes containers
- **setup-networks.sh** - Creates podman networks (run once)
- **setup-firewall-policies.sh** - Configures iptables rules
- **install-persistent-firewall.sh** - Makes firewall persistent via systemd

---

## Volume Mounts Strategy

### Simplified Mount Structure
Base mount + read-only overlays:

```bash
# Base: entire data directory (read-write)
-v ~/.openclaw:/app/openclaw-data:rw,z

# Overlays: protected files (read-only)
-v ~/.openclaw/openclaw.json:/app/openclaw-data/openclaw.json:ro,z
-v ~/.openclaw/credentials:/app/openclaw-data/credentials:ro,z
-v ~/.openclaw/exec-approvals.json:/app/openclaw-data/exec-approvals.json:ro,z
```

### SELinux Labels
**Critical**: All mounts use `:z` flag for SELinux relabeling
- Without `:z`: Files appear as `nobody:nogroup` with `nfs_t` context → permission denied
- With `:z`: Files get `container_file_t` context → accessible

### Credential Mounts
OAuth tokens (read-write for auto-refresh):
- `~/.config/gh` → `/root/.config/gh:rw`
- `~/.config/gcloud` → `/root/.config/gcloud:rw`

Static credentials (read-only):
- `~/.gitconfig` → `/root/.gitconfig:ro`
- `~/.config/jira` → `/root/.config/jira:ro`
- `~/.config/notion` → `/root/.config/notion:ro`
- `~/.config/todoist` → `/root/.config/todoist:ro`

---

## Environment Variables

### Required
- **LITELLM_API_KEY** - API key for LiteLLM proxy (set on host)

### Container Environment
Set in `start-containers.sh`:
- **TZ=America/New_York** - Timezone for both containers

---

## Common Tasks

### Build and Deploy
```bash
./build-images.sh              # Build both images
./setup-networks.sh            # First time only
./start-containers.sh          # Start all containers
```

### Stop and Clean Up
```bash
./stop-containers.sh           # Stop and remove containers
```

### View Logs
```bash
podman logs openclaw-gateway
podman logs whisper-service
podman logs openclaw-gateway --tail 50 --follow
```

### Restart After Changes
```bash
./stop-containers.sh
./build-images.sh              # If Containerfile changed
./start-containers.sh
```

### Verify Setup
```bash
# Check containers running
podman ps

# Check networks
podman network ls

# Check mounts
podman inspect openclaw-gateway | jq '.[].Mounts'

# Test whisper service
podman exec openclaw-gateway curl -s http://whisper-service:8080/health

# Check timezone
podman exec openclaw-gateway date
```

---

## Important Conventions

### Container User
- Containers run as **root** (UID 0) inside container
- Podman rootless provides security isolation at VM level
- Files created by container appear as UID 0 in podman VM

### Path Mapping
- **Host**: `~/.openclaw/workspace`
- **Container**: `/app/openclaw-data/workspace`
- **Config**: Must use container path in `openclaw.json`

### Network Binding
- Gateway binds to `0.0.0.0` inside container (via `--bind lan`)
- Port forwarding: `127.0.0.1:18789:18789` (localhost only on host)
- Accessible from host at: `http://localhost:18789`

### Whisper Integration
- OpenClaw calls: `whisper -f /tmp/audio.ogg`
- Wrapper intercepts and calls: `http://whisper-service:8080/transcribe`
- Whisper service uses ffmpeg to convert audio formats

---

## Security Considerations

### What's Protected
✅ No secrets in repository (all use env vars or mounts)
✅ Config files mounted read-only (openclaw.json, credentials, exec-approvals.json)
✅ Network isolation via separate networks
✅ Firewall restricts outbound traffic
✅ No SSH keys mounted (port 22 blocked anyway)
✅ OAuth tokens writable for refresh, but isolated to container

### What's Exposed
⚠️ Port 18789 exposed to localhost (127.0.0.1) - required for desktop app
⚠️ Credentials mounted into container (necessary for functionality)
⚠️ Container runs as root (standard for rootless podman)

### .gitignore Protection
Excludes:
- `*.old`, `*.bak` - Backup files
- `.env`, `secrets/` - Environment/secret files
- `archive-docs/` - Historical documentation
- `.DS_Store`, IDE files

---

## Troubleshooting

### Gateway Unreachable
1. Check gateway bind mode: Should be `--bind lan` in Containerfile
2. Check port forwarding: `podman port openclaw-gateway`
3. Check logs: `podman logs openclaw-gateway`

### Permission Denied Errors
1. Check SELinux labels: All mounts should have `:z` flag
2. Verify in container: `podman exec openclaw-gateway ls -laZ /app/openclaw-data/`
3. Check ownership: Files should be accessible as root in container

### Whisper Not Working
1. Check whisper-service running: `podman ps | grep whisper`
2. Test health endpoint: `podman exec openclaw-gateway curl http://whisper-service:8080/health`
3. Check wrapper exists: `podman exec openclaw-gateway which whisper`
4. Check logs: `podman logs whisper-service`

### Network Issues
1. Check firewall rules: `sudo podman machine ssh "sudo iptables -L -n -v"`
2. Verify networks exist: `podman network ls`
3. Check container connectivity: `podman network inspect internal-services`

### OAuth Token Refresh Fails
1. Verify mount is read-write: `podman inspect openclaw-gateway | jq '.[].Mounts[] | select(.Destination | contains("gh"))'`
2. Check permissions in container: `podman exec openclaw-gateway touch /root/.config/gh/test`

---

## What NOT to Do

❌ **Don't** commit secrets to git (API keys, tokens, passwords)
❌ **Don't** use host paths in openclaw.json (use container paths like `/app/openclaw-data/`)
❌ **Don't** remove `:z` flags from volume mounts (causes SELinux permission issues)
❌ **Don't** mount SSH keys (port 22 is blocked, they won't work)
❌ **Don't** bind gateway to loopback inside container (makes it unreachable from host)
❌ **Don't** make OAuth credential mounts read-only (tokens need to refresh)
❌ **Don't** skip the `TZ` environment variable (containers default to UTC)

---

## File Organization

```
openclaw-container/
├── .gitignore                    # Excludes secrets and archives
├── CLAUDE.md                     # This file
├── README.md                     # User documentation
│
├── openclaw.Containerfile        # Main container definition
├── whisper.Containerfile         # Whisper service definition
├── whisper-wrapper.sh            # Whisper CLI wrapper
├── whisper-api.py                # Whisper HTTP API server
│
├── build-images.sh               # Build both images
├── start-containers.sh           # Main deployment script
├── stop-containers.sh            # Stop and cleanup
│
├── setup-networks.sh             # One-time network setup
├── setup-firewall-policies.sh    # Firewall rules
└── install-persistent-firewall.sh # Systemd firewall service
```

---

## Key Decisions & Rationale

### Why Separate Whisper Container?
- Isolation: Keep whisper.cpp separate from main app
- Resource management: Audio processing has different resource needs
- Security: Whisper service has no internet access (internal-services only)

### Why CLI Wrapper for Whisper?
- Compatibility: OpenClaw expects CLI interface
- Clean integration: No changes to OpenClaw code needed
- Transparent: OpenClaw doesn't know it's calling HTTP API

### Why Simplified Volume Mounts?
- Maintainability: Single base mount + overlays instead of 16 individual mounts
- Automatic: New directories in ~/.openclaw automatically available
- Clear intent: Obviously shows which files are protected (read-only overlays)

### Why TZ Environment Variable?
- Simplicity: No file mounting needed
- Portability: Works across podman VM boundary
- DST handling: Automatically handles daylight saving time

### Why Root User in Container?
- Podman rootless: Security isolation at VM level
- Compatibility: Standard for rootless podman
- Simplicity: Avoids UID mapping complexity

---

## Future Considerations

### If Moving to Production
- Consider using `:Z` (private label) instead of `:z` for sensitive mounts
- Set up proper secrets management (Vault, etc.)
- Use specific container image tags instead of `:latest`
- Implement health checks and monitoring
- Set up automated backups of `~/.openclaw/`

### If Adding More Containers
- Follow network isolation pattern (internal-services for inter-container)
- Add firewall rules to appropriate chain (OPENCLAW_CHAIN or INTERNAL_CHAIN)
- Use `:z` flag on all volume mounts
- Set TZ environment variable

### If Changing Networks
- Update IP ranges in `setup-networks.sh`
- Update firewall rules in `setup-firewall-policies.sh`
- Rebuild network: `podman network rm <name>` then `./setup-networks.sh`

---

## Version History

**v1.0** (2026-03-05)
- Initial containerization with openclaw-gateway + whisper-service
- Network security with iptables firewall
- Simplified volume mount structure
- SELinux compatibility with `:z` flags
- Timezone support
- CLI tools integration (gh, gcloud, jira, yq)

---

**Maintained By**: Alex Corvin (@accorvin)
**Repository**: https://github.com/accorvin/openclaw-container
**Last Updated**: 2026-03-05
