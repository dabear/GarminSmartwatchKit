import Foundation
import LoopKit
import Testing

@testable import GarminSmartwatchKit

/// Covers what the processor decides before and around the host calls: freshness, the switch, the
/// command app, revocation, limits and deduplication. The host is faked.
@MainActor @Suite("Garmin command processor") struct GarminCommandProcessorTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let clock: GarminTestClock
    private let host: GarminFakeCommandHost
    private let authorization: GarminCommandAuthorization
    private let store: GarminCommandMemoryStore
    private let logs: GarminLogLines
    private let processor: GarminCommandProcessor
    /// The command app of the host's settings below: WatchControls as the watch app, commands on.
    private let appUUID = GarminWatchApp.watchControls.appUUID!
    private let complicationUUID = GarminWatchApp.complication.appUUID!

    init() {
        clock = GarminTestClock(start)
        host = GarminFakeCommandHost()
        authorization = GarminCommandAuthorization()
        store = GarminCommandMemoryStore()
        logs = GarminLogLines()
        var settings = GarminWatchSettings()
        settings.watchface = .trio
        settings.watchApp = .watchControls
        settings.isWatchAppEnabled = true
        settings.isCommandControlEnabled = true
        host.commandSettings = settings
        processor = GarminCommandProcessor(
            host: host,
            authorization: authorization,
            store: store,
            now: { [clock] in clock.now },
            log: { [logs] in logs.record($0) }
        )
    }

    private func request(
        _ command: GarminWatchCommand,
        id: UUID = UUID(),
        app: UUID? = nil,
        age: TimeInterval = 5
    ) -> GarminWatchCommandRequest {
        GarminWatchCommandRequest(requestID: id, appUUID: app ?? appUUID, date: clock.now.addingTimeInterval(-age), command: command)
    }

    /// The way the manager stores settings: the epoch first, then the new value.
    private func changeSettings(_ change: (inout GarminWatchSettings) -> Void) {
        let old = host.commandSettings
        var new = old
        change(&new)
        authorization.settingsWillChange(from: old, to: new)
        host.commandSettings = new
    }

    /// Off and straight back on, as a quick toggle that lands while a command waits.
    private func toggleOffAndOn() {
        changeSettings { $0.isCommandControlEnabled = false }
        changeSettings { $0.isCommandControlEnabled = true }
    }

    private func preset(_ name: String, id: String) -> TemporaryPreset {
        TemporaryPreset(
            id: id,
            symbol: nil,
            name: name,
            settings: TemporaryPresetSettings(targetRange: nil, insulinNeedsScaleFactor: 1.2),
            duration: .indefinite
        )
    }

    private func running(_ preset: TemporaryPreset) -> TemporaryScheduleOverride {
        TemporaryScheduleOverride(
            context: .preset(preset),
            settings: preset.settings,
            startDate: start,
            duration: .indefinite,
            enactTrigger: .local,
            syncIdentifier: UUID()
        )
    }

    /// The watch's request ID is logged on purpose; a random one can hold the digits looked for.
    private func withoutRequestIDs(_ line: String) -> String {
        line.replacingOccurrences(
            of: "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}",
            with: "<request ID>",
            options: .regularExpression
        )
    }

    // MARK: - Boluses

    @Test(
        "Boluses and meal boluses are refused without calling the host or storing anything",
        arguments: [GarminWatchCommand.bolus(1), .mealBolus(carbs: 10, bolus: 1), .bolus(0), .mealBolus(carbs: 0, bolus: 1)]
    ) func insulinRefused(command: GarminWatchCommand) async {
        let request = request(command)

        // The second is a resend.
        for _ in 0 ..< 2 {
            #expect(await processor.process(request) == .failure("Boluses from the watch aren't supported. No bolus was delivered."))
        }
        #expect(host.calls.isEmpty)
        #expect(store.insulinRequests.isEmpty)
        #expect(store.lastBolusEnactment == nil)
    }

    // MARK: - Freshness and the switch

    @Test(
        "Only commands within the freshness window run",
        arguments: [(-61.0, false), (-60.0, true), (0.0, true), (30.0, true), (31.0, false)]
    ) func freshnessWindow(age: TimeInterval, accepted: Bool) async {
        let result = await processor.process(request(.carbs(10), age: age))

        #expect(result.acknowledged == accepted)
        #expect(host.calls.count == (accepted ? 1 : 0))
        if !accepted {
            #expect(result.message == "Command expired. Nothing was done. Try again.")
        }
    }

    @Test("Master switch off rejects every command without calling the host") func masterSwitchOff() async {
        host.overrides = [preset("Sport", id: "sport")]
        host.tempTargets = [preset("Walk", id: "walk")]
        changeSettings { $0.isCommandControlEnabled = false }

        let commands: [GarminWatchCommand] = [
            .carbs(10),
            .activateOverride(name: "Sport"), .cancelOverride,
            .activateTempTarget(name: "Walk"), .cancelTempTarget
        ]
        for command in commands {
            let result = await processor.process(request(command))
            #expect(result == .failure("Watch commands are off. Turn them on in the Garmin settings on the phone."))
        }
        #expect(host.calls.isEmpty)
    }

    @Test("A switch the host reports off is enforced even without an epoch change") func switchReadFresh() async {
        // no settingsWillChange: the processor still reads the switch at every check
        host.commandSettings.isCommandControlEnabled = false

        #expect(await processor.process(request(.carbs(10))).acknowledged == false)
        #expect(host.calls.isEmpty)
    }

    @Test("Carbs that expire while they wait for the host are not added") func expiredWhileWaiting() async {
        host.maxCarbsGate = GarminTestGate()
        let pending = Task { await processor.process(request(.carbs(40), age: GarminCommandProcessor.maximumCommandAge - 10)) }
        await host.maxCarbsGate?.waitForArrivals()

        clock.advance(by: 20)
        host.maxCarbsGate?.open()

        #expect(await pending.value == .failure("Command expired. Nothing was done. Try again."))
        #expect(host.calls.isEmpty)
    }

    // MARK: - Authorization epoch

    @Test("Turning commands off advances the epoch; turning them on does not") func authorizationEpoch() {
        var on = GarminWatchSettings()
        on.isCommandControlEnabled = true
        var off = on
        off.isCommandControlEnabled = false

        let epoch = authorization.current
        authorization.settingsWillChange(from: off, to: on)
        authorization.settingsWillChange(from: on, to: on)
        #expect(authorization.current == epoch)

        authorization.settingsWillChange(from: on, to: off)
        #expect(authorization.current == epoch + 1)
    }

    @Test("Changing the command app advances the epoch, unless there was none") func commandAppEpoch() {
        func settings(_ watchApp: GarminWatchApp?, commands: Bool) -> GarminWatchSettings {
            var settings = GarminWatchSettings()
            if let watchApp { settings.watchApp = watchApp }
            settings.isWatchAppEnabled = watchApp != nil
            settings.isCommandControlEnabled = commands
            return settings
        }
        let watchControls = settings(.watchControls, commands: true)
        let complication = settings(.complication, commands: true)
        let none = settings(nil, commands: true)
        #expect(GarminCommandApp(watchControls) == .watchControls)
        #expect(GarminCommandApp(complication) == .complication)
        #expect(GarminCommandApp(none) == .none)

        let epoch = authorization.current
        authorization.settingsWillChange(from: watchControls, to: complication)
        #expect(authorization.current == epoch + 1, "WatchControls to Complication")
        authorization.settingsWillChange(from: complication, to: watchControls)
        #expect(authorization.current == epoch + 2, "Complication to WatchControls")

        // The watch app stays the command app with commands off; the master switch then decides
        authorization.settingsWillChange(from: complication, to: settings(.complication, commands: false))
        #expect(authorization.current == epoch + 3, "Commands turned off still revoke")

        // nothing could be pending without a command app
        authorization.settingsWillChange(from: none, to: watchControls)
        authorization.settingsWillChange(from: none, to: complication)
        #expect(authorization.current == epoch + 3, "From no command app")

        // same command app
        var otherWatchface = watchControls
        otherWatchface.watchface = .swissalpine
        authorization.settingsWillChange(from: watchControls, to: otherWatchface)
        authorization.settingsWillChange(from: settings(.complication, commands: false), to: complication)
        #expect(authorization.current == epoch + 3, "The command app stays")
    }

    // MARK: - Command app

    @Test("Only the chosen watch app may send commands, whatever the settings, and none while commands are off")
    func onlyEverOneApp() async {
        let watchfaceIDs = GarminWatchface.allCases.compactMap(\.watchfaceUUID)
        let datafieldIDs = GarminDatafield.allCases.compactMap(\.datafieldUUID)
        let watchAppIDs = GarminWatchApp.allCases.compactMap(\.appUUID)
        let senders = Set(watchfaceIDs + datafieldIDs + watchAppIDs + [UUID()])

        for watchface in GarminWatchface.allCases {
            for isWatchfaceDataEnabled in [true, false] {
                for watchApp in [GarminWatchApp?.none] + GarminWatchApp.allCases.map(Optional.some) {
                    for commands in [true, false] {
                        changeSettings {
                            $0.watchface = watchface
                            $0.isWatchfaceDataEnabled = isWatchfaceDataEnabled
                            if let watchApp { $0.watchApp = watchApp }
                            $0.isWatchAppEnabled = watchApp != nil
                            $0.isCommandControlEnabled = commands
                        }
                        let callsBefore = host.calls.count
                        var accepted: [UUID] = []
                        for sender in senders {
                            let result = await processor.process(request(.carbs(10), app: sender))
                            if result.acknowledged { accepted.append(sender) }
                        }

                        let expected: [UUID] = commands ? [watchApp?.appUUID].compactMap { $0 } : []
                        let combination = "\(watchface), watchface data \(isWatchfaceDataEnabled), \(String(describing: watchApp)), commands \(commands)"
                        #expect(accepted == expected, "\(combination)")
                        #expect(host.calls.count - callsBefore == accepted.count, "\(combination)")
                    }
                }
            }
        }
    }

    @Test(
        "Only the current command app's commands run",
        arguments: [
            (GarminWatchApp.watchControls, true, false),
            (.complication, true, true),
            (.complication, false, false)
        ]
    ) func onlyCommandApp(watchApp: GarminWatchApp, sentByComplication: Bool, isAccepted: Bool) async {
        changeSettings { $0.watchApp = watchApp }
        let sender = sentByComplication ? complicationUUID : appUUID

        let result = await processor.process(request(.carbs(10), app: sender))

        #expect(result.acknowledged == isAccepted)
        #expect(host.calls.count == (isAccepted ? 1 : 0))
        if !isAccepted {
            #expect(result == .failure("Commands are handled by another watch app."))
        }
    }

    @Test("Each command app is refused while the other one is current", arguments: [false, true])
    func bothDirections(complicationIsCurrent: Bool) async {
        changeSettings { $0.watchApp = complicationIsCurrent ? .complication : .watchControls }
        let current = complicationIsCurrent ? complicationUUID : appUUID
        let other = complicationIsCurrent ? appUUID : complicationUUID
        host.overrides = [preset("Sport", id: "sport")]
        let commands: [GarminWatchCommand] = [
            .carbs(10),
            .activateOverride(name: "Sport"), .cancelOverride, .cancelTempTarget
        ]

        for command in commands {
            let result = await processor.process(request(command, app: other))
            #expect(result == .failure("Commands are handled by another watch app."), "\(command)")
        }
        #expect(host.calls.isEmpty)
        #expect(await processor.process(request(.carbs(10), app: current)).acknowledged)
    }

    @Test("An unknown app is never the command app") func unknownApp() async {
        for watchApp in [GarminWatchApp.watchControls, .complication] {
            changeSettings { $0.watchApp = watchApp }
            #expect(await processor.process(request(.carbs(10), app: UUID())) == .failure("Commands are handled by another watch app."))
        }
        #expect(host.calls.isEmpty)
    }

    @Test("With Watch App None, no app may send") func noWatchApp() async {
        changeSettings { $0.isWatchAppEnabled = false }
        for app in [appUUID, complicationUUID, UUID()] {
            let result = await processor.process(request(.carbs(10), app: app))
            #expect(result == .failure("Commands are handled by another watch app."))
        }
        #expect(host.calls.isEmpty)
    }

    @Test("The switch is reported before the command app") func checkOrder() async {
        changeSettings { $0.isCommandControlEnabled = false }
        #expect(await processor.process(request(.carbs(10), app: complicationUUID)) == .failure("Watch commands are off. Turn them on in the Garmin settings on the phone."))
        #expect(await processor.process(request(.carbs(10))) == .failure("Watch commands are off. Turn them on in the Garmin settings on the phone."))
        #expect(host.calls.isEmpty)
    }

    @Test("With commands off the watch app is still the command app, and refused by the master switch") func complicationCommandsOff() async {
        changeSettings {
            $0.watchApp = .complication
            $0.isCommandControlEnabled = false
        }

        #expect(await processor.process(request(.carbs(10), app: complicationUUID)) == .failure("Watch commands are off. Turn them on in the Garmin settings on the phone."))
        #expect(host.calls.isEmpty)
    }

    @Test("A refusal for the wrong app is cached like any rejection") func wrongAppRejectionCached() async {
        let request = request(.carbs(10), app: complicationUUID)
        let first = await processor.process(request)
        changeSettings { $0.watchApp = .complication }

        #expect(await processor.process(request) == first)
        #expect(host.calls.isEmpty)
    }

    @Test("A refusal for the wrong app is logged without amounts") func wrongAppLogged() async {
        _ = await processor.process(request(.carbs(88), app: complicationUUID))

        #expect(logs.lines.contains { $0.contains("isn't the command app") })
        for line in logs.lines {
            #expect(!withoutRequestIDs(line).contains("88"), "\(line)")
        }
    }

    // MARK: - Carbs

    @Test("Carbs are added with the command date") func carbs() async {
        let request = request(.carbs(42))
        let result = await processor.process(request)

        #expect(result == .success(.carbsLogged, "Carbs logged."))
        #expect(host.calls == [.carbs(42, request.date)])
        #expect(host.requests == [request])
    }

    @Test("Carbs above the host's maximum are rejected; exactly the maximum is allowed") func maxCarbs() async {
        host.maxCarbs = 50

        #expect(await processor.process(request(.carbs(51))) == .failure("Carbs are above the maximum carb entry. Nothing was logged."))
        #expect(host.calls.isEmpty)
        #expect(await processor.process(request(.carbs(50))).acknowledged)
    }

    @Test("Without a known maximum only the host checks carbs") func unknownMaxCarbs() async {
        host.maxCarbs = nil
        #expect(await processor.process(request(.carbs(500))).acknowledged)
    }

    @Test("Non-positive carbs are rejected without calling the host", arguments: [0, -5]) func nonPositiveCarbs(grams: Int) async {
        #expect(await processor.process(request(.carbs(grams))) == .failure("Invalid carbs amount. Nothing was logged."))
        #expect(host.calls.isEmpty)
    }

    @Test("Host carb errors map to safe messages") func carbsErrors() async {
        host.carbsError = SmartwatchActionError.exceedsMaximum
        #expect(await processor.process(request(.carbs(10))) == .failure("Carbs are above the maximum carb entry. Nothing was logged."))

        host.carbsError = SmartwatchActionError.failed("secret 42 g")
        #expect(await processor.process(request(.carbs(10))) == .failure("Couldn't log carbs."))
    }

    @Test("Host errors that are only about boluses read as the command's own failure") func bolusOnlyErrors() async {
        let errors: [SmartwatchActionError] = [
            .dailyLimitReached, .deliveryFailed("secret"), .exceedsRecommendation, .inProgress, .noRecentGlucose, .rateLimited
        ]
        for error in errors {
            host.carbsError = error
            #expect(await processor.process(request(.carbs(10))) == .failure("Couldn't log carbs."), "\(error)")
        }
    }

    // MARK: - Deduplication

    @Test("A completed duplicate replays its result without executing again") func completedDuplicate() async {
        let request = request(.carbs(10))
        let first = await processor.process(request)
        let replay = await processor.process(request)

        #expect(replay == first)
        #expect(host.calls.count == 1)
    }

    @Test("Rejections are cached as terminal results too") func rejectionCached() async {
        changeSettings { $0.isCommandControlEnabled = false }
        let request = request(.carbs(10))
        let first = await processor.process(request)
        changeSettings { $0.isCommandControlEnabled = true }

        #expect(await processor.process(request) == first)
        #expect(host.calls.isEmpty)
    }

    @Test("A duplicate of an in-flight request gets in_progress") func inFlightDuplicate() async {
        host.carbsGate = GarminTestGate()
        let request = request(.carbs(10))
        let pending = Task { await processor.process(request) }
        await host.carbsGate?.waitForArrivals()

        let duplicate = await processor.process(request)
        #expect(duplicate.acknowledged == false)
        #expect(duplicate.ackCode == .inProgress)

        host.carbsGate?.open()
        #expect(await pending.value.acknowledged)
        #expect(host.calls.count == 1)
    }

    @Test("Reusing a request ID for another command is rejected") func conflict() async {
        let id = UUID()
        _ = await processor.process(request(.carbs(10), id: id))
        let result = await processor.process(request(.carbs(20), id: id))

        #expect(result == .failure("This request was already used. Nothing was done."))
        #expect(host.calls.count == 1)
    }

    @Test("Request IDs are scoped per app") func scopedPerApp() async {
        let id = UUID()
        #expect(await processor.process(request(.carbs(10), id: id)).acknowledged)
        // only the command app runs commands, so the other app becomes it
        changeSettings { $0.watchApp = .complication }
        #expect(await processor.process(request(.carbs(10), id: id, app: complicationUUID)).acknowledged)
        #expect(host.calls.count == 2)
    }

    // MARK: - Presets

    @Test("Activating an override uses the exact preset's id") func activateOverride() async {
        host.overrides = [preset("Sport", id: "sport"), preset("Sport ", id: "sport-space")]

        let result = await processor.process(request(.activateOverride(name: "Sport")))

        #expect(result == .success(.overrideStarted, "Override started."))
        #expect(host.calls == [.override("sport")])
    }

    @Test(
        "Missing, ambiguous or differently cased override names are rejected",
        arguments: ["Missing", "Sport", "run"]
    ) func overrideNotUnique(name: String) async {
        host.overrides = [preset("Sport", id: "a"), preset("Sport", id: "b"), preset("Run", id: "run")]

        #expect(await processor.process(request(.activateOverride(name: name))) == .failure("Override preset not found."))
        #expect(host.calls.isEmpty)
    }

    @Test("Cancelling ends the running override or temp target") func cancel() async {
        #expect(await processor.process(request(.cancelOverride)) == .success(.overrideStopped, "Override stopped."))
        #expect(await processor.process(request(.cancelTempTarget)) == .success(.tempTargetStopped, "Temp target stopped."))
        #expect(host.calls == [.override(nil), .tempTarget(nil)])
    }

    @Test("Activating a temp target uses the exact preset's id") func activateTempTarget() async {
        host.tempTargets = [preset("Walk", id: "walk"), preset("walk", id: "lower")]

        #expect(await processor.process(request(.activateTempTarget(name: "Walk"))) == .success(.tempTargetStarted, "Temp target started."))
        #expect(host.calls == [.tempTarget("walk")])
    }

    @Test("Temp target commands fail when the host has no temp targets") func noTempTargets() async {
        host.tempTargets = nil

        #expect(await processor.process(request(.activateTempTarget(name: "Walk"))) == .failure("This app has no temp targets."))
        #expect(await processor.process(request(.cancelTempTarget)) == .failure("This app has no temp targets."))
        #expect(host.calls.isEmpty)
    }

    @Test("Host adjustment errors map to safe messages") func adjustmentErrors() async {
        host.overrides = [preset("Sport", id: "sport")]
        host.overrideError = SmartwatchActionError.unknownPreset
        #expect(await processor.process(request(.activateOverride(name: "Sport"))) == .failure("Override preset not found."))

        host.overrideError = SmartwatchActionError.failed("secret")
        #expect(await processor.process(request(.activateOverride(name: "Sport"))) == .failure("Couldn't start override."))
        #expect(await processor.process(request(.cancelOverride)) == .failure("Couldn't stop override."))

        host.tempTargetError = SmartwatchActionError.refusedByHost("secret")
        #expect(await processor.process(request(.cancelTempTarget)) == .failure("Couldn't stop temp target."))
    }

    @Test("Presets are sorted by name and report which one runs") func presetsSorted() async {
        let running = preset("A", id: "upper-a")
        host.overrides = [preset("b", id: "b"), preset("10", id: "10"), running, preset("9", id: "9")]
        host.runningOverride = self.running(running)
        let walk = preset("Walk", id: "walk")
        host.tempTargets = [walk, preset("Eat soon", id: "eat")]
        host.runningTempTarget = self.running(walk)

        let presets = await processor.presets()

        #expect(presets.overridePresets.map(\.name) == ["9", "10", "A", "b"])
        #expect(presets.overridePresets.filter(\.isEnabled).map(\.name) == ["A"])
        #expect(presets.tempTargetPresets == [
            GarminWatchPreset(name: "Eat soon", isEnabled: false),
            GarminWatchPreset(name: "Walk", isEnabled: true)
        ])
    }

    @Test("Presets read with commands off, and report no temp targets for a host without them") func presetsWithoutTempTargets() async {
        changeSettings { $0.isCommandControlEnabled = false }
        host.overrides = [preset("Sport", id: "sport")]
        host.tempTargets = nil

        let presets = await processor.presets()

        #expect(presets.overridePresets == [GarminWatchPreset(name: "Sport", isEnabled: false)])
        #expect(presets.tempTargetPresets.isEmpty)
        #expect(presets.capabilities.isCommandControlEnabled == false)
        #expect(presets.capabilities.isBolusCommandEnabled == false)
    }

    @Test("Capabilities come from the host and the switch, with bolus always off") func capabilities() async {
        host.maxCarbs = 120

        let capabilities = await processor.presets().capabilities

        // The increment is never 0: the watch apps step their bolus picker by it.
        #expect(capabilities == GarminWatchCommandCapabilities(
            isCommandControlEnabled: true,
            isBolusCommandEnabled: false,
            maxBolus: 0,
            maxCarbs: 120,
            bolusIncrement: 0.05
        ))

        host.maxCarbs = nil
        #expect(await processor.presets().capabilities.maxCarbs == 0)
    }

    // MARK: - Revocation while waiting

    @Test("Turning commands off and on while carbs wait for the maximum adds nothing") func carbsRevokedWhileWaiting() async {
        host.maxCarbsGate = GarminTestGate()
        let pending = Task { await processor.process(request(.carbs(40))) }
        await host.maxCarbsGate?.waitForArrivals()

        toggleOffAndOn()
        host.maxCarbsGate?.open()

        #expect(await pending.value == .failure("Command settings changed on the phone. Nothing was done."))
        #expect(host.calls.isEmpty)
        #expect(await processor.process(request(.carbs(40))).acknowledged, "New commands run under the new settings")
    }

    @Test("Revoking everything, as when the plugin is deleted, stops carbs that wait") func revokeAll() async {
        host.maxCarbsGate = GarminTestGate()
        let pending = Task { await processor.process(request(.carbs(40))) }
        await host.maxCarbsGate?.waitForArrivals()

        authorization.revokeAll()
        host.maxCarbsGate?.open()

        #expect(await pending.value.acknowledged == false)
        #expect(host.calls.isEmpty)
    }

    @Test(
        "Switching to another watch app while carbs wait adds nothing",
        arguments: [(GarminWatchApp.watchControls, GarminWatchApp.complication), (.complication, .watchControls)]
    ) func carbsRevokedBySwitchingWatchApp(from: GarminWatchApp, to: GarminWatchApp) async {
        changeSettings { $0.watchApp = from }
        let sender = GarminCommandApp(host.commandSettings).appUUID!
        host.maxCarbsGate = GarminTestGate()
        let pending = Task { await processor.process(request(.carbs(40), app: sender)) }
        await host.maxCarbsGate?.waitForArrivals()

        changeSettings { $0.watchApp = to }
        host.maxCarbsGate?.open()

        #expect(await pending.value == .failure("Command settings changed on the phone. Nothing was done."))
        #expect(host.calls.isEmpty)
    }

    @Test("A watchface switch that keeps the command app does not revoke a waiting command") func watchfaceSwitchKeepsCommandApp() async {
        host.maxCarbsGate = GarminTestGate()
        let pending = Task { await processor.process(request(.carbs(40))) }
        await host.maxCarbsGate?.waitForArrivals()

        changeSettings { $0.watchface = .swissalpine }
        host.maxCarbsGate?.open()

        #expect(await pending.value.acknowledged)
        #expect(host.calls.count == 1)
    }

    @Test("A command that waits while the watch app is switched away and back is still revoked") func watchAppRoundTrip() async {
        host.maxCarbsGate = GarminTestGate()
        let pending = Task { await processor.process(request(.carbs(40))) }
        await host.maxCarbsGate?.waitForArrivals()

        changeSettings { $0.watchApp = .complication }
        changeSettings { $0.watchApp = .watchControls }
        host.maxCarbsGate?.open()

        #expect(await pending.value == .failure("Command settings changed on the phone. Nothing was done."))
        #expect(host.calls.isEmpty)
    }

    @Test(
        "A switch toggled while an adjustment loads presets stops it",
        arguments: [GarminWatchCommand.activateOverride(name: "Sport"), .activateTempTarget(name: "Walk"), .cancelTempTarget]
    ) func adjustmentRevokedWhileLoading(command: GarminWatchCommand) async {
        host.overrides = [preset("Sport", id: "sport")]
        host.tempTargets = [preset("Walk", id: "walk")]
        host.presetsGate = GarminTestGate()
        let pending = Task { await processor.process(request(command)) }
        await host.presetsGate?.waitForArrivals()

        toggleOffAndOn()
        host.presetsGate?.open()

        #expect(await pending.value == .failure("Command settings changed on the phone. Nothing was done."))
        #expect(host.calls.isEmpty)
    }

    // MARK: - Safe logging

    @Test("Logs and acks never carry amounts or preset names") func safeLogging() async {
        host.overrides = [preset("Secret Sport", id: "sport")]
        _ = await processor.process(request(.carbs(42)))
        _ = await processor.process(request(.bolus(4.25)))
        _ = await processor.process(request(.mealBolus(carbs: 42, bolus: 3.75)))
        _ = await processor.process(request(.activateOverride(name: "Secret Sport")))
        _ = await processor.process(request(.activateOverride(name: "Secret Missing")))

        #expect(!logs.lines.isEmpty)
        for line in logs.lines {
            let text = withoutRequestIDs(line)
            #expect(!text.contains("42") && !text.contains("4.25") && !text.contains("3.75") && !text.contains("Secret"), "\(line)")
        }
    }
}

// MARK: - Test doubles

@MainActor final class GarminFakeCommandHost: GarminCommandHost {
    enum Call: Equatable {
        case carbs(Double, Date)
        case override(String?)
        case tempTarget(String?)
    }

    var commandSettings = GarminWatchSettings()
    private(set) var calls: [Call] = []
    /// The watch requests passed with carb entries, in order.
    private(set) var requests: [GarminWatchCommandRequest] = []

    var carbsError: Error?
    var overrideError: Error?
    var tempTargetError: Error?

    var overrides: [TemporaryPreset] = []
    var runningOverride: TemporaryScheduleOverride?
    var tempTargets: [TemporaryPreset]? = []
    var runningTempTarget: TemporaryScheduleOverride?
    var maxCarbs: Double? = 100

    /// Parks a call after it was recorded, so the request counts as received by the host.
    var carbsGate: GarminTestGate?
    /// Park a read before the processor gets its answer.
    var presetsGate: GarminTestGate?
    var maxCarbsGate: GarminTestGate?

    func addCarbEntry(_ grams: Double, date: Date, request: GarminWatchCommandRequest) async throws -> Double {
        calls.append(.carbs(grams, date))
        requests.append(request)
        await carbsGate?.pass()
        if let carbsError { throw carbsError }
        return grams
    }

    func enactOverride(_ presetID: String?) async throws {
        if let overrideError { throw overrideError }
        calls.append(.override(presetID))
    }

    func enactTempTarget(_ presetID: String?) async throws {
        if let tempTargetError { throw tempTargetError }
        calls.append(.tempTarget(presetID))
    }

    func overridePresets() async -> [TemporaryPreset] {
        await presetsGate?.pass()
        return overrides
    }

    func activeOverride() async -> TemporaryScheduleOverride? { runningOverride }

    func tempTargetPresets() async -> [TemporaryPreset]? {
        await presetsGate?.pass()
        return tempTargets
    }

    func activeTempTarget() async -> TemporaryScheduleOverride? { runningTempTarget }

    func maximumCarbEntry() async -> Double? {
        await maxCarbsGate?.pass()
        return maxCarbs
    }
}

/// Parks callers until opened, and lets a test wait until a call arrived.
@MainActor final class GarminTestGate {
    private var isOpen = false
    private var arrivals = 0
    private var parked: [CheckedContinuation<Void, Never>] = []
    private var arrivalWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func pass() async {
        arrivals += 1
        let reached = arrivalWaiters.filter { $0.count <= arrivals }
        arrivalWaiters.removeAll { $0.count <= arrivals }
        reached.forEach { $0.continuation.resume() }
        guard !isOpen else { return }
        await withCheckedContinuation { parked.append($0) }
    }

    func open() {
        isOpen = true
        let waiting = parked
        parked = []
        waiting.forEach { $0.resume() }
    }

    func waitForArrivals(_ count: Int = 1) async {
        guard arrivals < count else { return }
        await withCheckedContinuation { arrivalWaiters.append((count, $0)) }
    }
}

final class GarminLogLines: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []

    var lines: [String] { lock.withLock { stored } }

    func record(_ line: String) {
        lock.withLock { stored.append(line) }
    }
}
