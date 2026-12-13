import AppKit
import SwiftUI

public struct SettingsView: View {
    @ObservedObject public var settings: AppSettings
    @ObservedObject public var clipboardManager: ClipboardManager
    @ObservedObject public var shelfManager: FileShelfManager

    public init(
        settings: AppSettings = .shared,
        clipboardManager: ClipboardManager = .shared,
        shelfManager: FileShelfManager = .shared
    ) {
        self.settings = settings
        self.clipboardManager = clipboardManager
        self.shelfManager = shelfManager
    }

    public var body: some View {
        TabView {
            appearanceTab
                .tabItem {
                    Label(localized("视觉美化", "Appearance"), systemImage: "sparkles")
                }

            musicTab
                .tabItem {
                    Label(localized("音乐灵动岛", "Music"), systemImage: "music.note")
                }

            productivityTab
                .tabItem {
                    Label(localized("暂存与剪贴板", "Shelf & Clipboard"), systemImage: "tray.full.fill")
                }

            generalTab
                .tabItem {
                    Label(localized("通用", "General"), systemImage: "gearshape")
                }
        }
        .frame(width: 470, height: 340)
        .padding(.vertical, 8)
    }

    private var appearanceTab: some View {
        Form {
            Picker(localized("灵动岛外观主题", "Theme"), selection: $settings.visualTheme) {
                ForEach(IslandVisualTheme.allCases) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }

            Picker(localized("无刘海屏幕形态", "Displays without a notch"), selection: $settings.nonNotchStyle) {
                ForEach(NonNotchStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }

            Toggle(localized("展开时显示底部阴影", "Show shadow when expanded"), isOn: $settings.expandedShadowEnabled)

            Toggle(localized("屏幕顶部左右圆角美化", "Round the top screen corners"), isOn: $settings.topScreenCornersEnabled)

            if settings.topScreenCornersEnabled {
                HStack {
                    Text(localized("顶部屏幕圆角半径", "Corner radius"))
                    Slider(value: $settings.topScreenCornerRadius, in: 6...24, step: 1)
                    Text("\(Int(settings.topScreenCornerRadius)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Toggle(localized("全屏应用（看视频/游戏）时自动隐藏", "Hide in full screen"), isOn: $settings.hideInFullscreen)
        }
        .formStyle(.grouped)
    }

    private var musicTab: some View {
        Form {
            Toggle(localized("切歌时顶部平滑微提示 (Sneak Peek)", "Show a preview when the track changes"), isOn: $settings.sneakPeekOnTrackChange)
            Toggle(localized("频谱条跟随封面主题色", "Match spectrum to artwork"), isOn: $settings.coloredSpectrum)
            Toggle(localized("标题与进度条融合封面主色调", "Tint title and progress bar with artwork colors"), isOn: $settings.artworkTinting)

            Section(localized("播放源说明", "Playback sources")) {
                Text(localized("NotchIsland 内置系统 MediaRemote 流与 Apple Music / Spotify 原生直连双通道，自动校对播放时间轴并防封面错位。", "NotchIsland combines system playback information with Apple Music and Spotify updates to keep artwork and progress in sync."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var productivityTab: some View {
        Form {
            Toggle(localized("拖着文件靠近刘海时自动展开暂存架", "Open the shelf when dragging near the notch"), isOn: $settings.autoOpenShelfOnDrag)

            HStack {
                Text(localized("剪贴板历史最大保留条数", "Clipboard history limit"))
                Spacer()
                Stepper(localized("\(settings.clipboardMaxItems) 条", "\(settings.clipboardMaxItems) items"), value: $settings.clipboardMaxItems, in: 20...300, step: 20)
            }

            Toggle(localized("过滤密码管理器等隐私剪贴内容", "Skip sensitive clipboard items"), isOn: $settings.clipboardPrivacyFilter)

            Section(localized("数据清理", "History")) {
                HStack {
                    Text(localized("当前暂存 \(shelfManager.items.count) 个项目，剪贴板 \(clipboardManager.items.count) 条记录", "Shelf: \(shelfManager.items.count) · Clipboard: \(clipboardManager.items.count)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(localized("清空未置顶剪贴板", "Clear Unpinned")) {
                        clipboardManager.clearUnpinned()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var generalTab: some View {
        Form {
            Picker(localized("界面语言", "Language"), selection: $settings.useEnglish) {
                Text("简体中文").tag(false)
                Text("English").tag(true)
            }
            .pickerStyle(.segmented)

            Toggle(localized("鼠标悬停刘海自动展开", "Expand on hover"), isOn: $settings.openOnHover)

            if settings.openOnHover {
                HStack {
                    Text(localized("悬停展开延迟", "Hover delay"))
                    Slider(value: $settings.hoverDelay, in: 0.05...0.6, step: 0.05)
                    Text(String(format: "%.2fs", settings.hoverDelay))
                        .monospacedDigit()
                        .frame(width: 46, alignment: .trailing)
                }
            }

            Toggle(localized("在顶部菜单栏显示控制图标", "Show menu bar icon"), isOn: $settings.showMenuBarIcon)
            Toggle(localized("开机自动启动", "Open at login"), isOn: Binding(
                get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) }
            ))
            .onAppear { settings.refreshLoginStatus() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                settings.refreshLoginStatus()
            }
            if let message = settings.loginMessage { Text(message).font(.caption).foregroundStyle(.orange) }
        }
        .formStyle(.grouped)
    }
}
