# LingoTip for macOS

Select text and press **Control+T**. LingoTip shows Russian translations of English and French text next to the pointer. When you select a Russian draft in an editable field, LingoTip replaces the selection with its English translation. You can review the result in the same field before sending it yourself.

In Telegram, select text within a message to read its translation or select part of a Russian draft in the composer to translate it into English.

In Keynote, enter text editing mode and select words within a text box. English or French selections show a Russian tooltip. Russian selections in editable text can be replaced with English using Keynote's Paste and Match Style command.

LingoTip shows the English translation in a tooltip if it cannot verify that it replaced the selection. Tooltips close when you move the pointer, and the original window keeps keyboard focus. Pointer movement can dismiss the progress tooltip while a Russian draft is still translating.

## Requirements

- macOS 15 or later.
- Swift 6 and the macOS 15 SDK or later to build the executable.
- macOS **Accessibility** permission to read and replace the selection. [Apple's instructions](https://support.apple.com/guide/mac-help/mh43185/mac)
- The English and Russian language packs for translation in either direction, or the French and Russian language packs for French text. An internet connection may be needed to download them. Language detection and translation run on the device without an API key. [Apple Translation](https://developer.apple.com/documentation/translation/translationsession)

## Build and run

### Mac app

Extract `LingoTip.app.zip`, move `LingoTip.app` to Applications, and open it. Grant Accessibility access when macOS prompts you. Use the LingoTip menu bar icon to download language packs or quit the app. The app runs on Apple silicon and Intel Macs with macOS 15 or later.

Build the archive with `make app-archive`. This target requires Swift 6 and the macOS 15 SDK or later. Set `APP_SIGN_IDENTITY` to your Developer ID Application identity when preparing a build for notarization.

### Terminal

On the Mac where you plan to use LingoTip, extract the source archive or open a checkout of the repository. In Terminal, run the following command from the folder containing `Package.swift` to build LingoTip and check Accessibility permission.

```sh
swift build -c release --product lingotip && ./.build/release/lingotip --diagnostics
```

If the diagnostic reports that Accessibility permission is missing, check **System Settings → Privacy & Security → Accessibility** and rerun the diagnostic.

If the language packs are missing, run the translation probe for the source language you want to use and approve the download when macOS prompts you.

```sh
./.build/release/lingotip --translation-probe en
./.build/release/lingotip --translation-probe fr
./.build/release/lingotip --translation-probe ru
```

Start LingoTip from a regular Terminal session. To stop it, return to that Terminal session and press **Ctrl+C**.

```sh
./.build/release/lingotip
```

## Release checks

Run the tests and create the source archive from the project root.

```sh
swift test && make source-archive
```

The `.build/lingotip-source.zip` archive contains this guide, the Makefile, the Swift package, and the tests. On a managed work Mac, build locally from this archive.

Build and run LingoTip on the target Mac using the instructions above. Record the macOS version from `--diagnostics` and check each application.

| Application | What to select |
|---|---|
| Slack | An English message followed by a French message |
| Telegram | Text within an English or French message, then part of an unsent Russian draft |
| Keynote | Words inside a text box, followed by part of an editable Russian line |
| Google Chrome | A sentence on a web page |
| VS Code | Part of a line in the editor |

1. Press **Control+T**. Check that the Russian translation appears next to the pointer and that you can keep typing in the original window.
2. Leave the pointer still for a few seconds, then move it. The tooltip should disappear when the pointer moves.
3. Clear the selection and press **Control+T**. Check that the previous translation does not reappear.
4. Request translations for two different phrases in quick succession. The final tooltip should show the translation of the second phrase.
5. To check the VS Code clipboard fallback, copy a test string, then translate a different selection. Paste into a test document and compare the clipboard contents with the original string.
6. In the Slack or Telegram message composer or an editable field in Chrome, type a Russian draft and select part of it. Press **Control+T** and check that the English translation replaces only the selected text and the draft stays in the field. Repeat while moving the pointer. Then repeat while switching fields and verify that the draft stays intact.
7. Copy a test string before translating a Russian draft. After the replacement, paste into a test document and check that your original clipboard contents are available.

If LingoTip reports an unsupported toolchain, check it with `swift --version` and `xcrun --show-sdk-version`.

Use `--selection-probe` to print the current selection in Terminal, or `--tooltip-probe` to display a sample tooltip. Stop the main process before starting either probe so it can register **Control+T**.

## Compare Apple Translation strategies

The comparison command reads one sample, prints both translations and their elapsed times, then exits. Run LingoTip without arguments to listen for **Control+T** while you work in other apps.

On macOS 26.4 or later, build the comparison with Swift 6.3 and the macOS 26.4 SDK or later. Check your active tools if the comparison reports a build requirement.

```sh
swift --version
xcrun --sdk macosx --show-sdk-version
xcode-select --print-path
```

Copy a sample and run the comparison.

```sh
pbpaste | ./.build/release/lingotip --translation-compare en
```

Use `fr` to compare French to Russian, or `ru` to compare Russian to English. Apple may use the traditional model for `highFidelity` when Apple Intelligence is unavailable. The comparison leaves the clipboard intact and uses the same input for both strategies. [Apple Translation strategies](https://developer.apple.com/documentation/translation/translationsession/strategy)

## Limitations

- LingoTip detects English, French, and Russian. For ambiguous short messages, try selecting a full sentence. Apple Translation may render colloquial expressions and Git jargon literally.
- In-place replacement requires the app to expose a single selection in an editable field through Accessibility. LingoTip uses ⌘V in fields that expose an editable selection range without direct replacement, and restores the clipboard if it still owns it.
- Telegram message selection can use ⌘C when the client provides copyable text. LingoTip restores the previous clipboard after reading the selection. A draft can be replaced when the client exposes its editable text range.
- Keynote uses the same text selection in the slide editor that you use to copy a phrase. When Accessibility provides an editable selection, LingoTip can insert English in that text box.
- The VS Code fallback uses ⌘C and checks the editor's clipboard metadata. Clipboard-only selections use the tooltip and skip ambiguous results such as multiple selections or a single line selected with its trailing line break.
