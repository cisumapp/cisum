import UIKit
import UniformTypeIdentifiers

/// Share sheet → cisum: hands the shared link to the app, which looks it up by id. The app does the
/// reading, so whatever was shared, a link or a sentence with one in it, goes over as it is.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        Task {
            if let shared = await sharedText() { open(shared) }
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func sharedText() async -> String? {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        for type in [UTType.url, .plainText] {
            for provider in providers where provider.hasItemConformingToTypeIdentifier(type.identifier) {
                switch try? await provider.loadItem(forTypeIdentifier: type.identifier) {
                case let url as URL where !url.isFileURL: return url.absoluteString
                case let text as String: return text
                default: continue
                }
            }
        }
        return nil
    }

    /// An extension reaches the app only through the application object up its responder chain.
    private func open(_ shared: String) {
        var link = URLComponents(string: "cisum://open")
        link?.queryItems = [URLQueryItem(name: "url", value: shared)]
        guard let url = link?.url else { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url)
                return
            }
            responder = current.next
        }
    }
}
