import SwiftUI
import SafariServices

// Shows an existing web page inside the app (FAQ, Contact Us) without rebuilding it
// natively — reused by both Settings rows that open wahj.link content (2026-12-27).
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
