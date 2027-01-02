"""apparule.notifications.created -> push and email (§6.5).

The NOTIFICATION row in common is the source of truth; delivery here is
best-effort and never retried into a stuck consumer. Push goes to every
device token through FCM, silent (data only) for capture results so a
backgrounded app refreshes. Money events also go by email through Brevo, drawn
in the Apparule email layout (notify/emails.py).
Social pushes (likes, follows, comments) coalesce per account over a window:
the first goes at once, the rest become one "N new …" push when it closes.
Nothing runs between requests (S-14), so a closed window is flushed inside a
request: by the next social notification, by POST /internal/settle, or at
shutdown.
"""

import logging
import time
from collections import OrderedDict, defaultdict

from notify import i18n
from notify.brevo import Brevo
from notify.emails import Composer
from notify.fcm import FCM

log = logging.getLogger(__name__)

SOCIAL = {"like", "follow", "comment"}
SILENT = {"capture_result"}
# The kinds with a push title of their own in the catalog (push.title.<kind>); any other kind is just "Apparule".
TITLED = {"quote", "status_change", "payout", "payout_ready", "like", "follow", "comment", "terms_update"}
EMAILED = {"payout_ready", "terms_update"}  # emailed without an amount, besides every money event

# A redelivered message (a crash before the offset commit, or the outbox
# sending a row twice) must not push or email twice: delivered ids are kept
# for an hour, at most this many.
SEEN_TTL = 3600
SEEN_LIMIT = 20_000


def composer(contract_dir: str, web_url: str) -> Composer:
    """The email composer: subjects are the push titles, and any other kind is just "Apparule"."""
    return Composer(contract_dir, web_url, TITLED)


class Notifier:
    def __init__(self, fcm: FCM | None, brevo: Brevo | None, composer: Composer, window_seconds: int = 300):
        self._fcm = fcm
        self._brevo = brevo
        self._composer = composer
        self._window = window_seconds
        # account -> kind -> [window start, pending count, tokens, language]
        self._social: dict[str, dict[str, list]] = defaultdict(dict)
        # notification id -> when it was delivered (monotonic), oldest first
        self._seen: OrderedDict[str, float] = OrderedDict()

    def _delivered(self, notification_id: str) -> bool:
        now = time.monotonic()
        while self._seen and (len(self._seen) > SEEN_LIMIT or now - next(iter(self._seen.values())) > SEEN_TTL):
            self._seen.popitem(last=False)
        return notification_id in self._seen

    async def deliver(self, msg: dict) -> None:
        notification_id = msg["notification_id"]
        # A chat keeps one unread row that each new message moves to the top with a new created_at, so the id alone would swallow every push after the first.
        delivery = f"{notification_id}@{msg.get('created_at', '')}"
        if self._delivered(delivery):
            log.info("duplicate notification skipped", extra={"notification_id": notification_id})
            return
        await self._deliver(msg)
        # Recorded after delivery: a handler that raised is retried, not skipped.
        self._seen[delivery] = time.monotonic()

    async def _deliver(self, msg: dict) -> None:
        kind = msg["kind"]
        tokens = msg["recipient"].get("push_tokens", [])
        lang = i18n.of(msg["recipient"].get("language"))
        data = {"notification_id": msg["notification_id"], "kind": kind}
        if msg.get("ref"):
            data |= {"ref_kind": msg["ref"]["kind"], "ref_id": msg["ref"]["id"]}
        if kind in SOCIAL:
            await self.flush_due()  # a closed window must send its summary before a new one replaces it
            if self._coalesce(msg["account_id"], kind, tokens, lang):
                return
        if self._fcm and tokens:
            if kind in SILENT:
                await self._fcm.send(tokens, data=data)
            else:
                # push_text: the line a store build may show (no ad amount, no prompt to pay).
                await self._fcm.send(tokens, title=self._composer.subject(kind, lang), body=msg.get("push_text") or msg.get("text", ""), data=data)
        email = msg["recipient"].get("email")
        if self._brevo and email and (msg.get("money") or kind in EMAILED):
            subject, html, text = self._composer.compose(msg)
            await self._brevo.send(email, msg["recipient"].get("display_name", ""), subject, text, html)

    def _coalesce(self, account: str, kind: str, tokens: list[str], lang: str) -> bool:
        """True when the push was absorbed into an open window."""
        now = time.monotonic()
        window = self._social[account].get(kind)
        if window and now - window[0] < self._window:
            window[1] += 1
            window[2] = tokens or window[2]
            window[3] = lang
            return True
        self._social[account][kind] = [now, 0, tokens, lang]
        return False

    async def flush_due(self, force: bool = False) -> int:
        """Sends the "N new …" push of every window that has closed (every
        open window when `force`) and answers how many it sent."""
        now = time.monotonic()
        sent = 0
        for account, kinds in list(self._social.items()):
            for kind, window in list(kinds.items()):
                if not force and now - window[0] < self._window:
                    continue
                del kinds[kind]
                if window[1] > 0 and self._fcm and window[2]:
                    try:
                        lang = window[3]
                        await self._fcm.send(
                            window[2],
                            title=self._composer.subject(kind, lang),
                            body=self._composer.summary(kind, lang, window[1]),
                            data={"kind": kind},
                        )
                    except Exception as exc:
                        log.warning("summary push failed", extra={"kind": kind, "error": type(exc).__name__})
                        continue
                    sent += 1
            if not kinds:
                del self._social[account]
        return sent

    async def aclose(self) -> None:
        await self.flush_due(force=True)
