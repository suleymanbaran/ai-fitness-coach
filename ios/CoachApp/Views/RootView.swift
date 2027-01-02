import CoachCore
import SwiftUI

struct RootView: View {
    @Environment(WorkoutViewModel.self) private var vm

    var body: some View {
        @Bindable var bindableVM = vm

        if !vm.config.isConfigured {
            SetupView()
        } else {
            VStack(spacing: 0) {
                SyncStatusBar()

                TabView(selection: $bindableVM.selectedTab) {
                    NavigationStack {
                        TodayView()
                    }
                    .tabItem {
                        Label("Today", systemImage: "sun.max.fill")
                    }
                    .tag(AppTab.today)

                    NavigationStack {
                        if let draft = vm.draft {
                            ActiveSessionContainer(draft: draft)
                        } else {
                            WorkoutsHomeView()
                        }
                    }
                    .tabItem {
                        Label("Workouts", systemImage: "dumbbell.fill")
                    }
                    .tag(AppTab.workouts)

                    NavigationStack {
                        NutritionView()
                    }
                    .tabItem {
                        Label("Nutrition", systemImage: "fork.knife")
                    }
                    .tag(AppTab.nutrition)

                    NavigationStack {
                        CalendarView()
                    }
                    .tabItem {
                        Label("Calendar", systemImage: "calendar")
                    }
                    .tag(AppTab.calendar)

                    NavigationStack {
                        TrendsView()
                    }
                    .tabItem {
                        Label("Trends", systemImage: "chart.xyaxis.line")
                    }
                    .tag(AppTab.trends)
                }
                .tint(CoachTheme.volt)
            }
            .background(CoachTheme.canvas.ignoresSafeArea())
            .sheet(isPresented: $bindableVM.showSettings) {
                NavigationStack {
                    SettingsView()
                }
                .preferredColorScheme(.dark)
            }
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
                        Text(vm.isSyncing ? "Syncing" : "Sync now")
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
                ? "Offline mode — workouts save locally"
                : "Offline · \(vm.pendingWorkouts.count) pending sync"
        }
        return "\(vm.pendingWorkouts.count) workout\(vm.pendingWorkouts.count > 1 ? "s" : "") pending sync"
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
                    Text("Connect to your server to sync Fitbit metrics, nutrition, calendar, and offline workout logging.")
                        .font(.system(size: 15))
                        .foregroundStyle(CoachTheme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 36)

                VStack(alignment: .leading, spacing: CoachTheme.spaceLG) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Server URL")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.inkMuted)
                        TextField("https://your-domain.com", text: $baseURL)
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
                        Text("Access token")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.inkMuted)
                        SecureField("TELEGRAM_API_TOKEN", text: $token)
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
                        Text("Same token used to sign in on the web dashboard.")
                            .font(.system(size: 12))
                            .foregroundStyle(CoachTheme.inkSubtle)
                    }

                    if let error = vm.errorMessage {
                        Text(error)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CoachTheme.alertCoral)
                    }

                    CoachPrimaryButton(
                        title: vm.isRefreshing ? "Connecting..." : "Connect",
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
