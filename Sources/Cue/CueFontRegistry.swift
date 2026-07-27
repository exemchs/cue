import CoreText
import Foundation

@MainActor
enum CueFontRegistry {
    private static let fontFileNames = [
        "Pretendard-Light.otf",
        "Pretendard-Regular.otf",
        "Pretendard-Medium.otf",
    ]

    private static var hasRegisteredFonts = false

    static func registerBundledFonts() {
        guard !hasRegisteredFonts else {
            return
        }
        hasRegisteredFonts = true

        let searchDirectories = bundledFontDirectories()

        for fileName in fontFileNames {
            guard let fontURL = searchDirectories
                .map({ $0.appendingPathComponent(fileName) })
                .first(where: { FileManager.default.fileExists(atPath: $0.path) })
            else {
                NSLog("Cue: bundled font is missing: %@", fileName)
                continue
            }

            var registrationError: Unmanaged<CFError>?
            let didRegister = CTFontManagerRegisterFontsForURL(
                fontURL as CFURL,
                .process,
                &registrationError
            )

            if !didRegister, let error = registrationError?.takeRetainedValue() {
                // A matching system-installed Pretendard can already be registered.
                // In that case SwiftUI can still resolve the same PostScript name.
                NSLog(
                    "Cue: could not register %@: %@",
                    fileName,
                    error.localizedDescription
                )
            }
        }
    }

    private static func bundledFontDirectories() -> [URL] {
        var directories: [URL] = []

        if let resourceURL = Bundle.main.resourceURL {
            directories.append(
                resourceURL.appendingPathComponent("Fonts", isDirectory: true)
            )
        }

        if let executableDirectory = Bundle.main.executableURL?
            .deletingLastPathComponent()
        {
            // SwiftPM places processed resources beside the development
            // executable in Cue_Cue.bundle.
            directories.append(
                executableDirectory
                    .appendingPathComponent("Cue_Cue.bundle", isDirectory: true)
                    .appendingPathComponent("Fonts", isDirectory: true)
            )

            // A packaged macOS app keeps resources next to Contents/MacOS.
            directories.append(
                executableDirectory
                    .deletingLastPathComponent()
                    .appendingPathComponent("Resources", isDirectory: true)
                    .appendingPathComponent("Fonts", isDirectory: true)
            )
        }

        // This keeps `swift run Cue` useful even if SwiftPM changes its
        // generated resource-bundle location.
        directories.append(
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent(
                    "Sources/Cue/Resources/Fonts",
                    isDirectory: true
                )
        )

        return directories
    }
}
