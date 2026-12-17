//
//  CycleTimerView.swift
//  Moonbeam
//

import SwiftUI

struct CycleTimerView: View {
    @State private var bedMinutes = 22 * 60 + 30
    @State private var wakeMinutes = 7 * 60
    @State private var sleepNowTrigger = 0
    @State private var isUpdatingAlarm = false
    @State private var schedulingError: String?
    @ObservedObject private var alarms = AlarmService.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.clear.moonbeamBackground()

            GeometryReader { geometry in
                let isWide = geometry.size.fitsTwoColumns
                // Tall and wide, like the unfolded iPhone Duo held upright: the ring
                // is big enough to hold the main buttons, so nothing needs to scroll.
                let controlsInRing = !isWide && geometry.size.width >= 480
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        SleepSliderView(
                            publishedBedMinutes: $bedMinutes,
                            publishedWakeMinutes: $wakeMinutes,
                            sleepNowTrigger: $sleepNowTrigger,
                            alarmSet: homeAlarm != nil,
                            isUpdatingAlarm: isUpdatingAlarm,
                            // Beside the controls the dial can use the full height;
                            // above them, leave room for the times and buttons.
                            maxDialSize: isWide ? min(geometry.size.height - 70, geometry.size.width * 0.5)
                                : controlsInRing ? min(geometry.size.width - 40, geometry.size.height - 260)
                                : max(220, geometry.size.height - 260),
                            isWide: isWide,
                            wideFooter: isWide ? AnyView(tomorrowAlarms) : nil,
                            wideFrame: geometry.frame(in: .global),
                            controlsInRing: controlsInRing,
                            alarmAction: toggleHomeAlarm
                        )

                        if !isWide {
                            tomorrowAlarms
                        }
                    }
                    // The wide layout sets its own margins around the fold.
                    .padding(.horizontal, isWide ? 0 : 20)
                    .padding(.top, isWide ? 0 : 12)
                    .padding(.bottom, isWide ? 0 : 24)
                    .moonbeamReadableWidth(isWide ? .infinity : controlsInRing ? 640 : 540)
                    .frame(minHeight: isWide ? geometry.size.height : nil)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { alarms.checkAuthorization(); alarms.refreshScheduledAlarms() }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                alarms.checkAuthorization()
                alarms.refreshScheduledAlarms()
            }
        }
        .task { await alarms.observeAlarmChanges() }
        .alert("Couldn’t update alarm", isPresented: Binding(
            get: { schedulingError != nil },
            set: { if !$0 { schedulingError = nil } }
        )) {
            Button("OK", role: .cancel) { schedulingError = nil }
        } message: {
            Text(schedulingError ?? "Please try again.")
        }

    }

    private func toggleHomeAlarm() {
        guard !isUpdatingAlarm else { return }
        let alarmToDelete = homeAlarm
        isUpdatingAlarm = true
        Task {
            defer { isUpdatingAlarm = false }
            if let alarmToDelete {
                do {
                    try alarms.deleteAlarm(id: alarmToDelete.id)
                } catch {
                    schedulingError = error.localizedDescription
                }
            } else {
                let result = await alarms.scheduleSleepAlarm(
                    bedMinutes: bedMinutes,
                    wakeMinutes: wakeMinutes,
                    label: "Sleep Cycle"
                )
                if case .failure(let error) = result {
                    schedulingError = error.localizedDescription
                }
            }
        }
    }

    private var homeAlarm: ScheduledAlarm? {
        alarms.scheduledAlarms.first {
            $0.title == "Wake Up — Sleep Cycle" && $0.fireDate > Date()
        }
    }

    private var tomorrowAlarms: some View {
        let upcoming = ScheduledAlarm.forTomorrow(alarms.scheduledAlarms)
        return VStack(alignment: .leading, spacing: 10) {
            Text("TOMORROW")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if upcoming.isEmpty {
                Text(alarms.isAuthorized ? "No Moonbeam alarms set for tomorrow." : "Set an alarm to get started.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(upcoming) { alarm in
                    HStack(spacing: 10) {
                        Image(systemName: "alarm.fill")
                            .foregroundStyle(.secondary)
                        Text(alarm.fireDate, style: .time)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Spacer()
                        Text(alarm.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Alarms set in the Clock app don't appear here.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}

#Preview {
    NavigationStack {
        CycleTimerView()
    }
    .environmentObject(SleepProfile())
    .environmentObject(SunTimesService())
}
