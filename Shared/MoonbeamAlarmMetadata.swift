//
//  MoonbeamAlarmMetadata.swift
//  Moonbeam
//
//  Compiled into both the app and the widget extension, so the snooze Live
//  Activity can read the same AlarmAttributes the app schedules.
//

import AlarmKit

/// AlarmKit requires a metadata type; Moonbeam's alarms carry no extra state.
struct MoonbeamAlarmMetadata: AlarmMetadata {
    init() {}
}
