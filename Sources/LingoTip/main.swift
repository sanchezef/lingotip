import ApplicationServices
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments {
case []:
    exit(runLingoTip())
case _ where arguments.first == "--translation-probe":
    guard arguments.count <= 2, let source = TranslationSource(rawValue: arguments.dropFirst().first ?? "en") else {
        writeProbeLine("Usage: lingotip --translation-probe [en | fr | ru]", to: .standardError)
        exit(EXIT_FAILURE)
    }
    exit(runTranslationProbe(from: source))
case _ where arguments.first == "--translation-compare":
    guard arguments.count == 2, let source = TranslationSource(rawValue: arguments[1]) else {
        writeProbeLine("Usage: pbpaste | lingotip --translation-compare [en | fr | ru]", to: .standardError)
        exit(EXIT_FAILURE)
    }
    exit(runTranslationComparison(from: source))
case ["--tooltip-probe"]:
    exit(runTooltipProbe())
case ["--diagnostics"], ["--selection-probe"]:
    break
default:
    writeProbeLine("Usage: lingotip [--diagnostics | --selection-probe | --translation-probe [en | fr | ru] | --translation-compare {en | fr | ru} | --tooltip-probe]", to: .standardError)
    exit(EXIT_FAILURE)
}

let version = ProcessInfo.processInfo.operatingSystemVersion
#if arch(arm64)
let architecture = "arm64"
#elseif arch(x86_64)
let architecture = "x86_64"
#else
let architecture = "unknown"
#endif

print("LingoTip started")
print("macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)")
print("Process architecture: \(architecture)")

if AXIsProcessTrusted() {
    print("Accessibility: granted")
} else {
    print("Accessibility: not granted")
}

if arguments == ["--selection-probe"] {
    fflush(stdout)
    exit(runSelectionProbe())
}
