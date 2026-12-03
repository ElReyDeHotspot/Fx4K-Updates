"""Exercise HTTP CONNECT with local socket pairs only; no external network."""
import importlib.util
from pathlib import Path
import socket
import threading
import unittest
from unittest.mock import patch

BASE = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('esim_proxy', BASE/'workstation/connect_proxy.py')
proxy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(proxy)


class ProxyTest(unittest.TestCase):
    def invoke(self, request, connect=None):
        client, handler = socket.socketpair()
        client.settimeout(3)
        self.addCleanup(client.close)
        def run():
            with patch.object(proxy.socket, 'create_connection', connect) if connect else patch.object(proxy.socket, 'create_connection', side_effect=AssertionError('Unexpected upstream')):
                try:
                    proxy.ConnectHandler(handler, ('127.0.0.1',1234), None)
                finally:
                    handler.close()
        thread=threading.Thread(target=run,daemon=True);thread.start()
        client.sendall(request)
        return client,thread

    def test_methods_and_ports_rejected(self):
        for request,code in [(b'GET / HTTP/1.1\r\n\r\n',b'405'),(b'CONNECT example.com:80 HTTP/1.1\r\n\r\n',b'403'),(b'CONNECT user:pass@example.com:443 HTTP/1.1\r\n\r\n',b'403')]:
            client,thread=self.invoke(request)
            self.assertIn(code,client.recv(4096));thread.join(3)

    def test_connect_tunnels_without_changing_bytes(self):
        upstream,peer=socket.socketpair();peer.settimeout(3)
        self.addCleanup(peer.close)
        def connect(target,timeout):
            self.assertEqual(target,('smdp.example',443))
            return upstream
        client,thread=self.invoke(b'CONNECT smdp.example:443 HTTP/1.1\r\nHost: smdp.example:443\r\n\r\n',connect)
        self.assertIn(b'200 Connection Established',client.recv(4096))
        secret=b'opaque-TLS-record-with-private-activation-code'
        client.sendall(secret)
        self.assertEqual(peer.recv(4096),secret)
        peer.sendall(b'opaque-server-reply')
        self.assertEqual(client.recv(4096),b'opaque-server-reply')
        client.close();thread.join(3)

    def test_downloadable_kit_matches_reviewed_source(self):
        import zipfile
        with zipfile.ZipFile(BASE/'runtime/www/tools/esim-workstation-proxy.zip') as kit:
            self.assertEqual(set(kit.namelist()),{'Start-eSIM-Proxy.cmd','connect_proxy.py','README.txt'})
            for name in kit.namelist():
                self.assertEqual(kit.read(name).replace(b'\r\n',b'\n'),(BASE/'workstation'/name).read_bytes().replace(b'\r\n',b'\n'))
        self.assertIn("('127.0.0.1', 8888)",(BASE/'workstation/connect_proxy.py').read_text())
        self.assertIn('reverse tcp:8888 tcp:8888',(BASE/'workstation/Start-eSIM-Proxy.cmd').read_text())


if __name__=='__main__':
    unittest.main()
