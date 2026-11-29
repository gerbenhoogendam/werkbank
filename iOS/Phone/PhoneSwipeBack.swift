import SwiftUI
import UIKit

/// Terug door vanaf de linkerrand naar binnen te vegen, zoals overal in iOS. De app verbergt de navigatiebalk van
/// iOS (eigen koppen), en dan zet iOS dat vegen uit. Dit zet het weer aan: in een `NavigationStack` als achtergrond
/// van een scherm (`.background(PhSwipeBack())`); vegen kan zodra er iets is om naar terug te gaan.
struct PhSwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ controller: Probe, context: Context) {}

    final class Probe: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            enable()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            enable()
        }

        private func enable() {
            guard let navigation = navigationController, let pop = navigation.interactivePopGestureRecognizer else { return }
            pop.delegate = PhPopDelegate.for(navigation)
            pop.isEnabled = true
        }
    }
}

/// Laat het terugvegen beginnen als er een scherm is om naar terug te gaan.
@MainActor
final class PhPopDelegate: NSObject, UIGestureRecognizerDelegate {
    private static var delegates: [ObjectIdentifier: PhPopDelegate] = [:]

    static func `for`(_ navigation: UINavigationController) -> PhPopDelegate {
        let key = ObjectIdentifier(navigation)
        if let existing = delegates[key], existing.navigation === navigation { return existing }
        let delegate = PhPopDelegate(navigation: navigation)
        delegates[key] = delegate
        return delegate
    }

    private weak var navigation: UINavigationController?

    private init(navigation: UINavigationController) {
        self.navigation = navigation
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (navigation?.viewControllers.count ?? 0) > 1
    }
}
