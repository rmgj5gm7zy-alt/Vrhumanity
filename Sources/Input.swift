import UIKit
import GameController
import CoreMotion
import simd

// One DualShock 4: orientation from its own gyro + accelerometer.
final class Pad {
    var controller: GCController?
    var q = simd_quatf(angle: 0, axis: [0, 1, 0])
    private var basis = matrix_identity_float3x3
    private var calibrated = false

    var gp: GCExtendedGamepad? { controller?.extendedGamepad }
    var hasMotion: Bool { controller?.motion != nil }

    func attach(_ c: GCController) {
        controller = c
        c.motion?.sensorsActive = true
        calibrated = false
    }

    // Hold level, pointing forward, while calibrating.
    func calibrate() { calibrated = false }

    func update(dt: Float) {
        guard let m = controller?.motion else { return }
        if m.sensorsRequireManualActivation && !m.sensorsActive { m.sensorsActive = true }
        let a = SIMD3<Float>(Float(m.acceleration.x), Float(m.acceleration.y), Float(m.acceleration.z))
        let mag = simd_length(a)

        if !calibrated {
            guard mag > 0.8, mag < 1.2 else { return }
            // Find "up" from gravity, so we don't assume the sensor's axis layout.
            let up = -a / mag
            let right = simd_normalize(SIMD3<Float>(1, 0, 0) - up * up.x)
            basis = simd_float3x3(rows: [right, up, simd_cross(right, up)])
            q = simd_quatf(angle: 0, axis: [0, 1, 0])
            calibrated = true
        }

        let r = m.rotationRate
        let w = basis * SIMD3<Float>(Float(r.x), Float(r.y), Float(r.z))
        let speed = simd_length(w)
        if speed > 0.02 {
            q = simd_normalize(q * simd_quatf(angle: speed * dt, axis: w / speed))
        }

        // Gravity corrects pitch/roll drift. Yaw drift needs a manual recalibrate.
        if abs(mag - 1) < 0.15 {
            let measured = q.act(basis * (a / mag))
            let axis = simd_cross(measured, SIMD3<Float>(0, -1, 0))
            let s = simd_length(axis)
            if s > 0.001 {
                q = simd_normalize(simd_quatf(angle: asin(min(s, 1)) * 0.02, axis: axis / s) * q)
            }
        }
    }
}

// Head tracking from the iPad's own sensors.
final class Head {
    private let motion = CMMotionManager()
    private var yawZero: Float?

    func start() {
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical)
    }

    func recenter() { yawZero = nil }

    func orientation() -> simd_quatf {
        guard let a = motion.deviceMotion?.attitude.quaternion else {
            return simd_quatf(angle: 0, axis: [0, 1, 0])
        }
        let device = simd_quatf(ix: Float(a.x), iy: Float(a.y), iz: Float(a.z), r: Float(a.w))
        let window = UIApplication.shared.connectedScenes.first as? UIWindowScene
        var roll: Float = 0
        switch window?.interfaceOrientation {
        case .landscapeRight?: roll = -.pi / 2
        case .landscapeLeft?: roll = .pi / 2
        case .portraitUpsideDown?: roll = .pi
        default: break
        }
        let q = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0]) * device
            * simd_quatf(angle: roll, axis: [0, 0, 1])
        let f = q.act(SIMD3<Float>(0, 0, -1))
        let zero = yawZero ?? atan2(-f.x, -f.z)
        yawZero = zero
        return simd_quatf(angle: -zero, axis: [0, 1, 0]) * q
    }
}
