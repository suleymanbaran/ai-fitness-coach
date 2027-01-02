import CoachCore
import SwiftUI

struct SettingsView: View {
    @Environment(WorkoutViewModel.self) private var vm
    @State private var baseURL = ""
    @State private var token = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("Sunucu bağlantısı") {
                TextField("https://senin-domainin.com", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                SecureField("Access token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task {
                        let ok = await vm.saveConfigAndConnect(baseURL: baseURL, token: token)
                        message = ok ? "Bağlantı güncellendi ve veriler eşitlendi." : vm.errorMessage
                    }
                } label: {
                    Text(vm.isRefreshing ? "Kontrol ediliyor..." : "Kaydet ve Bağlan")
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
                Section("Profil") {
                    Picker("Aktif profil", selection: Binding(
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

            Section("Durum") {
                LabeledContent("İnternet", value: vm.isOnline ? "Bağlı" : "Çevrimdışı")
                LabeledContent("Canlı Etkinlik (Kilit Ekranı)", value: vm.liveActivitiesEnabled ? "Açık" : "Kapalı")
                LabeledContent("Önbellekteki şablon", value: "\(vm.templates.count)")
                LabeledContent("Bekleyen antrenman", value: "\(vm.pendingWorkouts.count)")
                Button("Verileri şimdi yenile") {
                    Task { await vm.refreshAll() }
                }
                .foregroundStyle(CoachTheme.restCyan)
            }
            .listRowBackground(CoachTheme.surface)

            Section("Antrenman") {
                Toggle("Ekranı açık tut", isOn: Binding(
                    get: { vm.keepScreenAwake },
                    set: { _ in vm.toggleKeepAwake() }
                ))
                .tint(CoachTheme.volt)
                Toggle("Dinlenme bitiş sesi", isOn: Binding(
                    get: { !vm.muted },
                    set: { _ in vm.toggleMute() }
                ))
                .tint(CoachTheme.volt)
            }
            .listRowBackground(CoachTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(CoachTheme.canvas.ignoresSafeArea())
        .navigationTitle("Ayarlar")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            baseURL = vm.config.baseURL
            token = vm.config.token
        }
    }
}
