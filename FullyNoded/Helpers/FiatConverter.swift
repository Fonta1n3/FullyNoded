//
//  FiatConverter.swift
//  BitSense
//
//  Created by Peter on 26/09/19.
//  Copyright © 2019 Fontaine. All rights reserved.
//

import Foundation

/// The BTC exchange rate: fetched over Tor from onion price sources (mempool.space's, or one of
/// Bisq's price nodes), saved with the time it was fetched and the source that answered, and
/// announced with `.fxRateChanged`. The user picks a preferred source; if it doesn't answer the
/// others are asked in turn.
///
/// Fetched once Tor connects (app launch, and each return from the background), when the user
/// refreshes the active wallet, and when the fiat currency changes.
class FiatConverter {
    static let sharedInstance = FiatConverter()

    // MARK: - Sources

    /// A price source with an onion service: third-party price servers are never reached through
    /// a Tor exit.
    struct Source {
        /// Saved in UserDefaults: never change one.
        let id: String
        let name: String
        /// Who runs it and where its prices come from.
        let detail: String
        let url: String
        /// The rate for a currency, and when the source priced it.
        let read: (Any, String) -> (rate: Double, time: Date?)?

        var host: String { URL(string: url)?.host ?? url }
        /// "abcdefgh…wxyz.onion", short enough for a label.
        var shortHost: String {
            let name = host.replacingOccurrences(of: ".onion", with: "")
            return name.count > 16 ? "\(name.prefix(8))…\(name.suffix(4)).onion" : host
        }
    }

    /// mempool.space's prices API: {"time": <seconds>, "USD": 59000, …}.
    private static func readMempool(_ json: Any, _ currency: String) -> (rate: Double, time: Date?)? {
        guard let dict = json as? [String: Any], let rate = RPCValue.double(dict[currency]) else { return nil }
        let time = RPCValue.double(dict["time"]).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        return (rate, time)
    }

    /// A Bisq price node's /getAllMarketPrices: {"data": [{"currencyCode": "USD", "price": 59000,
    /// "timestampSec": <milliseconds, despite the name>, …}, …]}. Fiat prices are per BTC.
    private static func readBisq(_ json: Any, _ currency: String) -> (rate: Double, time: Date?)? {
        let rows = (json as? [String: Any])?["data"] as? [[String: Any]] ?? []
        guard let row = rows.first(where: { $0["currencyCode"] as? String == currency }),
              let rate = RPCValue.double(row["price"]) else { return nil }
        let time = RPCValue.double(row["timestampSec"]).flatMap { stamp -> Date? in
            guard stamp > 0 else { return nil }
            return Date(timeIntervalSince1970: stamp > 100_000_000_000 ? stamp / 1000 : stamp)
        }
        // Bisq averages exchanges to fractions of a cent: whole units, like mempool.space's.
        return (rate.rounded(), time)
    }

    /// Bisq's price nodes are the ones the Bisq client ships with (PriceFeedNodeAddressProvider in
    /// bisq-network/bisq), each run by a Bisq contributor; checked December 2026.
    static let sources: [Source] = [
        Source(id: "mempool.space", name: "mempool.space",
               detail: "mempool.space's onion · average of major exchanges",
               url: "http://mempoolhqx4isw62xs7abwphsq7ldayuidyx2v2oethdhhj6mlo2r6ad.onion/api/v1/prices",
               read: readMempool),
        Source(id: "bisq-alexej996", name: "Bisq price node 1",
               detail: "Bisq price node run by @alexej996 · aggregate of exchanges",
               url: "http://ro7nv73awqs3ga2qtqeqawrjpbxwarsazznszvr6whv7tes5ehffopid.onion/getAllMarketPrices",
               read: readBisq),
        Source(id: "bisq-runbtc", name: "Bisq price node 2",
               detail: "Bisq price node run by @runbtc · aggregate of exchanges",
               url: "http://runbtcpn7gmbj5rgqeyfyvepqokrijem6rbw7o5wgqbguimuoxrmcdyd.onion/getAllMarketPrices",
               read: readBisq),
        Source(id: "bisq-suddenwhipvapor", name: "Bisq price node 3",
               detail: "Bisq price node run by @suddenwhipvapor · aggregate of exchanges",
               url: "http://bsqprcgpyw7z337btcbjxvvtmud4mr6k552piui4xq62qdeqej2cgryd.onion/getAllMarketPrices",
               read: readBisq)
    ]

    static func source(id: String?) -> Source? { sources.first { $0.id == id } }

    // MARK: - Saved state

    /// The rate, read by every screen that shows fiat amounts.
    static let rateKey = "fxRate"
    /// When `rateKey` was fetched (seconds since 1970).
    private static let updatedKey = "fxRateUpdated"
    /// The currency `rateKey` is in.
    private static let rateCurrencyKey = "fxRateCurrency"
    /// The source that answered with `rateKey`.
    private static let rateSourceKey = "fxRateSource"
    /// The source asked first.
    private static let preferredSourceKey = "fxPreferredSource"

    static var currency: String {
        UserDefaults.standard.string(forKey: "currency") ?? "USD"
    }

    static var savedRate: Double? {
        // Rounded: a Bisq rate saved before readBisq rounded has fractions of a cent.
        (UserDefaults.standard.object(forKey: rateKey) as? Double).flatMap { $0 > 0 ? $0.rounded() : nil }
    }

    static var lastUpdated: Date? {
        (UserDefaults.standard.object(forKey: updatedKey) as? Double).map { Date(timeIntervalSince1970: $0) }
    }

    /// The source the saved rate came from.
    static var rateSource: Source? { source(id: UserDefaults.standard.string(forKey: rateSourceKey)) }

    static var preferredSource: Source {
        get { source(id: UserDefaults.standard.string(forKey: preferredSourceKey)) ?? sources[0] }
        set { UserDefaults.standard.set(newValue.id, forKey: preferredSourceKey) }
    }

    /// The preferred source first, then the others in their listed order.
    static var orderedSources: [Source] {
        let preferred = preferredSource
        return [preferred] + sources.filter { $0.id != preferred.id }
    }

    /// Why the last fetch failed (every source), nil when it worked or none has run. In memory only.
    private(set) var lastError: String?
    /// Why the preferred source was passed over in the last fetch that worked, nil if it answered.
    private(set) var preferredFailure: String?
    /// A fetch is running.
    private(set) var isRefreshing = false

    /// Forgets the saved rate: it's in another currency, or from before the currency list changed.
    static func clearSavedRate() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: rateKey)
        defaults.removeObject(forKey: updatedKey)
        defaults.removeObject(forKey: rateCurrencyKey)
    }

    // MARK: - Lifecycle

    let torClient = TorClient.sharedInstance

    /// Tor's proxy settings, but not torClient.session itself: its delegate trusts only the
    /// node's pinned certificate and cancels every other TLS host. One long-lived session: creating and
    /// tearing down a proxied session per request crashed inside CFNetwork (freeing its proxy
    /// options) during wallet refreshes. Made on first use, after Tor set its proxy settings.
    /// Its own circuits, apart from the node's.
    private lazy var fxSession = URLSession(configuration: torClient.configuration(for: .exchangeRate))

    /// Completions waiting on the fetch that's running.
    private var waiting: [(Double?) -> Void] = []

    private init() {
        // Created at launch (AppDelegate), so the stored currency is fixed before anything reads it.
        Currencies.dropUnsupportedSelection()
        let defaults = UserDefaults.standard
        if let rateCurrency = defaults.string(forKey: Self.rateCurrencyKey), rateCurrency != Self.currency {
            Self.clearSavedRate()
        }
        // Each time Tor connects: at launch, and back from the background (Tor slept, the rate is stale).
        NotificationCenter.default.addObserver(forName: .torConnected, object: nil, queue: .main) { [weak self] _ in
            self?.refresh(maxAge: 60)
        }
    }

    // MARK: - Fetching

    /// Fetches the rate for the selected currency and saves it: the preferred source first, then
    /// the others until one answers. Posts `.fxRateChanged` when it starts and when it ends (also
    /// on failure, so a "last updated" label can say so). Skipped when the saved rate is younger
    /// than `maxAge` seconds (0: always fetch). Calls made while a fetch runs share its answer.
    /// `completion` gets the saved rate (nil on failure), on main.
    func refresh(maxAge: TimeInterval = 0, completion: ((Double?) -> Void)? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if maxAge > 0, let rate = Self.savedRate, let updated = Self.lastUpdated,
               Date().timeIntervalSince(updated) < maxAge {
                completion?(rate)
                return
            }
            if let completion = completion { self.waiting.append(completion) }
            guard !self.isRefreshing else { return }
            self.isRefreshing = true
            NotificationCenter.default.post(name: .fxRateChanged, object: nil)

            let currency = Self.currency
            let preferred = Self.preferredSource.id
            self.firstAnswer(from: Self.orderedSources, currency: currency, failures: []) { [weak self] answer, failures in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isRefreshing = false
                    guard currency == Self.currency, preferred == Self.preferredSource.id else {
                        // The currency or preferred source changed while fetching: fetch again,
                        // and answer everyone waiting with that.
                        self.refresh()
                        return
                    }
                    var rate: Double?
                    if let (source, fetched) = answer {
                        let defaults = UserDefaults.standard
                        defaults.set(fetched, forKey: Self.rateKey)
                        defaults.set(Date().timeIntervalSince1970, forKey: Self.updatedKey)
                        defaults.set(currency, forKey: Self.rateCurrencyKey)
                        defaults.set(source.id, forKey: Self.rateSourceKey)
                        self.lastError = nil
                        self.preferredFailure = source.id == preferred ? nil : failures.first
                        rate = fetched
                    } else {
                        self.lastError = failures.joined(separator: "\n")
                        failures.forEach { print("[fx] \($0)") }
                    }
                    let completions = self.waiting
                    self.waiting.removeAll()
                    completions.forEach { $0(rate) }
                    NotificationCenter.default.post(name: .fxRateChanged, object: nil)
                }
            }
        }
    }

    /// Asks each source in turn until one has a price for `currency`.
    private func firstAnswer(from sources: [Source], currency: String, failures: [String],
                             completion: @escaping ((Source, Double)?, [String]) -> Void) {
        guard let source = sources.first else {
            completion(nil, failures)
            return
        }
        fetchRate(from: source, currency: currency) { [weak self] result in
            switch result.outcome {
            case .success(let rate):
                completion((source, rate), failures)
            case .failure(let message):
                self?.firstAnswer(from: Array(sources.dropFirst()), currency: currency,
                                  failures: failures + ["\(source.name): \(message)"], completion: completion)
            }
        }
    }

    /// The rate, without saving it. Kept for callers that only need a number.
    func getFxRate(currency: String, completion: @escaping ((Double?)) -> Void) {
        firstAnswer(from: Self.orderedSources, currency: currency, failures: []) { answer, _ in
            completion(answer?.1)
        }
    }

    // MARK: - Connectivity check

    /// One fetch, with everything learned along the way, for the connectivity check.
    struct CheckResult {
        enum Outcome {
            case success(Double)
            case failure(String)
        }
        let outcome: Outcome
        /// Tor was connected (or connected within the wait).
        var torConnected = false
        var httpStatus: Int?
        /// Time from sending the request to its answer.
        var latency: TimeInterval?
        /// When the source priced it.
        var priceTime: Date?
    }

    /// Asks `source` for `currency`'s rate over Tor, saving nothing.
    func check(_ source: Source, currency: String = FiatConverter.currency, completion: @escaping (CheckResult) -> Void) {
        fetchRate(from: source, currency: currency) { result in
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func fetchRate(from source: Source, currency: String, completion: @escaping (CheckResult) -> Void) {
        whenTorConnected { [weak self] connected in
            guard let self = self else { return }
            guard connected else {
                completion(CheckResult(outcome: .failure("Tor isn't connected")))
                return
            }
            guard let url = URL(string: source.url) else {
                completion(CheckResult(outcome: .failure("bad URL"), torConnected: true))
                return
            }
            // Short enough to fail rather than hang; onion circuits are slow to build.
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            let started = Date()
            self.fxSession.dataTask(with: request) { data, response, error in
                let latency = Date().timeIntervalSince(started)
                let status = (response as? HTTPURLResponse)?.statusCode
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
                let answer = json.flatMap { source.read($0, currency) }
                let outcome: CheckResult.Outcome
                if let error = error {
                    outcome = .failure(error.localizedDescription)
                } else if status != 200 {
                    outcome = .failure("answered HTTP \(status.map(String.init) ?? "?")")
                } else if json == nil {
                    outcome = .failure("didn't answer with prices")
                } else if let answer = answer, answer.rate > 0 {
                    // A zero or negative "rate" is a broken answer, not a price.
                    outcome = .success(answer.rate)
                } else {
                    outcome = .failure("has no \(currency) price")
                }
                completion(CheckResult(outcome: outcome, torConnected: true, httpStatus: status,
                                       latency: latency, priceTime: answer?.time))
            }.resume()
        }
    }

    /// Waits (up to 2 minutes) for Tor to finish starting: asked too early (e.g. when the wallet
    /// screen opens on a Nostr Connect node), the request would just fail. The observer is added
    /// before the state is read, on main where Tor reports it, so a connection made in between
    /// isn't missed (it used to wait out the whole 2 minutes).
    private func whenTorConnected(_ then: @escaping (Bool) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            var token: NSObjectProtocol?
            var finished = false
            let finish: (Bool) -> Void = { connected in
                guard !finished else { return }
                finished = true
                if let token = token { NotificationCenter.default.removeObserver(token) }
                then(connected)
            }
            token = NotificationCenter.default.addObserver(forName: .torConnected, object: nil, queue: .main) { _ in finish(true) }
            switch self.torClient.state {
            case .connected:
                finish(true)
            case .started:
                DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
                    finish(self?.torClient.state == .connected)
                }
            default:
                finish(false)
            }
        }
    }
}
