#!/bin/bash
# Собрать офлайн-архив для платы (aarch64_generic, OpenWrt/FriendlyWrt 25.12).
# Нужны: curl, python3, upx (путь можно задать в UPX_BIN). Результат: dist/frwrt-bridge-<тег образа>.tar.gz
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=${IMAGE:-xmaxzzz/mihomo-mikrotik}; TAG=${TAG:-5c9a800}; OWRT=${OWRT:-25.12.4}
UPX_BIN=${UPX_BIN:-upx}; OUT=$PWD/../dist; NAME=frwrt-bridge-$TAG; D=$OUT/$NAME
rm -rf "$D"; mkdir -p "$D/bin" "$D/apk"
cp -r files install.sh README.md "$D/"; cp -r ../webform "$D/webform"

echo "== бинарники из $IMAGE:$TAG (linux/arm64)"
python3 -I - "$IMAGE" "$TAG" "$D/bin" <<'P'
import io, json, sys, tarfile, urllib.request as u
R, T, out = sys.argv[1:]
tok = json.load(u.urlopen(f'https://auth.docker.io/token?service=registry.docker.io&scope=repository:{R}:pull', timeout=30))['token']
def get(p, a='*/*'):
    r = u.Request(f'https://registry-1.docker.io/v2/{R}/{p}', headers={'Accept': a})
    r.add_unredirected_header('Authorization', 'Bearer ' + tok)
    return u.urlopen(r, timeout=60).read()
A = ','.join('application/vnd.' + x + '+json' for x in ('oci.image.index.v1', 'docker.distribution.manifest.list.v2', 'oci.image.manifest.v1', 'docker.distribution.manifest.v2'))
d = next(m['digest'] for m in json.loads(get('manifests/' + T, A))['manifests'] if m['platform']['architecture'] == 'arm64')
want = {'usr/bin/mihomo', 'usr/bin/naive'}
for l in json.loads(get('manifests/' + d, A))['layers']:
    t = tarfile.open(fileobj=io.BytesIO(get('blobs/' + l['digest'])), mode='r:*')
    for f in t:
        n = f.name.removeprefix('./').lstrip('/')
        if f.isfile() and n in want:
            open(f"{out}/{n.rsplit('/', 1)[1]}", 'wb').write(t.extractfile(f).read()); want.discard(n)
assert not want, want
print('образ', d)
P
"$UPX_BIN" -qqd "$D/bin/mihomo" "$D/bin/naive"   # на плате памяти достаточно, UPX не нужен
chmod 755 "$D"/bin/*

echo "== пакеты Avahi для OpenWrt $OWRT"
B=https://downloads.openwrt.org/releases/$OWRT/packages/aarch64_generic
curl -fsSL --retry 3 "$B/packages/" -o "$OUT/idx-packages"; curl -fsSL --retry 3 "$B/base/" -o "$OUT/idx-base"
for p in avahi-nodbus-daemon libavahi-nodbus-support libdaemon libexpat; do
	for feed in packages base; do
		f=$(grep -oE "href=\"$p-[0-9][^\"]*\.apk" "$OUT/idx-$feed" | head -1 | cut -d'"' -f2) || true
		[ -n "$f" ] && { curl -fsSL --retry 3 -o "$D/apk/$f" "$B/$feed/$f"; echo "   $f"; break; }
	done
	[ -n "$f" ] || { echo "нет пакета $p"; exit 1; }
done
rm -f "$OUT"/idx-*
(cd "$D" && find . -type f ! -name SHA256SUMS | sort | xargs sha256sum >SHA256SUMS)
tar -C "$OUT" --owner=0 --group=0 -czf "$OUT/$NAME.tar.gz" "$NAME"
(cd "$OUT" && sha256sum "$NAME.tar.gz" | tee "$NAME.tar.gz.sha256")
