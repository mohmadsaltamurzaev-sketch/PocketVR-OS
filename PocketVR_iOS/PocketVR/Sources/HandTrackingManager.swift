import Foundation
import Vision
import UIKit
import CoreVideo
import CoreImage
import simd

struct TrackedHandState {
    var tracked: Bool = false
    var isRight: Bool = true
    var jointsHeadSpace: [SIMD3<Float>] = Array(repeating: .zero, count: 21)
    var pinched: Bool = false
    var pinchPosHead: SIMD3<Float> = .zero
    var palmCenterHead: SIMD3<Float> = .zero
    var palmForwardHead: SIMD3<Float> = SIMD3<Float>(0, 0, -1)
    var laserOriginHead: SIMD3<Float> = .zero
    var laserDirHead: SIMD3<Float> = SIMD3<Float>(0, 0, -1)
    var timestamp: TimeInterval = 0
}

/// Real-time 21-point hand tracking via Apple Vision (`VNDetectHumanHandPoseRequest`)
/// with 1-Euro filtering and stabilized multi-pair pinhole depth for rock-solid black 3D hands.
final class HandTrackingManager: CameraFrameConsumer {
    private let request: VNDetectHumanHandPoseRequest = {
        let req = VNDetectHumanHandPoseRequest()
        req.maximumHandCount = 2
        return req
    }()

    private let visionQueue = DispatchQueue(label: "com.pocketvr.os.handvision", qos: .userInteractive)
    private let busyLock = NSLock()
    private var isBusy = false
    private var lastSubmitNs: UInt64 = 0

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
    private let srgbColorSpace = CGColorSpaceCreateDeviceRGB()
    private var pixelBufferPool: CVPixelBufferPool?
    private let poolWidth = 320
    private let poolHeight = 240

    private let stateLock = NSLock()
    private var hands: [TrackedHandState] = [
        TrackedHandState(isRight: false),
        TrackedHandState(isRight: true)
    ]

    private let jointFilters: [[OneEuroFilterVec3]] = (0..<2).map { _ in
        (0..<21).map { idx in
            let isTip = (idx == 4 || idx == 8 || idx == 12 || idx == 16 || idx == 20)
            return OneEuroFilterVec3(minCutoff: isTip ? 3.2 : 2.6, beta: isTip ? 0.95 : 0.70)
        }
    }
    private let depthFilters: [OneEuroFilter1D] = [
        OneEuroFilter1D(minCutoff: 2.2, beta: 0.45),
        OneEuroFilter1D(minCutoff: 2.2, beta: 0.45)
    ]

    var palmWidthMeters: Float = 0.085
    var horizontalFovDeg: Float = 68.0

    func snapshotHands(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> [TrackedHandState] {
        stateLock.lock()
        var out = hands
        for i in 0..<2 {
            if out[i].tracked && (now - out[i].timestamp) > 0.24 {
                out[i].tracked = false
                out[i].pinched = false
            }
        }
        stateLock.unlock()
        return out
    }

    private func dequeueSmallBuffer() -> CVPixelBuffer? {
        if pixelBufferPool == nil {
            let poolAttrs: [String: Any] = [
                kCVPixelBufferPoolMinimumBufferCountKey as String: 3
            ]
            let bufAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: poolWidth,
                kCVPixelBufferHeightKey as String: poolHeight,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
            ]
            var pool: CVPixelBufferPool?
            CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, bufAttrs as CFDictionary, &pool)
            pixelBufferPool = pool
        }
        guard let pool = pixelBufferPool else { return nil }
        var outBuf: CVPixelBuffer?
        let rc = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuf)
        return rc == kCVReturnSuccess ? outBuf : nil
    }

    func handleCameraPixelBuffer(_ pixelBuffer: CVPixelBuffer, timestamp: TimeInterval, orientation: CGImagePropertyOrientation) {
        let nowNs = DispatchTime.now().uptimeNanoseconds
        busyLock.lock()
        if isBusy || (nowNs - lastSubmitNs) < 13_000_000 {
            busyLock.unlock()
            return
        }
        isBusy = true
        lastSubmitNs = nowNs
        busyLock.unlock()

        // GPU-downsample ARKit capturedImage synchronously into a small 320x240 buffer so
        // ARFrame pool buffers are never starved and Vision runs 5-8x faster with zero lag.
        var workBuf: CVPixelBuffer?
        if CVPixelBufferGetWidth(pixelBuffer) > poolWidth, let small = dequeueSmallBuffer() {
            let ci = CIImage(cvPixelBuffer: pixelBuffer)
            let ext = ci.extent
            if ext.width > 1 && ext.height > 1 {
                let sx = CGFloat(poolWidth) / ext.width
                let sy = CGFloat(poolHeight) / ext.height
                let scaled = ci.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                ciContext.render(scaled, to: small, bounds: CGRect(x: 0, y: 0, width: poolWidth, height: poolHeight), colorSpace: srgbColorSpace)
                workBuf = small
            }
        }
        let targetBuffer = workBuf ?? pixelBuffer

        visionQueue.async { [weak self] in
            defer {
                self?.busyLock.lock()
                self?.isBusy = false
                self?.busyLock.unlock()
            }
            guard let self = self else { return }
            autoreleasepool {
                let handler = VNImageRequestHandler(cvPixelBuffer: targetBuffer, orientation: orientation, options: [:])
                do {
                    try handler.perform([self.request])
                    let obs = self.request.results ?? []
                    self.processObservations(obs, timestamp: ProcessInfo.processInfo.systemUptime)
                } catch {
                    // Ignore transient frame failure
                }
            }
        }
    }

    private func processObservations(_ observations: [VNHumanHandPoseObservation], timestamp: TimeInterval) {
        let tanHalfX = tan((horizontalFovDeg * 0.5) * .pi / 180.0)
        let tanHalfY = tanHalfX * 0.75

        var seen = [false, false]
        stateLock.lock()

        for (idx, ob) in observations.prefix(2).enumerated() {
            guard let pts = extract21NormalizedPoints(ob) else { continue }

            // Assign slot by chirality when available (fallback to X position)
            let isRight: Bool
            if #available(iOS 14.0, *) {
                if ob.chirality == .left { isRight = false }
                else if ob.chirality == .right { isRight = true }
                else { isRight = pts[0].x >= 0.5 || idx == 1 }
            } else {
                isRight = pts[0].x >= 0.5
            }
            let slot = isRight ? 1 : 0
            seen[slot] = true

            // Stabilized multi-pair depth estimate (resistant to hand tilting)
            let w5 = pts[5], w17 = pts[17], w0 = pts[0], w9 = pts[9]
            let spanW = hypot((w5.x - w17.x) * 2 * tanHalfX, (w5.y - w17.y) * 2 * tanHalfY)
            let spanL = hypot((w9.x - w0.x) * 2 * tanHalfX, (w9.y - w0.y) * 2 * tanHalfY) * 0.90
            let angSpan = max(spanW, spanL)
            let rawDepth = angSpan > 0.025 ? min(1.25, max(0.24, palmWidthMeters / angSpan)) : 0.48
            let depthZ = min(1.25, max(0.24, depthFilters[slot].filter(rawDepth, timestamp: timestamp)))

            var h = hands[slot]
            h.isRight = isRight

            // Convert Vision bottom-left (0..1) coords to head-space meters
            let wPos = SIMD3<Float>(
                (pts[0].x * 2 - 1) * tanHalfX * depthZ,
                (pts[0].y * 2 - 1) * tanHalfY * depthZ,
                -depthZ
            )

            // Approximate finger relative Z offsets along curled digits for solid 3D appearance
            for k in 0..<21 {
                let rawP = SIMD3<Float>(
                    (pts[k].x * 2 - 1) * tanHalfX * depthZ,
                    (pts[k].y * 2 - 1) * tanHalfY * depthZ,
                    -depthZ - Float(k % 4) * 0.004
                )
                let smoothed = jointFilters[slot][k].filter(rawP, timestamp: timestamp)
                h.jointsHeadSpace[k] = k == 0 ? jointFilters[slot][0].filter(wPos, timestamp: timestamp) : smoothed
            }

            let j = h.jointsHeadSpace
            h.palmCenterHead = (j[0] + j[5] + j[9] + j[13] + j[17]) * 0.2
            let fwdRaw = j[9] - j[0]
            h.palmForwardHead = simd_length(fwdRaw) > 1e-4 ? simd_normalize(fwdRaw) : SIMD3<Float>(0, 0, -1)

            let palmSpan = simd_distance(j[5], j[17])
            let pinchDist = simd_distance(j[4], j[8])
            let ratio = palmSpan > 1e-4 ? pinchDist / palmSpan : 1.0
            if !h.pinched && ratio <= 0.42 {
                h.pinched = true
            } else if h.pinched && ratio >= 0.56 {
                h.pinched = false
            }
            h.pinchPosHead = (j[4] + j[8]) * 0.5

            let idxBone = j[8] - j[5]
            let idxDir = simd_length_squared(idxBone) > 1e-6 ? simd_normalize(idxBone) : h.palmForwardHead
            let sumAim = idxDir * 0.65 + h.palmForwardHead * 0.35
            let aimDir = simd_length_squared(sumAim) > 1e-6 ? simd_normalize(sumAim) : h.palmForwardHead
            h.laserOriginHead = j[8]
            h.laserDirHead = aimDir

            h.tracked = true
            h.timestamp = timestamp
            hands[slot] = h
        }

        for slot in 0..<2 where !seen[slot] {
            if hands[slot].tracked && (timestamp - hands[slot].timestamp) > 0.25 {
                hands[slot].tracked = false
                hands[slot].pinched = false
                depthFilters[slot].reset()
                jointFilters[slot].forEach { $0.reset() }
            }
        }
        stateLock.unlock()
    }

    private func extract21NormalizedPoints(_ ob: VNHumanHandPoseObservation) -> [SIMD2<Float>]? {
        let keys: [VNHumanHandPoseObservation.JointName] = [
            .wrist,
            .thumbCMC, .thumbMP, .thumbIP, .thumbTip,
            .indexMCP, .indexPIP, .indexDIP, .indexTip,
            .middleMCP, .middlePIP, .middleDIP, .middleTip,
            .ringMCP, .ringPIP, .ringDIP, .ringTip,
            .littleMCP, .littlePIP, .littleDIP, .littleTip
        ]
        guard let all = try? ob.recognizedPoints(.all),
              let wrist = all[.wrist], wrist.confidence > 0.15 else { return nil }

        var out = Array(repeating: SIMD2<Float>(Float(wrist.location.x), Float(wrist.location.y)), count: 21)
        for (i, key) in keys.enumerated() {
            if let pt = all[key], pt.confidence > 0.1 {
                out[i] = SIMD2<Float>(Float(pt.location.x), Float(pt.location.y))
            }
        }
        return out
    }
}
