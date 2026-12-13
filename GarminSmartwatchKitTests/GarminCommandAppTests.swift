import Foundation
import Testing

@testable import GarminSmartwatchKit

@Suite("Garmin command app") struct GarminCommandAppTests {
    private func settings(_ watchface: GarminWatchface, commands: Bool, isWatchfaceDataEnabled: Bool = true) -> GarminWatchSettings {
        var settings = GarminWatchSettings()
        settings.watchface = watchface
        settings.isCommandControlEnabled = commands
        settings.isWatchfaceDataEnabled = isWatchfaceDataEnabled
        return settings
    }

    @Test(
        "The watchface decides the command app; commands on pick WatchControls next to any other watchface",
        arguments: [
            (GarminWatchface.complication, true, GarminCommandApp.complication),
            (.complication, false, .complication),
            (.trio, true, .watchControls),
            (.swissalpine, true, .watchControls),
            (.trio, false, .none),
            (.swissalpine, false, .none)
        ]
    ) func fromSettings(watchface: GarminWatchface, commands: Bool, expected: GarminCommandApp) {
        #expect(GarminCommandApp(settings(watchface, commands: commands)) == expected)
        // With Send to Watchface off Complication isn't registered, so it isn't the command app.
        let withoutWatchfaceData: GarminCommandApp = watchface == .complication
            ? (commands ? .watchControls : .none) : expected
        #expect(GarminCommandApp(settings(watchface, commands: commands, isWatchfaceDataEnabled: false)) == withoutWatchfaceData)
    }

    @Test("Each command app has its app UUID; none has no UUID") func appUUIDs() {
        #expect(GarminCommandApp.complication.appUUID == GarminWatchface.complication.watchfaceUUID)
        #expect(GarminCommandApp.watchControls.appUUID == GarminWatchControls.appUUID)
        #expect(GarminCommandApp.none.appUUID == nil)
        #expect(GarminWatchControls.appUUID == UUID(uuidString: "d504737e-8315-48d4-b07e-4c421ffb6f54"))
        #expect(GarminCommandApp.appUUIDs == [GarminWatchface.complication.watchfaceUUID!, GarminWatchControls.appUUID!])
    }

    @Test("The owner the watch reads is the raw value") func rawValues() {
        #expect(GarminCommandApp.complication.rawValue == "complication")
        #expect(GarminCommandApp.watchControls.rawValue == "watchControls")
        #expect(GarminCommandApp.none.rawValue == "none")
        #expect(GarminCommandApp.watchControls.displayName == "Trio-WatchControls")
        #expect(GarminCommandApp.complication.displayName == GarminWatchface.complication.displayName)
    }
}
