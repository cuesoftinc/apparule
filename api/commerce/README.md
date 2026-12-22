# Apparule commerce (`api/commerce`)

Money decisions and notification delivery (Python, port 8083;
docs/system-design.md §4, S-6, S-7). No public ingress: HTTP serves only
`/health` and `/ready` (plus the internal `POST /internal/settle` and `POST /internal/pubsub`), and the work arrives over Kafka on the
shared bus's `cuelabs.requests` lane (consumer group `apparule-commerce`). `BUS_DRIVER=pubsub` (GCP) replaces Kafka with Pub/Sub: no
consumer or drain, a push subscription posts each message to `POST /internal/pubsub` (OIDC token for `INTERNAL_AUDIENCE` from
`PUBSUB_PUSH_INVOKERS`), results publish to `<PUBSUB_TOPIC_PREFIX>-results`, and a Cloud Scheduler job calls `POST /internal/settle` every minute
to send the push summaries whose window closed. It keeps no
store: everything a decision needs travels in the message, and every
decision goes back to `common` as `apparule.payments.outcome` with the
balanced ledger lines to append.

| Event in | Decision out |
| --- | --- |
| `payments.provider_event` | `charge.success` settles the order when the reference names a still-quoted order and the amount and currency match its quote exactly (`charge_settled`, 10 % fee); otherwise `charge_rejected` with a reason. `transfer.success` confirms a payout (`payout_confirmed`); failed or reversed transfers and failed refunds become `payout_failed` / `refund_failed`. |
| `orders.transition` | `delivered`: Paystack transfer of quote − fee to the designer's recipient (`payout_released`, carrying Paystack's `transfer_status`: only `success` is paid; `pending`, `received` and `otp` leave the payout pending, and `otp` is raised at once as `transfer_otp_required`). `refunded`: full refund (`refund_issued`). References derive from the order, so a redelivery never pays twice; a staff resend of a failed payout carries `payout_attempt` n and pays under `po_<request>_<n>`. |
| `payouts.recipient_requested` | Resolve the account name, check it against the designer's name, create the transfer recipient (`recipient_verified` / `recipient_failed`). |
| `ledger.reconcile_requested` | Compare the window's ledger movements with Paystack's transactions, transfers and refunds; each disagreement is a `mismatch` for a human (§6.4), including a payout whose transfer is not `success` at Paystack (`transfer_otp_required`, `transfer_not_final` after 72 hours, since live payouts land the next working day, and `transfer_failed` for a transfer that is final and sent no money: `failed`, `reversed`, `rejected`, `blocked`, or `abandoned`, a transfer whose OTP window expired; a live `otp` or a dead transfer is flagged at once, and common fails the payout of a `transfer_failed` as the `transfer.failed` webhook does). |
| `notifications.created` | FCM push (silent for capture results), Brevo email for money events, social pushes coalesced over 5 minutes. Best-effort. |

Charge outcome ids are uuid5 of the Paystack transaction id, so verification
and a late webhook converge on one stored settlement. Other outcome ids are
uuid5 of their decision source. Paystack outages retry three times, then become a `*_failed`
outcome rather than a stuck consumer. Without `PAYSTACK_SECRET_KEY` the
service runs notify-only (self-host without payments, §10.2).

## Layout

```
app/main.py           FastAPI + lifespan: consumer, producer, clients
app/config.py         env config (fee in basis points, delivery keys)
payments/             settle (provider events), movements (payouts, refunds), ids, fee
payouts/              bank-account verification
reconcile/            the hourly comparison
notify/               notifier (coalescing), fcm, brevo
paystack/             the Paystack API client
kafka/ storage/ contract/ health/ telemetry/   shared service plumbing
tests/                pytest suite (Paystack mocked)
```

## Run

From the repo root (recommended): `make up`. Natively, `make run-commerce` copies `.env.example` to `.env` when it is missing, installs the requirements and starts the service on :8083.

## Test

From the repo root: `make verify-commerce` (pytest and ruff).
