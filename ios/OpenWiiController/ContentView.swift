import SwiftUI

struct ContentView: View {
    @StateObject private var pairing = PairingViewModel()
    @StateObject private var motion = ControllerViewModel()
    @State private var manualPin: String = ""

    var body: some View {
        NavigationStack {
            List {
                discoverySection
                sessionSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Open Wii Controller")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(pairing.isDiscovering ? "Stop" : "Discover") {
                        if pairing.isDiscovering { pairing.stop() } else { pairing.start() }
                    }
                    .font(.subheadline)
                    .disabled(motion.phase == .joining || motion.phase == .streaming)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if motion.phase == .streaming {
                    streamingControls
                }
            }
        }
    }

    @ViewBuilder
    private var discoverySection: some View {
        Section {
            if pairing.hosts.isEmpty {
                if pairing.isDiscovering {
                    HStack {
                        ProgressView()
                        Text("Browsing for _wiimote-host._udp…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("No hosts discovered.\nRun the Godot host on your network, then tap Discover.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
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
                                Text(host.domain)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(motion.phase == .joining || motion.phase == .streaming)
                }
            }
            if let err = pairing.lastError {
                Text(err).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Discovered Hosts")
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
                        Text("PIN not in discovery yet — type it from the host window.")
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
                LabeledContent("Player", value: "\(motion.playerSlot)")
                LabeledContent("Tick", value: "\(motion.tickHz) Hz")
                if !motion.sessionId.isEmpty {
                    LabeledContent("Session", value: motion.sessionId)
                }
                ReadoutRow(label: "dx", value: motion.latestDx)
                ReadoutRow(label: "dy", value: motion.latestDy)
                Text("samples \(motion.sampleCount) · packets \(motion.packetsSent)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
            if motion.phase == .streaming, let err = motion.lastError {
                Text(err)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Controller")
        } footer: {
            Text("The phone sends motion after the host accepts the join. A simulator has no gyroscope, so dx and dy stay at zero.")
                .font(.caption2)
        }
    }

    private var streamingControls: some View {
        VStack(spacing: 12) {
            trigger
            HStack(spacing: 12) {
                Button("Recenter") {
                    motion.recenter()
                }
                .buttonStyle(.bordered)
                Button("Disconnect") {
                    motion.disconnect()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    private var trigger: some View {
        Button {} label: {
            EmptyView()
        }
        .buttonStyle(SliceHoldStyle { held in
            motion.setTrigger(held)
        })
    }
}

private struct SliceHoldStyle: ButtonStyle {
    var onPressed: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        Text(configuration.isPressed ? "Slicing" : "Hold to slice")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background(configuration.isPressed ? Color.green : Color.accentColor)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .onChange(of: configuration.isPressed) { _, pressed in
                onPressed(pressed)
            }
    }
}

private struct ReadoutRow: View {
    let label: String
    let value: Double
    let format: String

    init(label: String, value: Double, format: String = "%+7.2f") {
        self.label = label
        self.value = value
        self.format = format
    }

    var body: some View {
        HStack {
            Text(label + ":").frame(width: 40, alignment: .leading).foregroundStyle(.secondary)
            Text(String(format: format, value))
                .monospaced()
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
