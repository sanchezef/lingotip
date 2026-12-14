# LingoTip for macOS

Select English or French text in Slack, Google Chrome, or VS Code and press **Control+T**. LingoTip detects the source language and shows the Russian translation next to the pointer. The tooltip closes when you move the pointer, and the original window keeps keyboard focus.

## Requirements

- macOS 15 or later.
- Swift 6 and the macOS 15 SDK or later to build the executable.
- macOS **Accessibility** permission to read the selection. [Apple's instructions](https://support.apple.com/guide/mac-help/mh43185/mac)
- The English and Russian language packs for English text, or the French and Russian language packs for French text. An internet connection may be needed to download them. Language detection and translation run on the device without an API key. [Apple Translation](https://developer.apple.com/documentation/translation/translationsession)

## Build and run

On the Mac where you plan to use LingoTip, extract the source archive or open a checkout of the repository. In Terminal, run the following command from the folder containing `Package.swift` to build LingoTip and check Accessibility permission.

```sh
swift build -c release --product lingotip && ./.build/release/lingotip --diagnostics
```

If the diagnostic reports that Accessibility permission is missing, check **System Settings → Privacy & Security → Accessibility** and rerun the diagnostic.

If the language packs are missing, run the translation probe for the source language you want to use and approve the download when macOS prompts you.

```sh
./.build/release/lingotip --translation-probe en
./.build/release/lingotip --translation-probe fr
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
| Google Chrome | A sentence on a web page |
| VS Code | Part of a line in the editor |

1. Press **Control+T**. Check that the Russian translation appears next to the pointer and that you can keep typing in the original window.
2. Leave the pointer still for a few seconds, then move it. The tooltip should disappear when the pointer moves.
3. Clear the selection and press **Control+T**. Check that the previous translation does not reappear.
4. Request translations for two different phrases in quick succession. The final tooltip should show the translation of the second phrase.
5. To check the VS Code clipboard fallback, copy a test string, then translate a different selection. Paste into a test document and compare the clipboard contents with the original string.

If LingoTip reports an unsupported toolchain, check it with `swift --version` and `xcrun --show-sdk-version`.

Use `--selection-probe` to print the current selection in Terminal, or `--tooltip-probe` to display a sample tooltip. Stop the main process before starting either probe so it can register **Control+T**.

## Limitations

- LingoTip detects English and French. For ambiguous short messages, try selecting a full sentence. Apple Translation may render colloquial expressions and Git jargon literally.
- The VS Code fallback uses ⌘C and checks the editor's clipboard metadata. It skips ambiguous results, such as multiple selections or a single line selected with its trailing line break.
