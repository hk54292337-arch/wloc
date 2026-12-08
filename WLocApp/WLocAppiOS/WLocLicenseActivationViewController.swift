// Apple — 卡密激活页（新增文件）
// 本仓库项目自有代码按 MIT 许可证开源（见仓库根目录 LICENSE）；本文件作为本次
// 改动的项目代码，同样遵循 MIT。
//
// 未授权时全屏显示：先买卡密 → 输入卡密 → 调 WLocLicenseManager.activate(code:) →
// 成功保存 token 并进入主界面；失败直接显示服务端返回的 message。
// 没有有效 token 绝不进主界面（入口分流在 AppDelegate，不留后门）。
//
// 样式对齐（与本 App 其余界面同一套，见 WLocGlassView / WLocMapViewController）：
//   - 白底 + 磨砂玻璃卡片（WLocGlassView，圆角 24），与地图页浮动卡片同款。
//   - 系统字体，不引入自定义字体：标题 22 bold、正文 15、提示 13、按钮 16/17 semibold/bold。
//   - 颜色只用本 App 已有的：主按钮蓝 (0.06, 0.35, 0.95) 与“教程与证书”按钮同款；
//     “购卡点我”用橙 (0.85, 0.29, 0.04) 与“先安装 DNS”按钮同款，表示“先做这一步”；
//     报错用系统红，次要文字用深灰。
//   - 购买入口用应用内 SFSafariViewController 打开，不跳出 App；
//     按钮只写“购卡点我”，不在界面上显示购买链接地址。

import SafariServices
import SnapKit
import UIKit

final class WLocLicenseActivationViewController: UIViewController {
    /// 激活成功后由 AppDelegate 接管，切到主界面。
    var onActivated: (() -> Void)?

    private let manager = WLocLicenseManager.shared

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let card = WLocGlassView(cornerRadius: 24, fallbackStyle: .extraLight)
    private let iconImageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let checkingIndicator = UIActivityIndicatorView(style: .gray)
    private let checkingLabel = UILabel()
    private let purchaseButton = UIButton(type: .system)
    private let hintLabel = UILabel()
    private let codeField = UITextField()
    private let errorLabel = UILabel()
    private let successLabel = UILabel()
    private let activateButton = WLocGlassButton(title: "激活", style: .primary)

    private var isBusy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        buildContent()
    }

    // MARK: - 校验入口

    /// 启动时先校验本地 token：通过直接进主界面，不通过才显示激活表单。
    func startVerification() {
        setChecking(true)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let ok = await self.manager.verifyOnLaunch()
            if ok {
                self.onActivated?()
            } else {
                self.setChecking(false)
            }
        }
    }

    private func setChecking(_ checking: Bool) {
        checkingIndicator.isHidden = !checking
        checkingLabel.isHidden = !checking
        if checking {
            checkingIndicator.startAnimating()
        } else {
            checkingIndicator.stopAnimating()
        }
        card.isHidden = checking
    }

    // MARK: - 界面（白底 + 玻璃卡片，与地图页同款）

    private func buildContent() {
        view.addSubview(scrollView)
        scrollView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        contentStack.axis = .vertical
        contentStack.spacing = 16
        scrollView.addSubview(contentStack)
        contentStack.snp.makeConstraints { make in
            make.edges.equalTo(scrollView.contentLayoutGuide).inset(20)
            make.width.equalTo(scrollView.frameLayoutGuide).offset(-40)
        }

        let topSpacer = UIView()
        topSpacer.snp.makeConstraints { make in make.height.equalTo(48) }
        contentStack.addArrangedSubview(topSpacer)

        iconImageView.image = WLocExternalIcon.image(
            named: "key.fill", fallback: .symbol("⚿"), size: CGSize(width: 44, height: 44)
        ).withRenderingMode(.alwaysTemplate)
        iconImageView.tintColor = UIColor(red: 0.06, green: 0.35, blue: 0.95, alpha: 1)
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.backgroundColor = UIColor(red: 0.06, green: 0.35, blue: 0.95, alpha: 0.12)
        iconImageView.layer.cornerRadius = 42
        iconImageView.clipsToBounds = true
        iconImageView.snp.makeConstraints { make in make.width.height.equalTo(84) }
        let iconRow = UIStackView(arrangedSubviews: [iconImageView])
        iconRow.alignment = .center
        contentStack.addArrangedSubview(iconRow)

        titleLabel.text = "Apple 需要激活"
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = UIColor(red: 0.05, green: 0.08, blue: 0.13, alpha: 1)
        titleLabel.textAlignment = .center
        contentStack.addArrangedSubview(titleLabel)

        subtitleLabel.text = "先购买卡密，再输入卡密激活后使用。一台设备激活一次，换设备需要重新激活。"
        subtitleLabel.font = .systemFont(ofSize: 15)
        subtitleLabel.textColor = .darkGray
        subtitleLabel.numberOfLines = 0
        subtitleLabel.textAlignment = .center
        contentStack.addArrangedSubview(subtitleLabel)

        checkingLabel.text = "正在校验授权…"
        checkingLabel.font = .systemFont(ofSize: 15)
        checkingLabel.textColor = .darkGray
        checkingLabel.textAlignment = .center
        let checkingRow = UIStackView(arrangedSubviews: [checkingIndicator, checkingLabel])
        checkingRow.axis = .vertical
        checkingRow.spacing = 12
        checkingRow.alignment = .center
        contentStack.addArrangedSubview(checkingRow)

        // 卡片：购卡 + 输入卡密 + 激活，与地图页底部浮动卡片同款玻璃。
        let cardStack = UIStackView()
        cardStack.axis = .vertical
        cardStack.spacing = 14
        card.contentView.addSubview(cardStack)
        cardStack.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(16)
        }

        purchaseButton.setTitle("购卡点我", for: .normal)
        purchaseButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .bold)
        purchaseButton.backgroundColor = UIColor(red: 0.85, green: 0.29, blue: 0.04, alpha: 1)
        purchaseButton.tintColor = .white
        purchaseButton.layer.cornerRadius = 12
        purchaseButton.contentEdgeInsets = UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        purchaseButton.addTarget(self, action: #selector(openPurchase), for: .touchUpInside)
        cardStack.addArrangedSubview(purchaseButton)

        hintLabel.text = "第 1 步：点上面购买卡密　·　第 2 步：在下面输入卡密激活"
        hintLabel.font = .systemFont(ofSize: 13)
        hintLabel.textColor = .darkGray
        hintLabel.numberOfLines = 0
        hintLabel.textAlignment = .center
        cardStack.addArrangedSubview(hintLabel)

        codeField.placeholder = "请输入卡密"
        codeField.font = .systemFont(ofSize: 16)
        codeField.textColor = UIColor(red: 0.07, green: 0.1, blue: 0.16, alpha: 1)
        codeField.autocapitalizationType = .allCharacters
        codeField.autocorrectionType = .no
        codeField.returnKeyType = .go
        codeField.delegate = self
        codeField.backgroundColor = UIColor.white.withAlphaComponent(0.6)
        codeField.layer.cornerRadius = 14
        codeField.layer.borderWidth = 0.8
        codeField.layer.borderColor = UIColor(red: 0.06, green: 0.35, blue: 0.95, alpha: 0.35).cgColor
        codeField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 0))
        codeField.leftViewMode = .always
        codeField.snp.makeConstraints { make in make.height.equalTo(48) }
        cardStack.addArrangedSubview(codeField)

        successLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        successLabel.textColor = UIColor(red: 0.05, green: 0.55, blue: 0.25, alpha: 1)
        successLabel.numberOfLines = 0
        successLabel.textAlignment = .center
        successLabel.isHidden = true
        cardStack.addArrangedSubview(successLabel)

        errorLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        errorLabel.textColor = .systemRed
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.isHidden = true
        cardStack.addArrangedSubview(errorLabel)

        activateButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        activateButton.snp.makeConstraints { make in make.height.equalTo(48) }
        activateButton.addTarget(self, action: #selector(activateTapped), for: .touchUpInside)
        cardStack.addArrangedSubview(activateButton)

        contentStack.addArrangedSubview(card)

        let bottomSpacer = UIView()
        bottomSpacer.snp.makeConstraints { make in make.height.equalTo(32) }
        contentStack.addArrangedSubview(bottomSpacer)
    }

    // MARK: - 购卡 / 激活

    @objc private func openPurchase() {
        let safari = SFSafariViewController(url: WLocLicenseManager.purchaseURL)
        present(safari, animated: true)
    }

    @objc private func activateTapped() {
        Task { await activate() }
    }

    private func activate() async {
        let trimmed = codeField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, !isBusy else { return }
        isBusy = true
        errorLabel.isHidden = true
        successLabel.isHidden = true
        activateButton.setTitle("激活中…", for: .normal)
        activateButton.isEnabled = false
        purchaseButton.isEnabled = false
        codeField.isEnabled = false
        defer {
            isBusy = false
            activateButton.setTitle("激活", for: .normal)
            activateButton.isEnabled = true
            purchaseButton.isEnabled = true
            codeField.isEnabled = true
        }
        do {
            let result = try await manager.activate(code: trimmed)
            successLabel.text = "激活成功：\(result.plan ?? "已激活")"
            successLabel.isHidden = false
            // manager.isLicensed 已置 true，直接进主界面。
            onActivated?()
        } catch {
            errorLabel.text = error.localizedDescription
            errorLabel.isHidden = false
        }
    }
}

extension WLocLicenseActivationViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        Task { await activate() }
        return true
    }
}
