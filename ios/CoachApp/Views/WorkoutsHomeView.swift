import CoachCore
import SwiftUI

struct WorkoutsHomeView: View {
    @Environment(WorkoutViewModel.self) private var vm

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceXL) {
                if let banner = vm.bannerMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(CoachTheme.volt)
                        Text(banner)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.ink)
                        Spacer()
                        Button {
                            vm.bannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CoachTheme.inkMuted)
                        }
                    }
                    .padding(14)
                    .background(CoachTheme.volt.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                            .strokeBorder(CoachTheme.volt.opacity(0.28), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                }

                // Today's planned session
                if let session = vm.todaySession, let spec = LaunchSpec.from(session: session) {
                    VStack(alignment: .leading, spacing: CoachTheme.spaceMD) {
                        HStack {
                            StatusChip(text: "Today", tint: CoachTheme.volt)
                            Spacer()
                            Text("\(spec.exercises.count) exercises")
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                        }

                        Text(spec.sessionName)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(CoachTheme.ink)

                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(spec.exercises.prefix(5).enumerated()), id: \.offset) { _, ex in
                                HStack {
                                    Text(ex.name)
                                        .font(.system(size: 14))
                                        .foregroundStyle(CoachTheme.inkMuted)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(ex.sets)×\(ex.reps)  \(RestParser.formatRestBrief(RestParser.inferRestSec(name: ex.name, explicit: ex.restSec, weightGuidance: ex.weightGuidance)))")
                                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                                        .foregroundStyle(CoachTheme.inkSubtle)
                                }
                            }
                            if spec.exercises.count > 5 {
                                Text("+\(spec.exercises.count - 5) more")
                                    .font(.system(size: 12))
                                    .foregroundStyle(CoachTheme.inkSubtle)
                            }
                        }

                        CoachPrimaryButton(title: "Start Workout", systemImage: "play.fill") {
                            Task { await vm.startWorkout(spec) }
                        }
                        .padding(.top, 4)
                    }
                    .padding(20)
                    .background(CoachTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                            .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
                }

                // Active Program Days
                if !vm.programDays.isEmpty {
                    VStack(alignment: .leading, spacing: CoachTheme.spaceMD) {
                        Text(vm.activeTrainingProgram?.name ?? "Active program")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)

                        ForEach(vm.programDays, id: \.index) { item in
                            if let spec = LaunchSpec.from(programDay: item.day, fallbackName: "Day \(item.index + 1)") {
                                LauncherRow(
                                    title: spec.sessionName,
                                    detail: "\(spec.exercises.count) exercises  \(item.day.focus ?? "")",
                                    accent: CoachTheme.volt
                                ) {
                                    Task { await vm.startWorkout(spec) }
                                }
                            }
                        }
                    }
                }

                // Saved Templates
                VStack(alignment: .leading, spacing: CoachTheme.spaceMD) {
                    Text("Templates")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(CoachTheme.ink)

                    if vm.templates.isEmpty {
                        Text(vm.isOnline
                             ? "No templates yet. Import a PDF on the web dashboard to generate templates."
                             : "No cached templates. Refresh once while online.")
                            .font(.system(size: 14))
                            .foregroundStyle(CoachTheme.inkMuted)
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CoachTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                                    .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                    } else {
                        ForEach(vm.templates) { template in
                            let summary = template.exercises
                                .prefix(3)
                                .map { "\($0.name) \($0.sets)×\($0.reps)" }
                                .joined(separator: ", ")
                            LauncherRow(
                                title: template.name,
                                detail: summary,
                                accent: CoachTheme.restCyan
                            ) {
                                Task { await vm.startWorkout(LaunchSpec.from(template: template)) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.vertical, CoachTheme.spaceMD)
        }
        .background(CoachTheme.canvas.ignoresSafeArea())
        .navigationTitle("Workouts")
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
}

private struct LauncherRow: View {
    let title: String
    let detail: String
    let accent: Color
    let onStart: () -> Void

    var body: some View {
        Button(action: onStart) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(CoachTheme.ink)
                        .lineLimit(1)
                    if !detail.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(CoachTheme.inkMuted)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 40, height: 40)
                    .background(accent.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(16)
            .background(CoachTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(CoachTheme.hairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(InstrumentPressStyle(scale: 0.985))
    }
}
