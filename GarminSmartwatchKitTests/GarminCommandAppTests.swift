import Foundation
import Testing

@testable import GarminSmartwatchKit

@Suite("Garmin command app") struct GarminCommandAppTests {
    private func settings(_ watchApp: GarminWatchApp?, commands: Bool = true) -> GarminWatchSettings {
        var settings = GarminWatchSettings()
        if let watchApp { settings.watchApp = watchApp }
        settings.isWatchAppEnabled = watchApp != nil
        settings.isCommandControlEnabled = commands
        return settings
    }

    @Test("The command app is the chosen watch app, whatever the watchface and with commands on or off; with none there is none",
          arguments: [GarminWatchApp.complication, .watchControls])
    func fromSettings(watchApp: GarminWatchApp) {
        for commands in [true, false] {
            for watchface in GarminWatchface.allCases {
                for isWatchfaceDataEnabled in [true, false] {
                    func with(_ app: GarminWatchApp?) -> GarminWatchSettings {
                        var settings = settings(app, commands: commands)
                        settings.watchface = watchface
                        settings.isWatchfaceDataEnabled = isWatchfaceDataEnabled
                        return settings
                    }
                    #expect(GarminCommandApp(with(watchApp)).appUUID == watchApp.appUUID)
                    #expect(GarminCommandApp(with(nil)) == .none)
                }
            }
        }
    }

    @Test("Each command app has its app UUID; none has no UUID") func appUUIDs() {
        #expect(GarminCommandApp.complication.appUUID == GarminWatchApp.complication.appUUID)
        #expect(GarminCommandApp.watchControls.appUUID == UUID(uuidString: "d504737e-8315-48d4-b07e-4c421ffb6f54"))
        #expect(GarminCommandApp.none.appUUID == nil)
        #expect(GarminCommandApp.appUUIDs == Set(GarminWatchApp.allCases.compactMap(\.appUUID)))
    }

    @Test("The owner the watch reads is the raw value") func rawValues() {
        #expect(GarminCommandApp.complication.rawValue == "complication")
        #expect(GarminCommandApp.watchControls.rawValue == "watchControls")
        #expect(GarminCommandApp.none.rawValue == "none")
        #expect(GarminCommandApp.watchControls.displayName == "Trio-WatchControls")
        #expect(GarminCommandApp.complication.displayName == GarminWatchApp.complication.displayName)
    }
}
