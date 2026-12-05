#!/usr/bin/env python3
"""Developer-only Firefox Native Messaging relay. No network, logs, or standalone provider."""

import json
import os
import socket
import stat
import struct
import sys
from pathlib import Path

EXTENSION = "zen-companion@oops.mrwn"
MAX = 131_072


def read_request(stream):
    header = stream.read(4)
    if len(header) != 4:
        raise ValueError("invalid native message")
    size = struct.unpack("=I", header)[0]
    if not 0 < size <= MAX:
        raise ValueError("native message exceeds cap")
    payload = stream.read(size)
    if len(payload) != size:
        raise ValueError("incomplete native message")
    request = json.loads(payload)
    if not isinstance(request, dict) or set(request) != {"version", "source"} or request["version"] != 1:
        raise ValueError("invalid request")
    source = request["source"]
    if not isinstance(source, str) or not source.strip() or len(source.encode("utf-16-le")) // 2 > 20_000:
        raise ValueError("invalid source")
    return payload


def forward(payload, path):
    directory = path.parent.lstat()
    endpoint = path.lstat()
    if (
        directory.st_uid != os.getuid()
        or endpoint.st_uid != os.getuid()
        or not stat.S_ISDIR(directory.st_mode)
        or directory.st_mode & 0o077
        or not stat.S_ISSOCK(endpoint.st_mode)
    ):
        raise ValueError("private app socket unavailable")
    with socket.socket(socket.AF_UNIX) as connection:
        connection.settimeout(45)
        connection.connect(str(path))
        connection.sendall(struct.pack("!I", len(payload)) + payload)
        with connection.makefile("rb") as stream:
            header = stream.read(4)
            if len(header) != 4:
                raise ValueError("invalid app response")
            size = struct.unpack("!I", header)[0]
            if not 0 < size <= MAX:
                raise ValueError("app response exceeds cap")
            response = stream.read(size)
            if len(response) != size:
                raise ValueError("incomplete app response")
            return response


def main():
    try:
        # Gecko supplies the invoking extension ID. Its host manifest also fixes allowed_extensions.
        if len(sys.argv) != 3 or sys.argv[2] != EXTENSION:
            raise ValueError("unapproved extension")
        config = Path(__file__).with_name("zen-dev.json")
        path = Path(json.loads(config.read_text())["socket"])
        if not path.is_absolute():
            raise ValueError("absolute socket path required")
        result = forward(read_request(sys.stdin.buffer), path)
    except (OSError, ValueError, TypeError, KeyError):
        result = b'{"ok":false}'
    sys.stdout.buffer.write(struct.pack("=I", len(result)) + result)
    sys.stdout.buffer.flush()


if __name__ == "__main__":
    main()
