import Combine
import HikersCore
import HikersMedia
import HikersRendering
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

typealias ViewState<Value> = SwiftUI.State<Value>

private let ink = Color(red: 0.045, green: 0.087, blue: 0.18)
private let cream = Color(red: 1, green: 0.956, blue: 0.836)
private let gold = Color(red: 1, green: 0.76, blue: 0.06)

public struct HikersView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var options = false
    @ViewState private var ticker = Timer.publish(
        every: 1.0 / Double(Simulation.frequency), on: .main, in: .common
    ).autoconnect()
    private static let temporary = ProcessInfo.processInfo.arguments.contains("-volatile-world")
    private static let diagnostics = Diagnostics(
        directory: URL.applicationSupportDirectory.appending(
            path: temporary
                ? "com.satter0827.TinyHikers/UITestDiagnostics" : "com.satter0827.TinyHikers/Diagnostics",
            directoryHint: .isDirectory))
    @ViewState private var showingDiagnostics = false
    private static let checkpointInterval = 5.0
    @ViewState private var studio: Studio
    @AppStorage("sound") private var audible = false
    @ViewState private var sound = Sound()
    @ViewState private var tray: Int?
    @ViewState private var motion = TouchTrace()
    @ViewState private var floating: Kind?
    @ViewState private var location = CGPoint.zero
    @ViewState private var building = false
    @ViewState private var overBox = false
    @ViewState private var selection: PhotosPickerItem?
    @ViewState private var files = false
    @ViewState private var photos = false
    @ViewState private var photoSources = false
    @ViewState private var reset = false
    @ViewState private var task: Task<Void, Never>?
    @ViewState private var loading = false
    @ViewState private var exporting = false
    @ViewState private var saving = false
    @ViewState private var choosingShare = false
    @ViewState private var shared: Delivery?
    @ViewState private var message: String?
    @ViewState private var lastCheckpoint = 0.0
    @ViewState private var saveFailed = false
    @ViewState private var pulse = 0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var busy: Bool { loading || exporting || saving || shared != nil }

    public init() {
        _ = ExportFiles.current
        let arguments = ProcessInfo.processInfo.arguments
        var store: WorldStore? = .local
        if arguments.contains("-volatile-world") { store = nil }
        #if DEBUG
            if let key = ProcessInfo.processInfo.environment["TEST_PLAYGROUND"],
                let id = UUID(uuidString: key)
            {
                store = WorldStore(directory: URL.temporaryDirectory.appending(path: id.uuidString))
            }
        #endif
        _studio = State(initialValue: Studio(store: store, diagnostics: Self.diagnostics))
        if store?.directory != WorldStore.local.directory {
            _audible = AppStorage(
                wrappedValue: false, "sound", store: UserDefaults(suiteName: "PlaygroundTests"))
        }
    }

    public var body: some View {
        GeometryReader { outer in
            GeometryReader { proxy in
                fieldView(proxy.size, insets: outer.safeAreaInsets)
            }.ignoresSafeArea()
        }
        .background(ink.ignoresSafeArea()).preferredColorScheme(.dark)
        .buttonStyle(.plain).fontDesign(.rounded).foregroundStyle(cream).tint(gold)
        .onReceive(ticker) { _ in
            guard phase == .active, !busy, !options, !showingDiagnostics, !photos, !files, !reset,
                !choosingShare, message == nil
            else {
                studio.noteSuspension(options ? .menu : busy ? .processing : .dialog)
                return
            }
            if studio.advance(now: now) && audible { sound.play() }
            if now - lastCheckpoint >= Self.checkpointInterval && !studio.frozen && studio.game.grabbed == nil
            {
                checkpoint(.timer)
            }
        }
        .onChange(of: phase) { _, new in
            studio.interrupt()
            if new != .active { checkpoint(.phase); sound.stop() }
            Trace(Self.diagnostics).record(
                new == .active ? .active : new == .background ? .background : .inactive,
                .notice, Evidence(tick: studio.game.tick))
        }
        .onChange(of: studio.game.grabbed) { _, id in
            if id != nil { pulse += 1 }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: pulse)
        .onChange(of: audible) {
            if !audible { sound.stop() } else { sound.play() }
        }
        .onChange(of: selection) {
            guard let item = selection else { return }
            selection = nil
            load {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw MediaError.photo
                }
                return data
            }
        }
        .photosPicker(isPresented: $photos, selection: $selection, matching: .images)
        .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): openFile(url)
            case .failure(let error):
                Trace(Self.diagnostics).record(.photoFailed, .error, reason: .picker, error: error)
                message = "写真を開けませんでした。別の写真を選んでください。"
            }
        }
        #if os(macOS)
            .confirmationDialog("写真を選ぶ", isPresented: $photoSources) { sources }
            .dropDestination(for: URL.self) { items, _ in
                guard !busy, !studio.reviewing, studio.draft == nil, let url = items.first, url.isFileURL
                else { return false }
                openFile(url); return true
            }
            .overlay(alignment: .bottom) {
                if let shared {
                    Sharing(item: shared, finish: endSharing).onDisappear {
                        shared.trace?.record(.shareDismissed)
                    }.frame(width: 1, height: 1).id(shared.id)
                }
            }
        #else
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .sheet(item: $shared) { item in
                Sharing(item: item, finish: endSharing).onDisappear { item.trace?.record(.shareDismissed) }
            }
        #endif
        .sheet(isPresented: $showingDiagnostics) { DiagnosticPanel(diagnostics: Self.diagnostics) }
        .alert(
            message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
        ) {
            Button("閉じる", role: .cancel) {}
        }
        .confirmationDialog(
            studio.onFrame ? "読み込めない保存記録を消しますか？" : "アプリに保存した写真と配置を消しますか？",
            isPresented: $reset, titleVisibility: .visible
        ) {
            Button("最初に戻す", role: .destructive) {
                do { try studio.reset() } catch { message = "写真と配置を消せませんでした。もう一度お試しください。" }
            }
            Button("取り消す", role: .cancel) {}
        }
        .onDisappear {
            studio.interrupt(); checkpoint(.exit); cancelTask(); shared = nil; sound.stop()
            Trace(Self.diagnostics).record(.disappeared)
        }
    }

    private func checkpoint(_ trigger: Reason) {
        lastCheckpoint = now
        do {
            try studio.checkpoint(trigger)
            if saveFailed { Trace(Self.diagnostics).record(.saveRecovered, .notice) }
            saveFailed = false
        } catch {
            if !saveFailed { message = Studio.saveError }
            saveFailed = true
        }
    }

    private func fieldView(_ area: CGSize, insets: EdgeInsets) -> some View {
        let short = area.height < 500
        let safe = max(8, insets.bottom)
        let bar: Double = short ? 54 : 74
        let bottom = area.height - bar - safe
        let inspect = studio.reviewing || studio.draft != nil
        // Include the lowest platform while aiming from the tray. Preserve manual zoom.
        let placing = tray != nil || building
        let inset = inspect || placing || studio.camera.full || !studio.sampling || short
        let side = inset ? max(insets.leading, insets.trailing) : 0
        let topEdge = inspect ? insets.top : inset ? max(10, insets.top) + 48 : 0
        let trayWidth = min(540, area.width - 2 * max(6, side))
        let columns = tray == 1 ? 3 : trayWidth >= 8 * 52 ? 8 : 4
        let rows = columns == 4 ? 2.0 : 1.0
        let trayHeight: Double = tray == nil ? 0 : rows * (short ? 46 : 54) + 1
        let bottomEdge = inspect ? area.height - safe - 124 : inset ? bottom - 26 - trayHeight : area.height
        let viewport = CGSize(width: max(1, area.width - side * 2), height: max(1, bottomEdge - topEdge))
        let camera =
            inspect
            ? Camera(full: true)
            : studio.camera.fitted(
                to: studio.size, in: viewport, path: studio.game.paths.first, placing: placing)
        let rect = camera.rect(studio.size, in: viewport).offsetBy(dx: side, dy: topEdge)
        let bin = CGRect(x: area.width / 2 - 77, y: bottom + 5, width: 154, height: bar - 10)
        let visible = CGRect(
            x: side, y: topEdge, width: viewport.width,
            height: max(1, min(bottomEdge, bottom - trayHeight) - topEdge))
        let field =
            studio.onFrame
            ? Field.opening(in: area, insets: insets)
            : Field(rect: rect, size: studio.size, bin: bin, visible: visible, camera: camera)
        return ZStack {
            if studio.onFrame {
                NightSky()
            } else if let image = studio.image, rect.width + 1 < area.width || rect.height + 1 < area.height {
                Image(decorative: image, scale: 1)
                    .resizable().scaledToFill().frame(width: area.width, height: area.height).blur(radius: 34)
                    .opacity(0.38).clipped()
            }
            Stage(
                studio: studio, field: field, building: $building, overBox: $overBox, selectPhoto: selectPhoto
            )
            VStack(spacing: 0) {
                if !inspect {
                    top.padding(.horizontal, max(14, insets.leading))
                        .padding(.top, max(10, insets.top))
                }
                Spacer(minLength: 0)
                if studio.reviewing {
                    capturePanel
                } else if studio.draft != nil {
                    editor
                } else if !studio.onFrame {
                    if building {
                        Button(studio.anchor == nil ? "橋の始点をタップ　×" : "橋の終点をタップ　×") { dismissTools() }
                            .padding(12).background(ink, in: Capsule()).padding(.bottom, 12)
                    } else if let deleted = studio.deleted, studio.game.canAdd(deleted.kind),
                        studio.game.grabbed == nil
                    {
                        Button {
                            studio.undo()
                        } label: {
                            Label("元に戻す", systemImage: "arrow.uturn.backward").padding(.horizontal, 12).frame(
                                minHeight: 44
                            ).contentShape(Capsule())
                        }
                        .background(ink, in: Capsule()).padding(.bottom, 10)
                        .accessibilityIdentifier("undo")
                    }
                    dock(field, bar: bar, side: side, columns: columns)
                }
            }.padding(.bottom, safe).background(alignment: .bottom) { ink.frame(height: safe) }
            if studio.ropeHint != nil && !inspect {
                Text("隊員の上にロープを掛ける足場が必要です。")
                    .font(.subheadline.bold()).padding(12).background(ink, in: Capsule())
                    .padding(.horizontal, 12).allowsHitTesting(false)
                    .task(id: studio.ropeHint) {
                        try? await Task.sleep(for: .seconds(1.6))
                        if !Task.isCancelled { studio.ropeHint = nil }
                    }
            }
            if options { panel(field, area: area) }
            if let floating {
                if floating != .balloon && floating != .bridge, field.visible.contains(location),
                    let foot = studio.game.shadow(below: field.point(location), for: floating)
                {
                    Ellipse().fill(.black.opacity(0.45)).overlay(Ellipse().stroke(gold, lineWidth: 2))
                        .frame(width: 31, height: 8)
                        .position(
                            x: field.rect.minX + foot.x * field.scale,
                            y: field.rect.minY + foot.y * field.scale
                        )
                        .allowsHitTesting(false)
                }
                Group {
                    if floating.person {
                        let actor = studio.game.preview(
                            floating, feeling: motion.feeling, reserving: studio.deleted)
                        Canvas { context, size in
                            context.translateBy(x: size.width / 2, y: size.height)
                            context.withCGContext { SceneRenderer.preview(actor, in: $0) }
                        }.frame(width: 72, height: 72)
                            .shadow(color: .white.opacity(abs(motion.feeling) * 0.7), radius: 5)
                    } else {
                        sprite(Artwork.image(floating), side: 54)
                    }
                }
                .position(x: location.x, y: location.y - 48)
                .allowsHitTesting(false)
            }
        }.frame(width: area.width, height: area.height)
            .coordinateSpace(name: "field")
            .disabled(busy)
            .overlay {
                if loading || exporting || saving {
                    ZStack {
                        Color.black.opacity(0.32)
                        VStack(spacing: 16) {
                            ProgressView()
                            Text(loading ? "足場を探しています…" : "作品を仕上げています…")
                            if !saving { Button("取り消す") { cancelTask() }.buttonStyle(.bordered) }
                        }.padding(24).background(ink, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
            }
            .onChange(of: studio.world.state.id) {
                dismissTools(); overBox = false; saveFailed = false
            }
            .onChange(of: studio.game.actors.map(\.id)) { checkpoint(.actors) }
            .onChange(of: studio.feedback) {
                if let feedback = studio.feedback { message = feedback; studio.feedback = nil }
            }
    }

    private var top: some View {
        HStack(spacing: 8) {
            if studio.sampling {
                Button {
                    studio.goBack()
                } label: {
                    Label("戻る", systemImage: "chevron.backward").font(.headline)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(ink, in: RoundedRectangle(cornerRadius: 10))
                }.accessibilityIdentifier("back")
            }
            if studio.paused {
                Button {
                    studio.paused = false
                } label: {
                    badge("play.fill")
                }.accessibilityLabel("再開")
            }
            Spacer()
            Button {
                audible.toggle()
            } label: {
                badge(audible ? "speaker.wave.2.fill" : "speaker.slash.fill")
            }.accessibilityLabel(audible ? "効果音を切る" : "効果音を入れる").accessibilityIdentifier("sound")
            Button {
                options = true
            } label: {
                badge("ellipsis")
            }
            .accessibilityLabel("メニュー").accessibilityIdentifier("menu")
        }
    }

    private func panel(_ field: Field, area: CGSize) -> some View {
        let canReset = studio.canReset
        let height: Double = studio.onFrame ? (canReset ? 296 : 248) : 574
        return ZStack {
            Color.black.opacity(0.35).contentShape(Rectangle()).onTapGesture { options = false }
            ScrollView {
                VStack(spacing: 4) {
                    HStack {
                        Text("見本で遊ぶ").font(.headline)
                        Spacer()
                        Button {
                            options = false
                        } label: {
                            badge("xmark")
                        }.accessibilityLabel("閉じる")
                    }
                    HStack {
                        ForEach(Backdrop.allCases, id: \.self) { sample in
                            Button {
                                options = false; studio.choose(sample)
                            } label: {
                                VStack {
                                    Image(decorative: Artwork.background(sample), scale: 1)
                                        .resizable().scaledToFill().frame(width: 77, height: 67)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                    Text(sample.title).font(.subheadline.bold())
                                }.frame(maxWidth: .infinity)
                            }.accessibilityIdentifier(sample.rawValue)
                        }
                    }.padding(.bottom, 10)
                    if !studio.onFrame {
                        Divider()
                        option(studio.paused ? "再開" : "一時停止", studio.paused ? "play" : "pause") {
                            studio.paused.toggle()
                        }
                        option("ここに集合", "person.3.fill") {
                            studio.call(
                                to: field.point(CGPoint(x: area.width / 2, y: field.bottom / 2)), all: true)
                        }
                        option("足場を直す", "pencil") {
                            dismissTools(); studio.edit()
                        }.accessibilityIdentifier("edit")
                        option("写真全体を表示", "arrow.down.right.and.arrow.up.left") {
                            studio.camera = Camera(full: true)
                        }.accessibilityIdentifier("overview")
                        option("拡大", "plus.magnifyingglass") {
                            studio.camera = field.camera; studio.camera.full = false;
                            studio.camera.zoom = min(6, field.camera.zoom * 1.5)
                        }
                        if !studio.game.actors.isEmpty {
                            Menu {
                                ForEach(studio.game.actors) { a in
                                    Button("\(a.kind.name) \(a.id)") {
                                        studio.putAway(a.id); options = false
                                    }
                                }
                            } label: {
                                Label("しまう", systemImage: "shippingbox").frame(
                                    maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                        }
                    }
                    if canReset {
                        option("最初に戻す", "arrow.counterclockwise") { reset = true }
                            .accessibilityIdentifier("reset")
                    }
                    option("診断情報", "stethoscope") {
                        studio.interrupt(); showingDiagnostics = true
                    }
                    .accessibilityIdentifier("diagnostics")
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .frame(
                width: min(area.width - 30, 320), height: min(height, area.height - 90)
            )
            .background(ink, in: RoundedRectangle(cornerRadius: 20))
            .accessibilityAddTraits(.isModal)
        }
    }

    private func option(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button {
            options = false; action()
        } label: {
            Label(name, systemImage: icon).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private func selectPhoto() {
        dismissTools()
        #if DEBUG
            // Exercise the real import and relaunch path without access to a tester's photo library.
            if let key = ProcessInfo.processInfo.environment["TEST_PLAYGROUND"], UUID(uuidString: key) != nil
            {
                studio.importPhoto(Artwork.background(.flan), original: nil, paths: Backdrop.flan.paths)
                return
            }
        #endif
        #if os(macOS)
            photoSources = true
        #else
            photos = true
        #endif
    }

    @ViewBuilder private var sources: some View {
        Button("写真ライブラリ") { photos = true }
        Button("ファイルを開く") { files = true }
    }

    private func badge(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 18, weight: .black))
            .foregroundStyle(cream).frame(width: 44, height: 44).background(
                ink, in: RoundedRectangle(cornerRadius: 10))
    }

    private func sprite(_ image: CGImage, side: Double) -> some View {
        Image(decorative: image, scale: 1).resizable().interpolation(.none)
            .scaledToFit().frame(width: side, height: side)
    }

    private func dismissTools() {
        building = false; studio.anchor = nil; tray = nil; floating = nil; motion = TouchTrace()
    }

    private func dock(_ field: Field, bar: Double, side: Double, columns: Int) -> some View {
        VStack(spacing: 0) {
            skyline
            VStack(spacing: 0) {
                if let tray, studio.game.grabbed == nil {
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(minimum: 44), spacing: 0), count: columns),
                        spacing: 0
                    ) {
                        ForEach(Kind.allCases.filter { $0.person == (tray == 1) }, id: \.self) { kind in
                            sprite(Artwork.image(kind), side: bar < 60 ? 32 : 40)
                                .frame(maxWidth: .infinity, minHeight: bar < 60 ? 46 : 54)
                                .contentShape(Rectangle())
                                .opacity(studio.game.canAdd(kind) ? 1 : 0.45)
                                .gesture(
                                    DragGesture(minimumDistance: 0, coordinateSpace: .named("field"))
                                        .onChanged { v in
                                            motion.sample(
                                                v.location, at: v.time.timeIntervalSinceReferenceDate)
                                            if v.startLocation.distance(to: v.location) > 6 {
                                                floating = kind; location = v.location
                                            }
                                        }.onEnded { v in
                                            defer { floating = nil; motion = TouchTrace() }
                                            if floating == nil {
                                                add(kind, at: nil, field: field)
                                            } else if field.visible.contains(v.location)
                                                && field.rect.contains(v.location)
                                            {
                                                motion.sample(
                                                    v.location, at: v.time.timeIntervalSinceReferenceDate)
                                                let speed = motion.velocity(scale: field.scale)
                                                add(
                                                    kind, at: field.point(v.location), field: field,
                                                    velocity: speed, feeling: motion.feeling)
                                            }
                                        }
                                )
                                .accessibilityElement(children: .ignore).accessibilityLabel("\(kind.name)を追加")
                                .accessibilityIdentifier("add-\(kind.rawValue)").accessibilityAddTraits(
                                    .isButton
                                )
                                .accessibilityAction { add(kind, at: nil, field: field) }
                        }
                    }
                    Divider().background(Color.blue.opacity(0.48))
                }
                if studio.game.grabbed != nil {
                    HStack {
                        sprite(Artwork.icons[11], side: 36); Text("しまう").font(.headline.bold())
                    }.frame(width: field.bin.width, height: field.bin.height)
                        .background(overBox ? gold.opacity(0.26) : .clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14).stroke(
                                gold, style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                        )
                        .padding(.horizontal, 24).frame(height: bar).allowsHitTesting(false)
                } else {
                    HStack(spacing: 0) {
                        Button(action: selectPhoto) { shortcut(0, bar) }.accessibilityIdentifier("photos")
                        ForEach(1...2, id: \.self) { n in
                            Button {
                                let open = tray != n; dismissTools(); if open { tray = n }
                            } label: {
                                shortcut(n, bar)
                            }.accessibilityIdentifier(n == 1 ? "team" : "tools")
                        }
                        Button {
                            dismissTools(); studio.capture()
                        } label: {
                            shortcut(3, bar)
                        }.accessibilityIdentifier("capture")
                    }.frame(height: bar)
                }
            }.frame(maxWidth: 540).padding(.horizontal, max(6, side))
                .frame(maxWidth: .infinity).background(ink)
        }
    }

    private func shortcut(_ i: Int, _ bar: Double) -> some View {
        VStack(spacing: 2) {
            sprite(Artwork.icons[i], side: bar < 60 ? 30 : 42)
            Text(["写真", "隊員", "道具", "撮影"][i]).font(.subheadline.bold())
                .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(tray == i ? gold : cream)
        }.frame(maxWidth: .infinity, minHeight: bar).contentShape(Rectangle())
    }

    private var skyline: some View {
        ZStack(alignment: .bottom) {
            Canvas { ctx, size in
                var path = Path(); path.move(to: CGPoint(x: 0, y: size.height))
                for n in 0...80 {
                    let y = 12 + Double(Int(sin(Double(n) * 0.37) * 3)) * 2
                    path.addLine(to: CGPoint(x: Double(n) * size.width / 80, y: y))
                    path.addLine(to: CGPoint(x: Double(n + 1) * size.width / 80, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height)); path.closeSubpath()
                ctx.stroke(path, with: .color(.blue.opacity(0.42)), lineWidth: 3)
                ctx.fill(path, with: .color(ink))
            }.frame(height: 24)
            HStack(spacing: 1) {
                sprite(Artwork.icons[10], side: 31); sprite(Artwork.icons[10], side: 18)
                Spacer(); sprite(Artwork.icons[10], side: 22); sprite(Artwork.icons[10], side: 34)
            }.padding(.horizontal, 12).padding(.bottom, 8)
        }.allowsHitTesting(false)
    }

    private func add(
        _ kind: Kind, at p: CGPoint?, field: Field, velocity: CGPoint = .zero, feeling: Double = 0
    ) {
        guard studio.game.canAdd(kind) else { studio.place(kind); return }
        if kind == .bridge {
            tray = nil; building = true; studio.anchor = nil
            if let p { studio.bridgePoint(p) }
        } else {
            studio.place(kind, at: p, viewport: field.viewport, velocity: velocity, feeling: feeling)
        }
        pulse += 1
    }

    private var editor: some View {
        let empty = studio.draft?.paths.isEmpty == true
        let needsPath = studio.draft?.replacing == true && empty
        return VStack(spacing: 8) {
            if needsPath { Text("足場が見つかりません").font(.headline) }
            Text(
                studio.draft?.invalid == true
                    ? "足場を選ぶか、長めの線を描いてください。"
                    : studio.draft?.erase == true ? "消したい足場をタップしてください。" : "歩かせたい場所を横になぞってください。"
            )
            .font(.subheadline.bold())
            HStack {
                Button("取り消す") {
                    studio.draft = nil; Trace(Self.diagnostics).record(.cancelled, reason: .edit)
                }.accessibilityIdentifier("cancel")
                if needsPath {
                    #if os(macOS)
                        Menu("別の写真を選ぶ") {
                            Button("写真ライブラリ") { photos = true }
                            Button("ファイルを開く") { files = true }
                        }
                    #else
                        Button("別の写真を選ぶ") { photos = true }
                    #endif
                } else {
                    if !empty {
                        Button(studio.draft?.erase == true ? "描く" : "消す") { studio.draft?.erase.toggle() }
                    }
                    Button("決定") {
                        studio.commit(); checkpoint(.edit)
                    }.disabled(empty).accessibilityIdentifier("commit")
                }
            }.buttonStyle(.bordered).controlSize(.large)
        }.padding(10).frame(maxWidth: .infinity).background(ink)
    }

    private var capturePanel: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    studio.play()
                } label: {
                    badge(studio.playing ? "pause.fill" : "play.fill")
                }
                .disabled(studio.clip.count < 2).accessibilityLabel("動画の再生と停止").accessibilityIdentifier(
                    "play")
                Slider(
                    value: Binding(
                        get: { Double(studio.index) },
                        set: {
                            studio.playing = false; studio.index = min(Int($0), max(0, studio.clip.count - 1))
                        }), in: 0...Double(max(1, studio.clip.count - 1)), step: 1)
                Text(String(format: "%.1f秒", Double(studio.index + 1) / Double(Recording.fps)))
                    .monospacedDigit().font(.footnote)
                Button {
                    studio.resume()
                } label: {
                    badge("xmark")
                }.accessibilityLabel("遊びに戻る").accessibilityIdentifier("close")
            }
            HStack(spacing: 18) {
                Button {
                    export(.photo)
                } label: {
                    Text("写真を保存").frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("photo")
                Button {
                    export(.video)
                } label: {
                    Text("動画を保存").frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("video")
                Button {
                    choosingShare = true
                } label: {
                    Text("共有").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("share")
                    .confirmationDialog("共有する作品", isPresented: $choosingShare, titleVisibility: .visible) {
                        Button("動画を共有") { export(.video, share: true) }
                        Button("写真を共有") { export(.photo, share: true) }
                        Button("取り消す", role: .cancel) {}
                    }
            }.font(.headline).foregroundStyle(gold).lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 48)
        }.padding(.horizontal, 16).frame(maxWidth: 620).frame(maxWidth: .infinity).background(ink)
    }
    private func openFile(_ url: URL) {
        load(original: url) {
            guard url.isFileURL else { throw MediaError.photo }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try Data(contentsOf: url)
        }
    }

    private func cancelTask() {
        task?.cancel()
        task = nil
        loading = false
        exporting = false
    }

    private func load(original: URL? = nil, _ data: @escaping @Sendable () async throws -> Data) {
        cancelTask()
        loading = true
        let trace = Trace(Self.diagnostics)
        let source = original == nil ? Reason.picker : .file
        trace.record(.photoStarted, .notice, reason: source)
        task = Task {
            var stage = source
            defer { if !Task.isCancelled { loading = false } }
            do {
                try Task.checkCancellation()
                let bytes = try await data()
                stage = .decode
                let photo = try await trace.measure("Photo analysis") { try await Photo.load(bytes) }
                try Task.checkCancellation()
                studio.importPhoto(
                    photo.image, original: original, paths: photo.paths)
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace.record(.cancelled, reason: stage); return
                }
                trace.record(.photoFailed, .error, reason: stage, error: error)
                if !Task.isCancelled { message = "写真を読み込めませんでした。別の写真を選んでください。" }
            }
        }
    }

    private func export(_ kind: Output, share: Bool = false) {
        guard studio.reviewing, !busy, let image = studio.world.image else { return }
        studio.playing = false
        let renderer = SceneRenderer(image, reduceMotion: reduceMotion)
        let frames = studio.clip
        let frame = studio.index
        let effects = audible
        exporting = true
        let trace = Trace(Self.diagnostics)
        trace.record(
            .exportStarted, .notice, reason: kind == .video ? .video : .photo,
            Evidence(tick: studio.game.tick, count: frames.count, sound: effects, share: share))
        task = Task {
            var stage = Reason.directory
            defer { if !Task.isCancelled { exporting = false } }
            do {
                let item = try Delivery(kind, trace: trace)
                var handedOff = false
                defer { if !handedOff { item.discard() } }
                stage = .render
                try await trace.measure("Encode") {
                    try await Export(renderer, frames: frames).write(
                        kind, to: item.url, sound: effects, frame: frame)
                }
                try Task.checkCancellation()
                if share {
                    trace.record(.sharePresented, reason: .share)
                    shared = item
                    handedOff = true
                } else {
                    // Once the system owns the save, it controls cancellation.
                    stage = .save
                    saving = true
                    exporting = false
                    defer { saving = false }
                    if try await item.save(protecting: studio.original) {
                        trace.record(.delivered, .notice, reason: .save)
                        message = kind == .video ? "動画を保存しました。" : "写真を保存しました。"
                    } else {
                        trace.record(.cancelled, reason: .save)
                    }
                }
            } catch is Delivery.OriginalFile {
                trace.record(.rejected, .notice, reason: .original)
                message = "元の写真は上書きできません。別の名前か保存先を選んでください。"
            } catch MediaError.permission {
                trace.record(.rejected, .notice, reason: .permission)
                message = "写真を追加できません。設定で写真への追加を許可してください。"
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace.record(.cancelled, reason: stage); return
                }
                if stage != .render { trace.record(.exportFailed, .error, reason: stage, error: error) }
                if !Task.isCancelled { message = "書き出せませんでした。空き容量と保存先を確認して、もう一度お試しください。" }
            }
        }
    }

    private func endSharing(_ item: Delivery, _ failed: Bool) {
        guard item.finishSharing(current: &shared) else { return }
        if failed { message = "共有できませんでした。共有先を選び直してください。" }
    }
}

private struct DiagnosticReport: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("Photokotoko-diagnostics.json")
    }
}

private struct DiagnosticPanel: View {
    let diagnostics: Diagnostics
    @Environment(\.dismiss) private var dismiss
    @State private var report: DiagnosticReport?
    @State private var confirming = false
    @State private var failure = false
    @State private var deleted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("診断情報").font(.title2.bold())
                Spacer()
                Button("閉じる") { dismiss() }.accessibilityIdentifier("closeDiagnostics")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("不具合の調査用に、今回と前回の起動時の記録を端末内に最大7日間保管します。")
                    Text("アプリとOSの版、端末の種類、時刻、操作や処理の結果を含みます。写真やファイル名は含みません。")
                    Text("共有先には下の記録が渡ります。公開の場への投稿はお控えください。")
                    if let report {
                        Text("共有する内容（JSON）").font(.headline)
                        LazyVStack(alignment: .leading, spacing: 4) {
                            let lines = String(decoding: report.data, as: UTF8.self).split(separator: "\n")
                            ForEach(lines.indices, id: \.self) { i in
                                Text(verbatim: String(lines[i])).font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else if deleted {
                        Text("端末内の診断履歴を削除しました。").accessibilityIdentifier("diagnosticsDeleted")
                    } else {
                        ProgressView()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let report {
                ShareLink(item: report, preview: SharePreview("フォトコトコの診断情報")) {
                    Label("診断情報を共有", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("shareDiagnostics")
                Button("診断情報を削除", role: .destructive) { confirming = true }
                    .frame(maxWidth: .infinity).accessibilityIdentifier("deleteDiagnostics")
                    .confirmationDialog(
                        "端末内の診断履歴を削除しますか？", isPresented: $confirming, titleVisibility: .visible
                    ) {
                        Button("削除する", role: .destructive) {
                            Task {
                                do {
                                    try await diagnostics.clear()
                                    deleted = true; self.report = nil
                                } catch { failure = true }
                            }
                        }
                        Button("取り消す", role: .cancel) {}
                    }
            }
        }.padding(20)
            #if os(macOS)
                .frame(minWidth: 370, idealWidth: 480, minHeight: 360, idealHeight: 540)
            #endif
            .task { report = DiagnosticReport(data: await diagnostics.snapshot()) }
            .alert("診断情報を削除できませんでした。", isPresented: $failure) { Button("閉じる") {} }
    }
}
