#!/usr/bin/env bash
# status.sh — health check for the Hermes email assistant.
#   ./status.sh          check jobs, scheduler and gateway
#   ./status.sh --mail   also test the mail/calendar connections (takes ~10-20 s)
set -uo pipefail

JOBS=(email-watch morning-brief reply-reminders email-digest)
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
SKILL_DIR="$HERMES_HOME/skills/productivity/email-assistant"
EA_HOME="${EMAIL_ASSISTANT_HOME:-$HERMES_HOME/email-assistant}"

if [ -t 1 ]; then G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; B=$'\e[1m'; N=$'\e[0m'; else G=; Y=; R=; B=; N=; fi
ok()   { echo "  ${G}✓${N} $*"; }
warn() { echo "  ${Y}!${N} $*"; WARN=$((WARN+1)); }
bad()  { echo "  ${R}✗${N} $*"; FAIL=$((FAIL+1)); }
FAIL=0; WARN=0

command -v hermes >/dev/null || { echo "${R}hermes not found on PATH${N} (zsh: add ~/.local/bin to PATH in ~/.zshrc)"; exit 1; }

# ---------------------------------------------------------------- install
echo "${B}Install${N}"
[ -f "$SKILL_DIR/SKILL.md" ] && ok "skill installed ($SKILL_DIR)" || bad "skill missing — run ./install.sh"
[ -x "$HERMES_HOME/scripts/email-watch.sh" ] && ok "watcher precheck installed" || bad "email-watch.sh missing — run ./install.sh"
[ -x "$EA_HOME/venv/bin/python" ] && ok "python venv present" || bad "venv missing — run ./install.sh"
[ -f "$EA_HOME/accounts.yaml" ] && ok "accounts.yaml present" || bad "accounts.yaml missing"
if [ -f "$SKILL_DIR/SKILL.md" ] && grep -qi "ignore previous" "$SKILL_DIR/SKILL.md"; then
  bad "old SKILL.md wording installed (trips Hermes' injection filter) — reinstall the latest bundle"
fi

# ---------------------------------------------------------------- 1. jobs exist, active, on schedule
echo; echo "${B}1. Scheduled jobs${N}"
LIST="$(hermes cron list 2>&1)"
# One job's lines: its un-indented header line (id/state) + its indented fields.
job_block() {
  awk -v job="$1" '
    /^[^[:space:]]/ { header = $0; inblk = 0; next }
    /Name:/ { inblk = ($0 ~ ("Name:[[:space:]]+" job "[[:space:]]*$")); if (inblk && header != "") print header }
    inblk { print }' <<<"$LIST"
}
for j in "${JOBS[@]}"; do
  block="$(job_block "$j")"
  if [ -z "$block" ]; then bad "$j — not found (run ./setup-cron.sh)"; continue; fi
  field() { grep -m1 -iE "^[[:space:]]*$1:" <<<"$block" | sed -E "s/^[[:space:]]*[^:]+:[[:space:]]*//"; }
  sched="$(field 'Schedule')"; next="$(field 'Next run')"; tz="$(field 'Timezone')"; last="$(field 'Last run')"
  if grep -qiE 'paused|state:[[:space:]]*(paused|disabled)' <<<"$block"; then
    warn "$j — PAUSED  (hermes cron resume $j)"
  else
    ok "$j — ${sched:-?}  next: ${next:-?}  tz: ${tz:-default}"
  fi
  if grep -qiE 'error|failed|blocked' <<<"$last"; then
    bad "$j last run: $last"
  elif [ -n "$last" ]; then
    echo "      last run: $last"
  fi
done

# ---------------------------------------------------------------- 2. skill / delivery / script wiring
echo; echo "${B}2. Job wiring${N}"
for j in "${JOBS[@]}"; do
  block="$(job_block "$j")"
  [ -z "$block" ] && continue
  issues=()
  grep -qi 'email-assistant' <<<"$block" || issues+=("skill email-assistant not shown")
  grep -qiE 'deliver[^:]*:.*telegram|telegram' <<<"$block" || issues+=("telegram delivery not shown")
  if [ "$j" = "email-watch" ]; then
    grep -qi 'email-watch.sh' <<<"$block" || issues+=("precheck script email-watch.sh not attached")
  fi
  if [ ${#issues[@]} -eq 0 ]; then ok "$j — skill + telegram$( [ "$j" = email-watch ] && echo ' + precheck')"
  else warn "$j — ${issues[*]} (check: hermes cron list)"; fi
done

# ---------------------------------------------------------------- 3. scheduler + gateway health
echo; echo "${B}3. Scheduler & gateway${N}"
st="$(hermes cron status 2>&1)"; echo "$st" | sed 's/^/      /' | head -8
doc="$(hermes cron doctor 2>&1)"
if grep -qiE 'error|fail|✗' <<<"$doc"; then bad "cron doctor reported problems:"; echo "$doc" | sed 's/^/      /' | head -20
else ok "cron doctor: no problems"; fi
gw="$(hermes gateway status 2>&1)"
if grep -qi 'DEGRADED' <<<"$gw"; then bad "gateway DEGRADED:"; grep -iE 'degraded|telegram|rejected|error' <<<"$gw" | sed 's/^/      /' | head -5
elif grep -qiE 'running' <<<"$gw"; then ok "gateway running"
else bad "gateway not running (hermes gateway start)"; fi
if command -v claude >/dev/null; then
  if timeout 60 claude -p "reply with just: ok" 2>&1 | grep -qi '^ok'; then ok "Claude Code signed in"
  else bad "Claude Code not answering — run: claude  then /login"; fi
else warn "claude CLI not found on PATH"; fi

# ---------------------------------------------------------------- optional: mailbox + calendar
if [ "${1:-}" = "--mail" ]; then
  echo; echo "${B}Mail & calendar connections${N}"
  out="$("$SKILL_DIR/scripts/mail" search --since 1d --max 1 2>&1)"
  if grep -q '"error"' <<<"$out"; then bad "mail: $(grep -m1 '"error"' <<<"$out")"; else
    errs="$(python3 -c 'import json,sys; d=json.load(sys.stdin); print("; ".join(e["account"]+": "+e["error"] for e in d.get("errors",[])))' <<<"$out" 2>/dev/null)"
    [ -n "$errs" ] && bad "mail: $errs" || ok "mail accounts reachable"; fi
  out="$("$SKILL_DIR/scripts/cal" agenda --days 1 2>/dev/null)"
  errs="$(python3 -c 'import json,sys; d=json.load(sys.stdin); print("; ".join(e["calendar"]+": "+e["error"] for e in d.get("errors",[])))' <<<"$out" 2>/dev/null)"
  [ -n "$errs" ] && bad "calendar: $errs" || ok "calendars readable"
fi

echo
if [ $FAIL -eq 0 ] && [ $WARN -eq 0 ]; then echo "${G}${B}All good.${N}"
else echo "${B}$FAIL problem(s), $WARN warning(s).${N} Details: hermes cron runs <job> --limit 3"; fi
exit $(( FAIL > 0 ))
