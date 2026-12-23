import Foundation

enum HydrationEngine {
    /// Checks whether `date` falls inside a circular daily time window `[start, end)`.
    static func isTime(
        _ date: Date,
        inWindowFrom start: ClockTime,
        to end: ClockTime,
        calendar: Calendar = .current
    ) -> Bool {
        let nowMinutes = ClockTime.from(date: date, calendar: calendar).minutesFromMidnight
        let startMinutes = start.minutesFromMidnight
        let endMinutes = end.minutesFromMidnight

        if startMinutes == endMinutes {
            return false
        }
        if startMinutes < endMinutes {
            return nowMinutes >= startMinutes && nowMinutes < endMinutes
        } else {
            return nowMinutes >= startMinutes || nowMinutes < endMinutes
        }
    }

    /// Computes total minutes in a circular daily window `[start, end)`.
    static func windowDurationMinutes(from start: ClockTime, to end: ClockTime) -> Int {
        let s = start.minutesFromMidnight
        let e = end.minutesFromMidnight
        if s == e { return 0 }
        return s < e ? (e - s) : (24 * 60 - s + e)
    }

    /// Computes elapsed fraction `[0, 1]` inside a circular window `[start, end)` at `date`.
    static func windowProgress(
        at date: Date,
        from start: ClockTime,
        to end: ClockTime,
        calendar: Calendar = .current
    ) -> Double {
        let total = windowDurationMinutes(from: start, to: end)
        guard total > 0 else { return 0 }
        guard isTime(date, inWindowFrom: start, to: end, calendar: calendar) else { return 0 }

        let nowMin = ClockTime.from(date: date, calendar: calendar).minutesFromMidnight
        let startMin = start.minutesFromMidnight
        let elapsed = nowMin >= startMin ? (nowMin - startMin) : (24 * 60 - startMin + nowMin)
        return min(1.0, max(0.0, Double(elapsed) / Double(total)))
    }

    /// Next occurrence of `clockTime` strictly after `date`.
    static func nextOccurrence(
        of clockTime: ClockTime,
        after date: Date,
        calendar: Calendar = .current
    ) -> Date {
        let today = calendar.date(
            bySettingHour: clockTime.hour,
            minute: clockTime.minute,
            second: 0,
            of: date
        ) ?? date
        if today > date {
            return today
        }
        return calendar.date(byAdding: .day, value: 1, to: today)
            ?? today.addingTimeInterval(24 * 3600)
    }

    /// Next end of the quiet window strictly after `date`.
    static func nextQuietWindowEnd(
        after date: Date,
        quietStart: ClockTime,
        quietEnd: ClockTime,
        calendar: Calendar = .current
    ) -> Date {
        nextOccurrence(of: quietEnd, after: date, calendar: calendar)
    }

    /// Effective daily target, always clamped to `<= min(settings.upperLimitMl, 6000)`.
    static func effectiveTargetMl(
        settings: MizuSettings,
        workoutBonusMl: Int
    ) -> Int {
        let hardCap = min(MizuLimits.hardUpperLimitCeilingMl, settings.upperLimitMl)
        let bonus = settings.workoutBonusEnabled ? max(0, workoutBonusMl) : 0
        return min(hardCap, settings.dailyTargetMl + bonus)
    }

    /// Computes adaptive priority and standard intervals based on cup serving size and daily goal.
    /// Priority hours get 1.25x weight so the user builds hydration early without oversized gulps.
    static func adaptiveIntervals(for rawSettings: MizuSettings) -> (priority: Int, standard: Int) {
        var settings = rawSettings
        settings.sanitize()

        if !settings.useAdaptivePacing {
            return (settings.priorityIntervalMinutes, settings.standardIntervalMinutes)
        }

        let quietMinutes = settings.enforceQuietWindow
            ? windowDurationMinutes(from: settings.quietStart, to: settings.quietEnd)
            : 480
        let awakeMinutes = max(360, 24 * 60 - quietMinutes - 15) // 15m buffer before quiet start
        let priorityMinutes = min(
            awakeMinutes,
            windowDurationMinutes(from: settings.priorityStart, to: settings.priorityEnd)
        )
        let standardMinutes = max(60, awakeMinutes - priorityMinutes)

        let servingsNeeded = max(
            1.0,
            ceil(Double(settings.dailyTargetMl) / Double(max(100, settings.servingMl)))
        )

        let priorityWeight = 1.25
        let weightedMinutes = Double(priorityMinutes) * priorityWeight + Double(standardMinutes)
        let rawStandard = weightedMinutes / servingsNeeded
        let rawPriority = rawStandard / priorityWeight

        let priority = Int(max(20, min(90, rawPriority.rounded())))
        let standard = Int(max(25, min(120, rawStandard.rounded())))
        return (priority, standard)
    }

    /// Never exceeds the user's chosen serving size or the remaining room under the hard cap.
    static func suggestedDrinkMl(
        remainingToCapMl: Int,
        remainingToTargetMl: Int,
        servingMl: Int
    ) -> Int {
        let capRoom = max(0, remainingToCapMl)
        guard capRoom > 0 else { return 0 }
        let safeServing = max(MizuLimits.minServingMl, servingMl)
        let preferred = remainingToTargetMl > 0
            ? min(safeServing, remainingToTargetMl)
            : min(safeServing, capRoom)
        return min(capRoom, max(50, preferred))
    }

    /// Sum of drinks logged inside the priority window during this cycle.
    static func priorityWindowIntakeMl(
        cycle: HydrationCycle,
        settings: MizuSettings,
        calendar: Calendar = .current
    ) -> Int {
        cycle.entries
            .filter {
                isTime($0.timestamp, inWindowFrom: settings.priorityStart, to: settings.priorityEnd, calendar: calendar)
            }
            .reduce(0) { $0 + $1.amountMl }
    }

    /// Evaluates current hydration state and schedules alerts across the entire waking day.
    static func evaluate(
        cycle: HydrationCycle,
        wake: WakeMetadata,
        settings rawSettings: MizuSettings,
        now: Date = Date(),
        snoozeUntil: Date? = nil,
        calendar: Calendar = .current
    ) -> PacingEvaluation {
        var settings = rawSettings
        settings.sanitize()

        let hardCap = min(MizuLimits.hardUpperLimitCeilingMl, settings.upperLimitMl)
        let intake = cycle.totalIntakeMl
        let target = effectiveTargetMl(settings: settings, workoutBonusMl: wake.workoutBonusAppliedMl)
        let remTarget = max(0, target - intake)
        let remCap = max(0, hardCap - intake)
        let reachedTarget = intake >= target
        let reachedCap = intake >= hardCap

        let intervals = adaptiveIntervals(for: settings)
        let inPriority = isTime(
            now,
            inWindowFrom: settings.priorityStart,
            to: settings.priorityEnd,
            calendar: calendar
        )
        let inQuiet = settings.enforceQuietWindow && isTime(
            now,
            inWindowFrom: settings.quietStart,
            to: settings.quietEnd,
            calendar: calendar
        )

        // Priority window pacing telemetry (aim for ~50% of daily goal during the priority gap)
        let priorityIntake = priorityWindowIntakeMl(cycle: cycle, settings: settings, calendar: calendar)
        let priorityTarget = max(settings.servingMl, Int((Double(target) * 0.50).rounded()))
        let priorityProgress = inPriority
            ? windowProgress(at: now, from: settings.priorityStart, to: settings.priorityEnd, calendar: calendar)
            : 0.0
        let expectedPriority = Int((Double(priorityTarget) * priorityProgress).rounded())
        let deficitMl = max(0, expectedPriority - priorityIntake)
        let cupsBehind = deficitMl == 0 ? 0 : Int(ceil(Double(deficitMl) / Double(max(100, settings.servingMl))))

        // Quiet wake-up check notification 20m after quiet window ends so tomorrow is never silent
        let wakeCheckDate: Date? = settings.enforceQuietWindow
            ? nextQuietWindowEnd(
                after: now,
                quietStart: settings.quietStart,
                quietEnd: settings.quietEnd,
                calendar: calendar
            ).addingTimeInterval(20 * 60)
            : nil

        if reachedCap {
            return PacingEvaluation(
                effectiveTargetMl: target,
                upperLimitMl: hardCap,
                totalIntakeMl: intake,
                remainingToTargetMl: 0,
                remainingToUpperLimitMl: 0,
                reachedTarget: true,
                reachedUpperLimit: true,
                inPriorityWindow: inPriority,
                inQuietWindow: inQuiet,
                alertsActive: false,
                statusReason: "6.0 L upper limit reached — all alerts stopped",
                priorityIntakeMl: priorityIntake,
                priorityTargetMl: priorityTarget,
                priorityTimeProgress: priorityProgress,
                expectedPriorityIntakeMl: expectedPriority,
                cupsBehindPriority: 0,
                computedPriorityIntervalMinutes: intervals.priority,
                computedStandardIntervalMinutes: intervals.standard,
                nextSlots: [],
                wakeCheckDate: wakeCheckDate
            )
        }

        if !wake.isAwake {
            return PacingEvaluation(
                effectiveTargetMl: target,
                upperLimitMl: hardCap,
                totalIntakeMl: intake,
                remainingToTargetMl: remTarget,
                remainingToUpperLimitMl: remCap,
                reachedTarget: reachedTarget,
                reachedUpperLimit: false,
                inPriorityWindow: inPriority,
                inQuietWindow: inQuiet,
                alertsActive: false,
                statusReason: "Sleeping mode active — alerts paused",
                priorityIntakeMl: priorityIntake,
                priorityTargetMl: priorityTarget,
                priorityTimeProgress: priorityProgress,
                expectedPriorityIntakeMl: expectedPriority,
                cupsBehindPriority: 0,
                computedPriorityIntervalMinutes: intervals.priority,
                computedStandardIntervalMinutes: intervals.standard,
                nextSlots: [],
                wakeCheckDate: wakeCheckDate
            )
        }

        if inQuiet {
            return PacingEvaluation(
                effectiveTargetMl: target,
                upperLimitMl: hardCap,
                totalIntakeMl: intake,
                remainingToTargetMl: remTarget,
                remainingToUpperLimitMl: remCap,
                reachedTarget: reachedTarget,
                reachedUpperLimit: false,
                inPriorityWindow: inPriority,
                inQuietWindow: true,
                alertsActive: false,
                statusReason: "Quiet hours (\(settings.quietStart.formattedShort)–\(settings.quietEnd.formattedShort)) — alerts paused",
                priorityIntakeMl: priorityIntake,
                priorityTargetMl: priorityTarget,
                priorityTimeProgress: priorityProgress,
                expectedPriorityIntakeMl: expectedPriority,
                cupsBehindPriority: 0,
                computedPriorityIntervalMinutes: intervals.priority,
                computedStandardIntervalMinutes: intervals.standard,
                nextSlots: [],
                wakeCheckDate: wakeCheckDate
            )
        }

        if reachedTarget {
            return PacingEvaluation(
                effectiveTargetMl: target,
                upperLimitMl: hardCap,
                totalIntakeMl: intake,
                remainingToTargetMl: 0,
                remainingToUpperLimitMl: remCap,
                reachedTarget: true,
                reachedUpperLimit: false,
                inPriorityWindow: inPriority,
                inQuietWindow: false,
                alertsActive: false,
                statusReason: "Daily goal met · \(VolumeFormatter.litersShort(remCap)) L left under cap",
                priorityIntakeMl: priorityIntake,
                priorityTargetMl: priorityTarget,
                priorityTimeProgress: priorityProgress,
                expectedPriorityIntakeMl: expectedPriority,
                cupsBehindPriority: 0,
                computedPriorityIntervalMinutes: intervals.priority,
                computedStandardIntervalMinutes: intervals.standard,
                nextSlots: [],
                wakeCheckDate: wakeCheckDate
            )
        }

        let lastDrink = cycle.entries.map(\.timestamp).max()
        let anchor = lastDrink ?? max(cycle.startedAt, wake.lastWakeDate ?? cycle.startedAt)
        let currentIntervalMinutes = settings.gymModeActive
            ? 20
            : (inPriority ? intervals.priority : intervals.standard)

        var firstFire = anchor.addingTimeInterval(TimeInterval(currentIntervalMinutes * 60))
        // Avoid ringing immediately right after opening the app: give at least a 3-minute grace if overdue.
        let minSafeLead: TimeInterval = 180
        if firstFire < now.addingTimeInterval(minSafeLead) {
            firstFire = now.addingTimeInterval(minSafeLead)
        }
        if let snoozeUntil, snoozeUntil > firstFire {
            firstFire = snoozeUntil
        }

        let serving = suggestedDrinkMl(
            remainingToCapMl: remCap,
            remainingToTargetMl: remTarget,
            servingMl: settings.servingMl
        )

        // End of active waking shift (stop 15m before quietStart, or +16h if quiet window disabled)
        let shiftCutoff: Date
        if settings.enforceQuietWindow {
            let nextQuiet = nextOccurrence(of: settings.quietStart, after: now, calendar: calendar)
            shiftCutoff = nextQuiet.addingTimeInterval(-15 * 60)
        } else {
            shiftCutoff = now.addingTimeInterval(16 * 3600)
        }

        var slots: [ScheduledAlertSlot] = []
        var notificationCount = 0
        var alarmCount = 0
        let maxAlarmsPerShift = 4
        var cursor = firstFire
        var roundIndex = 0

        while cursor < shiftCutoff && notificationCount < MizuLimits.maxPendingNotificationsBudget {
            if settings.enforceQuietWindow && isTime(
                cursor,
                inWindowFrom: settings.quietStart,
                to: settings.quietEnd,
                calendar: calendar
            ) {
                break
            }

            let slotPriority = isTime(
                cursor,
                inWindowFrom: settings.priorityStart,
                to: settings.priorityEnd,
                calendar: calendar
            )
            let stepMinutes = settings.gymModeActive
                ? 20
                : (slotPriority ? intervals.priority : intervals.standard)
            let nextRoundDate = cursor.addingTimeInterval(TimeInterval(stepMinutes * 60))
            let allowAlarmThisRound = !settings.gymModeActive && alarmCount < maxAlarmsPerShift

            switch settings.alertMode {
            case .notifications:
                slots.append(
                    ScheduledAlertSlot(
                        slotID: "r\(roundIndex).p",
                        fireDate: cursor,
                        kind: .primaryNotification,
                        nudgeIndex: 0,
                        suggestedMl: serving,
                        inPriorityWindow: slotPriority
                    )
                )
                notificationCount += 1

                // Add follow-up nudges for the immediate next round only (rescheduled after each drink)
                if roundIndex == 0 {
                    for n in 1...settings.maxNudgesPerSlot {
                        let nudgeDate = cursor.addingTimeInterval(TimeInterval(n * settings.repeatNudgeMinutes * 60))
                        guard nudgeDate < nextRoundDate.addingTimeInterval(-120),
                              nudgeDate < shiftCutoff,
                              notificationCount < MizuLimits.maxPendingNotificationsBudget else { break }
                        slots.append(
                            ScheduledAlertSlot(
                                slotID: "r\(roundIndex).n\(n)",
                                fireDate: nudgeDate,
                                kind: .followUpNudge,
                                nudgeIndex: n,
                                suggestedMl: serving,
                                inPriorityWindow: slotPriority
                            )
                        )
                        notificationCount += 1
                    }
                }

            case .alarmKit:
                if allowAlarmThisRound {
                    slots.append(
                        ScheduledAlertSlot(
                            slotID: "r\(roundIndex).a",
                            fireDate: cursor,
                            kind: .primaryAlarm,
                            nudgeIndex: 0,
                            suggestedMl: serving,
                            inPriorityWindow: slotPriority
                        )
                    )
                    alarmCount += 1
                } else {
                    // Fallback quiet notification if alarm cap is reached or Gym Mode is active
                    slots.append(
                        ScheduledAlertSlot(
                            slotID: "r\(roundIndex).p",
                            fireDate: cursor,
                            kind: .primaryNotification,
                            nudgeIndex: 0,
                            suggestedMl: serving,
                            inPriorityWindow: slotPriority
                        )
                    )
                    notificationCount += 1
                }

            case .both:
                // Smart Escalation:
                // T+0: quiet Time Sensitive notification
                // T+10m: gentle follow-up notification
                // T+20m: ringing AlarmKit alarm ONLY if missed (and capped per shift, never in Gym Mode)
                slots.append(
                    ScheduledAlertSlot(
                        slotID: "r\(roundIndex).p",
                        fireDate: cursor,
                        kind: .primaryNotification,
                        nudgeIndex: 0,
                        suggestedMl: serving,
                        inPriorityWindow: slotPriority
                    )
                )
                notificationCount += 1

                if roundIndex == 0 {
                    let nudgeDate = cursor.addingTimeInterval(TimeInterval(settings.repeatNudgeMinutes * 60))
                    if nudgeDate < nextRoundDate.addingTimeInterval(-120)
                        && nudgeDate < shiftCutoff
                        && notificationCount < MizuLimits.maxPendingNotificationsBudget {
                        slots.append(
                            ScheduledAlertSlot(
                                slotID: "r\(roundIndex).n1",
                                fireDate: nudgeDate,
                                kind: .followUpNudge,
                                nudgeIndex: 1,
                                suggestedMl: serving,
                                inPriorityWindow: slotPriority
                            )
                        )
                        notificationCount += 1
                    }
                }

                // Schedule escalation alarm for the next 2 rounds (preferring priority window)
                if allowAlarmThisRound && roundIndex < 2 && (slotPriority || roundIndex == 0) {
                    let escalationOffsetMinutes = min(
                        settings.escalationAlarmAfterMinutes,
                        max(8, stepMinutes - 4)
                    )
                    let escalationDate = cursor.addingTimeInterval(TimeInterval(escalationOffsetMinutes * 60))
                    if escalationDate < nextRoundDate.addingTimeInterval(-120) && escalationDate < shiftCutoff {
                        slots.append(
                            ScheduledAlertSlot(
                                slotID: "r\(roundIndex).e",
                                fireDate: escalationDate,
                                kind: .escalationAlarm,
                                nudgeIndex: 2,
                                suggestedMl: serving,
                                inPriorityWindow: slotPriority
                            )
                        )
                        alarmCount += 1
                    }
                }
            }

            cursor = nextRoundDate
            roundIndex += 1
            if roundIndex >= 28 {
                break
            }
        }

        let statusReason: String
        if settings.gymModeActive {
            statusReason = "Gym Mode · Quiet sip alerts every 20m"
        } else if inPriority {
            if cupsBehind > 0 {
                statusReason = "\(settings.priorityStart.formattedShort)–\(settings.priorityEnd.formattedShort) · \(cupsBehind) \(cupsBehind == 1 ? settings.cupPreset.shortNoun : "\(settings.cupPreset.shortNoun)s") behind pace"
            } else {
                statusReason = "\(settings.priorityStart.formattedShort)–\(settings.priorityEnd.formattedShort) · On track"
            }
        } else {
            statusReason = "Night shift · 1 \(settings.cupPreset.shortNoun) every \(intervals.standard)m"
        }

        return PacingEvaluation(
            effectiveTargetMl: target,
            upperLimitMl: hardCap,
            totalIntakeMl: intake,
            remainingToTargetMl: remTarget,
            remainingToUpperLimitMl: remCap,
            reachedTarget: false,
            reachedUpperLimit: false,
            inPriorityWindow: inPriority,
            inQuietWindow: false,
            alertsActive: !slots.isEmpty,
            statusReason: statusReason,
            priorityIntakeMl: priorityIntake,
            priorityTargetMl: priorityTarget,
            priorityTimeProgress: priorityProgress,
            expectedPriorityIntakeMl: expectedPriority,
            cupsBehindPriority: cupsBehind,
            computedPriorityIntervalMinutes: intervals.priority,
            computedStandardIntervalMinutes: intervals.standard,
            nextSlots: slots,
            wakeCheckDate: wakeCheckDate
        )
    }

    /// Determines whether a finished WHOOP/Apple Health sleep session (>= 3h) should roll over the hydration cycle.
    static func shouldStartNewCycleFromSleep(
        sleepStart: Date,
        sleepEnd: Date,
        currentCycle: HydrationCycle,
        lastProcessedSleepEnd: Date?
    ) -> Bool {
        let durationHours = sleepEnd.timeIntervalSince(sleepStart) / 3600.0
        guard durationHours >= 3.0 else { return false }
        if let lastProcessedSleepEnd, sleepEnd <= lastProcessedSleepEnd.addingTimeInterval(60) {
            return false
        }
        return sleepEnd > currentCycle.startedAt.addingTimeInterval(3600)
    }

    /// Clock-based safety rollover: if a cycle started more than 20 hours ago AND a full quiet window has elapsed since then,
    /// yesterday's finished day should never mute today's 4 PM wake-up.
    static func shouldAutoRolloverStaleCycle(
        cycle: HydrationCycle,
        settings: MizuSettings,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        let ageHours = now.timeIntervalSince(cycle.startedAt) / 3600.0
        guard ageHours >= 20.0 else { return false }
        if settings.enforceQuietWindow {
            let inQuiet = isTime(now, inWindowFrom: settings.quietStart, to: settings.quietEnd, calendar: calendar)
            return !inQuiet
        }
        return true
    }
}
