import Foundation
import Testing

@testable import GarminSmartwatchKit

@Suite("Garmin watch settings") struct GarminWatchSettingsTests {
    private func decode(_ json: String) throws -> GarminWatchSettings {
        try JSONDecoder().decode(GarminWatchSettings.self, from: Data(json.utf8))
    }

    @Test("Commands are off by default")
    func commandsOffByDefault() {
        #expect(GarminWatchSettings().isCommandControlEnabled == false)
    }

    @Test("Missing keys take their defaults and commands stay off")
    func missingKeysDefault() throws {
        let settings = try decode("{}")

        #expect(settings == GarminWatchSettings())
        #expect(settings.isCommandControlEnabled == false)
    }

    @Test("Settings from before commands existed keep their values and leave commands off")
    func previousVersionKeepsValues() throws {
        let json = """
        {"watchface": "complication", "datafield": "trio", "primaryAttributeChoice": "sensRatio", \
        "isWatchfaceDataEnabled": true}
        """
        let settings = try decode(json)

        #expect(settings.watchface == .trio, "Complication is now a watch app")
        #expect(settings.watchApp == .complication)
        #expect(settings.isWatchAppEnabled)
        #expect(settings.isWatchfaceDataEnabled == false)
        #expect(settings.datafield == .trio)
        #expect(settings.primaryAttributeChoice == .sensRatio)
        #expect(settings.isCommandControlEnabled == false)
    }

    @Test("An unreadable command setting decodes as off without resetting the others")
    func unreadableCommandSettingIsOff() throws {
        let settings = try decode(#"{"watchface": "swissalpine", "isCommandControlEnabled": "yes"}"#)

        #expect(settings.watchface == .swissalpine)
        #expect(settings.isCommandControlEnabled == false)
    }

    @Test("Commands turned on survive an encode and decode round trip")
    func roundTrip() throws {
        var settings = GarminWatchSettings()
        settings.watchface = .swissalpine
        settings.datafield = .loopgraph
        settings.isCommandControlEnabled = true

        let decoded = try JSONDecoder().decode(GarminWatchSettings.self, from: JSONEncoder().encode(settings))

        #expect(decoded == settings)
        #expect(decoded.isCommandControlEnabled)
    }
}
