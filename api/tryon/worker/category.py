"""What a post's own words say it sells: one top or one bottom, or nothing (the picture decides).

A caption lists things: a jacket worn over a shirt, a skirt in a two-piece, a "short" dress. A word in it is not the item sold, so the words name a category only
when they are unambiguous: exactly one garment word in the whole text, no word that makes a whole of the item (a dress, a gown, a set, a suit, a pair), and no
phrase for a set. Anything else is left to the picture. Words are the languages the app speaks (English, French, Portuguese, Swahili, Arabic) and those the
posts come in (Italian, Korean, Japanese, Chinese); scripts written without spaces are found inside the words.
"""

from __future__ import annotations

import re

BOTTOM = frozenset(
    "trouser trousers pants pant jeans chino chinos skirt skirts shorts leggings culottes "
    "pantalon pantalons jupe jupes pantaloni pantalone gonna gonne calça calças calca calcas saia saias bermuda suruali sketi".split()
)
TOP = frozenset(
    "jacket blazer shirt shirts blouse coat hoodie sweater cardigan tee tunic waistcoat gilet "
    "veste haut chemise manteau chemisier gilet camicia giacca cappotto camisa camisas jaqueta casaco blusa koti shati blauzi sweta".split()
)
WHOLE = frozenset(
    "dress dresses gown gowns robe robes vestido vestidos abito abiti kaftan caftan jumpsuit romper ensemble set suit tuxedo outfit couple twinset boubou agbada iro buba "
    "rochas gauni kanzu thobe abaya jalabiya dishdasha complet costume tailleur smoking".split()
)
BOTTOM_SCRIPT = ("바지", "팬츠", "치마", "스커트", "청바지", "سروال", "بنطال", "تنورة", "ズボン", "パンツ", "スカート", "裤", "裙")
TOP_SCRIPT = ("재킷", "자켓", "셔츠", "코트", "후드", "قميص", "جاكيت", "معطف", "ジャケット", "シャツ", "コート", "羽織", "外套", "衬衫")
WHOLE_SCRIPT = (
    "원피스",
    "드레스",
    "정장",
    "세트",
    "한복",
    "فستان",
    "عباية",
    "قفطان",
    "طقم",
    "كندورة",
    "ثوب",
    "ドレス",
    "ワンピース",
    "着物",
    "セット",
    "スーツ",
    "连衣裙",
    "套装",
    "旗袍",
)
SET_PHRASE = re.compile(r"\b(co-?ord|two-?piece|three-?piece|2-?piece|3-?piece|matching|assorti[es]?|set of|pair of|and matching|ensemble)\b", re.IGNORECASE)


def category_in(text: str | None) -> str | None:
    """ "top" or "bottom" when the words unambiguously name one garment of that kind; None when the picture should decide."""
    low = (text or "").lower()
    if SET_PHRASE.search(low) or any(w in low for w in WHOLE_SCRIPT):
        return None
    words = set(re.findall(r"[^\W\d_]+", low))
    if words & WHOLE:
        return None
    named = {("top", w) for w in words & TOP} | {("bottom", w) for w in words & BOTTOM}
    named |= {("top", w) for w in TOP_SCRIPT if w in low} | {("bottom", w) for w in BOTTOM_SCRIPT if w in low}
    kinds = {w for _, w in named}
    return next(iter({k for k, _ in named})) if len(kinds) == 1 else None
