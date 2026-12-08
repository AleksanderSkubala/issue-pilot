#!/bin/sh
# issue-pilot installer. Idempotent: safe to re-run after `git pull`.
# Usage: ./install.sh [--chat-id <telegram user id>] [--name <your name>]
set -eu
REPO="$(cd "$(dirname "$0")" && pwd)"
CONF="$HOME/.config/issue-pilot"
STATE="$HOME/.local/state/issue-pilot"
HERMES="${HERMES_HOME:-$HOME/.hermes}"
CHAT_ID=""; NAME=""
while [ $# -gt 0 ]; do
  case "$1" in
    --chat-id) CHAT_ID="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
say() { printf '  > %s\n' "$1"; }
warn() { printf '  ! %s\n' "$1"; }

for bin in python3 git gh herdr hermes systemctl; do
  command -v "$bin" >/dev/null 2>&1 || warn "missing dependency: $bin (see README)"
done
python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' || { warn "python >= 3.11 required"; exit 1; }

# 1. CLI (symlink, so `git pull` updates it)
mkdir -p "$HOME/.local/bin" "$CONF" "$STATE/briefs"
ln -sf "$REPO/bin/issue-pilot" "$HOME/.local/bin/issue-pilot"
chmod +x "$REPO/bin/issue-pilot"
say "linked ~/.local/bin/issue-pilot -> $REPO/bin/issue-pilot"

# 2. Config (never overwrites your edits)
for f in settings.toml projects.toml agent-brief.md; do
  if [ ! -e "$CONF/$f" ]; then cp "$REPO/templates/$f" "$CONF/$f"; say "created $CONF/$f"; fi
done
[ -n "$CHAT_ID" ] && sed -i "s|^notify = .*|notify = \"telegram:$CHAT_ID\"|" "$CONF/settings.toml" && say "notify -> telegram:$CHAT_ID"
[ -n "$NAME" ] && sed -i "s|^user_name = .*|user_name = \"$NAME\"|" "$CONF/settings.toml" && say "user_name -> $NAME"
grep -q 'CHANGE_ME' "$CONF/settings.toml" && warn "set notify in $CONF/settings.toml (or re-run with --chat-id)"

# 3. Hermes: routing instructions for the Telegram bot + allowlist + herdr integration
if [ -d "$HERMES" ]; then
  if ! grep -q 'issue-pilot routing' "$HERMES/SOUL.md" 2>/dev/null; then
    cat "$REPO/templates/hermes-soul.md" >> "$HERMES/SOUL.md"; say "added routing instructions to $HERMES/SOUL.md"
  fi
  if ! grep -q '^command_allowlist:' "$HERMES/config.yaml" 2>/dev/null; then
    printf '\n# issue-pilot: let the Telegram bot route answers without an approval prompt\ncommand_allowlist:\n  - "issue-pilot reply *"\n  - "issue-pilot status"\n' >> "$HERMES/config.yaml"
    say "added issue-pilot to Hermes command_allowlist"
  elif ! grep -q 'issue-pilot reply' "$HERMES/config.yaml"; then
    warn "Hermes already has a command_allowlist; add \"issue-pilot reply *\" and \"issue-pilot status\" to it"
  fi
  command -v herdr >/dev/null 2>&1 && herdr integration install hermes >/dev/null 2>&1 && say "herdr hermes integration installed"
else
  warn "no Hermes home at $HERMES — install Hermes and set up its Telegram gateway first"
fi

# 4. Timer
mkdir -p "$HOME/.config/systemd/user"
cp "$REPO/systemd/issue-pilot.service" "$REPO/systemd/issue-pilot.timer" "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now issue-pilot.timer >/dev/null 2>&1 && say "issue-pilot.timer enabled (every 2 min)"
command -v loginctl >/dev/null 2>&1 && loginctl enable-linger "$USER" 2>/dev/null || true
command -v hermes >/dev/null 2>&1 && hermes gateway restart >/dev/null 2>&1 && say "Hermes gateway restarted"

echo
echo "Done. Next: put LINEAR_API_KEY in $HERMES/.env, then: issue-pilot add --repo owner/name --base main --team ENG"
