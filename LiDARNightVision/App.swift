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
    @StateObject private var state = ScanState()
    @State private var showShare = false
    @State private var showSettings = false
    private let neon = Color(red: 0.25, green: 1.0, blue: 0.47)

    var body: some View {
        GeometryReader { screen in
            ZStack {
                Color.black.ignoresSafeArea()
                ScannerRepresentable(state: state)
                    .ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.82), .clear, .black.opacity(0.25)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)

                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(neon)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("LiDAR NIGHT VISION")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .tracking(1)
                            Text(state.info)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button { showSettings.toggle() } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(12)
                                .background(.white.opacity(0.11), in: Circle())
                        }
                        .tint(.white)
                    }
                    .padding(.horizontal, 18).padding(.top, 12)

                    HStack(spacing: 9) {
                        Circle().fill(state.frozen ? .orange : neon).frame(width: 7, height: 7)
                        Text(state.frozen ? "FROZEN" : "LIVE DEPTH")
                        Spacer()
                        Text("\(state.count.formatted()) POINTS")
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(neon)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(.black.opacity(0.7), in: Capsule())
                    .overlay(Capsule().stroke(neon.opacity(0.35)))
                    .padding(.horizontal, 18).padding(.top, 12)

                    Spacer(minLength: 12)

                    HStack {
                        Label("3D DEPTH", systemImage: "cube.transparent")
                        Spacer()
                        Button(state.frozen ? "▶ Resume" : "⏸ Freeze") {
                            state.frozen.toggle()
                        }
                    }
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(neon)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 10)

                    VStack(spacing: 13) {
                        Picker("Visual Mode", selection: $state.mode) {
                            Text("NIGHT").tag(0)
                            Text("DEPTH").tag(1)
                            Text("ICE").tag(2)
                        }
                        .pickerStyle(.segmented)

                        HStack(spacing: 12) {
                            Image(systemName: "circle.grid.cross")
                            Text("POINT DENSITY")
                            Spacer()
                            Picker("Point Density", selection: $state.stride) {
                                Text("High").tag(2)
                                Text("Medium").tag(3)
                                Text("Low").tag(5)
                            }
                            .tint(neon)
                            .labelsHidden()
                        }
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))

                        HStack {
                            Image(systemName: "ruler")
                            Text("MAX DISTANCE")
                            Spacer()
                            Text(String(format: "%.1f m", state.maxDistance))
                                .foregroundStyle(neon)
                        }
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        Slider(value: $state.maxDistance, in: 1.5...8).tint(neon)

                        HStack(spacing: 10) {
                            action("PHOTO", "camera.fill") { state.scanner?.photo() }
                            action(state.recording ? "STOP" : "RECORD",
                                   state.recording ? "stop.circle.fill" : "record.circle",
                                   primary: true) {
                                if state.recording { state.scanner?.stopVideo() }
                                else { state.scanner?.startVideo() }
                            }
                            action("PLY", "cube.transparent.fill") { state.scanner?.savePLY() }
                        }
                    }
                    .padding(16)
                    .foregroundStyle(.white)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(neon.opacity(0.30)))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                Form {
                    Section("Display") {
                        Picker("Rendering", selection: $state.mode) {
                            Text("Night").tag(0)
                            Text("Depth").tag(1)
                            Text("Ice").tag(2)
                        }
                        Picker("Point density", selection: $state.stride) {
                            Text("High").tag(2)
                            Text("Medium").tag(3)
                            Text("Low").tag(5)
                        }
                        Slider(value: $state.maxDistance, in: 1.5...8)
                    }
                    Section("Capture") {
                        Text("Photos: Apple Photos")
                        Text("Video: MP4 shared when recording stops")
                        Text("Point cloud: one frame as PLY")
                    }
                    Section("About") {
                        Text("LiDAR Night Vision — experimental build")
                        Text("Point clouds show distance, not thermal data.")
                    }
                }
                .navigationTitle("Scanner Settings")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showSettings = false }
                    }
                }
            }.preferredColorScheme(.dark)
        }
        .onChange(of: state.shareURL) { showShare = $0 != nil }
        .sheet(isPresented: $showShare) {
            if let url = state.shareURL { ShareView(url: url) }
        }
    }

    private func action(_ title: String, _ symbol: String, primary: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 24))
                Text(title).font(.system(size: 10, weight: .bold, design: .monospaced))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 65)
            .background(primary ? neon.opacity(0.23) : Color.black.opacity(0.50),
                        in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15)
                     .stroke(primary ? neon : neon.opacity(0.30)))
        }
        .buttonStyle(.plain)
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
        sceneView.allowsCameraControl = false
        sceneView.isPlaying = true
        sceneView.scene = SCNScene()
        sceneView.scene?.rootNode.addChildNode(cloudNode)
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.01
        cameraNode.camera?.zFar = 20
        cameraNode.camera?.fieldOfView = 65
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
        // Camera depth pixels are in the sensor's native (usually landscape)
        // orientation. ARKit's displayTransform maps those pixels to the
        // device's PORTRAIT viewport, including cropping and rotation.
        // The previous version skipped this mapping and appeared sideways.
        let viewport = CGSize(width: max(view.bounds.width, 1),
                              height: max(view.bounds.height, 1))
        let imageToView = frame.displayTransform(for: .portrait,
                                                 viewportSize: viewport)
        let aspect = Float(viewport.width / viewport.height)
        let fovFactor = Float(tan(65.0 * .pi / 360.0))
        let step = max(1, state.stride)
        var points = [SIMD3<Float>]()
        var distances = [Float]()
        points.reserveCapacity(w * h / (step * step))
        for y in Swift.stride(from: 0, to: h, by: step) {
            for x in Swift.stride(from: 0, to: w, by: step) {
                let z = ptr[y * bytes + x]
                if !z.isFinite || z < 0.15 || z > state.maxDistance { continue }
                let uv = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(w),
                                 y: (CGFloat(y) + 0.5) / CGFloat(h))
                let screen = uv.applying(imageToView)
                // Perspective camera: map 0...1 viewport coordinates
                // to 3-D image-plane rays at their measured depth.
                let px = Float(screen.x - 0.5) * 2 * z * fovFactor * aspect
                let py = Float(0.5 - screen.y) * 2 * z * fovFactor
                points.append(SIMD3(px, py, -z))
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
        element.pointSize = 5
        element.minimumPointScreenSpaceRadius = 2
        element.maximumPointScreenSpaceRadius = 7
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