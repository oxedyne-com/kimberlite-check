#!/usr/bin/env python3
"""Speaks to Kimberlite on its own socket, version 1, and prints every error it answers, with the time that took.

    peer.py <socket> who                        who it takes this program for: exit 0 once it has said so
    peer.py <socket> say <chat> <text> [card]   a prompt for a chat, or the answer to its card: exit 1 if refused
    peer.py <socket> stop <chat>                stops a chat's turn: the same
"""
import json
import os
import socket
import sys
import time

path, what, *rest = sys.argv[1:]
if what == "who":
    frame = {"op": "who"}  # no such frame, and the refusal says who sent it
elif what == "say":
    frame = {"op": "prompt", "id": f"check{os.getpid()}", "chat": rest[0], "text": rest[1]}
    frame.update({"card": rest[2]} if len(rest) > 2 else {})
else:
    frame = {"op": what, "chat": rest[0]}

s = socket.socket(socket.AF_UNIX)
s.settimeout(10)
began = time.monotonic()
s.connect(path)
s.sendall((json.dumps(frame) + "\n").encode())
end = began + (10 if what == "who" else 2)
got, refused = b"", False
while time.monotonic() < end and not refused:
    s.settimeout(max(0.01, end - time.monotonic()))
    try:
        more = s.recv(65536)
    except socket.timeout:
        break
    if not more:
        print("the connection was closed")
        sys.exit(1)
    *lines, got = (got + more).split(b"\n")
    for line in lines:
        said = json.loads(line)
        if said.get("op") == "err":
            print(said.get("why"))
            print(f"took {int((time.monotonic() - began) * 1000)} ms")
            refused = True
sys.exit(refused != (what == "who"))
