import SwiftUI
import ARKit
import SceneKit
import AVFoundation
import Photos
import UIKit

@main
struct NightVisionApp: App {
    var body: some Scene { WindowGroup { ScannerView().preferredColorScheme(.dark) } }
}

@MainActor final class ScanState: ObservableObject {
    @Published var info = "LiDAR starting..."
    @Published var count = 0
    @Published var mode = 0
    @Published var stride = 3
    @Published var maxDistance: Float = 5
    @Published var recording = false
    @Published var frozen = false
    @Published var shareURL: URL?
    weak var scanner: ScannerController?
}

struct ScannerView: View {
    @StateObject var state = ScanState()
    @State private var showShare = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScannerRepresentable(state: state).ignoresSafeArea()
            VStack {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("LiDAR // NIGHT VISION").bold().foregroundStyle(.green)
                        Text(state.info).font(.caption2)
                    }
                    Spacer()
                    Text("\(state.count) PTS").foregroundStyle(.green)
                }
                .font(.system(size: 12, design: .monospaced))
                .padding(16).background(.black.opacity(0.75))
                Spacer()
                VStack(spacing: 12) {
                    HStack {
                        Button("📷 写真") { state.scanner?.photo() }
                        Spacer()
                        Button(state.recording ? "⏹ 停止" : "⏺ 動画") {
                            if state.recording { state.scanner?.stopVideo() }
                            else { state.scanner?.startVideo() }
                        }
                        Spacer()
                        Button("⬡ PLY保存") { state.scanner?.savePLY() }
                    }
                    Picker("表示", selection: $state.mode) {
                        Text("NIGHT").tag(0)
                        Text("DEPTH").tag(1)
                        Text("ICE").tag(2)
                    }.pickerStyle(.segmented)
                    HStack {
                        Text("点密度")
                        Picker("点密度", selection: $state.stride) {
                            Text("高").tag(2)
                            Text("中").tag(3)
                            Text("低").tag(5)
                        }.pickerStyle(.segmented)
                    }
                    HStack {
                        Text("距離")
                        Slider(value: $state.maxDistance, in: 1.5...8)
                        Text(String(format: "%.1fm", state.maxDistance))
                    }
                    HStack {
                        Button(state.frozen ? "▶ 再開" : "⏸ 一時停止") { state.frozen.toggle() }
                        Spacer()
                        Text("DRAG TO ROTATE")
                    }.font(.caption2)
                }
                .font(.system(size: 13, design: .monospaced))
                .buttonStyle(.bordered)
                .tint(.green)
                .padding(15)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .padding(10)
            }
        }
        .onChange(of: state.shareURL) { showShare = $0 != nil }
        .sheet(isPresented: $showShare) {
            if let url = state.shareURL { ShareView(url: url) }
        }
    }
}

struct ShareView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ScannerRepresentable: UIViewControllerRepresentable {
    let state: ScanState
    func makeUIViewController(context: Context) -> ScannerController {
        let vc = ScannerController()
        vc.state = state
        state.scanner = vc
        return vc
    }
    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

final class ScannerController: UIViewController, ARSessionDelegate {
    var state: ScanState!
    let sceneView = SCNView()
    let cloudNode = SCNNode()
    let cameraNode = SCNNode()
    let session = ARSession()
    private var lastFrameDate: TimeInterval = 0
    private var lastPoints: [SIMD3<Float>] = []
    private var lastDepths: [Float] = []
    private var writer: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var videoURL: URL?
    private var videoClock: CADisplayLink?
    private var videoStart: CFTimeInterval = 0
    private var videoFrame = 0
    private var writing = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        sceneView.frame = view.bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.backgroundColor = .black
        sceneView.autoenablesDefaultLighting = false
        sceneView.allowsCameraControl = true
        sceneView.scene = SCNScene()
        sceneView.scene?.rootNode.addChildNode(cloudNode)
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.01
        cameraNode.camera?.zFar = 20
        cameraNode.position = SCNVector3(0, 0, 0)
        sceneView.scene?.rootNode.addChildNode(cameraNode)
        sceneView.pointOfView = cameraNode
        view.addSubview(sceneView)
        session.delegate = self
        guard ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) else {
            state.info = "This device does not support LiDAR depth"
            return
        }
        let config = ARWorldTrackingConfiguration()
        config.frameSemantics = [.sceneDepth]
        session.run(config)
        state.info = "Scanning..."
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        session.pause()
        if state.recording { stopVideo() }
    }
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard let depthData = frame.sceneDepth else { return }
        let now = CACurrentMediaTime()
        if now - lastFrameDate < 0.10 { return }
        lastFrameDate = now
        DispatchQueue.main.async { [weak self] in self?.rebuild(frame: frame, depthData: depthData) }
    }
    private func rebuild(frame: ARFrame, depthData: ARDepthData) {
        guard !state.frozen else { return }
        let depth = depthData.depthMap
        CVPixelBufferLockBaseAddress(depth, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depth, .readOnly) }
        guard let ptr = CVPixelBufferGetBaseAddress(depth)?.assumingMemoryBound(to: Float32.self) else { return }
        let w = CVPixelBufferGetWidth(depth)
        let h = CVPixelBufferGetHeight(depth)
        let bytes = CVPixelBufferGetBytesPerRow(depth) / MemoryLayout<Float32>.size
        let intr = frame.camera.intrinsics
        let scaleX = Float(w) / Float(CVPixelBufferGetWidth(frame.capturedImage))
        let scaleY = Float(h) / Float(CVPixelBufferGetHeight(frame.capturedImage))
        let fx = intr.columns.0.x * scaleX
        let fy = intr.columns.1.y * scaleY
        let cx = intr.columns.2.x * scaleX
        let cy = intr.columns.2.y * scaleY
        let step = max(1, state.stride)
        var points = [SIMD3<Float>]()
        var distances = [Float]()
        points.reserveCapacity(w * h / (step * step))
        for y in Swift.stride(from: 0, to: h, by: step) {
            for x in Swift.stride(from: 0, to: w, by: step) {
                let z = ptr[y * bytes + x]
                if !z.isFinite || z < 0.15 || z > state.maxDistance { continue }
                points.append(SIMD3((Float(x) - cx) * z / fx, -(Float(y) - cy) * z / fy, -z))
                distances.append(z)
            }
        }
        lastPoints = points
        lastDepths = distances
        state.count = points.count
        state.info = "Depth \(w)x\(h) • \(String(format: "%.1f", state.maxDistance))m"
        var vertices = [SCNVector3]()
        var colors = [SIMD4<Float>]()
        vertices.reserveCapacity(points.count)
        colors.reserveCapacity(points.count)
        for (i, p) in points.enumerated() {
            vertices.append(SCNVector3(p.x, p.y, p.z))
            let d = distances[i] / max(state.maxDistance, 0.01)
            switch state.mode {
            case 1: colors.append(SIMD4(1-d, d, 0.2, 1))
            case 2: colors.append(SIMD4(0.2, 0.5 + 0.5*(1-d), 1, 1))
            default: colors.append(SIMD4(0.05, 0.5 + 0.5*(1-d), 0.15, 1))
            }
        }
        guard !vertices.isEmpty else { cloudNode.geometry = nil; return }
        let vertexData = vertices.withUnsafeBytes { Data($0) }
        let colorData = colors.withUnsafeBytes { Data($0) }
        let vsource = SCNGeometrySource(data: vertexData, semantic: .vertex,
                                       vectorCount: vertices.count, usesFloatComponents: true,
                                       componentsPerVector: 3, bytesPerComponent: 4,
                                       dataOffset: 0, dataStride: MemoryLayout<SCNVector3>.stride)
        let csource = SCNGeometrySource(data: colorData, semantic: .color,
                                       vectorCount: colors.count, usesFloatComponents: true,
                                       componentsPerVector: 4, bytesPerComponent: 4,
                                       dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let indices = Array(UInt32(0)..<UInt32(vertices.count))
        let element = SCNGeometryElement(indices: indices, primitiveType: .point)
        element.pointSize = 3
        element.minimumPointScreenSpaceRadius = 1
        element.maximumPointScreenSpaceRadius = 5
        let geo = SCNGeometry(sources: [vsource, csource], elements: [element])
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.isDoubleSided = true
        geo.materials = [mat]
        cloudNode.geometry = geo
    }
    func photo() {
        let shot = sceneView.snapshot()
        UIImageWriteToSavedPhotosAlbum(shot, self, #selector(photoSaved(_:didFinishSavingWithError:contextInfo:)), nil)
    }
    @objc private func photoSaved(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeMutableRawPointer?) {
        state.info = error == nil ? "Photo saved" : "Photo error: \(error!.localizedDescription)"
    }
    func savePLY() {
        guard !lastPoints.isEmpty else { state.info = "No point cloud yet"; return }
        var text = "ply\nformat ascii 1.0\nelement vertex \(lastPoints.count)\nproperty float x\nproperty float y\nproperty float z\nend_header\n"
        for p in lastPoints { text += "\(p.x) \(p.y) \(p.z)\n" }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LiDAR-\(Int(Date().timeIntervalSince1970)).ply")
        do { try text.write(to: url, atomically: true, encoding: .utf8); state.shareURL = url }
        catch { state.info = "PLY error: \(error.localizedDescription)" }
    }
    func startVideo() {
        guard !state.recording else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LiDAR-\(Int(Date().timeIntervalSince1970)).mp4")
        do {
            let w = 720, h = 1280
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: w, AVVideoHeightKey: h,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000]
            ])
            input.expectsMediaDataInRealTime = true
            let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                    kCVPixelBufferWidthKey as String: w,
                    kCVPixelBufferHeightKey as String: h,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:]
                ])
            guard writer.canAdd(input) else { state.info = "Cannot add video track"; return }
            writer.add(input)
            guard writer.startWriting() else { state.info = "Video start failed"; return }
            writer.startSession(atSourceTime: .zero)
            self.writer = writer
            writerInput = input
            adaptor = adapter
            videoURL = url
            videoFrame = 0
            videoStart = CACurrentMediaTime()
            state.recording = true
            videoClock = CADisplayLink(target: self, selector: #selector(recordTick))
            videoClock?.preferredFramesPerSecond = 10
            videoClock?.add(to: .main, forMode: .common)
        } catch { state.info = "Video error: \(error.localizedDescription)" }
    }
    @objc private func recordTick() {
        guard let input = writerInput, input.isReadyForMoreMediaData,
              let pool = adaptor?.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let pixel = buffer else { return }
        let image = sceneView.snapshot()
        CVPixelBufferLockBaseAddress(pixel, [])
        defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: 720, height: 1280,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue),
              let cgImage = image.cgImage else { return }
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 720, height: 1280))
        let aspect = CGFloat(cgImage.width) / CGFloat(cgImage.height)
        let drawW = min(720.0, 1280.0 * aspect)
        let drawH = drawW / aspect
        ctx.draw(cgImage, in: CGRect(x: (720 - drawW)/2, y: (1280 - drawH)/2, width: drawW, height: drawH))
        adaptor?.append(pixel, withPresentationTime: CMTime(value: CMTimeValue(videoFrame), timescale: 10))
        videoFrame += 1
    }
    func stopVideo() {
        guard state.recording else { return }
        videoClock?.invalidate()
        videoClock = nil
        state.recording = false
        writerInput?.markAsFinished()
        let url = videoURL
        let currentWriter = writer
        writer = nil
        writerInput = nil
        adaptor = nil
        currentWriter?.finishWriting { [weak self] in
            guard let self = self, let url = url else { return }
            DispatchQueue.main.async {
                if currentWriter?.status == .completed { self.state.shareURL = url; self.state.info = "Video ready to share" }
                else { self.state.info = "Video export failed" }
            }
        }
    }
}