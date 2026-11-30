import Foundation
import Testing
@testable import Stow

struct MediaURLTests {
    @Test(arguments: [
        "https://www.youtube.com/watch?v=abc123",
        "https://youtube.com/watch?v=abc123&list=PL1",
        "http://m.youtube.com/watch?v=abc123",
        "https://music.youtube.com/watch?v=abc123",
        "https://youtu.be/abc123",
        "youtu.be/abc123",
        "  https://www.youtube.com/shorts/abc123\n",
        "https://WWW.YOUTUBE.COM/watch?v=abc123",
        "youtube.com/watch?v=abc123&redirect=https://x",  // 쿼리 안의 "://"는 스킴이 아니다
        "https://youtu.be/playlist",  // youtu.be는 영상 ID만 온다
    ])
    func acceptsYouTubeURLs(_ input: String) throws {
        let media = try MediaURL.parse(input)
        #expect(media.url.scheme == "https" || media.url.scheme == "http")
        #expect(media.site == .youTube)
    }

    @Test(arguments: [
        "",
        "abc",
        "https://www.youtube.com/",
        "ftp://youtube.com/watch?v=abc123",
        "file:///Users/me/youtube.com/a",
    ])
    func rejectsOtherInput(_ input: String) {
        #expect(throws: EngineError.invalidURL) { try MediaURL.parse(input) }
        #expect(throws: EngineError.invalidURL) { try MediaURL.parse(input, allowsOtherSites: true) }
    }

    /// 재생목록 주소는 받는다(영상을 골라 대기열에 넣는다).
    @Test func acceptsPlaylistURL() throws {
        let media = try MediaURL.parse("https://www.youtube.com/playlist?list=PL123")
        #expect(media.url.path == "/playlist")
    }

    /// 채널 주소는 yt-dlp를 실행하기 전에 거부한다.
    @Test(arguments: [
        "https://www.youtube.com/@channel",
        "https://www.youtube.com/@channel/videos",
        "https://www.youtube.com/channel/UC123",
        "https://www.youtube.com/c/name",
        "https://www.youtube.com/user/name",
    ])
    func rejectsChannelPages(_ input: String) {
        #expect(throws: EngineError.channelNotSupported(.youTube)) { try MediaURL.parse(input) }
    }

    @Test(arguments: [
        ("https://soundcloud.com/the80m/the-following", MediaSite.soundCloud),
        ("soundcloud.com/the80m/the-following?in=x/sets/y", .soundCloud),
        ("https://m.soundcloud.com/the80m/the-following", .soundCloud),
        ("https://soundcloud.com/the-concept-band/sets/the-royal-concept-ep", .soundCloud),
        ("https://on.soundcloud.com/AbCd1", .soundCloud),
        ("https://jstrecords.bandcamp.com/album/entropy-ep", .bandcamp),
        ("http://benprunty.bandcamp.com/track/lanius-battle", .bandcamp),
    ])
    func acceptsMusicSites(_ input: String, _ site: MediaSite) throws {
        #expect(try MediaURL.parse(input).site == site)
    }

    /// 사용자·아티스트 전체 페이지는 유튜브 채널처럼 받지 않는다.
    @Test(arguments: [
        ("https://soundcloud.com/the80m", MediaSite.soundCloud),
        ("https://soundcloud.com/the80m/tracks", .soundCloud),
        ("https://soundcloud.com/the80m/sets", .soundCloud),
        ("https://jstrecords.bandcamp.com/", .bandcamp),
        ("https://jstrecords.bandcamp.com/music", .bandcamp),
        ("https://bandcamp.com/discover", .bandcamp),
    ])
    func rejectsArtistPages(_ input: String, _ site: MediaSite) {
        #expect(throws: EngineError.channelNotSupported(site)) { try MediaURL.parse(input) }
    }

    /// 공식 지원이 아닌 사이트는 실험적 설정을 켰을 때만 받는다. 비슷한 이름의 도메인은 다른 사이트다.
    @Test(arguments: [
        ("https://vimeo.com/123", "vimeo.com"),
        ("https://www.example.com/watch?v=abc123", "example.com"),
        ("https://notyoutube.com/watch?v=abc123", "notyoutube.com"),
        ("https://youtube.com.evil.com/watch?v=abc123", "youtube.com.evil.com"),
        ("https://soundcloud.com.evil.com/a/b", "soundcloud.com.evil.com"),
    ])
    func otherSitesNeedExperimentalSetting(_ input: String, _ host: String) throws {
        #expect(throws: EngineError.unsupportedSite(host)) { try MediaURL.parse(input) }
        #expect(try MediaURL.parse(input, allowsOtherSites: true).site == .other(host: host))
    }

    @Test func siteNamesAndMessages() {
        #expect(MediaSite.officialNames == "유튜브·SoundCloud·Bandcamp")
        #expect(MediaSite.youTube.blockedTitle == "유튜브가 요청을 막았습니다")
        #expect(MediaSite.other(host: "vimeo.com").blockedTitle == "vimeo.com 사이트가 요청을 막았습니다")
        #expect(EngineError.unsupportedSite("vimeo.com").errorDescription
            == "아직 지원하지 않는 사이트입니다(vimeo.com). 유튜브·SoundCloud·Bandcamp 주소를 넣어 주세요.")
        #expect(MediaSite.soundCloud.isAudioOnly && MediaSite.bandcamp.isAudioOnly && !MediaSite.youTube.isAudioOnly)
    }
}

struct ProgressParserTests {
    @Test func parsesDownloadProgress() {
        #expect(
            ProgressParser.parse("[stow:download] downloading 261120 529244 NA 256731519.09 3")
                == .progress(.downloading(fraction: 261120.0 / 529244.0, bytesPerSecond: 256731519.09, secondsRemaining: 3))
        )
    }

    @Test func usesEstimatedTotalWhenExactIsMissing() {
        #expect(
            ProgressParser.parse("[stow:download] downloading 50 NA 200 NA NA")
                == .progress(.downloading(fraction: 0.25, bytesPerSecond: nil, secondsRemaining: nil))
        )
    }

    @Test func unknownTotalHasNoFraction() {
        #expect(
            ProgressParser.parse("[stow:download] downloading 1024 NA NA NA NA")
                == .progress(.downloading(fraction: nil, bytesPerSecond: nil, secondsRemaining: nil))
        )
    }

    @Test func finishedDownloadIsComplete() {
        #expect(
            ProgressParser.parse("[stow:download] finished 529244 529244 NA 327260832.4 NA")
                == .progress(.downloading(fraction: 1, bytesPerSecond: 327260832.4, secondsRemaining: nil))
        )
    }

    @Test func parsesPostprocessorStarts() {
        #expect(ProgressParser.parse("[stow:postprocess] started ExtractAudio") == .progress(.converting))
        #expect(ProgressParser.parse("[stow:postprocess] started Metadata") == .progress(.embeddingMetadata))
        #expect(ProgressParser.parse("[stow:postprocess] finished ExtractAudio") == nil)
        #expect(ProgressParser.parse("[stow:postprocess] started MoveFiles") == nil)
    }

    @Test func parsesOutputFileWithSpaces() {
        #expect(
            ProgressParser.parse("[stow:file] /tmp/work dir/abc 123.mp3") == .outputFile("/tmp/work dir/abc 123.mp3")
        )
    }

    @Test(arguments: [
        "[download] 12.3% of 3.00MiB",
        "WARNING: something",
        "[stow:download] downloading 1 2",
        "[stow:file] ",
        "",
    ])
    func ignoresOtherLines(_ line: String) {
        #expect(ProgressParser.parse(line) == nil)
    }
}

struct YtDlpErrorMapperTests {
    @Test(arguments: [
        ("ERROR: [youtube] abc: Private video. Sign in if you've been granted access to this video", EngineError.privateVideo),
        ("ERROR: [youtube] abc: Sign in to confirm your age. This video may be inappropriate for some users.", .ageRestricted),
        ("ERROR: [youtube] abc: Sign in to confirm you’re not a bot. Use --cookies-from-browser", .blocked(.youTube)),
        ("ERROR: [youtube] abc: Join this channel to get access to members-only content like this video", .loginRequired),
        ("ERROR: [youtube] abc: Video unavailable. This video has been removed by the uploader", .videoUnavailable),
        ("ERROR: [youtube] abc: The uploader has not made this video available in your country", .videoUnavailable),
        ("ERROR: [youtube] abc: This live event will begin in 3 hours.", .liveNotSupported),
        ("ERROR: Unsupported URL: https://www.youtube.com/about", .unsupportedURL),
        ("ERROR: [youtube] abc: Requested format is not available. Use --list-formats", .noAudioFormat),
        ("ERROR: [youtube] abc: Unable to download webpage: <urlopen error [Errno 8] nodename nor servname provided>", .network),
        ("ERROR: unable to write data: [Errno 28] No space left on device", .diskFull),
        ("ERROR: unable to open for writing: [Errno 13] Permission denied: '/x.part'", .permissionDenied),
        ("ERROR: Postprocessing: audio conversion failed: Error opening output files", .conversionFailed),
        ("ERROR: [youtube] abc: Unable to download webpage: HTTP Error 429: Too Many Requests", .blocked(.youTube)),
        ("ERROR: unable to download video data: HTTP Error 403: Forbidden", .blocked(.youTube)),
        ("ERROR: [youtube] abc: Video unavailable. This content isn’t available, try again later.", .blocked(.youTube)),
    ])
    func mapsKnownErrors(_ line: String, _ expected: EngineError) {
        #expect(YtDlpErrorMapper.map(stderr: ["WARNING: ignore me", line]) == expected)
    }

    /// 차단 문구에는 요청한 사이트를 넣는다. SoundCloud에서 오디오 형식이 없으면 미리 듣기 전용 트랙이다.
    @Test func usesRequestedSite() {
        let tooMany = ["ERROR: [soundcloud] 1: Unable to download JSON metadata: HTTP Error 429: Too Many Requests"]
        #expect(YtDlpErrorMapper.map(stderr: tooMany, site: .soundCloud) == .blocked(.soundCloud))
        let noFormat = ["ERROR: [soundcloud] 75206121: Requested format is not available. Use --list-formats for a list of available formats"]
        #expect(YtDlpErrorMapper.map(stderr: noFormat, site: .soundCloud) == .previewOnly)
        #expect(YtDlpErrorMapper.map(stderr: noFormat, site: .bandcamp) == .noAudioFormat)
        #expect(YtDlpErrorMapper.map(stderr: noFormat, video: true, site: .soundCloud) == .noVideoFormat)
    }

    @Test func keepsUnknownMessage() {
        let error = YtDlpErrorMapper.map(stderr: ["ERROR: something new happened"])
        #expect(error == .unknown("ERROR: something new happened"))
        #expect(error.localizedDescription.contains("알 수 없는 오류"))
    }

    /// `ERROR:` 줄이 없으면 경고·진행률 줄로 분류하지 않고, 남은 마지막 줄을 원문으로 남긴다.
    @Test func ignoresWarningsWhenNoErrorLine() {
        let error = YtDlpErrorMapper.map(stderr: [
            "[stow:postprocess] started ExtractAudio",
            "WARNING: ffmpeg timed out",
            "Traceback (most recent call last):",
            "KeyboardInterrupt",
        ])
        #expect(error == .unknown("Traceback (most recent call last):\nKeyboardInterrupt"))
    }
}

struct VideoMetadataTests {
    @Test func decodesYtDlpJSON() throws {
        let json = """
        {"id": "abc123", "title": "제목: 테스트", "duration": 212.5, "thumbnail": "https://i.ytimg.com/vi/abc123/maxresdefault.jpg",
         "uploader": "채널", "webpage_url": "https://www.youtube.com/watch?v=abc123", "live_status": "not_live",
         "formats": [{"format_id": "251"}], "_type": "video"}
        """
        let metadata = try JSONDecoder().decode(VideoMetadata.self, from: Data(json.utf8))
        #expect(metadata == VideoMetadata(
            id: "abc123", title: "제목: 테스트", duration: 212.5,
            thumbnailURL: URL(string: "https://i.ytimg.com/vi/abc123/maxresdefault.jpg"),
            uploader: "채널", webpageURL: URL(string: "https://www.youtube.com/watch?v=abc123"),
            liveStatus: "not_live"
        ))
    }

    @Test func toleratesMissingOptionalFields() throws {
        let metadata = try JSONDecoder().decode(VideoMetadata.self, from: Data(#"{"id": "x", "channel": "c"}"#.utf8))
        #expect(metadata.title == "x")
        #expect(metadata.duration == nil)
        #expect(metadata.uploader == "c")
    }

    @Test func decodesVideoAsFetchedMedia() throws {
        let json = #"{"id": "abc", "title": "영상", "_type": "video"}"#
        let media = try JSONDecoder().decode(FetchedMedia.self, from: Data(json.utf8))
        guard case .video(let metadata) = media else { Issue.record("영상으로 해석되지 않음"); return }
        #expect(metadata.title == "영상")
    }

    /// `yt-dlp -J --flat-playlist` 형식. 잘못된 항목(ID 없음·이상한 ID)은 빼고 나머지는 살린다.
    @Test func decodesPlaylistEntries() throws {
        let json = """
        {"id": "PL1", "title": "내 목록", "_type": "playlist", "entries": [
          {"_type": "url", "id": "dQw4w9WgXcQ", "title": "첫 곡", "duration": 212.0, "url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ"},
          {"_type": "url", "id": "abc_DEF-123", "title": "[Private video]", "duration": null},
          {"_type": "url", "title": "ID 없음"},
          {"_type": "url", "id": "../evil", "title": "이상한 ID"},
          {"_type": "url", "id": "zzz"},
          {"_type": "url", "id": "dQw4w9WgXcQ", "title": "중복"},
          {"_type": "url", "ie_key": "YoutubeTab", "id": "PLxxxxxxxxx", "title": "하위 재생목록"},
          {"_type": "playlist", "id": "UCxxxxxxxxx", "title": "채널 탭"},
          {"_type": "url", "ie_key": "Youtube", "id": "zzzzzzzzzzz"}
        ], "playlist_count": 900}
        """
        let media = try JSONDecoder().decode(FetchedMedia.self, from: Data(json.utf8))
        guard case .playlist(let playlist) = media else { Issue.record("재생목록으로 해석되지 않음"); return }
        #expect(playlist.title == "내 목록")
        // ID 11자만, 중복 제거, 하위 재생목록·채널 탭(ie_key·_type) 제외
        #expect(playlist.entries.map(\.id) == ["dQw4w9WgXcQ", "abc_DEF-123", "zzzzzzzzzzz"])
        #expect(playlist.entries[0].title == "첫 곡")
        #expect(playlist.totalCount == 900)
        #expect(playlist.isTruncated)
        #expect(playlist.entries[0].duration == 212)
        #expect(playlist.entries[0].url == URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
        #expect(playlist.entries[1].isUnavailable)
        #expect(!playlist.entries[0].isUnavailable)
        #expect(playlist.entries[2].title == "제목 없음")
    }

    @Test func rejectsUnknownMediaType() {
        let json = #"{"id": "x", "_type": "multi_video"}"#
        #expect(throws: EngineError.unsupportedURL) {
            try JSONDecoder().decode(FetchedMedia.self, from: Data(json.utf8))
        }
    }
}

struct YtDlpArgumentsTests {
    private let engine = try! EngineLocator.bundled()

    @Test func metadataArgumentsEndWithURLAfterSeparator() {
        let url = URL(string: "https://youtu.be/abc")!
        let arguments = YtDlpArguments(engine: engine).metadata(for: url)
        #expect(arguments.contains("--ignore-config"))
        #expect(arguments.contains("--no-playlist"))
        #expect(arguments.contains("--dump-single-json"))
        #expect(arguments.suffix(2) == ["--", "https://youtu.be/abc"])
        #expect(arguments.contains("deno:" + engine.deno.path))
    }

    @Test func mp3UsesConstantBitrate() {
        let arguments = YtDlpArguments(engine: engine)
            .extract(URL(string: "https://youtu.be/abc")!, format: .mp3(.kbps320), workDirectory: URL(filePath: "/tmp/w"))
        #expect(arguments.containsPair(["--audio-format", "mp3"]))
        #expect(arguments.containsPair(["--audio-quality", "320K"]))
        #expect(arguments.containsPair(["--paths", "home:/tmp/w"]))
        #expect(arguments.contains("--embed-metadata"))
    }

    @Test(arguments: [OutputFormat.wav, .flac])
    func losslessFormatsHaveNoQuality(_ format: OutputFormat) {
        let arguments = YtDlpArguments(engine: engine)
            .extract(URL(string: "https://youtu.be/abc")!, format: format, workDirectory: URL(filePath: "/tmp/w"))
        #expect(arguments.containsPair(["--audio-format", format.fileExtension ?? ""]))
        #expect(!arguments.contains("--audio-quality"))
    }

    @Test func mp4PicksH264AndMergesWithoutAudioExtraction() {
        let arguments = YtDlpArguments(engine: engine)
            .extract(URL(string: "https://youtu.be/abc")!, format: .video(.mp4, .p720), workDirectory: URL(filePath: "/tmp/w"))
        #expect(arguments.containsPair(["--format", "bv[vcodec^=avc1][protocol!*=m3u8]+ba[ext=m4a][protocol!*=m3u8]/b[ext=mp4][protocol!*=m3u8]"]))
        #expect(arguments.containsPair(["--format-sort", "res:720"]))
        #expect(arguments.containsPair(["--merge-output-format", "mp4"]))
        #expect(!arguments.contains("--extract-audio"))
        #expect(!arguments.contains("--audio-format"))
        #expect(arguments.contains("--embed-metadata"))
    }

    @Test func bestQualityHasNoResolutionLimitAndFlexibleContainer() {
        let arguments = YtDlpArguments(engine: engine)
            .extract(URL(string: "https://youtu.be/abc")!, format: .video(.best, .best), workDirectory: URL(filePath: "/tmp/w"))
        #expect(arguments.containsPair(["--format", "bv[protocol!*=m3u8]+ba[ext=m4a][protocol!*=m3u8]/bv[protocol!*=m3u8]+ba[protocol!*=m3u8]/b[protocol!*=m3u8]"]))
        // 해상도가 먼저(가장 높은 것), 같은 해상도면 AV1(MP4에 담김)
        #expect(arguments.containsPair(["--format-sort", "res,vcodec:av01"]))
        #expect(arguments.containsPair(["--merge-output-format", "mp4/webm/mkv"]))
        #expect(!arguments.contains("--extract-audio"))
    }

    @Test func bestQualityWithResolutionSortsByIt() {
        let arguments = YtDlpArguments(engine: engine)
            .extract(URL(string: "https://youtu.be/abc")!, format: .video(.best, .p1440), workDirectory: URL(filePath: "/tmp/w"))
        #expect(arguments.containsPair(["--format-sort", "res:1440,vcodec:av01"]))
    }

    @Test func videoFormatErrors() {
        let missing = ["ERROR: [youtube] abc: Requested format is not available. Use --list-formats"]
        #expect(YtDlpErrorMapper.map(stderr: missing, video: true) == .noVideoFormat)
        #expect(YtDlpErrorMapper.map(stderr: missing) == .noAudioFormat)
        // 형식이 하나도 없는 영상은 포맷을 바꿔도 안 되므로 영상 포맷 문구가 아니다.
        #expect(YtDlpErrorMapper.map(stderr: ["ERROR: [youtube] abc: No video formats found!"], video: true) == .noAudioFormat)
    }

    @Test func fileExtensions() {
        #expect(OutputFormat.video(.mp4, .p1080).fileExtension == "mp4")
        #expect(OutputFormat.video(.best, .best).fileExtension == nil)  // 결과 파일 확장자를 쓴다
        #expect(OutputFormat.flac.fileExtension == "flac")
    }
}

struct VideoProgressTests {
    @Test(arguments: [
        ("avc1.640028 none", DownloadPart.video),
        ("none mp4a.40.2", DownloadPart.audio),
        ("avc1.42001E mp4a.40.2", DownloadPart.combined),
    ])
    func downloadPartFromCodecs(_ codecs: String, _ part: DownloadPart) {
        #expect(
            ProgressParser.parse("[stow:download] downloading 50 100 NA NA NA \(codecs)")
                == .progress(.downloading(fraction: 0.5, bytesPerSecond: nil, secondsRemaining: nil, part: part))
        )
    }

    @Test func overallProgressFillsOneBarAcrossParts() {
        #expect(DownloadPart.overall(0, part: .video) == 0)
        #expect(DownloadPart.overall(1, part: .video) == DownloadPart.videoShare)
        #expect(DownloadPart.overall(0, part: .audio) == DownloadPart.videoShare)  // 영상이 끝난 자리에서 이어진다
        #expect(DownloadPart.overall(1, part: .audio) == 1)
        #expect(DownloadPart.overall(0.3, part: .combined) == 0.3)
    }

    @Test func mergerIsMerging() {
        #expect(ProgressParser.parse("[stow:postprocess] started Merger") == .progress(.merging))
    }

    @Test func progressTextNamesThePart() {
        let video = OutputFormat.video(.mp4, .p1080)
        #expect(ProgressText.text(for: .downloading(fraction: 0.42, bytesPerSecond: nil, secondsRemaining: 8, part: .video), format: video)
            == "영상 받는 중 42% · 약 8초 남음")
        #expect(ProgressText.text(for: .downloading(fraction: 0.5, bytesPerSecond: nil, secondsRemaining: nil, part: .audio), format: video)
            == "오디오 받는 중 50%")
        #expect(ProgressText.text(for: .merging, format: video) == "영상과 오디오를 합치는 중…")
        // 오디오 추출은 지금처럼 "다운로드 중"
        #expect(ProgressText.text(for: .downloading(fraction: 0.5, bytesPerSecond: nil, secondsRemaining: nil, part: .audio), format: .mp3(.kbps320))
            == "다운로드 중 50%")
    }

    @Test func displayNamesAndActions() {
        #expect(OutputFormat.video(.mp4, .p1080).displayName == "MP4 1080p")
        #expect(OutputFormat.video(.best, .best).displayName == "최고 화질")
        #expect(OutputFormat.video(.best, .p1440).displayName == "최고 화질 1440p")
        #expect(OutputFormat.video(.mp4, .p720).actionTitle == "MP4로 받기")
        #expect(OutputFormat.video(.best, .best).actionTitle == "최고 화질로 받기")
        #expect(OutputFormat.flac.actionTitle == "FLAC으로 추출")
        #expect(OutputFormat.mp3(.kbps192).actionTitle == "MP3로 추출")
    }
}

struct FileNamingTests {
    @Test(arguments: [
        ("평범한 제목", "평범한 제목"),
        ("AC/DC: Live", "AC-DC- Live"),
        ("  앞뒤   공백\n줄바꿈\t탭  ", "앞뒤 공백 줄바꿈 탭"),
        ("...숨김 파일", "숨김 파일"),
        ("", "오디오"),
        ("///", "---"),
        ("...", "오디오"),
        (". .숨김", "숨김"),  // 점과 공백이 섞여도 숨김 파일이 되지 않는다
        (" . . ", "오디오"),
    ])
    func sanitizes(_ title: String, _ expected: String) {
        #expect(FileNaming.sanitize(title) == expected)
    }

    @Test func truncatesByBytesWithoutBreakingCharacters() {
        let name = FileNaming.sanitize(String(repeating: "가👍🏽", count: 100))
        #expect(name.utf8.count <= FileNaming.maxBytes)
        #expect(name.hasPrefix("가👍🏽가"))
        #expect(name.unicodeScalars.last != "\u{1F44D}")  // 피부색 조합 중간에서 끊기지 않음
    }
}

private extension Array where Element == String {
    func containsPair(_ pair: [String]) -> Bool {
        indices.dropLast().contains { self[$0] == pair[0] && self[$0 + 1] == pair[1] }
    }
}

/// SoundCloud·Bandcamp의 `yt-dlp -J --flat-playlist` 결과(2026-12-01 번들 yt-dlp 2026.10.26 실제 출력에서 필요한 값만 뽑음).
struct MusicSiteDecodingTests {
    @Test func soundCloudTrackHasLossySourceBitrate() throws {
        let json = """
        {"_type": "video", "id": "343609555", "title": "The Following", "uploader": "80M", "duration": 397.175,
         "thumbnail": "https://i1.sndcdn.com/artworks-000243916348-ktoo7d-original.jpg",
         "webpage_url": "https://soundcloud.com/the80m/the-following", "abr": 160, "acodec": "mp4a.40.2",
         "format_id": "hls_aac_160k", "extractor_key": "Soundcloud"}
        """
        let metadata = try JSONDecoder().decode(VideoMetadata.self, from: Data(json.utf8))
        #expect(metadata.uploader == "80M")
        #expect(metadata.lossySourceBitrate == 160)
        #expect(!metadata.isPreviewOnly)
    }

    /// 무료 트랙은 무손실 원본(ALAC)이라 원본 음질 안내를 하지 않는다.
    @Test func bandcampLosslessTrackHasNoSourceBitrate() throws {
        let json = #"{"_type": "video", "id": "2650410135", "title": "Lanius", "abr": null, "acodec": "alac", "format_id": "falac"}"#
        let metadata = try JSONDecoder().decode(VideoMetadata.self, from: Data(json.utf8))
        #expect(metadata.lossySourceBitrate == nil)
    }

    /// Go+ 트랙은 30초 미리 듣기 형식만 있다.
    @Test func soundCloudPreviewOnlyTrack() throws {
        let json = #"{"_type": "video", "id": 75206121, "title": "World On Fire", "duration": 30.0, "format_id": "http_mp3_0_0_preview"}"#
        let metadata = try JSONDecoder().decode(VideoMetadata.self, from: Data(json.utf8))
        #expect(metadata.id == "75206121")  // 숫자 ID도 받는다
        #expect(metadata.isPreviewOnly)
    }

    /// Bandcamp 앨범: 항목은 트랙 주소(`url`)를 그대로 쓰고, ID는 숫자다.
    @Test func bandcampAlbumUsesEntryURLs() throws {
        let json = """
        {"_type": "playlist", "id": "entropy-ep", "title": "\\"Entropy\\" EP", "playlist_count": 3, "extractor_key": "BandcampAlbum",
         "entries": [
          {"_type": "url", "id": "1317106790", "title": "Entropy", "url": "https://jstrecords.bandcamp.com/track/entropy", "ie_key": "Bandcamp"},
          {"_type": "url", "id": "507884965", "title": "Entropy (RoughMath Remix)", "url": "https://jstrecords.bandcamp.com/track/entropy-roughmath-remix", "ie_key": "Bandcamp"},
          {"_type": "url", "id": 2350421365, "title": "Entropy (Aaronic Remix)", "url": "https://jstrecords.bandcamp.com/track/entropy-aaronic-remix", "ie_key": "Bandcamp"},
          {"_type": "url", "id": "1", "title": "주소 없음", "ie_key": "Bandcamp"},
          {"_type": "url", "id": "2", "title": "하위 앨범", "url": "https://x.bandcamp.com/album/y", "ie_key": "BandcampAlbum"}
         ]}
        """
        let media = try JSONDecoder().decode(FetchedMedia.self, from: Data(json.utf8))
        guard case .playlist(let playlist) = media else { Issue.record("재생목록으로 해석되지 않음"); return }
        #expect(playlist.title == "\"Entropy\" EP")
        #expect(playlist.entries.map(\.id) == ["1317106790", "507884965", "2350421365"])
        #expect(playlist.entries[1].url == URL(string: "https://jstrecords.bandcamp.com/track/entropy-roughmath-remix"))
        #expect(playlist.entries.allSatisfy { !$0.isTitlePlaceholder && $0.duration == nil })
    }

    /// SoundCloud 세트: 항목(`url_transparent`)에 제목이 없어 주소 끝부분을 임시 제목으로 쓴다.
    @Test func soundCloudSetEntriesHavePlaceholderTitles() throws {
        let json = """
        {"_type": "playlist", "id": "2284613", "title": "The Royal Concept EP", "uploader": "The Royal Concept", "playlist_count": 2,
         "extractor_key": "SoundcloudSet", "entries": [
          {"album": "The Royal Concept EP", "ie_key": "Soundcloud", "id": "75206121", "_type": "url_transparent",
           "url": "https://soundcloud.com/the-concept-band/world-on-fire-1"},
          {"ie_key": "Soundcloud", "id": "47127625", "_type": "url_transparent",
           "url": "https://soundcloud.com/the-concept-band/gimme-twice-mastered"},
          {"ie_key": "Soundcloud", "id": "47127631", "_type": "url_transparent",
           "url": "https://api-v2.soundcloud.com/tracks/47127631"}
         ]}
        """
        let media = try JSONDecoder().decode(FetchedMedia.self, from: Data(json.utf8))
        guard case .playlist(let playlist) = media else { Issue.record("재생목록으로 해석되지 않음"); return }
        #expect(playlist.entries.map(\.title) == ["world-on-fire-1", "gimme-twice-mastered", "제목 없음"])
        #expect(playlist.entries.allSatisfy { $0.isTitlePlaceholder })
        #expect(playlist.entries[0].url == URL(string: "https://soundcloud.com/the-concept-band/world-on-fire-1"))
    }

    /// 추출기 표시 없이 자기 주소를 가진 다른 사이트 항목은 ID 길이와 관계없이 그 주소로 받는다(유튜브 주소로 바꾸지 않음).
    @Test func entryWithoutExtractorKeepsItsOwnURL() throws {
        let json = """
        {"_type": "playlist", "id": "p", "title": "목록", "entries": [
          {"_type": "url", "id": "abcdefghijk", "title": "11자 ID", "url": "https://vimeo.com/1"},
          {"_type": "url", "id": "42", "title": "숫자 ID", "url": "https://vimeo.com/2"},
          {"_type": "url", "id": "dQw4w9WgXcQ", "title": "유튜브", "url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ"}
        ]}
        """
        let media = try JSONDecoder().decode(FetchedMedia.self, from: Data(json.utf8))
        guard case .playlist(let playlist) = media else { Issue.record("재생목록으로 해석되지 않음"); return }
        #expect(playlist.entries.map(\.url.absoluteString)
            == ["https://vimeo.com/1", "https://vimeo.com/2", "https://www.youtube.com/watch?v=dQw4w9WgXcQ"])
    }

    /// 단축 주소가 프로필로 이어진 경우: 불러온 목록의 추출기 이름으로 알아본다.
    @Test func userCatalogIsRecognized() throws {
        let json = #"{"_type": "playlist", "id": "1", "title": "80M", "extractor_key": "SoundcloudUser", "entries": []}"#
        guard case .playlist(let playlist) = try JSONDecoder().decode(FetchedMedia.self, from: Data(json.utf8)) else {
            Issue.record("재생목록으로 해석되지 않음")
            return
        }
        #expect(playlist.isArtistCatalog)
        #expect(!Playlist(id: "a", title: "a", entries: [], extractorKey: "SoundcloudSet").isArtistCatalog)
        #expect(!Playlist(id: "a", title: "a", entries: [], extractorKey: "BandcampAlbum").isArtistCatalog)
        #expect(!Playlist(id: "a", title: "a", entries: [], extractorKey: "YoutubeTab").isArtistCatalog)
    }

    /// 유튜브의 차단 신호(403·봇 확인)는 다른 사이트에서 대기열을 멈추지 않는다. 429만 차단으로 본다.
    @Test func otherSitesOnlyTreat429AsBlocked() {
        let forbidden = ["ERROR: [soundcloud] 1: Unable to download JSON metadata: HTTP Error 403: Forbidden"]
        #expect(YtDlpErrorMapper.map(stderr: forbidden, site: .soundCloud) == .videoUnavailable)
        #expect(YtDlpErrorMapper.map(stderr: forbidden, site: .youTube) == .blocked(.youTube))
        let notAvailable = ["ERROR: [bandcamp] 1: This content isn't available"]
        #expect(YtDlpErrorMapper.map(stderr: notAvailable, site: .bandcamp) != .blocked(.bandcamp))
    }

    @Test func parsesTitleLine() {
        #expect(ProgressParser.parse("[stow:title] World On Fire (Re-Mastered)") == .title("World On Fire (Re-Mastered)"))
        #expect(ProgressParser.parse("[stow:title] NA") == .title("NA"))
        #expect(ProgressParser.parse("[stow:title] ") == nil)
    }

    /// 오디오는 미리 듣기 형식을 고르지 않고, 받기 전에 제목을 출력한다.
    @Test func audioArgumentsSkipPreviewsAndPrintTitle() throws {
        let arguments = YtDlpArguments(engine: try EngineLocator.bundled())
            .extract(URL(string: "https://soundcloud.com/a/b")!, format: .mp3(.kbps320), workDirectory: URL(filePath: "/tmp/w"))
        #expect(arguments.containsPair(["--format", "bestaudio[format_id!*=preview]/best[format_id!*=preview]"]))
        #expect(arguments.containsPair(["--print", ProgressParser.titleTemplate]))
        #expect(arguments.containsPair(["--postprocessor-args", "Metadata:-vn"]))
        let video = YtDlpArguments(engine: try EngineLocator.bundled())
            .extract(URL(string: "https://youtu.be/abc")!, format: .video(.mp4, .p1080), workDirectory: URL(filePath: "/tmp/w"))
        #expect(!video.contains("--postprocessor-args"))
    }
}
