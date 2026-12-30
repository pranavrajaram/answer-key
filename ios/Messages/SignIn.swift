import SwiftUI

/// The code we emailed most recently. Messages closes the app when you leave to read
/// the email, so this is what lets it reopen where you left off.
@MainActor enum SentCode {
    private static let emailKey = "sentCodeEmail", dateKey = "sentCodeDate"

    /// Where the last code went, while it can still work. Codes last an hour.
    static var email: String? {
        guard let sent = UserDefaults.standard.object(forKey: dateKey) as? Date,
              (0..<3600).contains(Date.now.timeIntervalSince(sent)) else { return nil }
        return UserDefaults.standard.string(forKey: emailKey)
    }

    static func remember(_ email: String) {
        UserDefaults.standard.set(email, forKey: emailKey)
        UserDefaults.standard.set(Date.now, forKey: dateKey)
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: emailKey)
        UserDefaults.standard.removeObject(forKey: dateKey)
    }
}

/// Signs in with a code from the email, so nobody has to leave Messages for a browser.
struct SignIn: View {
    let drawer: Drawer

    @State private var email = SentCode.email ?? ""
    @State private var code = ""
    @State private var isEnteringCode = SentCode.email != nil
    @State private var isBusy = false

    var body: some View {
        Form {
            Section {
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(isEnteringCode)
                if isEnteringCode {
                    TextField("Code", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                    Button("Sign in", action: signIn).disabled(isBusy || code.isEmpty)
                } else {
                    Button("Email me a code", action: sendCode).disabled(isBusy || address.isEmpty)
                }
            } footer: {
                Text(isEnteringCode
                    ? "Use the newest code we sent to \(address). If you don't see it, check your spam folder. You can leave to get it and come back."
                    : "Use the email from your Answer Key account. New here? Sign in on the website first.")
            }
            Section {
                if isEnteringCode {
                    Button("Send a new code", action: sendCode)
                    Button("Use a different email") { SentCode.forget(); isEnteringCode = false; code = "" }
                } else {
                    Button("I already have a code") { isEnteringCode = true }.disabled(address.isEmpty)
                }
            }
            .disabled(isBusy)
        }
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var address: String { email.trimmingCharacters(in: .whitespaces).lowercased() }

    private func sendCode() {
        run {
            try await Backend.sendCode(to: address)
            SentCode.remember(address)
            isEnteringCode = true
            code = ""
        }
    }

    private func signIn() {
        run {
            try await Backend.signIn(email: address, code: code.trimmingCharacters(in: .whitespaces))
            SentCode.forget()
            if drawer.path.last == .signIn { drawer.path.removeLast() }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        isBusy = true
        Task {
            do { try await action() } catch { drawer.failure = error.localizedDescription }
            isBusy = false
        }
    }
}
