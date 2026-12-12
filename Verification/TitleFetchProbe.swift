import Foundation
import R1Core

/// Explicit public-URL probe only. Never loads history or system clipboard.
@main struct TitleFetchProbe {
    static func main() async {
        let fetcher = WebPageTitleFetcher()
        for raw in CommandLine.arguments.dropFirst() {
            guard let url = URL(string: raw) else { continue }
            let title = await fetcher.title(for: url)
            print("\(raw) -> \(title ?? "(unavailable)")")
        }
    }
}
