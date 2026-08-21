import SwiftUI

struct RootView: View {
    private enum Tab: Hashable {
        case alarms
        case circle
        case profile
    }

    @Bindable var model: AppModel
    @State private var selectedTab: Tab

    init(model: AppModel) {
        self.model = model
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-WakeRelayDemoCircle") {
            _selectedTab = State(initialValue: .circle)
        } else if ProcessInfo.processInfo.arguments.contains("-WakeRelayDemoProfile") {
            _selectedTab = State(initialValue: .profile)
        } else {
            _selectedTab = State(initialValue: .alarms)
        }
#else
        _selectedTab = State(initialValue: .alarms)
#endif
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()

            switch model.cloudAvailability {
            case .checking:
                launchView
            case .available:
                if model.profile == nil {
                    OnboardingView(model: model)
                } else {
                    mainTabs
                }
            case .noAccount, .restricted, .unavailable:
                CloudUnavailableView(availability: model.cloudAvailability) {
                    Task { await model.retryConnection() }
                }
            }

            if model.isBusy {
                Color.black.opacity(0.12).ignoresSafeArea()
                ProgressView()
                    .controlSize(.large)
                    .padding(26)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .tint(RelayTheme.accent)
        .alert(
            "Couldn’t Finish",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "Please try again.")
                .multilineTextAlignment(.center)
        }
        .overlay(alignment: .top) {
            if let message = model.statusMessage {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(message).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    Button {
                        model.statusMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
                .foregroundStyle(.primary)
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(.separator.opacity(0.35), lineWidth: 0.5)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .shadow(radius: 12, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35), value: model.statusMessage)
    }

    private var mainTabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                AlarmsView(model: model)
            }
            .tag(Tab.alarms)
            .tabItem { Label("Today", systemImage: "alarm.fill") }

            NavigationStack {
                CircleView(model: model)
            }
            .tag(Tab.circle)
            .tabItem { Label("Friends", systemImage: "person.2.fill") }

            NavigationStack {
                ProfileView(model: model)
            }
            .tag(Tab.profile)
            .tabItem { Label("You", systemImage: "person.crop.circle") }
        }
    }

    private var launchView: some View {
        VStack(spacing: 18) {
            Image(systemName: "alarm.waves.left.and.right.fill")
                .font(.system(size: 58, weight: .semibold))
                .foregroundStyle(RelayTheme.accent)
            Text("Rouse")
                .font(.largeTitle.bold())
            ProgressView()
        }
    }
}

private struct CloudUnavailableView: View {
    let availability: CloudAvailability
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "icloud.slash.fill")
                .font(.system(size: 48))
                .foregroundStyle(RelayTheme.accent)
            Text(availability.title)
                .font(.title.bold())
            Text("Rouse uses iCloud to coordinate alarms between you and the friends you approve. Sign in to iCloud in Settings, then try again.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(28)
    }
}
