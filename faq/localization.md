# Localization workflow

Only `valbum_ui/lib/l10n/app_en.arb` is edited by hand. Then:
1. `valbum_ui/android/gradlew -p valbum_ui translateArb` (DeepL; key in `~/.gradle/gradle.properties`)
2. `flutter gen-l10n`

All generated files are committed. Never start a sentence with a placeholder (DeepL capitalises it).
`test/l10n_guard_test.dart` fails on user-facing literals outside the ARB. Engines without a
`BuildContext` return `AppNotice` data, not sentences. Server messages are shown verbatim.
German uses "Sie"; hand corrections in `app_de.arb` survive until the English source changes.
The plugin reorders the placeholders of some keys on every run, and the generated method takes
them in that order, which flips signatures the code still calls in the committed order: after
`translateArb` and before `gen-l10n` run
`python3 valbum_ui/tool/arb_placeholder_order.py valbum_ui/lib/l10n/app_en.arb`, which restores
the committed order of every existing key, then check `git diff` of `app_localizations.dart`.

After a merge of two branches that both added keys, `translateArb` does not translate the keys that came
with the merge: it remembers what it translated, not what `app_de.arb` lacks. Take one side of
`app_de.arb`, copy the missing keys from the other branch (`git show <branch>:valbum_ui/lib/l10n/app_de.arb`)
in the order of `app_en.arb`, then `flutter gen-l10n` and run `test/l10n_guard_test.dart` and
`test/l10n_german_test.dart`.

In a fresh worktree the Gradle wrapper and `local.properties` are missing (ignored by git): copy them from
the main tree.
