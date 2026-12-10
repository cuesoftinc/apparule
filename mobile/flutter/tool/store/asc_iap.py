#!/usr/bin/env python3
"""Promotion tiers for iOS In-App Purchase, from api/common/internal/iap/tiers.json.

  asc_iap.py storekit            write ios/Products.storekit
  asc_iap.py sync [--screenshot PNG]   create or update the consumables in App Store Connect
  asc_iap.py status              read every product back from the API

Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 (or ASC_KEY_PATH) and the cryptography package:
  doppler run --project apparule --config ci -- python3 asc_iap.py sync
Nothing here prints a credential. Products are never attached to a version submission.
"""

import argparse
import base64
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
TIERS = ROOT / "api/common/internal/iap/tiers.json"
STOREKIT = ROOT / "mobile/flutter/ios/Products.storekit"
APP_ID = "6844109334"
API = "https://api.appstoreconnect.apple.com"
NAME = "Promotion Budget ${amount}"
DESCRIPTION = "Budget to promote a post on Apparule"
REVIEW_NOTE = (
    "A designer boosts a post: Profile, a post, Promote, pick a budget, Pay. The budget is "
    "credited to the campaign once the purchase is confirmed by the server."
)


def tiers():
    data = json.loads(TIERS.read_text())
    return data, data["tiers"]


def display(t):
    return NAME.replace("${amount}", f"${t['budget_minor'] // 100}")


def storekit():
    data, ts = tiers()
    products = [
        {
            "displayPrice": t["price"],
            "familyShareable": False,
            "internalID": str(uuid.uuid5(uuid.NAMESPACE_URL, t["product_id"])).upper(),
            "localizations": [{"description": DESCRIPTION, "displayName": display(t), "locale": "en_US"}],
            "productID": t["product_id"],
            "referenceName": display(t),
            "type": "Consumable",
        }
        for t in ts
    ]
    doc = {
        "identifier": str(uuid.uuid5(uuid.NAMESPACE_URL, "io.cuesoft.apparule.promotions")).upper(),
        "nonRenewingSubscriptions": [],
        "products": products,
        "settings": {"_failTransactionsEnabled": False, "_locale": "en_US", "_storefront": "USA", "_storeKitErrors": []},
        "subscriptionGroups": [],
        "version": {"major": 4, "minor": 0},
    }
    STOREKIT.write_text(json.dumps(doc, indent=2) + "\n")
    print(f"wrote {STOREKIT.relative_to(ROOT)} with {len(products)} products")


class AscError(SystemExit):
    pass


class Asc:
    def __init__(self):
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec, utils

        self._hashes, self._ec, self._utils = hashes, ec, utils
        kid, iss = os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"]
        pem = Path(os.environ["ASC_KEY_PATH"]).read_bytes() if os.environ.get("ASC_KEY_PATH") else os.environ["ASC_KEY_P8"].encode()
        self.key = serialization.load_pem_private_key(pem, None)
        self.kid, self.iss = kid, iss
        self.token, self.expires = "", 0

    def _jwt(self):
        if time.time() < self.expires - 60:
            return self.token
        b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=")
        now = int(time.time())
        head = b64(json.dumps({"alg": "ES256", "kid": self.kid, "typ": "JWT"}).encode())
        body = b64(json.dumps({"iss": self.iss, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}).encode())
        der = self.key.sign(head + b"." + body, self._ec.ECDSA(self._hashes.SHA256()))
        r, s = self._utils.decode_dss_signature(der)
        self.token = (head + b"." + body + b"." + b64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))).decode()
        self.expires = now + 1100
        return self.token

    def call(self, method, path, body=None, raw=None, headers=None, missing_ok=False):
        url = path if path.startswith("http") else API + path
        data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
        h = {"Authorization": "Bearer " + self._jwt()} if url.startswith(API) else {}
        if body is not None:
            h["Content-Type"] = "application/json"
        h.update(headers or {})
        req = urllib.request.Request(url, data=data, method=method, headers=h)
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                payload = r.read()
                return json.loads(payload) if payload and r.headers.get("Content-Type", "").startswith("application/json") else {}
        except urllib.error.HTTPError as e:
            if missing_ok and e.code == 404:
                return {}
            detail = e.read().decode(errors="replace")
            raise AscError(f"{method} {path} -> {e.code} {detail}") from None

    def pages(self, path):
        out, url = [], path
        while url:
            d = self.call("GET", url)
            out += d.get("data", [])
            url = d.get("links", {}).get("next")
        return out


def existing(asc):
    return {p["attributes"]["productId"]: p for p in asc.pages(f"/v1/apps/{APP_ID}/inAppPurchasesV2?limit=200")}


def one(rel_type, rel_id):
    return {"data": {"type": rel_type, "id": rel_id}}


def ensure_product(asc, t, have):
    p = have.get(t["product_id"])
    if p is None:
        p = asc.call("POST", "/v2/inAppPurchases", {"data": {
            "type": "inAppPurchases",
            "attributes": {"name": display(t), "productId": t["product_id"], "inAppPurchaseType": "CONSUMABLE", "reviewNote": REVIEW_NOTE, "familySharable": False},
            "relationships": {"app": one("apps", APP_ID)},
        }})["data"]
        print(f"created {t['product_id']}")
    else:
        print(f"exists  {t['product_id']} ({p['attributes'].get('state')})")
    return p["id"]


def localize(asc, iap_id, t):
    have = asc.pages(f"/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations?limit=200")
    attrs = {"locale": "en-US", "name": display(t), "description": DESCRIPTION}
    for l in have:
        if l["attributes"]["locale"] == "en-US":
            asc.call("PATCH", f"/v1/inAppPurchaseLocalizations/{l['id']}", {"data": {"type": "inAppPurchaseLocalizations", "id": l["id"], "attributes": {"name": attrs["name"], "description": attrs["description"]}}})
            return
    asc.call("POST", "/v1/inAppPurchaseLocalizations", {"data": {"type": "inAppPurchaseLocalizations", "attributes": attrs, "relationships": {"inAppPurchaseV2": one("inAppPurchases", iap_id)}}})


def ensure_price(asc, iap_id, t, base):
    cur = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/iapPriceSchedule?include=baseTerritory,manualPrices", missing_ok=True)
    if cur.get("data") and cur.get("included"):
        have = asc.pages(f"/v1/inAppPurchasePriceSchedules/{cur['data']['id']}/manualPrices?include=inAppPurchasePricePoint&limit=50")
        if have:
            return
    points = asc.pages(f"/v2/inAppPurchases/{iap_id}/pricePoints?filter[territory]={base}&limit=200")
    match = [p for p in points if p["attributes"].get("customerPrice") == t["price"]]
    if not match:
        raise SystemExit(f"no {base} price point of {t['price']} for {t['product_id']}")
    tmp = "${price1}"
    asc.call("POST", "/v1/inAppPurchasePriceSchedules", {
        "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
            "inAppPurchase": one("inAppPurchases", iap_id),
            "baseTerritory": one("territories", base),
            "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": tmp}]},
        }},
        "included": [{"type": "inAppPurchasePrices", "id": tmp, "attributes": {"startDate": None}, "relationships": {"inAppPurchasePricePoint": one("inAppPurchasePricePoints", match[0]["id"])}}],
    })
    print(f"priced  {t['product_id']} at {base} {t['price']}")


def ensure_availability(asc, iap_id, territories):
    if asc.call("GET", f"/v2/inAppPurchases/{iap_id}/inAppPurchaseAvailability", missing_ok=True).get("data"):
        return
    asc.call("POST", "/v1/inAppPurchaseAvailabilities", {"data": {
        "type": "inAppPurchaseAvailabilities",
        "attributes": {"availableInNewTerritories": True},
        "relationships": {"inAppPurchase": one("inAppPurchases", iap_id), "availableTerritories": {"data": [{"type": "territories", "id": x} for x in territories]}},
    }})


def ensure_screenshot(asc, iap_id, png):
    cur = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/appStoreReviewScreenshot", missing_ok=True)
    if cur.get("data"):
        return
    raw = Path(png).read_bytes()
    made = asc.call("POST", "/v1/inAppPurchaseAppStoreReviewScreenshots", {"data": {
        "type": "inAppPurchaseAppStoreReviewScreenshots",
        "attributes": {"fileName": Path(png).name, "fileSize": len(raw)},
        "relationships": {"inAppPurchaseV2": one("inAppPurchases", iap_id)},
    }})["data"]
    for op in made["attributes"]["uploadOperations"]:
        chunk = raw[op["offset"]: op["offset"] + op["length"]]
        hdr = {h["name"]: h["value"] for h in op["requestHeaders"]}
        asc.call(op["method"], op["url"], raw=chunk, headers=hdr)
    asc.call("PATCH", f"/v1/inAppPurchaseAppStoreReviewScreenshots/{made['id']}", {"data": {
        "type": "inAppPurchaseAppStoreReviewScreenshots", "id": made["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(raw).hexdigest()},
    }})
    print(f"screenshot uploaded for {iap_id}")


def sync(screenshot):
    data, ts = tiers()
    asc = Asc()
    have = existing(asc)
    territories = [x["id"] for x in asc.pages("/v1/territories?limit=200")]
    problems = []
    for t in ts:
        iap_id = ensure_product(asc, t, have)
        steps = [lambda: localize(asc, iap_id, t), lambda: ensure_price(asc, iap_id, t, data["base_territory"]), lambda: ensure_availability(asc, iap_id, territories)]
        if screenshot:
            steps.append(lambda: ensure_screenshot(asc, iap_id, screenshot))
        for step in steps:
            try:
                step()
            except AscError as e:
                # One refused step (an unsigned agreement above all) must not stop the others.
                code = re.search(r'"code" : "([^"]+)"', str(e))
                problems.append(f"{str(e).split(' {')[0]} {code.group(1) if code else ''}")
    status()
    if problems:
        print("\nsteps that App Store Connect refused:")
        for x in dict.fromkeys(problems):
            print(" ", x)
        raise SystemExit(3)


def status():
    data, ts = tiers()
    asc = Asc()
    have = existing(asc)
    print(f"{'product id':36} {'state':28} {'price':>8} screenshot")
    missing = 0
    for t in ts:
        p = have.get(t["product_id"])
        if not p:
            print(f"{t['product_id']:36} {'MISSING':28}")
            missing += 1
            continue
        iap_id = p["id"]
        state = p["attributes"].get("state")
        price = "-"
        try:
            sched = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/iapPriceSchedule", missing_ok=True)
            mp = asc.call("GET", f"/v1/inAppPurchasePriceSchedules/{sched['data']['id']}/manualPrices?include=inAppPurchasePricePoint")
            price = mp["included"][0]["attributes"]["customerPrice"]
        except (SystemExit, KeyError, IndexError, TypeError):
            pass
        shot = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/appStoreReviewScreenshot", missing_ok=True)
        has = ((shot.get("data") or {}).get("attributes") or {}).get("assetDeliveryState", {}).get("state", "none")
        print(f"{t['product_id']:36} {state:28} {price:>8} {has}")
    if missing:
        raise SystemExit(f"{missing} products missing")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", choices=["storekit", "sync", "status"])
    ap.add_argument("--screenshot")
    a = ap.parse_args()
    if a.cmd == "storekit":
        storekit()
    elif a.cmd == "sync":
        sync(a.screenshot)
    else:
        status()


if __name__ == "__main__":
    sys.exit(main())
