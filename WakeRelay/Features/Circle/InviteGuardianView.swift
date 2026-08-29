import SwiftUI

struct InviteGuardianView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("ABCDEFGH", text: $code)
                        .font(.title2.monospaced().bold())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } header: {
                    Text("Their pairing code")
                } footer: {
                    Text("Ask your friend to open Friends in Rouse and share their eight-character code.")
                }

                Section {
                    Label("They choose whether to accept", systemImage: "person.crop.circle.badge.checkmark")
                    Label("Accepted friends pre-arm alarms on their own phones", systemImage: "alarm.fill")
                } header: {
                    Text("What happens next")
                }

                Section {
                    Button {
                        Task {
                            await model.inviteGuardian(pairingCode: code)
                            if model.errorMessage == nil { dismiss() }
                        }
                    } label: {
                        Label("Send Invitation", systemImage: "paperplane.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(RelayCode.normalized(code).count != 8)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Invite a Friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
