import SwiftUI

struct OnboardingView: View {
    @Bindable var model: AppModel
    @State private var displayName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                Spacer(minLength: 40)

                Image(systemName: "alarm.waves.left.and.right.fill")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(RelayTheme.accent)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Wake up together.")
                        .font(.largeTitle.bold())
                    Text("Your alarm wakes you first. Miss the check-in and the friends you chose get a real alarm too.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Label("Your friends will see this name", systemImage: "person.fill")
                        .font(.headline)
                    TextField("Your name", text: $displayName)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .textFieldStyle(.roundedBorder)

                    Button {
                        Task { await model.createProfile(displayName: displayName) }
                    } label: {
                        Label("Continue with iCloud", systemImage: "icloud.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(displayName.trimmed.isEmpty)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Label("Friends opt in before any alarm is shared.", systemImage: "person.crop.circle.badge.checkmark")
                    Label("Both people need Rouse and iOS 26.", systemImage: "iphone.gen3")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .background(Color(.systemGroupedBackground))
    }
}
