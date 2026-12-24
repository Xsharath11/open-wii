import Foundation
import CoreMotion
import simd

struct MotionSample {
    let dx: Double
    let dy: Double
    let bladeAngle: Double
    let quaternion: simd_quatd
    let timestamp: TimeInterval
}

final class MotionEngine {
    static let defaultUpdateHz: Double = 100.0

    var sensitivityX: Double = 10000.0
    var sensitivityY: Double = 10000.0
    var deadZoneMetersPerSec: Double = 0.016
    var smoothing: Double = 0.45
    var flickBoost: Double = 0.4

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
        let available = CMMotionManager.availableAttitudeReferenceFrames()
        let frame: CMAttitudeReferenceFrame = available.contains(.xArbitraryCorrectedZVertical)
            ? .xArbitraryCorrectedZVertical
            : .xArbitraryZVertical
        motionManager.startDeviceMotionUpdates(
            using: frame,
            to: processingQueue
        ) { [weak self] motion, error in
            guard let self = self else { return }
            if let error = error {
                print("MotionEngine: \(error.localizedDescription)")
                return
            }
            guard let motion = motion else { return }
            self.onSample?(self.process(motion))
        }
    }

    func stop() {
        motionManager.stopDeviceMotionUpdates()
        filteredDx = 0
        filteredDy = 0
    }

    // Knife hold: bottom long edge is the blade (right-handed, screen facing left).
    // Pointer follows the velocity of a point on that edge, projected onto the
    // vertical "TV" plane. dx/dy are not air-mouse pitch/yaw.
    private func process(_ motion: CMDeviceMotion) -> MotionSample {
        let g = SIMD3<Double>(motion.gravity.x, motion.gravity.y, motion.gravity.z)
        let omega = SIMD3<Double>(
            motion.rotationRate.x,
            motion.rotationRate.y,
            motion.rotationRate.z
        )

        let bladeSign: Double = g.x >= 0 ? 1.0 : -1.0
        let bladeN = SIMD3<Double>(bladeSign, 0, 0)
        let bladeT = SIMD3<Double>(0, 1, 0)
        let r = bladeN * 0.038 + bladeT * 0.07
        let v = simd_cross(omega, r)

        var up = -g
        let upLen = simd_length(up)
        if upLen > 0.2 {
            up /= upLen
        } else {
            up = SIMD3<Double>(0, 1, 0)
        }

        var forward = bladeT - up * simd_dot(bladeT, up)
        if simd_length(forward) < 0.2 {
            forward = simd_cross(up, bladeN)
        }
        let fLen = simd_length(forward)
        if fLen < 1e-5 {
            return sample(dx: 0, dy: 0, angle: 0, motion: motion)
        }
        forward /= fLen
        var right = simd_cross(up, forward)
        let rightLen = simd_length(right)
        if rightLen < 1e-5 {
            return sample(dx: 0, dy: 0, angle: 0, motion: motion)
        }
        right /= rightLen

        let dxRaw = -simd_dot(v, right)
        let dyRaw = -simd_dot(v, up)
        filteredDx += (dxRaw - filteredDx) * smoothing
        filteredDy += (dyRaw - filteredDy) * smoothing

        let magnitude = (filteredDx * filteredDx + filteredDy * filteredDy).squareRoot()
        let scale: Double
        if magnitude < deadZoneMetersPerSec {
            scale = 0.0
        } else if magnitude < deadZoneMetersPerSec * 2.0 {
            scale = (magnitude - deadZoneMetersPerSec) / deadZoneMetersPerSec
        } else {
            scale = 1.0
        }

        let boost = 1.0 + min(magnitude * flickBoost * 4.0, 0.5)
        let dx = filteredDx * sensitivityX * scale * boost
        let dy = filteredDy * sensitivityY * scale * boost

        let bx = simd_dot(bladeT, right)
        let by = -simd_dot(bladeT, up)
        let angle = atan2(by, bx)

        return sample(dx: dx, dy: dy, angle: angle, motion: motion)
    }

    private func sample(dx: Double, dy: Double, angle: Double, motion: CMDeviceMotion) -> MotionSample {
        let q = motion.attitude.quaternion
        let quat = simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w)
        return MotionSample(dx: dx, dy: dy, bladeAngle: angle, quaternion: quat, timestamp: motion.timestamp)
    }

    deinit { stop() }
}
