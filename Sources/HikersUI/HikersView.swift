import Combine
import HikersCore
import HikersMedia
import PhotosUI
import SwiftUI

// Select the property wrapper on toolchains that also expose a State macro.
typealias ViewState<Value> = SwiftUI.State<Value>

public struct HikersView: View {
    @Environment(\.scenePhase) private var phase
    @ViewState private var studio = Studio(now: ProcessInfo.processInfo.systemUptime)
    @ViewState private var sound = Sound()
    @ViewState private var audible = false
    @ViewState private var selection: PhotosPickerItem?
    @ViewState private var files = false
    @ViewState private var task: Task<Void, Never>?
    @ViewState private var loading = false
    @ViewState private var exporting = false
    @ViewState private var saving = false
    @ViewState private var choosingShare = false
    @ViewState private var shared: Delivery?
    @ViewState private var message: String?
    @ViewState private var inspect = false
    @ViewState private var showMask = false
    @ViewState private var showTrail = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private let forest = Color(red: 0.08, green: 0.29, blue: 0.23)
    private let paper = Color(red: 0.99, green: 0.975, blue: 0.93)

    public init() {
        _ = ExportFiles.current
    }

    public var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    header
                    if !studio.editing && studio.current.sample != nil { samples }
                    let available = max(225, proxy.size.height - (studio.editing ? 254 : 348))
                    Stage(
                        project: studio.project, frame: studio.playback.frame,
                        tool: studio.editing ? studio.tool : nil,
                        showTrail: inspect && showTrail, showMask: inspect && showMask
                    ) { points in
                        studio.input(points)
                    }
                    .frame(maxWidth: .infinity, maxHeight: available)
                    .shadow(color: forest.opacity(0.12), radius: 7, y: 4)
                    if studio.editing {
                        editor
                    } else {
                        controls
                        #if os(macOS)
                            inspector
                        #endif
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .frame(maxWidth: 680, minHeight: proxy.size.height)
                .frame(maxWidth: .infinity)
                .disabled(exporting || saving || shared != nil)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .fontDesign(.rounded)
        .foregroundStyle(forest).tint(forest)
        .background(paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .buttonStyle(.plain)
        .overlay {
            if loading || exporting {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(loading ? "山を探しています…" : "作品を仕上げています…")
                    Button("取り消す") { cancelTask() }.buttonStyle(.bordered)
                }
                .padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .onReceive(Timer.publish(every: 1 / Double(Playback.fps), on: .main, in: .common).autoconnect()) {
            _ in
            if studio.playback.playing { studio.playback.update(now: now) }
        }
        .onChange(of: studio.revision) { syncSound() }
        .onChange(of: studio.playback.playing) { syncSound() }
        .onChange(of: audible) { syncSound() }
        .onChange(
            of: phase == .active && !choosingShare && !exporting && !saving && shared == nil, initial: true
        ) {
            _, active in
            studio.setActive(active, now: now)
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
        .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url):
                openFile(url)
            case .failure: message = "写真を開けませんでした。別の写真を選んでください。"
            }
        }
        #if os(macOS)
            .dropDestination(for: URL.self) { items, _ in
                guard !exporting, !saving, shared == nil, let url = items.first, url.isFileURL else {
                    return false
                }
                openFile(url)
                return true
            }
            .overlay(alignment: .bottom) {
                if let shared {
                    Sharing(item: shared, finish: endSharing).frame(width: 1, height: 1).id(shared.id)
                }
            }
        #else
            .sheet(item: $shared) { item in
                Sharing(item: item, finish: endSharing)
            }
        #endif
        .alert(
            message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
        ) {
            Button("閉じる", role: .cancel) {}
        }
        .onDisappear {
            cancelTask()
            shared = nil
            sound.stop()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "mountain.2.fill").foregroundStyle(forest, .orange)
            Text("ちいさな登山隊").font(.title2.bold()).minimumScaleFactor(0.7)
            Spacer()
            Button {
                audible.toggle()
            } label: {
                Image(systemName: audible ? "speaker.wave.2.fill" : "speaker.slash.fill").actionArea()
            }
            .accessibilityLabel(audible ? "効果音を切る" : "効果音を入れる")
        }
    }

    private var samples: some View {
        HStack(spacing: 4) {
            ForEach(Mountain.allCases, id: \.self) { mountain in
                let selected = studio.current.sample == mountain
                Button {
                    cancelTask()
                    studio.accept(Project(sample: mountain), now: now)
                } label: {
                    Text(mountain == .cat ? "ねこ" : (mountain == .ice ? "かき氷" : "プリン"))
                        .font(.headline).frame(maxWidth: .infinity)
                        .actionArea()
                        .background(selected ? forest : Color.clear, in: Capsule())
                        .foregroundStyle(selected ? .white : forest)
                }.accessibilityIdentifier(mountain.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(3).background(forest.opacity(0.07), in: Capsule())
    }

    private var controls: some View {
        let sample = studio.current.sample != nil
        let playback = studio.playback
        return VStack(spacing: 12) {
            HStack {
                Button {
                    if playback.playing {
                        studio.playback.seek(playback.frame)
                    } else {
                        studio.playback.play(now: now)
                    }
                } label: {
                    Image(systemName: playback.playing ? "pause.fill" : "play.fill").actionArea()
                }
                .accessibilityLabel(playback.playing ? "一時停止" : "再生")
                .accessibilityIdentifier("play")
                ProgressView(value: Double(playback.frame), total: Double(Playback.count - 1))
                Button {
                    studio.playback.play(now: now, restart: true)
                    syncSound()
                } label: {
                    Image(systemName: "arrow.counterclockwise").actionArea()
                }
                .accessibilityLabel("もう一度登る")
                Button {
                    studio.edit()
                } label: {
                    Label("コースを直す", systemImage: "pencil").font(.subheadline.bold()).actionArea()
                }.accessibilityIdentifier("edit").disabled(loading)
            }
            if !sample { videoButton }
            HStack(spacing: 8) {
                PhotosPicker(selection: $selection, matching: .images) {
                    Label(sample ? "自分の写真で登る" : "別の山へ", systemImage: "photo.on.rectangle")
                        .primaryLabel(forest, filled: sample)
                }.accessibilityIdentifier("photos")
                Button {
                    files = true
                } label: {
                    Image(systemName: "folder").font(.title3).frame(width: 50, height: 50)
                        .background(forest.opacity(0.09), in: Circle())
                }.accessibilityLabel("ファイルから選ぶ")
            }
            HStack(spacing: 16) {
                if sample {
                    Button {
                        export(.video)
                    } label: {
                        Text("動画を保存").actionArea()
                    }
                } else {
                    Button {
                        cancelTask()
                        studio.accept(Project(sample: .cat), now: now)
                    } label: {
                        Text("見本へ").actionArea()
                    }
                }
                Button {
                    export(.photo)
                } label: {
                    Text("記念写真を保存").actionArea()
                }
                .accessibilityIdentifier("photo")
                Button {
                    choosingShare = true
                } label: {
                    Label("共有", systemImage: "square.and.arrow.up").actionArea()
                }
                .fixedSize().accessibilityIdentifier("share")
                .confirmationDialog("共有する作品", isPresented: $choosingShare, titleVisibility: .visible) {
                    Button("動画を共有") { export(.video, share: true) }
                    Button("記念写真を共有") { export(.photo, share: true) }
                    Button("取り消す", role: .cancel) {}
                }
            }
            .font(.subheadline.bold()).minimumScaleFactor(0.8)
        }
    }

    private var videoButton: some View {
        Button {
            export(.video)
        } label: {
            Label("動画を保存", systemImage: "arrow.down.to.line").primaryLabel(forest)
        }.accessibilityIdentifier("video")
    }

    private var editor: some View {
        VStack(spacing: 12) {
            if studio.project.tools.count > 1 {
                Picker("コースの修正", selection: $studio.tool) {
                    ForEach(studio.project.tools, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            Text(studio.instruction).font(.subheadline).multilineTextAlignment(.center)
            HStack(spacing: 14) {
                Button {
                    studio.cancel(now: now)
                } label: {
                    Text("取り消す").actionArea()
                }
                .accessibilityIdentifier("cancel")
                Button {
                    studio.commit(now: now)
                } label: {
                    Text("登り直す").primaryLabel(forest)
                }.disabled(!studio.canCommit).accessibilityIdentifier("commit")
            }
        }
    }

    #if os(macOS)
        private var inspector: some View {
            DisclosureGroup("動きを確認", isExpanded: $inspect) {
                VStack {
                    HStack {
                        Button("戻る") { studio.playback.seek(studio.playback.frame - 1) }
                        Slider(
                            value: Binding(
                                get: { Double(studio.playback.frame) }, set: { studio.playback.seek(Int($0)) }
                            ),
                            in: 0...Double(Playback.count - 1), step: 1)
                        Button("進む") { studio.playback.seek(studio.playback.frame + 1) }
                        Text("\(studio.playback.frame + 1) / \(Playback.count)").monospacedDigit()
                        Button("このコマを保存") { export(.photo, frame: studio.playback.frame) }
                    }
                    HStack {
                        Toggle(
                            "半速",
                            isOn: Binding(
                                get: { studio.playback.rate == 0.5 },
                                set: {
                                    studio.playback.setRate($0 ? 0.5 : 1, now: now)
                                    syncSound()
                                }))
                        Toggle("繰り返す", isOn: $studio.playback.loops).onChange(of: studio.playback.loops) {
                            syncSound()
                        }
                        Toggle("経路", isOn: $showTrail)
                        Toggle("領域", isOn: $showMask)
                        Picker(
                            "芝居",
                            selection: Binding(
                                get: { studio.current.performance },
                                set: {
                                    studio.selectPerformance($0, now: now)
                                })
                        ) {
                            Text("自動").tag(Performance?.none)
                            ForEach(Performance.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                        }
                    }
                }.padding(.top, 8).buttonStyle(.bordered)
            }.font(.callout)
        }
    #endif

    private func syncSound() { sound.update(studio, enabled: audible) }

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
        task = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                try Task.checkCancellation()
                let photo = try await Photo.load(data())
                try Task.checkCancellation()
                studio.accept(Project(photo: photo, original: original), now: now)
            } catch {
                if !Task.isCancelled { message = "写真を読み込めませんでした。別の写真を選んでください。" }
            }
        }
    }

    private func export(_ kind: Output, share: Bool = false, frame: Int = Playback.count - 1) {
        guard let renderer = studio.current.renderer, !loading, !exporting else { return }
        let effects = audible
        exporting = true
        task = Task {
            defer { if !Task.isCancelled { exporting = false } }
            do {
                let item = try Delivery(kind)
                var handedOff = false
                defer { if !handedOff { item.discard() } }
                try await Export(renderer).write(kind, to: item.url, sound: effects, frame: frame)
                try Task.checkCancellation()
                if share {
                    shared = item
                    handedOff = true
                } else {
                    // Once the system owns the save, it controls cancellation.
                    saving = true
                    exporting = false
                    defer { saving = false }
                    if try await item.save(protecting: studio.current.original) {
                        message = kind == .video ? "動画を保存しました。" : "写真を保存しました。"
                    }
                }
            } catch is Delivery.OriginalFile {
                message = "元の写真は上書きできません。別の名前か保存先を選んでください。"
            } catch MediaError.permission {
                message = "写真を追加できません。設定で写真への追加を許可してください。"
            } catch {
                if !Task.isCancelled { message = "書き出せませんでした。空き容量と保存先を確認して、もう一度お試しください。" }
            }
        }
    }

    private func endSharing(_ item: Delivery, _ failed: Bool) {
        guard item.finishSharing(current: &shared) else { return }
        if failed { message = "共有できませんでした。共有先を選び直してください。" }
    }
}

extension View {
    nonisolated fileprivate func actionArea() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    nonisolated fileprivate func primaryLabel(_ color: Color, filled: Bool = true) -> some View {
        self.font(.headline).foregroundStyle(filled ? Color.white : color)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(filled ? color : color.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
    }
}
