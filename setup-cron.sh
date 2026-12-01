#!/usr/bin/env bash
# Creates the four scheduled jobs in Hermes. Safe to re-run: skips jobs that already exist.
#   TZ_NAME=America/Vancouver DELIVER=telegram ./setup-cron.sh
set -euo pipefail
TZ_NAME="${TZ_NAME:-America/Vancouver}"
DELIVER="${DELIVER:-telegram}"        # telegram = your TELEGRAM_HOME_CHANNEL; or telegram:<chat_id>
SKILL=email-assistant

existing="$(hermes cron list 2>/dev/null || true)"
create() {  # name, schedule, prompt, extra args...
  local name="$1" schedule="$2" prompt="$3"; shift 3
  if grep -qiw -- "$name" <<<"$existing"; then echo "• $name already exists — skipping"; return; fi
  hermes cron create "$schedule" "$prompt" --name "$name" --skill "$SKILL" \
    --timezone "$TZ_NAME" --deliver "$DELIVER" "$@"
  echo "✓ created $name ($schedule $TZ_NAME)"
}

# 1. Important-email alerts. The precheck script polls IMAP; the LLM only wakes when there is new mail.
create "email-watch" "*/10 * * * *" \
"Check my inbox. Follow Procedure A (Inbox watch) of the email-assistant skill using the precheck JSON provided above (new_candidates, skipped_noise, account_errors, checked_at). Apply the triage rules strictly: ping only for mail that is important. Never draft, send, or modify anything. If nothing deserves a ping, reply with exactly [SILENT]." \
  --script email-watch.sh --catch-up off

# 5 + 4. Morning brief: today's schedule, important commitments in the next 2 days, replies due.
create "morning-brief" "30 7 * * *" \
"Write my morning brief. Follow Procedure E (Morning brief) of the email-assistant skill: run the calendar agenda for today plus the next 2 days, highlight important commitments (flights, appointments, interviews, deadlines), and list threads I should reply to today. Read-only: never draft or send."

# 4. Afternoon nudge for replies that are waiting on me (silent if none).
create "reply-reminders" "0 15 * * *" \
"Follow Procedure D (Reply reminders) of the email-assistant skill. Only list threads that genuinely need my reply, most urgent first. If none qualify, reply with exactly [SILENT]. Read-only: never draft or send."

# 3. Evening digest of important mail from today and yesterday.
create "email-digest" "0 18 * * *" \
"Write my daily email digest. Follow Procedure C (Daily email digest) of the email-assistant skill covering today and yesterday (last 48 hours) across all accounts. Group by thread, important items only, include refs. Read-only: never draft or send."

echo; hermes cron list || true
