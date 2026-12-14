import ApplicationServices
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments {
case []:
    exit(runLingoTip())
case ["--translation-probe"]:
    exit(runTranslationProbe())
case ["--tooltip-probe"]:
    exit(runTooltipProbe())
case ["--diagnostics"], ["--selection-probe"]:
    break
default:
    writeProbeLine("Usage: lingotip [--diagnostics | --selection-probe | --translation-probe | --tooltip-probe]", to: .standardError)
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
