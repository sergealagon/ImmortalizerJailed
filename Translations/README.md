# Translating ImmortalizerJailed

The language picker is in the control sheet. It changes only the tweak UI.
Untranslated entries display their English key, including when System language
selects a language whose catalog is still empty.

Edit the **values on the right** in the relevant JSON file. Leave the English
keys on the left unchanged. `en.json` is the reference; do not translate it.

| Language | File |
|---|---|
| Arabic | `ar.json` |
| German | `de.json` |
| Spanish | `es.json` |
| French | `fr.json` |
| Japanese | `ja.json` |
| Russian | `ru.json` |
| Ukrainian | `uk.json` |
| Vietnamese | `vi.json` |
| Chinese Simplified | `zh-Hans.json` |
| Chinese Traditional | `zh-Hant.json` |

For example, replace the empty value below with your translation:

```json
"Check for updates": ""
```

You can translate a few entries at a time and leave the rest empty. Preserve
format placeholders such as `%@`, `%ld`, and `%lu` exactly, in the same order.
Keep JSON punctuation intact; escape any double quotes inside a value as `\"`.
Keep API names, Info.plist keys, URLs, bundle IDs, and the product name intact.
Arabic uses a right-to-left layout. Verify long labels on a small screen.

Validate your changes from the repository root:

```sh
python3 tools/compile-translations.py
```

Then rebuild the dylib and inject/sign it again. Catalogs are compiled into the
dylib automatically; no extra files need to be copied into the target app.
Changing only JSON files also updates the embedded catalog on the next build.

The recent log and system-supplied error details remain in their original
language so diagnostic information is preserved. System buttons such as Done
and Share use the host app's system-provided localization.
