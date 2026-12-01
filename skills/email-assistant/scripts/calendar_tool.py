#!/usr/bin/env python3
"""
calendar_tool.py - read-only agenda from ICS feeds (e.g. Google "secret address in iCal format")
and CalDAV accounts (e.g. iCloud with an app-specific password).

Commands
  agenda [--days N] [--start YYYY-MM-DD]   events from start-of-day for N days (default 1)
  calendars                                list CalDAV calendars (to fill the config filter)

Config: the `calendars:` section of $EMAIL_ASSISTANT_HOME/accounts.yaml.
"""
import argparse
import datetime as dt
import json
import os
import re
import sys
import urllib.request
from pathlib import Path

import yaml
from zoneinfo import ZoneInfo

try:
    import icalendar
    import recurring_ical_events
except ImportError:
    print(json.dumps({"error": "icalendar / recurring-ical-events missing - run install.sh"}))
    sys.exit(2)

HERMES_HOME = Path(os.environ.get("HERMES_HOME", Path.home() / ".hermes")).expanduser()
HOME = Path(os.environ.get("EMAIL_ASSISTANT_HOME", HERMES_HOME / "email-assistant")).expanduser()
CONFIG_PATH = Path(os.environ.get("EMAIL_ASSISTANT_CONFIG", HOME / "accounts.yaml")).expanduser()


def out(obj, code=0):
    print(json.dumps(obj, ensure_ascii=False, indent=1, default=str))
    sys.exit(code)


def load_env_file(path):
    if not path.exists():
        return
    for line in path.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def load_config():
    load_env_file(HOME / "secrets.env")
    if not CONFIG_PATH.exists():
        out({"error": f"config not found: {CONFIG_PATH}"}, 1)
    cfg = yaml.safe_load(CONFIG_PATH.read_text()) or {}
    cals = cfg.get("calendars") or {}
    for c in cals.get("caldav") or []:
        if c.get("password_env") and not c.get("password"):
            c["password"] = os.environ.get(c["password_env"], "")
    for c in cals.get("ics") or []:
        if c.get("url_env") and not c.get("url"):
            c["url"] = os.environ.get(c["url_env"], "")
    me = set()
    for a in cfg.get("accounts") or []:
        me.add((a.get("email") or "").lower())
        me.update(x.lower() for x in a.get("aliases") or [])
    cfg["_me"] = {x for x in me if x}
    cfg["_tz"] = ZoneInfo(cfg.get("timezone", "UTC"))
    return cfg


def to_local(value, tz):
    """Return (aware datetime, all_day) for a DTSTART/DTEND value."""
    if isinstance(value, dt.datetime):
        if value.tzinfo is None:
            value = value.replace(tzinfo=tz)
        return value.astimezone(tz), False
    return dt.datetime.combine(value, dt.time(0, 0), tz), True


def clean(text, n):
    text = re.sub(r"\s+", " ", str(text or "")).strip()
    return text[:n]


def event_to_dict(ev, cal_name, tz, me):
    start_raw = ev.get("DTSTART").dt if ev.get("DTSTART") else None
    if start_raw is None:
        return None
    start, all_day = to_local(start_raw, tz)
    if ev.get("DTEND"):
        end, _ = to_local(ev.get("DTEND").dt, tz)
    elif ev.get("DURATION"):
        end = start + ev.get("DURATION").dt
    else:
        end = start + (dt.timedelta(days=1) if all_day else dt.timedelta(hours=1))
    status = str(ev.get("STATUS") or "").upper()
    my_status = None
    attendees = ev.get("ATTENDEE") or []
    if not isinstance(attendees, list):
        attendees = [attendees]
    for att in attendees:
        addr = str(att).lower().replace("mailto:", "")
        if addr in me:
            my_status = str(att.params.get("PARTSTAT", "")).upper() or None
    alarms = [c for c in ev.walk() if c.name == "VALARM"] if hasattr(ev, "walk") else []
    return {
        "calendar": cal_name,
        "title": clean(ev.get("SUMMARY"), 200) or "(no title)",
        "start": start.isoformat(timespec="minutes"),
        "end": end.isoformat(timespec="minutes"),
        "all_day": all_day,
        "location": clean(ev.get("LOCATION"), 200) or None,
        "description": clean(ev.get("DESCRIPTION"), 400) or None,
        "status": status or None,
        "my_response": my_status,
        "attendee_count": len(attendees),
        "organizer": clean(str(ev.get("ORGANIZER") or "").replace("mailto:", ""), 120) or None,
        "has_alarm": bool(alarms),
        "uid": str(ev.get("UID") or ""),
    }


def expand(cal, start, end):
    return recurring_ical_events.of(cal).between(start, end)


def fetch_ics(url):
    url = url.replace("webcal://", "https://")
    req = urllib.request.Request(url, headers={"User-Agent": "hermes-email-assistant/1.0"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return icalendar.Calendar.from_ical(r.read())


def cal_name(cal):
    try:
        return cal.get_display_name()
    except Exception:
        return getattr(cal, "name", None)


def caldav_client(c):
    import caldav
    return caldav.DAVClient(url=c.get("url", "https://caldav.icloud.com/"), username=c["username"],
                            password=c["password"])


def cmd_agenda(cfg, args):
    tz = cfg["_tz"]
    day0 = dt.date.fromisoformat(args.start) if args.start else dt.datetime.now(tz).date()
    start = dt.datetime.combine(day0, dt.time(0, 0), tz)
    end = start + dt.timedelta(days=args.days)
    events, errors = [], []
    cals = cfg.get("calendars") or {}
    for c in cals.get("ics") or []:
        name = c.get("name", "ics")
        try:
            for ev in expand(fetch_ics(c["url"]), start, end):
                d = event_to_dict(ev, name, tz, cfg["_me"])
                if d:
                    events.append(d)
        except Exception as e:
            errors.append({"calendar": name, "error": f"{type(e).__name__}: {e}"})
    for c in cals.get("caldav") or []:
        acct_name = c.get("name", "caldav")
        wanted = {x.lower() for x in c.get("calendars") or []}
        try:
            principal = caldav_client(c).principal()
            for cal in principal.calendars():
                cname = cal_name(cal) or "calendar"
                if wanted and cname.lower() not in wanted:
                    continue
                for obj in cal.search(start=start, end=end, event=True, expand=False):
                    ical = icalendar.Calendar.from_ical(obj.data)
                    for ev in expand(ical, start, end):
                        d = event_to_dict(ev, f"{acct_name}/{cname}", tz, cfg["_me"])
                        if d:
                            events.append(d)
        except Exception as e:
            errors.append({"calendar": acct_name, "error": f"{type(e).__name__}: {e}"})
    # de-duplicate (same event shared into several calendars)
    seen, uniq = set(), []
    for e in sorted(events, key=lambda e: (e["start"], e["title"])):
        key = (e["uid"], e["start"]) if e["uid"] else (e["title"], e["start"])
        if key in seen:
            continue
        seen.add(key)
        if e["status"] == "CANCELLED" and not args.include_cancelled:
            continue
        if e["my_response"] == "DECLINED" and not args.include_declined:
            continue
        uniq.append(e)
    out({"timezone": str(tz), "from": start.isoformat(timespec="minutes"), "to": end.isoformat(timespec="minutes"),
         "now": dt.datetime.now(tz).isoformat(timespec="minutes"), "events": uniq, "errors": errors})


def cmd_calendars(cfg, args):
    res, errors = [], []
    for c in (cfg.get("calendars") or {}).get("caldav") or []:
        try:
            for cal in caldav_client(c).principal().calendars():
                res.append({"account": c.get("name"), "calendar": cal_name(cal), "url": str(cal.url)})
        except Exception as e:
            errors.append({"account": c.get("name"), "error": f"{type(e).__name__}: {e}"})
    out({"caldav_calendars": res, "ics_feeds": [c.get("name") for c in (cfg.get("calendars") or {}).get("ics") or []],
         "errors": errors})


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("agenda")
    a.add_argument("--days", type=int, default=1)
    a.add_argument("--start", help="YYYY-MM-DD (default: today in configured timezone)")
    a.add_argument("--include-cancelled", action="store_true")
    a.add_argument("--include-declined", action="store_true")
    sub.add_parser("calendars")
    args = p.parse_args()
    cfg = load_config()
    {"agenda": cmd_agenda, "calendars": cmd_calendars}[args.cmd](cfg, args)


if __name__ == "__main__":
    main()
