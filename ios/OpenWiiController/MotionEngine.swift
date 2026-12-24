import Foundation
import CoreMotion
import simd

struct MotionSample {
    let dx: Double
    let dy: Double
    let quaternion: simd_quatd
    let timestamp: TimeInterval
}

final class MotionEngine {
    static let defaultUpdateHz: Double = 100.0

    var sensitivityX: Double = 800.0
    var sensitivityY: Double = 800.0
    var deadZoneRadPerSec: Double = 0.05

    var onSample: ((MotionSample) -> Void)?

    private let motionManager = CMMotionManager()
    private let processingQueue: OperationQueue

    var isAvailable: Bool { motionManager.isDeviceMotionAvailable }
    var isRunning: Bool { motionManager.isDeviceMotionActive }

    init() {
        self.processingQueue = OperationQueue()
        processingQueue.name = "OpenWii.MotionEngine"
        processingQueue.maxConcurrentOperationCount = 1
    }

    func start(updateHz: Double = MotionEngine.defaultUpdateHz) {
        guard motionManager.isDeviceMotionAvailable else {
            print("MotionEngine: device motion unavailable on this device")
            return
        }
        motionManager.deviceMotionUpdateInterval = 1.0 / updateHz
        motionManager.startDeviceMotionUpdates(to: processingQueue) { [weak self] motion, error in
            guard let self = self else { return }
            if let error = error {
                print("MotionEngine: \(error.localizedDescription)")
                return
            }
            guard let motion = motion else { return }
            let sample = self.process(motion)
            self.onSample?(sample)
        }
    }

    func stop() {
        motionManager.stopDeviceMotionUpdates()
    }

    // Mode A: air-mouse from device-frame gyro. Pitch (x) → dy, yaw (z) → dx.
    // Roll (y) is ignored — using it for X made left/right feel weak and inverted
    // compared to up/down. Signs: point left/up → negative/negative world delta.
    // dy = -rotationRate.x matches AGENTS.md / HLD §2.2.
    private func process(_ motion: CMDeviceMotion) -> MotionSample {
        let rx = motion.rotationRate.x
        let rz = motion.rotationRate.z
        let magnitude = (rx * rx + rz * rz).squareRoot()

        let scale: Double
        if magnitude < deadZoneRadPerSec {
            scale = 0.0
        } else if magnitude < deadZoneRadPerSec * 2.0 {
            scale = (magnitude - deadZoneRadPerSec) / deadZoneRadPerSec
        } else {
            scale = 1.0
        }

        let dx = -rz * sensitivityX * scale
        let dy = -rx * sensitivityY * scale

        let q = motion.attitude.quaternion
        let quat = simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w)

        return MotionSample(dx: dx, dy: dy, quaternion: quat, timestamp: motion.timestamp)
    }

    deinit { stop() }
}
