//
//  GarminCommandProcessor.swift
//  GarminSmartwatchKit
//
//  From mountrcg/Tai's WatchCommandProcessor (MIT).
//  https://github.com/mountrcg/Tai
//

import Foundation
import LoopKit

/// Validates and executes watch commands independent of the transport that delivered them.
protocol GarminCommandProcessing {
    /// Runs `request` at most once per app and request ID and returns its terminal result;
    /// a duplicate gets the cached result back without executing again.
    func process(_ request: GarminWatchCommandRequest) async -> GarminWatchCommandResult

    /// Override and temp target presets, sorted by display name, with the current command switches
    /// and limits.
    func presets() async -> GarminWatchCommandPresets
}

/// What the processor asks of the host app.
@MainActor protocol GarminCommandHost: AnyObject {
    /// Read fresh at every check.
    var commandSettings: GarminWatchSettings { get }
    /// `request` is the watch command the carbs are for.
    func addCarbEntry(_ grams: Double, date: Date, request: GarminWatchCommandRequest) async throws -> Double
    /// `nil` ends the running override.
    func enactOverride(_ presetID: String?) async throws
    /// `nil` ends the running temp target.
    func enactTempTarget(_ presetID: String?) async throws
    func overridePresets() async -> [TemporaryPreset]
    func activeOverride() async -> TemporaryScheduleOverride?
    /// `nil`: host has no temp targets (Loop).
    func tempTargetPresets() async -> [TemporaryPreset]?
    func activeTempTarget() async -> TemporaryScheduleOverride?
    func maximumCarbEntry() async -> Double?
}

/// Revocation epoch for watch commands; a command admitted under an older epoch was revoked.
///
/// Advanced synchronously before a command switch that turns off is stored, so an off-then-on
/// sequence that lands while a command is suspended still revokes it.
final class GarminCommandAuthorization: @unchecked Sendable {
    private let lock = NSLock()
    private var epoch: UInt64 = 0

    var current: UInt64 { lock.withLock { epoch } }

    /// Call before `new` is stored. Turning commands off always revokes, even when they are
    /// switched back on right after, and so does a change of command app; turning them on never does.
    func settingsWillChange(from old: GarminWatchSettings, to new: GarminWatchSettings) {
        let turnedOff = old.isCommandControlEnabled && !new.isCommandControlEnabled
        // With no command app before, nothing could be pending.
        let oldCommandApp = GarminCommandApp(old)
        let commandAppChanged = oldCommandApp != .none && oldCommandApp != GarminCommandApp(new)
        guard turnedOff || commandAppChanged else { return }
        lock.withLock { epoch += 1 }
    }

    /// Revokes every command admitted so far, as when the plugin is deleted.
    func revokeAll() {
        lock.withLock { epoch += 1 }
    }
}

/// Checks and runs the watch apps' commands against the host.
///
/// Only ever one app may send commands: the one `GarminCommandApp` names for the current settings.
///
/// Every side effect is preceded by a final check (freshness, revocation epoch, switch and command
/// app) with no `await` between the check and the host call; both run on the main actor.
///
/// Boluses and meal boluses are always refused.
@MainActor final class GarminCommandProcessor: GarminCommandProcessing {
    /// The watch talks to the phone directly over Bluetooth and a command arrives within seconds.
    /// 30 seconds, as Loop allows its Apple Watch app for boluses and carbs, keeps a late or
    /// replayed command from executing long after it was confirmed.
    nonisolated static let maximumCommandAge: TimeInterval = 30
    /// Clock skew tolerance for watches that run slightly ahead of the phone.
    nonisolated static let maximumCommandLead: TimeInterval = 60
    /// Never 0, although no bolus is accepted: the watch apps step their bolus picker by it.
    private static let placeholderBolusIncrement: Decimal = 0.05

    /// Weak: the host owns the processor.
    private weak var host: GarminCommandHost?
    private let authorization: GarminCommandAuthorization
    private let cache: GarminCommandRequestCache
    private let now: () -> Date
    private let log: (String) -> Void

    init(
        host: GarminCommandHost,
        authorization: GarminCommandAuthorization,
        store: GarminCommandStore = GarminCommandDefaultsStore.standard,
        now: @escaping () -> Date = Date.init,
        log: @escaping (String) -> Void = { _ in }
    ) {
        self.host = host
        self.authorization = authorization
        cache = GarminCommandRequestCache(store: store)
        self.now = now
        self.log = log
    }

    func process(_ request: GarminWatchCommandRequest) async -> GarminWatchCommandResult {
        let key = GarminCommandRequestCache.Key(appUUID: request.appUUID, requestID: request.requestID)
        let name = request.command.name

        // Before the cache, which stores every insulin request it admits.
        guard !request.command.isInsulin else {
            log("Garmin: \(name) rejected - boluses from the watch aren't supported")
            return .failure(GarminCommandMessage.bolusUnsupported)
        }

        let grant = authorization.current

        let ticket: GarminCommandRequestCache.Ticket
        switch await cache.admit(key, command: request.command, now: now()) {
        case let .accepted(admitted):
            ticket = admitted
        case let .completed(result):
            log("Garmin: duplicate \(name) request - returning cached result")
            return result
        case .interrupted:
            log("Garmin: duplicate \(name) request from before the app restarted, outcome unknown - rejected")
            return .failure(GarminCommandMessage.interrupted)
        case .inProgress:
            log("Garmin: duplicate \(name) request still in progress - rejected")
            return GarminWatchCommandResult(acknowledged: false, ackCode: .inProgress, message: GarminCommandMessage.inProgress)
        case .conflict:
            log("Garmin: request ID reused for a different command (\(name)) - rejected")
            return .failure(GarminCommandMessage.requestIDReused)
        case .full:
            log("Garmin: too many \(name) requests in progress - rejected")
            return .failure(GarminCommandMessage.tooManyRequests)
        }

        let result = await execute(request, grant: grant)
        await cache.complete(ticket, result: result)

        // The request ID is what the host keeps with a carb entry.
        log("Garmin: \(name) \(request.requestID.uuidString) -> \(result.ackCode.rawValue)")
        return result
    }

    func presets() async -> GarminWatchCommandPresets {
        guard let host else {
            return GarminWatchCommandPresets(overridePresets: [], tempTargetPresets: [])
        }
        let overrides = await host.overridePresets()
        let activeOverrideID = await Self.presetID(of: host.activeOverride())
        let tempTargets = await host.tempTargetPresets() ?? []
        let activeTempTargetID = await Self.presetID(of: host.activeTempTarget())
        let maxCarbs = await host.maximumCarbEntry()
        // read last, so a switch turned off is reported off in the very next reply
        let settings = host.commandSettings

        return GarminWatchCommandPresets(
            overridePresets: Self.sortedByName(overrides).map {
                GarminWatchPreset(name: $0.name, isEnabled: $0.id == activeOverrideID)
            },
            tempTargetPresets: Self.sortedByName(tempTargets).map {
                GarminWatchPreset(name: $0.name, isEnabled: $0.id == activeTempTargetID)
            },
            capabilities: GarminWatchCommandCapabilities(
                isCommandControlEnabled: settings.isCommandControlEnabled,
                isBolusCommandEnabled: false,
                maxBolus: 0,
                maxCarbs: Self.decimal(maxCarbs),
                bolusIncrement: Self.placeholderBolusIncrement
            )
        )
    }

    // MARK: - Validation

    private func execute(_ request: GarminWatchCommandRequest, grant: UInt64) async -> GarminWatchCommandResult {
        if let rejection = expiryRejection(for: request) ?? authorizationRejection(for: request, grant: grant) {
            return rejection
        }

        switch request.command {
        case .bolus,
             .mealBolus:
            // `process` refuses these already.
            return .failure(GarminCommandMessage.bolusUnsupported)
        case let .carbs(grams):
            return await carbs(grams, request: request, grant: grant)
        case let .activateOverride(name):
            return await activateOverride(named: name, request: request, grant: grant)
        case .cancelOverride:
            return await enact(.stopOverride, presetID: nil, request: request, grant: grant)
        case let .activateTempTarget(name):
            return await activateTempTarget(named: name, request: request, grant: grant)
        case .cancelTempTarget:
            return await cancelTempTarget(request: request, grant: grant)
        }
    }

    /// Re-checked after every wait: waiting for the host can outlast the window the request was
    /// admitted in.
    private func expiryRejection(for request: GarminWatchCommandRequest) -> GarminWatchCommandResult? {
        let age = now().timeIntervalSince(request.date)
        guard age <= Self.maximumCommandAge, age >= -Self.maximumCommandLead else {
            log("Garmin: \(request.command.name) timestamp outside the freshness window - rejected")
            return .failure(GarminCommandMessage.expired)
        }
        return nil
    }

    /// Re-read at every side-effect boundary: settings can change while a command is suspended.
    ///
    /// Settings are read before the epoch. The epoch advances before a switch-off is stored, so
    /// a check that still sees the switch on after an off-then-on sequence also sees the new epoch.
    private func authorizationRejection(for request: GarminWatchCommandRequest, grant: UInt64) -> GarminWatchCommandResult? {
        let name = request.command.name
        guard let settings = host?.commandSettings else {
            log("Garmin: \(name) rejected - host gone")
            return .failure(GarminCommandMessage.commandsDisabled)
        }
        guard authorization.current == grant else {
            log("Garmin: \(name) rejected - command settings changed while pending")
            return .failure(GarminCommandMessage.settingsChanged)
        }
        guard settings.isCommandControlEnabled else {
            log("Garmin: \(name) rejected - watch commands disabled")
            return .failure(GarminCommandMessage.commandsDisabled)
        }
        guard GarminCommandApp(settings).appUUID == request.appUUID else {
            log("Garmin: \(name) rejected - sent by an app that isn't the command app")
            return .failure(GarminCommandMessage.notCommandApp)
        }
        return nil
    }

    private enum Gate {
        case open(GarminCommandHost)
        case closed(GarminWatchCommandResult)
    }

    /// The linearization point of a command: callers call the host in the `.open` case with
    /// nothing awaited in between.
    private func finalCheck(for request: GarminWatchCommandRequest, grant: UInt64) -> Gate {
        if let rejection = expiryRejection(for: request) ?? authorizationRejection(for: request, grant: grant) {
            return .closed(rejection)
        }
        guard let host else { return .closed(.failure(GarminCommandMessage.commandsDisabled)) }
        return .open(host)
    }

    // MARK: - Carbs

    /// Refuses carbs above the host's maximum carb entry before anything is added; the host checks
    /// it again. Without a known maximum only the host checks.
    private func carbs(_ grams: Int, request: GarminWatchCommandRequest, grant: UInt64) async -> GarminWatchCommandResult {
        guard grams > 0 else { return .failure(GarminCommandMessage.invalidCarbs) }
        guard let host else { return .failure(GarminCommandMessage.commandsDisabled) }
        if let maximum = await host.maximumCarbEntry(), Double(grams) > maximum {
            log("Garmin: carbs rejected - above max carbs")
            return .failure(GarminCommandMessage.carbsAboveMaximum)
        }

        switch finalCheck(for: request, grant: grant) {
        case let .closed(result):
            return result
        case let .open(host):
            do {
                _ = try await host.addCarbEntry(Double(grams), date: request.date, request: request)
                return .success(.carbsLogged, GarminCommandMessage.carbsLogged)
            } catch {
                log("Garmin: adding carbs failed (\(Self.logDescription(error)))")
                return .failure(message(for: error, action: .carbs))
            }
        }
    }

    // MARK: - Adjustments

    private func activateOverride(named name: String, request: GarminWatchCommandRequest, grant: UInt64) async -> GarminWatchCommandResult {
        guard let host else { return .failure(GarminCommandMessage.commandsDisabled) }
        guard let preset = await Self.uniquePreset(named: name, in: host.overridePresets()) else {
            log("Garmin: override preset missing or ambiguous")
            return .failure(GarminCommandMessage.overrideNotFound)
        }
        return await enact(.startOverride, presetID: preset.id, request: request, grant: grant)
    }

    private func activateTempTarget(named name: String, request: GarminWatchCommandRequest, grant: UInt64) async -> GarminWatchCommandResult {
        guard let host else { return .failure(GarminCommandMessage.commandsDisabled) }
        guard let presets = await host.tempTargetPresets() else {
            log("Garmin: activateTempTarget rejected - host has no temp targets")
            return .failure(GarminCommandMessage.tempTargetsUnavailable)
        }
        guard let preset = Self.uniquePreset(named: name, in: presets) else {
            log("Garmin: temp target preset missing or ambiguous")
            return .failure(GarminCommandMessage.tempTargetNotFound)
        }
        return await enact(.startTempTarget, presetID: preset.id, request: request, grant: grant)
    }

    private func cancelTempTarget(request: GarminWatchCommandRequest, grant: UInt64) async -> GarminWatchCommandResult {
        guard let host else { return .failure(GarminCommandMessage.commandsDisabled) }
        guard await host.tempTargetPresets() != nil else {
            log("Garmin: cancelTempTarget rejected - host has no temp targets")
            return .failure(GarminCommandMessage.tempTargetsUnavailable)
        }
        return await enact(.stopTempTarget, presetID: nil, request: request, grant: grant)
    }

    /// Starts or ends an override or temp target; the host treats ending one when none runs as success.
    private func enact(_ action: Action, presetID: String?, request: GarminWatchCommandRequest, grant: UInt64) async -> GarminWatchCommandResult {
        switch finalCheck(for: request, grant: grant) {
        case let .closed(result):
            return result
        case let .open(host):
            do {
                if action == .startOverride || action == .stopOverride {
                    try await host.enactOverride(presetID)
                } else {
                    try await host.enactTempTarget(presetID)
                }
            } catch {
                log("Garmin: \(request.command.name) failed (\(Self.logDescription(error)))")
                return .failure(message(for: error, action: action))
            }
            switch action {
            case .startOverride: return .success(.overrideStarted, GarminCommandMessage.overrideStarted)
            case .stopOverride: return .success(.overrideStopped, GarminCommandMessage.overrideStopped)
            case .startTempTarget: return .success(.tempTargetStarted, GarminCommandMessage.tempTargetStarted)
            default: return .success(.tempTargetStopped, GarminCommandMessage.tempTargetStopped)
            }
        }
    }

    // MARK: - Presets

    /// Exact, case-sensitive match that ignores whether the preset is running; two presets that
    /// only differ in whitespace or case must not let the watch start the wrong one.
    private static func uniquePreset(named name: String, in presets: [TemporaryPreset]) -> TemporaryPreset? {
        let matches = presets.filter { $0.name == name }
        return matches.count == 1 ? matches.first : nil
    }

    private static func sortedByName(_ presets: [TemporaryPreset]) -> [TemporaryPreset] {
        presets.sorted {
            switch $0.name.localizedStandardCompare($1.name) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            // tie-break on raw names so equal display names keep a stable order
            case .orderedSame: return $0.name < $1.name
            }
        }
    }

    private static func presetID(of adjustment: TemporaryScheduleOverride?) -> String? {
        guard case let .preset(preset) = adjustment?.context else { return nil }
        return preset.id
    }

    /// Rounded to 6 places, to drop the binary approximation; 0 when
    /// unknown or not a positive number.
    private static func decimal(_ value: Double?) -> Decimal {
        guard let value, value.isFinite, value > 0 else { return 0 }
        var raw = Decimal(value)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 6, .plain)
        return rounded
    }

    // MARK: - Messages

    private enum Action: Equatable {
        case carbs
        case startOverride
        case stopOverride
        case startTempTarget
        case stopTempTarget
    }

    /// Never carries amounts or the host's own reason strings.
    private func message(for error: Error, action: Action) -> String {
        guard let error = error as? SmartwatchActionError else { return Self.fallbackMessage(for: action) }
        switch error {
        case .notAllowed:
            return GarminCommandMessage.notAllowed
        case .expiredRequest:
            return GarminCommandMessage.expired
        case .invalidAmount:
            return action == .carbs ? GarminCommandMessage.invalidCarbs : Self.fallbackMessage(for: action)
        case .exceedsMaximum:
            return action == .carbs ? GarminCommandMessage.carbsAboveMaximum : Self.fallbackMessage(for: action)
        case .unknownPreset:
            switch action {
            case .startOverride, .stopOverride: return GarminCommandMessage.overrideNotFound
            case .startTempTarget, .stopTempTarget: return GarminCommandMessage.tempTargetNotFound
            case .carbs: return Self.fallbackMessage(for: action)
            }
        // Only about boluses, which are never asked for.
        case .dailyLimitReached,
             .deliveryFailed,
             .exceedsRecommendation,
             .inProgress,
             .noRecentGlucose,
             .rateLimited:
            return Self.fallbackMessage(for: action)
        case .failed,
             .refusedByHost:
            return Self.fallbackMessage(for: action)
        }
    }

    private static func fallbackMessage(for action: Action) -> String {
        switch action {
        case .carbs: return GarminCommandMessage.carbsFailed
        case .startOverride: return GarminCommandMessage.overrideStartFailed
        case .stopOverride: return GarminCommandMessage.overrideStopFailed
        case .startTempTarget: return GarminCommandMessage.tempTargetStartFailed
        case .stopTempTarget: return GarminCommandMessage.tempTargetStopFailed
        }
    }

    /// Only the case name: the host's own reason can name amounts, and the host logs it itself.
    private static func logDescription(_ error: Error) -> String {
        guard let error = error as? SmartwatchActionError else { return "unexpected" }
        switch error {
        case .refusedByHost: return "refusedByHost"
        case .deliveryFailed: return "deliveryFailed"
        case .failed: return "failed"
        case .notAllowed: return "notAllowed"
        case .expiredRequest: return "expiredRequest"
        case .invalidAmount: return "invalidAmount"
        case .exceedsMaximum: return "exceedsMaximum"
        case .exceedsRecommendation: return "exceedsRecommendation"
        case .noRecentGlucose: return "noRecentGlucose"
        case .rateLimited: return "rateLimited"
        case .dailyLimitReached: return "dailyLimitReached"
        case .unknownPreset: return "unknownPreset"
        case .inProgress: return "inProgress"
        }
    }
}

/// User-facing acks; Tai's wording where it had one.
private enum GarminCommandMessage {
    // Shown on a small watch screen. Never amounts.

    static var interrupted: String {
        LocalizedString("The app restarted while this request was running. Check carbs and pump history before repeating.", comment: "Garmin watch ack: the command may have run before the app restarted")
    }
    static var inProgress: String { LocalizedString("Request is already in progress.", comment: "Garmin watch ack: duplicate of a running request") }
    static var requestIDReused: String { LocalizedString("This request was already used. Nothing was done.", comment: "Garmin watch ack: request ID reused for another command") }
    static var tooManyRequests: String { LocalizedString("Too many requests in progress. Try again.", comment: "Garmin watch ack: request cache full") }
    static var expired: String { LocalizedString("Command expired. Nothing was done. Try again.", comment: "Garmin watch ack: command too old or dated ahead") }
    static var settingsChanged: String { LocalizedString("Command settings changed on the phone. Nothing was done.", comment: "Garmin watch ack: a command switch changed while the command waited") }
    static var commandsDisabled: String { LocalizedString("Watch commands are off. Turn them on in the Garmin settings on the phone.", comment: "Garmin watch ack: commands switch off") }
    static var notCommandApp: String { LocalizedString("Commands are handled by another watch app.", comment: "Garmin watch ack: sent by an app that isn't the command app") }
    static var notAllowed: String { LocalizedString("Not allowed from the watch. Nothing was done.", comment: "Garmin watch ack: the host refused the action") }

    static var bolusUnsupported: String { LocalizedString("Boluses from the watch aren't supported. No bolus was delivered.", comment: "Garmin watch ack: bolus or meal bolus refused") }

    static var invalidCarbs: String { LocalizedString("Invalid carbs amount. Nothing was logged.", comment: "Garmin watch ack: carbs amount not positive") }
    static var carbsAboveMaximum: String { LocalizedString("Carbs are above the maximum carb entry. Nothing was logged.", comment: "Garmin watch ack: carbs over the host's maximum") }
    static var carbsLogged: String { LocalizedString("Carbs logged.", comment: "Garmin watch ack: carbs added") }
    static var carbsFailed: String { LocalizedString("Couldn't log carbs.", comment: "Garmin watch ack: carb entry failed") }

    static var overrideNotFound: String { LocalizedString("Override preset not found.", comment: "Garmin watch ack: no unique override preset with that name") }
    static var overrideStarted: String { LocalizedString("Override started.", comment: "Garmin watch ack: override started") }
    static var overrideStopped: String { LocalizedString("Override stopped.", comment: "Garmin watch ack: override stopped") }
    static var overrideStartFailed: String { LocalizedString("Couldn't start override.", comment: "Garmin watch ack: override start failed") }
    static var overrideStopFailed: String { LocalizedString("Couldn't stop override.", comment: "Garmin watch ack: override stop failed") }
    static var tempTargetsUnavailable: String { LocalizedString("This app has no temp targets.", comment: "Garmin watch ack: host without temp targets (Loop)") }
    static var tempTargetNotFound: String { LocalizedString("Temp target preset not found.", comment: "Garmin watch ack: no unique temp target preset with that name") }
    static var tempTargetStarted: String { LocalizedString("Temp target started.", comment: "Garmin watch ack: temp target started") }
    static var tempTargetStopped: String { LocalizedString("Temp target stopped.", comment: "Garmin watch ack: temp target stopped") }
    static var tempTargetStartFailed: String { LocalizedString("Couldn't start temp target.", comment: "Garmin watch ack: temp target start failed") }
    static var tempTargetStopFailed: String { LocalizedString("Couldn't stop temp target.", comment: "Garmin watch ack: temp target stop failed") }
}
