import KeyboardShortcuts
import SwiftUI

/// 설정 창(⌘,). 포맷·저장 위치는 메인 창에서 바꾼다.
/// - 일반: 빠른 추출 단축키
/// - 사이트: 공식 지원 사이트 목록과 "다른 사이트도 시도(실험적)"
struct SettingsView: View {
    /// 열려 있는 탭. 메인 창의 "다른 사이트도 시도하기…"가 사이트 탭으로 바꿔 연다.
    enum Tab: String {
        case general, sites

        static let storageKey = "settingsTab"
    }

    @Bindable var settings: AppSettings
    @AppStorage(Tab.storageKey) private var tab: Tab = .general

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings()
                .tabItem { Label("일반", systemImage: "gearshape") }
                .tag(Tab.general)
            SiteSettings(settings: settings)
                .tabItem { Label("사이트", systemImage: "globe") }
                .tag(Tab.sites)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("단축키") {
                    KeyboardShortcuts.Recorder(for: .quickExtract)
                }
            } header: {
                Text("빠른 추출")
            } footer: {
                Text("어느 앱에서든 이 단축키를 누르면 빠른 추출 패널이 열립니다. 클립보드에 받을 수 있는 주소가 있으면 바로 불러오고, Return을 누르면 지금 설정으로 대기열에 넣습니다. 창을 닫아도 Stow가 메뉴 막대에 남아 있는 동안 동작합니다.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 공식 지원 사이트와 각 사이트에서 되는 것, 그리고 실험적 설정.
struct SiteSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("지원하는 사이트") {
                ForEach(MediaSite.official, id: \.self) { site in
                    LabeledContent {
                        Text("공식")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    } label: {
                        Text(site.name)
                        Text(site.capabilities)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Section {
                Toggle(isOn: $settings.allowsOtherSites) {
                    Text("다른 사이트도 시도(실험적)")
                    Text("엔진이 지원하는 다른 사이트 주소도 받아 봅니다. 사이트에 따라 안 되거나 제목·썸네일이 빠질 수 있습니다. 로그인이 필요하거나 복제 방지가 걸린 콘텐츠(넷플릭스·스포티파이 등)는 받지 않습니다.")
                }
            } header: {
                Text("그 밖의 사이트")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}
