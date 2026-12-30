//
//  GarminSettingsView.swift
//  GarminSmartwatchKitUI
//
//  The settings from Trio's Garmin screens (Trio contributors, MIT), for the plugin.
//

import Combine
import ConnectIQ
import GarminSmartwatchKit
import LoopKitUI
import SwiftUI

@MainActor
final class GarminSettingsModel: ObservableObject {
    let manager: GarminSmartwatchManager
    @Published private(set) var devices: [IQDevice] = []
    @Published private(set) var isConnectMobileMissing = false
    @Published var settings: GarminWatchSettings {
        didSet { manager.settings = settings }
    }

    private var cancellables = Set<AnyCancellable>()

    init(manager: GarminSmartwatchManager) {
        self.manager = manager
        settings = manager.settings
        refresh()
        manager.stateDidChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &cancellables)
    }

    private func refresh() {
        devices = manager.devices
        isConnectMobileMissing = manager.isConnectMobileMissing
        if settings != manager.settings { settings = manager.settings }
    }

    /// Opens Garmin Connect to choose the watches.
    func addDevices() {
        manager.selectDevices()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    func removeDevices(at offsets: IndexSet) {
        var remaining = manager.devices
        remaining.remove(atOffsets: offsets)
        manager.updateDeviceList(remaining)
    }

    func removeDevice(_ device: IQDevice) {
        manager.updateDeviceList(manager.devices.filter { $0.uuid != device.uuid })
    }
}

/// An info button's sheet: one card of short paragraphs.
private struct GarminHelpView: View {
    let title: String
    let paragraphs: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(paragraphs, id: \.self) { Text($0) }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedString("Done", comment: "Garmin help: close")) { dismiss() }
            }
        }
    }
}

struct GarminSettingsView: View {
    @ObservedObject var model: GarminSettingsModel
    /// The host's (`SmartwatchManagerUI`): closes the settings.
    @Environment(\.dismissAction) var done

    @State private var confirmingRemoval = false
    @State private var confirmingWatchfaceSwitch = false
    @State private var editMode: EditMode = .inactive

    var body: some View {
        List {
            Section {
                Text(LocalizedString("Experimental. The chosen Garmin watch apps show glucose, loop status and therapy values. Nothing is sent from the watch.", comment: "Garmin settings: what the plugin does"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if model.isConnectMobileMissing {
                Section {
                    Text(LocalizedString("Garmin Connect isn't installed. It's needed to choose watches and send to them.", comment: "Garmin settings: Garmin Connect missing"))
                        .foregroundStyle(.red)
                    Button(LocalizedString("Get Garmin Connect", comment: "Garmin settings: open the App Store")) {
                        model.manager.showAppStoreForConnectMobile()
                    }
                }
            }

            devicesSection
            watchfaceSection
            datafieldSection
            watchAppSection
            // Only what the chosen watchface, watch app and datafield read.
            if !content.isDisjoint(with: [.attributes, .colorScheme]) {
                displaySection
            }
            if content.contains(.timeInRange) {
                timeInRangeSection
            }

            Section {
                Button(LocalizedString("Delete Garmin", comment: "Garmin settings: remove the plugin"), role: .destructive) {
                    confirmingRemoval = true
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .navigationTitle(GarminSmartwatchManager.localizedTitle)
        .environment(\.editMode, $editMode)
        .onChange(of: model.devices.isEmpty) { _, isEmpty in
            if isEmpty { editMode = .inactive }
        }
        .toolbar {
            // Edit shows the delete control on each watch; while editing, its Done is the only one.
            ToolbarItem(placement: .topBarLeading) {
                if editMode.isEditing {
                    Button(LocalizedString("Done", comment: "Garmin settings: stop editing the watches")) {
                        withAnimation { editMode = .inactive }
                    }
                } else if !model.devices.isEmpty {
                    Button(LocalizedString("Edit", comment: "Garmin settings: edit the watches")) {
                        withAnimation { editMode = .active }
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if !editMode.isEditing {
                    Button(LocalizedString("Done", comment: "Garmin settings: close"), action: done)
                }
            }
        }
        .confirmationDialog(LocalizedString("Delete Garmin?", comment: "Garmin settings: confirm removal"), isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button(LocalizedString("Delete", comment: "Garmin settings: confirm removal button"), role: .destructive) {
                Task {
                    await model.manager.delete()
                    done()
                }
            }
        }
        .alert(LocalizedString("Switch the watchface on the watch", comment: "Garmin settings: watchface switch title"), isPresented: $confirmingWatchfaceSwitch) {
            Button(LocalizedString("I've switched it", comment: "Garmin settings: watchface switched")) {
                model.settings.isWatchfaceDataEnabled = true
            }
            Button(LocalizedString("Later", comment: "Garmin settings: switch later"), role: .cancel) {}
        } message: {
            Text(LocalizedString("Sending to the watchface is paused until the new one runs on the watch.", comment: "Garmin settings: watchface switch message"))
        }
    }

    private var devicesSection: some View {
        Section {
            ForEach(model.devices, id: \.uuid) { device in
                // One text view: the swipe has less layout to get out of step with.
                deviceLabel(device)
                    .contextMenu {
                        Button(role: .destructive) {
                            model.removeDevice(device)
                        } label: {
                            Label(LocalizedString("Remove", comment: "Garmin settings: remove a watch"), systemImage: "trash")
                        }
                    }
            }
            .onDelete(perform: model.removeDevices)
            Button(LocalizedString("Add Garmin Watch", comment: "Garmin settings: choose watches in Garmin Connect"), action: model.addDevices)
        } header: {
            Text(LocalizedString("Watches", comment: "Garmin settings: devices section"))
        } footer: {
            Text(LocalizedString("Garmin Connect opens to choose the watches. Swipe, or tap Edit, to remove one.", comment: "Garmin settings: devices footer"))
        }
    }

    /// The model on a second line, only when the watch's name isn't the model already.
    private func deviceLabel(_ device: IQDevice) -> Text {
        let name = device.friendlyName ?? device.modelName ?? ""
        guard let model = device.modelName, !model.isEmpty, model != name else {
            return Text(verbatim: name)
        }
        return Text("\(name)\n\(Text(verbatim: model).font(.footnote).foregroundStyle(.secondary))")
    }

    private var watchfaceSection: some View {
        Section {
            Picker(LocalizedString("Watchface", comment: "Garmin settings: watchface picker"), selection: $model.settings.watchface) {
                Text(LocalizedString("None", comment: "Garmin settings: no watchface")).tag(GarminWatchface.none)
                ForEach(GarminWatchface.selectableCases) { Text($0.displayName).tag($0) }
            }
            .onChange(of: model.settings.watchface) { oldValue, newValue in
                guard oldValue != newValue else { return }
                model.settings.isWatchfaceDataEnabled = false
                confirmingWatchfaceSwitch = newValue != .none
            }
            if model.settings.watchface != .none {
                Toggle(LocalizedString("Send to Watchface", comment: "Garmin settings: watchface data toggle"), isOn: $model.settings.isWatchfaceDataEnabled)
            }
            SettingDescription(text: Text(LocalizedString("The watchface that shows your glucose. Choose None if you use a different one.", comment: "Garmin settings: watchface description"))) {
                GarminHelpView(
                    title: LocalizedString("Watchface", comment: "Garmin watchface help: title"),
                    paragraphs: [
                        LocalizedString("Install Trio or Swissalpine from the Connect IQ store first. Both show your glucose and the values chosen under Display.", comment: "Garmin watchface help: the two watchfaces"),
                        LocalizedString("After choosing another one here, switch the watchface on the watch too. Sending waits until you say it's done.", comment: "Garmin watchface help: switching"),
                        LocalizedString("To see glucose on another watchface, choose Trio Complication under Watch App.", comment: "Garmin watchface help: another watchface")
                    ]
                )
            }
        } header: {
            Text(LocalizedString("Watchface", comment: "Garmin settings: watchface section"))
        }
    }

    /// The watch app that gets data, `nil` for none.
    private var chosenWatchApp: Binding<GarminWatchApp?> {
        Binding(
            get: { model.settings.isWatchAppEnabled ? model.settings.watchApp : nil },
            set: { app in
                // One change, so the apps are registered again only once.
                var settings = model.settings
                if let app { settings.watchApp = app }
                settings.isWatchAppEnabled = app != nil
                model.settings = settings
            }
        )
    }

    /// One watch app, whatever the watchface is, or none.
    private var watchAppSection: some View {
        Section {
            Picker(LocalizedString("Watch App", comment: "Garmin settings: watch app picker"), selection: chosenWatchApp) {
                Text(LocalizedString("None", comment: "Garmin settings: no watch app")).tag(GarminWatchApp?.none)
                ForEach(GarminWatchApp.selectableCases) { Text($0.displayName).tag(GarminWatchApp?.some($0)) }
            }
            SettingDescription(text: Text(LocalizedString("One app at a time, alongside any watchface.", comment: "Garmin settings: watch app description"))) {
                GarminHelpView(title: LocalizedString("Watch App", comment: "Garmin watch app help: title"), paragraphs: [
                    LocalizedString("Trio Complication shows glucose in a complication, a small data spot on your watchface.", comment: "Garmin watch app help: what Complication does"),
                    LocalizedString("Install it from the Connect IQ store, then add it to your watchface on the watch. Not every watchface allows this.", comment: "Garmin watch app help: setting up Complication"),
                    LocalizedString("Sending to a watchface as well may use more battery.", comment: "Garmin watch app help: battery")
                ])
            }
        } header: {
            Text(LocalizedString("Watch App", comment: "Garmin settings: watch app section"))
        }
    }

    private var datafieldSection: some View {
        Section {
            Picker(LocalizedString("Datafield", comment: "Garmin settings: datafield picker"), selection: $model.settings.datafield) {
                Text(LocalizedString("None", comment: "Garmin settings: no datafield")).tag(GarminDatafield.none)
                ForEach(GarminDatafield.selectableCases) { Text($0.displayName).tag($0) }
            }
            SettingDescription(text: Text(model.settings.datafield == .loopgraph
                ? LocalizedString("LoopGraph isn't in the Connect IQ store. You build and install it yourself.", comment: "Garmin settings: datafield description, LoopGraph")
                : LocalizedString("The datafield you use in activities.", comment: "Garmin settings: datafield description"))) {
                GarminHelpView(
                    title: LocalizedString("Datafield", comment: "Garmin datafield help: title"),
                    paragraphs: [
                        LocalizedString("Install Trio or Swissalpine from the Connect IQ store, then add it to an activity's data screens on the watch.", comment: "Garmin datafield help: installing")
                    ]
                )
            }
        } header: {
            Text(LocalizedString("Datafield", comment: "Garmin settings: datafield section"))
        }
    }

    /// What the chosen watchface, watch app and datafield read. The watchface counts even while
    /// Send to Watchface is off, so the settings don't vanish during a switch.
    private var content: GarminPayloadContent { model.settings.payloadContent }

    /// Each setting shows only when a chosen app reads it; a hidden one keeps its value.
    private var displaySection: some View {
        Section {
            if content.contains(.attributes) {
                Picker(LocalizedString("Primary Value", comment: "Garmin settings: primary attribute"), selection: $model.settings.primaryAttributeChoice) {
                    ForEach(GarminPrimaryAttributeChoice.allCases) { Text($0.displayName).tag($0) }
                }
                Picker(LocalizedString("Secondary Value", comment: "Garmin settings: secondary attribute"), selection: $model.settings.secondaryAttributeChoice) {
                    ForEach(GarminSecondaryAttributeChoice.allCases) { Text($0.displayName).tag($0) }
                }
            }
            if content.contains(.colorScheme) {
                Picker(LocalizedString("Glucose Colors", comment: "Garmin settings: glucose colour scheme"), selection: $model.settings.glucoseColorScheme) {
                    ForEach(GarminGlucoseColorScheme.allCases) { Text($0.displayName).tag($0) }
                }
            }
            SettingDescription(text: Text(content.contains(.colorScheme)
                ? LocalizedString("The extra values and glucose colors your watch shows.", comment: "Garmin settings: display description")
                : LocalizedString("The extra values your watch shows.", comment: "Garmin settings: display description, no glucose colors"))) {
                GarminHelpView(title: LocalizedString("Display", comment: "Garmin display help: title"), paragraphs: displayHelp)
            }
        } header: {
            Text(LocalizedString("Display", comment: "Garmin settings: display section"))
        }
    }

    /// Names only the chosen apps that read these settings.
    private var displayHelp: [String] {
        var paragraphs: [String] = []
        let apps = attributeApps
        if !apps.isEmpty {
            paragraphs.append(String(
                format: LocalizedString("Primary and Secondary Value show on %@.", comment: "Garmin display help: the watch apps that show them"),
                ListFormatter.localizedString(byJoining: apps)
            ))
        }
        if content.contains(.colorScheme) {
            paragraphs.append(LocalizedString("For Glucose Colors, Static uses one color each for low, in range and high. Dynamic shades glucose gradually from low, through your target, to high.", comment: "Garmin display help: glucose colors"))
        }
        return paragraphs
    }

    /// The chosen apps that get data and show the Primary and Secondary Value.
    private var attributeApps: [String] {
        var apps: [String] = []
        let watchface = model.settings.watchface
        if model.settings.isWatchfaceDataEnabled, watchface.payloadContent.contains(.attributes) {
            apps.append(String(format: LocalizedString("%@ (watchface)", comment: "Garmin settings: a watchface in the display help"), watchface.displayName))
        }
        let watchApp = model.settings.watchApp
        if model.settings.isWatchAppEnabled, watchApp.payloadContent.contains(.attributes) {
            apps.append(String(format: LocalizedString("%@ (watch app)", comment: "Garmin settings: a watch app in the display help"), watchApp.displayName))
        }
        let datafield = model.settings.datafield
        if datafield.payloadContent.contains(.attributes) {
            apps.append(String(format: LocalizedString("%@ (datafield)", comment: "Garmin settings: a datafield in the display help"), datafield.displayName))
        }
        return apps
    }

    /// Its own section: one feature, its settings and its own help, shown only when a
    /// chosen app reads the time in range. Period and Range show only while it's on.
    private var timeInRangeSection: some View {
        Section {
            Toggle(LocalizedString("Show on Watch", comment: "Garmin settings: time in range on or off"), isOn: $model.settings.isTimeInRangeEnabled)
            if model.settings.isTimeInRangeEnabled {
                Picker(LocalizedString("Period", comment: "Garmin settings: time in range period"), selection: $model.settings.timeInRangePeriod) {
                    ForEach(GarminTimeInRangePeriod.allCases) { Text($0.displayName).tag($0) }
                }
                Picker(LocalizedString("Range", comment: "Garmin settings: time in range bounds"), selection: $model.settings.timeInRangeTarget) {
                    ForEach(GarminTimeInRangeTarget.allCases) {
                        Text($0.displayName(isMillimolesPerLiter: model.manager.isMillimolesPerLiterHost)).tag($0)
                    }
                }
            }
            SettingDescription(text: Text(LocalizedString("How much of the time your glucose was in range.", comment: "Garmin settings: time in range description"))) {
                GarminHelpView(
                    title: LocalizedString("Time in Range", comment: "Garmin time in range help: title"),
                    paragraphs: [
                        LocalizedString("The watch shows the share of readings below, in and above the range.", comment: "Garmin time in range help: what it shows"),
                        LocalizedString("Today starts at midnight. Past 24 Hours covers the last 24 hours. The Extended range has a lower low limit than Standard.", comment: "Garmin time in range help: period and range")
                    ]
                )
            }
        } header: {
            Text(LocalizedString("Time in Range", comment: "Garmin settings: time in range section"))
        }
    }
}
