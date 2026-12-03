#!/usr/bin/env python3
"""Loopback-only HTTPS CONNECT helper, reached through adb reverse tcp:8888.

Standard library only. No TLS interception and no request/body/activation-code logging.
"""
import select
import socket
import socketserver
from urllib.parse import urlsplit


class ConnectHandler(socketserver.BaseRequestHandler):
    def handle(self):
        upstream = None
        try:
            self.request.settimeout(20)
            raw = b''
            while b'\r\n\r\n' not in raw:
                chunk = self.request.recv(4096)
                if not chunk:
                    return
                raw += chunk
                if len(raw) > 16384:
                    self.request.sendall(b'HTTP/1.1 431 Request Header Fields Too Large\r\n\r\n')
                    return
            head, pending = raw.split(b'\r\n\r\n', 1)
            method, authority, version = head.split(b'\r\n', 1)[0].decode('ascii').split(' ')
            target = urlsplit('//' + authority)
            if method != 'CONNECT' or not version.startswith('HTTP/1.'):
                self.request.sendall(b'HTTP/1.1 405 Method Not Allowed\r\n\r\n')
                return
            if (not target.hostname or target.port != 443 or target.username is not None
                    or target.path or target.query or target.fragment):
                self.request.sendall(b'HTTP/1.1 403 Forbidden\r\n\r\n')
                return
            upstream = socket.create_connection((target.hostname, 443), timeout=20)
            self.request.sendall(b'HTTP/1.1 200 Connection Established\r\n\r\n')
            if pending:
                upstream.sendall(pending)
            self.request.settimeout(30)
            upstream.settimeout(30)
            while True:
                readable, _, _ = select.select([self.request, upstream], [], [], 90)
                if not readable:
                    return
                for source in readable:
                    data = source.recv(65536)
                    if not data:
                        return
                    (upstream if source is self.request else self.request).sendall(data)
        except (OSError, ValueError, UnicodeError):
            try:
                if upstream is None:
                    self.request.sendall(b'HTTP/1.1 502 Bad Gateway\r\n\r\n')
            except OSError:
                pass
        finally:
            if upstream is not None:
                upstream.close()


class ProxyServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    with ProxyServer(('127.0.0.1', 8888), ConnectHandler) as server:
        print('QManager eSIM proxy ready on 127.0.0.1:8888. Keep this window open.', flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
