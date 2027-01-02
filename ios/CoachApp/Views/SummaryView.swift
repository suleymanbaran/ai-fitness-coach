import CoachCore
import SwiftUI

struct SummaryView: View {
    @Environment(WorkoutViewModel.self) private var vm
    let draft: ActiveWorkoutDraft
    @State private var notes: String = ""
    @State private var showDiscardAlert = false

    private var durationMinutes: Int {
        max(1, Int(Date().timeIntervalSince(draft.startedAt) / 60.0))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceXL) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.sessionName)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(CoachTheme.ink)
                    Text("\(durationMinutes) min  \(draft.date)")
                        .font(.system(size: 14).monospacedDigit())
                        .foregroundStyle(CoachTheme.inkMuted)
                }

                HStack(spacing: CoachTheme.spaceMD) {
                    MetricBox(label: "Sets", value: "\(draft.doneSetsCount)/\(draft.totalSetsCount)")
                    MetricBox(label: "Volume", value: "\(Int(draft.totalVolumeKg)) kg")
                    MetricBox(label: "Avg RIR", value: draft.averageRir.map { String(format: "%.1f", $0) } ?? "—")
                }

                VStack(alignment: .leading, spacing: CoachTheme.spaceSM) {
                    ForEach(Array(draft.exercises.enumerated()), id: \.offset) { _, ex in
                        let doneSets = ex.sets.filter(\.done)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(ex.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(ex.skipped ? CoachTheme.inkSubtle : CoachTheme.ink)
                                    .strikethrough(ex.skipped)
                                if ex.substitutedFrom != nil {
                                    StatusChip(text: "ALT", tint: CoachTheme.queueAmber)
                                }
                                Spacer()
                                if ex.skipped && doneSets.isEmpty {
                                    Text("Skipped")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(CoachTheme.inkSubtle)
                                } else {
                                    Text("\(doneSets.count) sets")
                                        .font(.system(size: 13).monospacedDigit())
                                        .foregroundStyle(CoachTheme.inkMuted)
                                }
                            }
                            if !doneSets.isEmpty {
                                Text(
                                    doneSets.map { s in
                                        let w = s.weightKg.isEmpty ? "0" : s.weightKg
                                        let r = s.reps.isEmpty ? "?" : s.reps
                                        let rir = s.rir.isEmpty ? "" : " RIR \(s.rir)"
                                        return "\(w)×\(r)\(rir)"
                                    }.joined(separator: "  ")
                                )
                                .font(.system(size: 13).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                            }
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

                VStack(alignment: .leading, spacing: 6) {
                    Text("Notes")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CoachTheme.inkMuted)
                    TextField("Felt strong, left shoulder tight...", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(14)
                        .foregroundStyle(CoachTheme.ink)
                        .background(CoachTheme.well)
                        .overlay(
                            RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                                .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                        .onChange(of: notes) { _, value in vm.updateNotes(value) }
                }

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CoachTheme.alertCoral)
                }

                VStack(spacing: CoachTheme.spaceSM) {
                    CoachPrimaryButton(
                        title: vm.isSaving ? "Saving..." : (vm.isOnline ? "Save Workout" : "Save Offline"),
                        systemImage: vm.isOnline ? "checkmark.circle.fill" : "internaldrive.fill",
                        disabled: vm.isSaving
                    ) {
                        Task { await vm.saveWorkout() }
                    }

                    HStack(spacing: CoachTheme.spaceSM) {
                        Button {
                            vm.backToDeck()
                        } label: {
                            Text("Back to Deck")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CoachTheme.ink)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(CoachTheme.well)
                                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                        }
                        .buttonStyle(InstrumentPressStyle())

                        Button {
                            showDiscardAlert = true
                        } label: {
                            Text("Discard")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CoachTheme.alertCoral)
                                .frame(minWidth: 96, minHeight: 46)
                                .background(CoachTheme.alertCoral.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                        }
                        .buttonStyle(InstrumentPressStyle())
                    }
                }
            }
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.vertical, CoachTheme.spaceLG)
        }
        .background(CoachTheme.canvas.ignoresSafeArea())
        .onAppear { notes = draft.notes }
        .alert("Discard workout?", isPresented: $showDiscardAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Discard", role: .destructive) { vm.discardWorkout() }
        } message: {
            Text("This session will be deleted without saving.")
        }
    }
}

private struct MetricBox: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CoachTheme.inkMuted)
            Text(value)
                .font(.system(size: 18, weight: .bold).monospacedDigit())
                .foregroundStyle(CoachTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
