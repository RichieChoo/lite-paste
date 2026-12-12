import AppKit
import SwiftUI
import R1Core

@MainActor final class StorePreviewModel: ObservableObject {
    @Published var mode = "all"
    @Published var headline = "复制过的，随时取用。"
    @Published var caption = "文字、链接、图片与文件，留在本机，顺手找回。"
}

@main struct AppStorePreview {
 @MainActor static func main() throws {
  let app = NSApplication.shared
  app.setActivationPolicy(.regular)
  let project = Bundle.main.object(forInfoDictionaryKey: "R1FixtureProjectPath") as! String
  FileManager.default.changeCurrentDirectoryPath(project)
  let dir = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1]) : URL(fileURLWithPath: project).appendingPathComponent("r1/.build/store-marketing/session-" + UUID().uuidString)
  try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
  try dir.path.write(toFile: project + "/r1/.build/store-marketing/active-directory.txt",atomically:true,encoding:.utf8)
  let history = HistoryStore(fileURL: dir.appendingPathComponent("screenshot-history.json"))
  precondition(history.entries.isEmpty, "Use a new fixture directory; never open real user history")
  let edit = ClipboardSource(name: "文本编辑", bundleIdentifier: "com.apple.TextEdit")
  let chrome = ClipboardSource(name: "Google Chrome", bundleIdentifier: "com.google.Chrome")
  let finder = ClipboardSource(name: "访达", bundleIdentifier: "com.apple.finder")
  history.capture("本周计划\n周五完成设计评审\n整理产品反馈，留下下一步。", source: edit)
  if let e=history.entries.first { history.toggleFavorite(e.id) }
  history.capture("https://developer.apple.com/documentation/swiftui/", source: chrome)
  if let e=history.entries.first { history.setWebTitle("SwiftUI 开发文档", for: e.id, expectedText: e.text) }
  history.capture("https://developer.apple.com/design/human-interface-guidelines/", source: chrome)
  if let e=history.entries.first { history.setWebTitle("Human Interface Guidelines", for: e.id, expectedText: e.text);history.toggleFavorite(e.id) }
  history.capture("让复制粘贴保持连贯。\n记录灵感，收集链接，随时取用。", source: edit)
  if let e=history.entries.first { history.rename(e.id, title: "项目备忘") }
  history.captureMedia(.files([dir.appendingPathComponent("项目资料.zip")]), source: finder)
  let data = try Data(contentsOf: URL(fileURLWithPath: "r1/App/Assets.xcassets/AppIcon.appiconset/icon_512_2x.png"))
  history.captureMedia(.image(data: data, type: "public.png", name: "图标设计"), source: chrome)
  if let e=history.entries.first { history.toggleFavorite(e.id) }
  let board=NSPasteboard.withUniqueName()
  let monitor=ClipboardMonitor(history: history,pasteboard: AppKitClipboard(pasteboard: board))
  monitor.start() // This named fixture board is never the system clipboard.
  let model=StorePreviewModel()
  let permission=PastePermissionStatus(check:{true})
  let login=LaunchAtLoginController(service:DemoLoginItemService())
  let retention=HistoryRetentionController(history:history)
  let root=StorePreviewRoot(model:model,history:history,monitor:monitor,permission:permission,login:login,retention:retention)
  let view=NSHostingView(rootView:root)
  let window=NSWindow(contentRect:NSRect(x:100,y:100,width:1440,height:900),styleMask:[.borderless],backing:.buffered,defer:false)
  window.title="r1 商店材料预览"
  window.contentView=view
  window.isReleasedWhenClosed=false
  window.center();window.makeKeyAndOrderFront(nil);app.activate()
  Timer.scheduledTimer(withTimeInterval:0.2,repeats:true) { _ in
   MainActor.assumeIsolated {
    let request=dir.appendingPathComponent("request.json")
    guard let data=try? Data(contentsOf:request),let value=try? JSONSerialization.jsonObject(with:data) as? [String:String] else{return}
    try? FileManager.default.removeItem(at:request)
    model.mode=value["mode"] ?? model.mode
    model.headline=value["headline"] ?? model.headline
    model.caption=value["caption"] ?? model.caption
   }
  }
  app.run()
  monitor.stop();board.releaseGlobally()
 }
}

private struct StorePreviewRoot: View {
 @ObservedObject var model:StorePreviewModel
 let history:HistoryStore
 let monitor:ClipboardMonitor
 let permission:PastePermissionStatus
 let login:LaunchAtLoginController
 let retention:HistoryRetentionController
 var body:some View {
  ZStack {
   LinearGradient(colors:[Color(red:0.96,green:0.98,blue:1),Color(red:0.87,green:0.93,blue:0.98)],startPoint:.topLeading,endPoint:.bottomTrailing)
   if model.mode == "settings" {
    HStack(spacing:90) {
     VStack(alignment:.leading,spacing:24) {
      brand
      Text(model.headline).font(.system(size:48,weight:.semibold)).foregroundStyle(Color(red:0.09,green:0.18,blue:0.28))
      Text(model.caption).font(.system(size:20)).foregroundStyle(.secondary).lineSpacing(9)
      Text("本地历史 · 收藏保护 · 按需授权").font(.system(size:15)).foregroundStyle(.secondary)
     }.frame(width:510,alignment:.leading)
     AppSettingsView(permission:permission,login:login,retention:retention,isolatedDemo:false,openPermissionPage:{},revealApplication:{},openLoginItems:{},onClose:{})
      .frame(width:480,height:640).background(Color(nsColor:.windowBackgroundColor)).clipShape(RoundedRectangle(cornerRadius:20)).shadow(color:.black.opacity(0.12),radius:30,y:16)
    }.padding(70)
   } else {
    VStack(alignment:.leading,spacing:0) {
     brand
     Text(model.headline).font(.system(size:48,weight:.semibold)).foregroundStyle(Color(red:0.09,green:0.18,blue:0.28)).padding(.top,60)
     Text(model.caption).font(.system(size:20)).foregroundStyle(.secondary).padding(.top,18)
     Spacer(minLength:50)
     QuickPasteView(history:history,monitor:monitor,isolatedDemo:false,shortcutMessage:nil,layout:QuickPanelLayout(screenWidth:1440,screenHeight:900),compactTypeTabs:false,initialSelectionID:nil,requestRename:{_ in},requestTitleRefresh:{_ in},requestClear:{},pasteEntry:{_,_ in},dismiss:{})
      .frame(width:1320,height:245).background(Color(nsColor:.windowBackgroundColor)).clipShape(RoundedRectangle(cornerRadius:24)).shadow(color:.black.opacity(0.13),radius:26,y:14)
      .id(model.mode)
     HStack(spacing:24) { Text("⌘ ⇧ V  唤起");Text("⌘ 1–9  按序号粘贴");Text("⇧ Return  纯文本") }.font(.system(size:16)).foregroundStyle(.secondary).padding(.top,28)
     Spacer(minLength:50)
    }.padding(60)
   }
  }.frame(width:1440,height:900).environment(\.colorScheme,.light).environment(\.appearsActive,true)
 }
 private var brand:some View {
  HStack(spacing:12) {
   if let icon=NSImage(contentsOfFile:"r1/App/Assets.xcassets/AppIcon.appiconset/icon_128_2x.png") {Image(nsImage:icon).resizable().frame(width:48,height:48)}
   Text("r1").font(.system(size:28,weight:.semibold));Text("Mac 剪贴板").font(.system(size:16)).foregroundStyle(.secondary)
  }
 }
}
