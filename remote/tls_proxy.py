#!/usr/bin/env python3
"""
TLS front end for the sBitx web server.

Phones and tablets refuse to give a web page the microphone unless the page
arrived over https, so the remote page cannot transmit without this.

nginx would normally do the job, but this radio runs Raspbian Buster whose
package archive is no longer reachable, so nothing can be installed. This
uses only the Python standard library, which is already on the radio.

It terminates TLS and forwards the raw bytes to the radio's own web server
on 127.0.0.1:8080. Because it forwards bytes rather than parsing HTTP, the
WebSocket upgrade and the audio frames that follow pass through untouched -
which is the part an HTTP-aware proxy usually gets wrong.

    python3 tls_proxy.py --cert sbitx.crt --key sbitx.key
"""

import argparse
import os
import select
import socket
import ssl
import sys
import threading

BUF = 65536


def pump(a, b, stop):
    """Copy one direction until either side closes."""
    try:
        while not stop.is_set():
            r, _, _ = select.select([a], [], [], 0.5)
            if not r:
                continue
            data = a.recv(BUF)
            if not data:
                break
            b.sendall(data)
    except (OSError, ssl.SSLError):
        pass
    finally:
        stop.set()


def handle(client, upstream_host, upstream_port):
    server = None
    try:
        server = socket.create_connection((upstream_host, upstream_port), timeout=10)
        server.settimeout(None)
        client.settimeout(None)
        stop = threading.Event()
        t = threading.Thread(target=pump, args=(client, server, stop), daemon=True)
        t.start()
        pump(server, client, stop)
        t.join(timeout=2)
    except Exception:
        pass
    finally:
        for s in (client, server):
            try:
                if s:
                    s.close()
            except OSError:
                pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--listen", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8443)
    ap.add_argument("--upstream-host", default="127.0.0.1")
    ap.add_argument("--upstream-port", type=int, default=8080)
    ap.add_argument("--cert", required=True)
    ap.add_argument("--key", required=True)
    a = ap.parse_args()

    for f in (a.cert, a.key):
        if not os.path.exists(f):
            sys.stderr.write("missing %s\n" % f)
            return 2

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(a.cert, a.key)
    # Buster ships an older OpenSSL; let it negotiate what it has rather than
    # demanding a version it may not support.
    try:
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    except (AttributeError, ValueError):
        pass

    ls = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ls.bind((a.listen, a.port))
    ls.listen(32)
    sys.stderr.write("tls_proxy: https://%s:%d -> %s:%d\n"
                     % (a.listen, a.port, a.upstream_host, a.upstream_port))
    sys.stderr.flush()

    while True:
        try:
            raw, _addr = ls.accept()
        except OSError:
            continue
        try:
            # A browser meeting a self-signed certificate for the first time
            # aborts the handshake until the user accepts it. That must not
            # take the proxy down with it.
            tls = ctx.wrap_socket(raw, server_side=True)
        except (ssl.SSLError, OSError):
            try:
                raw.close()
            except OSError:
                pass
            continue
        threading.Thread(target=handle,
                         args=(tls, a.upstream_host, a.upstream_port),
                         daemon=True).start()


if __name__ == "__main__":
    sys.exit(main() or 0)
