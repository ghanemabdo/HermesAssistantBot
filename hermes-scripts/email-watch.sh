#!/usr/bin/env bash
# Hermes cron pre-run script for the "email-watch" job.
# Polls every mailbox for new mail and prints JSON for the agent.
# Prints {"wakeAgent": false} as the last line when there is nothing new,
# so Hermes skips the LLM call entirely (saves your Claude quota).
set -uo pipefail
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
SKILL_DIR="$HERMES_HOME/skills/productivity/email-assistant"
exec "$SKILL_DIR/scripts/mail" poll --precheck
