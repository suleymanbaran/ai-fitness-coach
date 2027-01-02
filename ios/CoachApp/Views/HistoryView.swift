import Charts
import CoachCore
import SwiftUI

struct HistoryView: View {
    @Environment(WorkoutViewModel.self) private var vm

    private var recentChartRows: [(label: String, volume: Double)] {
        vm.workouts.suffix(12).map { w in
            (String(w.date.suffix(5)), w.totalVolumeKg)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceXL) {
                // Pending offline queue
                if !vm.pendingWorkouts.isEmpty {
                    VStack(alignment: .leading, spacing: CoachTheme.spaceMD) {
                        HStack {
                            Text("Eşitleme bekleyenler")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(CoachTheme.ink)
                            Spacer()
                            if vm.isOnline {
                                Button {
                                    Task { await vm.syncPending() }
                                } label: {
                                    Text(vm.isSyncing ? "Gönderiliyor" : "Şimdi Eşitle")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(CoachTheme.volt)
                                }
                            }
                        }

                        ForEach(vm.pendingWorkouts) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.payload.sessionName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(CoachTheme.ink)
                                    StatusChip(text: "Bekliyor", tint: CoachTheme.queueAmber)
                                    Spacer()
                                    Button {
                                        vm.removePending(item.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 14))
                                            .foregroundStyle(CoachTheme.inkSubtle)
                                    }
                                }
                                Text("\(item.payload.date)  \(item.payload.exercises.count) hareket")
                                    .font(.system(size: 13).monospacedDigit())
                                    .foregroundStyle(CoachTheme.inkMuted)
                                if let err = item.lastError {
                                    Text(err)
                                        .font(.system(size: 12))
                                        .foregroundStyle(CoachTheme.alertCoral)
                                }
                            }
                            .padding(14)
                            .background(CoachTheme.queueAmber.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(CoachTheme.queueAmber.opacity(0.32), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

                // Volume trend chart (real data only)
                if recentChartRows.count >= 2 {
                    VStack(alignment: .leading, spacing: CoachTheme.spaceMD) {
                        Text("Oturum hacmi (kg)")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)

                        Chart(Array(recentChartRows.enumerated()), id: \.offset) { idx, row in
                            BarMark(
                                x: .value("Oturum", "\(row.label)-\(idx)"),
                                y: .value("Hacim", row.volume)
                            )
                            .foregroundStyle(CoachTheme.volt)
                            .cornerRadius(6)
                        }
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                                AxisValueLabel {
                                    if let raw = value.as(String.self) {
                                        Text(raw.split(separator: "-").first.map(String.init) ?? raw)
                                            .font(.system(size: 11).monospacedDigit())
                                            .foregroundStyle(CoachTheme.inkSubtle)
                                    }
                                }
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) {
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                    .foregroundStyle(Color.white.opacity(0.07))
                                AxisValueLabel()
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(CoachTheme.inkSubtle)
                            }
                        }
                        .frame(height: 190)
                        .padding(16)
                        .background(CoachTheme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }

                // Recent synced sessions
                VStack(alignment: .leading, spacing: CoachTheme.spaceMD) {
                    Text("Son oturumlar")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(CoachTheme.ink)

                    if vm.workouts.isEmpty {
                        Text("Henüz kaydedilmiş antrenman yok.")
                            .font(.system(size: 14))
                            .foregroundStyle(CoachTheme.inkMuted)
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CoachTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        ForEach(Array(vm.workouts.reversed().prefix(20))) { w in
                            VStack(alignment: .leading, spacing: 6) {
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
                                    Text("\(w.totalSetsCount) set")
                                    if w.totalVolumeKg > 0 {
                                        Text("\(Int(w.totalVolumeKg)) kg")
                                    }
                                    if let rir = w.averageRir {
                                        Text("RIR \(String(format: "%.1f", rir))")
                                    }
                                    if let dur = w.durationMin {
                                        Text("\(dur) dk")
                                    }
                                }
                                .font(.system(size: 13).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CoachTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.vertical, CoachTheme.spaceLG)
        }
        .background(CoachTheme.canvas.ignoresSafeArea())
        .navigationTitle("Geçmiş")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .refreshable {
            await vm.refreshAll()
        }
    }
}
