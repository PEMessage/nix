#!/usr/bin/env python3
"""Resolve an official Microsoft Windows 11 ISO download URL.

Microsoft's software-download-connector API is protected by Sentinel, so this
reproduces the browser handshake performed by the download page:

  1. Open the locale download page.
  2. Whitelist a session with vlscppe.
  3. Answer the ov-df challenge.
  4. Look up the language SKU and request its signed download link.

Requires curl_cffi for Chrome's TLS fingerprint. Prints the URL on stdout.
"""
import re
import sys
import time
import uuid

from curl_cffi import requests as creq

PAGE_TEMPLATE = "https://www.microsoft.com/{locale}/software-download/windows11"
CONNECTOR_API = "https://www.microsoft.com/software-download-connector/api/"
ORG_ID = "y6jn8c31"
CHALLENGE_INSTANCE_ID = "560dc9f3-1aa5-4a2f-b63c-9e18f8d0e175"
CONNECTOR_PROFILE = "606624d44113"
JSON_HEADERS = {
    "Accept": "application/json, text/plain, */*",
    "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
}


class SentinelRejected(RuntimeError):
    """Microsoft's anti-bot layer rejected this IP; retrying immediately makes it worse."""


def check_errors(response):
    """Raise on API errors, distinguishing Sentinel rate limiting."""
    errors = response.get("Errors") or (
        response.get("ValidationContainer") or {}
    ).get("Errors")
    if not errors:
        return
    message = str(errors)
    if "Sentinel" in message:
        raise SentinelRejected(
            "Microsoft rate-limited this IP after repeated ISO link requests. "
            "Wait ~10-15 minutes and run again, use another network/egress IP, "
            "or set iso = \"/path/to/Win11.iso\" (or a direct URL) in "
            "aspects/desktop/guesthouse/win11-amd-gpu.nix."
        )
    raise RuntimeError(message)


def handshake(page):
    """Return a browser-like session and its session id."""
    session = creq.Session(impersonate="chrome")
    session_id = str(uuid.uuid4())

    session.get(page, timeout=60)
    session.get(
        f"https://vlscppe.microsoft.com/tags?org_id={ORG_ID}"
        f"&session_id={session_id}",
        timeout=60,
        allow_redirects=False,
    )
    challenge = session.get(
        f"https://ov-df.microsoft.com/mdt.js?instanceId={CHALLENGE_INSTANCE_ID}"
        f"&PageId=si&session_id={session_id}",
        timeout=60,
        allow_redirects=False,
    )
    token = re.search(r"[?&]w=([A-F0-9]+)", challenge.text)
    ticks = re.search(r'rticks="?\+?(\d+)', challenge.text)
    if not token or not ticks:
        raise RuntimeError("ov-df handshake failed")

    session.get(
        f"https://ov-df.microsoft.com/?session_id={session_id}"
        f"&CustomerId={CHALLENGE_INSTANCE_ID}&PageId=si&w={token.group(1)}"
        f"&mdt={int(time.time() * 1000)}&rticks={ticks.group(1)}",
        timeout=60,
        allow_redirects=False,
    )
    return session, session_id


def list_skus(session, session_id, edition, locale):
    """Return the language SKUs offered for the requested product edition."""
    response = session.get(
        f"{CONNECTOR_API}getskuinformationbyproductedition"
        f"?profile={CONNECTOR_PROFILE}&ProductEditionId={edition}"
        f"&SKU=undefined&friendlyFileName=undefined"
        f"&Locale={locale}&sessionID={session_id}",
        headers=JSON_HEADERS,
        timeout=60,
    ).json()
    check_errors(response)
    return response.get("Skus", [])


def pick_sku(skus, language):
    """Find the single SKU matching the configured language."""
    wanted = language.strip().lower()
    matches = [
        sku
        for sku in skus
        if (sku.get("Language") or "").lower() == wanted
    ]
    if not matches:
        matches = [
            sku
            for sku in skus
            if wanted in (sku.get("Language") or "").lower()
        ]
    if len(matches) != 1:
        raise RuntimeError(f"expected one SKU for {language!r}, got {len(matches)}")
    return matches[0]["Id"]


def request_link(session, session_id, sku, locale, page):
    """Return the signed ISO download URL for the SKU."""
    response = session.get(
        f"{CONNECTOR_API}GetProductDownloadLinksBySku"
        f"?profile={CONNECTOR_PROFILE}&ProductEditionId=undefined"
        f"&SKU={sku}&friendlyFileName=undefined"
        f"&Locale={locale}&sessionID={session_id}",
        headers={**JSON_HEADERS, "Referer": page},
        timeout=60,
    ).json()
    options = response.get("ProductDownloadOptions") or []
    if not options:
        check_errors(response)
        raise RuntimeError(f"no download options returned: {response!r}")
    return options[0]["Uri"]


def resolve_download_url(page, edition, language, locale):
    """Try up to three fresh handshakes; Sentinel rejections are transient."""
    last_error = None
    for attempt in range(3):
        try:
            session, session_id = handshake(page)
            skus = list_skus(session, session_id, edition, locale)
            sku = pick_sku(skus, language)
            # A short pause between the two API calls matches the browser and
            # seems to make Sentinel less likely to reject the request.
            time.sleep(3)
            return request_link(session, session_id, sku, locale, page)
        except SentinelRejected:
            raise
        except Exception as err:
            last_error = err
            if attempt < 2:
                print(f"retrying after: {err}", file=sys.stderr)
                time.sleep(3)
    raise last_error


def main():
    locale = sys.argv[1] if len(sys.argv) > 1 else "zh-cn"
    language = sys.argv[2] if len(sys.argv) > 2 else "chinese (simplified)"
    edition = sys.argv[3] if len(sys.argv) > 3 else "3813"
    page = PAGE_TEMPLATE.format(locale=locale)
    try:
        print(resolve_download_url(page, edition, language, locale))
    except SentinelRejected as err:
        print(f"error: {err}", file=sys.stderr)
        sys.exit(3)


if __name__ == "__main__":
    main()
