import CoachCore
import SwiftUI

struct RestCardView: View {
    @Environment(WorkoutViewModel.self) private var vm
    let draft: ActiveWorkoutDraft
    let now: Date
    let onAdvance: () -> Void

    private var remainingSec: Int {
        guard let endAt = draft.restEndAt else { return 0 }
        return Int(ceil(endAt.timeIntervalSince(now)))
    }

    private var overtime: Bool { remainingSec < 0 }

    private var elapsedSec: Int {
        guard let started = draft.restStartedAt else { return 0 }
        return max(0, Int(floor(now.timeIntervalSince(started))))
    }

    private var progress: CGFloat {
        guard draft.restTargetSec > 0 else { return 0 }
        return CGFloat(max(0, min(1, Double(remainingSec) / Double(draft.restTargetSec))))
    }

    private var ringColor: Color {
        overtime ? CoachTheme.alertCoral : CoachTheme.restCyan
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 6) {
                Image(systemName: overtime ? "bell.badge.fill" : "timer")
                    .font(.system(size: 14, weight: .semibold))
                Text(overtime ? "Süre doldu" : "Dinlenme")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(ringColor)

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: overtime ? 1 : progress)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.45), value: progress)

                VStack(spacing: 4) {
                    Text(overtime ? "+\(RestParser.formatClock(remainingSec))" : RestParser.formatClock(remainingSec))
                        .font(.system(size: 50, weight: .bold).monospacedDigit())
                        .foregroundStyle(overtime ? CoachTheme.alertCoral : CoachTheme.ink)
                    Text("geçen \(RestParser.formatClock(elapsedSec))")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(CoachTheme.inkMuted)
                }
            }
            .frame(width: 210, height: 210)
            .padding(.vertical, 4)

            HStack(spacing: 10) {
                RestDeltaButton(label: "-15s") { vm.adjustRest(-15) }
                RestDeltaButton(label: "+15s") { vm.adjustRest(15) }
                RestDeltaButton(label: "+30s") { vm.adjustRest(30) }
            }

            CoachPrimaryButton(title: "Sonraki Set", systemImage: "chevron.right", action: onAdvance)
        }
        .padding(22)
        .background(CoachTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                .strokeBorder(overtime ? CoachTheme.alertCoral.opacity(0.45) : CoachTheme.hairlineStrong, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
    }
}

private struct RestDeltaButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(CoachTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(CoachTheme.well)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(InstrumentPressStyle(scale: 0.96))
    }
}
