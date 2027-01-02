import Charts
import CoachCore
import SwiftUI

struct TrendsView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @State private var windowDays = 30
    @State private var selectedExercise = ""
    @State private var exerciseRows: [ExerciseHistoryRow] = []
    @State private var showLogMeasurement = false

    private var filteredMetrics: [DayMetrics] {
        Array(vm.dayMetrics.suffix(windowDays))
    }

    private var filteredWorkouts: [WorkoutOut] {
        Array(vm.workouts.suffix(20))
    }

    private var energyRows: [(label: String, intake: Double, burn: Double)] {
        let intakeMap = Dictionary(vm.intakeHistory.map { ($0.date, $0.kcal) }, uniquingKeysWith: { _, last in last })
        let bmr = vm.userProfile?.estimatedBmr
        return filteredMetrics.compactMap { m in
            guard let intake = intakeMap[m.date] else { return nil }
            let burn: Double? = m.adjustedTotalBurn.map(Double.init)
                ?? (bmr != nil && m.activeKcal != nil ? Double(bmr!) + m.activeKcal! : nil)
            guard let burn else { return nil }
            return (String(m.date.suffix(5)), intake, burn)
        }
    }

    private var avgEnergyBalance: Int? {
        guard !energyRows.isEmpty else { return nil }
        let sum = energyRows.reduce(0.0) { $0 + ($1.intake - $1.burn) }
        return Int((sum / Double(energyRows.count)).rounded())
    }

    private var weightRows: [(label: String, kg: Double)] {
        vm.measurements.suffix(windowDays).compactMap { m in
            guard let w = m.weightKg else { return nil }
            return (String(m.date.suffix(5)), w)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceXL) {
                // Pending offline workouts queue
                if !vm.pendingWorkouts.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Pending sync")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(CoachTheme.queueAmber)
                            Spacer()
                            if vm.isOnline {
                                Button("Sync now") {
                                    Task { await vm.syncPending() }
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CoachTheme.volt)
                            }
                        }

                        ForEach(vm.pendingWorkouts) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.payload.sessionName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(CoachTheme.ink)
                                    Text("\(item.payload.date) · \(item.payload.exercises.count) exercises")
                                        .font(.system(size: 12).monospacedDigit())
                                        .foregroundStyle(CoachTheme.inkMuted)
                                    if let err = item.lastError {
                                        Text(err)
                                            .font(.system(size: 11))
                                            .foregroundStyle(CoachTheme.alertCoral)
                                    }
                                }
                                Spacer()
                                Button {
                                    vm.removePending(item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(CoachTheme.inkSubtle)
                                }
                            }
                            .padding(14)
                            .background(CoachTheme.queueAmber.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(CoachTheme.queueAmber.opacity(0.32), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                // Range Picker
                Picker("Range", selection: $windowDays) {
                    Text("14d").tag(14)
                    Text("30d").tag(30)
                    Text("90d").tag(90)
                }
                .pickerStyle(.segmented)

                // 1. Energy Balance (Fitbit x0.9 vs Intake)
                ChartCard(
                    title: "Energy balance",
                    trailing: avgEnergyBalance.map { "\($0 > 0 ? "+" : "")\($0) kcal/day avg" }
                ) {
                    if energyRows.count < 2 {
                        emptyChart("Log meals and sync Fitbit to see energy balance.")
                    } else {
                        Chart {
                            ForEach(Array(energyRows.enumerated()), id: \.offset) { idx, row in
                                BarMark(
                                    x: .value("Day", "\(row.label)-\(idx)"),
                                    y: .value("kcal", row.intake)
                                )
                                .foregroundStyle(CoachTheme.volt.opacity(0.85))
                                .position(by: .value("Type", "Intake"))

                                BarMark(
                                    x: .value("Day", "\(row.label)-\(idx)"),
                                    y: .value("kcal", row.burn)
                                )
                                .foregroundStyle(CoachTheme.restCyan.opacity(0.85))
                                .position(by: .value("Type", "Burn"))
                            }
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis { darkYAxis }
                        .frame(height: 170)
                    }
                }

                // 2. HRV & Resting HR
                let hrvRows = filteredMetrics.compactMap { m in m.hrvMs.map { (m.date, $0) } }
                let rhrRows = filteredMetrics.compactMap { m in m.restingHrBpm.map { (m.date, $0) } }
                ChartCard(title: "HRV & resting HR", trailing: hrvRows.last.map { String(format: "%.1f ms", $0.1) }) {
                    if hrvRows.count < 2 && rhrRows.count < 2 {
                        emptyChart("Not enough Fitbit recovery data yet.")
                    } else {
                        Chart {
                            ForEach(Array(hrvRows.enumerated()), id: \.offset) { idx, row in
                                LineMark(
                                    x: .value("Day", idx),
                                    y: .value("HRV", row.1),
                                    series: .value("Metric", "HRV")
                                )
                                .foregroundStyle(CoachTheme.volt)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                            }
                            ForEach(Array(rhrRows.enumerated()), id: \.offset) { idx, row in
                                LineMark(
                                    x: .value("Day", idx),
                                    y: .value("RHR", row.1),
                                    series: .value("Metric", "RHR")
                                )
                                .foregroundStyle(CoachTheme.alertCoral)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                            }
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis { darkYAxis }
                        .frame(height: 165)
                    }
                }

                // 3. Sleep & Steps
                let stepRows = filteredMetrics.compactMap { m in m.steps.map { (m.date, $0) } }
                ChartCard(
                    title: "Daily steps",
                    trailing: stepRows.isEmpty ? nil : "\(stepRows.reduce(0) { $0 + $1.1 } / stepRows.count) avg"
                ) {
                    if stepRows.count < 2 {
                        emptyChart("Sync Fitbit to see step trends.")
                    } else {
                        Chart(Array(stepRows.enumerated()), id: \.offset) { idx, row in
                            BarMark(x: .value("Day", idx), y: .value("Steps", row.1))
                                .foregroundStyle(row.1 >= 10_000 ? CoachTheme.volt : CoachTheme.restCyan.opacity(0.75))
                                .cornerRadius(4)
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis { darkYAxis }
                        .frame(height: 150)
                    }
                }

                // 4. Workout Volume + Strength Progression
                ChartCard(title: "Session volume (kg)") {
                    if filteredWorkouts.count < 2 {
                        emptyChart("Log at least 2 workouts to see volume trends.")
                    } else {
                        Chart(Array(filteredWorkouts.enumerated()), id: \.offset) { idx, w in
                            BarMark(x: .value("Session", idx), y: .value("Volume", w.totalVolumeKg))
                                .foregroundStyle(CoachTheme.volt)
                                .cornerRadius(4)
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis { darkYAxis }
                        .frame(height: 155)
                    }
                }

                if !vm.exerciseNames.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Exercise progression")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(CoachTheme.ink)
                            Spacer()
                            Picker("Exercise", selection: $selectedExercise) {
                                ForEach(vm.exerciseNames, id: \.self) { name in
                                    Text(name).tag(name)
                                }
                            }
                            .tint(CoachTheme.volt)
                        }

                        let e1rmPoints = exerciseRows.compactMap { r in r.est1rmKg.map { (r.date, $0) } }
                        if e1rmPoints.count < 2 {
                            emptyChart("Log at least 2 sessions for this lift.")
                        } else {
                            Chart(Array(e1rmPoints.enumerated()), id: \.offset) { idx, pt in
                                LineMark(x: .value("Session", idx), y: .value("Est 1RM", pt.1))
                                    .foregroundStyle(CoachTheme.restCyan)
                                    .lineStyle(StrokeStyle(lineWidth: 2.2))
                                PointMark(x: .value("Session", idx), y: .value("Est 1RM", pt.1))
                                    .foregroundStyle(CoachTheme.volt)
                            }
                            .chartXAxis(.hidden)
                            .chartYAxis { darkYAxis }
                            .frame(height: 160)
                        }
                    }
                    .padding(16)
                    .background(CoachTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                            .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
                }

                // 5. Body Measurements
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Body measurements")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                        Spacer()
                        Button("+ Log") { showLogMeasurement = true }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CoachTheme.volt)
                            .disabled(!vm.isOnline)
                    }

                    if weightRows.count >= 2 {
                        Chart(Array(weightRows.enumerated()), id: \.offset) { idx, row in
                            LineMark(x: .value("Day", idx), y: .value("kg", row.kg))
                                .foregroundStyle(CoachTheme.volt)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis { darkYAxis }
                        .frame(height: 130)
                    } else {
                        Text("Latest weight: \(vm.userProfile?.weightKg.map { String(format: "%.1f kg", $0) } ?? "—")")
                            .font(.system(size: 14).monospacedDigit())
                            .foregroundStyle(CoachTheme.inkMuted)
                    }
                }
                .padding(16)
                .background(CoachTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))

                // 6. Recent Runs
                if !vm.runs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recent runs")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                        ForEach(Array(vm.runs.reversed().prefix(5))) { r in
                            HStack {
                                Text("\(String(format: "%.2f", r.distanceKm)) km")
                                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(CoachTheme.ink)
                                Spacer()
                                Text("\(String(format: "%.0f", r.durationMin))m · \(String(format: "%.2f", r.paceMinPerKm))/km")
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(CoachTheme.restCyan)
                                Text(r.date)
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(CoachTheme.inkSubtle)
                            }
                            .padding(12)
                            .background(CoachTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                // 7. Recent Synced Workouts
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recent workouts")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(CoachTheme.ink)
                    if vm.workouts.isEmpty {
                        emptyChart("No workouts logged yet.")
                    } else {
                        ForEach(Array(vm.workouts.reversed().prefix(15))) { w in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(w.sessionName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(CoachTheme.ink)
                                    Spacer()
                                    Text(w.date)
                                        .font(.system(size: 12).monospacedDigit())
                                        .foregroundStyle(CoachTheme.inkSubtle)
                                }
                                HStack(spacing: 12) {
                                    Text("\(w.totalSetsCount) sets")
                                    if w.totalVolumeKg > 0 { Text("\(Int(w.totalVolumeKg)) kg") }
                                    if let rir = w.averageRir { Text("RIR \(String(format: "%.1f", rir))") }
                                    if let d = w.durationMin { Text("\(d) min") }
                                }
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                            }
                            .padding(14)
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
        .navigationTitle("Trends")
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
        .onAppear {
            if selectedExercise.isEmpty, let first = vm.exerciseNames.first {
                selectedExercise = first
            }
        }
        .onChange(of: selectedExercise) { _, name in
            Task { exerciseRows = await vm.fetchExerciseHistoryRows(name: name, days: windowDays) }
        }
        .onChange(of: windowDays) { _, days in
            if !selectedExercise.isEmpty {
                Task { exerciseRows = await vm.fetchExerciseHistoryRows(name: selectedExercise, days: days) }
            }
        }
        .sheet(isPresented: $showLogMeasurement) {
            LogMeasurementSheet()
        }
    }

    private var darkYAxis: some AxisContent {
        AxisMarks(position: .leading) {
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(Color.white.opacity(0.06))
            AxisValueLabel()
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(CoachTheme.inkSubtle)
        }
    }

    private func emptyChart(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(CoachTheme.inkSubtle)
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)
    }
}

private struct ChartCard<Content: View>: View {
    let title: String
    var trailing: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(CoachTheme.ink)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(CoachTheme.inkMuted)
                }
            }
            content()
        }
        .padding(16)
        .background(CoachTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                .strokeBorder(CoachTheme.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
    }
}

private struct LogMeasurementSheet: View {
    @Environment(WorkoutViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss

    @State private var weight = ""
    @State private var bodyFat = ""
    @State private var waist = ""
    @State private var notes = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(RestParser.todayISO()) {
                    TextField("Weight (kg)", text: $weight).keyboardType(.decimalPad)
                    TextField("Body fat (%)", text: $bodyFat).keyboardType(.decimalPad)
                    TextField("Waist (cm)", text: $waist).keyboardType(.decimalPad)
                    TextField("Notes (optional)", text: $notes)
                }
                .listRowBackground(CoachTheme.surface)

                if let error {
                    Section { Text(error).foregroundStyle(CoachTheme.alertCoral) }
                        .listRowBackground(CoachTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CoachTheme.canvas)
            .navigationTitle("Log Measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(busy || (weight.isEmpty && bodyFat.isEmpty && waist.isEmpty))
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await vm.saveMeasurement(
                date: RestParser.todayISO(),
                weightKg: RestParser.parseDecimalValue(weight),
                bodyFatPct: RestParser.parseDecimalValue(bodyFat),
                waistCm: RestParser.parseDecimalValue(waist),
                notes: notes.isEmpty ? nil : notes
            )
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
