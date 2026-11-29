#if os(iOS)
import SwiftUI
import TalklessCore
import UIKit

/// Base lista para la Keyboard Extension de Talkless en iOS.
/// Permite dictar e insertar texto en WhatsApp, Safari, Instagram o cualquier app con textDocumentProxy.
final class TalklessKeyboardViewController: UIInputViewController {
    override func viewDidLoad() {
        super.viewDidLoad()

        let hosting = UIHostingController(
            rootView: TalklessKeyboardView(
                onInsertText: { [weak self] text in
                    self?.textDocumentProxy.insertText(text)
                },
                onNextKeyboard: { [weak self] in
                    self?.advanceToNextInputMode()
                }
            )
        )
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hosting.view.heightAnchor.constraint(equalToConstant: 216)
        ])
        hosting.didMove(toParent: self)
    }
}

private struct TalklessKeyboardView: View {
    let onInsertText: (String) -> Void
    let onNextKeyboard: () -> Void

    private let storage = StorageService(appGroupIdentifier: AppInfo.appGroupIdentifier)

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button(action: onNextKeyboard) {
                    Image(systemName: "globe")
                        .font(.title3)
                }
                Spacer()
                Text("Talkless")
                    .font(.subheadline.bold())
                Spacer()
                Text("iOS")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)

            // Acceso rápido a la última transcripción compartida vía App Group
            if let latest = storage.loadHistory().first {
                Button {
                    onInsertText(latest.finalText)
                } label: {
                    Text("Pegar último: “\(latest.finalText)”")
                        .lineLimit(2)
                        .font(.footnote)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.blue.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .padding(.horizontal, 16)
            } else {
                Text("Dicta en Talkless o activa acceso completo para grabar desde el teclado.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 12)
    }
}
#endif
