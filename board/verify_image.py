#!/usr/bin/env python3
"""Check that a sysupgrade image carries the RY7981B-3K port map.

Usage: verify_image.py <openwrt-*-squashfs-sysupgrade.bin>
Exits non-zero when the device tree inside the image is not the expected one.
"""
import io
import os
import struct
import sys
import tarfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fdt  # noqa: E402

EXPECTED_PORTS = {0: 'lan1', 1: 'lan2', 2: 'lan3', 6: 'cpu'}


def find(root, compatible):
    for _, node in root.walk():
        if node.get('compatible') == compatible.encode() + b'\x00':
            return node
    return None


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)

    data = open(sys.argv[1], 'rb').read()
    tf = tarfile.open(fileobj=io.BytesIO(data))
    kernel = [m for m in tf.getmembers() if m.name.endswith('/kernel')][0]
    fit = fdt.parse(tf.extractfile(kernel).read())
    dtb = fit.child('images').child('fdt-1').get('data')
    dt = fdt.parse(dtb)

    errors = []

    switch = find(dt, 'mediatek,mt7531')
    if switch is None:
        raise SystemExit('no mediatek,mt7531 switch node in the device tree')
    ports = {}
    for port in switch.child('ports').children:
        if not port.name.startswith('port@'):
            continue
        label = port.get('label')
        ports[int(port.name[5:])] = fdt.str_of(label) if label else None
    if ports != EXPECTED_PORTS:
        errors.append(f'switch ports {ports} != {EXPECTED_PORTS}')

    eth = find(dt, 'mediatek,mt7981-eth')
    if eth is None:
        raise SystemExit('no mediatek,mt7981-eth node in the device tree')
    mac1 = eth.child('mac@1')
    if mac1 is None:
        errors.append('mac@1 (gmac1, the WAN port) is missing')
    else:
        mode = mac1.get('phy-mode')
        if not mode or fdt.str_of(mode) != 'gmii':
            errors.append(f'mac@1 phy-mode is {mode!r}, expected gmii')
        phy = eth.child('mdio-bus').child('ethernet-phy@0')
        if phy is None or phy.get('phandle') is None:
            errors.append('integrated GbE PHY node not found')
        elif fdt.u32s(mac1.get('phy-handle')) != fdt.u32s(phy.get('phandle')):
            errors.append('mac@1 phy-handle does not point at the integrated GbE PHY')

    if errors:
        for e in errors:
            print('FAIL:', e)
        raise SystemExit(1)

    print(f'OK: {sys.argv[1]} has the MEOX3000 port map (lan1..lan3 on MT7531, WAN on gmac1)')


if __name__ == '__main__':
    main()
