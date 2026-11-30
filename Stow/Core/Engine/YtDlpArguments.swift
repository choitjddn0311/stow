import Foundation

/// yt-dlp 인자 생성. 인자는 배열로만 만들고 셸 문자열을 조합하지 않는다.
struct YtDlpArguments: Sendable {
    let engine: EngineLocator
    /// 테스트에서 추가 옵션(예: 로컬 파일용 `--enable-file-urls`)을 넣을 때 쓴다.
    var additional: [String] = []

    /// 모든 실행에 공통으로 넣는 인자.
    var common: [String] {
        [
            // 사용자의 yt-dlp 설정 파일(~/.config/yt-dlp 등)을 읽지 않는다.
            "--ignore-config",
            "--no-playlist",
            "--color", "never",
            "--ffmpeg-location", engine.ffmpegDirectory.path,
            "--js-runtimes", "deno:" + engine.deno.path,
        ] + additional
    }

    /// 영상·재생목록 조회(`-J`): 한 줄 JSON을 stdout에 출력한다. `FetchedMedia`가 `_type`으로 구분한다.
    /// - 영상 주소(`watch?v=…&list=…` 포함): 공통 인자의 `--no-playlist` 때문에 영상 하나로 조회된다.
    /// - 재생목록 주소(`/playlist?list=…`): `--no-playlist`와 관계없이 재생목록으로 조회된다.
    ///   `--flat-playlist`로 각 영상을 조회하지 않고 목록만 읽고, `--playlist-end`로 처음 `Playlist.maxEntries`개까지만 읽는다.
    func metadata(for url: URL) -> [String] {
        common + [
            "--dump-single-json", "--flat-playlist", "--playlist-end", String(Playlist.maxEntries),
            "--", url.absoluteString,
        ]
    }

    /// 오디오 추출 또는 영상 다운로드. 작업 폴더에 `<영상 ID>.<확장자>`로 저장한다(최종 이름은 호출한 쪽에서 정한다).
    func extract(_ url: URL, format: OutputFormat, workDirectory: URL) -> [String] {
        var arguments = common + Self.formatArguments(for: format)
        arguments += [
            "--embed-metadata",
            // 중간 파일과 결과 파일을 모두 작업 폴더에 둔다. "home:"을 붙여 경로의 ":"가 형식 구분자로 해석되지 않게 한다.
            "--paths", "home:" + workDirectory.path,
            "--paths", "temp:" + workDirectory.path,
            "--output", "%(id)s.%(ext)s",
            "--newline",
            // --print는 --quiet를 함께 켜므로 진행률 출력을 다시 켠다.
            "--progress",
            "--progress-template", ProgressParser.downloadTemplate,
            "--progress-template", ProgressParser.postprocessTemplate,
            "--print", ProgressParser.titleTemplate,
            "--print", ProgressParser.fileTemplate,
            "--",
            url.absoluteString,
        ]
        return arguments
    }

    /// 오디오 선택자: 가장 좋은 오디오, 없으면 가장 좋은 합쳐진 스트림. 미리 듣기 형식(SoundCloud Go+ 트랙의
    /// 30초 `*_preview`)은 고르지 않는다. 미리 듣기만 있으면 "Requested format is not available"로 실패한다.
    static let audioSelector = "bestaudio[format_id!*=preview]/best[format_id!*=preview]"

    /// 오디오 파일에 메타데이터를 넣을 때 영상 스트림(내려받은 파일에 들어 있던 커버 이미지)은 뺀다.
    /// Bandcamp MP3에는 JPEG 커버가 들어 있는데, 번들 ffmpeg는 이미지 파서가 없어 그대로 복사하면 실패한다.
    /// Stow는 아직 앨범 아트를 넣지 않으므로 빼도 달라지는 것이 없다. 영상 포맷에는 쓰지 않는다.
    static let audioMetadataArguments = ["--postprocessor-args", "Metadata:-vn"]

    /// 포맷별 선택·변환 인자.
    static func formatArguments(for format: OutputFormat) -> [String] {
        switch format {
        case .mp3(let bitrate):
            ["--format", audioSelector, "--extract-audio", "--audio-format", "mp3",
             "--audio-quality", "\(bitrate.rawValue)K"] + audioMetadataArguments
        case .wav:
            ["--format", audioSelector, "--extract-audio", "--audio-format", "wav"] + audioMetadataArguments
        case .flac:
            ["--format", audioSelector, "--extract-audio", "--audio-format", "flac"] + audioMetadataArguments
        case .video(.mp4, let resolution):
            // H.264 영상(오디오 없는 스트림) + AAC(m4a) 오디오. 나뉜 스트림이 없으면 처음부터 합쳐진 MP4.
            // 다시 인코딩하지 않고 MP4로 합친다. HLS(m3u8)는 고르지 않는다(MPEG-TS를 다시 담는 데
            // 번들 ffmpeg에 없는 영상 파서가 필요할 수 있어서).
            ["--format", "bv[vcodec^=avc1][protocol!*=m3u8]+ba[ext=m4a][protocol!*=m3u8]/b[ext=mp4][protocol!*=m3u8]"]
                + sortArguments(resolution)
                + ["--merge-output-format", "mp4"]
        case .video(.best, let resolution):
            // 가장 높은 해상도의 영상(오디오 없는 스트림) + 오디오. HLS는 고르지 않는다.
            // QuickTime에서 열리는 MP4가 되도록 오디오는 AAC(m4a)를, 같은 해상도면 영상은 AV1을 먼저 고른다
            // (Opus·VP9는 MP4에 담기지 않아 WebM이 된다). 그래도 안 되면 WebM, 그다음 MKV.
            ["--format", "bv[protocol!*=m3u8]+ba[ext=m4a][protocol!*=m3u8]/bv[protocol!*=m3u8]+ba[protocol!*=m3u8]/b[protocol!*=m3u8]",
             "--format-sort", (resolution == .best ? "res" : "res:\(resolution.rawValue)") + ",vcodec:av01",
             "--merge-output-format", "mp4/webm/mkv"]
        }
    }

    /// `-S res:N`: N 이하 중 가장 높은 해상도를 고르고, 그런 것이 없으면 N보다 높은 것 중 가장 낮은 것.
    private static func sortArguments(_ resolution: VideoResolution) -> [String] {
        resolution == .best ? [] : ["--format-sort", "res:\(resolution.rawValue)"]
    }
}
