"""Works out the monthly payment on a loan."""
import json
import math
import signal
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

PAGE = Path(__file__).with_name("page.html").read_bytes()


def monthly_payment(amount, rate, months):
    if not 0 < amount <= 1_000_000_000:
        raise ValueError("amount must be above 0 and at most 1000000000")
    if not 0 <= rate <= 100:
        raise ValueError("rate must be between 0 and 100")
    if not 1 <= months <= 600:
        raise ValueError("months must be between 1 and 600")
    r = rate / 100 / 12
    if r == 0:
        return round(amount / months, 2)
    # expm1 and log1p stay accurate for very small rates
    return round(amount * r / -math.expm1(-months * math.log1p(r)), 2)


def respond(path):
    url = urlsplit(path)
    if url.path == "/":
        return 200, PAGE
    if url.path != "/payment":
        return 404, {"error": "not found"}
    query = parse_qs(url.query)
    try:
        amount = float(query["amount"][0])
        rate = float(query["rate"][0])
        months = int(query["months"][0])
    except (KeyError, ValueError):
        return 400, {"error": "amount, rate and months are required and must be numbers"}
    try:
        return 200, {"monthly_payment": monthly_payment(amount, rate, months)}
    except ValueError as error:
        return 400, {"error": str(error)}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        status, body = respond(self.path)
        is_page = isinstance(body, bytes)
        data = body if is_page else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8" if is_page else "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    # Stop quickly when Kubernetes asks
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    ThreadingHTTPServer(("", 8080), Handler).serve_forever()
