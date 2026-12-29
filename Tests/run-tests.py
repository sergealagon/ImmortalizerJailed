#!/usr/bin/env python3
"""Run portable core regressions on macOS; no device or APNs access needed."""
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import sys
sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location('catalogs', ROOT / 'tools/compile-translations.py')
catalogs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(catalogs)


def expect_invalid(directory, change):
    path = directory / 'de.json'
    original = path.read_text()
    change(path)
    try:
        catalogs.generate(directory)
    except ValueError:
        pass
    else:
        raise AssertionError('invalid catalog was accepted')
    finally:
        path.write_text(original)


def main():
    with tempfile.TemporaryDirectory(prefix='immortalizer-tests-') as temporary:
        work = Path(temporary)
        translations = work / 'Translations'
        shutil.copytree(ROOT / 'Translations', translations)
        catalogs.generate(translations)
        expect_invalid(translations, lambda p: p.write_text('{}'))
        expect_invalid(translations, lambda p: p.write_text('{"Language":"one","Language":"two"}'))
        def bad_placeholder(path):
            values = json.loads(path.read_text())
            values['Language: %@'] = 'Language: %s'
            path.write_text(json.dumps(values))
        expect_invalid(translations, bad_placeholder)
        def invalid_conversion(path):
            values = json.loads(path.read_text())
            values['Language'] = 'Language %q'
            path.write_text(json.dumps(values))
        expect_invalid(translations, invalid_conversion)
        values = json.loads((translations / 'de.json').read_text())
        values['Language'] = 'DE_TEST'
        values['Cancel'] = ''
        (translations / 'de.json').write_text(json.dumps(values))
        (work / 'IMTranslations.inc').write_text(catalogs.generate(translations))
        executable = work / 'core-tests'
        subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra',
                        '-Wno-unused-parameter', '-Wno-nullability-completeness',
                        '-framework', 'Foundation', '-framework', 'UserNotifications',
                        '-I' + str(ROOT / 'Tests/Stubs'), '-I' + str(ROOT / 'Support'),
                        '-I' + str(work), str(ROOT / 'Tests/CoreTests.m'),
                        str(ROOT / 'Support/IMVersion.m'), str(ROOT / 'Support/IMStrings.m'),
                        str(ROOT / 'Support/IMUpdateChecker.m'), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)
        keepalive = work / 'keepalive-tests'
        subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra',
                        '-Wno-unused-parameter', '-Wno-nullability-completeness',
                        '-framework', 'Foundation', '-I' + str(ROOT / 'Tests/Stubs'),
                        '-I' + str(ROOT / 'Support'), str(ROOT / 'Tests/KeepAliveTests.m'),
                        '-o', str(keepalive)], check=True)
        subprocess.run([str(keepalive)], check=True)
    print('PASS: catalog validation and embedded translation generation')


if __name__ == '__main__':
    main()
