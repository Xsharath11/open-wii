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
    @Published var sessionId: String = ""
    @Published var tickHz: Int = PacketCodec.defaultTickHz
    @Published var latestDx: Double = 0
    @Published var latestDy: Double = 0
    @Published var sampleCount: Int = 0
    @Published var packetsSent: Int = 0
    @Published var triggerHeld: Bool = false
    @Published var lastError: String?

    private let engine = MotionEngine()
    private let link = ControllerLink()
    private var activeSession = 0

    init() {
        engine.onSample = { [weak self] sample in
            Task { @MainActor [weak self] in
                guard let self, self.phase == .streaming else { return }
                self.latestDx = sample.dx
                self.latestDy = sample.dy
                self.sampleCount += 1
                self.link.noteMotion(dx: sample.dx, dy: sample.dy, bladeAngle: sample.bladeAngle)
            }
        }
        link.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event)
            }
        }
        link.onMotionSent = { [weak self] session in
            Task { @MainActor [weak self] in
                guard let self, session == self.activeSession, self.phase == .streaming else { return }
                self.packetsSent += 1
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
        triggerHeld = false
        link.setButtons(0)
        hostName = host.displayName
        lastError = nil
        playerSlot = 0
        sessionId = ""
        tickHz = PacketCodec.defaultTickHz
        packetsSent = 0
        sampleCount = 0
        latestDx = 0
        latestDy = 0
        phase = .joining
        activeSession = link.connect(endpoint: host.endpoint, pin: pin, deviceName: currentDeviceName())
    }

    func disconnect() {
        engine.stop()
        triggerHeld = false
        link.setButtons(0)
        activeSession = link.disconnect()
        playerSlot = 0
        sessionId = ""
        lastError = nil
        phase = .idle
    }

    func setTrigger(_ held: Bool) {
        guard phase == .streaming, triggerHeld != held else { return }
        triggerHeld = held
        link.setButtons(held ? PacketCodec.triggerBit : 0)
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
            sessionId = ack.sessionId
            tickHz = ack.tickHz
            phase = .streaming
            lastError = nil
            startEngine()
        case .failed(let session, let message):
            guard session == activeSession else { return }
            engine.stop()
            triggerHeld = false
            phase = .failed
            lastError = message
        case .idle(let session):
            guard session == activeSession, phase != .failed else { return }
            engine.stop()
            triggerHeld = false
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
