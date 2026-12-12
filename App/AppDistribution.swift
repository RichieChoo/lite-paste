import Foundation

enum AppDistribution {
    #if R1_APP_STORE
    static let isStore = true
    #else
    static let isStore = false
    #endif
    static let takeTitle = "粘贴"
    static let plainTitle = "纯文本粘贴"
}
