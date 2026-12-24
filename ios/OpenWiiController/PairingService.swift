import Foundation
import Network

struct DiscoveredHost: Identifiable, Hashable {
    let id: String
    let name: String
    let domain: String
    let pin: String
    let playerCount: Int
    let playerCapacity: Int
    let endpoint: NWEndpoint

    var displayName: String { name }
}

final class PairingService {
    static let serviceType: String = "_wiimote-host._udp"

    private var browser: NWBrowser?

    var onHostsChanged: (([DiscoveredHost]) -> Void)?
    var onError: ((Error) -> Void)?

    func startDiscovery() {
        guard browser == nil else { return }
        let params = NWParameters()
        params.includePeerToPeer = false
        // Plain .bonjour never delivers TXT metadata; PIN/players need .bonjourWithTXTRecord.
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil),
            using: params
        )
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.processResults(results)
        }
        browser.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed(let error):
                self?.onError?(error)
            default:
                break
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stopDiscovery() {
        browser?.cancel()
        browser = nil
    }

    private func processResults(_ results: Set<NWBrowser.Result>) {
        var hosts: [DiscoveredHost] = []
        for result in results {
            guard case let .service(name, _, domain, _) = result.endpoint else { continue }
            let txt = extractTxt(result.metadata)
            let pin = txt["pin"] ?? ""
            let playersStr = txt["players"] ?? "0/4"
            let parts = playersStr.split(separator: "/").compactMap { Int($0) }
            let count = parts.first ?? 0
            let capacity = parts.count > 1 ? parts[1] : 4
            let host = DiscoveredHost(
                id: "\(name).\(domain)",
                name: name,
                domain: domain,
                pin: pin,
                playerCount: count,
                playerCapacity: capacity,
                endpoint: result.endpoint
            )
            hosts.append(host)
        }
        hosts.sort { $0.name < $1.name }
        onHostsChanged?(hosts)
    }

    private func extractTxt(_ metadata: NWBrowser.Result.Metadata) -> [String: String] {
        guard case let .bonjour(record) = metadata else { return [:] }
        return record.dictionary
    }
}
