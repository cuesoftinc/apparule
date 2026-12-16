"""The daily look at the render provider's balance: POST /internal/credits, called by api/common's retention sweep (about once a day).

The worker sleeps between requests, so nothing here runs on its own. An empty balance is logged at error level with the message the render path uses
(`render provider out of credits`), a balance under LOW_CREDITS as a warning; both are matched by the Datadog monitors in cuesoft-iac.
"""

from __future__ import annotations

import logging

from tryon.render import LOW_CREDITS

from .render_handler import OUT_OF_CREDITS_LOG

log = logging.getLogger("tryon.worker")
LOW_LOG = "render provider credits low"


def check_balance(provider) -> dict:
    """Reads the balance and logs it; answers {"checked": bool, "credits": int | None}. A provider with no balance (the fake one) is not checked."""
    read = getattr(provider, "credits", None)
    if read is None:
        return {"checked": False, "credits": None}
    try:
        total = read()
    except Exception as exc:  # noqa: BLE001  a failed look is a warning, never an answer that hides the balance
        log.warning("render provider credit check failed", extra={"provider": provider.name, "error": type(exc).__name__, "source": "balance_check"})
        return {"checked": False, "credits": None}
    fields = {"provider": provider.name, "credits": total, "threshold": LOW_CREDITS, "source": "balance_check"}
    if total <= 0:
        log.error(OUT_OF_CREDITS_LOG, extra=fields)
    elif total < LOW_CREDITS:
        log.warning(LOW_LOG, extra=fields)
    else:
        log.info("render provider credits checked", extra=fields)
    return {"checked": True, "credits": total}
