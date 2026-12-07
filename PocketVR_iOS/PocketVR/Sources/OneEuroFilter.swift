import Foundation
import simd

/// Adaptive 1-Euro smoothing filter for lag-free VR 3D hand tracking on iOS.
final class OneEuroFilter1D {
    private let minCutoff: Float
    private let beta: Float
    private let dCutoff: Float
    private var initialized = false
    private var prevVal: Float = 0
    private var prevDeriv: Float = 0
    private var prevTime: TimeInterval = 0

    init(minCutoff: Float = 2.4, beta: Float = 0.65, dCutoff: Float = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    func reset() {
        initialized = false
        prevVal = 0
        prevDeriv = 0
        prevTime = 0
    }

    func filter(_ value: Float, timestamp: TimeInterval) -> Float {
        if !initialized {
            initialized = true
            prevVal = value
            prevDeriv = 0
            prevTime = timestamp
            return value
        }
        let dt = Float(timestamp - prevTime)
        if dt <= 1e-5 { return prevVal }
        prevTime = timestamp

        let rawDeriv = (value - prevVal) / dt
        let ed = lowPass(rawDeriv, prev: prevDeriv, a: alpha(dt: dt, cutoff: dCutoff))
        prevDeriv = ed

        let cutoff = minCutoff + beta * abs(ed)
        let out = lowPass(value, prev: prevVal, a: alpha(dt: dt, cutoff: cutoff))
        prevVal = out
        return out
    }

    private func alpha(dt: Float, cutoff: Float) -> Float {
        let tau = 1.0 / (2.0 * Float.pi * max(cutoff, 0.01))
        return 1.0 / (1.0 + tau / dt)
    }

    private func lowPass(_ x: Float, prev: Float, a: Float) -> Float {
        prev + a * (x - prev)
    }
}

final class OneEuroFilterVec3 {
    private let fx: OneEuroFilter1D
    private let fy: OneEuroFilter1D
    private let fz: OneEuroFilter1D

    init(minCutoff: Float, beta: Float, dCutoff: Float = 1.0) {
        fx = OneEuroFilter1D(minCutoff: minCutoff, beta: beta, dCutoff: dCutoff)
        fy = OneEuroFilter1D(minCutoff: minCutoff, beta: beta, dCutoff: dCutoff)
        fz = OneEuroFilter1D(minCutoff: minCutoff, beta: beta, dCutoff: dCutoff)
    }

    func reset() {
        fx.reset(); fy.reset(); fz.reset()
    }

    func filter(_ v: SIMD3<Float>, timestamp: TimeInterval) -> SIMD3<Float> {
        SIMD3<Float>(
            fx.filter(v.x, timestamp: timestamp),
            fy.filter(v.y, timestamp: timestamp),
            fz.filter(v.z, timestamp: timestamp)
        )
    }
}
