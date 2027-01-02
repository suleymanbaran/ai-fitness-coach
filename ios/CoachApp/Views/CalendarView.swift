import CoachCore
import SwiftUI

struct CalendarView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @State private var monthStart: Date = {
        let now = Date()
        let comps = Calendar.current.dateComponents([.year, .month], from: now)
        return Calendar.current.date(from: comps) ?? now
    }()
    @State private var selectedISO: String = RestParser.todayISO()

    private let dayLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    private var monthTitle: String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US")
        fmt.dateFormat = "MMMM yyyy"
        return fmt.string(from: monthStart)
    }

    private var gridDates: [Date] {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: monthStart)
        let offset = (weekday + 5) % 7 // Monday = 0
        guard let start = cal.date(byAdding: .day, value: -offset, to: monthStart) else { return [] }
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private var workoutDates: Set<String> { Set(vm.workouts.map(\.date)) }
    private var runDates: Set<String> { Set(vm.runs.map(\.date)) }
    private var intakeMap: [String: DayIntake] {
        Dictionary(vm.intakeHistory.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
    }
    private var metricsMap: [String: DayMetrics] {
        Dictionary(vm.dayMetrics.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
    }
    private var planDays: [ProgramDay] {
        vm.activeTrainingProgram?.payload.weeks?.first?.days ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceLG) {
                // Month switcher
                HStack {
                    Button { shiftMonth(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                            .frame(width: 40, height: 38)
                            .background(CoachTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    Spacer()
                    Text(monthTitle)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(CoachTheme.ink)
                    Spacer()
                    Button {
                        let now = Date()
                        let comps = Calendar.current.dateComponents([.year, .month], from: now)
                        monthStart = Calendar.current.date(from: comps) ?? now
                        selectedISO = RestParser.todayISO()
                    } label: {
                        Text("Today")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CoachTheme.inkMuted)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 34)
                            .background(CoachTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    Button { shiftMonth(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                            .frame(width: 40, height: 38)
                            .background(CoachTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                // Month Grid
                VStack(spacing: 8) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                        ForEach(dayLabels, id: \.self) { label in
                            Text(label)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CoachTheme.inkSubtle)
                                .frame(maxWidth: .infinity)
                        }

                        ForEach(gridDates, id: \.self) { date in
                            let key = RestParser.todayISO(from: date)
                            let inMonth = Calendar.current.isDate(date, equalTo: monthStart, toGranularity: .month)
                            let isSelected = key == selectedISO
                            let isToday = key == RestParser.todayISO()
                            let hasWorkout = workoutDates.contains(key)
                            let hasRun = runDates.contains(key)
                            let hasIntake = (intakeMap[key]?.entries ?? 0) > 0

                            Button {
                                selectedISO = key
                            } label: {
                                VStack(spacing: 4) {
                                    Text("\(Calendar.current.component(.day, from: date))")
                                        .font(.system(size: 14, weight: isSelected || isToday ? .bold : .medium).monospacedDigit())
                                        .foregroundStyle(
                                            isSelected ? CoachTheme.onVolt :
                                                (inMonth ? CoachTheme.ink : CoachTheme.inkSubtle.opacity(0.45))
                                        )

                                    HStack(spacing: 3) {
                                        if hasWorkout { Circle().fill(isSelected ? CoachTheme.onVolt : CoachTheme.volt).frame(width: 4, height: 4) }
                                        if hasRun { Circle().fill(isSelected ? CoachTheme.onVolt : CoachTheme.restCyan).frame(width: 4, height: 4) }
                                        if hasIntake { Circle().fill(isSelected ? CoachTheme.onVolt : CoachTheme.queueAmber).frame(width: 4, height: 4) }
                                    }
                                    .frame(height: 5)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(
                                    isSelected ? CoachTheme.volt :
                                        (isToday ? CoachTheme.well : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isToday && !isSelected ? CoachTheme.volt.opacity(0.5) : Color.clear, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Legend
                    HStack(spacing: 14) {
                        legendDot("Workout", CoachTheme.volt)
                        legendDot("Cardio", CoachTheme.restCyan)
                        legendDot("Nutrition", CoachTheme.queueAmber)
                        Spacer()
                    }
                    .padding(.top, 4)
                }
                .padding(14)
                .background(CoachTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))

                // Selected Day Detail
                dayDetailPanel
            }
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.vertical, CoachTheme.spaceMD)
        }
        .background(CoachTheme.canvas.ignoresSafeArea())
        .navigationTitle("Calendar")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    vm.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(CoachTheme.inkMuted)
                }
            }
        }
        .refreshable {
            await vm.refreshAll()
        }
    }

    private var dayDetailPanel: some View {
        let dayWorkouts = vm.workouts.filter { $0.date == selectedISO }
        let dayRuns = vm.runs.filter { $0.date == selectedISO }
        let dayIntake = intakeMap[selectedISO]
        let dayMetric = metricsMap[selectedISO]
        let targets = vm.nutritionTargets
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let planned = fmt.date(from: selectedISO).flatMap { CalendarHelper.planDay(for: $0, in: planDays) }

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(selectedISO)
                    .font(.system(size: 18, weight: .bold).monospacedDigit())
                    .foregroundStyle(CoachTheme.ink)
                Spacer()
                if let type = planned?.dayType {
                    StatusChip(text: type.capitalized, tint: type == "rest" ? CoachTheme.inkSubtle : CoachTheme.volt)
                }
            }

            if let planned, let name = planned.name {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Planned")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CoachTheme.inkSubtle)
                    Text(name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(CoachTheme.ink)
                }
            }

            // Logged Workouts
            if !dayWorkouts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Workouts")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CoachTheme.volt)
                    ForEach(dayWorkouts) { w in
                        HStack {
                            Text(w.sessionName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CoachTheme.ink)
                            Spacer()
                            Text("\(w.totalSetsCount) sets · \(Int(w.totalVolumeKg)) kg")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                        }
                    }
                }
            }

            // Logged Runs
            if !dayRuns.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cardio")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CoachTheme.restCyan)
                    ForEach(dayRuns) { r in
                        HStack {
                            Text("\(String(format: "%.2f", r.distanceKm)) km")
                                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                .foregroundStyle(CoachTheme.ink)
                            Spacer()
                            Text("\(String(format: "%.0f", r.durationMin)) min · \(String(format: "%.2f", r.paceMinPerKm)) /km")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                        }
                    }
                }
            }

            // Fitbit Metrics
            if let m = dayMetric {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Fitbit")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CoachTheme.inkSubtle)
                    HStack(spacing: 16) {
                        if let s = m.steps { detailStat("Steps", "\(s)") }
                        if let h = m.hrvMs { detailStat("HRV", "\(String(format: "%.1f", h))") }
                        if let sl = m.sleepHours { detailStat("Sleep", "\(String(format: "%.1f", sl))h") }
                        if let tb = m.adjustedTotalBurn { detailStat("Burn", "\(tb)") }
                    }
                }
            }

            // Nutrition
            if let intake = dayIntake {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nutrition")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CoachTheme.queueAmber)
                    HStack(spacing: 16) {
                        detailStat("kcal", targets.kcal.map { "\(Int(intake.kcal.rounded()))/\($0)" } ?? "\(Int(intake.kcal.rounded()))")
                        if let p = intake.proteinG { detailStat("P", "\(Int(p.rounded()))g") }
                        if let c = intake.carbsG { detailStat("C", "\(Int(c.rounded()))g") }
                        if let f = intake.fatG { detailStat("F", "\(Int(f.rounded()))g") }
                    }
                }
            }

            if dayWorkouts.isEmpty && dayRuns.isEmpty && dayMetric == nil && dayIntake == nil && planned == nil {
                Text("No logs for this day.")
                    .font(.system(size: 13))
                    .foregroundStyle(CoachTheme.inkSubtle)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CoachTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                .strokeBorder(CoachTheme.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
    }

    private func detailStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(CoachTheme.inkSubtle)
            Text(value)
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(CoachTheme.ink)
        }
    }

    private func legendDot(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CoachTheme.inkMuted)
        }
    }

    private func shiftMonth(_ delta: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: monthStart) {
            monthStart = next
        }
    }
}
