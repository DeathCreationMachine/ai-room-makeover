import AuthenticationServices
import SwiftUI
import UIKit

/// Style preview: flat material swatches + line icon. Labelled a
/// preview — these are not sample transformations.
struct StyleCard: View {
    let style: DesignStyle
    var selected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(style.swatches.enumerated()), id: \.offset) { _, color in
                    color.frame(maxWidth: .infinity)
                }
            }
            .frame(height: 64)
            .overlay(alignment: .bottomLeading) {
                Image(systemName: style.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .padding(8)
                    .background(Theme.surface.opacity(0.9))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(10)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(style.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(style.summary)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .stroke(selected ? Theme.accent : Theme.line,
                        lineWidth: selected ? 2 : 1)
        )
    }
}

/// Single-select option rows rendered as a quiet segmented list.
struct OptionPicker: View {
    let title: String
    let options: [String]
    @Binding var selection: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
            FlowLayout(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    Button {
                        selection = option
                    } label: {
                        Text(option)
                            .font(.system(size: 13.5, weight: selection == option ? .semibold : .regular))
                            .foregroundStyle(selection == option ? Color.white : Theme.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(selection == option ? Theme.accent : Theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(Theme.line, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Minimal wrapping layout for option chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Draggable before/after comparison.
struct BeforeAfterSlider: View {
    let before: UIImage
    let after: UIImage
    @State private var fraction: CGFloat = 0.5

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            ZStack(alignment: .leading) {
                Image(uiImage: after)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                Image(uiImage: before)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: width * fraction)
                    }
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: height)
                    .offset(x: width * fraction - 1)
                    .shadow(color: .black.opacity(0.25), radius: 3)
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 13, weight: .semibold))
                    // Fixed dark: the handle circle is always white,
                    // even in dark mode where Theme.ink turns cream.
                    .foregroundStyle(Color(red: 0.161, green: 0.141, blue: 0.122))
                    .padding(8)
                    .background(Color.white)
                    .clipShape(Circle())
                    .offset(x: width * fraction - 15, y: height / 2 - 15)
                label("Before").offset(x: 10, y: 10)
                label("After")
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 10)
                    .offset(y: 10)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        fraction = min(1, max(0, value.location.x / width))
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct CreditBadge: View {
    let credits: Int
    let premium: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: premium ? "crown.fill" : "sparkles")
                .font(.system(size: 12, weight: .semibold))
            Text(premium ? "Premium · \(credits)" : "\(credits) credit\(credits == 1 ? "" : "s")")
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(Theme.accentDark)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Theme.surfaceMuted)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }
}

/// Camera capture for a room photo.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate,
                             UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Sign-in sheet: Apple, Google, email. Guest use needs no account.
struct AuthSheet: View {
    @EnvironmentObject var auth: AuthManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var email = ""
    @State private var password = ""
    @State private var isRegistering = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Keep your credits and Premium on every device. "
                         + "You can also keep designing as a guest.")
                        .font(.system(size: 14.5))
                        .foregroundStyle(Theme.secondary)

                    SignInWithAppleButton(.continue) { request in
                        request.requestedScopes = [.fullName, .email]
                    } onCompletion: { result in
                        auth.handleApple(result)
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

                    if AppConfig.googleConfigured {
                    Button {
                        auth.signInWithGoogle()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "g.circle.fill")
                            Text("Continue with Google")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    }

                    HStack(spacing: 12) {
                        Rectangle().fill(Theme.line).frame(height: 1)
                        Text("or with email")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.muted)
                        Rectangle().fill(Theme.line).frame(height: 1)
                    }

                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .autocapitalization(.none)
                        .padding(12)
                        .background(Theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    SecureField("Password (8+ characters)", text: $password)
                        .textContentType(isRegistering ? .newPassword : .password)
                        .padding(12)
                        .background(Theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                    Button(isRegistering ? "Create account" : "Sign in") {
                        Task {
                            if isRegistering {
                                await auth.register(email: email, password: password)
                            } else {
                                await auth.login(email: email, password: password)
                            }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(auth.isWorking || email.isEmpty || password.count < 8)

                    HStack {
                        Button(isRegistering ? "I have an account" : "Create an account") {
                            isRegistering.toggle()
                        }
                        Spacer()
                        if !isRegistering {
                            Button("Forgot password") {
                                Task { await auth.requestPasswordReset(email: email) }
                            }
                        }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.accentDark)

                    if let message = auth.message {
                        Text(message)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.danger)
                    }
                    if auth.isWorking {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.background)
            .navigationTitle("Sign in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onChange(of: auth.user) { _, user in
                if user != nil { dismiss() }
            }
        }
    }
}
