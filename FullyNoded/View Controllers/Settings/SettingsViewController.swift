//
//  SettingsViewController.swift
//  BitSense
//
//  Created by Peter on 08/10/18.
//  Copyright © 2018 Fontaine. All rights reserved.
//

import UIKit
import Foundation

/// Settings home, built in code: the Settings tab's root.
class SettingsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private enum Row {
        case nodes, wallets, security, esplora, fxRate, currency, appIcon
    }

    private let sections: [(title: String, rows: [Row])] = [
        ("> NODES", [.nodes]),
        ("> WALLETS", [.wallets]),
        ("> SECURITY", [.security]),
        ("> SERVERS", [.esplora, .fxRate]),
        ("> DISPLAY", [.currency, .appIcon])
    ]

    private let tableView = UITableView(frame: .zero, style: .grouped)
    private var nodeCount = 0
    private var activeNodeLabel: String?
    private var walletCount = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        // navigationItem only: `title` would also put "Settings" under the tab bar icon.
        navigationItem.title = "Settings"

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.delegate = self
        tableView.dataSource = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.sectionFooterHeight = 0
        tableView.register(ThemedRowCell.self, forCellReuseIdentifier: ThemedRowCell.reuseId)
        tableView.tableFooterView = versionFooter()
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // Cypherpunk look (WalletTheme in ActiveWalletViewController.swift).
        WalletTheme.apply(to: self, tint: .settings)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadNodeSummary()
        loadWalletCount()
    }

    /// How many wallets Fully Noded has saved, for the Saved Wallets row.
    private func loadWalletCount() {
        CoreDataService.retrieveEntity(entityName: .wallets) { [weak self] wallets in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.walletCount = wallets?.count ?? 0
                self.tableView.reloadData()
            }
        }
    }

    /// Node count and the active node's label, for the Node Manager row.
    private func loadNodeSummary() {
        CoreDataService.retrieveEntity(entityName: .newNodes) { [weak self] nodes in
            let structs = (nodes ?? []).map { NodeStruct(dictionary: $0) }.filter { $0.id != nil }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.nodeCount = structs.count
                self.activeNodeLabel = structs.first(where: { $0.isActive })?.label
                self.tableView.reloadData()
            }
        }
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "FULLY NODED v\(version) (\(build))"
    }

    private func versionFooter() -> UIView {
        let label = UILabel()
        label.text = Self.versionText
        label.font = WalletTheme.mono(11)
        label.textColor = WalletTheme.dim
        label.textAlignment = .center
        label.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 56)
        label.autoresizingMask = [.flexibleWidth]
        return label
    }

    // MARK: - Table

    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ThemedRowCell.reuseId, for: indexPath) as! ThemedRowCell

        switch sections[indexPath.section].rows[indexPath.row] {
        case .nodes:
            let subtitle: String
            if nodeCount == 0 {
                subtitle = "No nodes yet, tap to add one"
            } else if let active = activeNodeLabel, !active.isEmpty {
                subtitle = "Active: \(active) · \(nodeCount) node\(nodeCount == 1 ? "" : "s")"
            } else {
                subtitle = "\(nodeCount) node\(nodeCount == 1 ? "" : "s"), none active"
            }
            cell.configure(icon: "server.rack", title: "Node Manager", subtitle: subtitle)

        case .wallets:
            let subtitle = walletCount == 0
                ? "Wallets you create or import appear here"
                : "\(walletCount) wallet\(walletCount == 1 ? "" : "s") · descriptors and nodeless spending"
            cell.configure(icon: "square.stack", title: "Saved Wallets", subtitle: subtitle)

        case .security:
            let locked = AppAuthentication.hasAppPassword
            cell.configure(icon: "lock.shield",
                           title: "Security Center",
                           subtitle: locked ? "App lock on" : "No app lock set",
                           value: locked ? nil : "!",
                           valueIsWarning: !locked)

        case .esplora:
            let network = WalletLogic.shared.bdkNetwork() ?? .bitcoin
            let isCustom = EsploraAPI.customBase(network: network) != nil
            cell.configure(icon: "point.3.connected.trianglepath.dotted",
                           title: "Esplora",
                           subtitle: isCustom ? "Your onion · \(EsploraSettingsViewController.name(network))"
                                              : "mempool.space onion · \(EsploraSettingsViewController.name(network))")

        case .fxRate:
            let converter = FiatConverter.sharedInstance
            var subtitle = (FiatConverter.savedRate.map { $0.exchangeRate + " · " } ?? "")
                + (FiatConverter.rateSource ?? FiatConverter.preferredSource).name
            if let updated = FiatConverter.lastUpdated, FiatConverter.savedRate != nil {
                subtitle += " · updated " + ActiveWalletViewController.relativeTime(updated)
            }
            let failed = converter.lastError != nil && !converter.isRefreshing
            cell.configure(icon: "arrow.left.arrow.right.circle",
                           title: "Exchange rate",
                           subtitle: failed ? subtitle + " · last update failed" : subtitle,
                           value: failed ? "!" : nil,
                           valueIsWarning: failed)

        case .currency:
            let currency = UserDefaults.standard.object(forKey: "currency") as? String ?? "USD"
            let symbol = Currencies.currenciesWithCircle.compactMap { $0[currency] }.first ?? "dollarsign.circle"
            cell.configure(icon: symbol, title: "Fiat currency", subtitle: "Balances and amounts", value: currency)

        case .appIcon:
            cell.configure(icon: "app.badge", title: "App icon", subtitle: "Home screen icon")
        }

        return cell
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let header = UIView()
        let caption = WalletTheme.caption(sections[section].title, tint: .settings)
        caption.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(caption)
        NSLayoutConstraint.activate([
            caption.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 2),
            caption.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -6)
        ])
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 0 ? 36 : 44
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        impact()

        switch sections[indexPath.section].rows[indexPath.row] {
        case .nodes:
            navigationController?.pushViewController(NodesViewController(), animated: true)
        case .wallets:
            navigationController?.pushViewController(NodelessWalletsTableViewController(style: .plain), animated: true)
        case .security:
            navigationController?.pushViewController(SecurityCenterViewController(), animated: true)
        case .esplora:
            navigationController?.pushViewController(EsploraSettingsViewController(), animated: true)
        case .fxRate:
            navigationController?.pushViewController(FxRateSettingsViewController(), animated: true)
        case .currency:
            navigationController?.pushViewController(CurrenciesTableViewController(style: .plain), animated: true)
        case .appIcon:
            navigationController?.pushViewController(AppIconSelectorTableViewController(style: .plain), animated: true)
        }
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        WalletTheme.styleCell(cell, in: tableView, tint: .settings)
    }
}

// MARK: - Esplora

/// Settings ▸ Esplora: the onion service nodeless features use on the active network,
/// mempool.space's or the user's own.
final class EsploraSettingsViewController: UIViewController, UITextFieldDelegate {

    private let network = WalletLogic.shared.bdkNetwork() ?? .bitcoin
    private let field = UITextField()
    private let status = UILabel()
    private let saveButton = UIButton(type: .system)
    private let resetButton = UIButton(type: .system)

    static func name(_ network: WalletLogic.BDKNetwork) -> String {
        switch network {
        case .bitcoin: return "mainnet"
        case .testnet: return "testnet"
        case .testnet4: return "testnet4"
        case .signet: return "signet"
        case .regtest: return "regtest"
        default: return "\(network)"
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "Esplora"

        field.text = EsploraAPI.customBase(network: network)
        field.placeholder = EsploraAPI.defaultBase(network: network) ?? "http://<onion>/api"
        field.font = WalletTheme.mono(13)
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.keyboardType = .URL
        field.returnKeyType = .done
        field.clearButtonMode = .whileEditing
        field.delegate = self
        field.accessibilityLabel = "Esplora onion URL"
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true

        status.font = WalletTheme.mono(12)
        status.numberOfLines = 0
        showCurrent()

        saveButton.configuration = WalletTheme.buttonConfiguration(title: "Test and save", systemImage: "checkmark", filled: true, tint: .settings)
        saveButton.addTarget(self, action: #selector(saveAction), for: .touchUpInside)
        resetButton.configuration = WalletTheme.buttonConfiguration(title: "Use mempool.space", systemImage: "arrow.uturn.backward", filled: false, tint: .settings)
        resetButton.addTarget(self, action: #selector(resetAction), for: .touchUpInside)
        resetButton.isHidden = EsploraAPI.defaultBase(network: network) == nil

        let card = WalletTheme.cardView([
            Self.label("Your Esplora onion for \(Self.name(network)), e.g. a mempool or electrs/esplora server you run."
                       + (EsploraAPI.defaultBase(network: network) == nil ? "" : " Leave it empty for mempool.space's onion."),
                       size: 12, color: WalletTheme.dim),
            field,
            status,
            saveButton,
            resetButton
        ], tint: .settings)

        let note = Self.label("Only onion services: third-party servers are never reached through a Tor exit. Address lookups, transaction outputs and broadcasts for nodeless wallets, sweeps and the verifier's \"Ask Esplora\" go here.", size: 11, color: WalletTheme.dim)

        let stack = UIStackView(arrangedSubviews: [WalletTheme.caption("> SERVER · \(Self.name(network).uppercased())", tint: .settings), card, note])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16)
        ])

        WalletTheme.apply(to: self, tint: .settings)
    }

    private static func label(_ text: String, size: CGFloat, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = WalletTheme.mono(size)
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    private func showCurrent() {
        if let custom = EsploraAPI.customBase(network: network) {
            status.text = "Using your onion: \(custom)"
        } else if EsploraAPI.defaultBase(network: network) != nil {
            status.text = "Using mempool.space's onion."
        } else {
            status.text = "No Esplora server for \(Self.name(network)): nodeless features are off until you add one."
        }
        status.textColor = WalletTheme.dim
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        saveAction()
        return true
    }

    /// Saves the onion only once it answers like an Esplora API (its tip height), over Tor.
    @objc private func saveAction() {
        field.resignFirstResponder()
        let text = field.text ?? ""
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { resetAction(); return }
        guard let base = EsploraAPI.normalizedBase(text) else {
            status.text = "That isn't an onion service URL, e.g. http://<56 characters>.onion/api"
            status.textColor = WalletTheme.danger
            return
        }
        impact()
        saveButton.isEnabled = false
        status.text = "Asking \(base) for its chain tip over Tor…"
        status.textColor = WalletTheme.dim
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.saveButton.isEnabled = true }
            do {
                let height = try await EsploraAPI.tipHeight(base: base)
                EsploraAPI.setCustomBase(base, network: self.network)
                self.field.text = base
                self.status.text = "Saved. It answered at block \(height)."
                self.status.textColor = WalletTheme.Tint.settings.accent
            } catch {
                self.status.text = "Not saved: \(EsploraAPI.message(error))"
                self.status.textColor = WalletTheme.danger
            }
        }
    }

    @objc private func resetAction() {
        impact()
        EsploraAPI.setCustomBase(nil, network: network)
        field.text = nil
        showCurrent()
    }
}

// MARK: - Exchange rate

/// Settings ▸ Exchange rate: the current rate, where and when it came from, a connectivity check
/// of every price source, and the choice of preferred source (the others are asked if it fails).
final class FxRateSettingsViewController: UIViewController {
    override var hidesBottomBarWhenPushed: Bool { get { true } set {} }

    private let rateLabel = UILabel()
    private let rateDetail = UILabel()
    private let refreshButton = UIButton(type: .system)

    private let checkButton = UIButton(type: .system)
    private let checkResults = UIStackView()

    /// One per source, in `FiatConverter.sources` order.
    private var sourceButtons: [UIButton] = []

    private var timer: Timer?
    /// Bumped by each check, so a slow answer from an earlier one is dropped.
    private var checkGeneration = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "Exchange rate"

        // Rate
        rateLabel.font = WalletTheme.mono(22, weight: .bold)
        rateLabel.textColor = WalletTheme.Tint.settings.text
        rateLabel.adjustsFontSizeToFitWidth = true
        rateDetail.font = WalletTheme.mono(12)
        rateDetail.numberOfLines = 0
        refreshButton.configuration = WalletTheme.buttonConfiguration(title: "Refresh now", systemImage: "arrow.clockwise", filled: true, tint: .settings)
        refreshButton.addTarget(self, action: #selector(refreshAction), for: .touchUpInside)
        let rateCard = WalletTheme.cardView([rateLabel, rateDetail, refreshButton], tint: .settings)

        // Connectivity
        checkButton.configuration = WalletTheme.buttonConfiguration(title: "Run connectivity check", systemImage: "antenna.radiowaves.left.and.right", filled: false, tint: .settings)
        checkButton.addTarget(self, action: #selector(checkAction), for: .touchUpInside)
        checkResults.axis = .vertical
        checkResults.spacing = 8
        let checkIntro = Self.label("Asks every source for the \(FiatConverter.currency) price over Tor, and shows how long each took.", size: 12, color: WalletTheme.dim)
        let checkCard = WalletTheme.cardView([checkIntro, checkResults, checkButton], tint: .settings)

        // Sources
        for (index, _) in FiatConverter.sources.enumerated() {
            let button = UIButton(type: .system)
            button.contentHorizontalAlignment = .leading
            button.tag = index
            button.addTarget(self, action: #selector(sourceAction(_:)), for: .touchUpInside)
            sourceButtons.append(button)
        }
        let sourceIntro = Self.label("Asked first. If it doesn't answer, the others are asked in turn.", size: 12, color: WalletTheme.dim)
        let sourceCard = WalletTheme.cardView([sourceIntro] + sourceButtons, tint: .settings)

        let note = Self.label("Only onion services: price servers are never reached through a Tor exit. The rate is fetched when Tor connects (at launch and when the app returns to the foreground), when you refresh the wallet, and when you change the fiat currency.", size: 11, color: WalletTheme.dim)

        let stack = UIStackView(arrangedSubviews: [
            WalletTheme.caption("> RATE · \(FiatConverter.currency)", tint: .settings), rateCard,
            WalletTheme.caption("> CONNECTIVITY", tint: .settings), checkCard,
            WalletTheme.caption("> PREFERRED SOURCE", tint: .settings), sourceCard,
            note
        ])
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(20, after: rateCard)
        stack.setCustomSpacing(20, after: checkCard)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16)
        ])

        WalletTheme.apply(to: self, tint: .settings)
        NotificationCenter.default.addObserver(self, selector: #selector(showRate), name: .fxRateChanged, object: nil)
        showRate()
        showSources()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.showRate() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    private static func label(_ text: String, size: CGFloat, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = WalletTheme.mono(size)
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    // MARK: Rate

    @objc private func showRate() {
        let converter = FiatConverter.sharedInstance
        rateLabel.text = FiatConverter.savedRate?.exchangeRate ?? "no rate yet"
        var lines: [String] = []
        if let source = FiatConverter.rateSource, FiatConverter.savedRate != nil {
            lines.append("From \(source.name)")
        }
        if let updated = FiatConverter.lastUpdated, FiatConverter.savedRate != nil {
            let time = DateFormatter.localizedString(from: updated, dateStyle: .none, timeStyle: .short)
            lines.append("Updated \(ActiveWalletViewController.relativeTime(updated)) (\(time))")
        }
        var color = WalletTheme.dim
        if converter.isRefreshing {
            lines.append("Updating…")
        } else if let error = converter.lastError {
            lines.append("Last update failed, no source answered:\n\(error)")
            color = WalletTheme.danger
        } else if let skipped = converter.preferredFailure {
            lines.append("Your preferred source didn't answer: \(skipped)")
            color = WalletTheme.pending
        }
        rateDetail.text = lines.isEmpty ? " " : lines.joined(separator: "\n")
        rateDetail.textColor = color
        refreshButton.isEnabled = !converter.isRefreshing
    }

    @objc private func refreshAction() {
        impact()
        FiatConverter.sharedInstance.refresh()
    }

    // MARK: Connectivity check

    private enum Mark {
        case ok, failed, waiting
        var symbol: String {
            switch self {
            case .ok: return "checkmark.circle.fill"
            case .failed: return "xmark.octagon.fill"
            case .waiting: return "ellipsis.circle"
            }
        }
        var color: UIColor {
            switch self {
            case .ok: return WalletTheme.Tint.settings.accent
            case .failed: return WalletTheme.danger
            case .waiting: return WalletTheme.dim
            }
        }
    }

    private func resultRow(_ mark: Mark, _ title: String, _ detail: String) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: mark.symbol))
        icon.tintColor = mark.color
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let text = Self.label("", size: 12, color: WalletTheme.Tint.settings.text)
        let attributed = NSMutableAttributedString(string: title, attributes: [.font: WalletTheme.mono(12, weight: .semibold)])
        attributed.append(NSAttributedString(string: "\n" + detail, attributes: [.font: WalletTheme.mono(11), .foregroundColor: WalletTheme.dim]))
        text.attributedText = attributed
        let row = UIStackView(arrangedSubviews: [icon, text])
        row.spacing = 8
        row.alignment = .firstBaseline
        return row
    }

    @objc private func checkAction() {
        impact()
        checkGeneration += 1
        let generation = checkGeneration
        checkButton.isEnabled = false
        checkResults.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let torText: String
        let torMark: Mark
        switch TorClient.sharedInstance.state {
        case .connected: torText = "connected"; torMark = .ok
        case .started: torText = "still connecting (the check waits for it)"; torMark = .waiting
        case .stopped: torText = "asleep (app was in the background)"; torMark = .failed
        case .none: torText = "not started"; torMark = .failed
        }
        var torRow = resultRow(torMark, "Tor", torText)
        checkResults.addArrangedSubview(torRow)

        // Every source at once, the preferred one listed first.
        let sources = FiatConverter.orderedSources
        var rows: [UIView] = sources.map { resultRow(.waiting, $0.name, "asking for the \(FiatConverter.currency) price…") }
        rows.forEach { checkResults.addArrangedSubview($0) }

        var remaining = sources.count
        for (index, source) in sources.enumerated() {
            FiatConverter.sharedInstance.check(source) { [weak self] result in
                guard let self = self, generation == self.checkGeneration else { return }
                if result.torConnected, torMark != .ok, torRow.superview != nil {
                    torRow = self.replace(torRow, with: self.resultRow(.ok, "Tor", "connected"))
                }
                rows[index] = self.replace(rows[index], with: self.resultView(for: result, source: source))
                remaining -= 1
                if remaining == 0 { self.checkButton.isEnabled = true }
            }
        }
    }

    private func replace(_ old: UIView, with new: UIView) -> UIView {
        guard let position = checkResults.arrangedSubviews.firstIndex(of: old) else { return old }
        old.removeFromSuperview()
        checkResults.insertArrangedSubview(new, at: position)
        return new
    }

    private func resultView(for result: FiatConverter.CheckResult, source: FiatConverter.Source) -> UIView {
        var details: [String] = []
        let mark: Mark
        switch result.outcome {
        case .success(let rate):
            mark = .ok
            let symbol = Currencies.symbols[FiatConverter.currency] ?? ""
            details.append("\(symbol)\(rate.withCommas) / btc")
        case .failure(let message):
            mark = .failed
            details.append(message)
        }
        var timing: [String] = []
        if let status = result.httpStatus { timing.append("HTTP \(status)") }
        if let latency = result.latency { timing.append(String(format: "%.1f s", latency)) }
        if let priceTime = result.priceTime { timing.append("priced \(ActiveWalletViewController.relativeTime(priceTime))") }
        if !timing.isEmpty { details.append(timing.joined(separator: " · ")) }
        details.append(source.shortHost)
        return resultRow(mark, source.name, details.joined(separator: "\n"))
    }

    // MARK: Preferred source

    private func showSources() {
        let preferred = FiatConverter.preferredSource.id
        for (index, source) in FiatConverter.sources.enumerated() {
            let selected = source.id == preferred
            var config = UIButton.Configuration.plain()
            config.title = source.name
            config.subtitle = source.detail
            config.image = UIImage(systemName: selected ? "largecircle.fill.circle" : "circle")
            config.imagePadding = 10
            config.titleAlignment = .leading
            config.baseForegroundColor = selected ? WalletTheme.Tint.settings.accent : WalletTheme.Tint.settings.text
            config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = WalletTheme.mono(14, weight: selected ? .bold : .regular)
                return attributes
            }
            config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = WalletTheme.mono(11)
                attributes.foregroundColor = WalletTheme.dim
                return attributes
            }
            sourceButtons[index].configuration = config
            sourceButtons[index].accessibilityTraits = selected ? [.button, .selected] : .button
        }
    }

    @objc private func sourceAction(_ sender: UIButton) {
        let source = FiatConverter.sources[sender.tag]
        guard source.id != FiatConverter.preferredSource.id else { return }
        impact()
        FiatConverter.preferredSource = source
        showSources()
        FiatConverter.sharedInstance.refresh()
    }
}

// MARK: - Row cell

/// Settings-style row: bordered icon tile, title, subtitle, optional value / badge,
/// and a chevron or an action button. Used by Settings, the Node Manager and Signers.
final class ThemedRowCell: UITableViewCell {
    static let reuseId = "ThemedRowCell"

    private let iconTile = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let valueLabel = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    /// Optional trailing action (hidden unless `configure` gets one).
    let actionButton = UIButton(type: .system)

    private var tint: WalletTheme.Tint = .settings

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        iconTile.layer.borderWidth = 1
        iconTile.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconTile.addSubview(iconView)

        titleLabel.font = WalletTheme.mono(15, weight: .semibold)
        titleLabel.numberOfLines = 1
        subtitleLabel.font = WalletTheme.mono(11)
        subtitleLabel.numberOfLines = 2
        valueLabel.font = WalletTheme.mono(13, weight: .bold)
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        chevron.setContentHuggingPriority(.required, for: .horizontal)

        actionButton.translatesAutoresizingMaskIntoConstraints = false
        actionButton.isHidden = true

        let texts = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        texts.axis = .vertical
        texts.spacing = 3

        let row = UIStackView(arrangedSubviews: [iconTile, texts, valueLabel, actionButton, chevron])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)

        let bottom = row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14)
        bottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            bottom,
            iconTile.widthAnchor.constraint(equalToConstant: 36),
            iconTile.heightAnchor.constraint(equalToConstant: 36),
            iconView.centerXAnchor.constraint(equalTo: iconTile.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconTile.centerYAnchor),
            actionButton.widthAnchor.constraint(equalToConstant: 36),
            actionButton.heightAnchor.constraint(equalToConstant: 36)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        actionButton.removeTarget(nil, action: nil, for: .allEvents)
    }

    /// - value: short trailing text (e.g. "USD", "ACTIVE"); `valueIsWarning` shows it in red.
    /// - dimmed: inactive look (dim title and icon).
    /// - action: trailing icon button instead of the chevron.
    /// - trailingSymbol: replaces the chevron (nil hides it), in the accent when `trailingHighlighted`.
    func configure(icon: String,
                   title: String,
                   subtitle: String?,
                   value: String? = nil,
                   valueIsWarning: Bool = false,
                   dimmed: Bool = false,
                   tint: WalletTheme.Tint = .settings,
                   action: (symbol: String, target: Any, selector: Selector, tag: Int)? = nil,
                   trailingSymbol: String? = "chevron.right",
                   trailingHighlighted: Bool = false) {
        self.tint = tint
        let accent = dimmed ? tint.dim : tint.accent

        iconView.image = UIImage(systemName: icon)
        iconView.tintColor = accent
        iconTile.layer.borderColor = (dimmed ? tint.dim.withAlphaComponent(0.4) : tint.line).cgColor
        iconTile.backgroundColor = .clear

        titleLabel.text = title
        titleLabel.textColor = dimmed ? tint.dim : tint.text
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = (subtitle ?? "").isEmpty
        subtitleLabel.textColor = tint.dim

        valueLabel.text = value
        valueLabel.isHidden = (value ?? "").isEmpty
        valueLabel.textColor = valueIsWarning ? WalletTheme.danger : tint.accent

        if let action = action {
            actionButton.isHidden = false
            chevron.isHidden = true
            actionButton.tag = action.tag
            actionButton.setImage(UIImage(systemName: action.symbol,
                                          withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)),
                                  for: .normal)
            actionButton.tintColor = tint.accent
            actionButton.addTarget(action.target, action: action.selector, for: .touchUpInside)
        } else {
            actionButton.isHidden = true
            chevron.isHidden = trailingSymbol == nil
            chevron.image = trailingSymbol.flatMap { UIImage(systemName: $0) }
            chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: trailingSymbol == "chevron.right" ? 12 : 18,
                                                                              weight: .semibold)
            chevron.tintColor = trailingHighlighted ? tint.accent : tint.dim
        }
    }
}
