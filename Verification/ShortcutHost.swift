import AppKit

// A disposable GUI target for checking the clipboard app's global hotkey.
// This program never reads clipboard content, files or microphone input.
let application = NSApplication.shared
application.setActivationPolicy(.regular)
let mainMenu = NSMenu()
let applicationItem = NSMenuItem()
mainMenu.addItem(applicationItem)
let applicationMenu = NSMenu()
applicationMenu.addItem(withTitle: "退出粘贴测试窗口", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
applicationItem.submenu = applicationMenu
let editItem = NSMenuItem()
let editMenu = NSMenu(title: "Edit")
editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
editItem.submenu = editMenu
mainMenu.addItem(editItem)
application.mainMenu = mainMenu
let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 480, height: 240),
                      styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "剪贴板粘贴验证（临时）"
let label = NSTextField(labelWithString: "临时粘贴验证窗口，测试后关闭。\n此窗口不会保存输入内容。")
label.frame = NSRect(x: 24, y: 150, width: 430, height: 60)
label.maximumNumberOfLines = 3
window.contentView?.addSubview(label)
let fixtureText = NSTextView(frame: NSRect(x: 24, y: 30, width: 430, height: 90))
fixtureText.string = "R1 clipboard verification 2026-10-13"
fixtureText.font = .systemFont(ofSize: 16)
fixtureText.setAccessibilityIdentifier("r1.fixtureText")
window.contentView?.addSubview(fixtureText)
window.makeKeyAndOrderFront(nil)
application.activate(ignoringOtherApps: true)
application.run()
