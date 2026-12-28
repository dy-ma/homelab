#!/bin/sh
# Pin the unsigned release assets independently of the download.
set -eu
version=v0.1.0
case "$(uname -m)" in
    x86_64)
        arch=amd64
        digest=ac2f0295f85dbf37b8ca205fb34994b205d1e16d2a225a5c51e36e306cfcc1a6
        ;;
    aarch64)
        arch=arm64
        digest=6355d8a5c0c172dc2bb7a300050cd54e21cd609ee290e61b440dd53c1133359b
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
