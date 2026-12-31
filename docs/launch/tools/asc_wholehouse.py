#!/usr/bin/env python3
"""Whole House, the one-time purchase, in App Store Connect.

Run on the Mac, where the API key and asc.py live in ~/.appstoreconnect:

    python3 asc_wholehouse.py status
    python3 asc_wholehouse.py create                 # product, en-US text, $15.99 US, US only
    python3 asc_wholehouse.py screenshot paywall.png # the review screenshot
    python3 asc_wholehouse.py status

Every step looks before it writes, so running it twice changes nothing the second time.
It never submits anything for review and never touches the yearly plans.
"""
import hashlib
import os
import sys
import urllib.request

sys.path.insert(0, os.path.expanduser("~/.appstoreconnect"))
import asc  # noqa: E402  (asc.call(method, path, body, params) -> (status, json))

APP = "6830418364"
PRODUCT_ID = "io.kismetstudio.lantern.wholehouse"
REFERENCE_NAME = "Whole House"
DISPLAY_NAME = "Whole House"                                  # 30 characters at most
DESCRIPTION = "Everyone in your home, unlimited supplies."    # 45 characters at most
US_PRICE = "15.99"
REVIEW_NOTE = (
    "Lantern 1.1 replaces its yearly subscriptions with this single non-consumable. "
    "To see it: add a second person on the Home tab, or open Settings, Your plan, Unlock Whole House. "
    "Existing subscribers keep their plan; the app still honors those product IDs."
)


def show(label, status, body):
    errors = (body or {}).get("errors") if isinstance(body, dict) else None
    print(f"{label}: {status}" + (f" {errors}" if errors else ""))
    return 200 <= status < 300


def find():
    status, body = asc.call("GET", f"/v1/apps/{APP}/inAppPurchasesV2",
                            None, {"filter[productId]": PRODUCT_ID, "limit": "10"})
    if status != 200:
        show("find", status, body)
        sys.exit(1)
    for item in body.get("data", []):
        if item["attributes"].get("productId") == PRODUCT_ID:
            return item
    return None


def create():
    assert len(DISPLAY_NAME) <= 30 and len(DESCRIPTION) <= 45
    iap = find()
    if iap is None:
        status, body = asc.call("POST", "/v2/inAppPurchases", {"data": {
            "type": "inAppPurchases",
            "attributes": {
                "name": REFERENCE_NAME,
                "productId": PRODUCT_ID,
                "inAppPurchaseType": "NON_CONSUMABLE",
                "reviewNote": REVIEW_NOTE,
                "familySharable": True,
            },
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}},
        }})
        if not show("create product", status, body):
            sys.exit(1)
        iap = body["data"]
    else:
        print("product exists:", iap["id"], iap["attributes"].get("state"))
    iap_id = iap["id"]

    # en-US name and description
    status, body = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations")
    locales = [l["attributes"]["locale"] for l in (body or {}).get("data", [])] if status == 200 else []
    if "en-US" not in locales:
        status, body = asc.call("POST", "/v1/inAppPurchaseLocalizations", {"data": {
            "type": "inAppPurchaseLocalizations",
            "attributes": {"locale": "en-US", "name": DISPLAY_NAME, "description": DESCRIPTION},
            "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}}},
        }})
        show("en-US text", status, body)
    else:
        print("en-US text exists")

    # United States only, like the app
    status, body = asc.call("POST", "/v1/inAppPurchaseAvailabilities", {"data": {
        "type": "inAppPurchaseAvailabilities",
        "attributes": {"availableInNewTerritories": False},
        "relationships": {
            "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
            "availableTerritories": {"data": [{"type": "territories", "id": "USA"}]},
        },
    }})
    show("availability, US only", status, body)

    # $15.99 in the US
    status, body = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/pricePoints",
                            None, {"filter[territory]": "USA", "limit": "200"})
    if status != 200:
        show("price points", status, body)
        sys.exit(1)
    point = next((p for p in body["data"] if p["attributes"].get("customerPrice") == US_PRICE), None)
    if point is None:
        print(f"no US price point at {US_PRICE}; nothing priced")
        sys.exit(1)
    status, body = asc.call("POST", "/v1/inAppPurchasePriceSchedules", {
        "data": {
            "type": "inAppPurchasePriceSchedules",
            "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
                "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${price1}"}]},
            },
        },
        "included": [{
            "type": "inAppPurchasePrices",
            "id": "${price1}",
            "attributes": {"startDate": None},
            "relationships": {
                "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}},
                "inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": point["id"]}},
            },
        }],
    })
    show(f"price ${US_PRICE} US", status, body)


def screenshot(path):
    iap = find()
    if iap is None:
        print("no product yet: run create first")
        sys.exit(1)
    iap_id = iap["id"]
    data = open(path, "rb").read()
    status, body = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/appStoreReviewScreenshot")
    if status == 200 and body.get("data"):
        old = body["data"]["id"]
        status, body = asc.call("DELETE", f"/v1/inAppPurchaseAppStoreReviewScreenshots/{old}")
        show("remove old screenshot", status, body)
    status, body = asc.call("POST", "/v1/inAppPurchaseAppStoreReviewScreenshots", {"data": {
        "type": "inAppPurchaseAppStoreReviewScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
        "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}}},
    }})
    if not show("reserve screenshot", status, body):
        sys.exit(1)
    shot = body["data"]
    for op in shot["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
        for h in op.get("requestHeaders", []):
            req.add_header(h["name"], h["value"])
        with urllib.request.urlopen(req) as r:
            print("upload part:", r.status)
    status, body = asc.call("PATCH", f"/v1/inAppPurchaseAppStoreReviewScreenshots/{shot['id']}", {"data": {
        "type": "inAppPurchaseAppStoreReviewScreenshots",
        "id": shot["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()},
    }})
    show("commit screenshot", status, body)


def status_report():
    iap = find()
    if iap is None:
        print("Whole House does not exist in App Store Connect yet")
        return
    a = iap["attributes"]
    print("id", iap["id"], "| state", a.get("state"), "| type", a.get("inAppPurchaseType"),
          "| family sharing", a.get("familySharable"))
    iap_id = iap["id"]
    s, b = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations")
    for l in (b or {}).get("data", []) if s == 200 else []:
        print("text", l["attributes"]["locale"], "|", l["attributes"].get("name"), "|",
              l["attributes"].get("description"), "|", l["attributes"].get("state"))
    s, b = asc.call("GET", f"/v1/inAppPurchasePriceSchedules/{iap_id}/manualPrices",
                    None, {"include": "inAppPurchasePricePoint,territory", "limit": "50"})
    if s == 200:
        for inc in b.get("included", []):
            if inc["type"] == "inAppPurchasePricePoints":
                print("price", inc["attributes"].get("customerPrice"), "| proceeds", inc["attributes"].get("proceeds"))
    else:
        show("prices", s, b)
    s, b = asc.call("GET", f"/v2/inAppPurchases/{iap_id}/appStoreReviewScreenshot")
    if s == 200 and b.get("data"):
        print("review screenshot", b["data"]["attributes"].get("fileName"),
              (b["data"]["attributes"].get("assetDeliveryState") or {}).get("state"))
    else:
        print("review screenshot: none")


if __name__ == "__main__":
    step = sys.argv[1] if len(sys.argv) > 1 else "status"
    if step == "create":
        create()
        status_report()
    elif step == "screenshot":
        screenshot(sys.argv[2])
        status_report()
    else:
        status_report()
