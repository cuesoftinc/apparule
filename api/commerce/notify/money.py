"""An amount as a person reads it: the currency symbol joined to the number, thousands grouped, the fraction only when it is
not zero (ruling C60). The table is api/common's contract/currency/currencies.json, and its golden.json holds the cases
internal/currency in api/common, the web and Flutter formatters all pass."""

import json
from pathlib import Path

NBSP = " "
MINUS = "−"


class Money:
    def __init__(self, contract_dir: str | Path):
        doc = json.loads((Path(contract_dir) / "currency" / "currencies.json").read_text(encoding="utf-8"))
        self._table = {c["code"]: c for c in doc["currencies"]}

    def format(self, minor: int, code: str, disambiguate: bool = False) -> str:
        code = code.strip().upper()
        info = self._table.get(code)
        exponent = info["exponent"] if info else 2
        symbol = code if info is None else info["disambiguated" if disambiguate else "symbol"]
        units, fraction = divmod(abs(minor), 10**exponent)
        number = f"{units:,}"
        if fraction:
            number += "." + str(fraction).rjust(exponent, "0")
        if symbol[-1].isalpha():
            symbol += NBSP
        return (MINUS if minor < 0 else "") + symbol + number
