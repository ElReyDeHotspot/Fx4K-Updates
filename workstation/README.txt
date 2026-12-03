QManager eSIM workstation proxy

1. Extract every file in this ZIP to the same folder on Windows.
2. Install Python 3 and Android platform-tools. Alternatively put adb.exe and
   its platform-tools DLLs beside Start-eSIM-Proxy.cmd.
3. Connect the router with USB ADB enabled and authorized. The PC needs Internet.
4. Run Start-eSIM-Proxy.cmd. If several devices are connected, run it from a
   terminal with the intended serial: Start-eSIM-Proxy.cmd SERIAL.
5. In QManager's eSIM card select Workstation USB proxy, then Check proxy.
6. Download the profile and keep the helper window open until it finishes.

The helper binds only 127.0.0.1:8888 and adb reverse makes it available at the
same address on the selected router. It tunnels HTTPS CONNECT to port 443
without decrypting TLS. It does not log activation codes or payloads. It does
not expose a proxy on the PC's LAN interface. No Python or Windows program
is installed or launched by the modem update itself.

Press Ctrl-C to stop. To remove forwarding manually:
adb -s SERIAL reverse --remove tcp:8888

For Linux/macOS, run python3 connect_proxy.py in one terminal, and
adb -s SERIAL reverse tcp:8888 tcp:8888 in another, then use the same QManager
download-route setting. Keep both USB and the proxy available until completion.
