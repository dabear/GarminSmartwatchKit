//
//  GarminSmartwatchManager+UI.swift
//  GarminSmartwatchKitUI
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import GarminSmartwatchKit
import LoopKit
import LoopKitUI
import SwiftUI
import UIKit

extension GarminSmartwatchManager: @retroactive SmartwatchManagerUI {
    public static var onboardingImage: UIImage? { UIImage(systemName: "applewatch.side.right") }
    public var smallImage: UIImage? { Self.onboardingImage }

    /// Adding Garmin creates the plugin at once; devices and watch apps are
    /// chosen in its settings, which setup then shows.
    @MainActor
    public static func setupView(didCreate: @escaping (SmartwatchManagerUI) -> Void) -> AnyView {
        let manager = GarminSmartwatchManager()
        didCreate(manager)
        return manager.settingsView()
    }

    @MainActor
    public func settingsView() -> AnyView {
        AnyView(GarminSettingsView(model: GarminSettingsModel(manager: self)))
    }
}
