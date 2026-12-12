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
    private weak var host: UIViewController?

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let sheet = sheetPresentationController ?? parent?.sheetPresentationController {
            sheet.detents = [.custom { [weak self] context in
                min(context.maximumDetentValue, self?.host?.preferredContentSize.height ?? 320)
            }]
            sheet.prefersGrabberVisible = true
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareConfirmationView(state: state) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        // Content height, not full screen: the view is clear and the card sits at the bottom
        // (`ShareConfirmationView`); where the system gives a sheet controller, it gets a detent
        // sized to the card.
        view.backgroundColor = .clear
        host.view.backgroundColor = .clear
        host.sizingOptions = .preferredContentSize
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        self.host = host
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { @MainActor in
            let text = await ShareSend.sharedText(in: items)
            state.phase = ShareSend.send(text, now: Date())
        }
    }
}
