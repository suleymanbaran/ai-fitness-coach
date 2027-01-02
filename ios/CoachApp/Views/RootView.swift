import CoachCore
import SwiftUI

struct RootView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @State private var selectedTab: Tab = .workout

    enum Tab: Hashable {
        case workout
        case history
        case settings
    }

    var body: some View {
        if !vm.config.isConfigured {
            SetupView()
        } else {
            VStack(spacing: 0) {
                SyncStatusBar()

                TabView(selection: $selectedTab) {
                    NavigationStack {
                        if let draft = vm.draft {
                            ActiveSessionContainer(draft: draft)
                        } else {
                            WorkoutsHomeView()
                        }
                    }
                    .tabItem {
                        Label("Antrenman", systemImage: "dumbbell.fill")
                    }
                    .tag(Tab.workout)

                    NavigationStack {
                        HistoryView()
                    }
                    .tabItem {
                        Label("Geçmiş", systemImage: "chart.bar.fill")
                    }
                    .tag(Tab.history)

                    NavigationStack {
                        SettingsView()
                    }
                    .tabItem {
                        Label("Ayarlar", systemImage: "slider.horizontal.3")
                    }
                    .tag(Tab.settings)
                }
                .tint(CoachTheme.volt)
            }
            .background(CoachTheme.canvas.ignoresSafeArea())
        }
    }
}

private struct SyncStatusBar: View {
    @Environment(WorkoutViewModel.self) private var vm

    var body: some View {
        if !vm.isOnline || !vm.pendingWorkouts.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: vm.isOnline ? "arrow.triangle.2.circlepath" : "wifi.slash")
                    .font(.system(size: 13, weight: .semibold))
                Text(statusText)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Spacer()
                if vm.isOnline && !vm.pendingWorkouts.isEmpty {
                    Button {
                        Task { await vm.syncPending() }
                    } label: {
                        Text(vm.isSyncing ? "Eşitleniyor" : "Şimdi Eşitle")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(CoachTheme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(CoachTheme.well)
                            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous))
                    }
                    .disabled(vm.isSyncing)
                }
            }
            .foregroundStyle(vm.isOnline ? CoachTheme.restCyan : CoachTheme.queueAmber)
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.vertical, 10)
            .background((vm.isOnline ? CoachTheme.restCyan : CoachTheme.queueAmber).opacity(0.12))
            .overlay(alignment: .bottom) {
                Rectangle().fill(CoachTheme.hairline).frame(height: 1)
            }
        }
    }

    private var statusText: String {
        if !vm.isOnline {
            return vm.pendingWorkouts.isEmpty
                ? "Çevrimdışı mod — kayıtlar telefonda saklanır"
                : "Çevrimdışı · \(vm.pendingWorkouts.count) kayıt bekliyor"
        }
        return "\(vm.pendingWorkouts.count) antrenman eşitleme bekliyor"
    }
}

private struct SetupView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @State private var baseURL = "https://"
    @State private var token = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CoachTheme.spaceXL) {
                VStack(alignment: .leading, spacing: CoachTheme.spaceSM) {
                    Text("Coach")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(CoachTheme.ink)
                    Text("Mevcut AWS sunucuna bağlan. Program ve eski kilolar telefona iner; -2 katta internetsiz çalışır.")
                        .font(.system(size: 15))
                        .foregroundStyle(CoachTheme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 36)

                VStack(alignment: .leading, spacing: CoachTheme.spaceLG) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sunucu adresi")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.inkMuted)
                        TextField("https://senin-domainin.com", text: $baseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .foregroundStyle(CoachTheme.ink)
                            .background(CoachTheme.well)
                            .overlay(
                                RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                                    .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Erişim token'ı")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.inkMuted)
                        SecureField("TELEGRAM_API_TOKEN değeri", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .foregroundStyle(CoachTheme.ink)
                            .background(CoachTheme.well)
                            .overlay(
                                RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous)
                                    .strokeBorder(CoachTheme.hairlineStrong, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
                        Text("Web giriş ekranında kullandığın aynı token.")
                            .font(.system(size: 12))
                            .foregroundStyle(CoachTheme.inkSubtle)
                    }

                    if let error = vm.errorMessage {
                        Text(error)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.alertCoral)
                    }

                    CoachPrimaryButton(
                        title: vm.isRefreshing ? "Bağlanıyor..." : "Bağlan ve Başla",
                        systemImage: "arrow.right",
                        disabled: vm.isRefreshing || baseURL.count < 9 || token.trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        Task {
                            _ = await vm.saveConfigAndConnect(baseURL: baseURL, token: token)
                        }
                    }
                }
                .padding(20)
                .background(CoachTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous)
                        .strokeBorder(CoachTheme.hairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: CoachTheme.cardRadius, style: .continuous))
            }
            .padding(.horizontal, CoachTheme.spaceLG)
            .padding(.bottom, CoachTheme.spaceXL)
        }
        .background(CoachTheme.canvas.ignoresSafeArea())
    }
}

private struct ActiveSessionContainer: View {
    @Environment(WorkoutViewModel.self) private var vm
    let draft: ActiveWorkoutDraft

    var body: some View {
        Group {
            if draft.phase == .summary {
                SummaryView(draft: draft)
            } else {
                ActiveDeckView(draft: draft)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}
