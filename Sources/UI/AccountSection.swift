import SwiftUI

/// Вход в AniNet в настройках.
struct AccountSection: View {

    @ObservedObject private var account = AniNetAccount.shared

    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var failure: String?

    private var canSignIn: Bool { !busy && email.contains("@") && !password.isEmpty }

    var body: some View {
        VStack(spacing: 10) {
            SectionLabel("Аккаунт AniNet")
            VStack(spacing: 0) {
                if let profile = account.profile { signedIn(profile) } else { form }
            }
            .card()

            Text(failure ?? account.problem ?? status)
                .font(.system(size: 11))
                .foregroundStyle(failure == nil && account.problem == nil ? Theme.textTertiary : Theme.accent)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private var status: String {
        if let sent = account.lastSent { return "Отправлено в AniNet: \(sent)" }
        return "Просмотренное и место в серии синхронизируются в обе стороны. Пароль не сохраняется."
    }

    private func signedIn(_ profile: AniNetAccount.Profile) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(account.refreshing
                     ? "Обновляю…"
                     : "Просмотрено \(account.completed.count) · В планах \(account.planned.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 0)
            Button { Task { await account.refresh(force: true) } } label: {
                Image(systemName: "arrow.clockwise").foregroundStyle(Theme.accent)
            }
            .disabled(account.refreshing)
            Button("Выйти") { account.signOut() }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .task { await account.refresh() }
    }

    @ViewBuilder
    private var form: some View {
        TextField("", text: $email, prompt: Text("Почта").foregroundColor(Theme.textTertiary))
            .textContentType(.username)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .modifier(FieldStyle())
        Divider().overlay(Theme.hairline)
        SecureField("", text: $password, prompt: Text("Пароль").foregroundColor(Theme.textTertiary))
            .textContentType(.password)
            .modifier(FieldStyle())
        Divider().overlay(Theme.hairline)
        Button(action: signIn) {
            Text(busy ? "Вхожу…" : "Войти")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(canSignIn ? Theme.accent : Theme.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSignIn)
    }

    private func signIn() {
        busy = true
        failure = nil
        Task {
            do {
                try await account.signIn(
                    email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                    password: password
                )
                email = ""
            } catch {
                failure = error.localizedDescription
            }
            password = ""
            busy = false
        }
    }
}

private struct FieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 14))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 15)
            .padding(.vertical, 15)
    }
}
