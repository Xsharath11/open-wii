import UIKit

enum HapticFeedback {
    private static let slice = UIImpactFeedbackGenerator(style: .medium)
    private static let bomb = UINotificationFeedbackGenerator()

    static func prepare() {
        slice.prepare()
        bomb.prepare()
    }

    static func playHit() {
        slice.impactOccurred(intensity: 0.85)
        slice.prepare()
    }

    static func playBomb() {
        bomb.notificationOccurred(.error)
        bomb.prepare()
    }
}