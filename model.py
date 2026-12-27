#!/usr/bin/env python3
"""A stand-in for a model, version 3: it answers a chat in the OpenAI shape, streamed, on 127.0.0.1:8765.

A line that ends "RUN: <command>" in the last thing the user said is answered with one call of the tool `run`,
one that ends "CALL: <id> <tool> <arguments>" with that call, a tool's result with that result as the text, and
anything else with "ok". It also serves two pages, /page and /sign, and says of each visit whether a cookie came along.
"""
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from socketserver import TCPServer

MARK = "RUN: "
CALL = "CALL: "
PAGE = "<title>page</title><p id=p></p><script>p.textContent = 'drawn-' + (40 + 2)</script>"


def text(message):
    body = message.get("content") or ""
    return body if isinstance(body, str) else "\n".join(p.get("text", "") for p in body)


def answer(messages):
    """The one delta that answers these messages, and why it ends."""
    if messages[-1]["role"] == "tool":
        return {"content": text(messages[-1])}, "stop"
    said = [m for m in messages if m["role"] == "user"][-1:]
    lines = [line for m in said for line in text(m).splitlines() if MARK in line or CALL in line]
    if not lines:
        return {"content": "ok"}, "stop"
    if CALL in lines[-1]:
        ident, tool, arguments = lines[-1].split(CALL, 1)[1].split(" ", 2)
    else:
        ident, tool, arguments = "call_1", "run", json.dumps({"command": lines[-1].split(MARK, 1)[1]})
    call = {"name": tool, "arguments": arguments}
    return {"tool_calls": [{"index": 0, "id": ident, "type": "function", "function": call}]}, "tool_calls"


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in ("/page", "/sign"):
            return self.send_error(404)
        came = "came back" if "visit=1" in self.headers.get("Cookie", "") else "none"
        print(f"{self.path} cookie {came}", flush=True)
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        if self.path == "/sign":
            self.send_header("Set-Cookie", "visit=1; Max-Age=86400; Path=/sign")
        self.end_headers()
        self.wfile.write((PAGE if self.path == "/page" else f"<title>sign</title><p>the cookie: {came}</p>").encode())

    def do_POST(self):
        delta, end = answer(json.loads(self.rfile.read(int(self.headers["Content-Length"])))["messages"])
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for d, why in (delta, None), ({}, end):
            chunk = {"choices": [{"index": 0, "delta": d, "finish_reason": why}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
        self.wfile.write(b"data: [DONE]\n\n")


class Server(ThreadingHTTPServer):
    # The library's own looks up the name of 127.0.0.1 as it binds, which can take longer than a Mac's row waits.
    def server_bind(self):
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


server = Server(("127.0.0.1", 8765), Handler)
print("model.py 3 listens", flush=True)
server.serve_forever()
