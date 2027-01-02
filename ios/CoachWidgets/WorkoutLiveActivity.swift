import ActivityKit
import AppIntents
import CoachCore
import SwiftUI
import WidgetKit

struct WorkoutLiveActivity: Widget {
    private let volt = Color(red: 0.784, green: 0.961, blue: 0.259)     // #C8F542
    private let cyan = Color(red: 0.220, green: 0.741, blue: 0.973)     // #38BDF8
    private let canvas = Color(red: 0.055, green: 0.063, blue: 0.082)   // #0E1015
    private let well = Color(red: 0.118, green: 0.133, blue: 0.169)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(canvas)
                .activitySystemActionForegroundColor(volt)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.phase == "resting" ? "Dinlenme" : context.attributes.sessionName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(context.state.phase == "resting" ? cyan : volt)
                        Text(context.state.phase == "resting" ? context.state.nextExerciseName : context.state.exerciseName)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.phase == "resting", let endAt = context.state.restEndAt {
                        Text(timerInterval: Date()...max(Date(), endAt), countsDown: true)
                            .font(.system(size: 22, weight: .bold).monospacedDigit())
                            .foregroundStyle(cyan)
                            .multilineTextAlignment(.trailing)
                    } else {
                        Text("Set \(context.state.setNumber)/\(context.state.totalSets)")
                            .font(.system(size: 15, weight: .bold).monospacedDigit())
                            .foregroundStyle(volt)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 8) {
                        if context.state.phase == "resting" {
                            Button(intent: AdjustRestIntent(deltaSeconds: 15)) {
                                Text("+15s")
                                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(well)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button(intent: AdvanceWorkoutIntent()) {
                                Text("Sonraki Set")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(volt)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        } else if context.state.phase == "lifting" {
                            Text("\(context.state.weightText) × \(context.state.repsText)")
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.8))
                            Spacer()
                            Button(intent: AdvanceWorkoutIntent()) {
                                Text("Seti Bitir")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 34)
                                    .background(volt)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.phase == "resting" ? "timer" : "dumbbell.fill")
                    .foregroundStyle(context.state.phase == "resting" ? cyan : volt)
            } compactTrailing: {
                if context.state.phase == "resting", let endAt = context.state.restEndAt {
                    Text(timerInterval: Date()...max(Date(), endAt), countsDown: true)
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(cyan)
                        .frame(maxWidth: 44)
                } else {
                    Text("\(context.state.doneSets)/\(context.state.totalWorkoutSets)")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(volt)
                }
            } minimal: {
                Image(systemName: context.state.phase == "resting" ? "timer" : "dumbbell.fill")
                    .foregroundStyle(context.state.phase == "resting" ? cyan : volt)
            }
        }
    }

    @ViewBuilder
    private func lockScreenView(context: ActivityViewContext<WorkoutActivityAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if context.state.phase == "summary" {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(volt)
                    Text("Antrenman tamamlandı — kaydetmek için aç")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                }
            } else if context.state.phase == "resting" {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sıradaki · \(context.state.nextSetLabel)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(cyan)
                        Text(context.state.nextExerciseName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Spacer()
                    if let endAt = context.state.restEndAt {
                        Text(timerInterval: Date()...max(Date(), endAt), countsDown: true)
                            .font(.system(size: 32, weight: .bold).monospacedDigit())
                            .foregroundStyle(cyan)
                            .multilineTextAlignment(.trailing)
                    }
                }

                HStack(spacing: 8) {
                    Button(intent: AdjustRestIntent(deltaSeconds: 15)) {
                        Label("+15 sn", systemImage: "plus")
                            .font(.system(size: 14, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(well)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button(intent: AdvanceWorkoutIntent()) {
                        Label("Sonraki Set", systemImage: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(volt)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(context.attributes.sessionName) · Set \(context.state.setNumber)/\(context.state.totalSets)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(volt)
                        Text(context.state.exerciseName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(context.state.weightText) × \(context.state.repsText)")
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer()
                    Button(intent: AdvanceWorkoutIntent()) {
                        Text("Seti Bitir")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 40)
                            .background(volt)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
    }
}
