#!/bin/sh
# Pin the unsigned release assets independently of the download.
set -eu
version=v0.2.0
case "$(uname -m)" in
    x86_64)
        arch=amd64
        digest=9da21b81debfc57dc3e27c67b3185cf3222a9a184a62e7386bbe7b6ff820afa2
        ;;
    aarch64)
        arch=arm64
        digest=d0954966c815dd1d56d90e70f53d1dcec99d4526d02fb9284d6f7d8e3a97ab8b
        ;;
    *) echo "Unsupported uci-exporter architecture" >&2; exit 1 ;;
esac

cd /engines
rm -f uci-exporter.tmp
wget -q -T 30 -O uci-exporter.tmp \
    "https://github.com/dy-ma/uci-exporter/releases/download/$version/uci-exporter-linux-$arch"
echo "$digest  uci-exporter.tmp" | sha256sum -c -
chmod 0555 uci-exporter.tmp
mv -f uci-exporter.tmp uci-exporter
