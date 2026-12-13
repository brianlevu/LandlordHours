import SwiftUI
import UIKit

// MARK: - Share to Dormer
//
// Takes shared plain text, writes ONE small pending-intake file to the App Group outbox
// (`IntakeOutbox`), and says it is waiting in the Inbox. It never reads or writes the Inbox, and
// never saves hours: the app drains the outbox through `CaptureIntake` on launch and on becoming
// active, and the item counts only after the user confirms it there.
final class ShareViewController: UIViewController {
    private let state = ShareState()
    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareConfirmationView(state: state) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        // iOS hosts a share extension in a full-height system sheet (a custom detent and
        // `.overFullScreen` were both ignored on iOS 27), so the whole view is painted with the
        // canvas token and the page is composed for that height (`ShareConfirmationView`).
        view.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(brandHex: BrandHex.darkCanvas) : UIColor(brandHex: BrandHex.canvas) }
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { @MainActor in
            let text = await ShareSend.sharedText(in: items)
            state.phase = ShareSend.send(text, now: Date())
        }
    }
}
