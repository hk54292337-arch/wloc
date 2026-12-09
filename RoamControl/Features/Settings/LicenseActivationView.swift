// Apple — 卡密激活页（新增文件）
// 基于 ios151/wloc-ios-source 修改，仍按 GNU Affero General Public License v3.0 (AGPL-3.0) 开源。
//
// 未授权时全屏显示：先买卡密 → 输入卡密 → 调 LicenseManager.activate(code:) →
// 成功保存 token 并进入主界面；失败直接显示服务端返回的 message。
// 没有有效 token 绝不进主界面（入口分流在 RoamControlApp.swift，不留后门）。
//
// 样式对齐本 App 其余界面（系统字体、.blue 主色、圆角卡片）：
//   - 标题 .title2.bold、正文 .subheadline、提示 .caption、按钮 .subheadline.semibold。
//   - 容器用圆角 24 的卡片，与本 App 设置页的分组观感一致。
//   - 购买入口用应用内 SFSafariViewController 打开，不跳出 App；
//     按钮只写“购卡点我”，不在界面上显示购买链接地址。

import SafariServices
import SwiftUI

/// 应用内 Safari 打开购买页（不跳出 App）。
struct LicenseSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct LicenseActivationView: View {
    @ObservedObject var manager: LicenseManager

    @State private var code = ""
    @State private var errorMessage: String?
    @State private var isBusy = false
    @State private var activatedPlan: String?
    @State private var showPurchase = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    Spacer(minLength: 48)

                    VStack(spacing: 12) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(.blue)
                            .frame(width: 84, height: 84)
                            .background(.blue.opacity(0.12), in: Circle())

                        Text("Apple 需要激活")
                            .font(.title2.weight(.bold))

                        Text("先购买卡密，再输入卡密激活后使用。一台设备激活一次，换设备需要重新激活。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 32)

                    VStack(spacing: 14) {
                        // 步骤 1：先付款
                        Button {
                            showPurchase = true
                        } label: {
                            Label("购卡点我", systemImage: "cart.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .foregroundStyle(.white)
                                .background(.blue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .disabled(isBusy)

                        Text("第 1 步：点上面购买卡密　·　第 2 步：在下面输入卡密激活")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        // 步骤 2：输入卡密激活
                        TextField("请输入卡密", text: $code)
                            .font(.subheadline)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(.blue.opacity(0.35), lineWidth: 0.8)
                            )
                            .disabled(isBusy)
                            .onSubmit { Task { await activate() } }

                        if let activatedPlan {
                            Text("激活成功：\(activatedPlan)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.green)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        }

                        Button {
                            Task { await activate() }
                        } label: {
                            Label(isBusy ? "激活中…" : "激活", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .foregroundStyle(.white)
                                .background(.blue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.horizontal, 20)

                    Spacer(minLength: 32)
                }
            }
        }
        .sheet(isPresented: $showPurchase) {
            LicenseSafariView(url: LicenseManager.PURCHASE_URL)
        }
    }

    private func activate() async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        isBusy = true
        errorMessage = nil
        activatedPlan = nil
        defer { isBusy = false }
        do {
            let result = try await manager.activate(code: trimmed)
            activatedPlan = result.plan ?? "已激活"
            // manager.isLicensed 已置 true，RoamControlApp 会自动切到主界面。
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    LicenseActivationView(manager: LicenseManager.shared)
}
