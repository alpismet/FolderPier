import Foundation
import XCTest
@testable import PierCore

final class LocalizationTests: XCTestCase {
    func testAllTranslationsMatchEnglish() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FolderPier")
        let resources = root.appendingPathComponent("Resources")
        func strings(_ folder: URL) throws -> [String: String] {
            let data = try Data(contentsOf: folder.appendingPathComponent("Localizable.strings"))
            return try XCTUnwrap(PropertyListSerialization.propertyList(
                from: data, options: [], format: nil
            ) as? [String: String])
        }

        let english = try strings(resources.appendingPathComponent("en.lproj"))
        let locales = try FileManager.default.contentsOfDirectory(
            at: resources, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "lproj" }
        XCTAssertTrue(Set(["en.lproj", "tr.lproj", "pt-PT.lproj"]).isSubset(of: locales.map(\.lastPathComponent)))
        for locale in locales {
            let translated = try strings(locale)
            XCTAssertEqual(Set(english.keys), Set(translated.keys), locale.lastPathComponent)
            XCTAssertFalse(translated.values.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }
        for issue in LinkProblem.allCases {
            XCTAssertNotNil(english["problem." + issue.rawValue])
        }
        let sources = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        for file in sources where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8)
            for match in code.matches(of: /tr\("([A-Za-z.]+)"\)/) {
                XCTAssertNotNil(english[String(match.1)], String(match.1))
            }
        }
    }
}
