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
    @Published var mode = 0 // 0 wireframe, 1 surface, 2 points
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
    private let neon = Color(red: 0.16, green: 0.72, blue: 1.0)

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
                        Text(state.frozen ? "FROZEN" : "LIVE MESH")
                        Spacer()
                        Text("\(state.count.formatted()) VERTICES")
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(neon)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(.black.opacity(0.7), in: Capsule())
                    .overlay(Capsule().stroke(neon.opacity(0.35)))
                    .padding(.horizontal, 18).padding(.top, 12)

                    Spacer(minLength: 12)

                    HStack {
                        Label("3D WIREFRAME", systemImage: "cube.transparent")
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
                            Text("GRID").tag(0)
                            Text("SURFACE").tag(1)
                            Text("POINTS").tag(2)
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
                            Text("Wireframe").tag(0)
                            Text("Surface").tag(1)
                            Text("Points").tag(2)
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
                        Text("LiDAR mesh visualizes measured distance, not temperature.")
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
        if now - lastFrameDate < 0.067 { return }
        lastFrameDate = now
        DispatchQueue.main.async { [weak self] in self?.rebuild(frame: frame, depthData: depthData) }
    }
    // Converts one LiDAR depth frame into a camera-relative 3D mesh.
    // Valid neighboring samples are connected as a regular quad grid.
    // Depth discontinuities are NOT connected (object silhouettes remain open).
    private func rebuild(frame: ARFrame, depthData: ARDepthData) {
        guard !state.frozen else { return }
        let buffer = depthData.depthMap
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let ptr = CVPixelBufferGetBaseAddress(buffer)?
            .assumingMemoryBound(to: Float32.self) else { return }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowStride = CVPixelBufferGetBytesPerRow(buffer) / MemoryLayout<Float32>.size
        let viewport = CGSize(width: max(view.bounds.width, 1),
                              height: max(view.bounds.height, 1))
        // displayTransform handles the landscape sensor -> portrait display rotation.
        let transform = frame.displayTransform(for: .portrait, viewportSize: viewport)
        let aspect = Float(viewport.width / viewport.height)
        let halfFOV = Float(tan(65.0 * .pi / 360.0))
        let step = max(1, state.stride)
        let columns = (width + step - 1) / step
        let rows = (height + step - 1) / step

        var vertices = [SIMD3<Float>](repeating: SIMD3<Float>(0, 0, -100),
                                        count: columns * rows)
        var depths = [Float](repeating: 0, count: columns * rows)
        var valid = [Bool](repeating: false, count: columns * rows)
        var points = [SIMD3<Float>]()
        var pointDepths = [Float]()
        var colors = [SIMD4<Float>]()
        var usable = 0

        for row in 0..<rows {
            let y = row * step
            for col in 0..<columns {
                let x = col * step
                let index = row * columns + col
                let z = ptr[y * rowStride + x]
                guard z.isFinite, z >= 0.15, z <= state.maxDistance else { continue }
                let pixel = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(width),
                                    y: (CGFloat(y) + 0.5) / CGFloat(height))
                let screen = pixel.applying(transform)
                let px = Float(screen.x - 0.5) * 2 * z * halfFOV * aspect
                let py = Float(0.5 - screen.y) * 2 * z * halfFOV
                let p = SIMD3<Float>(px, py, -z)
                valid[index] = true
                vertices[index] = p
                depths[index] = z
                points.append(p)
                pointDepths.append(z)
                usable += 1
            }
        }

        lastPoints = points
        lastDepths = pointDepths
        state.count = usable
        state.info = "Mesh \(width)x\(height) • \(String(format: "%.1f", state.maxDistance))m"

        guard usable > 0 else { cloudNode.geometry = nil; return }

        // Blue/cyan distance gradient. Transparent gaps and object outlines
        // are preserved instead of filling missing depth with false surfaces.
        colors.reserveCapacity(vertices.count)
        for i in vertices.indices {
            let t = valid[i] ? min(depths[i] / max(state.maxDistance, 0.1), 1) : 1
            colors.append(SIMD4<Float>(0.06 + 0.10 * (1-t),
                                       0.55 + 0.32 * (1-t),
                                       0.92 + 0.08 * (1-t), 1))
        }

        // Lines: edges of each sampling grid cell, with a discontinuity
        // gate to avoid drawing long bridges from furniture to distant walls.
        func connected(_ a: Int, _ b: Int) -> Bool {
            guard valid[a], valid[b] else { return false }
            let near = min(depths[a], depths[b])
            return abs(depths[a] - depths[b]) <= max(0.07, near * 0.10)
        }

        var lines = [UInt32]()
        var triangles = [UInt32]()
        lines.reserveCapacity(usable * 4)
        triangles.reserveCapacity(usable * 6)
        for row in 0..<rows {
            for col in 0..<columns {
                let a = row * columns + col
                if col + 1 < columns {
                    let b = a + 1
                    if connected(a,b) {
                        lines.append(UInt32(a)); lines.append(UInt32(b))
                    }
                }
                if row + 1 < rows {
                    let c = a + columns
                    if connected(a,c) {
                        lines.append(UInt32(a)); lines.append(UInt32(c))
                    }
                }
                if row + 1 < rows && col + 1 < columns {
                    let b = a + 1
                    let c = a + columns
                    let d = c + 1
                    if connected(a,b) && connected(a,c) && connected(b,c) {
                        triangles.append(contentsOf: [UInt32(a),UInt32(b),UInt32(c)])
                    }
                    if connected(b,c) && connected(b,d) && connected(c,d) {
                        triangles.append(contentsOf: [UInt32(b),UInt32(d),UInt32(c)])
                    }
                }
            }
        }

        // SceneKit uses the GPU to rasterize line / triangle geometry.
        // Geometry is rebuilt on the CPU only at the LiDAR frame cadence.
        let vertexData = vertices.withUnsafeBytes { Data($0) }
        let colorData = colors.withUnsafeBytes { Data($0) }
        let vertexSource = SCNGeometrySource(
            data: vertexData, semantic: .vertex,
            vectorCount: vertices.count, usesFloatComponents: true,
            componentsPerVector: 3, bytesPerComponent: 4,
            dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
        let colorSource = SCNGeometrySource(
            data: colorData, semantic: .color,
            vectorCount: colors.count, usesFloatComponents: true,
            componentsPerVector: 4, bytesPerComponent: 4,
            dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride)

        let element: SCNGeometryElement
        if state.mode == 1 && !triangles.isEmpty {
            element = SCNGeometryElement(indices: triangles, primitiveType: .triangles)
        } else if state.mode == 2 {
            // POINTS mode uses only valid samples (not dummy vertices).
            let visibleIndices = valid.enumerated().compactMap {
                $0.element ? UInt32($0.offset) : nil
            }
            element = SCNGeometryElement(indices: visibleIndices, primitiveType: .point)
            element.pointSize = 3
            element.minimumPointScreenSpaceRadius = 1
            element.maximumPointScreenSpaceRadius = 4
        } else if !lines.isEmpty {
            element = SCNGeometryElement(indices: lines, primitiveType: .line)
        } else {
            cloudNode.geometry = nil
            return
        }

        let geometry = SCNGeometry(sources: [vertexSource, colorSource], elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.readsFromDepthBuffer = true
        material.writesToDepthBuffer = true
        material.transparency = state.mode == 1 ? 0.88 : 1
        geometry.materials = [material]
        cloudNode.geometry = geometry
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