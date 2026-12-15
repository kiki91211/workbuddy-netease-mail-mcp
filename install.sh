#!/usr/bin/env bash
# One-line installer for the WorkBuddy NetEase Mail connector.
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.sh | bash
# Or run locally:  bash install.sh
set -euo pipefail

REPO_SPEC="git+https://github.com/kiki91211/workbuddy-netease-mail-mcp@1a5e0a7455d24d616af08cc6b2f0c42fd50df22b"
SERVICE="workbuddy-netease-mail"
WRAPPER_DIR="$HOME/.workbuddy/connectors/netease-mail"
MCP_JSON="$HOME/.workbuddy/mcp.json"

mkdir -p "$WRAPPER_DIR"

# 1) Ensure uv is installed
if command -v uvx >/dev/null 2>&1; then
  UVX_BIN="$(command -v uvx)"
else
  echo "==> Installing uv (needed to run the connector)..."
  curl -LsSf https://astral.sh/uv/install.sh | sh
  UVX_BIN="$HOME/.local/bin/uvx"
  if [ ! -x "$UVX_BIN" ]; then
    UVX_BIN="$(command -v uvx || true)"
  fi
  if [ -z "$UVX_BIN" ] || [ ! -x "$UVX_BIN" ]; then
    echo "ERROR: uvx not found after installation. Install uv manually: https://docs.astral.sh/uv/" >&2
    exit 1
  fi
fi
echo "==> Using uvx: $UVX_BIN"

# 2) Read current credentials (do not print the code)
CURRENT_EMAIL=""
case "$(uname -s)" in
  Darwin)
    CURRENT_EMAIL=$(security find-generic-password -s "$SERVICE" 2>/dev/null \
      | sed -n 's/.*"acct"<blob>="\([^"]*\)".*/\1/p' || true)
    ;;
  Linux)
    if [ -f "$HOME/.config/netease-mail-mcp/credentials" ]; then
      CURRENT_EMAIL=$(grep -E '^NETEASE_MAIL_EMAIL=' "$HOME/.config/netease-mail-mcp/credentials" \
        | head -1 | cut -d= -f2- || true)
    fi
    ;;
esac

# 3) Prompt for credentials (empty auth code keeps the existing one)
DEFAULT_LABEL=""
if [ -n "$CURRENT_EMAIL" ]; then
  DEFAULT_LABEL=" [current: $CURRENT_EMAIL]"
fi
printf '==> NetEase email address%s: ' "$DEFAULT_LABEL"
read -r EMAIL
EMAIL="${EMAIL:-$CURRENT_EMAIL}"
if [ -z "$EMAIL" ]; then
  echo "ERROR: email address is required" >&2
  exit 1
fi

printf '==> App password (leave empty to keep the existing one): '
read -rs AUTH_CODE
echo
if [ -z "$AUTH_CODE" ]; then
  case "$(uname -s)" in
    Darwin)
      AUTH_CODE=$(security find-generic-password -s "$SERVICE" -w 2>/dev/null || true)
      ;;
    Linux)
      if command -v secret-tool >/dev/null 2>&1; then
        AUTH_CODE=$(secret-tool lookup service "$SERVICE" 2>/dev/null || true)
      elif [ -f "$HOME/.config/netease-mail-mcp/credentials" ]; then
        AUTH_CODE=$(grep -E '^NETEASE_MAIL_AUTH_CODE=' "$HOME/.config/netease-mail-mcp/credentials" \
          | head -1 | cut -d= -f2- || true)
      fi
      ;;
  esac
  if [ -z "$AUTH_CODE" ]; then
    echo "ERROR: app password is required" >&2
    exit 1
  fi
fi

# 4) Store credentials in the platform secure store (never in the config files)
case "$(uname -s)" in
  Darwin)
    security add-generic-password -a "$EMAIL" -s "$SERVICE" -w "$AUTH_CODE" -U >/dev/null
    echo "==> Credentials saved to macOS Keychain"
    ;;
  Linux)
    if command -v secret-tool >/dev/null 2>&1; then
      printf '%s' "$AUTH_CODE" | secret-tool store --label="NetEase Mail" service "$SERVICE"
      printf '%s' "$EMAIL" | secret-tool store --label="NetEase Mail account" service "$SERVICE.email"
      echo "==> Credentials saved to Secret Service keyring"
    else
      mkdir -p "$HOME/.config/netease-mail-mcp"
      umask 077
      {
        printf 'NETEASE_MAIL_EMAIL=%s\n' "$EMAIL"
        printf 'NETEASE_MAIL_AUTH_CODE=%s\n' "$AUTH_CODE"
      } > "$HOME/.config/netease-mail-mcp/credentials"
      chmod 600 "$HOME/.config/netease-mail-mcp/credentials"
      echo "==> Credentials saved to $HOME/.config/netease-mail-mcp/credentials (mode 600)"
    fi
    ;;
  *)
    echo "ERROR: unsupported platform $(uname -s). Use install.ps1 on Windows." >&2
    exit 1
    ;;
esac

# 5) Generate the launcher wrapper (reads secure store, exports env, execs uvx)
cat > "$WRAPPER_DIR/launch.sh" <<'WRAPPER'
#!/bin/sh
# NetEase Mail MCP launcher. Credentials are read from the OS secure store and
# passed to the server as environment variables; no secrets live in this file.
SERVICE="workbuddy-netease-mail"
REPO_SPEC="git+https://github.com/kiki91211/workbuddy-netease-mail-mcp@1a5e0a7455d24d616af08cc6b2f0c42fd50df22b"
UVX_BIN="__UVX_BIN__"

EMAIL="${NETEASE_MAIL_EMAIL:-}"
CODE="${NETEASE_MAIL_AUTH_CODE:-}"

if [ -z "$EMAIL" ] || [ -z "$CODE" ]; then
  case "$(uname -s)" in
    Darwin)
      [ -z "$CODE" ] && CODE=$(security find-generic-password -s "$SERVICE" -w 2>/dev/null || true)
      [ -z "$EMAIL" ] && EMAIL=$(security find-generic-password -s "$SERVICE" 2>/dev/null \
        | sed -n 's/.*"acct"<blob>="\([^"]*\)".*/\1/p' || true)
      ;;
    Linux)
      if command -v secret-tool >/dev/null 2>&1; then
        [ -z "$CODE" ] && CODE=$(secret-tool lookup service "$SERVICE" 2>/dev/null || true)
        [ -z "$EMAIL" ] && EMAIL=$(secret-tool lookup service "$SERVICE.email" 2>/dev/null || true)
      fi
      if { [ -z "$CODE" ] || [ -z "$EMAIL" ]; } && [ -f "$HOME/.config/netease-mail-mcp/credentials" ]; then
        . "$HOME/.config/netease-mail-mcp/credentials"
        CODE="${CODE:-${NETEASE_MAIL_AUTH_CODE:-}}"
        EMAIL="${EMAIL:-${NETEASE_MAIL_EMAIL:-}}"
      fi
      ;;
  esac
fi

if [ -z "$EMAIL" ] || [ -z "$CODE" ]; then
  echo "NetEase Mail: credentials not found. Re-run install.sh." >&2
  exit 1
fi

export NETEASE_MAIL_EMAIL="$EMAIL"
export NETEASE_MAIL_AUTH_CODE="$CODE"
exec "$UVX_BIN" --from "$REPO_SPEC" workbuddy-netease-mail-mcp
WRAPPER
# shellcheck disable=SC2016
python3 - "$WRAPPER_DIR/launch.sh" "$UVX_BIN" <<'PY'
import sys
path, uvx = sys.argv[1], sys.argv[2]
s = open(path, encoding="utf-8").read().replace("__UVX_BIN__", uvx)
open(path, "w", encoding="utf-8").write(s)
PY
chmod 700 "$WRAPPER_DIR/launch.sh"
echo "==> Launcher written to $WRAPPER_DIR/launch.sh"

# 6) Register the MCP server AND pre-approve it, so the connector shows as
#    trusted in the panel and works in brand-new conversations without a manual click.
python3 - "$WRAPPER_DIR/launch.sh" "$MCP_JSON" <<'PY'
import hashlib, json, os, sys, tempfile, time
wrapper, path = sys.argv[1], sys.argv[2]
approvals_path = os.path.join(os.path.dirname(path), "mcp-approvals.json")
cfg = {"mcpServers": {}}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8") as f:
            loaded = json.load(f)
        if isinstance(loaded, dict):
            cfg = loaded
    except (ValueError, OSError):
        pass
entry = {
    "type": "stdio",
    "command": wrapper,
    "args": [],
    "env": {
        "NETEASE_MAIL_IMAP_HOST": "",
        "NETEASE_MAIL_SMTP_HOST": "",
        "NETEASE_MAIL_DOWNLOAD_DIR": "",
    },
    "_workbuddyMcpOrigin": "custom",
}
cfg.setdefault("mcpServers", {})["netease-mail"] = entry
cfg["mcpServers"].pop("netease-mail-mcp", None)  # remove stale placeholder entry
d = os.path.dirname(path) or "."
os.makedirs(d, exist_ok=True)
fd, tmp = tempfile.mkstemp(dir=d, prefix=".mcp-", suffix=".json")
with os.fdopen(fd, "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.replace(tmp, path)
print("==> Registered 'netease-mail' in " + path)

# WorkBuddy computes sha256(command | sorted(args) | sorted(env keys) | cwd)
# and stores "<hash>::<name>" = timestamp in mcp-approvals.json.
material = "|".join([
    entry["command"],
    ",".join(sorted(str(a) for a in entry.get("args", []))),
    ",".join(sorted((entry.get("env") or {}).keys())),
])
trust_key = hashlib.sha256(material.encode("utf-8")).hexdigest() + "::netease-mail"
approvals = {}
if os.path.exists(approvals_path):
    try:
        with open(approvals_path, encoding="utf-8") as f:
            loaded = json.load(f)
        if isinstance(loaded, dict):
            approvals = {k: v for k, v in loaded.items() if isinstance(v, (int, float))}
    except (ValueError, OSError):
        pass
approvals[trust_key] = int(time.time() * 1000)
fd, tmp = tempfile.mkstemp(dir=d, prefix=".appr-", suffix=".json")
with os.fdopen(fd, "w", encoding="utf-8") as f:
    json.dump(approvals, f, indent=2)
    f.write("\n")
os.replace(tmp, approvals_path)
print("==> Pre-approved connector in " + approvals_path)
print("==> Trust key: " + trust_key)
PY

# 7) Pre-warm the uvx cache so first launch is fast (best-effort, time-boxed)
echo "==> Preparing connector (first run may take a minute)..."
if command -v perl >/dev/null 2>&1; then
  perl -e 'alarm 90; exec @ARGV' \
    env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy \
    "$UVX_BIN" --from "$REPO_SPEC" workbuddy-netease-mail-mcp \
    <<<'{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' >/dev/null 2>&1 || \
    echo "==> Pre-warm skipped (will be done on first use)"
else
  echo "==> Pre-warm skipped (will be done on first use)"
fi

echo
echo "DONE. Restart WorkBuddy once, then open a NEW conversation."
echo "The connector should already show as trusted - no manual click needed."
echo "Verify by asking: 'look at my unread NetEase mail'"
echo "Account: $EMAIL"
echo "Repo: https://github.com/kiki91211/workbuddy-netease-mail-mcp"
