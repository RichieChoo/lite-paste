<p align="center"><img src="website/public/assets/icon.png" alt="" width="104"></p>
<h1 align="center">Lite Paste</h1>
<p align="center">顺滑、小巧的 macOS 剪贴板。按 ⌘⇧V，找回刚才复制的内容。</p>
<p align="center"><a href="https://github.com/RichieChoo/lite-paste/releases/latest">下载最新版本</a> · <a href="https://richieyu.tech/lite-paste/#try-lite-paste">在线体验</a> · <a href="https://richieyu.tech/lite-paste/shortcuts.html">快捷键指南</a> · <a href="LICENSE">个人使用许可</a></p>

![Lite Paste 的横向卡片面板，按来源应用和内容类型展示复制历史](website/public/assets/lite-paste-46-overview-white-clean.png)

写到一半，刚复制的链接被下一段文字覆盖了？在当前应用里按 **⌘⇧V**，输入几个关键词，按 **Return** 把链接粘回光标所在的位置。

## 安装与第一次粘贴

适用于 **macOS 14 或更高版本**，支持 Apple silicon 与 Intel。使用 SwiftUI 和 AppKit 构建，无需注册账号。

1. 打开 [GitHub Releases](https://github.com/RichieChoo/lite-paste/releases/latest)。安装包在 Assets 下，Source code 是供自行编译的源码。
2. 将 Lite Paste 放入“应用程序”并启动。应用常驻菜单栏，从启动后新复制的内容开始记录。
3. 复制一段文字，再复制一个链接。按 **⌘⇧V** 打开面板，选择刚才的文字，按 **Return**。
4. 自动粘贴需要 macOS 允许发送输入事件。未授权时可用 **⌘C** 复制选中的卡片，回到目标应用按 **⌘V**。

## 从一条历史到一组常用片段

- **找回内容**　浏览文本、链接、图片和文件引用。记不清原文时，可以按来源应用和内容类型筛选。
- **保留常用内容**　收藏地址、模板或代码片段，给难辨认的卡片改名。收藏不会随普通历史自动过期。
- **整理与迁移**　多选卡片批量收藏或删除。按时间范围导出 JSON，导入时与本机历史合并。文件卡片只记录引用，不备份原始文件。

| 操作 | 默认快捷键 |
| --- | --- |
| 打开面板 / 关闭面板 | ⌘⇧V / Esc |
| 从搜索框进入卡片，左右选择 | ↓，然后 ← 或 → |
| 粘贴 / 尝试以纯文本粘贴 | Return / ⇧Return |
| 直接取用前九张卡片 | ⌘1 至 ⌘9 |
| 切换类型 / 来源应用 | Tab 或 ⇧Tab / ⌘⇧G |
| 收藏选中项 / 只看收藏 | ⌘D / ⌘⇧D |
| 连续多选 / 逐项多选 | ⇧← 或 ⇧→ / ⌘单击 |

## 隐私

历史保存在本机，不会同步到开发者服务器。**本地历史与导出的 JSON 未加密**。复制密码或密钥前可先退出 Lite Paste。直接分发版会为未命名的 HTTP 和 HTTPS 链接自动获取标题，目标网站可能收到包含查询参数的地址和你的 IP。详见[隐私说明](https://richieyu.tech/lite-paste/privacy.html)。

## 原样编译

安装带 Swift 6 的 Xcode 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。在仓库根目录运行以下命令，可执行核心测试并构建无需开发者账号的 Debug 版本。

```sh
git clone https://github.com/RichieChoo/lite-paste.git
cd lite-paste
swift test --scratch-path .build/lite-paste-core -j 2
xcodegen generate
xcodebuild -project "Lite Paste.xcodeproj" -scheme "Lite Paste" -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath .build/lite-paste-xcode \
  -jobs 2 CODE_SIGNING_ALLOWED=NO build
```

生成的工程为 `Lite Paste.xcodeproj`。上述命令用于本地验证，不生成已签名和公证的分发包。

## 使用许可与反馈

源码公开，**仅限个人非商用**。允许下载、原样编译和使用。未经书面许可不得修改、商用或另行分发。欢迎分享官方链接。完整条款见 [LICENSE](LICENSE)。

遇到问题请先查看[使用帮助](https://richieyu.tech/lite-paste/support.html)，也可以在 [Issues](https://github.com/RichieChoo/lite-paste/issues) 提供 macOS 版本和复现步骤。反馈公开可见，请用示例内容替换真实剪贴板记录。

## Starfall Corridor（星烬回廊）试玩

在[作品入口](https://richieyu.tech/lite-paste/xingchen-huilang/)打开浏览器试玩，无需安装。桌面端使用 **WASD** 移动、鼠标瞄准并按住左键持续攻击，空格闪避，`Q` 释放星爆。

移动端使用左侧虚拟摇杆移动，拖动右侧触控区域瞄准并持续攻击，点击右下角的闪避和星爆按钮使用技能。奖励选择和事件弹窗会保持在触控 UI 上层，可以直接点击选择。
