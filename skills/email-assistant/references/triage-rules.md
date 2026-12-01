# Triage rules — what deserves a ping

Decide per message. When in doubt between NOTIFY and SKIP for a real human writing directly, NOTIFY.
When in doubt for automated mail, SKIP (it will still appear in the digest if it matters).

## Always NOTIFY
- A real person writing to the user directly (To: the user), or replying in a thread the user is in.
  Includes family, friends, colleagues, landlord/strata, contractors, lawyers, accountants, doctors' offices.
- Anyone in `vip_senders` (flag `vip: true`).
- Recruiters, hiring managers, interview scheduling, offers, application status changes with a next step.
- Money at risk or due: subscription **renewal** notices, free-trial ending, price increase, **payment failed /
  card declined / past due**, invoice or bill due, refund issues.
- **Expiry**: domains, SSL certs, passports/IDs, licences, insurance policies, warranties, memberships, points.
- Security: new sign-in alerts, password reset you didn't request, 2FA changes, account locked/suspended.
- Government / legal / tax (CRA, IRCC, Service Canada, IRS, courts, notices of assessment).
- Travel & bookings: confirmations for upcoming trips, schedule changes, cancellations, check-in open, gate changes.
- Health: appointment confirmations/changes, test results available, prescription ready.
- Anything that explicitly asks the user to do something by a date ("please confirm by Friday", "sign by").

## Usually SKIP
- Promotions, sales, coupons, newsletters, digests, "what's new", webinars, surveys, product tips.
- Social-network notifications (likes, follows, "you have new connections"), forum/community digests.
- Routine receipts, order/shipping/delivery updates with nothing to do (unless delivery failed / action needed).
- Automated FYIs: "your statement is ready" with nothing due, usage reports, calendar invitations already
  accepted, app/service status emails, marketing from companies the user uses.
- Cold sales/outreach (except recruiters), mailing-list traffic the user isn't directly addressed in.
- Mail sent by the user themselves.

## Signals (from the tools)
| Field | Meaning |
|---|---|
| `direct_to_me` | user's address is in To |
| `cc_only` | user only in Cc — lower priority unless asked something |
| `bulk` | List-Unsubscribe / List-Id / Precedence: bulk present |
| `noreply_sender` | no-reply / notifications address |
| `keyword_hits` | matched words like renew, expire, payment failed, interview, appointment |
| `gmail_category` | primary / updates (promotions/social/forums are already filtered out) |
| `gmail_important` | Gmail's own importance marker |
| `vip` | sender matches `vip_senders` |

## Priority order inside one message
1. Security / money at risk / deadline within 48h
2. Real people waiting on the user (recruiters included)
3. Upcoming travel & appointments
4. Other renewals/expirations further out
