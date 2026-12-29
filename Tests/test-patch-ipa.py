#!/usr/bin/env python3
"""Verify patching preserves archive contents and refuses to overwrite files."""
from pathlib import Path
import hashlib
import plistlib
import stat
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent.parent


def patch(source, output, *flags):
    return subprocess.run(['bash', str(ROOT / 'tools/patch-ipa.sh'), str(source),
                           '-o', str(output), *flags], capture_output=True, text=True)


def main():
    with tempfile.TemporaryDirectory(prefix='immortalizer-ipa-test-') as temporary:
        work = Path(temporary)
        tree = work / 'original'
        app = tree / 'Payload/Test.app'
        app.mkdir(parents=True)
        original_plist = {'CFBundleIdentifier': 'test.example', 'UIBackgroundModes': ['fetch']}
        (app / 'Info.plist').write_bytes(plistlib.dumps(original_plist, fmt=plistlib.FMT_BINARY))
        (app / 'Test').write_bytes(b'test executable')
        (app / 'alias').symlink_to('Test')
        (tree / 'SwiftSupport').mkdir()
        (tree / 'SwiftSupport/marker').write_bytes(b'preserve me')
        source, output = work / 'source.ipa', work / 'patched.ipa'
        subprocess.run(['zip', '-qry', str(source), '.'], cwd=tree, check=True)
        original_hash = hashlib.sha256(source.read_bytes()).digest()
        result = patch(source, output, '--location')
        assert result.returncode == 0, result.stderr
        with zipfile.ZipFile(output) as archive:
            info = plistlib.loads(archive.read('Payload/Test.app/Info.plist'))
            assert info['UIBackgroundModes'] == ['fetch', 'audio', 'location']
            assert info['NSLocationWhenInUseUsageDescription']
            assert archive.read('SwiftSupport/marker') == b'preserve me'
            assert archive.read('Payload/Test.app/Test') == b'test executable'
            assert stat.S_ISLNK(archive.getinfo('Payload/Test.app/alias').external_attr >> 16)
        output_hash = hashlib.sha256(output.read_bytes()).digest()
        assert patch(source, source).returncode != 0
        assert hashlib.sha256(source.read_bytes()).digest() == original_hash
        assert patch(source, output).returncode != 0
        assert hashlib.sha256(output.read_bytes()).digest() == output_hash
        second = work / 'second.ipa'
        assert patch(output, second, '--all').returncode == 0
        with zipfile.ZipFile(second) as archive:
            modes = plistlib.loads(archive.read('Payload/Test.app/Info.plist'))['UIBackgroundModes']
            assert modes == ['fetch', 'audio', 'location']
    print('PASS: IPA patching preserves contents, modes, and symlinks; existing files are protected')


if __name__ == '__main__':
    main()
