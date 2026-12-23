import SwiftUI

struct HistorySheetView: View {
    @Environment(HydrationStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private struct CycleBarPoint: Identifiable {
        let id: UUID
        let dayLabel: String
        let totalIntakeMl: Int
        let goalMl: Int
        let priorityIntakeMl: Int
        let isCurrent: Bool

        var goalPercent: Int {
            guard goalMl > 0 else { return 0 }
            return Int((Double(totalIntakeMl) / Double(goalMl) * 100.0).rounded())
        }

        var earlyPercent: Int {
            guard goalMl > 0 else { return 0 }
            return Int((Double(priorityIntakeMl) / Double(goalMl) * 100.0).rounded())
        }
    }

    private var evaluation: PacingEvaluation {
        store.evaluation
    }

    private var lastSevenCycles: [CycleBarPoint] {
        let recentArchived = store.archivedCycles
            .sorted { $0.startedAt < $1.startedAt }
            .suffix(6)
            .map { archive in
                CycleBarPoint(
                    id: archive.id,
                    dayLabel: archive.startedAt.formatted(.dateTime.weekday(.abbreviated)),
                    totalIntakeMl: archive.totalIntakeMl,
                    goalMl: archive.goalMl,
                    priorityIntakeMl: archive.priorityIntakeMl,
                    isCurrent: false
                )
            }

        let currentPoint = CycleBarPoint(
            id: store.cycle.id,
            dayLabel: "Now",
            totalIntakeMl: store.cycle.totalIntakeMl,
            goalMl: evaluation.effectiveTargetMl,
            priorityIntakeMl: evaluation.priorityIntakeMl,
            isCurrent: true
        )

        return recentArchived + [currentPoint]
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    consistencyCard
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    currentCycleSplitCard
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    if store.cycle.entries.isEmpty {
                        emptyDrinksCard
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } else {
                        ForEach(store.cycle.entries.reversed()) { entry in
                            drinkEntryRow(entry)
                                .listRowBackground(MizuTheme.cardSurface)
                                .listRowSeparatorTint(Color.white.opacity(0.06))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        Task {
                                            await store.deleteEntry(id: entry.id)
                                        }
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    }
                } header: {
                    Text("Drinks (\(store.cycle.entries.count))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(MizuTheme.sheetBackground)
            .navigationTitle("Cycle History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(MizuTheme.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationBackground(MizuTheme.sheetBackground)
        .presentationCornerRadius(28)
    }

    // MARK: - 7-Cycle Consistency Card

    private var consistencyCard: some View {
        let points = lastSevenCycles
        let avgTotalMl = points.isEmpty ? 0 : points.reduce(0) { $0 + $1.totalIntakeMl } / points.count
        let avgEarlyPct = points.isEmpty ? 0 : points.reduce(0) { $0 + $1.earlyPercent } / points.count
        let referenceGoalMl = max(1500, evaluation.effectiveTargetMl)
        let peakMl = max(referenceGoalMl, points.map(\.totalIntakeMl).max() ?? referenceGoalMl)
        let chartCeilingMl = Int(Double(peakMl) * 1.12)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("7-Cycle Consistency")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Total L & \(store.settings.priorityStart.formattedShort)–\(store.settings.priorityEnd.formattedShort) early %")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.50))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(VolumeFormatter.litersShort(avgTotalMl)) L avg")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(MizuTheme.cyan)
                    Text("\(avgEarlyPct)% early")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.58))
                }
            }

            // Bar chart with 100% goal line
            GeometryReader { geo in
                let barAreaHeight = max(60, geo.size.height - 46)
                let goalRatio = min(0.92, max(0.20, Double(referenceGoalMl) / Double(max(1, chartCeilingMl))))
                let goalLineY = barAreaHeight * (1.0 - CGFloat(goalRatio)) + 16

                ZStack(alignment: .topLeading) {
                    // 100% Goal dashed reference line
                    HStack(spacing: 6) {
                        HistoryDashedLine()
                            .stroke(
                                Color.white.opacity(0.22),
                                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                            )
                            .frame(height: 1)

                        Text("100%")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                    .offset(y: goalLineY - 5)

                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(points) { point in
                            let totalFrac = min(1.0, max(0.0, Double(point.totalIntakeMl) / Double(max(1, chartCeilingMl))))
                            let earlyFrac = min(totalFrac, max(0.0, Double(point.priorityIntakeMl) / Double(max(1, chartCeilingMl))))
                            let totalBarHeight = max(point.totalIntakeMl > 0 ? 6 : 3, barAreaHeight * CGFloat(totalFrac))
                            let earlyBarHeight = point.priorityIntakeMl > 0 ? max(4, barAreaHeight * CGFloat(earlyFrac)) : 0
                            let hitGoal = point.totalIntakeMl >= point.goalMl && point.goalMl > 0

                            VStack(spacing: 4) {
                                Text("\(VolumeFormatter.litersShort(point.totalIntakeMl))L")
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(point.isCurrent ? .white : Color.white.opacity(0.68))
                                    .lineLimit(1)

                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.white.opacity(0.05))
                                        .frame(width: 24, height: barAreaHeight)

                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(
                                            hitGoal
                                                ? MizuTheme.emerald.opacity(point.isCurrent ? 0.90 : 0.65)
                                                : MizuTheme.indigo.opacity(point.isCurrent ? 0.72 : 0.45)
                                        )
                                        .frame(width: 24, height: totalBarHeight)

                                    if earlyBarHeight > 0 {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(MizuTheme.cyan.opacity(point.isCurrent ? 0.95 : 0.72))
                                            .frame(width: 24, height: earlyBarHeight)
                                    }
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(
                                            point.isCurrent ? MizuTheme.cyan.opacity(0.55) : Color.clear,
                                            lineWidth: 1
                                        )
                                )

                                VStack(spacing: 1) {
                                    Text(point.dayLabel)
                                        .font(.system(size: 10.5, weight: point.isCurrent ? .bold : .medium))
                                        .foregroundStyle(point.isCurrent ? .white : Color.white.opacity(0.62))
                                    Text("\(point.earlyPercent)%")
                                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(MizuTheme.cyan.opacity(0.80))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .frame(height: 150)

            HStack(spacing: 14) {
                legendDot(color: MizuTheme.cyan, label: "4–11 PM early")
                legendDot(color: MizuTheme.indigo, label: "Night / Gym")
                legendDot(color: MizuTheme.emerald, label: "Goal met")
            }
            .padding(.top, 2)
        }
        .padding(16)
        .background(MizuTheme.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(MizuTheme.subtleBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Current Cycle Split Card

    private var currentCycleSplitCard: some View {
        let totalMl = store.cycle.totalIntakeMl
        let priorityMl = evaluation.priorityIntakeMl
        let otherMl = max(0, totalMl - priorityMl)
        let priorityShare = totalMl > 0 ? Double(priorityMl) / Double(totalMl) : 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Current Cycle Split")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(VolumeFormatter.liters(totalMl)) / \(VolumeFormatter.litersShort(evaluation.effectiveTargetMl)) L")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(MizuTheme.cyan)
            }

            // Horizontal split bar
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let priorityWidth = totalMl > 0 ? width * CGFloat(priorityShare) : 0

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))

                    if totalMl > 0 {
                        HStack(spacing: 2) {
                            if priorityMl > 0 {
                                Rectangle()
                                    .fill(MizuTheme.cyan)
                                    .frame(width: max(4, priorityWidth - (otherMl > 0 ? 1 : 0)))
                            }
                            if otherMl > 0 {
                                Rectangle()
                                    .fill(MizuTheme.indigo)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .clipShape(Capsule())
                    }
                }
            }
            .frame(height: 10)

            HStack {
                HStack(spacing: 6) {
                    Circle().fill(MizuTheme.cyan).frame(width: 7, height: 7)
                    Text("\(store.settings.priorityStart.formattedShort)–\(store.settings.priorityEnd.formattedShort): \(VolumeFormatter.liters(priorityMl)) L")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.82))
                }
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(MizuTheme.indigo).frame(width: 7, height: 7)
                    Text("Night / Gym: \(VolumeFormatter.liters(otherMl)) L")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.82))
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.08))

            VStack(spacing: 8) {
                metadataRow(
                    icon: "clock",
                    title: "Cycle Started",
                    value: store.cycle.startedAt.formatted(date: .abbreviated, time: .shortened),
                    valueColor: Color.white.opacity(0.85)
                )

                if let sleepEnd = store.wake.lastWhoopSleepEnd {
                    let source = store.wake.lastHealthSleepSource ?? "Apple Health"
                    metadataRow(
                        icon: "bed.double.fill",
                        title: "\(source) Wake-Up",
                        value: sleepEnd.formatted(date: .abbreviated, time: .shortened),
                        valueColor: MizuTheme.cyan
                    )
                } else if let wakeDate = store.wake.lastWakeDate {
                    metadataRow(
                        icon: "sun.max.fill",
                        title: "Awake Since (\(store.wake.wakeSource))",
                        value: wakeDate.formatted(date: .abbreviated, time: .shortened),
                        valueColor: Color.white.opacity(0.85)
                    )
                }

                if let workout = store.wake.lastWorkoutSummary {
                    metadataRow(
                        icon: "figure.strengthtraining.traditional",
                        title: "Gym Workout",
                        value: workout,
                        valueColor: MizuTheme.emerald
                    )
                }
            }
        }
        .padding(16)
        .background(MizuTheme.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(MizuTheme.subtleBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func metadataRow(icon: String, title: String, value: String, valueColor: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.48))
                .frame(width: 16)
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.62))
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: - Drink Entries & Empty State

    private func drinkEntryRow(_ entry: WaterLogEntry) -> some View {
        let primaryLabel = entry.vesselLabel ?? "+\(entry.amountMl) ml"
        let showMlSubtitle = entry.vesselLabel != nil && !(entry.vesselLabel?.contains("\(entry.amountMl)") ?? false)
        let tint = drinkTint(entry.drinkType)

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: entry.drinkType.systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(primaryLabel)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)

                HStack(spacing: 6) {
                    Text(entry.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))

                    if showMlSubtitle {
                        Text("· +\(entry.amountMl) ml")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(tint.opacity(0.88))
                    }
                }
            }

            Spacer()

            Text(sourceLabel(entry.source))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(sourceTint(entry.source))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(sourceTint(entry.source).opacity(0.14))
                .overlay(
                    Capsule()
                        .strokeBorder(sourceTint(entry.source).opacity(0.28), lineWidth: 0.8)
                )
                .clipShape(Capsule())
        }
        .padding(.vertical, 4)
    }

    private var emptyDrinksCard: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                MizuTheme.cyan.opacity(0.32),
                                MizuTheme.cyan.opacity(0.06),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 6,
                            endRadius: 38
                        )
                    )
                    .frame(width: 76, height: 76)

                Image(systemName: "drop.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(MizuTheme.cyan)
                    .shadow(color: MizuTheme.cyan.opacity(0.65), radius: 10)
            }

            VStack(spacing: 4) {
                Text("No drinks logged yet")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Start this cycle with a fresh \(store.settings.cupPreset.shortNoun).")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .multilineTextAlignment(.center)
            }

            Button {
                Task {
                    await store.logWater(
                        amountMl: store.settings.servingMl,
                        source: .app,
                        vesselLabel: "1 \(store.settings.cupPreset.shortNoun.capitalized) · \(store.settings.servingMl) ml"
                    )
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text("1 \(store.settings.cupPreset.shortNoun.capitalized) · +\(store.settings.servingMl) ml")
                        .monospacedDigit()
                }
            }
            .buttonStyle(MizuPrimaryPillButtonStyle(isEnabled: true))
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(MizuTheme.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(MizuTheme.subtleBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.55))
        }
    }

    private func drinkTint(_ type: DrinkType) -> Color {
        switch type {
        case .water: MizuTheme.cyan
        case .electrolytes: MizuTheme.amber
        case .protein: MizuTheme.indigo
        case .tea: MizuTheme.emerald
        case .coffee: Color(red: 0.85, green: 0.62, blue: 0.42)
        case .other: Color.white.opacity(0.82)
        }
    }

    private func sourceLabel(_ source: DrinkSource) -> String {
        switch source {
        case .app: "App"
        case .alarmAction: "Alarm"
        case .notificationAction: "Alert"
        case .shortcut: "Shortcut"
        }
    }

    private func sourceTint(_ source: DrinkSource) -> Color {
        switch source {
        case .app: MizuTheme.cyan
        case .alarmAction: MizuTheme.amber
        case .notificationAction: MizuTheme.indigoSoft
        case .shortcut: MizuTheme.emerald
        }
    }
}

private struct HistoryDashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.width, y: rect.midY))
        return path
    }
}
