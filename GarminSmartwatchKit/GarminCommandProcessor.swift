//
//  GarminCommandProcessor.swift
//  GarminSmartwatchKit
//
//  From mountrcg/Tai's WatchCommandProcessor (MIT).
//  https://github.com/mountrcg/Tai
//

import Foundation

/// Validates and executes watch commands independent of the transport that delivered them.
protocol GarminCommandProcessing {
    /// Runs `request` at most once per app and request ID and returns its terminal result;
    /// a duplicate gets the cached result back without executing again.
    func process(_ request: GarminWatchCommandRequest) async -> GarminWatchCommandResult

    /// Override and temp target presets, sorted by display name, with the current command switches
    /// and limits.
    func presets() async -> GarminWatchCommandPresets
}
