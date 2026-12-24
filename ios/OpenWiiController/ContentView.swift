import SwiftUI

struct ContentView: View {
    @StateObject private var pairing = PairingViewModel()
    @StateObject private var motion = ControllerViewModel()
    @State private var manualPin: String = ""

    var body: some View {
        if motion.phase == .streaming {
            playingView
        } else {
            pairingView
        }
    }

    private var pairingView: some View {
        NavigationStack {
            List {
                discoverySection
                sessionSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Open Wii")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(pairing.isDiscovering ? "Stop" : "Discover") {
                        if pairing.isDiscovering { pairing.stop() } else { pairing.start() }
                    }
                    .font(.subheadline)
                    .disabled(motion.phase == .joining)
                }
            }
        }
    }

    private var playingView: some View {
        ZStack {
            motion.slotColor.ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                Text("PLAYER \(motion.playerSlot)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Hold like a knife — screen left, bottom long edge is the blade.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Spacer()
                Button("Recenter") {
                    motion.recenter()
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(.white.opacity(0.22))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                Button("Disconnect") {
                    motion.disconnect()
                }
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
            }
            .padding(28)
        }
    }

    @ViewBuilder
    private var discoverySection: some View {
        Section {
            if pairing.hosts.isEmpty {
                if pairing.isDiscovering {
                    HStack {
                        ProgressView()
                        Text("Looking for a host…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Run the Godot host on this Wi-Fi, then tap Discover.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(pairing.hosts) { host in
                    Button {
                        pairing.select(host)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: pairing.selectedHost?.id == host.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(pairing.selectedHost?.id == host.id ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(host.displayName).font(.headline)
                                Text("\(pinLabel(host.pin))  ·  Players \(host.playerCount)/\(host.playerCapacity)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(motion.phase == .joining)
                }
            }
            if let err = pairing.lastError {
                Text(err).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Hosts")
        }
    }

    @ViewBuilder
    private var sessionSection: some View {
        Section {
            switch motion.phase {
            case .idle:
                if let host = pairing.selectedHost {
                    Text(host.displayName).font(.headline)
                    if isValidPin(host.pin) {
                        Text("PIN \(host.pin)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Type the PIN from the host window.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("1234", text: $manualPin)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .monospaced()
                    }
                    Button("Connect") {
                        let override = manualPin.trimmingCharacters(in: .whitespacesAndNewlines)
                        motion.connect(to: host, pinOverride: override.isEmpty ? nil : override)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("Select a host, then connect.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            case .joining:
                HStack {
                    ProgressView()
                    Text("Joining \(motion.hostName)…")
                        .font(.subheadline)
                }
                Button("Cancel") {
                    motion.disconnect()
                }
            case .streaming:
                EmptyView()
            case .failed:
                if let err = motion.lastError {
                    Text(err)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
                Button("Dismiss") {
                    motion.disconnect()
                }
            }
        } header: {
            Text("Play")
        } footer: {
            Text("Right hand, screen facing left, bottom long edge toward the floor.")
                .font(.caption2)
        }
    }
}

private func isValidPin(_ pin: String) -> Bool {
    pin.count == 4 && pin.allSatisfy(\.isNumber)
}

private func pinLabel(_ pin: String) -> String {
    isValidPin(pin) ? "PIN \(pin)" : "PIN pending"
}

#Preview {
    ContentView()
}
