import CoachCore
import SwiftUI

struct ActiveDeckView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let draft: ActiveWorkoutDraft

    @State private var dragX: CGFloat = 0
    @State private var crossedThreshold = false
    @State private var exitDirection: CGFloat = 0
    @State private var showSwapSheet = false
    @State private var showReorderSheet = false
    @State private var showSkipSheet = false
    @State private var editingSetIdx: Int? = nil
    @State private var showDiscardAlert = false

    private let distanceThreshold: CGFloat = 92
    private let velocityThreshold: CGFloat = 160

    private var currentEx: ActiveExercise? { draft.currentExercise }
    private var currentSet: ActiveSet? { draft.currentSet }

    private var upcomingRef: SetPointer? {
        draft.phase == .resting
            ? (draft.nextTarget ?? WorkoutEngine.findNextOpenSet(in: draft.exercises, fromEx: draft.exerciseIdx, fromSet: draft.setIdx))
            : WorkoutEngine.findNextOpenSet(in: draft.exercises, fromEx: draft.exerciseIdx, fromSet: draft.setIdx)
    }

    private var upcomingEx: ActiveExercise? {
        guard let ref = upcomingRef, draft.exercises.indices.contains(ref.exerciseIdx) else { return nil }
        return draft.exercises[ref.exerciseIdx]
    }

    private var upcomingIsNewExercise: Bool {
        guard let ref = upcomingRef else { return false }
        let baseIdx = draft.phase == .resting ? (draft.completedSetRef?.exerciseIdx ?? draft.exerciseIdx) : draft.exerciseIdx
        return ref.exerciseIdx != baseIdx
    }

    private var swipeProgress: CGFloat {
        min(1, abs(dragX) / 140)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = timeline.date
            VStack(spacing: CoachTheme.spaceMD) {
                // Compact top HUD
                topHUD(now: now)
                    .padding(.horizontal, CoachTheme.spaceLG)

                // Segmented per-exercise progress bar (tappable)
                segmentedProgressBar
                    .padding(.horizontal, CoachTheme.spaceLG)

                // Horizontal Card Stack Stage (Hero + Right Peek Card)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: CoachTheme.spaceMD) {
                        cardStage(now: now)
                            .padding(.top, 2)

                        // Bottom exercise pills & completed sets rail
                        bottomDeckRail
                            .padding(.horizontal, CoachTheme.spaceLG)
                            .padding(.bottom, CoachTheme.spaceXL)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(.top, CoachTheme.spaceSM)
            .background(CoachTheme.canvas.ignoresSafeArea())
            .onChange(of: now) { _, tick in
                vm.checkForegroundRestChime(now: tick)
            }
        }
        .sheet(isPresented: $showSwapSheet) {
            if let ex = currentEx {
                SwapExerciseSheet(exercise: ex, knownNames: vm.exerciseNames) { newName, note in
                    vm.swapCurrentExercise(newName: newName, note: note)
                }
            }
        }
        .sheet(isPresented: $showReorderSheet) {
            ReorderSheet(draft: draft)
        }
        .sheet(isPresented: $showSkipSheet) {
            if let ex = currentEx {
                SkipExerciseSheet(exerciseName: ex.name) { reason in
                    commitWithExit(direction: 1) { vm.skipCurrentExercise(reason: reason) }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { editingSetIdx != nil },
            set: { if !$0 { editingSetIdx = nil } }
        )) {
            if let idx = editingSetIdx, let ex = currentEx, ex.sets.indices.contains(idx) {
                EditSetSheet(setNumber: idx + 1, set: ex.sets[idx]) { w, r, rir in
                    vm.patchSet(exerciseIdx: draft.exerciseIdx, setIdx: idx, weightKg: w, reps: r, rir: rir)
                    editingSetIdx = nil
                }
            }
        }
        .alert("Antrenmanı sil?", isPresented: $showDiscardAlert) {
            Button("Vazgeç", role: .cancel) {}
            Button("Sil", role: .destructive) { vm.discardWorkout() }
        } message: {
            Text("Bu oturum kaydedilmeden silinecek.")
        }
    }

    // MARK: - Top HUD

    private func topHUD(now: Date) -> some View {
        let elapsed = max(0, Int(now.timeIntervalSince(draft.startedAt)))
        return HStack(spacing: 10) {
            Circle()
                .fill(draft.phase == .resting ? CoachTheme.restCyan : CoachTheme.volt)
                .frame(width: 8, height: 8)
            Text(draft.sessionName)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(CoachTheme.ink)
                .lineLimit(1)

            Spacer()

            Text(RestParser.formatClock(elapsed))
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(CoachTheme.inkMuted)

            Button {
                vm.toggleKeepAwake()
            } label: {
                Image(systemName: vm.keepScreenAwake ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(vm.keepScreenAwake ? CoachTheme.volt : CoachTheme.inkSubtle)
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel(vm.keepScreenAwake ? "Ekran açık tutmayı kapat" : "Ekranı açık tut")

            Button {
                vm.toggleMute()
            } label: {
                Image(systemName: vm.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(vm.muted ? CoachTheme.inkSubtle : CoachTheme.inkMuted)
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel(vm.muted ? "Sesi aç" : "Sesi kapat")

            Button {
                vm.goToSummary()
            } label: {
                Text("Bitir")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(CoachTheme.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(CoachTheme.well)
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous)
                            .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous))
            }
            .buttonStyle(InstrumentPressStyle())
        }
    }

    // MARK: - Segmented Per-Exercise Progress Bar

    private var segmentedProgressBar: some View {
        HStack(spacing: 5) {
            ForEach(Array(draft.exercises.enumerated()), id: \.offset) { idx, ex in
                let total = max(1, ex.sets.count)
                let done = ex.sets.filter(\.done).count
                let fraction = ex.skipped ? 1.0 : Double(done) / Double(total)
                let isActive = idx == draft.exerciseIdx

                Button {
                    vm.selectExercise(at: idx)
                } label: {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(ex.skipped ? CoachTheme.alertCoral.opacity(0.18) : Color.white.opacity(0.09))
                            Capsule()
                                .fill(ex.skipped ? CoachTheme.alertCoral.opacity(0.35) : CoachTheme.volt)
                                .frame(width: geo.size.width * fraction)
                        }
                    }
                    .frame(height: isActive ? 7 : 5)
                    .overlay {
                        if isActive && !ex.skipped {
                            Capsule().strokeBorder(CoachTheme.volt.opacity(0.55), lineWidth: 1)
                        }
                    }
                    .frame(minHeight: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(ex.name), \(done)/\(total) set")
            }
        }
    }

    // MARK: - Card Stage (Hero + Right Peek)

    private func cardStage(now: Date) -> some View {
        GeometryReader { geo in
            let heroWidth = min(geo.size.width * 0.84, 420)
            let peekWidth = max(120, geo.size.width * 0.56)
            let stageLeading: CGFloat = 16

            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .top) {
                    if draft.phase == .resting {
                        RestCardView(draft: draft, now: now) {
                            commitWithExit(direction: -1, triggeredByButton: true) { vm.finishRestAndAdvance() }
                        }
                    } else if let ex = currentEx, let currentSet = currentSet {
                        liftingHeroCard(ex: ex, currentSet: currentSet)
                    }

                    // Swipe status stamps
                    if dragX < -36 {
                        StatusChip(
                            text: draft.phase == .resting ? "SONRAKİ SET" : "SET BİTTİ",
                            tint: CoachTheme.volt
                        )
                        .opacity(Double(min(1, (abs(dragX) - 36) / 60)))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(18)
                        .allowsHitTesting(false)
                    } else if dragX > 36 && draft.phase == .lifting {
                        StatusChip(text: "SETİ GEÇ", tint: CoachTheme.alertCoral)
                            .opacity(Double(min(1, (abs(dragX) - 36) / 60)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: heroWidth)
                .offset(x: dragX + exitDirection * (geo.size.width + 60))
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(dragX) * 0.025))
                .opacity(exitDirection == 0 ? 1 : 0)
                .gesture(swipeGesture)

                // Right Peeking Next Card (linked to drag progress)
                peekCard
                    .frame(width: peekWidth)
                    .scaleEffect(0.92 + (0.08 * swipeProgress), anchor: .leading)
                    .rotationEffect(.degrees(Double(1.8 * (1 - swipeProgress))), anchor: .leading)
                    .opacity(0.68 + Double(0.32 * swipeProgress))
                    .onTapGesture {
                        if draft.phase == .resting {
                            commitWithExit(direction: -1, triggeredByButton: true) { vm.finishRestAndAdvance() }
                        } else {
                            commitWithExit(direction: -1, triggeredByButton: true) { vm.completeCurrentSet() }
                        }
                    }
            }
            .padding(.leading, stageLeading)
        }
        .frame(height: draft.phase == .resting ? 445 : 535)
        .clipped()
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .local)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let raw = value.translation.width
                // Gently rubber-band right swipe during resting since skip doesn't apply.
                let effective = (draft.phase == .resting && raw > 0) ? raw * 0.2 : raw
                dragX = effective

                let over = abs(effective) >= distanceThreshold
                if over != crossedThreshold {
                    crossedThreshold = over
                    if over { CoachHaptics.impact(.light) }
                }
            }
            .onEnded { value in
                let dx = dragX
                let predicted = value.predictedEndTranslation.width
                crossedThreshold = false

                let commitLeft = dx <= -distanceThreshold || predicted <= -velocityThreshold
                let commitRight = draft.phase == .lifting && (dx >= distanceThreshold || predicted >= velocityThreshold)

                if commitLeft {
                    commitWithExit(direction: -1) {
                        if draft.phase == .resting { vm.finishRestAndAdvance() }
                        else { vm.completeCurrentSet() }
                    }
                } else if commitRight {
                    commitWithExit(direction: 1) { vm.skipCurrentSet() }
                } else {
                    withAnimation(reduceMotion ? .none : .spring(duration: 0.34, bounce: 0.18)) {
                        dragX = 0
                    }
                }
            }
    }

    private func commitWithExit(direction: CGFloat, triggeredByButton: Bool = false, action: @escaping () -> Void) {
        if reduceMotion {
            dragX = 0
            exitDirection = 0
            action()
            return
        }
        let anim: Animation = triggeredByButton
            ? .spring(duration: 0.24, bounce: 0)
            : .easeOut(duration: 0.19)
        withAnimation(anim) {
            exitDirection = direction
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            action()
            dragX = 0
            exitDirection = 0
        }
    }

    // MARK: - Active Set Hero Card

    private func liftingHeroCard(ex: ActiveExercise, currentSet: ActiveSet) -> some View {
        let snap = vm.histories[ex.name.lowercased()]
        let prevSet = snap.flatMap { s in s.lastSets.indices.contains(draft.setIdx) ? s.lastSets[draft.setIdx] : s.lastSets.last }
        let hasMoreOpen = upcomingRef != nil

        return VStack(alignment: .leading, spacing: 14) {
            // Header
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    StatusChip(text: "Set \(draft.setIdx + 1) / \(ex.sets.count)", tint: CoachTheme.volt)
                    if ex.substitutedFrom != nil {
                        Button {
                            vm.revertSwap()
                        } label: {
                            StatusChip(text: "ALT (geri al)", tint: CoachTheme.queueAmber)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Text("Hedef \(ex.targetReps)")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(CoachTheme.inkMuted)
                }

                Text(ex.name)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(CoachTheme.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let prevSet {
                    let w = prevSet.weightKg.map(RestParser.formatWeight) ?? "—"
                    let r = prevSet.reps.map(String.init) ?? "?"
                    let rir = prevSet.rir.map { " RIR \($0)" } ?? ""
                    let pr = snap?.prWeight.map { "  PR \(RestParser.formatWeight($0)) kg" } ?? ""
                    Text("Son: \(w) kg × \(r)\(rir)\(pr)")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(CoachTheme.inkMuted)
                }
            }

            // Quick gym-floor flexibility row
            HStack(spacing: 8) {
                MiniActionButton(title: "Alternatif", icon: "arrow.left.arrow.right") {
                    showSwapSheet = true
                }
                MiniActionButton(title: "Sona Al", icon: "clock.arrow.circlepath") {
                    vm.moveCurrentExerciseLater()
                }
                MiniActionButton(title: "Geç", icon: "forward.end", tint: CoachTheme.alertCoral) {
                    showSkipSheet = true
                }
            }

            // Weight stepper (spacious full width)
            VStack(alignment: .leading, spacing: 6) {
                Text("Ağırlık (kg)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CoachTheme.inkMuted)
                HStack(spacing: 8) {
                    StepperSquareButton(label: "-2.5") { vm.stepWeight(-2.5) }
                    TextField("0", text: Binding(
                        get: { currentSet.weightKg },
                        set: { vm.patchCurrentSet(weightKg: $0) }
                    ))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 28, weight: .bold).monospacedDigit())
                    .foregroundStyle(CoachTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(CoachTheme.well)
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                            .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                    StepperSquareButton(label: "+2.5") { vm.stepWeight(2.5) }
                }
            }

            // Reps stepper
            VStack(alignment: .leading, spacing: 6) {
                Text("Tekrar")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CoachTheme.inkMuted)
                HStack(spacing: 8) {
                    StepperSquareButton(label: "-1") { vm.stepReps(-1) }
                    TextField("0", text: Binding(
                        get: { currentSet.reps },
                        set: { vm.patchCurrentSet(reps: $0) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 28, weight: .bold).monospacedDigit())
                    .foregroundStyle(CoachTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(CoachTheme.well)
                    .overlay(
                        RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                            .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                    StepperSquareButton(label: "+1") { vm.stepReps(1) }
                }
            }

            // RIR selector (0..5+)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("RIR")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CoachTheme.inkMuted)
                    Spacer()
                    if let rirVal = Int(currentSet.rir) {
                        Text("RPE \(max(1, 10 - rirVal))")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(CoachTheme.inkSubtle)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(0...5, id: \.self) { val in
                        let selected = currentSet.rir == String(val)
                        Button {
                            vm.patchCurrentSet(rir: selected ? "" : String(val))
                            CoachHaptics.selection()
                        } label: {
                            Text(val == 5 ? "5+" : "\(val)")
                                .font(.system(size: 15, weight: .bold).monospacedDigit())
                                .foregroundStyle(rirTextColor(val: val, selected: selected))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(rirBackground(val: val, selected: selected))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(selected ? Color.clear : CoachTheme.hairline, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(InstrumentPressStyle(scale: 0.94))
                    }
                }
            }

            // Program-default Rest stepper
            if hasMoreOpen {
                HStack {
                    Label("Dinlenme", systemImage: "timer")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CoachTheme.inkMuted)
                    Spacer()
                    Button { vm.stepDefaultRest(-15) } label: {
                        Text("-15")
                            .font(.system(size: 13, weight: .bold).monospacedDigit())
                            .foregroundStyle(CoachTheme.ink)
                            .frame(width: 48, height: 38)
                            .background(CoachTheme.well)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(InstrumentPressStyle())

                    Button { vm.resetDefaultRestToProgram() } label: {
                        Text(RestParser.formatRestBrief(ex.defaultRestSec))
                            .font(.system(size: 15, weight: .bold).monospacedDigit())
                            .foregroundStyle(CoachTheme.restCyan)
                            .frame(minWidth: 58, minHeight: 38)
                    }
                    .buttonStyle(.plain)

                    Button { vm.stepDefaultRest(15) } label: {
                        Text("+15")
                            .font(.system(size: 13, weight: .bold).monospacedDigit())
                            .foregroundStyle(CoachTheme.ink)
                            .frame(width: 48, height: 38)
                            .background(CoachTheme.well)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(InstrumentPressStyle())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(CoachTheme.canvas.opacity(0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
            }

            // Primary CTA
            CoachPrimaryButton(
                title: hasMoreOpen ? "Seti Bitir (\(RestParser.formatRestBrief(ex.defaultRestSec)))" : "Son Seti Bitir",
                systemImage: hasMoreOpen ? "chevron.right" : "checkmark.circle.fill"
            ) {
                commitWithExit(direction: -1, triggeredByButton: true) { vm.completeCurrentSet() }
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

    private func rirBackground(val: Int, selected: Bool) -> Color {
        guard selected else { return CoachTheme.well }
        if val == 0 { return CoachTheme.alertCoral }
        if val <= 2 { return CoachTheme.volt }
        if val <= 4 { return CoachTheme.restCyan }
        return Color.white.opacity(0.22)
    }

    private func rirTextColor(val: Int, selected: Bool) -> Color {
        guard selected else { return CoachTheme.inkMuted }
        return CoachTheme.onVolt
    }

    // MARK: - Right Peek Card

    private var peekCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let ref = upcomingRef, let next = upcomingEx {
                StatusChip(
                    text: upcomingIsNewExercise ? "Sıradaki hareket" : "Sıradaki set",
                    tint: upcomingIsNewExercise ? CoachTheme.volt : CoachTheme.restCyan
                )
                Text(next.name)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(CoachTheme.ink)
                    .lineLimit(3)
                Text("Set \(ref.setIdx + 1) / \(next.sets.count)")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(CoachTheme.inkMuted)
                if next.sets.indices.contains(ref.setIdx) && !next.sets[ref.setIdx].weightKg.isEmpty {
                    Text("\(next.sets[ref.setIdx].weightKg) kg × \(next.sets[ref.setIdx].reps)")
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(CoachTheme.ink)
                }
            } else {
                StatusChip(text: "Son adım", tint: CoachTheme.volt)
                Text("Özet")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(CoachTheme.ink)
                Text("Kaydetmeye geç")
                    .font(.system(size: 13))
                    .foregroundStyle(CoachTheme.inkMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 240, alignment: .leading)
        .background(CoachTheme.surface.opacity(0.92))
        .overlay(
            RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                .strokeBorder(CoachTheme.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
    }

    // MARK: - Bottom Deck Rail

    private var bottomDeckRail: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(draft.exercises.enumerated()), id: \.offset) { idx, ex in
                        let done = ex.sets.filter(\.done).count
                        let active = idx == draft.exerciseIdx
                        Button {
                            vm.selectExercise(at: idx)
                        } label: {
                            HStack(spacing: 5) {
                                Text(ex.name)
                                    .lineLimit(1)
                                    .strikethrough(ex.skipped)
                                Text(ex.skipped ? "geç" : "\(done)/\(ex.sets.count)")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .opacity(0.8)
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ex.skipped ? CoachTheme.inkSubtle : (active ? CoachTheme.volt : CoachTheme.inkMuted))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(active ? CoachTheme.volt.opacity(0.14) : CoachTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous)
                                    .strokeBorder(active ? CoachTheme.volt.opacity(0.45) : CoachTheme.hairline, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        showReorderSheet = true
                    } label: {
                        Label("Sırala", systemImage: "list.number")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.inkMuted)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(CoachTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous)
                                    .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let ex = currentEx {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(ex.sets.enumerated()), id: \.offset) { idx, s in
                                if s.done || s.skipped {
                                    Button {
                                        editingSetIdx = idx
                                    } label: {
                                        Text(s.skipped ? "S\(idx + 1) geç" : "S\(idx + 1): \(s.weightKg.isEmpty ? "0" : s.weightKg)×\(s.reps)")
                                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                                            .foregroundStyle(s.skipped ? CoachTheme.inkSubtle : CoachTheme.inkMuted)
                                            .padding(.horizontal, 10)
                                            .frame(minHeight: 32)
                                            .background(CoachTheme.well)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    Button {
                        vm.addExtraSet()
                    } label: {
                        Text("+ Set")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CoachTheme.volt)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(CoachTheme.volt.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    Button {
                        showDiscardAlert = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundStyle(CoachTheme.inkSubtle)
                            .frame(width: 34, height: 32)
                    }
                }
            }
        }
    }
}

private struct StepperSquareButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: .bold).monospacedDigit())
                .foregroundStyle(CoachTheme.ink)
                .frame(width: 54, height: 50)
                .background(CoachTheme.well)
                .overlay(
                    RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
        }
        .buttonStyle(InstrumentPressStyle(scale: 0.94))
    }
}

private struct MiniActionButton: View {
    let title: String
    let icon: String
    var tint: Color = CoachTheme.inkMuted
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(CoachTheme.well)
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(CoachTheme.hairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(InstrumentPressStyle(scale: 0.96))
    }
}

// MARK: - Supporting Sheets

private struct SwapExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: ActiveExercise
    let knownNames: [String]
    let onSwap: (String, String) -> Void

    @State private var customName = ""
    @State private var note = ""

    private var suggestions: [String] {
        WorkoutEngine.suggestAlternatives(for: exercise.substitutedFrom ?? exercise.name)
            .filter { $0.lowercased() != exercise.name.lowercased() }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !suggestions.isEmpty {
                    Section("Önerilen alternatifler") {
                        ForEach(suggestions, id: \.self) { alt in
                            Button(alt) {
                                onSwap(alt, note)
                                dismiss()
                            }
                            .foregroundStyle(CoachTheme.ink)
                        }
                    }
                    .listRowBackground(CoachTheme.surface)
                }

                Section("Özel hareket") {
                    TextField("Hareket adı yaz", text: $customName)
                    TextField("Neden (ör. alet dolu)", text: $note)
                    Button("Bugün için kullan") {
                        onSwap(customName, note)
                        dismiss()
                    }
                    .foregroundStyle(CoachTheme.volt)
                    .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .listRowBackground(CoachTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(CoachTheme.canvas)
            .navigationTitle("Alternatif Seç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct ReorderSheet: View {
    @Environment(WorkoutViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    let draft: ActiveWorkoutDraft

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array((vm.draft ?? draft).exercises.enumerated()), id: \.offset) { idx, ex in
                    HStack {
                        Text("\(idx + 1).")
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(CoachTheme.inkSubtle)
                        Text(ex.name)
                            .foregroundStyle(ex.skipped ? CoachTheme.inkSubtle : CoachTheme.ink)
                            .strikethrough(ex.skipped)
                        Spacer()
                        if ex.skipped {
                            Button("Geri al") { vm.restoreSkippedExercise(at: idx) }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CoachTheme.restCyan)
                        } else {
                            Button { vm.reorderExercise(from: idx, direction: -1) } label: {
                                Image(systemName: "chevron.up")
                            }
                            .disabled(idx == 0)
                            Button { vm.reorderExercise(from: idx, direction: 1) } label: {
                                Image(systemName: "chevron.down")
                            }
                            .disabled(idx == (vm.draft ?? draft).exercises.count - 1)
                        }
                    }
                    .listRowBackground(CoachTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CoachTheme.canvas)
            .navigationTitle("Hareket Sırası")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct SkipExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let exerciseName: String
    let onSkip: (String) -> Void

    private let reasons = ["Alet dolu", "Yorgunluk", "Rahatsızlık", "Zaman yetmedi"]

    var body: some View {
        NavigationStack {
            List {
                Section(exerciseName) {
                    ForEach(reasons, id: \.self) { reason in
                        Button(reason) {
                            onSkip(reason)
                            dismiss()
                        }
                        .foregroundStyle(CoachTheme.alertCoral)
                    }
                    Button("Not olmadan geç") {
                        onSkip("")
                        dismiss()
                    }
                    .foregroundStyle(CoachTheme.inkMuted)
                }
                .listRowBackground(CoachTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(CoachTheme.canvas)
            .navigationTitle("Hareketi Geç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct EditSetSheet: View {
    @Environment(\.dismiss) private var dismiss
    let setNumber: Int
    let set: ActiveSet
    let onSave: (String, String, String) -> Void

    @State private var weight = ""
    @State private var reps = ""
    @State private var rir = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Set \(setNumber)") {
                    TextField("Ağırlık (kg)", text: $weight)
                        .keyboardType(.decimalPad)
                    TextField("Tekrar", text: $reps)
                        .keyboardType(.numberPad)
                    TextField("RIR", text: $rir)
                        .keyboardType(.numberPad)
                }
                .listRowBackground(CoachTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(CoachTheme.canvas)
            .navigationTitle("Seti Düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        onSave(weight, reps, rir)
                        dismiss()
                    }
                }
            }
            .onAppear {
                weight = set.weightKg
                reps = set.reps
                rir = set.rir
            }
        }
        .presentationDetents([.height(300)])
    }
}
