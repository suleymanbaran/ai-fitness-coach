import CoachCore
import PhotosUI
import SwiftUI

struct NutritionView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @State private var showAddMeal = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoEstimate: PhotoEstimateOut?
    @State private var isAnalyzingPhoto = false
    @State private var photoError: String?

    private let mealOrder = ["breakfast", "lunch", "dinner", "snack"]

    private var dayTotals: (kcal: Int, protein: Double, carbs: Double, fat: Double, fiber: Double) {
        let kcal = Int(vm.mealsForSelectedDate.reduce(0) { $0 + $1.kcal * $1.servings }.rounded())
        let protein = vm.mealsForSelectedDate.reduce(0) { $0 + ($1.proteinG ?? 0) * $1.servings }
        let carbs = vm.mealsForSelectedDate.reduce(0) { $0 + ($1.carbsG ?? 0) * $1.servings }
        let fat = vm.mealsForSelectedDate.reduce(0) { $0 + ($1.fatG ?? 0) * $1.servings }
        let fiber = vm.mealsForSelectedDate.reduce(0) { $0 + ($1.fiberG ?? 0) * $1.servings }
        return (kcal, protein, carbs, fat, fiber)
    }

    private var targets: NutritionTargets { vm.nutritionTargets }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceXL) {
                // Date switcher
                HStack {
                    Button { shiftDate(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                            .frame(width: 44, height: 40)
                            .background(CoachTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    Spacer()
                    VStack(spacing: 1) {
                        Text(vm.selectedMealDate == RestParser.todayISO() ? "Today" : vm.selectedMealDate)
                            .font(.system(size: 16, weight: .bold).monospacedDigit())
                            .foregroundStyle(CoachTheme.ink)
                        if vm.selectedMealDate != RestParser.todayISO() {
                            Text(vm.selectedMealDate)
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkSubtle)
                        }
                    }
                    Spacer()
                    Button { shiftDate(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(vm.selectedMealDate >= RestParser.todayISO() ? CoachTheme.inkSubtle : CoachTheme.ink)
                            .frame(width: 44, height: 40)
                            .background(CoachTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(vm.selectedMealDate >= RestParser.todayISO())
                }

                // Daily summary & macro bars
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .lastTextBaseline) {
                        Text("\(dayTotals.kcal)")
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                            .foregroundStyle(CoachTheme.ink)
                        Text(targets.kcal.map { "/ \($0) kcal" } ?? "kcal")
                            .font(.system(size: 15, weight: .medium).monospacedDigit())
                            .foregroundStyle(CoachTheme.inkMuted)
                    }

                    MacroBar(label: "Protein", current: dayTotals.protein, target: targets.proteinG, tint: CoachTheme.volt)
                    MacroBar(label: "Carbs", current: dayTotals.carbs, target: targets.carbsG, tint: CoachTheme.restCyan)
                    MacroBar(label: "Fat", current: dayTotals.fat, target: targets.fatG, tint: CoachTheme.queueAmber)
                    MacroBar(label: "Fiber", current: dayTotals.fiber, target: targets.fiberG, tint: Color.white.opacity(0.6))
                }
                .padding(18)
                .background(CoachTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))

                // Actions: Add Food + Photo Estimate
                HStack(spacing: 10) {
                    Button {
                        showAddMeal = true
                    } label: {
                        Label("Add Food", systemImage: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(CoachTheme.onVolt)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(CoachTheme.volt)
                            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                    }
                    .buttonStyle(InstrumentPressStyle())
                    .disabled(!vm.isOnline)
                    .opacity(vm.isOnline ? 1 : 0.45)

                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        HStack(spacing: 6) {
                            if isAnalyzingPhoto {
                                ProgressView().tint(CoachTheme.ink)
                            } else {
                                Image(systemName: "camera.fill")
                            }
                            Text(isAnalyzingPhoto ? "Scanning" : "Photo")
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(CoachTheme.ink)
                        .frame(minWidth: 118, minHeight: 48)
                        .background(CoachTheme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                                .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                    }
                    .disabled(!vm.isOnline || isAnalyzingPhoto)
                    .opacity(vm.isOnline ? 1 : 0.45)
                }

                if let photoError {
                    Text(photoError)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CoachTheme.alertCoral)
                }

                // Meal templates strip
                if !vm.mealTemplates.isEmpty {
                    VStack(alignment: .leading, spacing: CoachTheme.spaceSM) {
                        Text("Quick log")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(CoachTheme.ink)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(vm.mealTemplates) { tpl in
                                    Button {
                                        Task {
                                            try? await vm.logMealTemplate(tpl, date: vm.selectedMealDate)
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tpl.name)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(CoachTheme.ink)
                                            Text("\(Int(tpl.totalKcal.rounded())) kcal")
                                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                                .foregroundStyle(CoachTheme.inkMuted)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(CoachTheme.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(InstrumentPressStyle(scale: 0.96))
                                    .disabled(!vm.isOnline)
                                }
                            }
                        }
                    }
                }

                // Meals grouped by slot
                if vm.mealsForSelectedDate.isEmpty {
                    Text(vm.isOnline
                         ? "No meals logged for this day yet."
                         : "Offline — showing cached meals only.")
                        .font(.system(size: 14))
                        .foregroundStyle(CoachTheme.inkMuted)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(CoachTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    ForEach(mealOrder, id: \.self) { slot in
                        let items = vm.mealsForSelectedDate.filter { $0.meal.lowercased() == slot }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(slot.capitalized)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(CoachTheme.ink)
                                    Spacer()
                                    Text("\(Int(items.reduce(0) { $0 + $1.kcal * $1.servings }.rounded())) kcal")
                                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(CoachTheme.inkMuted)
                                }

                                ForEach(items) { meal in
                                    HStack(alignment: .top, spacing: 10) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(meal.description)
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(CoachTheme.ink)
                                            HStack(spacing: 8) {
                                                Text("\(Int((meal.kcal * meal.servings).rounded())) kcal")
                                                    .foregroundStyle(CoachTheme.ink)
                                                if let p = meal.proteinG { Text("P \(Int((p * meal.servings).rounded()))g") }
                                                if let c = meal.carbsG { Text("C \(Int((c * meal.servings).rounded()))g") }
                                                if let f = meal.fatG { Text("F \(Int((f * meal.servings).rounded()))g") }
                                            }
                                            .font(.system(size: 12).monospacedDigit())
                                            .foregroundStyle(CoachTheme.inkMuted)
                                        }
                                        Spacer()
                                        StatusChip(text: meal.source, tint: meal.source == "web" ? CoachTheme.restCyan : CoachTheme.inkSubtle)
                                        Button {
                                            Task { await vm.deleteMeal(meal.id) }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14))
                                                .foregroundStyle(CoachTheme.inkSubtle)
                                                .frame(width: 30, height: 30)
                                        }
                                        .disabled(!vm.isOnline)
                                    }
                                    .padding(14)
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
                }
            }
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.vertical, CoachTheme.spaceMD)
        }
        .background(CoachTheme.canvas.ignoresSafeArea())
        .navigationTitle("Nutrition")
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
            await vm.loadMeals(for: vm.selectedMealDate)
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await analyzePhoto(item) }
        }
        .sheet(isPresented: $showAddMeal) {
            AddMealSheet(date: vm.selectedMealDate)
        }
        .sheet(item: Binding(
            get: { photoEstimate.map { PhotoSheetWrapper(estimate: $0) } },
            set: { if $0 == nil { photoEstimate = nil } }
        )) { wrapper in
            PhotoConfirmSheet(date: vm.selectedMealDate, estimate: wrapper.estimate)
        }
    }

    private func shiftDate(_ deltaDays: Int) {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        guard let current = fmt.date(from: vm.selectedMealDate),
              let next = Calendar.current.date(byAdding: .day, value: deltaDays, to: current) else { return }
        let nextISO = fmt.string(from: next)
        Task { await vm.loadMeals(for: nextISO) }
    }

    private func analyzePhoto(_ item: PhotosPickerItem) async {
        isAnalyzingPhoto = true
        photoError = nil
        defer {
            isAnalyzingPhoto = false
            selectedPhoto = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                photoError = "Could not load selected image."
                return
            }
            photoEstimate = try await vm.estimateMealPhoto(data: data, mimeType: "image/jpeg")
        } catch {
            photoError = error.localizedDescription
        }
    }
}

private struct MacroBar: View {
    let label: String
    let current: Double
    let target: Int?
    let tint: Color

    private var ratio: CGFloat {
        guard let target, target > 0 else { return 0 }
        return CGFloat(min(1.0, current / Double(target)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CoachTheme.inkMuted)
                Spacer()
                Text(target.map { "\(Int(current.rounded())) / \($0)g" } ?? "\(Int(current.rounded()))g")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(CoachTheme.ink)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    if target != nil {
                        Capsule()
                            .fill(tint)
                            .frame(width: geo.size.width * ratio)
                    }
                }
            }
            .frame(height: 6)
        }
    }
}

private struct AddMealSheet: View {
    @Environment(WorkoutViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    let date: String

    @State private var slot = "lunch"
    @State private var foodName = ""
    @State private var grams = "100"
    @State private var computed: ResolvedFoodItem?
    @State private var manualKcal = ""
    @State private var manualProtein = ""
    @State private var manualCarbs = ""
    @State private var manualFat = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Meal") {
                    Picker("Slot", selection: $slot) {
                        Text("Breakfast").tag("breakfast")
                        Text("Lunch").tag("lunch")
                        Text("Dinner").tag("dinner")
                        Text("Snack").tag("snack")
                    }
                    TextField("Brand / food name", text: $foodName)
                    TextField("Grams", text: $grams)
                        .keyboardType(.decimalPad)
                    Button {
                        Task { await compute() }
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(CoachTheme.volt) }
                            Text(busy ? "Searching..." : "Compute nutrition")
                                .foregroundStyle(CoachTheme.volt)
                        }
                    }
                    .disabled(busy || foodName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .listRowBackground(CoachTheme.surface)

                if let c = computed {
                    Section("Result (\(c.source))") {
                        LabeledContent("Calories", value: "\(Int(c.kcal.rounded())) kcal")
                        if let p = c.proteinG { LabeledContent("Protein", value: "\(String(format: "%.1f", p)) g") }
                        if let cb = c.carbsG { LabeledContent("Carbs", value: "\(String(format: "%.1f", cb)) g") }
                        if let f = c.fatG { LabeledContent("Fat", value: "\(String(format: "%.1f", f)) g") }
                    }
                    .listRowBackground(CoachTheme.surface)
                } else {
                    Section("Manual override (optional)") {
                        TextField("kcal", text: $manualKcal).keyboardType(.numberPad)
                        TextField("Protein (g)", text: $manualProtein).keyboardType(.decimalPad)
                        TextField("Carbs (g)", text: $manualCarbs).keyboardType(.decimalPad)
                        TextField("Fat (g)", text: $manualFat).keyboardType(.decimalPad)
                    }
                    .listRowBackground(CoachTheme.surface)
                }

                if let error {
                    Section {
                        Text(error).foregroundStyle(CoachTheme.alertCoral)
                    }
                    .listRowBackground(CoachTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CoachTheme.canvas)
            .navigationTitle("Add Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(busy || (computed == nil && manualKcal.isEmpty))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func compute() async {
        busy = true
        error = nil
        defer { busy = false }
        let g = RestParser.parseDecimalValue(grams) ?? 100
        do {
            let res = try await vm.computeMeal(items: [MealComputeItemInput(name: foodName.trimmingCharacters(in: .whitespaces), grams: g)])
            computed = res.items.first
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        busy = true
        error = nil
        defer { busy = false }
        let payload: MealCreateRequest
        if let c = computed {
            payload = MealCreateRequest(
                date: date,
                meal: slot,
                description: "\(Int(c.grams.rounded())) g \(c.name)",
                kcal: Int(c.kcal.rounded()),
                proteinG: c.proteinG,
                carbsG: c.carbsG,
                fatG: c.fatG,
                fiberG: c.fiberG
            )
        } else {
            guard let kcal = Int(manualKcal) else {
                error = "Enter kcal or tap Compute nutrition."
                return
            }
            let g = RestParser.parseDecimalValue(grams)
            let desc = g.map { "\(Int($0.rounded())) g \(foodName)" } ?? foodName
            payload = MealCreateRequest(
                date: date,
                meal: slot,
                description: desc.trimmingCharacters(in: .whitespaces),
                kcal: kcal,
                proteinG: RestParser.parseDecimalValue(manualProtein),
                carbsG: RestParser.parseDecimalValue(manualCarbs),
                fatG: RestParser.parseDecimalValue(manualFat)
            )
        }
        do {
            try await vm.logMeal(payload)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PhotoSheetWrapper: Identifiable {
    let id = UUID()
    let estimate: PhotoEstimateOut
}

private struct PhotoConfirmSheet: View {
    @Environment(WorkoutViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    let date: String
    let estimate: PhotoEstimateOut

    @State private var slot = "snack"
    @State private var items: [PhotoEstimateItem] = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Detected items") {
                    Picker("Meal slot", selection: $slot) {
                        Text("Breakfast").tag("breakfast")
                        Text("Lunch").tag("lunch")
                        Text("Dinner").tag("dinner")
                        Text("Snack").tag("snack")
                    }
                    ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(item.name) (\(Int(item.grams.rounded())) g)")
                                .font(.system(size: 14, weight: .semibold))
                            Text("\(Int(item.kcal.rounded())) kcal")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(CoachTheme.inkMuted)
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { items.remove(at: idx) }
                        }
                    }
                    if !estimate.uncertainty.isEmpty {
                        Text(estimate.uncertainty)
                            .font(.system(size: 12))
                            .foregroundStyle(CoachTheme.queueAmber)
                    }
                }
                .listRowBackground(CoachTheme.surface)

                if let error {
                    Section { Text(error).foregroundStyle(CoachTheme.alertCoral) }
                        .listRowBackground(CoachTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CoachTheme.canvas)
            .navigationTitle("Photo Estimate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save Meal") {
                        Task { await saveAll() }
                    }
                    .disabled(busy || items.isEmpty)
                }
            }
            .onAppear { items = estimate.items }
        }
        .presentationDetents([.medium, .large])
    }

    private func saveAll() async {
        busy = true
        error = nil
        defer { busy = false }
        let desc = items.map { "\(Int($0.grams.rounded())) g \($0.name)" }.joined(separator: ", ")
        let kcal = Int(items.reduce(0) { $0 + $1.kcal }.rounded())
        let protein = items.reduce(0) { $0 + ($1.proteinG ?? 0) }
        let carbs = items.reduce(0) { $0 + ($1.carbsG ?? 0) }
        let fat = items.reduce(0) { $0 + ($1.fatG ?? 0) }
        let payload = MealCreateRequest(
            date: date,
            meal: slot,
            description: desc,
            kcal: kcal,
            proteinG: protein,
            carbsG: carbs,
            fatG: fat
        )
        do {
            try await vm.logMeal(payload)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
