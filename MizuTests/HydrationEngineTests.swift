import Foundation
import Testing
@testable import Mizu

@Suite("HydrationEngine Night-Shift, Cup Pacing & Safety Tests")
struct HydrationEngineTests {
    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(day: Int = 23, hour: Int, minute: Int = 0) -> Date {
        let comps = DateComponents(
            timeZone: TimeZone(secondsFromGMT: 0),
            year: 2026,
            month: 12,
            day: day,
            hour: hour,
            minute: minute
        )
        return utcCalendar.date(from: comps)!
    }

    // MARK: - 1. Hard 6.0 L Upper Limit & Clamping

    @Test("Stops all alerts when 6.0 L hard upper limit is reached and clamps settings & workout bonus")
    func upperLimitStopsAlertsAndClamps() {
        var settings = MizuSettings()
        settings.upperLimitMl = 7500
        settings.dailyTargetMl = 6800
        settings.workoutBonusEnabled = true
        settings.sanitize()

        #expect(settings.upperLimitMl == MizuLimits.hardUpperLimitCeilingMl)
        #expect(settings.dailyTargetMl == MizuLimits.hardUpperLimitCeilingMl)

        var bonusSettings = MizuSettings()
        bonusSettings.dailyTargetMl = 5750
        bonusSettings.upperLimitMl = 6000
        bonusSettings.workoutBonusEnabled = true
        let targetWithBonus = HydrationEngine.effectiveTargetMl(settings: bonusSettings, workoutBonusMl: 500)
        #expect(targetWithBonus == 6000)

        let start = makeDate(hour: 16, minute: 0)
        let now = makeDate(hour: 19, minute: 30)
        let cycle = HydrationCycle(
            startedAt: start,
            entries: [WaterLogEntry(amountMl: 6000, timestamp: makeDate(hour: 19, minute: 0))]
        )
        let wake = WakeMetadata(isAwake: true, lastWakeDate: start)

        let eval = HydrationEngine.evaluate(
            cycle: cycle,
            wake: wake,
            settings: MizuSettings(),
            now: now,
            calendar: utcCalendar
        )

        #expect(eval.reachedUpperLimit)
        #expect(!eval.alertsActive)
        #expect(eval.nextSlots.isEmpty)
        #expect(eval.remainingToUpperLimitMl == 0)
        #expect(HydrationEngine.suggestedDrinkMl(remainingToCapMl: 0, remainingToTargetMl: 0, servingMl: 250) == 0)
        #expect(HydrationEngine.suggestedDrinkMl(remainingToCapMl: 150, remainingToTargetMl: 250, servingMl: 250) == 150)
    }

    // MARK: - 2. Adaptive Cup-Size Pacing

    @Test("Adaptive pacing tightens for 200 ml glass vs 250 ml cup vs 350 ml mug and never exceeds servingMl")
    func adaptiveCupSizePacingAndServingCap() {
        var glassSettings = MizuSettings()
        glassSettings.servingMl = 200
        glassSettings.cupPreset = .glass

        var cupSettings = MizuSettings()
        cupSettings.servingMl = 250
        cupSettings.cupPreset = .everydayCup

        var mugSettings = MizuSettings()
        mugSettings.servingMl = 350
        mugSettings.cupPreset = .mug

        let glassIntervals = HydrationEngine.adaptiveIntervals(for: glassSettings)
        let cupIntervals = HydrationEngine.adaptiveIntervals(for: cupSettings)
        let mugIntervals = HydrationEngine.adaptiveIntervals(for: mugSettings)

        #expect(glassIntervals.priority < cupIntervals.priority)
        #expect(cupIntervals.priority < mugIntervals.priority)
        #expect(glassIntervals.standard < cupIntervals.standard)
        #expect(cupIntervals.standard < mugIntervals.standard)

        // Priority window is always tighter than standard night window
        #expect(glassIntervals.priority < glassIntervals.standard)
        #expect(cupIntervals.priority < cupIntervals.standard)
        #expect(mugIntervals.priority < mugIntervals.standard)

        // Every scheduled slot's suggestedDrinkMl never exceeds the chosen servingMl
        let start = makeDate(hour: 16, minute: 0)
        let now = makeDate(hour: 16, minute: 10)
        let wake = WakeMetadata(isAwake: true, lastWakeDate: start)
        let cycle = HydrationCycle(startedAt: start, entries: [])

        for variant in [glassSettings, cupSettings, mugSettings] {
            let eval = HydrationEngine.evaluate(
                cycle: cycle,
                wake: wake,
                settings: variant,
                now: now,
                calendar: utcCalendar
            )
            #expect(!eval.nextSlots.isEmpty)
            for slot in eval.nextSlots {
                #expect(slot.suggestedMl <= variant.servingMl)
                #expect(slot.suggestedMl > 0)
            }
        }

        // Manual pacing is respected when adaptive pacing is turned off
        var manualSettings = MizuSettings()
        manualSettings.useAdaptivePacing = false
        manualSettings.priorityIntervalMinutes = 45
        manualSettings.standardIntervalMinutes = 80
        let manualIntervals = HydrationEngine.adaptiveIntervals(for: manualSettings)
        #expect(manualIntervals.priority == 45)
        #expect(manualIntervals.standard == 80)
    }

    // MARK: - 3. Full-Day Waking Coverage

    @Test("Covers the full waking shift from 4 PM past 7 PM and overnight until quiet cutoff")
    func fullDayWakingCoverageDoesNotStopAt7PM() {
        let settings = MizuSettings()
        let start = makeDate(day: 23, hour: 16, minute: 0)
        let now = makeDate(day: 23, hour: 16, minute: 5)
        let cycle = HydrationCycle(startedAt: start, entries: [])
        let wake = WakeMetadata(isAwake: true, lastWakeDate: start)

        let eval = HydrationEngine.evaluate(
            cycle: cycle,
            wake: wake,
            settings: settings,
            now: now,
            calendar: utcCalendar
        )

        #expect(eval.alertsActive)
        #expect(!eval.nextSlots.isEmpty)

        let sevenPM = makeDate(day: 23, hour: 19, minute: 0)
        let elevenPM = makeDate(day: 23, hour: 23, minute: 0)
        let twoAM = makeDate(day: 24, hour: 2, minute: 0)
        let shiftCutoff = makeDate(day: 24, hour: 7, minute: 45)

        #expect(eval.nextSlots.contains { $0.fireDate > sevenPM })
        #expect(eval.nextSlots.contains { $0.fireDate > elevenPM })
        #expect(eval.nextSlots.contains { $0.fireDate > twoAM })

        let notificationSlots = eval.nextSlots.filter(\.isNotification)
        #expect(notificationSlots.count <= MizuLimits.maxPendingNotificationsBudget)

        for slot in eval.nextSlots {
            #expect(slot.fireDate < shiftCutoff)
            let inQuiet = HydrationEngine.isTime(
                slot.fireDate,
                inWindowFrom: settings.quietStart,
                to: settings.quietEnd,
                calendar: utcCalendar
            )
            #expect(!inQuiet)
        }
    }

    // MARK: - 4. Smart Escalation Order in `.both` Mode

    @Test("Smart escalation in Both mode fires primaryNotification at T, followUpNudge at T+10m, escalationAlarm at T+20m")
    func smartEscalationOrderNeverSimultaneous() {
        var settings = MizuSettings()
        settings.alertMode = .both
        settings.repeatNudgeMinutes = 10
        settings.escalationAlarmAfterMinutes = 20

        let start = makeDate(day: 23, hour: 16, minute: 0)
        let lastDrink = makeDate(day: 23, hour: 18, minute: 0)
        let now = makeDate(day: 23, hour: 18, minute: 10)
        let cycle = HydrationCycle(
            startedAt: start,
            entries: [WaterLogEntry(amountMl: 250, timestamp: lastDrink)]
        )
        let wake = WakeMetadata(isAwake: true, lastWakeDate: start)

        let eval = HydrationEngine.evaluate(
            cycle: cycle,
            wake: wake,
            settings: settings,
            now: now,
            calendar: utcCalendar
        )

        #expect(eval.nextSlots.count >= 3)

        let primary = eval.nextSlots[0]
        let followUp = eval.nextSlots[1]
        let escalation = eval.nextSlots[2]

        #expect(primary.kind == .primaryNotification)
        #expect(followUp.kind == .followUpNudge)
        #expect(escalation.kind == .escalationAlarm)

        let expectedT = lastDrink.addingTimeInterval(TimeInterval(eval.computedPriorityIntervalMinutes * 60))
        #expect(primary.fireDate == expectedT)
        #expect(followUp.fireDate == expectedT.addingTimeInterval(10 * 60))
        #expect(escalation.fireDate == expectedT.addingTimeInterval(20 * 60))

        // Verify no alarm ever fires at the exact same timestamp as any notification
        let notificationDates = Set(eval.nextSlots.filter(\.isNotification).map(\.fireDate))
        let alarmDates = eval.nextSlots.filter(\.isAlarm).map(\.fireDate)
        #expect(!alarmDates.isEmpty)
        for alarmDate in alarmDates {
            #expect(!notificationDates.contains(alarmDate))
        }
    }

    // MARK: - 5. Gym Mode Suppresses Alarms

    @Test("Gym Mode suppresses all AlarmKit alarms and schedules quiet 20m sip notifications")
    func gymModeSuppressesAlarmsAndSchedulesQuiet20mSips() {
        let start = makeDate(day: 23, hour: 16, minute: 0)
        let now = makeDate(day: 23, hour: 18, minute: 0)
        let cycle = HydrationCycle(
            startedAt: start,
            entries: [WaterLogEntry(amountMl: 250, timestamp: now)]
        )
        let wake = WakeMetadata(isAwake: true, lastWakeDate: start)

        for mode in [AlertMode.both, AlertMode.alarmKit] {
            var settings = MizuSettings()
            settings.alertMode = mode
            settings.gymModeActive = true

            let eval = HydrationEngine.evaluate(
                cycle: cycle,
                wake: wake,
                settings: settings,
                now: now,
                calendar: utcCalendar
            )

            #expect(eval.alertsActive)
            #expect(!eval.nextSlots.isEmpty)
            #expect(eval.nextSlots.allSatisfy { !$0.isAlarm })
            #expect(eval.statusReason.contains("Gym Mode"))

            let primaries = eval.nextSlots.filter { $0.kind == .primaryNotification }
            #expect(primaries.count >= 3)
            #expect(primaries[0].fireDate == now.addingTimeInterval(20 * 60))
            #expect(primaries[1].fireDate.timeIntervalSince(primaries[0].fireDate) == 20 * 60)
            #expect(primaries[2].fireDate.timeIntervalSince(primaries[1].fireDate) == 20 * 60)
        }
    }

    // MARK: - 6. Sleeping Mode, Quiet Window & Wake-Up Check

    @Test("Sleeping mode and morning quiet window cancel shift alerts and schedule wakeCheckDate 20m after quietEnd")
    func sleepingAndQuietWindowScheduleWakeCheck() {
        let settings = MizuSettings()
        let start = makeDate(day: 23, hour: 16, minute: 0)
        let cycle = HydrationCycle(startedAt: start, entries: [])

        // Sleeping mode at 6:00 PM
        let sleepNow = makeDate(day: 23, hour: 18, minute: 0)
        let sleepingWake = WakeMetadata(isAwake: false, lastWakeDate: start)
        let sleepEval = HydrationEngine.evaluate(
            cycle: cycle,
            wake: sleepingWake,
            settings: settings,
            now: sleepNow,
            calendar: utcCalendar
        )

        #expect(!sleepEval.alertsActive)
        #expect(sleepEval.nextSlots.isEmpty)
        #expect(sleepEval.wakeCheckDate == makeDate(day: 24, hour: 15, minute: 50))

        // Morning quiet window (8:00 AM - 3:30 PM) at 9:15 AM
        let quietNow = makeDate(day: 24, hour: 9, minute: 15)
        let awakeWake = WakeMetadata(isAwake: true, lastWakeDate: start)
        let quietEval = HydrationEngine.evaluate(
            cycle: cycle,
            wake: awakeWake,
            settings: settings,
            now: quietNow,
            calendar: utcCalendar
        )

        #expect(quietEval.inQuietWindow)
        #expect(!quietEval.alertsActive)
        #expect(quietEval.nextSlots.isEmpty)
        #expect(quietEval.wakeCheckDate == makeDate(day: 24, hour: 15, minute: 50))

        // When quiet window enforcement is disabled, no wake check is scheduled
        var noQuietSettings = MizuSettings()
        noQuietSettings.enforceQuietWindow = false
        let noQuietEval = HydrationEngine.evaluate(
            cycle: cycle,
            wake: sleepingWake,
            settings: noQuietSettings,
            now: sleepNow,
            calendar: utcCalendar
        )
        #expect(noQuietEval.wakeCheckDate == nil)
    }

    // MARK: - 7. WHOOP Sleep Rollover & Stale Cycle Safety Rollover

    @Test("WHOOP sleep rollover ignores 45m naps, starts fresh on 7.5h sleep, and auto-rolls >20h stale cycles")
    func sleepRolloverAndStaleCycleSafety() {
        let cycleStart = makeDate(day: 23, hour: 16, minute: 0)
        let cycle = HydrationCycle(startedAt: cycleStart, entries: [])

        // 45-minute nap should NOT reset hydration cycle
        let napStart = makeDate(day: 23, hour: 21, minute: 0)
        let napEnd = makeDate(day: 23, hour: 21, minute: 45)
        #expect(
            !HydrationEngine.shouldStartNewCycleFromSleep(
                sleepStart: napStart,
                sleepEnd: napEnd,
                currentCycle: cycle,
                lastProcessedSleepEnd: nil
            )
        )

        // 7.5-hour main morning sleep SHOULD start a new cycle
        let sleepStart = makeDate(day: 24, hour: 8, minute: 30)
        let sleepEnd = makeDate(day: 24, hour: 16, minute: 0)
        #expect(
            HydrationEngine.shouldStartNewCycleFromSleep(
                sleepStart: sleepStart,
                sleepEnd: sleepEnd,
                currentCycle: cycle,
                lastProcessedSleepEnd: nil
            )
        )

        // Already-processed sleep should NOT trigger twice
        #expect(
            !HydrationEngine.shouldStartNewCycleFromSleep(
                sleepStart: sleepStart,
                sleepEnd: sleepEnd,
                currentCycle: cycle,
                lastProcessedSleepEnd: sleepEnd
            )
        )

        // Stale cycle safety rollover (> 20h old)
        let settings = MizuSettings()
        #expect(
            !HydrationEngine.shouldAutoRolloverStaleCycle(
                cycle: cycle,
                settings: settings,
                now: makeDate(day: 24, hour: 6, minute: 0), // 14h old
                calendar: utcCalendar
            )
        )
        #expect(
            !HydrationEngine.shouldAutoRolloverStaleCycle(
                cycle: cycle,
                settings: settings,
                now: makeDate(day: 24, hour: 13, minute: 0), // 21h old, still inside quiet window
                calendar: utcCalendar
            )
        )
        #expect(
            HydrationEngine.shouldAutoRolloverStaleCycle(
                cycle: cycle,
                settings: settings,
                now: makeDate(day: 24, hour: 16, minute: 0), // 24h old, after quiet window
                calendar: utcCalendar
            )
        )
    }
}
