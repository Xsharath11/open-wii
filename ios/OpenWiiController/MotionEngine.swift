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

    var sensitivityX: Double = 3200.0
    var sensitivityY: Double = 3200.0
    var rollBlend: Double = 0.35
    var deadZoneRadPerSec: Double = 0.025
    var smoothing: Double = 0.42
    var flickBoost: Double = 1.15

    private var filteredDx: Double = 0
    private var filteredDy: Double = 0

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
        filteredDx = 0
        filteredDy = 0
    }

    // Mode A: screen-plane gyro, light smoothing, extra gain on flicks.
    // Yaw (z) + a little roll (y) → dx; pitch (x) → dy. dy = -rotationRate.x (HLD §2.2).
    private func process(_ motion: CMDeviceMotion) -> MotionSample {
        let dxRaw = -motion.rotationRate.z - motion.rotationRate.y * rollBlend
        let dyRaw = -motion.rotationRate.x
        filteredDx += (dxRaw - filteredDx) * smoothing
        filteredDy += (dyRaw - filteredDy) * smoothing

        let magnitude = (filteredDx * filteredDx + filteredDy * filteredDy).squareRoot()
        let scale: Double
        if magnitude < deadZoneRadPerSec {
            scale = 0.0
        } else if magnitude < deadZoneRadPerSec * 2.0 {
            scale = (magnitude - deadZoneRadPerSec) / deadZoneRadPerSec
        } else {
            scale = 1.0
        }

        let boost = 1.0 + min(magnitude * flickBoost, 1.6)
        let dx = filteredDx * sensitivityX * scale * boost
        let dy = filteredDy * sensitivityY * scale * boost

        let q = motion.attitude.quaternion
        let quat = simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w)

        return MotionSample(dx: dx, dy: dy, quaternion: quat, timestamp: motion.timestamp)
    }

    deinit { stop() }
}
