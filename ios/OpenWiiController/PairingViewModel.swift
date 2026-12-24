import Foundation
import Network
import SwiftUI

@MainActor
final class PairingViewModel: ObservableObject {
    @Published var hosts: [DiscoveredHost] = []
    @Published var isDiscovering: Bool = false
    @Published var lastError: String?
    @Published var selectedHost: DiscoveredHost?

    private let service = PairingService()

    init() {
        service.onHostsChanged = { [weak self] hosts in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.hosts = hosts
                if let selected = self.selectedHost,
                   let updated = hosts.first(where: { $0.id == selected.id }) {
                    self.selectedHost = updated
                }
            }
        }
        service.onError = { [weak self] error in
            Task { @MainActor [weak self] in
                self?.lastError = error.localizedDescription
            }
        }
    }

    func start() {
        service.startDiscovery()
        isDiscovering = true
        lastError = nil
    }

    func stop() {
        service.stopDiscovery()
        isDiscovering = false
    }

    func select(_ host: DiscoveredHost) {
        selectedHost = host
    }
}
