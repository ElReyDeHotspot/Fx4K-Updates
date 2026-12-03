"""Build the reproducible downloadable workstation proxy kit."""
from pathlib import Path
import zipfile

BASE = Path(__file__).resolve().parent


def build():
    target = BASE / 'runtime/www/tools/esim-workstation-proxy.zip'
    target.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(target, 'w', compression=zipfile.ZIP_DEFLATED) as out:
        for name in ['Start-eSIM-Proxy.cmd', 'connect_proxy.py', 'README.txt']:
            item = zipfile.ZipInfo(name, date_time=(2026, 12, 2, 0, 0, 0))
            item.compress_type = zipfile.ZIP_DEFLATED
            content = (BASE / 'workstation' / name).read_bytes().replace(b'\r\n', b'\n')
            if name.endswith('.cmd'):
                content = content.replace(b'\n', b'\r\n')
            out.writestr(item, content)
    print(target.name)


if __name__ == '__main__':
    build()
