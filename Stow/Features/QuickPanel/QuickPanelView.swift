import SwiftUI

/// 빠른 추출 패널 화면(Spotlight형): 주소란 / 불러온 내용 / 저장 설정과 버튼.
struct QuickPanelView: View {
    let model: QuickPanelModel
    @FocusState private var isFieldFocused: Bool

    static let width: CGFloat = 600
    static let height: CGFloat = 176
    /// 패널 모서리 반지름(Liquid Glass 패널은 둥글게)
    static let cornerRadius: CGFloat = 24

    private var extract: ExtractViewModel { model.extract }

    var body: some View {
        @Bindable var extract = extract
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                TextField("주소", text: $extract.urlText, prompt: Text("\(MediaSite.officialNames) 주소를 붙여 넣으세요"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .focused($isFieldFocused)
                    .onSubmit { model.submit() }
                if extract.isFetching {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("영상 정보를 불러오는 중")
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 56)

            Divider().padding(.horizontal, 18)

            ContentRow(extract: extract, addWhenReady: model.addWhenReady) { model.openInMainWindow() }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            Divider().padding(.horizontal, 18)

            HStack(spacing: Metrics.controlSpacing) {
                KindSwitch(model: model)
                FormatChip(model: model)
                FolderChip(model: model)
                Spacer(minLength: 8)
                Button("닫기") { model.dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .modifier(GlassButton(prominent: false))
                Button(extract.addButtonTitle) { model.submit() }
                    .modifier(GlassButton(prominent: true))
                    .disabled(!canSubmit)
            }
            .controlSize(.regular)
            .padding(.horizontal, 14)
            .frame(height: 48)
        }
        .frame(width: Self.width, height: Self.height)
        .modifier(PanelBackground())
        .onChange(of: model.presentationID, initial: true) { isFieldFocused = true }
    }

    private var canSubmit: Bool {
        switch extract.stage {
        case .video, .playlist: extract.canAddToQueue
        case .fetching: !model.addWhenReady
        case .idle, .failed: extract.canFetch
        }
    }
}

/// 종류 전환(오디오·영상). 메인 창 "종류"와 같은 설정이고, 바꾸면 그 종류에서 마지막에 쓴 포맷으로 돌아간다.
/// 오디오만 제공하는 사이트를 불러왔으면 "영상"을 흐리게 하고 눌러도 바뀌지 않는다(패널은 작아서 안내 문구 대신).
private struct KindSwitch: View {
    let model: QuickPanelModel

    var body: some View {
        let settings = model.extract.settings
        let audioOnly = model.extract.site?.isAudioOnly == true && model.extract.stage != .idle
        Picker("종류", selection: Binding(
            get: { settings.mediaKind },
            set: { kind in
                if kind == .video, audioOnly { return }
                settings.mediaKind = kind
            }
        )) {
            ForEach(MediaKind.allCases, id: \.self) { kind in
                Label(kind.displayName, systemImage: kind.symbol)
                    .tag(kind)
                    .selectionDisabled(kind == .video && audioOnly)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("오디오 추출 또는 영상 받기")
    }
}

/// 포맷 칩: 누르면 지금 종류의 포맷 메뉴. 바꾼 값은 메인 창 기본 설정에도 남는다.
private struct FormatChip: View {
    let model: QuickPanelModel

    /// MP3는 높은 음질부터, 그다음 무손실 포맷
    private static let audioFormats: [OutputFormat] =
        MP3Bitrate.allCases.sorted { $0.rawValue > $1.rawValue }.map { .mp3($0) } + [.wav, .flac]
    /// 자주 쓰는 조합만. 다른 해상도는 메인 창에서 고르면 칩에 그대로 나온다.
    private static let videoFormats: [OutputFormat] =
        VideoFormat.mp4.resolutions.map { .video(.mp4, $0) }
        + [.best, .p2160, .p1440, .p1080].map { .video(.best, $0) }

    var body: some View {
        let settings = model.extract.settings
        let current = settings.format
        let formats = settings.mediaKind == .video ? Self.videoFormats : Self.audioFormats
        Menu {
            ForEach(formats, id: \.self) { format in
                if format == .wav || format == .video(.best, .best) { Divider() }
                Toggle(format.displayName, isOn: Binding(
                    get: { current == format },
                    set: { if $0 { model.select(format) } }
                ))
            }
        } label: {
            Label(current.displayName, systemImage: settings.mediaKind.symbol)
        }
        .modifier(ChipStyle())
        .help("포맷")
        .accessibilityLabel("포맷: \(current.displayName)")
    }
}

/// 폴더 칩: 누르면 최근 저장 폴더·다른 폴더…·Finder에서 열기 메뉴.
private struct FolderChip: View {
    let model: QuickPanelModel

    var body: some View {
        let settings = model.extract.settings
        Menu {
            ForEach(settings.availableRecentOutputDirectories, id: \.self) { url in
                Toggle(DisplayPath.abbreviated(url), isOn: Binding(
                    get: { AppSettings.isSameDirectory(url, settings.outputDirectory) },
                    set: { if $0 { model.selectOutputDirectory(url) } }
                ))
            }
            Divider()
            Button("다른 폴더…") { model.chooseOtherFolder() }
            Button("Finder에서 열기") { NSWorkspace.shared.open(settings.outputDirectory) }
                .disabled(!AppSettings.directoryExists(settings.outputDirectory))
        } label: {
            Label(settings.outputFolderName, systemImage: "folder")
        }
        .modifier(ChipStyle())
        .frame(maxWidth: 200, alignment: .leading)
        .help(settings.outputDirectory.path)
        .accessibilityLabel("저장 위치: \(settings.outputFolderName)")
    }
}

extension MediaKind {
    var symbol: String {
        switch self {
        case .audio: "music.note"
        case .video: "film"
        }
    }
}

/// 칩 모양 메뉴 버튼: macOS 26부터는 Liquid Glass 버튼, 그 전에는 테두리 버튼.
private struct ChipStyle: ViewModifier {
    func body(content: Content) -> some View {
        let menu = content
            .menuStyle(.button)
            .menuIndicator(.visible)
            .fixedSize(horizontal: false, vertical: true)
        if #available(macOS 26.0, *) {
            menu.buttonStyle(.glass)
        } else {
            menu.buttonStyle(.bordered)
        }
    }
}

/// 가운데 줄: 안내 / 불러오는 중 / 영상 / 재생목록 / 오류.
private struct ContentRow: View {
    let extract: ExtractViewModel
    let addWhenReady: Bool
    let openInMainWindow: () -> Void

    var body: some View {
        switch extract.state {
        case .idle:
            Text("Return을 누르면 불러온 뒤 지금 설정으로 대기열에 넣고 패널을 닫습니다.")
                .foregroundStyle(.secondary)
        case .fetching:
            Text(addWhenReady ? "영상 정보를 불러오면 바로 대기열에 넣습니다…" : "영상 정보를 불러오는 중…")
                .foregroundStyle(.secondary)
        case .video(let metadata):
            MediaSummary(title: metadata.title, titleLineLimit: 1) {
                VideoThumbnail(
                    url: metadata.thumbnailURL, width: Metrics.compactThumbnailWidth, cornerRadius: 4, site: extract.site
                )
            } details: {
                if extract.isVideoUnavailableForSite, let site = extract.site {
                    StatusMessage(.warning, "\(site.name)는 오디오만 제공합니다. 종류를 오디오로 바꿔 주세요.", lineLimit: 1, compact: true)
                } else {
                    Text(detail(uploader: metadata.uploader, duration: metadata.duration))
                        .monospacedDigit()
                        .lineLimit(1)
                        .accessibilityLabel(
                            [siteName, metadata.uploader, metadata.duration.map(DurationFormat.spoken(from:))]
                                .compactMap { $0 }.joined(separator: ", ")
                        )
                }
            }
            .accessibilityElement(children: .combine)
        case .playlist(let playlist):
            HStack(spacing: Metrics.controlSpacing) {
                MediaSummary(title: playlist.title, titleLineLimit: 1) {
                    PlaylistThumbnail(width: Metrics.compactThumbnailWidth, cornerRadius: 4, site: extract.site)
                } details: {
                    Text(playlistDetail(playlist))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                Button("메인 창에서 고르기…", action: openInMainWindow)
                    .fixedSize()
            }
        case .failed(let error):
            StatusMessage(error: error, lineLimit: 2)
        }
    }

    /// 유튜브가 아니면 채널 줄 맨 앞에 붙이는 사이트 이름(패널, 시안 A). 예: "SoundCloud · 80M · 6:37"
    private var siteName: String? {
        guard let site = extract.site, site != .youTube else { return nil }
        return site.name
    }

    private func detail(uploader: String?, duration: TimeInterval?) -> String {
        [siteName, uploader, duration.map(DurationFormat.string(from:))].compactMap { $0 }.joined(separator: " · ")
    }

    private func playlistDetail(_ playlist: Playlist) -> String {
        if extract.isVideoUnavailableForSite, let site = extract.site {
            return "\(site.name)는 오디오만 제공합니다. 종류를 오디오로 바꿔 주세요."
        }
        let noun = (extract.site ?? .youTube).itemNoun
        let available = extract.pendingAddCount
        let total = playlist.entries.count
        let base = available == total ? "\(noun) \(total)개" : "\(noun) \(total)개 중 받을 수 있는 \(available)개"
        let detail = playlist.isTruncated ? base + " (처음 \(Playlist.maxEntries)개까지)" : base
        return [siteName, detail].compactMap { $0 }.joined(separator: " · ")
    }
}

/// 패널 배경: macOS 26부터는 Liquid Glass(사용자 요청 2026-11-14), 그 전에는 반투명 재질.
/// 둥근 배경 자체(유리·재질)는 `QuickPanelController`가 AppKit 뷰로 깐다(창 그림자가 둥근 모양을 따르도록).
/// 여기서는 macOS 26 전의 가는 테두리만 그린다.
private struct PanelBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
        } else {
            content.overlay {
                RoundedRectangle(cornerRadius: QuickPanelView.cornerRadius, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6))
            }
        }
    }
}

/// 버튼: macOS 26부터는 Liquid Glass 버튼, 그 전에는 기본 버튼.
private struct GlassButton: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content
        }
    }
}
