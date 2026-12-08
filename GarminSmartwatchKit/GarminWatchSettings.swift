//
//  GarminWatchSettings.swift
//  GarminSmartwatchKit
//
//  From Trio's GarminWatchSettings and GarminDevice (Trio contributors, MIT).
//

import ConnectIQ
import Foundation

// MARK: - Display choices

/// Shown next to glucose by the Trio and SwissAlpine watchfaces and datafields.
public enum GarminPrimaryAttributeChoice: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    case cob
    case isf
    case sensRatio

    public var displayName: String {
        switch self {
        case .cob: return LocalizedString("COB", comment: "Garmin display choice: carbs on board")
        case .isf: return LocalizedString("ISF", comment: "Garmin display choice: insulin sensitivity")
        case .sensRatio: return LocalizedString("Sens Ratio", comment: "Garmin display choice: sensitivity ratio")
        }
    }
}

/// The second value the watchfaces and datafields show.
public enum GarminSecondaryAttributeChoice: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    case tbr
    case eventualBG

    public var displayName: String {
        switch self {
        case .tbr: return LocalizedString("TBR", comment: "Garmin display choice: temp basal rate")
        case .eventualBG: return LocalizedString("evBG", comment: "Garmin display choice: eventual glucose")
        }
    }
}

/// How the watch colours glucose.
public enum GarminGlucoseColorScheme: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    /// The wire format the watch apps read.
    case staticColor = "static"
    case dynamicColor = "dynamic"

    public var displayName: String {
        switch self {
        case .staticColor: return LocalizedString("Static", comment: "Garmin glucose colour scheme: static")
        case .dynamicColor: return LocalizedString("Dynamic", comment: "Garmin glucose colour scheme: dynamic")
        }
    }
}

/// Which readings the watch's time in range counts.
public enum GarminTimeInRangePeriod: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    /// Since midnight in the phone's time zone.
    case today
    case past24Hours

    public var displayName: String {
        switch self {
        case .past24Hours: return LocalizedString("Past 24 Hours", comment: "Garmin time in range: the past 24 hours")
        case .today: return LocalizedString("Today", comment: "Garmin time in range: since midnight")
        }
    }

    /// The oldest reading counted.
    public func start(now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .past24Hours: return now.addingTimeInterval(-24 * 60 * 60)
        case .today: return calendar.startOfDay(for: now)
        }
    }
}

/// The glucose range the watch's time in range counts as in range, as Trio's home
/// stats panel: a lower limit of 70 (Standard) or 63 (Extended) mg/dL, Trio's
/// `TimeInRangeType.bottomThreshold`, up to a fixed 180.
public enum GarminTimeInRangeTarget: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    case standard
    case extended

    /// In mg/dL, both ends in range.
    public var bounds: ClosedRange<Double> {
        switch self {
        case .standard: return 70 ... 180
        case .extended: return 63 ... 180
        }
    }

    /// "Standard (70–180 mg/dL)", or with "3.9–10.0 mmol/L" for a host that shows mmol/L.
    public func displayName(isMillimolesPerLiter: Bool) -> String {
        if isMillimolesPerLiter {
            switch self {
            case .standard: return LocalizedString("Standard (3.9–10.0 mmol/L)", comment: "Garmin time in range: 70–180 mg/dL in mmol/L")
            case .extended: return LocalizedString("Extended (3.5–10.0 mmol/L)", comment: "Garmin time in range: 63–180 mg/dL in mmol/L")
            }
        }
        switch self {
        case .standard: return LocalizedString("Standard (70–180 mg/dL)", comment: "Garmin time in range: Trio's standard lower limit")
        case .extended: return LocalizedString("Extended (63–180 mg/dL)", comment: "Garmin time in range: Trio's extended lower limit")
        }
    }
}

// MARK: - Watch apps

/// The optional parts of the payload a watch app reads. Each app gets only those it
/// reads, and the settings show only those the chosen apps read. Glucose, trend,
/// IOB, COB, basal and the other values every app shows always go.
public struct GarminPayloadContent: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// The Primary and Secondary Value choices.
    public static let attributes = GarminPayloadContent(rawValue: 1 << 0)
    /// The Glucose Colors choice.
    public static let colorScheme = GarminPayloadContent(rawValue: 1 << 1)
    /// The forecast cone.
    public static let forecast = GarminPayloadContent(rawValue: 1 << 2)
    /// The time in range.
    public static let timeInRange = GarminPayloadContent(rawValue: 1 << 3)

    public static let all: GarminPayloadContent = [.attributes, .colorScheme, .forecast, .timeInRange]
}

/// How a watch app's "status" request is answered.
public enum GarminStatusReply: Equatable, Sendable {
    /// With the state even when the app already confirmed it: a watch app or glance
    /// just opened starts empty.
    case always
    /// Only with what the app hasn't got, as Trio's built-in Garmin support answers. A
    /// watchface's or datafield's background keeps what it was sent. Answering every
    /// request as well as sending each change kept the Trio and SwissAlpine watchfaces
    /// a reading or more behind, the lag growing until the watchface was reinstalled.
    case whenChanged
}

/// The Connect IQ watch apps that take the watchface slot.
public enum GarminWatchface: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    case trio
    case swissalpine
    /// Not a watchface but a Connect IQ watch app that republishes the payload as
    /// complications, so any watchface with complication slots can show the data.
    case complication

    public var displayName: String {
        switch self {
        case .trio: return LocalizedString("Trio", comment: "Garmin watchface: Trio")
        case .swissalpine: return LocalizedString("Swissalpine", comment: "Garmin watchface: SwissAlpine")
        case .complication: return LocalizedString("Complication", comment: "Garmin watch app: complications")
        }
    }

    /// The Connect IQ store apps (live builds).
    public var watchfaceUUID: UUID? {
        switch self {
        case .trio: return UUID(uuidString: "7a121867-140e-41ba-9982-2e82e2aa6579")
        case .swissalpine: return UUID(uuidString: "4cea4efd-4aaf-4db4-8891-ef36dde14303")
        case .complication: return UUID(uuidString: "0986fd19-604b-4bcb-a931-6f8621738682")
        }
    }

    /// The forecast keys this watch app reads; `.none` sends it none.
    public var forecastFormat: GarminForecastFormat {
        switch self {
        // Built against upstream Trio, which never sent a forecast: none until one reads it.
        case .trio, .swissalpine, .complication: return .none
        }
    }

    /// What the watch app reads beyond the values every app shows. Trio's help text
    /// has both watchfaces show the Primary and Secondary Value; the Complication
    /// app reads both and Glucose Colors. The forecast only with a forecast format.
    public var payloadContent: GarminPayloadContent {
        var content: GarminPayloadContent
        switch self {
        case .trio, .swissalpine, .complication: content = [.attributes, .colorScheme]
        }
        if forecastFormat != .none { content.insert(.forecast) }
        return content
    }

    /// The watchfaces keep what they were sent; the Complication app starts empty.
    public var statusReply: GarminStatusReply {
        switch self {
        case .trio, .swissalpine: return .whenChanged
        case .complication: return .always
        }
    }

    /// How far back the readings the watch app gets reach, measured from the newest
    /// reading; 0 sends the newest reading only. Time rather than a count, so it
    /// means the same with any CGM. The plugin sends readings from only the last
    /// `GarminHostData.historyInterval` (3 h), so a longer span gets no more than
    /// that.
    public var historySpan: TimeInterval {
        switch self {
        case .trio: return 0
        case .swissalpine, .complication: return 2 * 60 * 60
        }
    }

    /// The most entries the watch app takes, the newest included; `nil` for no limit.
    /// 24, as Trio's own Garmin support sends: SwissAlpine leaves out a message with 25.
    public var maxEntries: Int? {
        switch self {
        case .swissalpine, .complication: return 24
        case .trio: return nil
        }
    }

    /// The least time between two readings the watch app gets. With 5 minutes a
    /// 1-minute CGM sends every 5th reading, so these apps get as many readings, as
    /// far apart, as with a 5-minute CGM.
    public var historySpacing: TimeInterval {
        switch self {
        case .trio, .swissalpine, .complication: return 5 * 60
        }
    }
}

/// The Connect IQ datafields.
public enum GarminDatafield: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    case trio
    case swissalpine
    case loopgraph
    /// Read from settings saved before several datafields could be chosen; never offered.
    case none

    public var displayName: String {
        switch self {
        case .trio: return LocalizedString("Trio", comment: "Garmin datafield: Trio")
        case .swissalpine: return LocalizedString("Swissalpine", comment: "Garmin datafield: SwissAlpine")
        case .loopgraph: return LocalizedString("LoopGraph", comment: "Garmin datafield: LoopGraph")
        case .none: return LocalizedString("None", comment: "Garmin datafield: none")
        }
    }

    /// The Connect IQ store apps (live builds), except LoopGraph's; see `datafieldUUIDs`.
    public var datafieldUUID: UUID? { datafieldUUIDs.first }

    /// Every app ID this datafield may run under. LoopGraph isn't on the Connect IQ store: the
    /// public source (elnjensen/LoopGraphDatafield, sideloaded) uses 2e18aaa2…, Tai a beta build
    /// 986105b6…. Both are registered; the one not installed is marked absent.
    public var datafieldUUIDs: [UUID] {
        let ids: [String]
        switch self {
        case .trio: ids = ["3d9b6528-8c84-459a-bbab-989b5f001ebd"]
        case .swissalpine: ids = ["dec5292a-74b0-41bc-8e45-cd93f1d5e137"]
        case .loopgraph: ids = ["2e18aaa2-2b57-47d3-8ace-f9cd27c0d765", "986105b6-5d20-4895-a5c1-b98248ddde4c"]
        case .none: ids = []
        }
        return ids.compactMap(UUID.init(uuidString:))
    }

    /// The forecast keys this datafield reads; `.none` sends it none.
    public var forecastFormat: GarminForecastFormat {
        switch self {
        // The Trio datafield reads only the first entry's values; SwissAlpine was built
        // against upstream Trio, which never sent a forecast.
        case .trio, .swissalpine: return .none
        case .loopgraph: return .predictedPairs
        case .none: return .none
        }
    }

    /// How far back from the newest reading this datafield needs; see `GarminWatchface.historySpan`.
    public var historySpan: TimeInterval {
        switch self {
        case .loopgraph: return 2 * 60 * 60
        case .trio, .swissalpine, .none: return 0
        }
    }

    /// What the datafield reads beyond the values every app shows: Trio and SwissAlpine
    /// show the Primary and Secondary Value and don't read Glucose Colors. LoopGraph reads
    /// the forecast; it gets everything, as before payloads were per app.
    public var payloadContent: GarminPayloadContent {
        switch self {
        case .trio, .swissalpine: return .attributes
        case .loopgraph: return .all
        case .none: return []
        }
    }

    /// A datafield keeps what it was sent.
    public var statusReply: GarminStatusReply { .whenChanged }

    /// The datafields the user can choose.
    public static var selectableCases: [GarminDatafield] {
        allCases.filter { $0 != .none }
    }

    /// Every chosen datafield is registered as its own Connect IQ app and gets
    /// the same broadcast (LoopGraph under two app IDs), so this caps the datafields one update
    /// goes to. Above the three that can be chosen, so it limits nothing yet.
    public static let maxSelectionCount = 4

    /// Drops `.none` and duplicates and keeps at most `maxSelectionCount`, in order.
    public static func sanitizedSelection(_ datafields: [GarminDatafield]) -> [GarminDatafield] {
        var selection = [GarminDatafield]()
        for datafield in datafields where datafield != .none && !selection.contains(datafield) {
            selection.append(datafield)
            if selection.count == maxSelectionCount { break }
        }
        return selection
    }
}

// MARK: - Forecast

/// Which forecast keys a watch app reads. Each watch app declares its own
/// (`GarminWatchface.forecastFormat`, `GarminDatafield.forecastFormat`); the broadcast,
/// which every chosen app gets, carries the formats of all of them.
public enum GarminForecastFormat: String, CaseIterable, Hashable, Sendable {
    /// No forecast keys for this app.
    case none
    /// `forecastDate`, `forecastLow`, `forecastHigh`: the plugin's cone, one value per
    /// 5 minutes for up to 4 hours. The format for new watch apps.
    case cone
    /// mountrcg's `predicted`, `predictedMin`, `predictedMax` pairs, 10-minute steps for
    /// 70 minutes, which LoopGraph was built against.
    case predictedPairs

    /// Set to `false` to send no forecast to any watch app, whatever each declares.
    public static let isEnabled = true
}

// MARK: - Command app

/// Connect IQ watch app that sends commands next to a Trio or SwissAlpine watchface.
public enum GarminWatchControls {
    public static let displayName = "Trio-WatchControls"
    public static let appUUID = UUID(uuidString: "d504737e-8315-48d4-b07e-4c421ffb6f54")
}

/// The one watch app allowed to send commands; with both command apps installed, both would
/// otherwise prompt. Raw values are the `owner` the watch reads from the command app notice.
/// From mountrcg's Garmin command-app series (MIT).
public enum GarminCommandApp: String, Sendable {
    case complication
    case watchControls
    case none

    /// The watchface choice decides, since Complication then runs in the watchface slot; only
    /// while it gets data, as it isn't registered otherwise.
    public init(_ settings: GarminWatchSettings) {
        if settings.watchface == .complication, settings.isWatchfaceDataEnabled {
            self = .complication
        } else {
            self = settings.isCommandControlEnabled ? .watchControls : .none
        }
    }

    public var appUUID: UUID? {
        switch self {
        case .complication: return GarminWatchface.complication.watchfaceUUID
        case .watchControls: return GarminWatchControls.appUUID
        case .none: return nil
        }
    }

    public var displayName: String {
        switch self {
        case .complication: return GarminWatchface.complication.displayName
        case .watchControls: return GarminWatchControls.displayName
        case .none: return LocalizedString("None", comment: "Garmin command app: none")
        }
    }

    /// Both command apps, whichever is current.
    public static let appUUIDs = Set([GarminWatchface.complication.watchfaceUUID, GarminWatchControls.appUUID].compactMap { $0 })
}

/// One of the chosen watch apps, as the plugin sends to it: the watchface or one of the
/// datafields. What the plugin needs to know about an app it sends to is asked here, and
/// each answer comes from the watchface's or datafield's own property.
public enum GarminChosenApp: Equatable, Sendable {
    case watchface(GarminWatchface)
    case datafield(GarminDatafield)

    /// What the app reads beyond the values every app shows.
    public var payloadContent: GarminPayloadContent {
        switch self {
        case let .watchface(watchface): return watchface.payloadContent
        case let .datafield(datafield): return datafield.payloadContent
        }
    }

    /// How the app's "status" request is answered.
    public var statusReply: GarminStatusReply {
        switch self {
        case let .watchface(watchface): return watchface.statusReply
        case let .datafield(datafield): return datafield.statusReply
        }
    }

    /// "watchface:Trio", as the device log names it.
    var logName: String {
        switch self {
        case let .watchface(watchface): return "watchface:\(watchface.displayName)"
        case let .datafield(datafield): return "datafield:\(datafield.displayName)"
        }
    }
}

// MARK: - Settings

/// The plugin's settings, saved in its `rawState`.
public struct GarminWatchSettings: Codable, Hashable, Sendable {
    public var watchface: GarminWatchface = .trio
    /// The datafields that get data, in the order chosen; empty for none.
    /// Never more than `GarminDatafield.maxSelectionCount`.
    public var datafields: [GarminDatafield] = [.trio] {
        didSet {
            let sanitized = GarminDatafield.sanitizedSelection(datafields)
            if sanitized != datafields { datafields = sanitized }
        }
    }
    public var primaryAttributeChoice: GarminPrimaryAttributeChoice = .cob
    public var secondaryAttributeChoice: GarminSecondaryAttributeChoice = .tbr
    public var glucoseColorScheme: GarminGlucoseColorScheme = .staticColor
    /// Off while the user switches watchfaces on the watch, or uses only a datafield.
    public var isWatchfaceDataEnabled: Bool = true
    /// Lets watch apps send carbs, override and temp target commands. Off until the user turns it on.
    public var isCommandControlEnabled: Bool = false {
        didSet {
            // Turning commands back on never re-arms insulin by itself.
            if !isCommandControlEnabled { isBolusCommandEnabled = false }
        }
    }
    /// Also lets them send bolus and meal bolus commands; only while `isCommandControlEnabled` is on.
    public var isBolusCommandEnabled: Bool = false {
        didSet {
            // Never on while commands are off, whatever order the switches are set in.
            if isBolusCommandEnabled, !isCommandControlEnabled { isBolusCommandEnabled = false }
        }
    }
    /// On by default, as Trio's home stats panel shows time in range by default.
    public var isTimeInRangeEnabled: Bool = true
    /// Today by default, as Trio's home stats panel.
    public var timeInRangePeriod: GarminTimeInRangePeriod = .today
    public var timeInRangeTarget: GarminTimeInRangeTarget = .standard

    public init() {}

    /// Adds the datafield, or removes it when chosen already; an addition beyond the maximum is ignored.
    public mutating func toggleDatafield(_ datafield: GarminDatafield) {
        if let index = datafields.firstIndex(of: datafield) {
            datafields.remove(at: index)
        } else if datafield != .none, datafields.count < GarminDatafield.maxSelectionCount {
            datafields.append(datafield)
        }
    }

    /// Whether the datafield is chosen or can still be added.
    public func canSelectDatafield(_ datafield: GarminDatafield) -> Bool {
        datafields.contains(datafield) || datafields.count < GarminDatafield.maxSelectionCount
    }

    /// The forecast formats the chosen watch apps read: the watchface while it gets data, and
    /// every datafield. Empty when none reads one or forecasts are off in code.
    public func forecastFormats(isEnabled: Bool = GarminForecastFormat.isEnabled) -> Set<GarminForecastFormat> {
        guard isEnabled else { return [] }
        var formats = Set(datafields.map(\.forecastFormat))
        if isWatchfaceDataEnabled { formats.insert(watchface.forecastFormat) }
        formats.remove(.none)
        return formats
    }

    /// The longest history any chosen watch app needs; the broadcast goes to all of them.
    public var historySpan: TimeInterval {
        let datafieldSpan = datafields.map(\.historySpan).max() ?? 0
        // The watchface counts only while it gets data, as for the forecast formats.
        return max(isWatchfaceDataEnabled ? watchface.historySpan : 0, datafieldSpan)
    }

    /// What the chosen watch apps read between them: the watchface, even while Send to
    /// Watchface is off (as that is often only while the user switches watchfaces on the
    /// watch), and every chosen datafield.
    public var payloadContent: GarminPayloadContent {
        datafields.reduce(watchface.payloadContent) { $0.union($1.payloadContent) }
    }

    /// Each setting missing from what was saved (one added since) or no longer
    /// known (a choice removed since) takes its default, rather than all of them
    /// going back to theirs.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, or fallback: T) -> T {
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let defaults = GarminWatchSettings()
        watchface = value(.watchface, or: defaults.watchface)
        if let saved = (try? container.decodeIfPresent([GarminDatafield].self, forKey: .datafields)) ?? nil {
            datafields = GarminDatafield.sanitizedSelection(saved)
        } else if let single = (try? container.decodeIfPresent(GarminDatafield.self, forKey: .datafield)) ?? nil {
            // Saved before several datafields could be chosen.
            datafields = single == .none ? [] : [single]
        } else {
            datafields = defaults.datafields
        }
        primaryAttributeChoice = value(.primaryAttributeChoice, or: defaults.primaryAttributeChoice)
        secondaryAttributeChoice = value(.secondaryAttributeChoice, or: defaults.secondaryAttributeChoice)
        glucoseColorScheme = value(.glucoseColorScheme, or: defaults.glucoseColorScheme)
        isWatchfaceDataEnabled = value(.isWatchfaceDataEnabled, or: defaults.isWatchfaceDataEnabled)
        // Missing (saved by an older version) or unreadable: commands stay off.
        isCommandControlEnabled = value(.isCommandControlEnabled, or: false)
        isBolusCommandEnabled = isCommandControlEnabled && value(.isBolusCommandEnabled, or: false)
        isTimeInRangeEnabled = value(.isTimeInRangeEnabled, or: defaults.isTimeInRangeEnabled)
        timeInRangePeriod = value(.timeInRangePeriod, or: defaults.timeInRangePeriod)
        timeInRangeTarget = value(.timeInRangeTarget, or: defaults.timeInRangeTarget)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(watchface, forKey: .watchface)
        try container.encode(datafields, forKey: .datafields)
        // For a downgrade: the previous version reads only this key, knows only Trio and
        // SwissAlpine, and falls back to Trio for anything else, LoopGraph included.
        let legacy = datafields.first { $0 == .trio || $0 == .swissalpine } ?? .none
        try container.encode(legacy, forKey: .datafield)
        try container.encode(primaryAttributeChoice, forKey: .primaryAttributeChoice)
        try container.encode(secondaryAttributeChoice, forKey: .secondaryAttributeChoice)
        try container.encode(glucoseColorScheme, forKey: .glucoseColorScheme)
        try container.encode(isWatchfaceDataEnabled, forKey: .isWatchfaceDataEnabled)
        try container.encode(isCommandControlEnabled, forKey: .isCommandControlEnabled)
        try container.encode(isBolusCommandEnabled, forKey: .isBolusCommandEnabled)
        try container.encode(isTimeInRangeEnabled, forKey: .isTimeInRangeEnabled)
        try container.encode(timeInRangePeriod, forKey: .timeInRangePeriod)
        try container.encode(timeInRangeTarget, forKey: .timeInRangeTarget)
    }

    private enum CodingKeys: String, CodingKey {
        case watchface
        case datafields
        /// The single datafield older versions read and save; read only when `datafields` is missing,
        /// and written as the first choice (or `none`) so an older version still finds it.
        case datafield
        case primaryAttributeChoice
        case secondaryAttributeChoice
        case glucoseColorScheme
        case isWatchfaceDataEnabled
        case isCommandControlEnabled
        case isBolusCommandEnabled
        case isTimeInRangeEnabled
        case timeInRangePeriod
        case timeInRangeTarget
    }
}

// MARK: - Devices

/// A Connect IQ device as saved in the plugin's `rawState`.
public struct GarminDevice: Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let modelName: String
    public let friendlyName: String

    public init(iqDevice: IQDevice) {
        id = iqDevice.uuid
        modelName = iqDevice.modelName
        friendlyName = iqDevice.friendlyName
    }

    public var iqDevice: IQDevice {
        IQDevice(id: id, modelName: modelName, friendlyName: friendlyName)
    }
}
