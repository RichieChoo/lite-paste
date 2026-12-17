# Lite Paste Logo

当前图标为用户选定的「01 叠页」。浅蓝底色呼应官网，两张错开的圆角卡片代表剪贴板历史；正面用两条短线表示内容。

从仓库根目录运行 `swift scripts/generate-icons.swift` 可重新生成全部图标。绘图使用 Core Graphics，不依赖外部工具或服务。

- `source.png` 和 `AppIcon-1024.png` 是满版、不透明的 sRGB 图稿。
- `AppIcon-macOS-1024.png` 带透明圆角及留边，作为 macOS 及网站图标素材的共同母版。
- 脚本同时更新 `App/Assets.xcassets/` 内的 App 图标和 18 pt 单色菜单栏模板，以及 `website/public/assets/` 内的网站图标、PNG 和双尺寸 ICO favicon。
