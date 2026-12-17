//
//  WakeLightService.swift
//  Moonbeam
//

import HomeKit
import SwiftUI

/// Turns chosen HomeKit lights on at wake-up by adding timer automations to the
/// user's home. HomeKit can't fade a light, so the lights brighten in a few
/// steps over the chosen time. The automations run on the home hub (HomePod or
/// Apple TV), so they work while the phone is asleep and Moonbeam is closed.
@MainActor
final class WakeLightService: NSObject, ObservableObject {
    static let shared = WakeLightService()

    struct Light: Identifiable, Hashable {
        let id: UUID          // the lightbulb service's identifier
        let name: String
        let room: String?
    }

    enum Status: Equatable {
        case notRequested, loading, denied, noHome, noLights, ready
    }

    @Published private(set) var status: Status = .notRequested
    @Published private(set) var lights: [Light] = []
    @Published private(set) var homeName: String?
    @Published private(set) var hasHub = true

    @AppStorage("moonbeam.wakeLights.enabled") var isEnabled = false {
        willSet { objectWillChange.send() }
    }
    @AppStorage("moonbeam.wakeLights.rampMinutes") var rampMinutes = 15 {
        willSet { objectWillChange.send() }
    }
    @AppStorage("moonbeam.wakeLights.selected") private var selectedRaw = "" {
        willSet { objectWillChange.send() }
    }

    /// Names every automation Moonbeam owns, so it can find and replace them.
    private static let prefix = "Moonbeam Wake"
    /// Brightness reached at each step; the last step lands exactly at wake-up.
    private static let steps = [10, 35, 65, 100]

    private var manager: HMHomeManager?
    private var managerReady: CheckedContinuation<Void, Never>?

    var selectedIDs: Set<UUID> {
        Set(selectedRaw.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }

    func isSelected(_ light: Light) -> Bool { selectedIDs.contains(light.id) }

    func toggle(_ light: Light) {
        var ids = selectedIDs
        if !ids.insert(light.id).inserted { ids.remove(light.id) }
        selectedRaw = ids.map(\.uuidString).sorted().joined(separator: ",")
    }

    /// Creating the home manager is what shows HomeKit's permission prompt, so
    /// it only happens once the user turns the feature on.
    func connect() {
        guard manager == nil else { return }
        status = .loading
        let manager = HMHomeManager()
        manager.delegate = self
        self.manager = manager
    }

    // MARK: - Scheduling

    private var syncTask: Task<Void, Never>?

    /// Queues a rebuild of the wake-light automations for these wake times.
    /// Rebuilds run one after another, so back-to-back alarm changes can't
    /// interleave and leave duplicate automations.
    func sync(wakeDates: [Date]) {
        let previous = syncTask
        syncTask = Task {
            await previous?.value
            await scheduleWakeLights(for: wakeDates)
        }
    }

    /// Replaces Moonbeam's wake-light automations with ones for these wake times.
    /// Does nothing (beyond clearing old automations) when the feature is off.
    func scheduleWakeLights(for wakeDates: [Date]) async {
        // Never prompt for HomeKit access on behalf of a feature that's off.
        guard isEnabled || manager != nil else { return }
        guard let home = await readyHome() else { return }
        await removeAutomations(in: home)
        guard isEnabled, !wakeDates.isEmpty else { return }

        let services = lightServices(in: home).filter { selectedIDs.contains($0.uniqueIdentifier) }
        guard !services.isEmpty else { return }

        do {
            let steps = rampMinutes > 0 ? Self.steps : [100]
            var actionSets: [HMActionSet] = []
            for (index, brightness) in steps.enumerated() {
                let actionSet = try await home.addActionSet(named: "\(Self.prefix) \(index + 1)")
                for service in services {
                    if let power = service.characteristics.first(where: { $0.characteristicType == HMCharacteristicTypePowerState }) {
                        try await actionSet.addAction(HMCharacteristicWriteAction(characteristic: power, targetValue: true as NSNumber))
                    }
                    if let level = service.characteristics.first(where: { $0.characteristicType == HMCharacteristicTypeBrightness }) {
                        try await actionSet.addAction(HMCharacteristicWriteAction(characteristic: level, targetValue: brightness as NSNumber))
                    }
                }
                actionSets.append(actionSet)
            }

            let now = Date()
            for (night, wake) in wakeDates.enumerated() {
                for (index, actionSet) in actionSets.enumerated() {
                    // Spread the steps over the ramp, finishing at the wake time.
                    let lead = Double(rampMinutes) * 60 * Double(steps.count - 1 - index) / Double(max(1, steps.count - 1))
                    let fire = Self.wholeMinute(wake.addingTimeInterval(-lead))
                    guard fire > now else { continue }
                    let trigger = HMTimerTrigger(name: "\(Self.prefix) \(night + 1).\(index + 1)",
                                                 fireDate: fire, recurrence: nil)
                    try await home.addTrigger(trigger)
                    try await trigger.addActionSet(actionSet)
                    try await trigger.enable(true)
                }
            }
        } catch {
            // Leave nothing half-built behind.
            await removeAutomations(in: home)
        }
    }

    /// Removes every automation Moonbeam added, e.g. when alarms are cancelled.
    func clearWakeLights() async {
        guard manager != nil, let home = await readyHome() else { return }
        await removeAutomations(in: home)
    }

    private func removeAutomations(in home: HMHome) async {
        for trigger in home.triggers where trigger.name.hasPrefix(Self.prefix) {
            try? await home.removeTrigger(trigger)
        }
        for actionSet in home.actionSets where actionSet.name.hasPrefix(Self.prefix) {
            try? await home.removeActionSet(actionSet)
        }
    }

    // MARK: - Homes and lights

    /// The home that holds the chosen lights, or the primary home.
    private func readyHome() async -> HMHome? {
        connect()
        if status == .loading {
            await withCheckedContinuation { managerReady = $0 }
        }
        guard let homes = manager?.homes, !homes.isEmpty else { return nil }
        let chosen = selectedIDs
        return homes.first { home in lightServices(in: home).contains { chosen.contains($0.uniqueIdentifier) } }
            ?? homes.first { $0.isPrimary } ?? homes.first
    }

    private func lightServices(in home: HMHome) -> [HMService] {
        home.accessories.flatMap(\.services).filter { $0.serviceType == HMServiceTypeLightbulb }
    }

    private func reload() {
        guard let manager else { return }
        if manager.authorizationStatus.contains(.determined), !manager.authorizationStatus.contains(.authorized) {
            status = .denied
        } else if manager.homes.isEmpty {
            status = .noHome
        } else {
            let home = manager.homes.first { $0.isPrimary } ?? manager.homes[0]
            homeName = home.name
            hasHub = home.homeHubState == .connected
            lights = manager.homes.flatMap { home in
                lightServices(in: home).map { service in
                    Light(id: service.uniqueIdentifier,
                          name: service.accessory?.name ?? service.name,
                          room: service.accessory?.room?.name)
                }
            }
            .sorted { ($0.room ?? "", $0.name) < ($1.room ?? "", $1.name) }
            status = lights.isEmpty ? .noLights : .ready
        }
        managerReady?.resume()
        managerReady = nil
    }

    /// HomeKit timer triggers only fire on whole minutes; round down so the
    /// lights are never late.
    private static func wholeMinute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}

extension WakeLightService: HMHomeManagerDelegate {
    nonisolated func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        Task { @MainActor in self.reload() }
    }

    nonisolated func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        Task { @MainActor in self.reload() }
    }
}
