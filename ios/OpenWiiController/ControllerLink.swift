import Foundation
import Network
import os

enum ControllerLinkEvent: Equatable {
    case joining(Int)
    case streaming(Int, JoinAck)
    case failed(Int, String)
    case idle(Int)
}

final class ControllerLink {
    var onEvent: ((ControllerLinkEvent) -> Void)?
    var onHostEvent: ((Int, UInt8) -> Void)?

    private let linkQueue = DispatchQueue(label: "OpenWii.ControllerLink")
    private let sessionLock = OSAllocatedUnfairLock(initialState: 0)
    private let outbound = OSAllocatedUnfairLock(initialState: OutboundSample())

    private var connection: NWConnection?
    private var motionTimer: DispatchSourceTimer?
    private var phase: Phase = .idle
    private var connectionID = 0
    private var isReceiving = false
    private var didStartJoin = false
    private var didBecomeReady = false
    private var lastWaitError: String?
    private var joinPacket = Data()
    private var playerSlot: UInt8 = 0
    private var sequence: UInt32 = 0

    func connect(endpoint: NWEndpoint, pin: String, deviceName: String) -> Int {
        let session = bumpSession()
        linkQueue.async { [weak self] in
            guard let self, session == self.currentSession else { return }
            self.teardownLocked()
            self.phase = .joining
            self.joinPacket = PacketCodec.encodeJoin(deviceName: deviceName, pin: pin)
            self.lastWaitError = nil
            let id = self.connectionID
            let params = Self.udpParameters()
            let connection = NWConnection(to: endpoint, using: params)
            self.connection = connection
            connection.stateUpdateHandler = { [weak self] state in
                self?.handleState(state, session: session, connectionID: id)
            }
            connection.start(queue: self.linkQueue)
            self.onEvent?(.joining(session))
            self.linkQueue.asyncAfter(deadline: .now() + .seconds(8)) { [weak self] in
                guard let self, session == self.currentSession, self.phase == .joining, !self.didBecomeReady else { return }
                let detail = self.lastWaitError ?? "Could not reach the host."
                self.fail(session: session, message: detail)
            }
        }
        return session
    }

    func disconnect() -> Int {
        let session = bumpSession()
        linkQueue.async { [weak self] in
            guard let self, session == self.currentSession else { return }
            self.teardownLocked()
            self.onEvent?(.idle(session))
        }
        return session
    }

    func noteMotion(dx: Double, dy: Double, bladeAngle: Double) {
        outbound.withLock { sample in
            sample.dx = dx
            sample.dy = dy
            sample.bladeAngle = bladeAngle
        }
    }

    func setButtons(_ buttons: UInt8) {
        outbound.withLock { sample in
            sample.buttons = buttons
        }
    }

    func sendRecenter() {
        let session = currentSession
        linkQueue.async { [weak self] in
            guard let self, session == self.currentSession, self.phase == .streaming else { return }
            self.send(PacketCodec.encodeEvent(playerSlot: self.playerSlot, eventCode: PacketCodec.eventRecenter))
        }
    }

    private func handleState(_ state: NWConnection.State, session: Int, connectionID: Int) {
        guard session == currentSession, connectionID == self.connectionID else { return }
        switch state {
        case .ready:
            didBecomeReady = true
            startReceiving(session: session, connectionID: connectionID)
            startJoin(session: session)
        case .waiting(let error):
            lastWaitError = error.localizedDescription
        case .failed(let error):
            fail(session: session, message: error.localizedDescription)
        case .cancelled:
            break
        default:
            break
        }
    }

    private func startJoin(session: Int) {
        guard !didStartJoin else { return }
        didStartJoin = true
        scheduleJoin(session: session, sendsRemaining: 4)
    }

    // Initial send plus 3 retries, 250ms apart. AGENTS.md JOIN handshake.
    private func scheduleJoin(session: Int, sendsRemaining: Int) {
        guard session == currentSession, phase == .joining else { return }
        guard sendsRemaining > 0 else {
            linkQueue.asyncAfter(deadline: .now() + .milliseconds(1000)) { [weak self] in
                guard let self, session == self.currentSession, self.phase == .joining else { return }
                self.fail(session: session, message: "No JOIN_ACK. Check PIN, and that the host is on the menu or in the lobby.")
            }
            return
        }
        send(joinPacket)
        linkQueue.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
            self?.scheduleJoin(session: session, sendsRemaining: sendsRemaining - 1)
        }
    }

    private func startReceiving(session: Int, connectionID: Int) {
        guard !isReceiving else { return }
        isReceiving = true
        receiveNext(session: session, connectionID: connectionID)
    }

    private func receiveNext(session: Int, connectionID: Int) {
        connection?.receiveMessage { [weak self] content, _, _, error in
            guard let self, session == self.currentSession, connectionID == self.connectionID else { return }
            if let content {
                self.handleDatagram(content, session: session)
            }
            if error == nil, self.connection != nil {
                self.receiveNext(session: session, connectionID: connectionID)
            }
        }
    }

    private func handleDatagram(_ data: Data, session: Int) {
        switch phase {
        case .joining:
            guard let ack = PacketCodec.decodeJoinAck(data) else { return }
            phase = .streaming
            playerSlot = UInt8(clamping: ack.playerSlot)
            sequence = 0
            startMotionTimer(session: session, tickHz: ack.tickHz)
            onEvent?(.streaming(session, ack))
        case .streaming:
            if let code = PacketCodec.decodeEvent(data) {
                onHostEvent?(session, code)
            }
        case .idle:
            break
        }
    }

    private func startMotionTimer(session: Int, tickHz: Int) {
        motionTimer?.cancel()
        let hz = max(tickHz, 1)
        let interval = 1.0 / Double(hz)
        let timer = DispatchSource.makeTimerSource(queue: linkQueue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            self?.sendMotionTick(session: session)
        }
        motionTimer = timer
        timer.resume()
    }

    private func sendMotionTick(session: Int) {
        guard session == currentSession, phase == .streaming, connection != nil else { return }
        sequence &+= 1
        let sample = outbound.withLock { $0 }
        // playerSlot is filled for the wire layout. The host binds the slot from the UDP endpoint, not this byte.
        let packet = PacketCodec.encodeMotion(
            playerSlot: playerSlot,
            sequence: sequence,
            dx: sample.dx,
            dy: sample.dy,
            buttons: sample.buttons,
            bladeAngle: sample.bladeAngle
        )
        send(packet)
    }

    private func send(_ data: Data) {
        connection?.send(content: data, completion: .contentProcessed { _ in })
    }

    private func fail(session: Int, message: String) {
        guard session == currentSession else { return }
        teardownLocked()
        onEvent?(.failed(session, message))
    }

    private func teardownLocked() {
        connectionID += 1
        didStartJoin = false
        didBecomeReady = false
        isReceiving = false
        phase = .idle
        sequence = 0
        playerSlot = 0
        motionTimer?.setEventHandler {}
        motionTimer?.cancel()
        motionTimer = nil
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        outbound.withLock { $0 = OutboundSample() }
    }

    private func bumpSession() -> Int {
        sessionLock.withLock { value in
            value += 1
            return value
        }
    }

    private var currentSession: Int {
        sessionLock.withLock { $0 }
    }

    private static func udpParameters() -> NWParameters {
        let params = NWParameters.udp
        params.includePeerToPeer = false
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        return params
    }

    deinit {
        motionTimer?.cancel()
        connection?.cancel()
    }
}

private struct OutboundSample {
    var dx: Double = 0
    var dy: Double = 0
    var bladeAngle: Double = 0
    var buttons: UInt8 = 0
}

private enum Phase {
    case idle
    case joining
    case streaming
}
