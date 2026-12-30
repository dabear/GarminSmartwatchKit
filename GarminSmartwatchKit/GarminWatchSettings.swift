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

/// The Connect IQ watchfaces.
public enum GarminWatchface: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    case trio
    case swissalpine
    /// Neither: any other watchface.
    case none

    /// The watchfaces the user can choose; None is offered apart.
    public static var selectableCases: [GarminWatchface] {
        allCases.filter { $0 != .none }
    }

    public var displayName: String {
        switch self {
        case .trio: return LocalizedString("Trio", comment: "Garmin watchface: Trio")
        case .swissalpine: return LocalizedString("Swissalpine", comment: "Garmin watchface: SwissAlpine")
        case .none: return LocalizedString("None", comment: "Garmin watchface: none")
        }
    }

    /// The Connect IQ store apps (live builds).
    public var watchfaceUUID: UUID? {
        switch self {
        case .trio: return UUID(uuidString: "7a121867-140e-41ba-9982-2e82e2aa6579")
        case .swissalpine: return UUID(uuidString: "4cea4efd-4aaf-4db4-8891-ef36dde14303")
        case .none: return nil
        }
    }

    /// What the watchface reads beyond the values every app shows. Trio's help text has both
    /// show the Primary and Secondary Value.
    public var payloadContent: GarminPayloadContent { self == .none ? [] : [.attributes, .colorScheme] }

    /// A watchface keeps what it was sent.
    public var statusReply: GarminStatusReply { .whenChanged }

    /// How far back the readings the watch app gets reach, measured from the newest
    /// reading; 0 sends the newest reading only. Time rather than a count, so it
    /// means the same with any CGM. The plugin sends readings from only the last
    /// `GarminHostData.historyInterval` (3 h), so a longer span gets no more than
    /// that.
    public var historySpan: TimeInterval {
        switch self {
        case .trio, .none: return 0
        case .swissalpine: return 2 * 60 * 60
        }
    }

    /// The most entries the watch app takes, the newest included; `nil` for no limit.
    /// 24, as Trio's own Garmin support sends: SwissAlpine leaves out a message with 25.
    public var maxEntries: Int? {
        switch self {
        case .swissalpine: return 24
        case .trio, .none: return nil
        }
    }

    /// The least time between two readings the watch app gets. With 5 minutes a
    /// 1-minute CGM sends every 5th reading, so these apps get as many readings, as
    /// far apart, as with a 5-minute CGM.
    public var historySpacing: TimeInterval { 5 * 60 }
}

/// The one watch app that gets data, next to any watchface or none.
/// The raw values are also the `owner` Complication and WatchControls read.
public enum GarminWatchApp: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    /// Puts the values in any watchface's complications.
    case complication
    /// A glance that can send commands.
    case watchControls

    /// The watch apps the user can choose; None is offered apart. Trio-WatchControls isn't yet: the
    /// plugin ignores commands, so an entry on the watch would seem sent.
    public static let selectableCases: [GarminWatchApp] = [.complication]

    public var displayName: String {
        switch self {
        case .complication: return "Trio Complication"
        case .watchControls: return "Trio-WatchControls"
        }
    }

    /// The Connect IQ store apps (live builds).
    public var appUUID: UUID? {
        switch self {
        case .complication: return UUID(uuidString: "0986fd19-604b-4bcb-a931-6f8621738682")
        case .watchControls: return UUID(uuidString: "d504737e-8315-48d4-b07e-4c421ffb6f54")
        }
    }

    /// Both show the Primary and Secondary Value and read Glucose Colors.
    public var payloadContent: GarminPayloadContent { [.attributes, .colorScheme] }

    /// Each starts empty when opened.
    public var statusReply: GarminStatusReply { .always }

    /// See `GarminWatchface.historySpan`. WatchControls shows only the newest reading.
    public var historySpan: TimeInterval {
        switch self {
        case .complication: return 2 * 60 * 60
        case .watchControls: return 0
        }
    }

    /// See `GarminWatchface.maxEntries`.
    public var maxEntries: Int? {
        switch self {
        case .complication: return 24
        case .watchControls: return nil
        }
    }

    /// See `GarminWatchface.historySpacing`.
    public var historySpacing: TimeInterval { 5 * 60 }
}

/// The Connect IQ datafields.
public enum GarminDatafield: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    public var id: String { rawValue }

    case trio
    case swissalpine
    /// Eric Jensen's LoopGraph (elnjensen/LoopGraphDatafield): glucose, IOB, COB and a
    /// graph of the history and forecast.
    case loopgraph
    /// No datafield.
    case none

    /// The datafields the user can choose; None is offered apart.
    public static var selectableCases: [GarminDatafield] {
        allCases.filter { $0 != .none }
    }

    public var displayName: String {
        switch self {
        case .trio: return LocalizedString("Trio", comment: "Garmin datafield: Trio")
        case .swissalpine: return LocalizedString("Swissalpine", comment: "Garmin datafield: SwissAlpine")
        case .loopgraph: return LocalizedString("LoopGraph", comment: "Garmin datafield: LoopGraph")
        case .none: return LocalizedString("None", comment: "Garmin datafield: none")
        }
    }

    /// The Connect IQ store apps (live builds). LoopGraph isn't in the store: this is
    /// the app ID of its public source, built and installed by the user.
    public var datafieldUUID: UUID? {
        switch self {
        case .trio: return UUID(uuidString: "3d9b6528-8c84-459a-bbab-989b5f001ebd")
        case .swissalpine: return UUID(uuidString: "dec5292a-74b0-41bc-8e45-cd93f1d5e137")
        case .loopgraph: return UUID(uuidString: "2e18aaa2-2b57-47d3-8ace-f9cd27c0d765")
        case .none: return nil
        }
    }

    /// What the datafield reads beyond the values every app shows: Trio and SwissAlpine
    /// show the Primary and Secondary Value, and neither reads Glucose Colors. LoopGraph
    /// draws the forecast cone, as a line when it is a single curve (Loop).
    public var payloadContent: GarminPayloadContent {
        switch self {
        case .trio, .swissalpine: return .attributes
        case .loopgraph: return .forecast
        case .none: return []
        }
    }

    /// A datafield keeps what it was sent.
    public var statusReply: GarminStatusReply { .whenChanged }

    /// How far back the readings the datafield gets reach; see `GarminWatchface.historySpan`.
    /// Trio and SwissAlpine show only the newest reading. LoopGraph keeps its own
    /// history for the graph and fills it from what it is sent, so 2 h draws a full
    /// graph at once, after it is installed or the phone was out of reach.
    public var historySpan: TimeInterval {
        switch self {
        case .loopgraph: return 2 * 60 * 60
        case .trio, .swissalpine, .none: return 0
        }
    }

    /// The most entries the datafield takes, the newest included; `nil` for no limit.
    /// 24 for LoopGraph, as Trio's own Garmin support sends.
    public var maxEntries: Int? {
        switch self {
        case .loopgraph: return 24
        case .trio, .swissalpine, .none: return nil
        }
    }

    /// The least time between two readings the datafield gets; see `GarminWatchface.historySpacing`.
    public var historySpacing: TimeInterval { 5 * 60 }
}

/// One of the watch apps the plugin sends to: the watchface, the watch app or a datafield.
/// Each answer comes from the app's own property.
public enum GarminChosenApp: Equatable, Sendable {
    case watchface(GarminWatchface)
    case watchApp(GarminWatchApp)
    case datafield(GarminDatafield)

    /// What the app reads beyond the values every app shows.
    public var payloadContent: GarminPayloadContent {
        switch self {
        case let .watchface(watchface): return watchface.payloadContent
        case let .watchApp(watchApp): return watchApp.payloadContent
        case let .datafield(datafield): return datafield.payloadContent
        }
    }

    /// How the app's "status" request is answered.
    public var statusReply: GarminStatusReply {
        switch self {
        case let .watchface(watchface): return watchface.statusReply
        case let .watchApp(watchApp): return watchApp.statusReply
        case let .datafield(datafield): return datafield.statusReply
        }
    }

    /// How far back the readings the app gets reach, from the newest; 0 for the newest only.
    public var historySpan: TimeInterval {
        switch self {
        case let .watchface(watchface): return watchface.historySpan
        case let .watchApp(watchApp): return watchApp.historySpan
        case let .datafield(datafield): return datafield.historySpan
        }
    }

    /// The least time between two readings the app gets.
    public var historySpacing: TimeInterval {
        switch self {
        case let .watchface(watchface): return watchface.historySpacing
        case let .watchApp(watchApp): return watchApp.historySpacing
        case let .datafield(datafield): return datafield.historySpacing
        }
    }

    /// The most entries the app takes, the newest included; `nil` for no limit.
    public var maxEntries: Int? {
        switch self {
        case let .watchface(watchface): return watchface.maxEntries
        case let .watchApp(watchApp): return watchApp.maxEntries
        case let .datafield(datafield): return datafield.maxEntries
        }
    }

    /// "watchface:Trio" or "watch app:Trio-WatchControls", as the device log names it.
    var logName: String {
        switch self {
        case let .watchface(watchface): return "watchface:\(watchface.displayName)"
        case let .watchApp(watchApp): return "watch app:\(watchApp.displayName)"
        case let .datafield(datafield): return "datafield:\(datafield.displayName)"
        }
    }
}

// MARK: - Command app

/// The one watch app allowed to send commands; with both command apps installed, both
/// would otherwise prompt. The raw values are the `owner` the watch apps read.
/// From mountrcg/Tai (MIT): https://github.com/mountrcg/Tai
public enum GarminCommandApp: String, CaseIterable, Sendable {
    case complication
    case watchControls
    case none

    /// The watch app while it gets data; with none, no app may send.
    public init(_ settings: GarminWatchSettings) {
        self = settings.isWatchAppEnabled ? Self(rawValue: settings.watchApp.rawValue) ?? .none : .none
    }

    private var watchApp: GarminWatchApp? { GarminWatchApp(rawValue: rawValue) }

    public var appUUID: UUID? { watchApp?.appUUID }

    public var displayName: String {
        watchApp?.displayName ?? LocalizedString("None", comment: "Garmin command app: none")
    }

    /// Both command apps, whichever is current.
    public static let appUUIDs = Set(allCases.compactMap(\.appUUID))
}

// MARK: - Settings

/// The plugin's settings, saved in its `rawState`.
public struct GarminWatchSettings: Codable, Hashable, Sendable {
    public var watchface: GarminWatchface = .trio
    /// The one datafield that gets data, or none: two on the same activity would record
    /// each value twice.
    public var datafield: GarminDatafield = .trio
    public var primaryAttributeChoice: GarminPrimaryAttributeChoice = .cob
    public var secondaryAttributeChoice: GarminSecondaryAttributeChoice = .tbr
    public var glucoseColorScheme: GarminGlucoseColorScheme = .staticColor
    /// Off while the user switches watchfaces on the watch, and with None, so that a version
    /// without None sends to no watchface either.
    public var isWatchfaceDataEnabled: Bool = true
    /// Whether `watchApp` gets data, whatever the watchface does; off is None in the settings.
    public var isWatchAppEnabled: Bool = false
    public var watchApp: GarminWatchApp = .complication
    /// On by default, as Trio's home stats panel shows time in range by default.
    public var isTimeInRangeEnabled: Bool = true
    /// Today by default, as Trio's home stats panel.
    public var timeInRangePeriod: GarminTimeInRangePeriod = .today
    public var timeInRangeTarget: GarminTimeInRangeTarget = .standard
    /// Lets the command app send carb, override and temp target commands. Off until the
    /// user turns it on.
    public var isCommandControlEnabled: Bool = false

    public init() {}

    /// What the chosen apps read between them.
    public var payloadContent: GarminPayloadContent {
        chosenApps.reduce(GarminPayloadContent()) { $0.union($1.payloadContent) }
    }

    /// The watchface, the watch app while it's on, and the datafield. The watchface
    /// counts even while Send to Watchface is off, as that is often only while the user
    /// switches watchfaces on the watch.
    public var chosenApps: [GarminChosenApp] {
        var apps: [GarminChosenApp] = []
        if watchface != .none { apps.append(.watchface(watchface)) }
        if isWatchAppEnabled { apps.append(.watchApp(watchApp)) }
        if datafield != .none { apps.append(.datafield(datafield)) }
        return apps
    }

    /// How far back the readings are read for the chosen apps together: as far as the
    /// one that reaches furthest. Each app then gets only its own part
    /// (`GarminWatchState.payload(_:for:)`).
    public var historySpan: TimeInterval {
        chosenApps.map(\.historySpan).max() ?? 0
    }

    /// The least time between two readings read for the chosen apps together: as close
    /// as any app that gets history wants them.
    public var historySpacing: TimeInterval {
        chosenApps.filter { $0.historySpan > 0 }.map(\.historySpacing).min() ?? watchface.historySpacing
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
        if let saved = (try? container.decodeIfPresent([String].self, forKey: .datafields)) ?? nil {
            // Saved when several could be chosen: the first this version knows.
            datafield = saved.compactMap(GarminDatafield.init(rawValue:)).first { $0 != .none } ?? .none
        } else {
            datafield = value(.datafield, or: defaults.datafield)
        }
        primaryAttributeChoice = value(.primaryAttributeChoice, or: defaults.primaryAttributeChoice)
        secondaryAttributeChoice = value(.secondaryAttributeChoice, or: defaults.secondaryAttributeChoice)
        glucoseColorScheme = value(.glucoseColorScheme, or: defaults.glucoseColorScheme)
        isWatchfaceDataEnabled = value(.isWatchfaceDataEnabled, or: defaults.isWatchfaceDataEnabled)
        isWatchAppEnabled = value(.isWatchAppEnabled, or: defaults.isWatchAppEnabled)
        watchApp = value(.watchApp, or: defaults.watchApp)
        if let saved = (try? container.decodeIfPresent(GarminWatchApp.self, forKey: .watchface)) ?? nil {
            // Complication saved as the watchface by an older version: it becomes the watch app, and
            // gets data if it did then. There was no watchface.
            watchface = .none
            if !isWatchAppEnabled {
                watchApp = saved
                isWatchAppEnabled = isWatchfaceDataEnabled
            }
            isWatchfaceDataEnabled = false
        }
        isTimeInRangeEnabled = value(.isTimeInRangeEnabled, or: defaults.isTimeInRangeEnabled)
        timeInRangePeriod = value(.timeInRangePeriod, or: defaults.timeInRangePeriod)
        timeInRangeTarget = value(.timeInRangeTarget, or: defaults.timeInRangeTarget)
        // Missing (saved by an older version) or unreadable: commands stay off.
        isCommandControlEnabled = value(.isCommandControlEnabled, or: false)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(watchface, forKey: .watchface)
        // For a downgrade: versions that took several read this list first, and older
        // ones only `datafield`, knowing only Trio and SwissAlpine.
        try container.encode(datafield == .none ? [] : [datafield], forKey: .datafields)
        try container.encode(datafield == .loopgraph ? GarminDatafield.none : datafield, forKey: .datafield)
        try container.encode(primaryAttributeChoice, forKey: .primaryAttributeChoice)
        try container.encode(secondaryAttributeChoice, forKey: .secondaryAttributeChoice)
        try container.encode(glucoseColorScheme, forKey: .glucoseColorScheme)
        try container.encode(isWatchfaceDataEnabled, forKey: .isWatchfaceDataEnabled)
        try container.encode(isWatchAppEnabled, forKey: .isWatchAppEnabled)
        try container.encode(watchApp, forKey: .watchApp)
        try container.encode(isTimeInRangeEnabled, forKey: .isTimeInRangeEnabled)
        try container.encode(timeInRangePeriod, forKey: .timeInRangePeriod)
        try container.encode(timeInRangeTarget, forKey: .timeInRangeTarget)
        try container.encode(isCommandControlEnabled, forKey: .isCommandControlEnabled)
    }

    private enum CodingKeys: String, CodingKey {
        case watchface
        /// The list saved by versions that took several: read first, and still written.
        case datafields
        case datafield
        case primaryAttributeChoice
        case secondaryAttributeChoice
        case glucoseColorScheme
        case isWatchfaceDataEnabled
        case isWatchAppEnabled
        case watchApp
        case isTimeInRangeEnabled
        case timeInRangePeriod
        case timeInRangeTarget
        case isCommandControlEnabled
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
