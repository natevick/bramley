# QuickJS-NG 0.19.0 (MIT, see LICENSE)

Files from the release archive, with two changes of ours in `quickjs-amalgam.c`; `quickjs-libc.h` is left out because nothing here uses it.

- URL: https://github.com/quickjs-ng/quickjs/releases/download/v0.19.0/quickjs-amalgam.zip
- Archive SHA-256: `755a7a2f1c432402e31d7b7e903be09ce30d73a3be6ed4c9f219e1c0621946c7`
- LICENSE comes from the `v0.19.0` tag.

The first change: every function used to keep its own copy of its source text, so a function nested ten deep was stored ten times. Now one evaluation keeps one counted copy of the script, and each function points into it (`JSSourceText`, `js_set_source`, `js_drop_source`, `js_free_source`). `toString` answers the same text. Carry it over when updating; `pkg/js/js_tests.blood` fails without it.

The second change: `JS_GetHeldBytes` reads the allocator's running total, so the engine can tell whether a cleanup is worth its cost without walking the heap. It is declared in `quickjs.h` too.
