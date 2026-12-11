"""Build the metadata-only Fx4K SVN 9 enrollment baseline."""

import argparse
import gzip
import hashlib
import io
from pathlib import Path, PurePosixPath
import re
import tarfile


PACKAGE = 'qmanager-inseego-svn9'
VERSION = '0.1.35+inseego.19-1'
ARCH = 'aarch64_cortex-a53'
LOCAL_VERSION = '0.1.35-inseego.19'
RUNTIME_SHA = 'fcd04d3f957fca75cb8a1fe873563c8fa5e8cbe88f5061a109cb43c2b841a851'
MEMBER_COUNT = 1338
FEED_DIR = 'data/.fx4k-updates-svn9'
MANAGED_NAME = re.compile(r'[A-Za-z0-9_./@+-]+')
MUTABLE_DIRS = frozenset({'config', 'settings', 'state', 'vendor'})


def digest(data):
    return hashlib.sha256(data).hexdigest()


def baseline_inventory(runtime):
    blob = runtime.read_bytes()
    if digest(blob) != RUNTIME_SHA:
        raise ValueError('The runtime hash does not match the verified SVN 9 baseline.')
    hashes = {}
    with tarfile.open(fileobj=io.BytesIO(blob), mode='r:gz') as archive:
        for member in archive:
            name = member.name
            path = PurePosixPath(name)
            if (not member.isfile() or not MANAGED_NAME.fullmatch(name)
                    or path.is_absolute() or path.as_posix() != name
                    or '..' in path.parts or path.parts[0] in MUTABLE_DIRS or name in hashes):
                raise ValueError(f'Unexpected baseline member {name!r}.')
            with archive.extractfile(member) as content:
                hashes[name] = hashlib.file_digest(content, 'sha256').hexdigest()
    if len(hashes) != MEMBER_COUNT or not {'QMI-INSEEGO-1', 'native.sh', 'service.sh', 'www/health.txt'} <= hashes.keys():
        raise ValueError('The verified SVN 9 baseline inventory is incomplete.')
    inventory = ''.join(f'{value}  {name}\n' for name, value in sorted(hashes.items())).encode('ascii')
    return inventory, hashes['native.sh']


def gzip_bytes(data):
    buffer = io.BytesIO()
    with gzip.GzipFile(filename='', mode='wb', fileobj=buffer, mtime=0) as stream:
        stream.write(data)
    return buffer.getvalue()


def package_archive(files, *, directories=()):
    """Write USTAR layers with explicit package-owned directories."""
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode='w', format=tarfile.USTAR_FORMAT) as archive:
        for name in directories:
            entry = tarfile.TarInfo(f'./{name}/')
            entry.type = tarfile.DIRTYPE
            entry.mode = 0o700
            archive.addfile(entry)
        for name, content, mode in files:
            entry = tarfile.TarInfo(f'./{name}')
            entry.mode = mode
            entry.size = len(content)
            archive.addfile(entry, io.BytesIO(content))
    return gzip_bytes(buffer.getvalue())


GUARDS = r'''#!/bin/sh
set -eu
PATH=/opt/nvtl/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077

root=/data/qmanager-inseego
state=$root/state
receipt=$state/offline-install.json
release=$state/fx4k-release-svn9
legacy_release=$state/fx4k-release
feed=/data/.fx4k-updates-svn9
run=/var/run/qmanager-inseego
version='@VERSION@'
local_version='@LOCAL_VERSION@'
runtime_sha='@RUNTIME_SHA@'
native_sha='@NATIVE_SHA@'

fail() { echo "Fx4K SVN 9 enrollment: $*" >&2; exit 1; }
owned() { [ "$(LC_ALL=C ls -nd "$1" | awk 'NR == 1 { print $3 }')" = 0 ]; }
safe_dir() { test -d "$1" && test ! -L "$1" && owned "$1"; }
safe_file() { test -f "$1" && test ! -L "$1" && owned "$1"; }

check_target() {
    [ -z "${IPKG_INSTROOT:-}" ] || fail 'an alternate installation root was requested'
    [ "$(id -u)" = 0 ] || fail 'root access is required'
    identity=$(/opt/nvtl/bin/read_atcmd ATI | tr -d '\r')
    printf '%s\n' "$identity" | grep -qx 'Model: FX4210' || fail 'unsupported device'
    printf '%s\n' "$identity" | grep -Eq '^Revision: 2\.27\.3 +SVN +9([[:space:]]|$)' || fail 'unsupported firmware'
    unset identity
}

check_local_install() {
    for path in /data "$root" "$state" "$root/config" "$run"; do
        safe_dir "$path" || fail "unsafe required directory $path"
    done
    if test -e "$feed" || test -L "$feed"; then
        safe_dir "$feed" || fail 'unsafe SVN 9 channel directory'
    fi
    test ! -e "$legacy_release" && test ! -L "$legacy_release" || fail 'an SVN 7 signed receipt is present'
    safe_file "$receipt" && safe_file "$root/config/auth.json" && test -s "$root/config/auth.json" ||
        fail 'a trusted local installation and authentication configuration are required'
    jq -e --arg version "$local_version" --arg runtime "$runtime_sha" --arg native "$native_sha" \
        '.schema == 1 and .installer == "FX4200-FACTORY-DEPLOY-1" and .source == "bundled-local"
         and .version == $version and .bundle_sha256 == $runtime and .native_sha256 == $native' \
        "$receipt" >/dev/null || fail 'the local receipt does not match the qualified SVN 9 baseline'
    safe_file "$root/QMI-INSEEGO-1" && grep -qx 1 "$root/QMI-INSEEGO-1" || fail 'invalid installation marker'
    if test -e "$release" || test -L "$release"; then
        safe_file "$release" && [ "$(cat "$release")" = "$version $runtime_sha" ] ||
            fail 'a different SVN 9 signed release is already recorded'
    fi
}

check_services() {
    curl -q -fsS --noproxy '*' --connect-timeout 3 --max-time 8 http://127.0.0.1/health.txt |
        grep -qx QMI-INSEEGO-1 || fail 'QManager web health check failed'
    ubus -t 5 call service list '{"name":"qmanager-inseego"}' |
        jq -e '."qmanager-inseego".instances | .web.running == true and .native.running == true' >/dev/null ||
        fail 'QManager services are unhealthy'
}

check_target
check_local_install
'''

PRE_INSTALL = '''check_services
'''

POST_INSTALL = r'''lock=$run/deploy.lock
if test -e "$lock" || test -L "$lock"; then
    safe_file "$lock" || fail 'unsafe deployment lock'
fi
exec 8>>"$lock"
flock -n 8 || fail 'another QManager deployment is running'
safe_file "$lock" || fail 'unsafe deployment lock'
check_local_install

inventory=$feed/baseline.sha256
safe_dir "$feed" && safe_file "$inventory" || fail 'the signed inventory is missing'
inventory_sha=$(sha256sum "$inventory")
test "${inventory_sha%% *}" = '@INVENTORY_SHA@' || fail 'the signed inventory is corrupt'
while IFS=' ' read -r hash name extra; do
    test "${#hash}" -eq 64 && test -z "$extra" || fail 'invalid baseline inventory entry'
    case "$hash" in *[!0-9a-f]*) fail 'invalid baseline hash' ;; esac
    case "$name" in
        ''|/*|*//*|*[!A-Za-z0-9_./@+-]*|config/*|settings/*|state/*|vendor/*) fail 'invalid baseline path' ;;
    esac
    case "/$name/" in */../*|*/./*) fail 'invalid baseline path' ;; esac
    path=$root
    remaining=$name
    while [ -n "$remaining" ]; do
        path="$path/${remaining%%/*}"
        test ! -L "$path" || fail 'a managed baseline path is a symlink'
        case "$remaining" in
            */*) remaining=${remaining#*/} ;;
            *) remaining='' ;;
        esac
    done
    test -f "$path" || fail 'a managed baseline file is missing'
done < "$inventory"
(cd "$root"; sha256sum -c "$inventory" >/dev/null) || fail 'installed files differ from the verified baseline'
check_services
if test -f "$release"; then
    echo "Fx4K SVN 9 $version is already active."
    exit 0
fi
staged=$(mktemp "$state/.fx4k-release-svn9.XXXXXX")
trap 'rm -f "$staged"' EXIT
trap 'exit 1' HUP INT TERM
printf '%s %s\n' "$version" "$runtime_sha" > "$staged"
sync
mv -f "$staged" "$release"
trap - EXIT HUP INT TERM
sync
echo "Fx4K SVN 9 $version baseline verified."
'''


def installer_scripts(inventory, native_sha):
    replacements = {
        '@VERSION@': VERSION,
        '@LOCAL_VERSION@': LOCAL_VERSION,
        '@RUNTIME_SHA@': RUNTIME_SHA,
        '@NATIVE_SHA@': native_sha,
        '@INVENTORY_SHA@': digest(inventory),
    }
    preinst = GUARDS + PRE_INSTALL
    postinst = GUARDS + POST_INSTALL
    for old, new in replacements.items():
        preinst = preinst.replace(old, new)
        postinst = postinst.replace(old, new)
    return preinst.encode('ascii'), postinst.encode('ascii')


def build_baseline(runtime, output):
    inventory, native_sha = baseline_inventory(runtime)
    preinst, postinst = installer_scripts(inventory, native_sha)
    control = (
        f'Package: {PACKAGE}\nVersion: {VERSION}\nArchitecture: {ARCH}\n'
        f'Installed-Size: {len(inventory)}\nSection: admin\nPriority: optional\n'
        'Maintainer: ElReyDeHotspot\n'
        'Description: Enrollment metadata for the verified Fx4K FX4210 SVN 9 QManager baseline.\n'
        f'X-Fx4K-Channel: svn9\nX-Fx4K-Runtime-SHA256: {RUNTIME_SHA}\n'
    ).encode('ascii')
    data = package_archive([(f'{FEED_DIR}/baseline.sha256', inventory, 0o600)], directories=(FEED_DIR,))
    archive = package_archive([
        ('control', control, 0o644),
        ('preinst', preinst, 0o755),
        ('postinst', postinst, 0o755),
    ])
    package = package_archive([
        ('debian-binary', b'2.0\n', 0o644),
        ('data.tar.gz', data, 0o644),
        ('control.tar.gz', archive, 0o644),
    ])
    filename = f'{PACKAGE}_{VERSION}_{ARCH}.ipk'
    index = control + f'Filename: {filename}\nSize: {len(package)}\nSHA256sum: {digest(package)}\n\n'.encode('ascii')
    files = {filename: package, 'Packages': index, 'Packages.gz': gzip_bytes(index)}
    output.mkdir(parents=True, exist_ok=True)
    for name, data in files.items():
        path = output / name
        if path.is_symlink() or (path.exists() and path.read_bytes() != data):
            raise ValueError(f'Refusing to replace a different release artifact at {path}.')
    for name, data in files.items():
        path = output / name
        if not path.exists():
            with path.open('xb') as stream:
                stream.write(data)
    return filename


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    filename = build_baseline(args.runtime, args.output)
    print(f'Built {filename} and an unsigned Packages index.')


if __name__ == '__main__':
    main()
