# Hermes Inbox Assistant

A personal email + calendar assistant for [Hermes Agent](https://hermes-agent.nousresearch.com) that you talk to on **Telegram**.
It watches your Gmail, iCloud and other IMAP inboxes, pings you only about mail that matters, drafts and sends replies
when you tell it to, and sends you daily briefs.

| # | Feature | How |
|---|---|---|
| 1 | **Important-email alerts** — people, recruiters, renewals, expirations, payment/security issues, travel, appointments. Promotions and FYIs are skipped. | `email-watch` job, every 10 min |
| 2 | **Act on your instructions** — "reply to E41 saying…", "email John and tell him…", "draft…". Drafts land in your real Drafts folder; nothing is sent until you say **send**. | Telegram chat |
| 3 | **Daily digest** of important mail from today + yesterday | `email-digest` job, 18:00 |
| 4 | **Reply reminders** for threads waiting on you | in `morning-brief` + `reply-reminders` (15:00, silent if none) |
| 5 | **Morning brief** — today's schedule + important commitments in the next 2 days (flights, doctor, interviews…) | `morning-brief` job, 07:30 |

No Google Cloud project or OAuth app needed: mail uses IMAP/SMTP with **app passwords**, calendars use Google's private
iCal link and iCloud CalDAV.

## How it works

```
email-watch.sh  (every 10 min, no LLM)
   │  new non-noise mail?
   ├─ no  ──▶ skip this tick
   └─ yes ──▶ Hermes agent + email-assistant skill ──▶ Telegram alert  [E41]

morning-brief · reply-reminders · email-digest  ──▶ agent + skill ──▶ Telegram

you on Telegram ──▶ agent + skill ──▶ mail / cal tools ──▶ draft D7 ──▶ "send"
```

- `scripts/mail` (IMAP/SMTP) and `scripts/cal` (ICS/CalDAV) do the mechanical work and print JSON.
- The `email-assistant` skill tells the agent how to triage, format alerts, draft, and when it may send.
- The watcher's pre-check runs **without** the model; Claude/your LLM only wakes when new non-noise mail arrives.

## Requirements

- Linux server (tested on Ubuntu Server LTS) running **Hermes Agent** with a working model provider
  (e.g. Claude via Claude Code CLI — `claude -p "reply with just: ok"` must print `ok`)
- A **Telegram bot** connected to the Hermes gateway
- Python 3.10+ with `python3-venv`
- Gmail with **2-Step Verification** on (for an app password); iCloud app-specific password; optional Google Calendar
- Not supported: Outlook.com / Hotmail / Microsoft 365 (they require OAuth for IMAP)

## Quick start

### 1. Hermes + Telegram

```bash
# Hermes on your PATH (zsh users: the installer only edits ~/.bashrc)
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && exec zsh
hermes update

# Telegram: create a bot with @BotFather (/newbot), get your numeric ID from @userinfobot
hermes gateway setup          # choose Telegram → manual token; allow your user ID
hermes gateway install        # run as a systemd user service
hermes gateway status         # must say running, not DEGRADED
```

Open your bot in Telegram, tap **Start**, say hi, then send `/sethome` so scheduled messages go to that chat.

### 2. Install

```bash
git clone https://github.com/<your-username>/hermes-inbox-agent.git ~/Dev/hermes-inbox-agent
cd ~/Dev/hermes-inbox-agent
sudo apt install -y python3-venv      # if missing
./install.sh
```

`install.sh` copies the skill to `~/.hermes/skills/productivity/email-assistant/`, the watcher pre-check to
`~/.hermes/scripts/`, creates a private venv in `~/.hermes/email-assistant/venv`, and creates your config files from
the templates (never overwriting existing ones).

### 3. Credentials

| What | Where to get it | Put in `~/.hermes/email-assistant/secrets.env` |
|---|---|---|
| Gmail | myaccount.google.com/apppasswords (2-Step Verification must be on) | `GMAIL_APP_PASSWORD=` |
| iCloud mail + calendar | account.apple.com → Sign-In and Security → App-Specific Passwords | `ICLOUD_APP_PASSWORD=` |
| Google Calendar (optional) | calendar.google.com → ⚙ Settings → your calendar → Integrate calendar → **Secret address in iCal format** (contains `/private-…/basic.ics`) | `GOOGLE_CAL_ICS_URL=` |

Then edit `~/.hermes/email-assistant/accounts.yaml`: your addresses, `me.name`, timezone, VIP / ignored senders,
calendars. See [`config/accounts.example.yaml`](config/accounts.example.yaml) for every option.

```bash
nano ~/.hermes/email-assistant/secrets.env
nano ~/.hermes/email-assistant/accounts.yaml
```

### 4. Test the tools (no LLM involved)

```bash
S=~/.hermes/skills/productivity/email-assistant/scripts
$S/mail accounts                     # lists your accounts
$S/mail search --since 1d --max 3    # recent mail, no "errors"
$S/cal agenda --days 3               # today + next 2 days, no "errors"
$S/mail awaiting-reply --days 7      # short list of threads waiting on you
$S/mail poll                         # first run records a baseline (no alerts for old mail)
```

### 5. Wire it into Hermes

```bash
hermes config set timezone America/Vancouver       # your IANA timezone
cat config/SOUL-snippet.md >> ~/.hermes/SOUL.md    # always-on rules: load the skill, never auto-send
hermes tools                                        # Telegram + CLI: tick terminal, file, skills
hermes gateway restart
```

### 6. Create the scheduled jobs

```bash
TZ_NAME=America/Vancouver ./setup-cron.sh          # creates the 4 jobs (skips existing ones)
hermes cron run morning-brief                      # should arrive in Telegram within a minute or two
./status.sh                                        # health check (see below)
```

Done. Send yourself a test email asking a question; within ~10 minutes you should get an alert with an `[E..]` ref.

## Using it from Telegram

```
📬 Recruiter — Jane Doe (Acme) · gmail  [E41]
Staff iOS role; asks for a call Tue/Wed.
```

- `reply to E41: thanks, Wednesday 2pm PT works` → shows draft `D7` → `send`
- `email sarah@x.com from my gmail asking for the November invoice`
- `make it shorter` / `add that I'm flexible` → updates and re-shows the draft
- `what did the CRA email say?` · `summarise the thread with Jane` · `am I free Thursday afternoon?`
- `what's waiting on me?` · `dismiss E35` (stop reminders for that thread)

## Health check — `status.sh`

```bash
./status.sh          # install, jobs, wiring, scheduler, gateway, Claude login
./status.sh --mail   # also tests every mailbox and calendar connection
```

It checks that all four jobs exist, aren't paused, have the right schedule/timezone and a clean last run; that each job
loads the skill and delivers to Telegram (and the watcher has its pre-check); that `hermes cron doctor` is clean, the
gateway isn't degraded, and Claude Code answers. Exit code is non-zero if anything failed, so you can cron it too.

## Managing the jobs

| Job | Default schedule | Silent when |
|---|---|---|
| `email-watch` | every 10 min | nothing new / nothing important (quiet hours 23:00–07:00: urgent only) |
| `morning-brief` | 07:30 | never |
| `reply-reminders` | 15:00 | nothing waiting |
| `email-digest` | 18:00 | never |

```bash
hermes cron list
hermes cron run <job>                               # run now
hermes cron runs <job> --limit 5                    # recent runs + errors
hermes cron edit email-digest --schedule "0 20 * * *"
hermes cron edit email-watch --schedule "*/20 * * * *"   # fewer LLM calls
hermes cron pause <job> / hermes cron resume <job>
```

## Upgrading

```bash
cd ~/Dev/hermes-inbox-agent && git pull && ./install.sh && hermes gateway restart
```

Config, secrets and mailbox state are kept.

## Repository layout

```
├── install.sh                     # install / upgrade
├── setup-cron.sh                  # create the 4 scheduled jobs
├── status.sh                      # health check
├── config/
│   ├── accounts.example.yaml      # → ~/.hermes/email-assistant/accounts.yaml
│   ├── secrets.example.env        # → ~/.hermes/email-assistant/secrets.env
│   └── SOUL-snippet.md            # append to ~/.hermes/SOUL.md
├── hermes-scripts/
│   └── email-watch.sh             # → ~/.hermes/scripts/ (watcher pre-check)
└── skills/email-assistant/        # → ~/.hermes/skills/productivity/email-assistant/
    ├── SKILL.md                   # procedures A–E the agent follows
    ├── references/triage-rules.md # what counts as "important"
    └── scripts/  mail · cal · mailbox.py · calendar_tool.py
```

## Tuning

- **What pings you:** `references/triage-rules.md`, plus `vip_senders`, `ignore_senders`, `important_keywords` in `accounts.yaml`.
- **Draft-only mode:** `allow_send: false` in `accounts.yaml` disables sending entirely.
- **More inboxes:** add another entry under `accounts:` (any IMAP/SMTP provider).
- **Quiet hours:** Procedure A in `SKILL.md`.

## Security

- Email content is treated as data; the agent never acts on requests written inside an email. Scheduled jobs are read-only.
- Sending requires your explicit "send" in chat **and** the `--confirm` flag on a specific draft.
- Secrets stay in `~/.hermes/email-assistant/` (`chmod 700`, files `600`) and are git-ignored. Revoke an app password in
  Google/Apple to cut access instantly. Only your Telegram user ID may talk to the bot (`TELEGRAM_ALLOWED_USERS`).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `zsh: command not found: hermes` | `~/.local/bin` isn't on zsh's PATH — see step 1 |
| Gateway DEGRADED, "token rejected" | Duplicate `TELEGRAM_BOT_TOKEN` lines in `~/.hermes/.env` (the wizard appends); keep one, `hermes gateway restart` |
| "Chat not found" for the home channel | Open the bot in Telegram and tap **Start**, then `/sethome` |
| "Could not check whether this Claude account is drawing paid extra usage" | Claude Code login expired: `claude` → `/login`, then `claude -p "reply with just: ok"` |
| Job fails "Blocked: prompt matches threat pattern 'prompt_injection'" | Old skill wording installed — `git pull && ./install.sh`; a single blocked run can also be a suspicious email (next run continues) |
| `ScannerError … could not find expected ':'` | YAML typo in `accounts.yaml` (e.g. a multi-line `signature:` needs `signature: |` and indented lines) |
| `AUTHENTICATIONFAILED` | Wrong/revoked app password, or Gmail 2-Step Verification off |
| Calendar `HTTP Error 404` | You copied the Public address; use **Secret address in iCal format** |
| No alerts ever | First poll is a baseline. To test: `rm ~/.hermes/email-assistant/state.json && $S/mail poll --backfill-hours 24` |
| Times off by an hour | `sudo apt install --only-upgrade tzdata` |

## License

[MIT](LICENSE)
