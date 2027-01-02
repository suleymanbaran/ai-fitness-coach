import CoachCore
import SwiftUI

struct TodayView: View {
    @Environment(WorkoutViewModel.self) private var vm

    private var day: DayMetrics? { vm.latestMetrics }
    private var targets: NutritionTargets { vm.nutritionTargets }

    private var todayLabel: String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US")
        fmt.dateFormat = "EEEE, MMM d"
        return fmt.string(from: Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceXL) {
                if let msg = vm.wearableSyncMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CoachTheme.restCyan)
                        Text(msg)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.ink)
                        Spacer()
                        Button {
                            vm.wearableSyncMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CoachTheme.inkMuted)
                        }
                    }
                    .padding(12)
                    .background(CoachTheme.restCyan.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                            .strokeBorder(CoachTheme.restCyan.opacity(0.28), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                }

                // Energy Ring Card
                VStack(spacing: 14) {
                    CalorieRingView(eaten: vm.eatenTodayKcal, target: targets.kcal)
                        .padding(.top, 4)

                    HStack(spacing: 16) {
                        MacroPill(label: "Protein", value: todayMacro(\.proteinG), target: targets.proteinG, tint: CoachTheme.volt)
                        MacroPill(label: "Carbs", value: todayMacro(\.carbsG), target: targets.carbsG, tint: CoachTheme.restCyan)
                        MacroPill(label: "Fat", value: todayMacro(\.fatG), target: targets.fatG, tint: CoachTheme.queueAmber)
                    }

                    Button {
                        vm.selectedTab = .nutrition
                    } label: {
                        Text("Log meal")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(CoachTheme.well)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(InstrumentPressStyle(scale: 0.98))
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(CoachTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))

                // Today's Session CTA
                if let session = vm.todaySession, let spec = LaunchSpec.from(session: session) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            StatusChip(text: "Today's session", tint: CoachTheme.volt)
                            Spacer()
                            Text("\(spec.exercises.count) exercises")
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                        }
                        Text(spec.sessionName)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(CoachTheme.ink)
                        CoachPrimaryButton(
                            title: vm.draft != nil ? "Resume Workout" : "Start Workout",
                            systemImage: "play.fill"
                        ) {
                            if vm.draft != nil {
                                vm.selectedTab = .workouts
                            } else {
                                Task { await vm.startWorkout(spec) }
                            }
                        }
                    }
                    .padding(18)
                    .background(CoachTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                            .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
                }

                // Fitbit / Wearables Biometrics
                VStack(alignment: .leading, spacing: CoachTheme.spaceMD) {
                    HStack {
                        Text("Fitbit & recovery")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                        Spacer()
                        if let date = day?.date {
                            Text(date)
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkSubtle)
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        MetricTile(
                            label: "HRV",
                            value: day?.hrvMs.map { String(format: "%.1f", $0) } ?? "—",
                            unit: "ms",
                            delta: baselineDelta(day?.hrvMs, day?.hrvBaselineMs, invert: false)
                        )
                        MetricTile(
                            label: "Resting HR",
                            value: day?.restingHrBpm.map { String(format: "%.0f", $0) } ?? "—",
                            unit: "bpm",
                            delta: baselineDelta(day?.restingHrBpm, day?.restingHrBaselineBpm, invert: true)
                        )
                        MetricTile(
                            label: "Sleep",
                            value: day?.sleepHours.map { String(format: "%.1f", $0) } ?? (day?.sleepScore.map { String(format: "%.0f", $0) } ?? "—"),
                            unit: day?.sleepHours != nil ? "h" : (day?.sleepScore != nil ? "/100" : nil),
                            delta: nil
                        )
                        MetricTile(
                            label: "Steps",
                            value: day?.steps.map { formatNumber($0) } ?? "—",
                            unit: nil,
                            delta: day?.steps.map { s in
                                let pct = Int((Double(s) / 10_000.0 * 100).rounded())
                                return ("\(pct)% of 10k", s >= 10_000)
                            }
                        )
                        MetricTile(
                            label: "Active burn",
                            value: day?.activeKcal.map { formatNumber(Int($0.rounded())) } ?? "—",
                            unit: "kcal",
                            delta: nil
                        )
                        MetricTile(
                            label: "Total burn",
                            value: day?.adjustedTotalBurn.map { formatNumber($0) } ?? "—",
                            unit: "kcal",
                            delta: day?.adjustedTotalBurn != nil ? ("Fitbit ×0.9", nil) : nil
                        )
                    }

                    if let stages = day?.sleepStages, !stages.isEmpty {
                        SleepStagesBar(stages: stages)
                    }
                }

                // Connected Wearables Status
                if !vm.integrations.isEmpty {
                    VStack(alignment: .leading, spacing: CoachTheme.spaceSM) {
                        Text("Connected sources")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)

                        ForEach(vm.integrations) { item in
                            HStack {
                                Text(item.provider.capitalized)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(CoachTheme.ink)
                                Spacer()
                                StatusChip(
                                    text: item.connected ? "Connected" : (item.configured ? "Not linked" : "Off"),
                                    tint: item.connected ? CoachTheme.volt : CoachTheme.inkSubtle
                                )
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(CoachTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.vertical, CoachTheme.spaceMD)
        }
        .background(CoachTheme.canvas.ignoresSafeArea())
        .navigationTitle("Today")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Text(todayLabel)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CoachTheme.inkMuted)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { await vm.syncWearables() }
                } label: {
                    if vm.isSyncingWearables {
                        ProgressView().tint(CoachTheme.volt)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(CoachTheme.volt)
                    }
                }
                .disabled(!vm.isOnline || vm.isSyncingWearables)
                .accessibilityLabel("Sync wearables")

                Button {
                    vm.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(CoachTheme.inkMuted)
                }
                .accessibilityLabel("Settings")
            }
        }
        .refreshable {
            await vm.refreshAll()
        }
    }

    private func todayMacro(_ keyPath: KeyPath<DayIntake, Double?>) -> Int? {
        let today = RestParser.todayISO()
        guard let row = vm.intakeHistory.first(where: { $0.date == today }),
              let val = row[keyPath: keyPath] else { return nil }
        return Int(val.rounded())
    }

    private func baselineDelta(_ val: Double?, _ base: Double?, invert: Bool) -> (String, Bool?)? {
        guard let val, let base, base != 0 else { return nil }
        let diff = val - base
        let good = invert ? diff <= 0 : diff >= 0
        let sign = diff > 0 ? "+" : ""
        return ("\(sign)\(String(format: "%.1f", diff)) vs base", good)
    }

    private func formatNumber(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

private struct CalorieRingView: View {
    let eaten: Int
    let target: Int?

    private var fraction: CGFloat {
        guard let target, target > 0 else { return 0 }
        return CGFloat(min(1.0, Double(eaten) / Double(target)))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: 14)
            if target != nil {
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(eaten > (target ?? 0) ? CoachTheme.queueAmber : CoachTheme.volt,
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: fraction)
            }
            VStack(spacing: 3) {
                Text("\(eaten)")
                    .font(.system(size: 34, weight: .bold).monospacedDigit())
                    .foregroundStyle(CoachTheme.ink)
                Text(target.map { "of \($0) kcal" } ?? "kcal eaten")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(CoachTheme.inkMuted)
            }
        }
        .frame(width: 170, height: 170)
    }
}

private struct MacroPill: View {
    let label: String
    let value: Int?
    let target: Int?
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(value.map { "\($0)g" } ?? "—")
                .font(.system(size: 15, weight: .bold).monospacedDigit())
                .foregroundStyle(CoachTheme.ink)
            if let target {
                Text("/ \(target)g")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(CoachTheme.inkSubtle)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct MetricTile: View {
    let label: String
    let value: String
    let unit: String?
    let delta: (String, Bool?)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CoachTheme.inkMuted)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 24, weight: .bold).monospacedDigit())
                    .foregroundStyle(CoachTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let unit {
                    Text(unit)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CoachTheme.inkMuted)
                }
            }
            if let delta {
                Text(delta.0)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(
                        delta.1 == nil ? CoachTheme.inkSubtle : (delta.1! ? CoachTheme.volt : CoachTheme.alertCoral)
                    )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(CoachTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(CoachTheme.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct SleepStagesBar: View {
    let stages: [String: Double]

    private var deep: Double { stages["deep"] ?? 0 }
    private var rem: Double { stages["rem"] ?? 0 }
    private var light: Double { stages["light"] ?? 0 }
    private var awake: Double { stages["awake"] ?? 0 }
    private var total: Double { max(1, deep + rem + light + awake) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sleep stages")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(CoachTheme.inkMuted)

            GeometryReader { geo in
                HStack(spacing: 2) {
                    Rectangle().fill(CoachTheme.volt).frame(width: geo.size.width * (deep / total))
                    Rectangle().fill(CoachTheme.restCyan).frame(width: geo.size.width * (rem / total))
                    Rectangle().fill(Color.white.opacity(0.28)).frame(width: geo.size.width * (light / total))
                    Rectangle().fill(CoachTheme.alertCoral).frame(width: geo.size.width * (awake / total))
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)

            HStack(spacing: 12) {
                stageLegend("Deep", minutes: deep, color: CoachTheme.volt)
                stageLegend("REM", minutes: rem, color: CoachTheme.restCyan)
                stageLegend("Light", minutes: light, color: Color.white.opacity(0.4))
                stageLegend("Awake", minutes: awake, color: CoachTheme.alertCoral)
            }
        }
        .padding(14)
        .background(CoachTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(CoachTheme.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func stageLegend(_ name: String, minutes: Double, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(name) \(Int(minutes))m")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(CoachTheme.inkMuted)
        }
    }
}
