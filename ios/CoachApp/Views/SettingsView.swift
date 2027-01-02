import CoachCore
import SwiftUI

struct SettingsView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    @State private var baseURL = ""
    @State private var token = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("Server connection") {
                TextField("https://your-domain.com", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                SecureField("Access token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task {
                        let ok = await vm.saveConfigAndConnect(baseURL: baseURL, token: token)
                        message = ok ? "Connected and synced." : vm.errorMessage
                    }
                } label: {
                    Text(vm.isRefreshing ? "Checking..." : "Save & Connect")
                        .foregroundStyle(CoachTheme.volt)
                }
                .disabled(vm.isRefreshing)
                if let message {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(CoachTheme.inkMuted)
                }
            }
            .listRowBackground(CoachTheme.surface)

            if vm.users.count > 1 {
                Section("Profile") {
                    Picker("Active profile", selection: Binding(
                        get: { vm.activeUserId },
                        set: { vm.selectUser($0) }
                    )) {
                        ForEach(vm.users) { u in
                            Text(u.name).tag(u.userId)
                        }
                    }
                }
                .listRowBackground(CoachTheme.surface)
            }

            Section("Status") {
                LabeledContent("Internet", value: vm.isOnline ? "Online" : "Offline")
                LabeledContent("Live Activity", value: vm.liveActivitiesEnabled ? "Enabled" : "Disabled")
                LabeledContent("Cached templates", value: "\(vm.templates.count)")
                LabeledContent("Pending workouts", value: "\(vm.pendingWorkouts.count)")
                Button("Sync all data") {
                    Task { await vm.refreshAll() }
                }
                .foregroundStyle(CoachTheme.restCyan)
                Button("Sync wearables (Fitbit)") {
                    Task { await vm.syncWearables() }
                }
                .foregroundStyle(CoachTheme.volt)
                .disabled(!vm.isOnline || vm.isSyncingWearables)
            }
            .listRowBackground(CoachTheme.surface)

            Section("Workout") {
                Toggle("Keep screen awake", isOn: Binding(
                    get: { vm.keepScreenAwake },
                    set: { _ in vm.toggleKeepAwake() }
                ))
                .tint(CoachTheme.volt)
                Toggle("Rest timer chime", isOn: Binding(
                    get: { !vm.muted },
                    set: { _ in vm.toggleMute() }
                ))
                .tint(CoachTheme.volt)
            }
            .listRowBackground(CoachTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(CoachTheme.canvas.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .onAppear {
            baseURL = vm.config.baseURL
            token = vm.config.token
        }
    }
}
