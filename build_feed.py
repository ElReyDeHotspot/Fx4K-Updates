"""Build a signed OpenWrt feed from a CustomGUI Inseego runtime archive."""
import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tarfile


BASE = Path(__file__).resolve().parent
PLATFORM = 'FX4210 2.27.1 SVN 7'
ARCH = 'aarch64_cortex-a53'
PACKAGE = 'qmanager-inseego'


def digest(value):
    return hashlib.sha256(value).hexdigest()


def archive(files):
    output = io.BytesIO()
    with gzip.GzipFile(fileobj=output, mode='wb', mtime=0) as compressed:
        with tarfile.open(fileobj=compressed, mode='w') as tar:
            for name, content, mode in files:
                member = tarfile.TarInfo('./' + name)
                member.mode = mode
                member.size = len(content)
                tar.addfile(member, io.BytesIO(content))
    return output.getvalue()


def validate(runtime, manifest):
    value = json.loads(manifest.read_text(encoding='utf-8'))
    match = re.fullmatch(r'(\d+\.\d+\.\d+)-inseego\.(\d+)', value['fork'])
    if not match or value['platform'] != PLATFORM or digest(runtime.read_bytes()) != value['sha256']:
        raise ValueError('Runtime manifest, platform or hash did not match.')
    names = set()
    total = 0
    with tarfile.open(runtime, 'r:gz') as tar:
        for member in tar:
            path = PurePosixPath(member.name)
            if (not member.isfile() or path.as_posix() != member.name
                    or path.is_absolute() or '..' in path.parts
                    or not re.fullmatch(r'[A-Za-z0-9_./@+\-]+', member.name)
                    or path.parts[0] in ('config', 'state', 'settings', 'vendor')
                    or member.name in names):
                raise ValueError('Unexpected archive member ' + member.name)
            names.add(member.name)
            total += member.size
    if len(names) != value['files'] or not {'QMI-INSEEGO-1','service.sh','www/health.txt'} <= names:
        raise ValueError('The archive does not contain the expected CustomGUI runtime.')
    return f'{match[1]}+inseego.{match[2]}', value['sha256'], total


def build(args):
    version, sha, total = validate(args.runtime, args.manifest)
    if args.revision < 1:
        raise ValueError('Package revision must be positive.')
    version = f'{version}-{args.revision}'
    name = f'{PACKAGE}_{version}_{ARCH}.ipk'
    target = args.output
    target.mkdir(parents=True, exist_ok=True)
    previous = '-'
    delta = None
    if args.previous_runtime:
        prev_version, prev_sha, _ = validate(args.previous_runtime, args.previous_manifest)
        def version_parts(text, revision):
            match = re.fullmatch(r'(\d+)\.(\d+)\.(\d+)\+inseego\.(\d+)', text)
            if not match:
                raise ValueError('Unexpected package version format')
            return tuple(map(int, match.groups())) + (revision,)
        if version_parts(version.rsplit('-', 1)[0], args.revision) <= version_parts(prev_version, args.previous_revision):
            raise ValueError('An update must be newer than its predecessor')
        previous = f'{prev_version}-{args.previous_revision} {prev_sha}'
        accepted = [previous]
        for entry in getattr(args, 'additional_previous', []):
            match = re.fullmatch(r'(\d+\.\d+\.\d+\+inseego\.\d+)-(\d+) ([0-9a-f]{64})', entry)
            if not match or version_parts(match[1], int(match[2])) >= version_parts(version.rsplit('-', 1)[0], args.revision):
                raise ValueError('Additional predecessor must name an older exact version and SHA-256')
            if entry in accepted:
                raise ValueError('Duplicate predecessor')
            accepted.append(entry)
        previous = '\n'.join(accepted)
        with tarfile.open(args.previous_runtime, 'r:gz') as old:
            previous_hashes = {m.name: digest(old.extractfile(m).read()) for m in old}
        with tarfile.open(args.runtime, 'r:gz') as new:
            if not previous_hashes.keys() <= {m.name for m in new.getmembers()}:
                raise ValueError('This delta builder cannot remove runtime files.')
            changes = []
            for member in new.getmembers():
                content = new.extractfile(member).read()
                if digest(content) != previous_hashes.get(member.name):
                    changes.append((member.name, content, member.mode))
        if not changes:
            raise ValueError('No changed files. Use the baseline only to enroll the existing version.')
        total = sum(len(content) for _, content, _ in changes)
        delta = archive(changes)
    worker = (BASE / 'apply-qmanager.sh').read_text(encoding='utf-8')
    worker = worker.replace('@VERSION@', version).replace('@SHA@', sha).replace('@SIZE@', str(total))
    worker = worker.replace('@PREVIOUS@', previous).replace('@DELTA@', digest(delta) if delta else '-')
    files = [('data/.fx4k-updates/apply-qmanager.sh', worker.encode(), 0o700)]
    if delta:
        files.append(('data/.fx4k-updates/incoming.tar.gz', delta, 0o600))
    control = (
        f'Package: {PACKAGE}\nVersion: {version}\nArchitecture: {ARCH}\n'
        f'Installed-Size: {sum(len(content) for _, content, _ in files)}\nSection: admin\nPriority: optional\n'
        'Maintainer: ElReyDeHotspot\n'
        'Description: Signed runtime updates for an enrolled Inseego FX4210 CustomGUI installation.\n'
    )
    postinst = ('#!/bin/sh\nset -eu\n[ -z "${IPKG_INSTROOT:-}" ] || exit 0\n'
                'exec /bin/sh /data/.fx4k-updates/apply-qmanager.sh\n')
    preinst = ('#!/bin/sh\nset -eu\n[ -z "${IPKG_INSTROOT:-}" ] || exit 0\n'
               'r=/data/qmanager-inseego\n'
               'test ! -L "$r" && grep -qx 1 "$r/QMI-INSEEGO-1" && test -s "$r/state/fx4k-release" || {\n'
               ' echo "Run the full CustomGUI installer to enroll this device first." >&2; exit 1; }\n')
    package = archive([
        ('debian-binary', b'2.0\n', 0o644),
        ('data.tar.gz', archive(files), 0o644),
        ('control.tar.gz', archive([
            ('control', control.encode(), 0o644),
            ('preinst', preinst.encode(), 0o755),
            ('postinst', postinst.encode(), 0o755),
        ]), 0o644),
    ])
    ipk = target / name
    if ipk.exists() and ipk.read_bytes() != package:
        raise ValueError('Existing artifacts are immutable. Increment the package revision.')
    ipk.write_bytes(package)
    index = (control + f'Filename: {name}\nSize: {len(package)}\nSHA256sum: {digest(package)}\n\n').encode()
    (target / 'Packages').write_bytes(index)
    (target / 'Packages.gz').write_bytes(gzip.compress(index, mtime=0))
    shutil.copyfile(args.public_key, target / 'fx4k-updates.pub')
    subprocess.run([args.usign,'-S','-s',str(args.secret_key),'-m',str(target/'Packages'),
                    '-x',str(target/'Packages.sig')], check=True)
    subprocess.run([args.usign,'-V','-p',str(target/'fx4k-updates.pub'),'-m',str(target/'Packages'),
                    '-x',str(target/'Packages.sig')], check=True)
    print(f'{name} {sha}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', required=True, type=Path)
    parser.add_argument('--manifest', required=True, type=Path)
    parser.add_argument('--revision', type=int, default=1)
    parser.add_argument('--previous-runtime', type=Path)
    parser.add_argument('--previous-manifest', type=Path)
    parser.add_argument('--previous-revision', type=int, default=1)
    parser.add_argument('--additional-previous', action='append', default=[], help='Additional exact VERSION SHA256 release allowed by this cumulative delta')
    parser.add_argument('--output', type=Path, default=BASE/'feed')
    parser.add_argument('--usign', default='usign')
    parser.add_argument('--secret-key', required=True, type=Path)
    parser.add_argument('--public-key', required=True, type=Path)
    arguments = parser.parse_args()
    if bool(arguments.previous_runtime) != bool(arguments.previous_manifest):
        parser.error('Provide both previous runtime and previous manifest to build an upgrade delta.')
    build(arguments)
