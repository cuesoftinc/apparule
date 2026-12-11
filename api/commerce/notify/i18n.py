"""The text catalog api/common owns (contract/i18n/messages.json): push titles, summaries and email words in the five
interface languages. api/common/internal/i18n is the Go twin of this module, and both read the same file, so the two
services write the same sentence."""

import json
import re
from pathlib import Path

DEFAULT = "en"
LANGUAGES = ("en", "fr", "pt", "sw", "ar")
_PLACEHOLDER = re.compile(r"\{([a-z_]+)\}")


def of(lang: str | None) -> str:
    """The language to write in: lang when it is one of the five, else English."""
    return lang if lang in LANGUAGES else DEFAULT


def direction(lang: str | None) -> str:
    return "rtl" if lang == "ar" else "ltr"


def plural(lang: str, n: int) -> str:
    """The CLDR plural category of the whole number n: one, two, few, many or other."""
    if lang in ("fr", "pt"):
        return "one" if n in (0, 1) else "other"
    if lang == "ar":
        if n == 1:
            return "one"
        if n == 2:
            return "two"
        if 3 <= n % 100 <= 10:
            return "few"
        if n % 100 >= 11:
            return "many"
        return "other"
    return "one" if n == 1 else "other"


class Catalog:
    def __init__(self, contract_dir: str | Path):
        self._messages: dict[str, dict[str, str]] = json.loads(
            (Path(contract_dir) / "i18n" / "messages.json").read_text(encoding="utf-8")
        )

    def has(self, key: str) -> bool:
        return key in self._messages

    def t(self, lang: str | None, key: str, **args: object) -> str:
        """The text of key in lang with each {name} filled; English when the language lacks it, the key when unknown."""
        forms = self._messages.get(key)
        if forms is None:
            return key
        text = forms.get(of(lang)) or forms[DEFAULT]
        return _PLACEHOLDER.sub(lambda m: str(args[m.group(1)]) if m.group(1) in args else m.group(0), text)

    def tn(self, lang: str | None, key: str, n: int, **args: object) -> str:
        """A counted text: key.<category> picks the form for n, and {n} is n."""
        lang = of(lang)
        form = f"{key}.{plural(lang, n)}"
        return self.t(lang, form if self.has(form) else f"{key}.other", n=n, **args)
