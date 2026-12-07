import Foundation
import ARKit
import AVFoundation
import CoreMotion
import UIKit
import simd

protocol CameraFrameConsumer: AnyObject {
    func handleCameraPixelBuffer(_ pixelBuffer: CVPixelBuffer, timestamp: TimeInterval, orientation: CGImagePropertyOrientation)
}

/// Unified 6DoF Head Tracker + Shared Camera Provider for iPhone:
/// Uses ARKit (`ARWorldTrackingConfiguration`) when available so 6DoF positional/rotational tracking,
/// camera passthrough, and Vision 3D hand tracking share the exact same camera stream without hardware conflicts.
/// Automatically falls back to CoreMotion + AVCaptureSession when ARKit is disabled or unavailable.
final class HeadTracker6DoF: NSObject, ARSessionDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    weak var handConsumer: CameraFrameConsumer?
    var onPassthroughPixelBuffer: ((CVPixelBuffer) -> Void)?

    private(set) var is6DofArKitActive = false
    private(set) var modeLabel: String = "Инициализация..."

    var useArKit6DoF: Bool = true {
        didSet { if oldValue != useArKit6DoF { restartTracking() } }
    }
    var useCameraHands: Bool = true
    var visionOrientation: CGImagePropertyOrientation = .up

    private let arSession = ARSession()
    private let motionManager = CMMotionManager()
    private var avSession: AVCaptureSession?
    private let captureQueue = DispatchQueue(label: "com.pocketvr.os.camera", qos: .userInteractive)

    private var baseYawOffsetRad: Float = 0
    private var basePosOffset = SIMD3<Float>(0, 0, 0)
    private var latestRawHeadTransform = matrix_identity_float4x4
    private var currentHeadTransform = matrix_identity_float4x4
    private var virtualOffset = SIMD3<Float>(0, 0, 0)
    private let stateLock = NSLock()

    func start() {
        restartTracking()
    }

    func stop() {
        arSession.pause()
        motionManager.stopDeviceMotionUpdates()
        avSession?.stopRunning()
        avSession = nil
    }

    func recenter() {
        stateLock.lock()
        let col2 = latestRawHeadTransform.columns.2
        let rawYaw = atan2(col2.x, col2.z)
        baseYawOffsetRad = rawYaw
        basePosOffset = SIMD3<Float>(latestRawHeadTransform.columns.3.x, latestRawHeadTransform.columns.3.y, latestRawHeadTransform.columns.3.z)
        virtualOffset = SIMD3<Float>(0, 0, 0)
        stateLock.unlock()
    }

    func moveBy(deltaWorld: SIMD3<Float>) {
        stateLock.lock()
        virtualOffset += deltaWorld
        stateLock.unlock()
    }

    func headTransformMatrix() -> simd_float4x4 {
        stateLock.lock()
        let m = currentHeadTransform
        stateLock.unlock()
        return m
    }

    private func restartTracking() {
        arSession.pause()
        motionManager.stopDeviceMotionUpdates()
        avSession?.stopRunning()
        avSession = nil

        let arSupported = ARWorldTrackingConfiguration.isSupported
        if useArKit6DoF && arSupported {
            is6DofArKitActive = true
            modeLabel = useCameraHands ? "6DoF ARKit + Чёрные 3D-руки" : "6DoF ARKit"
            arSession.delegate = self
            let cfg = ARWorldTrackingConfiguration()
            cfg.worldAlignment = .gravity
            cfg.planeDetection = []
            arSession.run(cfg, options: [.resetTracking, .removeExistingAnchors])
        } else {
            is6DofArKitActive = false
            modeLabel = useCameraHands ? "Gyro 6DoF + Руки Vision" : "Gyro 6DoF"
            startCoreMotion()
            if useCameraHands {
                startFallbackCaptureSession()
            }
        }
    }

    private func startCoreMotion() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 90.0
        motionManager.startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical, to: .main) { [weak self] motion, _ in
            guard let self = self, let m = motion else { return }
            let rm = m.attitude.rotationMatrix
            // Convert CoreMotion (portrait sensor axes) into landscape VR viewing transform
            var mat = matrix_identity_float4x4
            mat.columns.0 = SIMD4<Float>(Float(rm.m11), Float(rm.m21), Float(rm.m31), 0)
            mat.columns.1 = SIMD4<Float>(Float(rm.m12), Float(rm.m22), Float(rm.m32), 0)
            mat.columns.2 = SIMD4<Float>(Float(rm.m13), Float(rm.m23), Float(rm.m33), 0)
            // Landscape-right camera alignment
            let rotZ90 = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(0, 0, 1)))
            let rotX90 = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0)))
            let worldCam = rotX90 * mat * rotZ90
            self.applyRawTransform(worldCam)
        }
    }

    private func startFallbackCaptureSession() {
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    DispatchQueue.main.async { self?.restartTracking() }
                }
            }
            return
        }
        guard auth == .authorized else { return }
        let session = AVCaptureSession()
        session.sessionPreset = .vga640x480
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        out.setSampleBufferDelegate(self, queue: captureQueue)
        if session.canAddOutput(out) { session.addOutput(out) }

        avSession = session
        captureQueue.async { session.startRunning() }
    }

    // MARK: - ARSessionDelegate
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        applyRawTransform(frame.camera.transform)
        onPassthroughPixelBuffer?(frame.capturedImage)
        if useCameraHands {
            handConsumer?.handleCameraPixelBuffer(
                frame.capturedImage,
                timestamp: frame.timestamp,
                orientation: currentVisionOrientation()
            )
        }
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        onPassthroughPixelBuffer?(pb)
        if useCameraHands {
            handConsumer?.handleCameraPixelBuffer(pb, timestamp: ts, orientation: currentVisionOrientation())
        }
    }

    private func applyRawTransform(_ raw: simd_float4x4) {
        stateLock.lock()
        latestRawHeadTransform = raw
        let yawMatrix = simd_float4x4(simd_quatf(angle: -baseYawOffsetRad, axis: SIMD3<Float>(0, 1, 0)))
        var adjusted = yawMatrix * raw
        let rawPos = SIMD3<Float>(raw.columns.3.x, raw.columns.3.y, raw.columns.3.z)
        let rel = rawPos - basePosOffset
        let rotRel4 = yawMatrix * SIMD4<Float>(rel.x, rel.y, rel.z, 0)
        adjusted.columns.3 = SIMD4<Float>(
            rotRel4.x + virtualOffset.x,
            rotRel4.y + 1.60 + virtualOffset.y,
            rotRel4.z + virtualOffset.z,
            1
        )
        currentHeadTransform = adjusted
        stateLock.unlock()
    }

    private func currentVisionOrientation() -> CGImagePropertyOrientation {
        return visionOrientation
    }
}
