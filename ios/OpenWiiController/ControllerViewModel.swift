import Foundation
import SwiftUI

enum ControllerPhase: Equatable {
    case idle
    case joining
    case streaming
    case failed
}

@MainActor
final class ControllerViewModel: ObservableObject {
    @Published var phase: ControllerPhase = .idle
    @Published var hostName: String = ""
    @Published var playerSlot: Int = 0
    @Published var lastError: String?

    private let engine = MotionEngine()
    private let link = ControllerLink()
    private var activeSession = 0

    var slotColor: Color {
        switch playerSlot {
        case 1: return Color(red: 0.95, green: 0.30, blue: 0.30)
        case 2: return Color(red: 0.30, green: 0.65, blue: 0.95)
        case 3: return Color(red: 0.40, green: 0.85, blue: 0.40)
        case 4: return Color(red: 0.95, green: 0.85, blue: 0.30)
        default: return Color.accentColor
        }
    }

    init() {
        engine.onSample = { [link] sample in
            link.noteMotion(dx: sample.dx, dy: sample.dy, bladeAngle: sample.bladeAngle)
        }
        link.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event)
            }
        }
        link.onHostEvent = { [weak self] session, code in
            Task { @MainActor [weak self] in
                guard let self, session == self.activeSession, self.phase == .streaming else { return }
                switch code {
                case PacketCodec.eventHit:
                    HapticFeedback.playHit()
                case PacketCodec.eventBomb:
                    HapticFeedback.playBomb()
                default:
                    break
                }
            }
        }
    }

    func connect(to host: DiscoveredHost, pinOverride: String? = nil) {
        let trimmedOverride = pinOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pin = trimmedOverride.isEmpty ? host.pin : trimmedOverride
        guard pin.count == 4, pin.allSatisfy(\.isNumber) else {
            guard phase != .streaming, phase != .joining else { return }
            phase = .failed
            lastError = "Enter the 4-digit PIN shown on the Godot host window."
            return
        }
        engine.stop()
        link.setButtons(0)
        hostName = host.displayName
        lastError = nil
        playerSlot = 0
        phase = .joining
        activeSession = link.connect(endpoint: host.endpoint, pin: pin, deviceName: currentDeviceName())
    }

    func disconnect() {
        engine.stop()
        link.setButtons(0)
        activeSession = link.disconnect()
        playerSlot = 0
        lastError = nil
        phase = .idle
    }

    func recenter() {
        guard phase == .streaming else { return }
        link.sendRecenter()
    }

    private func handle(_ event: ControllerLinkEvent) {
        switch event {
        case .joining(let session):
            guard session == activeSession else { return }
            phase = .joining
        case .streaming(let session, let ack):
            guard session == activeSession else { return }
            playerSlot = ack.playerSlot
            phase = .streaming
            lastError = nil
            HapticFeedback.prepare()
            startEngine()
        case .failed(let session, let message):
            guard session == activeSession else { return }
            engine.stop()
            phase = .failed
            lastError = message
        case .idle(let session):
            guard session == activeSession, phase != .failed else { return }
            engine.stop()
            phase = .idle
        }
    }

    private func startEngine() {
        guard engine.isAvailable else {
            lastError = "Device motion unavailable. Motion packets will stay at zero."
            return
        }
        engine.start()
    }

    private func currentDeviceName() -> String {
        let trimmed = ProcessInfo.processInfo.hostName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "iPhone" : trimmed
    }
}
