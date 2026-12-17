//
//  AlarmLiveActivity.swift
//  MoonbeamWidget
//

import ActivityKit
import AlarmKit
import SwiftUI
import WidgetKit

/// The Lock Screen and Dynamic Island view AlarmKit shows while a Moonbeam
/// alarm is snoozing.
struct AlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<MoonbeamAlarmMetadata>.self) { context in
            HStack(spacing: 16) {
                MoonGlyph(tint: context.attributes.tintColor)
                    .font(.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(for: context))
                        .font(.headline)
                    Text("Moonbeam")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                RemainingTime(state: context.state)
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
            }
            .padding()
            .activityBackgroundTint(Color(red: 0.07, green: 0.06, blue: 0.16))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MoonGlyph(tint: context.attributes.tintColor)
                        .font(.title2)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RemainingTime(state: context.state)
                        .font(.title2.weight(.semibold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(title(for: context))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                MoonGlyph(tint: context.attributes.tintColor)
            } compactTrailing: {
                RemainingTime(state: context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 52)
            } minimal: {
                MoonGlyph(tint: context.attributes.tintColor)
            }
            .keylineTint(context.attributes.tintColor)
        }
    }

    private func title(for context: ActivityViewContext<AlarmAttributes<MoonbeamAlarmMetadata>>) -> LocalizedStringResource {
        switch context.state.mode {
        case .countdown, .paused:
            context.attributes.presentation.countdown?.title ?? context.attributes.presentation.alert.title
        default:
            context.attributes.presentation.alert.title
        }
    }
}

private struct MoonGlyph: View {
    let tint: Color

    var body: some View {
        Image(systemName: "moon.zzz.fill")
            .foregroundStyle(tint)
    }
}

/// Counts down to the end of the snooze.
private struct RemainingTime: View {
    let state: AlarmPresentationState

    var body: some View {
        switch state.mode {
        case .countdown(let countdown):
            Text(timerInterval: countdown.startDate...max(countdown.startDate, countdown.fireDate), countsDown: true)
                .multilineTextAlignment(.trailing)
        case .paused(let paused):
            let remaining = max(0, paused.totalCountdownDuration - paused.previouslyElapsedDuration)
            Text(Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond)))
        default:
            Text("Now")
        }
    }
}
