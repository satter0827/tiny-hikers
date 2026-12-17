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
    @Environment(\.timeZone) private var zone
    @ViewState private var clock: SkyClock
    @AppStorage("localSky") private var localSky = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewState private var collapsed = false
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
    @ViewState private var library = PhotoLibrary()
    @ViewState private var revision = 0
    @ViewState private var nearby: [Int: String] = [:]
    @ViewState private var photoSources = false
    @ViewState private var reset = false
    @ViewState private var task: Task<Void, Never>?
    @ViewState private var loading = false
    @ViewState private var previewImage: CGImage?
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
        var fixed: Date?
        #if DEBUG
            if arguments.contains("-volatile-world"),
                let iso = ProcessInfo.processInfo.environment["TEST_SKY_DATE"]
            {
                fixed = ISO8601DateFormatter().date(from: iso)
            }
        #endif
        _clock = State(initialValue: SkyClock(fixed: fixed))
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
            _localSky = AppStorage(
                wrappedValue: false, "localSky", store: UserDefaults(suiteName: "PlaygroundTests"))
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
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .buttonStyle(.plain).fontDesign(.rounded).foregroundStyle(cream).tint(gold)
        .onAppear { clock.activate(local: localSky, zone: zone) }
        .onDisappear { clock.stop() }
        .onChange(of: zone) {
            if phase == .active { clock.activate(local: localSky, zone: zone) }
        }
        .onChange(of: localSky) { clock.activate(local: localSky, zone: zone, userInitiated: true) }
        .onReceive(ticker) { date in
            if phase == .active { clock.tick(date) }
            guard phase == .active, !busy, !options, !showingDiagnostics, !photos, !files, !reset,
                !studio.awaitingRecovery,
                !choosingShare, message == nil
            else {
                studio.noteSuspension(options ? .menu : busy ? .processing : .dialog)
                return
            }
            let events = studio.advance(now: now)
            if audible { sound.play(events) }
            if now - lastCheckpoint >= Self.checkpointInterval && !studio.frozen && studio.game.grabbed == nil
            {
                checkpoint(.timer)
            }
        }
        .onChange(of: phase) { _, new in
            if new == .active { clock.activate(local: localSky, zone: zone) }
            if new == .background { clock.stop() }
            studio.interrupt()
            if new != .active { checkpoint(.phase); sound.stop() } else { refreshLibrary() }
            Trace(Self.diagnostics).record(
                new == .active ? .active : new == .background ? .background : .inactive,
                .notice, Evidence(tick: studio.game.tick))
        }
        .onChange(of: studio.game.grabbed) { _, id in
            if id != nil { pulse += 1 }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: pulse)
        .onChange(of: audible) {
            if !audible { sound.stop() } else { sound.play([SoundEvent(.grab)]) }
        }
        .onChange(of: selection) {
            guard let item = selection else { return }
            selection = nil
            library.refresh()
            if let id = item.itemIdentifier, library.contains(id) {
                openAsset(id)
                return
            }
            load {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw MediaError.photo
                }
                return data
            }
        }
        .photosPicker(isPresented: $photos, selection: $selection, matching: .images, photoLibrary: .shared())
        .task {
            refreshLibrary()
            for await _ in library.changes { refreshLibrary() }
        }
        .task(id: revision) { await prefetch() }
        .onChange(of: studio.world.state.id) { preparePages() }
        .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): openFile(url)
            case .failure(let error):
                Trace(Self.diagnostics).record(.photoFailed, .error, reason: .picker, error: error)
                message = playText("error.open")
            }
        }
        #if os(macOS)
            .confirmationDialog(playText("photo.choose"), isPresented: $photoSources) { sources }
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
        .sheet(isPresented: $showingDiagnostics) {
            DiagnosticPanel(diagnostics: Self.diagnostics)
                #if os(iOS)
                    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
                #endif
        }
        .alert(
            message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
        ) {
            Button(playText("close"), role: .cancel) {}
        }
        .alert(
            playText("recovery.replace"),
            isPresented: Binding(
                get: { studio.awaitingRecovery },
                set: { if !$0 { studio.resolveRecovery(accept: false) } }
            )
        ) {
            Button(playText("recovery.start"), role: .destructive) {
                if let id = studio.recoveryAsset, !accessible(id) {
                    studio.resolveRecovery(accept: false)
                    message = playText("error.open")
                } else {
                    studio.resolveRecovery(accept: true)
                }
            }
            Button(playText("cancel"), role: .cancel) { studio.resolveRecovery(accept: false) }
        } message: {
            Text(playText("recovery.details"))
        }
        .confirmationDialog(
            playText(studio.recovering ? "recovery.confirm" : "reset.confirm"), isPresented: $reset,
            titleVisibility: .visible
        ) {
            Button(playText(studio.recovering ? "recovery.clear" : "reset.clear"), role: .destructive) {
                do { try studio.reset() } catch {
                    message = playText(studio.recovering ? "recovery.error" : "error.reset")
                }
            }.accessibilityIdentifier("confirm-reset")
            Button(playText("cancel"), role: .cancel) {}
        } message: {
            Text(playText(studio.recovering ? "recovery.details" : "reset.details"))
        }
        .onDisappear {
            studio.interrupt(); checkpoint(.exit); cancelTask(); shared = nil; sound.stop()
            Trace(Self.diagnostics).record(.disappeared)
        }
    }

    private func checkpoint(_ trigger: Reason, trace: Trace? = nil) {
        lastCheckpoint = now
        do {
            try studio.checkpoint(trigger, trace: trace, recovering: saveFailed)
            saveFailed = false
        } catch {
            if !saveFailed { message = playText.feedback(.saveError) }
            saveFailed = true
        }
    }

    private func fieldView(_ area: CGSize, insets: EdgeInsets) -> some View {
        let short = area.height < 500
        let safe = max(8, insets.bottom)
        let bar: Double =
            (short ? 54 : 74) + (typeSize.isAccessibilitySize ? 46 : typeSize >= .xLarge ? 22 : 0)
        let bottom = area.height - bar - safe
        let inspect = studio.reviewing || studio.draft != nil
        let side = max(insets.leading, insets.trailing)
        let bin = CGRect(x: area.width / 2 - 77, y: bottom + 5, width: 154, height: bar - 10)
        let field =
            studio.onFrame
            ? Field.opening(in: area, insets: insets)
            : Field.photo(in: area, size: studio.size, camera: studio.camera, bin: bin)
        let margin = field.panelWidth(trailing: side, largeText: typeSize.isAccessibilitySize)
        let trayWidth = min(540, (margin ?? (area.width - 2 * side)) - 28)
        let columns = tray == 1 ? 3 : trayWidth >= 8 * 52 ? 8 : 4
        let dockWidth = studio.game.grabbed == nil ? margin : nil
        return ZStack {
            if studio.onFrame { backdrop(field, area: area, insets: insets) }
            Stage(
                studio: studio, field: field, day: clock.sky.almanac, building: $building, overBox: $overBox,
                selectPhoto: selectPhoto, floating: floating, location: location, turnPage: turnPage
            )
            VStack(spacing: 0) {
                if !inspect {
                    top.padding(.horizontal, max(14, insets.leading))
                        .padding(.top, max(10, insets.top))
                }
                Spacer(minLength: 0)
                if inspect {
                    Group {
                        if studio.reviewing {
                            capturePanel
                        } else if let draft = studio.draft {
                            editor(draft)
                        }
                    }
                    .frame(width: margin)
                    .padding(margin == nil ? .horizontal : .trailing, side)
                    .background(ink)
                    .frame(maxWidth: .infinity, alignment: margin == nil ? .center : .trailing)
                } else if !studio.onFrame {
                    if building {
                        HStack(spacing: 0) {
                            Text(playText(studio.anchor == nil ? "bridge.start" : "bridge.end"))
                                .multilineTextAlignment(.center).padding(.leading, 16)
                            Button {
                                dismissTools()
                            } label: {
                                Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(
                                    Rectangle())
                            }.accessibilityLabel(playText("bridge.cancel"))
                        }.background(ink, in: Capsule()).padding(.bottom, 12)
                    } else if let deleted = studio.deleted, studio.game.canAdd(deleted.kind),
                        studio.game.grabbed == nil
                    {
                        Button {
                            studio.undo()
                        } label: {
                            Label(playText("undo"), systemImage: "arrow.uturn.backward").padding(
                                .horizontal, 12
                            ).frame(
                                minHeight: 44
                            ).contentShape(Capsule())
                        }
                        .background(ink, in: Capsule()).padding(.bottom, 10)
                        .accessibilityIdentifier("undo")
                    }
                    if !building && studio.game.grabbed == nil {
                        HStack {
                            Spacer()
                            Button {
                                dismissTools()
                                collapsed.toggle()
                            } label: {
                                badge(collapsed ? "chevron.up" : "chevron.down")
                            }
                            .accessibilityLabel(playText(collapsed ? "controls.show" : "controls.hide"))
                            .accessibilityIdentifier("toggle-dock")
                        }.padding(.trailing, max(12, insets.trailing)).opacity(floating == nil ? 1 : 0)
                    }
                    if (!collapsed && !building) || studio.game.grabbed != nil {
                        dock(field, bar: bar, side: dockWidth == nil ? side : 0, columns: columns)
                            .frame(width: dockWidth)
                            .padding(.trailing, dockWidth == nil ? 0 : side)
                            .frame(maxWidth: .infinity, alignment: dockWidth == nil ? .center : .trailing)
                            .opacity(floating == nil ? 1 : 0)
                    }
                }
            }.padding(.bottom, safe)
            if studio.ropeHint != nil && !inspect {
                Text(playText("rope.hint"))
                    .font(.subheadline.bold()).padding(12).background(ink, in: Capsule())
                    .padding(.horizontal, 12).allowsHitTesting(false)
                    .task(id: studio.ropeHint) {
                        try? await Task.sleep(for: .seconds(1.6))
                        if !Task.isCancelled { studio.ropeHint = nil }
                    }
            }
            if options { panel(field, area: area) }
            if let floating {
                if floating.showsLandingShadow, field.visible.contains(location),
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
                if loading, let previewImage {
                    ZStack(alignment: .bottom) {
                        ink
                        Image(decorative: previewImage, scale: 1).resizable().scaledToFit().frame(
                            maxHeight: .infinity)
                        HStack {
                            ProgressView()
                            Button(playText("cancel")) { cancelTask() }.frame(minHeight: 44)
                        }.padding(.horizontal).background(ink, in: Capsule()).padding(.bottom, safe)
                    }
                } else if loading || exporting || saving {
                    ZStack {
                        Color.black.opacity(0.32)
                        VStack(spacing: 16) {
                            ProgressView()
                            Text(
                                loading
                                    ? playText("progress.paths")
                                    : saving ? playText("progress.save") : playText("progress.export"))
                            if !saving {
                                Button(playText("cancel")) {
                                    cancelTask()
                                }.buttonStyle(.bordered)
                            }
                        }.padding(24).background(ink, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
            }
            .onChange(of: studio.world.state.id) {
                dismissTools(); overBox = false; saveFailed = false
            }
            .onChange(of: studio.game.actors.map(\.id)) { checkpoint(.actors) }
            .onChange(of: studio.feedback) {
                if let feedback = studio.feedback {
                    message = playText.feedback(feedback); studio.feedback = nil
                }
            }
    }

    private var top: some View {
        HStack(spacing: 8) {
            if studio.sampling {
                Button {
                    studio.goBack()
                } label: {
                    Label(playText("back"), systemImage: "chevron.backward").font(.headline)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(ink, in: RoundedRectangle(cornerRadius: 10))
                }.accessibilityHint(playText("back.hint")).accessibilityIdentifier("back")
            }
            if !studio.onFrame {
                Button {
                    studio.camera = Camera(fill: studio.camera.overview)
                } label: {
                    badge(
                        studio.camera.overview
                            ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                }.accessibilityLabel(playText(studio.camera.overview ? "fill" : "overview"))
                    .accessibilityIdentifier("fit-fill")
            }
            Spacer(minLength: 0)
            Button {
                studio.interrupt()
                studio.paused.toggle()
            } label: {
                badge(studio.paused ? "play.fill" : "pause.fill")
            }
            .accessibilityLabel(playText(studio.paused ? "resume" : "pause"))
            .accessibilityIdentifier(studio.paused ? "resume" : "toggle-pause")
            Button {
                audible.toggle()
            } label: {
                badge(audible ? "speaker.wave.2.fill" : "speaker.slash.fill")
            }.accessibilityLabel(audible ? playText("sound.off") : playText("sound.on"))
                .accessibilityIdentifier("sound")
            Button {
                options = true
            } label: {
                badge("ellipsis")
            }
            .accessibilityLabel(playText("menu")).accessibilityIdentifier("menu")
        }
    }

    @ViewBuilder private func backdrop(_ field: Field, area: CGSize, insets: EdgeInsets) -> some View {
        let top = max(10, insets.top) + 44
        let safe = CGRect(
            x: insets.leading, y: top, width: max(0, area.width - insets.leading - insets.trailing),
            height: max(0, area.height - insets.bottom - top))
        let layout = SkyLayout(
            size: area, safe: safe, photo: field.printRect, opening: true,
            grounded: clock.sky.almanac.motif.grounded)
        let animate = !reduceMotion
        let time = animate ? Landscape.time(at: studio.game.tick) : 0
        let touch =
            animate
            ? studio.game.ripple.map { wave in
                Landscape.Touch(
                    point: CGPoint(
                        x: field.rect.minX + wave.point.x * field.scale,
                        y: field.rect.minY + wave.point.y * field.scale), age: wave.age)
            } : nil
        SkyBackground(
            landscape: Landscape(
                sky: clock.sky, layout: layout, time: time, touch: touch, quiet: reduceMotion)
        )
        .equatable()
    }

    private func panel(_ field: Field, area: CGSize) -> some View {
        let canReset = studio.canReset
        let menuHeight: Double = studio.onFrame ? (canReset ? 296 : 248) : 438
        let height = menuHeight + (clock.unavailable ? 120 : 56)
        return ZStack {
            Color.black.opacity(0.35).contentShape(Rectangle()).onTapGesture { options = false }
            ScrollView {
                VStack(spacing: 4) {
                    HStack {
                        Text(playText("samples")).font(.headline)
                        Spacer()
                        Button {
                            options = false
                        } label: {
                            badge("xmark")
                        }.accessibilityLabel(playText("close"))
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
                                    Text(playText("sample.\(sample.rawValue)")).font(.subheadline.bold())
                                }.frame(maxWidth: .infinity)
                            }.accessibilityIdentifier(sample.rawValue)
                        }
                    }.padding(.bottom, 10)
                    if !studio.onFrame {
                        Divider()
                        option(playText("gather"), "person.3.fill") {
                            studio.call(
                                to: field.point(CGPoint(x: area.width / 2, y: area.height / 2)), all: true)
                        }
                        option(playText("path.edit"), "pencil") {
                            dismissTools(); studio.edit()
                        }.accessibilityIdentifier("edit")
                        if !studio.game.actors.isEmpty {
                            Menu {
                                ForEach(studio.game.actors) { a in
                                    Button(playText.name(a, in: studio.game.actors)) {
                                        studio.putAway(a.id); options = false
                                    }
                                }
                            } label: {
                                Label(playText("putAway"), systemImage: "shippingbox").frame(
                                    maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                        }
                    }
                    Divider()
                    Button {
                        localSky.toggle()
                    } label: {
                        HStack {
                            Label(playText("sky.local"), systemImage: "sun.max")
                            Spacer()
                            Image(systemName: localSky ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(localSky ? gold : cream)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(localSky ? .isSelected : [])
                    .accessibilityIdentifier("local-sky")
                    if localSky && clock.unavailable {
                        Text(playText("sky.fallback")).font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if canReset {
                        option(
                            playText(studio.recovering ? "recovery.clear" : "reset"), "arrow.counterclockwise"
                        ) { reset = true }
                        .accessibilityIdentifier("reset")
                    }
                    option(playText("report.title"), "ladybug") {
                        studio.interrupt(); showingDiagnostics = true
                    }
                    .accessibilityIdentifier("diagnostics")
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .frame(
                width: min(area.width - 30, 430),
                height: min(
                    typeSize.isAccessibilitySize ? area.height : height, area.height - 90)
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

    private func chooseFromLibrary() {
        Task {
            await library.request(); photos = true
        }
    }

    private var fixtures: [Backdrop] {
        #if DEBUG
            if ProcessInfo.processInfo.environment["TEST_PLAYGROUND"].flatMap(UUID.init(uuidString:)) != nil {
                return [.flan, .cat, .dogs]
            }
        #endif
        return []
    }

    private func accessible(_ id: String) -> Bool {
        fixtures.contains { $0.rawValue == id } || library.contains(id)
    }

    private func refreshLibrary() {
        // Opening the empty frame or a directly imported file needs no library enumeration.
        guard studio.asset != nil || studio.pendingRestore?.asset != nil || studio.recoveryAsset != nil else {
            return
        }
        if fixtures.isEmpty { library.refresh() }
        if let id = studio.asset, !accessible(id) {
            if loading { cancelTask() }
            checkpoint(.phase)
            studio.hideUnavailablePhoto()
            dismissTools()
        }
        preparePages()
    }

    private func preparePages() {
        if !studio.sampling, !busy, let id = studio.pendingRestore?.asset, accessible(id) {
            openAsset(id)
        }
        revision += 1
    }

    private func prefetch() async {
        nearby = [:]
        studio.neighbors = [:]; studio.directions = []
        guard !studio.sampling, let id = studio.asset else { return }
        if let index = fixtures.firstIndex(where: { $0.rawValue == id }) {
            for d in [-1, 1] where fixtures.indices.contains(index + d) {
                let sample = fixtures[index + d]
                nearby[d] = sample.rawValue
                studio.neighbors[d] = Artwork.background(sample)
            }
        } else {
            nearby = library.adjacent(to: id)
        }
        studio.directions = Set(nearby.keys)
        await withTaskGroup(of: (Int, CGImage?).self) { group in
            for (direction, key) in nearby where studio.neighbors[direction] == nil {
                group.addTask { [library] in (direction, try? await library.image(key)) }
            }
            for await (direction, image) in group {
                guard !Task.isCancelled, studio.asset == id, !studio.sampling else { return }
                studio.neighbors[direction] = image
            }
        }
    }

    private func turnPage(_ direction: Int) {
        guard !busy, let id = nearby[direction], studio.directions.contains(direction) else {
            studio.pageOffset = 0; return
        }
        dismissTools()
        openAsset(id, preview: studio.neighbors[direction])
    }

    private func openAsset(_ id: String, preview: CGImage? = nil) {
        cancelTask()
        if let sample = fixtures.first(where: { $0.rawValue == id }) {
            studio.importPhoto(Artwork.background(sample), original: nil, paths: sample.paths, asset: id)
            studio.pageOffset = 0
            return
        }
        let source = studio.world.state.id
        let trace = Trace(Self.diagnostics)
        trace.record(.photoStarted, .notice, reason: .picker)
        loading = true
        task = Task {
            defer { if !Task.isCancelled { loading = false; previewImage = nil; studio.pageOffset = 0 } }
            var stage = Reason.decode
            do {
                let image: CGImage
                if let preview {
                    image = preview
                } else {
                    image = try await Trace.$current.withValue(trace) { try await library.image(id) }
                }
                try Task.checkCancellation()
                guard studio.world.state.id == source, accessible(id) else { throw MediaError.photo }
                previewImage = image
                stage = .layout
                var paths = [Ridge]()
                if try studio.needsAnalysis(image, asset: id) {
                    stage = .vision
                    paths = try await trace.measure("Photo analysis") { try await Photo.analyze(image).paths }
                }
                try Task.checkCancellation()
                guard studio.world.state.id == source, accessible(id) else { throw MediaError.photo }
                Trace.$current.withValue(trace) {
                    studio.importPhoto(image, original: nil, paths: paths, asset: id)
                }
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace.record(.cancelled, reason: stage)
                    return
                }
                trace.record(.photoFailed, .error, reason: stage, error: error)
                message = playText("error.open")
            }
        }
    }

    private func selectPhoto() {
        dismissTools()
        #if DEBUG
            // Exercise the real import and relaunch path without access to a tester's photo library.
            if !fixtures.isEmpty {
                openAsset(Backdrop.flan.rawValue)
                return
            }
        #endif
        #if os(macOS)
            photoSources = true
        #else
            chooseFromLibrary()
        #endif
    }

    @ViewBuilder private var sources: some View {
        Button(playText("photo.library")) { chooseFromLibrary() }
        Button(playText("photo.file")) { files = true }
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
                                    DragGesture(minimumDistance: 6, coordinateSpace: .named("field"))
                                        .onChanged { v in
                                            motion.sample(
                                                v.location, at: v.time.timeIntervalSinceReferenceDate)
                                            floating = kind
                                            location = v.location
                                        }.onEnded { v in
                                            defer { floating = nil; motion = TouchTrace() }
                                            guard field.visible.contains(v.location),
                                                field.rect.contains(v.location)
                                            else { return }
                                            motion.sample(
                                                v.location, at: v.time.timeIntervalSinceReferenceDate)
                                            add(
                                                kind, at: field.point(v.location), field: field,
                                                velocity: motion.velocity(scale: field.scale),
                                                feeling: motion.feeling)
                                        }
                                        .exclusively(
                                            before: TapGesture().onEnded {
                                                add(kind, at: nil, field: field)
                                            })
                                )
                                .accessibilityElement(children: .ignore).accessibilityLabel(
                                    playText.addLabel(kind)
                                )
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
                        sprite(Artwork.icons[11], side: 36); Text(playText("putAway")).font(.headline.bold())
                    }.frame(width: field.bin.width, height: field.bin.height)
                        .background(overBox ? gold.opacity(0.26) : .clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14).stroke(
                                gold, style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                        )
                        .padding(.horizontal, 24).frame(height: bar).allowsHitTesting(false)
                } else {
                    HStack(spacing: 0) {
                        Button(action: selectPhoto) { shortcut(0, bar) }
                            .accessibilityHint(playText(studio.hasPhoto ? "photo.hint" : "photo.open"))
                            .accessibilityIdentifier("photos")
                        ForEach(1...2, id: \.self) { n in
                            Button {
                                let open = tray != n; dismissTools(); if open { tray = n }
                            } label: {
                                shortcut(n, bar)
                            }.accessibilityIdentifier(n == 1 ? "team" : "tools").accessibilityHint(
                                n == 1 ? playText("team.hint") : "")
                        }
                        Button {
                            dismissTools(); studio.capture()
                        } label: {
                            shortcut(3, bar)
                        }.accessibilityHint(playText("replay.hint", Recording.seconds))
                            .accessibilityIdentifier("capture")
                    }.frame(height: bar)
                }
            }.frame(maxWidth: 540).padding(.horizontal, 6)
                .background(ink.opacity(0.92), in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, max(8, side)).frame(maxWidth: .infinity)
        }
    }

    private func shortcut(_ i: Int, _ bar: Double) -> some View {
        VStack(spacing: 2) {
            sprite(Artwork.icons[i], side: bar < 74 || typeSize.isAccessibilitySize ? 30 : 42)
            Text(playText(["photo.short", "team", "toys", "replay"][i]))
                .font(.subheadline.bold())
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75).foregroundStyle(
                    tray == i ? gold : cream)
        }.frame(maxWidth: .infinity, minHeight: bar).contentShape(Rectangle())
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

    private func editor(_ draft: Draft) -> some View {
        let empty = draft.paths.isEmpty
        return VStack(spacing: 8) {
            Text(playText("path.\(draft.instruction.rawValue)")).font(.subheadline.bold())
            HStack {
                Button(playText("cancel")) { studio.cancelEdit() }.accessibilityIdentifier("cancel")
                if !empty {
                    Button(draft.erase ? playText("path.pen") : playText("path.eraser")) {
                        studio.draft?.erase.toggle()
                    }.accessibilityIdentifier("switch-tool")
                }
                Button(playText("path.done")) {
                    studio.commit(); checkpoint(.edit, trace: draft.trace)
                }.disabled(empty).accessibilityIdentifier("commit")
            }.buttonStyle(.bordered).controlSize(.regular).frame(minHeight: 44)
        }.multilineTextAlignment(.center).padding(10).frame(maxWidth: .infinity).background(ink)
    }

    private var capturePanel: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    let events = studio.play()
                    if audible { sound.play(events) }
                } label: {
                    badge(studio.playing ? "pause.fill" : "play.fill")
                }
                .disabled(studio.clip.count < 2).accessibilityLabel(
                    studio.playing ? playText("pause") : playText("replay.play")
                )
                .accessibilityIdentifier("play")
                Slider(
                    value: Binding(
                        get: { Double(studio.index) },
                        set: {
                            studio.playing = false; studio.index = min(Int($0), max(0, studio.clip.count - 1))
                        }), in: 0...Double(max(1, studio.clip.count - 1)), step: 1
                )
                .accessibilityLabel(playText("replay.choose"))
                Text(playText.time(frame: studio.index + 1, total: studio.clip.count))
                    .monospacedDigit().font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
                Button {
                    studio.resume()
                } label: {
                    badge("xmark")
                }.accessibilityLabel(playText("replay.close")).accessibilityIdentifier("close")
            }
            HStack(spacing: 12) {
                Button {
                    export(.photo)
                } label: {
                    Text(playText("save.photo")).frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityHint(playText("save.photoHint")).accessibilityIdentifier("photo")
                Button {
                    export(.video)
                } label: {
                    Text(playText("save.video")).frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityHint(playText("save.videoHint")).accessibilityIdentifier("video")
                Button {
                    choosingShare = true
                } label: {
                    Text(playText("share")).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("share")
                    .confirmationDialog(
                        playText("share.choose"), isPresented: $choosingShare, titleVisibility: .visible
                    ) {
                        Button(playText("share.photo")) { export(.photo, share: true) }
                            .accessibilityIdentifier("share-photo")
                        Button(playText("share.video")) { export(.video, share: true) }
                            .accessibilityIdentifier("share-video")
                        Button(playText("cancel"), role: .cancel) {}.accessibilityIdentifier("cancel-share")
                    }
            }.font(.headline).foregroundStyle(gold).multilineTextAlignment(.center).fixedSize(
                horizontal: false, vertical: true
            ).frame(minHeight: 48)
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
        loading = false; previewImage = nil; studio.pageOffset = 0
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
                let (photo, key) = try await trace.measure("Photo analysis") {
                    try await Photo.openFile(bytes)
                }
                try Task.checkCancellation()
                Trace.$current.withValue(trace) {
                    studio.importPhoto(
                        photo.image, original: original, paths: photo.paths,
                        key: key)
                }
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace.record(.cancelled, reason: stage); return
                }
                trace.record(.photoFailed, .error, reason: stage, error: error)
                if !Task.isCancelled { message = playText("error.open") }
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
                        message = kind == .video ? playText("saved.video") : playText("saved.photo")
                    } else {
                        trace.record(.cancelled, reason: .save)
                    }
                }
            } catch is Delivery.OriginalFile {
                trace.record(.rejected, .notice, reason: .original)
                message = playText("error.original")
            } catch MediaError.permission {
                trace.record(.rejected, .notice, reason: .permission)
                message = playText("error.permission", playText("app.name"))
            } catch {
                if Task.isCancelled || error is CancellationError {
                    trace.record(.cancelled, reason: stage); return
                }
                if stage != .render { trace.record(.exportFailed, .error, reason: stage, error: error) }
                if !Task.isCancelled { message = share ? playText("error.export") : playText("error.save") }
            }
        }
    }

    private func endSharing(_ item: Delivery, _ failed: Bool) {
        guard item.finishSharing(current: &shared) else { return }
        if failed { message = playText("error.share") }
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
                Text(playText("report.title")).font(.title2.bold())
                Spacer()
                Button(playText("close")) { dismiss() }.accessibilityIdentifier("closeDiagnostics")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(playText("report.details"))
                    Text(playText("report.privacy")).foregroundStyle(.secondary)
                    if deleted {
                        Text(playText("report.deleted")).accessibilityIdentifier("diagnosticsDeleted")
                    } else if report == nil {
                        ProgressView(playText("report.loading"))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let report {
                ShareLink(item: report, preview: SharePreview(playText("report.title"))) {
                    Label(playText("report.share"), systemImage: "square.and.arrow.up").frame(
                        maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("shareDiagnostics")
                Button(playText("report.delete"), role: .destructive) { confirming = true }
                    .frame(maxWidth: .infinity).accessibilityIdentifier("deleteDiagnostics")
                    .confirmationDialog(
                        playText("report.confirm"), isPresented: $confirming, titleVisibility: .visible
                    ) {
                        Button(playText("report.clear"), role: .destructive) {
                            Task {
                                do {
                                    try await diagnostics.clear()
                                    deleted = true; self.report = nil
                                } catch { failure = true }
                            }
                        }
                        Button(playText("cancel"), role: .cancel) {}
                    }
            }
        }.padding(20)
            #if os(macOS)
                .frame(minWidth: 370, idealWidth: 480, minHeight: 360, idealHeight: 540)
            #endif
            .task { report = DiagnosticReport(data: await diagnostics.snapshot()) }
            .alert(playText("report.error"), isPresented: $failure) { Button(playText("close")) {} }
    }
}
