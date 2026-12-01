#!/usr/bin/env bash
# Installs the email-assistant skill into Hermes Agent.
#   ./install.sh            install / upgrade (keeps your config and state)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
SKILL_DST="$HERMES_HOME/skills/productivity/email-assistant"
EA_HOME="${EMAIL_ASSISTANT_HOME:-$HERMES_HOME/email-assistant}"

command -v hermes >/dev/null || echo "⚠️  'hermes' not on PATH — continuing, but make sure Hermes Agent is installed."
python3 -c 'import venv, ensurepip' 2>/dev/null || { echo "❌ python3-venv missing: sudo apt install -y python3-venv"; exit 1; }

echo "→ Installing skill to $SKILL_DST"
mkdir -p "$SKILL_DST"
cp -r "$HERE/skills/email-assistant/." "$SKILL_DST/"
chmod +x "$SKILL_DST/scripts/mail" "$SKILL_DST/scripts/cal"

echo "→ Installing cron precheck to $HERMES_HOME/scripts/email-watch.sh"
mkdir -p "$HERMES_HOME/scripts"
cp "$HERE/hermes-scripts/email-watch.sh" "$HERMES_HOME/scripts/email-watch.sh"
chmod +x "$HERMES_HOME/scripts/email-watch.sh"

echo "→ Creating Python venv in $EA_HOME/venv"
mkdir -p "$EA_HOME"; chmod 700 "$EA_HOME"
[ -x "$EA_HOME/venv/bin/python" ] || python3 -m venv "$EA_HOME/venv"
"$EA_HOME/venv/bin/pip" install -q --upgrade pip
"$EA_HOME/venv/bin/pip" install -q pyyaml icalendar recurring-ical-events caldav tzdata

if [ ! -f "$EA_HOME/accounts.yaml" ]; then
  cp "$HERE/config/accounts.example.yaml" "$EA_HOME/accounts.yaml"
  echo "→ Created $EA_HOME/accounts.yaml (edit it!)"
fi
if [ ! -f "$EA_HOME/secrets.env" ]; then
  cp "$HERE/config/secrets.example.env" "$EA_HOME/secrets.env"
  echo "→ Created $EA_HOME/secrets.env (put your app passwords here)"
fi
chmod 600 "$EA_HOME/accounts.yaml" "$EA_HOME/secrets.env"

cat <<MSG

✅ Installed.
Next:
  1. Edit  $EA_HOME/accounts.yaml  and  $EA_HOME/secrets.env
  2. Test: $SKILL_DST/scripts/mail accounts
           $SKILL_DST/scripts/mail search --since 1d --max 3
           $SKILL_DST/scripts/cal agenda --days 3
  3. Baseline the watcher: $SKILL_DST/scripts/mail poll
  4. Create the scheduled jobs: ./setup-cron.sh
MSG
