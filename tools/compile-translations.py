#!/usr/bin/env python3
"""Validate translation catalogs and embed them in the injected dylib."""
import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
CODES = ['en', 'ar', 'de', 'es', 'fr', 'ja', 'ru', 'uk', 'vi', 'zh-Hans', 'zh-Hant']
FORMAT = re.compile(r'%(?:\d+\$)?[-+#0 ]*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|ll|[hlLzjt])?[@diuoxXfFeEgGaAcCsSpn%]')


def read_catalog(path):
    def pairs(items):
        result = {}
        for key, value in items:
            if key in result:
                raise ValueError(f'{path.name}: duplicate key {key!r}')
            result[key] = value
        return result
    catalog = json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=pairs)
    if not isinstance(catalog, dict) or any(not isinstance(v, str) for v in catalog.values()):
        raise ValueError(f'{path.name}: expected a JSON object of strings')
    return catalog


def generate(directory):
    catalogs = {code: read_catalog(directory / f'{code}.json') for code in CODES}
    english = catalogs['en']
    localized = re.compile(r'IMLocalized\(@"((?:[^"\\]|\\.)*)"\)')
    for folder in ['Support', 'UI', 'State', 'KeepAlive']:
        for source in (ROOT / folder).glob('*.m'):
            for match in localized.finditer(source.read_text(encoding='utf-8')):
                key = json.loads('"' + match.group(1) + '"')
                if key not in english:
                    raise ValueError(f'{source.name}: missing English key {key!r}')
    for code, catalog in catalogs.items():
        if catalog.keys() != english.keys():
            raise ValueError(f'{code}: keys must match en.json')
        for key, value in catalog.items():
            if code == 'en' and value != key:
                raise ValueError(f'en: key must equal its English text: {key!r}')
            if value and ('%' in FORMAT.sub('', value) or FORMAT.findall(value) != FORMAT.findall(key)):
                raise ValueError(f'{code}: preserve format placeholders in order: {key!r}')
    quote = lambda value: '@' + json.dumps(value, ensure_ascii=False)
    lines = ['// Generated from Translations/*.json. Do not edit.',
             'static NSDictionary *IMTranslationTables(void) {',
             '    static NSDictionary *tables;', '    static dispatch_once_t once;',
             '    dispatch_once(&once, ^{', '        tables = @{']
    for code, catalog in catalogs.items():
        if code == 'en':
            continue  # English keys are the runtime fallback.
        lines.append(f'            {quote(code)}: @{{')
        lines.extend(f'                {quote(k)}: {quote(v)},' for k, v in sorted(catalog.items()) if v)
        lines.append('            },')
    lines.extend(['        };', '    });', '    return tables;', '}', ''])
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--catalog-dir', type=Path, default=ROOT / 'Translations')
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    output = generate(args.catalog_dir)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        if not args.output.exists() or args.output.read_text(encoding='utf-8') != output:
            args.output.write_text(output, encoding='utf-8')
    else:
        print('Translation catalogs are valid.')


if __name__ == '__main__':
    main()
