# NotchIsland

[English](README.md) · **简体中文**

在 Mac 屏幕顶部切歌、暂存文件、找回刚才复制的内容。NotchIsland 使用 SwiftUI 和 AppKit 开发，支持 macOS 14 及以上版本。没有刘海的显示器也能用，可选择贴顶或悬浮胶囊。

![专辑流光主题下的音乐控制界面](docs/screenshots/music-zh.png)

## 日常使用

- **音乐** · 点击刘海查看歌名和封面，拖动进度条、切歌或暂停。可用控件随播放器而异。「视觉美化」里可以切换纯净曜石黑、专辑流光和液态微光边框。
- **暂存** · 把文件拖到刘海附近，切换到目标应用后再拖出去。右键可以快速预览、在访达中显示或通过隔空投送分享。
- **剪贴** · 搜索复制过的文本、链接、文件和图片，点击卡片即可再次复制。常用内容可以置顶，清空未置顶记录时会保留。

![剪贴板历史、搜索和分类筛选](docs/screenshots/clipboard-zh.png)

截图均来自使用示例内容的应用界面。

## 编译与运行

在 Mac 上安装带 Swift 6 工具链的 Xcode，并将它选为当前开发工具，然后在终端运行以下命令。

```sh
git clone https://github.com/vvanjune/NotchIsland.git
cd NotchIsland
bash Scripts/build_app.sh
open build/NotchIsland.app
```

脚本会生成本地签名的应用。长期使用时，建议先退出应用并移到「应用程序」，再开启「开机自动启动」。运行 `swift test` 可执行自动化测试。

**切换语言** · 展开刘海，点击齿轮，进入「通用 → 界面语言」，选择「简体中文」或「English」。默认使用简体中文，重启后保留选择。英文界面可在 **General → Language** 切回中文。

## 权限与数据

音乐控制使用系统 MediaRemote 接口，并与 Apple Music 和 Spotify 联动。macOS 可能会请求「自动化」权限。MediaRemote 是非公开系统接口，兼容性可能随 macOS 版本变化。

剪贴板历史和暂存架索引保存在本机的 `~/Library/Application Support/NotchIsland/`。隐私过滤会跳过带有已知敏感标记的内容，普通文本形式的密码等仍可能被记录，请及时删除。暂存架引用原有文件，拖入的文本和图片数据会生成本地副本。

内置 MediaRemoteAdapter 的授权信息见[第三方许可说明](THIRD_PARTY_LICENSES.md)。
