#!/bin/sh
# issue-pilot installer. Idempotent: safe to re-run after `git pull`.
# Usage: ./install.sh [--chat-id <telegram user id>] [--name <your name>] [--refresh-brief]
set -eu
REPO="$(cd "$(dirname "$0")" && pwd)"
CONF="$HOME/.config/issue-pilot"
STATE="$HOME/.local/state/issue-pilot"
HERMES="${HERMES_HOME:-$HOME/.hermes}"
CHAT_ID=""; NAME=""; REFRESH=0
while [ $# -gt 0 ]; do
  case "$1" in
    --chat-id) CHAT_ID="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --refresh-brief) REFRESH=1; shift ;;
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

# 2. Config (never overwrites your edits, except the briefs with --refresh-brief, which keeps backups)
if [ "$REFRESH" = 1 ]; then
  for f in agent-brief.md review-brief.md; do
    [ -e "$CONF/$f" ] || continue
    cp "$CONF/$f" "$CONF/$f.bak-$(date +%Y%m%d%H%M%S)"; rm "$CONF/$f"; say "refreshing $f (backup kept)"
  done
fi
for f in settings.toml projects.toml agent-brief.md review-brief.md; do
  if [ ! -e "$CONF/$f" ]; then cp "$REPO/templates/$f" "$CONF/$f"; say "created $CONF/$f"; fi
done
[ -n "$CHAT_ID" ] && sed -i "s|^notify = .*|notify = \"telegram:$CHAT_ID\"|" "$CONF/settings.toml" && say "notify -> telegram:$CHAT_ID"
[ -n "$NAME" ] && sed -i "s|^user_name = .*|user_name = \"$NAME\"|" "$CONF/settings.toml" && say "user_name -> $NAME"
grep -q 'CHANGE_ME' "$CONF/settings.toml" && warn "set notify in $CONF/settings.toml (or re-run with --chat-id)"

# 3. Hermes: routing instructions for the Telegram bot + allowlist + herdr integration
if [ -d "$HERMES" ]; then
  # routing instructions: replace the marked section (or an old unmarked one at the end), else append
  SOUL="$HERMES/SOUL.md"; touch "$SOUL"
  if grep -q 'issue-pilot:start' "$SOUL"; then
    sed -i '/<!-- issue-pilot:start -->/,/<!-- issue-pilot:end -->/d' "$SOUL"
  elif grep -q '^## issue-pilot routing' "$SOUL"; then
    sed -i '/^## issue-pilot routing/,$d' "$SOUL"
  fi
  [ -n "$(tail -n1 "$SOUL")" ] && printf '\n' >> "$SOUL"; cat "$REPO/templates/hermes-soul.md" >> "$SOUL"
  say "updated issue-pilot instructions in $SOUL"
  # allowlist: commands the Telegram bot may run without an approval prompt
  CFG="$HERMES/config.yaml"
  if ! grep -q '^command_allowlist:' "$CFG" 2>/dev/null; then
    printf '\ncommand_allowlist:\n' >> "$CFG"
  fi
  for entry in "issue-pilot reply *" "issue-pilot status" "issue-pilot peek *"; do
    if ! grep -qF "\"$entry\"" "$CFG"; then
      sed -i "/^command_allowlist:/a\\  - \"$entry\"" "$CFG"; say "allowlisted in Hermes: $entry"
    fi
  done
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
