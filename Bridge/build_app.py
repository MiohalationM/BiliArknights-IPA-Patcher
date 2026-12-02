#!/usr/bin/env python3
"""Build the bridge, verify the kit, and export an unsigned patcher IPA on macOS."""
import argparse
import hashlib
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--upstream-kit', type=Path, required=True)
    args = parser.parse_args()
    if platform.system() != 'Darwin':
        parser.error('Requires macOS and full Xcode; Windows cannot compile UIKit.')
    kit = args.upstream_kit.resolve()
    for name in ('manifest.json', 'payload.zip'):
        if not (kit / name).is_file():
            parser.error(f'Missing {kit / name}')
    run(sys.executable, 'Bridge/build_kit.py', '--upstream-kit', str(kit))
    manifest = ROOT / 'Packages/IPAPatcherCore/Sources/IPAPatcherCore/Resources/Kits/carrier-2.7.91/manifest.json'
    model = ROOT / 'Packages/IPAPatcherCore/Sources/IPAPatcherCore/Models/PatchKitModels.swift'
    digest = hashlib.sha256(manifest.read_bytes()).hexdigest()
    updated, count = re.subn(
        r'(public static let lockedManifestSHA256 = ")[0-9a-f]{64}(")',
        lambda m: m[1] + digest + m[2], model.read_text())
    if count != 1:
        raise RuntimeError('Expected exactly one built-in manifest hash')
    model.write_text(updated)
    run('bash', 'Bridge/tests/run_tests.sh')
    run('swift', 'test', '--package-path', 'Packages/IPAPatcherCore')
    run('swift', 'run', '--package-path', 'Packages/IPAPatcherCore', 'ipa-patcher-cli', 'verify-kit')
    derived = ROOT / 'build/DerivedData'
    run('xcodebuild', '-project', 'ArknightsPatcher.xcodeproj', '-scheme', 'ArknightsPatcher',
        '-configuration', 'Release', '-destination', 'generic/platform=iOS',
        '-derivedDataPath', str(derived), 'CODE_SIGNING_ALLOWED=NO', 'build')
    app = derived / 'Build/Products/Release-iphoneos/ArknightsPatcher.app'
    if not app.is_dir():
        raise RuntimeError(f'App not found: {app}')
    import tempfile
    out = ROOT / 'build/ArknightsPatcher-glass-unsigned.ipa'
    with tempfile.TemporaryDirectory() as staging:
        payload = Path(staging) / 'Payload'
        payload.mkdir()
        shutil.copytree(app, payload / app.name, symlinks=True)
        run('ditto', '-c', '-k', '--keepParent', str(payload), str(out))
    print(f'Unsigned IPA: {out}')


if __name__ == '__main__':
    main()
