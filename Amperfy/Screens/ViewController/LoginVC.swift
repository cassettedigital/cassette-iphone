//
//  LoginVC.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 09.03.19.
//  Copyright (c) 2019 Maximilian Bauer. All rights reserved.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

import AmperfyKit
import AuthenticationServices
import UIKit

extension String {
  var isHyperTextProtocolProvided: Bool {
    hasPrefix("https://") || hasPrefix("http://")
  }
}

extension UITextField {
  func configuteForLogin(image: UIImage) {
    clipsToBounds = true
    layer.cornerRadius = 5
    layer.borderWidth = CGFloat(0.5)
    cassetteOnAppearanceChange { $0.layer.borderColor = UIColor.cassette(.hairline).cgColor }

    borderStyle = .roundedRect
    // cassette Patch 032: login form input reads in SF Pro Text 15pt
    // (.body) — system font is more legible at form-field sizes than
    // the condensed display face. URL field overrides at the call site.
    font = UIFont.cassette(.body)
    textColor = UIColor.cassette(.textPrimary)

    let imageView = UIImageView(frame: CGRect(x: 5, y: 0, width: 25, height: 25))
    imageView.contentMode = .scaleAspectFit
    imageView.image = image.withRenderingMode(.alwaysTemplate)
    imageView.tintColor = UIColor.cassette(.textSecondary)

    let leftContainerView = UIView(frame: CGRect(x: 0, y: 0, width: 35, height: 25))
    leftContainerView.addSubview(imageView)

    leftView = leftContainerView
    leftViewMode = .always

    backgroundColor = .clear
  }
}

// MARK: - LoginVC

class LoginVC: UIViewController {
  var selectedApiType: BackenApiType = .notDetected

  // cassette Patch 013/014: Cassette account pairing
  // The "Sign in with Cassette" primary section is shown by default.
  // The existing manual login form is hidden behind "Use manual setup".
  private var webAuthSession: ASWebAuthenticationSession?

  // "Sign in with Cassette" primary button (Patch 013)
  fileprivate lazy var cassetteSignInButton: UIButton = {
    var config = UIButton.Configuration.prominentGlass()
    config.imagePadding = 14
    // cassette Patch 027: drop the cassetteDisplay attributedTitle Patch
    // 018 introduced. UIButton.Configuration.prominentGlass is tuned for
    // SF Pro Text; injecting Barlow Condensed produced the "invented"
    // feel the audit flagged. Cassette identity here is carried by the
    // orange tint, not the type face.
    config.title = "Sign in with Cassette"
    let button = UIButton(configuration: config)
    // cassette Patch 052 (Phase G): login buttons pin to ink explicitly.
    // Patch 046 already flipped ThemePreference.asColor to ink so this is
    // defense-in-depth; removing the indirection makes the brand restraint
    // intent clear at the call site (the wordmark + typography carry the
    // identity, not the button tint).
    button.tintColor = UIColor.cassette(.fillSelected)
    button.addTarget(self, action: #selector(Self.cassetteSignInPressed), for: .touchUpInside)
    button.preferredBehavioralStyle = .pad
    return button
  }()

  // Activity indicator while fetching credentials from Cassette
  fileprivate lazy var cassetteActivityIndicator: UIActivityIndicatorView = {
    let indicator = UIActivityIndicatorView(style: .medium)
    indicator.hidesWhenStopped = true
    return indicator
  }()

  // "Use manual setup" link — reveals existing form (Patch 013)
  fileprivate lazy var manualSetupButton: UIButton = {
    var config = UIButton.Configuration.plain()
    config.baseForegroundColor = UIColor.cassette(.textTertiary)
    config.contentInsets = .zero
    // cassette (BUG-888): a release build offers Help, not the Subsonic server form (whose playlist edits
    // rewrite the server's and can crash); a development build keeps manual setup for testing.
    #if DEBUG
      let title = "Having trouble? Use manual setup"
    #else
      let title = "Having trouble? Get help"
    #endif
    config.attributedTitle = AttributedString(
      title,
      attributes: AttributeContainer([
        .font: UIFont.cassette(.caption),
      ])
    )
    let button = UIButton(configuration: config)
    #if DEBUG
      button.addTarget(self, action: #selector(Self.manualSetupPressed), for: .touchUpInside)
    #else
      button.addTarget(self, action: #selector(Self.signInHelpPressed), for: .touchUpInside)
    #endif
    return button
  }()

  // Container that wraps the Cassette sign-in section (hidden when manual mode active)
  fileprivate lazy var cassetteSignInContainer: UIView = .init()

  @IBAction
  func cassetteSignInPressed() {
    // A fresh one-time code and key for this sheet only (BUG-878): the answer is taken only with
    // this code, and a sealed one opens only with this key (CassetteSignIn.swift).
    let request = CassetteSignInRequest()
    guard let authURL = request.pairingURL else { return }

    cassetteSignInButton.isEnabled = false
    cassetteActivityIndicator.startAnimating()

    let session = ASWebAuthenticationSession(
      url: authURL,
      callbackURLScheme: CassetteSignInRequest.callbackScheme
    ) { [weak self] callbackURL, error in
      guard let self else { return }
      DispatchQueue.main.async {
        self.cassetteSignInButton.isEnabled = true
        self.cassetteActivityIndicator.stopAnimating()
        // The code and key were for this sheet; it has answered.
        self.webAuthSession = nil
      }
      if let error {
        if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return }
        DispatchQueue.main.async {
          self.showErrorMsg(message: "Sign-in was cancelled or failed. Try again.")
        }
        return
      }
      switch request.answer(to: callbackURL) {
      case let .signIn(token):
        fetchAndLoginWithCassetteToken(token)
      case .cancelled:
        // Cancel on the pairing page (BUG-642): as quiet as the sheet's own Cancel.
        return
      case .failed, .notOurs:
        DispatchQueue.main.async {
          self.showErrorMsg(message: "Couldn't get credentials from Cassette. Try again.")
        }
      }
    }

    session.presentationContextProvider = self
    session.prefersEphemeralWebBrowserSession = false
    webAuthSession = session
    session.start()
  }

  /// Patch 014 — fetch /api/player/me and auto-configure Amperfy account.
  private func fetchAndLoginWithCassetteToken(_ token: String) {
    Task { @MainActor [weak self] in
      let answer = await CassetteComputerLogin.fetch(token: token)
      guard let self else { return }
      switch answer {
      case let .failed(message):
        showErrorMsg(message: message)
      case .none:
        // No computer on the account yet: in anyway (BUG-876, BUG-899). Home leads with "Not
        // set up" and its way to the computer app, and the phone connects on its own once the
        // computer signs in (AppDelegate.connectComputerIfReady).
        signIn(token: token, credentials: CassetteComputerLogin.noComputerCredentials())
      case let .computer(credentials):
        signIn(token: token, credentials: credentials)
      }
    }
  }

  private func signIn(token: String?, credentials: LoginCredentials) {
    // Cassette fork — Layer 3: the bearer token authenticated against
    // /api/player/me, so it's valid. Persist it for the sync layer
    // (/api/sync/*), which runs long after this login flow ends.
    if let token {
      appDelegate.storage.settings.cassetteBearerToken = token
      // Register this phone in the first-class device registry so it shows
      // on the dashboard immediately — independent of any download. Also
      // fetch the account identity (name/email) so the account menu leads
      // with the user's Cassette account from the first launch, not the
      // paired Player's hostname. Both best-effort; the poll loop retries.
      Task {
        try? await CassetteSyncAPI.shared.registerDevice()
        try? await CassetteSyncAPI.shared.getAccount()
      }
    }
    loginWithCredentials(credentials)
  }

  /// Patch 014 — programmatically authenticate and navigate into the app.
  /// Mirrors the core of login() but starts from pre-built credentials
  /// returned by /api/player/me instead of the manual form fields.
  private func loginWithCredentials(_ credentials: LoginCredentials) {
    var mutableCredentials = credentials
    var accountInfo = Account.createInfo(credentials: credentials)

    Task { @MainActor in
      do {
        let meta = self.appDelegate.getMeta(accountInfo)
        let authenticatedApiType = try await CassetteComputerLogin.authenticate(
          mutableCredentials,
          meta: meta
        )
        mutableCredentials.backendApi = authenticatedApiType
        accountInfo = Account.createInfo(credentials: mutableCredentials)
        meta.backendApi.selectedApi = authenticatedApiType
        meta.account.assignInfo(info: accountInfo)
        self.appDelegate.storage.main.saveContext()
        self.appDelegate.storage.settings.accounts.login(mutableCredentials)
        meta.backendApi.provideCredentials(credentials: mutableCredentials)

        self.appDelegate.notificationHandler.post(name: .accountAdded, object: nil, userInfo: nil)
        self.appDelegate.notificationHandler.post(
          name: .accountActiveChanged,
          object: nil,
          userInfo: nil
        )
        AmperfyAppShortcuts.updateAppShortcutParameters()

        let syncVC = AppStoryboard.Main.segueToSync(account: meta.account)
        if let rootVC = self.presentingViewController {
          syncVC.modalPresentationStyle = self.modalPresentationStyle
          rootVC.dismiss(animated: false) {
            rootVC.present(syncVC, animated: false)
          }
        } else {
          guard let mainScene = AppDelegate.mainSceneDelegate else { return }
          mainScene.replaceMainRootViewController(vc: syncVC)
        }
      } catch {
        // Only a computer that answered and turned the login down lands here: one out of reach
        // (another network, Local Network declined) lets sign-in finish (authenticate), so the
        // old Wi-Fi and Local Network advice was wrong here (BUG-972). What fixes a refused
        // login is not known for sure (the computer writes it into its music server only when
        // it pairs), so the message says what happened and points at the help link below.
        let msg = "Your computer didn't accept the sign-in. Try again, or tap Having trouble? below."
        self.showErrorMsg(message: msg)
      }
    }
  }

  @IBAction
  func signInHelpPressed() {
    guard let url = URL(string: "https://www.cassette.digital/help/your-iphone") else { return }
    UIApplication.shared.open(url)
  }

  @objc
  func manualSetupPressed() {
    cassetteSignInContainer.isHidden = true
    formGlassContainer.isHidden = false
    loginGlassContainer.isHidden = false
    navidromeHelpButton.isHidden = false
    serverDescriptionLabel.text =
      "Already have a Subsonic-compatible server? Enter its address below to connect manually."
  }

  #if targetEnvironment(macCatalyst)
    static let fontSize: CGFloat = 14
  #else
    static let fontSize: CGFloat = 16
  #endif

  fileprivate lazy var amperfyLabel: UILabel = {
    let label = UILabel()
    label.text = "Cassette"
    label.font = UIFont.cassetteDisplay(size: 50, weight: .bold)
    // cassette Patch 052 (Phase G): wordmark pins to ink explicitly. The
    // 50pt Barlow Condensed Bold typography carries the Cassette identity;
    // color is intentionally neutral so the typography reads as the brand
    // signal, not the color.
    label.textColor = UIColor.cassette(.textPrimary)
    return label
  }()

  fileprivate lazy var apiLabel: UILabel = {
    let label = UILabel()
    label.text = "API:"
    label.font = UIFont.cassetteDisplay(size: Self.fontSize, weight: .semibold)
    label.textColor = UIColor.cassette(.textPrimary)
    return label
  }()

  fileprivate lazy var serverUrlTF: UITextField = {
    let textField = UITextField()
    textField.configuteForLogin(image: .serverUrl)
    // cassette Patch 032: URLs use system body (SF Pro Text 15pt) per the
    // audit migration. Configuteforlogin already set Cassette body; this
    // override stays for the URL field's specific input semantics.
    textField.font = UIFont.cassette(.body)
    textField.placeholder = "https://your-server.local:4533"
    textField.textContentType = .URL
    textField.keyboardType = .URL
    textField.autocorrectionType = .no
    textField.autocapitalizationType = .none
    textField.addTarget(
      self,
      action: #selector(Self.serverUrlActionPressed),
      for: .primaryActionTriggered
    )
    return textField
  }()

  @IBAction
  func serverUrlActionPressed() {
    serverUrlTF.resignFirstResponder()
    login()
  }

  fileprivate lazy var usernameTF: UITextField = {
    let textField = UITextField()
    textField.configuteForLogin(image: .userPerson)
    textField.placeholder = "Username"
    textField.textContentType = .username
    textField.keyboardType = .default
    textField.autocorrectionType = .no
    textField.autocapitalizationType = .none
    textField.addTarget(
      self,
      action: #selector(Self.usernameActionPressed),
      for: .primaryActionTriggered
    )
    return textField
  }()

  @IBAction
  func usernameActionPressed() {
    usernameTF.resignFirstResponder()
    login()
  }

  fileprivate lazy var passwordTF: UITextField = {
    let textField = UITextField()
    textField.configuteForLogin(image: .password)
    textField.placeholder = "Password"
    textField.textContentType = .password
    textField.keyboardType = .default
    textField.isSecureTextEntry = true
    textField.autocorrectionType = .no
    textField.autocapitalizationType = .none
    textField.addTarget(
      self,
      action: #selector(Self.passwordActionPressed),
      for: .primaryActionTriggered
    )
    return textField
  }()

  @IBAction
  func passwordActionPressed() {
    passwordTF.resignFirstResponder()
    login()
  }

  fileprivate lazy var apiSelectorButton: UIButton = {
    var config = UIButton.Configuration.glass()
    // Patch 027: plain title — see cassetteSignInButton for rationale.
    config.title = "API"
    let button = UIButton(configuration: config)
    button.preferredBehavioralStyle = .pad
    // cassette Patch 052 (Phase G): see cassetteSignInButton for rationale.
    button.tintColor = UIColor.cassette(.fillSelected)
    return button
  }()

  fileprivate lazy var loginButton: UIButton = {
    var config = UIButton.Configuration.prominentGlass()
    config.image = .login
    config.imagePadding = 20.0
    // Patch 027: plain title — see cassetteSignInButton for rationale.
    config.title = "Sign In"
    let button = UIButton(configuration: config)
    button.accessibilityLabel = "Sign In"
    button.addTarget(self, action: #selector(Self.loginPressed), for: .touchUpInside)
    button.preferredBehavioralStyle = .pad
    // cassette Patch 052 (Phase G): see cassetteSignInButton for rationale.
    button.tintColor = UIColor.cassette(.fillSelected)
    return button
  }()

  // Close button shown when presented as a sheet/modal: the cross alone in the paper's ink on
  // the sign-in's calm paper, no glass disc (round player sheet: a glyph key earns a circle only
  // on a picture), in a 44pt square a touch lands in.
  fileprivate lazy var closeButton: UIButton = {
    var config = UIButton.Configuration.cassetteBare()
    config.image = .xmark
    config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
    config.baseForegroundColor = UIColor.cassette(.textPrimary)
    config.contentInsets = .zero
    let button = UIButton(configuration: config)
    NSLayoutConstraint.activate([
      button.widthAnchor.constraint(equalToConstant: 44),
      button.heightAnchor.constraint(equalToConstant: 44),
    ])
    button.accessibilityLabel = "Close"
    button.addTarget(self, action: #selector(Self.closePressed), for: .touchUpInside)
    button.preferredBehavioralStyle = .pad
    button.isHidden = true
    return button
  }()

  // Explanatory subtitle between the app title and the login form.
  fileprivate lazy var serverDescriptionLabel: UILabel = {
    let label = UILabel()
    label.text = "Sign in to connect your library."
    label.font = UIFont.cassette(.body)
    label.textColor = UIColor.cassette(.textSecondary)
    label.numberOfLines = 0
    label.textAlignment = .center
    return label
  }()

  // Help link shown below the Login button. Kept around for users running their
  // own Subsonic-compatible server who skip the hosted Cassette flow entirely.
  fileprivate lazy var navidromeHelpButton: UIButton = {
    var config = UIButton.Configuration.plain()
    config.baseForegroundColor = UIColor.cassette(.textSecondary)
    config.contentInsets = .zero
    config.attributedTitle = AttributedString(
      "Need help setting up a server?",
      attributes: AttributeContainer([
        .font: UIFont.cassette(.caption),
      ])
    )
    let button = UIButton(configuration: config)
    button.addTarget(self, action: #selector(Self.navidromeHelpPressed), for: .touchUpInside)
    return button
  }()

  @IBAction
  func navidromeHelpPressed() {
    // Cassette dogfoods Navidrome under the hood, so the docs link still
    // points there for advanced self-hosters routing through manual setup.
    guard let url = URL(string: "https://www.navidrome.org/docs/installation/") else { return }
    UIApplication.shared.open(url)
  }

  @IBAction
  func closePressed() {
    // Dismiss when presented modally (e.g., as a sheet)
    if presentingViewController != nil || navigationController?.presentingViewController != nil {
      dismiss(animated: true)
    }
  }

  @IBAction
  func loginPressed() {
    serverUrlTF.resignFirstResponder()
    usernameTF.resignFirstResponder()
    passwordTF.resignFirstResponder()
    login()
  }

  public lazy var formView: UIView = {
    self.serverUrlTF.translatesAutoresizingMaskIntoConstraints = false
    self.usernameTF.translatesAutoresizingMaskIntoConstraints = false
    self.passwordTF.translatesAutoresizingMaskIntoConstraints = false
    apiLabel.translatesAutoresizingMaskIntoConstraints = false
    self.apiSelectorButton.translatesAutoresizingMaskIntoConstraints = false

    let view = UIView()
    view.addSubview(serverUrlTF)
    view.addSubview(usernameTF)
    view.addSubview(passwordTF)
    view.addSubview(apiLabel)
    view.addSubview(apiSelectorButton)

    let padding: CGFloat = 0
    let elementHeight: CGFloat = 40
    let spaceInBetween: CGFloat = 15

    NSLayoutConstraint.activate([
      serverUrlTF.safeAreaLayoutGuide.topAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.topAnchor,
        constant: padding
      ),
      serverUrlTF.safeAreaLayoutGuide.leadingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.leadingAnchor,
        constant: padding
      ),
      serverUrlTF.safeAreaLayoutGuide.trailingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.trailingAnchor,
        constant: -padding
      ),
      serverUrlTF.heightAnchor.constraint(equalToConstant: elementHeight),

      usernameTF.safeAreaLayoutGuide.topAnchor.constraint(
        equalTo: serverUrlTF.bottomAnchor,
        constant: spaceInBetween
      ),
      usernameTF.safeAreaLayoutGuide.leadingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.leadingAnchor,
        constant: padding
      ),
      usernameTF.safeAreaLayoutGuide.trailingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.trailingAnchor,
        constant: -padding
      ),
      usernameTF.heightAnchor.constraint(equalToConstant: elementHeight),

      passwordTF.safeAreaLayoutGuide.topAnchor.constraint(
        equalTo: usernameTF.bottomAnchor,
        constant: spaceInBetween
      ),
      passwordTF.safeAreaLayoutGuide.leadingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.leadingAnchor,
        constant: padding
      ),
      passwordTF.safeAreaLayoutGuide.trailingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.trailingAnchor,
        constant: -padding
      ),
      passwordTF.heightAnchor.constraint(equalToConstant: elementHeight),

      apiLabel.safeAreaLayoutGuide.topAnchor.constraint(
        equalTo: passwordTF.bottomAnchor,
        constant: spaceInBetween
      ),
      apiLabel.safeAreaLayoutGuide.leadingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.leadingAnchor,
        constant: padding
      ),
      apiLabel.heightAnchor.constraint(equalToConstant: elementHeight),

      apiSelectorButton.safeAreaLayoutGuide.topAnchor.constraint(
        equalTo: passwordTF.bottomAnchor,
        constant: spaceInBetween
      ),
      apiSelectorButton.safeAreaLayoutGuide.trailingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.trailingAnchor,
        constant: -padding
      ),
      apiSelectorButton.heightAnchor.constraint(equalToConstant: elementHeight),

      view.heightAnchor
        .constraint(equalToConstant: (4 * elementHeight) + (3 * spaceInBetween) + (2 * padding)),
    ])

    return view
  }()

  var mainContainerPaddingLeadingConstraint: NSLayoutConstraint?
  var mainContainerPaddingTrailingConstraint: NSLayoutConstraint?
  var mainContainerPaddingTopConstraint: NSLayoutConstraint?
  var mainContainerPaddingBottomConstraint: NSLayoutConstraint?
  var formLeadingConstraing: NSLayoutConstraint?
  var formTrailingConstraing: NSLayoutConstraint?
  var formWitdhConstraing: NSLayoutConstraint?

  public lazy var mainContainerView: UIView = {
    self.formView.translatesAutoresizingMaskIntoConstraints = false

    let view = UIView()
    view.addSubview(formView)

    let outerInset: CGFloat = 25

    mainContainerPaddingLeadingConstraint = formView.safeAreaLayoutGuide.leadingAnchor.constraint(
      equalTo: view.safeAreaLayoutGuide.leadingAnchor,
      constant: outerInset
    )
    mainContainerPaddingTrailingConstraint = formView.safeAreaLayoutGuide.trailingAnchor.constraint(
      equalTo: view.safeAreaLayoutGuide.trailingAnchor,
      constant: -outerInset
    )
    mainContainerPaddingTopConstraint = formView.safeAreaLayoutGuide.topAnchor.constraint(
      equalTo: view.safeAreaLayoutGuide.topAnchor,
      constant: outerInset
    )
    mainContainerPaddingBottomConstraint = formView.safeAreaLayoutGuide.bottomAnchor.constraint(
      equalTo: view.safeAreaLayoutGuide.bottomAnchor,
      constant: -outerInset
    )

    NSLayoutConstraint.activate([
      mainContainerPaddingLeadingConstraint!,
      mainContainerPaddingTrailingConstraint!,
      mainContainerPaddingTopConstraint!,
      mainContainerPaddingBottomConstraint!,
    ])

    return view
  }()

  public lazy var formGlassContainer: UIVisualEffectView = {
    let container = UIVisualEffectView()
    let glassEffect = UIGlassEffect(style: .regular)
    glassEffect.isInteractive = false
    // cassette Patch 052 (Phase G): form glass wash drops to ink4 at 8%.
    // Was orange at 10%; the warm ink4 tone preserves the elevated-surface
    // feel without the brand-accent overtone.
    glassEffect.tintColor = UIColor.cassette(.hairline)
      .withAlphaComponent(0.08)
    container.effect = glassEffect
    container.cornerConfiguration = .corners(radius: 20)
    mainContainerView.translatesAutoresizingMaskIntoConstraints = false
    container.contentView.addSubview(mainContainerView)

    NSLayoutConstraint.activate([
      container.safeAreaLayoutGuide.topAnchor
        .constraint(equalTo: mainContainerView.safeAreaLayoutGuide.topAnchor),
      container.safeAreaLayoutGuide.leadingAnchor
        .constraint(equalTo: mainContainerView.safeAreaLayoutGuide.leadingAnchor),
      container.safeAreaLayoutGuide.trailingAnchor
        .constraint(equalTo: mainContainerView.safeAreaLayoutGuide.trailingAnchor),
      container.safeAreaLayoutGuide.bottomAnchor
        .constraint(equalTo: mainContainerView.safeAreaLayoutGuide.bottomAnchor),
    ])

    return container
  }()

  public lazy var loginGlassContainer: UIView = {
    loginButton
  }()

  func login() {
    guard let serverUrl = serverUrlTF.text?.trimmingCharacters(in: .whitespacesAndNewlines),
          !serverUrl.isEmpty else {
      showErrorMsg(message: "Enter your server's address.")
      return
    }
    guard serverUrl.isHyperTextProtocolProvided else {
      showErrorMsg(message: "Please provide either 'https://' or 'http://' in your server URL.")
      return
    }
    guard let username = usernameTF.text, !username.isEmpty else {
      showErrorMsg(message: "Enter your username.")
      return
    }
    guard let password = passwordTF.text, !password.isEmpty else {
      showErrorMsg(message: "Enter your password.")
      return
    }

    var credentials = LoginCredentials(serverUrl: serverUrl, username: username, password: password)
    var accountInfo = Account.createInfo(credentials: credentials)

    guard !appDelegate.storage.settings.accounts.allAccounts.contains(where: { $0 == accountInfo })
    else {
      showErrorMsg(message: "That account is already on this \(UIDevice.cassetteDeviceWord).")
      return
    }

    Task { @MainActor in
      do {
        let meta = self.appDelegate.getMeta(accountInfo)
        let authenticatedApiType = try await meta.backendApi.login(
          apiType: selectedApiType,
          credentials: credentials
        )
        credentials.backendApi = authenticatedApiType
        accountInfo = Account.createInfo(credentials: credentials)
        meta.backendApi.selectedApi = authenticatedApiType
        meta.account.assignInfo(info: accountInfo)
        self.appDelegate.storage.main.saveContext()
        self.appDelegate.storage.settings.accounts.login(credentials)
        meta.backendApi.provideCredentials(credentials: credentials)

        self.appDelegate.notificationHandler.post(name: .accountAdded, object: nil, userInfo: nil)
        self.appDelegate.notificationHandler.post(
          name: .accountActiveChanged,
          object: nil,
          userInfo: nil
        )
        AmperfyAppShortcuts.updateAppShortcutParameters()

        let syncVC = AppStoryboard.Main.segueToSync(account: meta.account)
        if let rootVC = presentingViewController {
          syncVC.modalPresentationStyle = self.modalPresentationStyle
          rootVC.dismiss(animated: false) {
            rootVC.present(syncVC, animated: false)
          }
        } else {
          guard let mainScene = AppDelegate.mainSceneDelegate else { return }
          mainScene
            .replaceMainRootViewController(vc: syncVC)
        }
      } catch {
        if error is AuthenticationError {
          self.showErrorMsg(message: error.localizedDescription)
        } else {
          self.showErrorMsg(message: "Couldn't sign in. Try again.")
        }
        self.appDelegate.resetMeta(accountInfo)
      }
    }
  }

  func showErrorMsg(message: String) {
    let alert = UIAlertController(title: "Couldn't sign in", message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default))
    present(alert, animated: true, completion: nil)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    updateApiSelectorText()

    apiSelectorButton.showsMenuAsPrimaryAction = true
    // cassette Patch 012: Ampache hidden from picker (self-host-first = Subsonic-only).
    // BackenApiType.ampache remains in the enum so existing data and upstream merges are unaffected.
    apiSelectorButton.menu = UIMenu(title: "Select API", children: [
      UIAction(title: BackenApiType.notDetected.selectorDescription, handler: { _ in
        self.selectedApiType = .notDetected
        self.updateApiSelectorText()
      }),
      UIAction(title: BackenApiType.subsonic.selectorDescription, handler: { _ in
        self.selectedApiType = .subsonic
        self.updateApiSelectorText()
      }),
      UIAction(title: BackenApiType.subsonic_legacy.selectorDescription, handler: { _ in
        self.selectedApiType = .subsonic_legacy
        self.updateApiSelectorText()
      }),
    ])

    view.backgroundColor = UIColor.cassette(.surfaceBase)

    amperfyLabel.translatesAutoresizingMaskIntoConstraints = false
    serverDescriptionLabel.translatesAutoresizingMaskIntoConstraints = false
    formGlassContainer.translatesAutoresizingMaskIntoConstraints = false
    loginGlassContainer.translatesAutoresizingMaskIntoConstraints = false
    navidromeHelpButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false

    // cassette Patch 013: Cassette sign-in section
    cassetteSignInContainer.translatesAutoresizingMaskIntoConstraints = false
    cassetteSignInButton.translatesAutoresizingMaskIntoConstraints = false
    cassetteActivityIndicator.translatesAutoresizingMaskIntoConstraints = false
    manualSetupButton.translatesAutoresizingMaskIntoConstraints = false

    cassetteSignInContainer.addSubview(cassetteSignInButton)
    cassetteSignInContainer.addSubview(cassetteActivityIndicator)
    cassetteSignInContainer.addSubview(manualSetupButton)
    // The line above the button ("Just keep your phone and computer on the same Wi-Fi.") is
    // gone: since 028da529 sign-in finishes whether or not the computer can be reached, and
    // an account with no computer signs in too, so it told newcomers about a step that
    // doesn't exist.
    NSLayoutConstraint.activate([
      cassetteSignInButton.topAnchor.constraint(equalTo: cassetteSignInContainer.topAnchor),
      // The section's width was the line's; it now asks for the 400 cap and gives way to the
      // side margins.
      {
        let width = cassetteSignInContainer.widthAnchor.constraint(equalToConstant: 400)
        width.priority = .defaultHigh
        return width
      }(),
      cassetteSignInButton.centerXAnchor.constraint(equalTo: cassetteSignInContainer.centerXAnchor),
      cassetteSignInButton.widthAnchor.constraint(equalToConstant: 240),
      cassetteSignInButton.heightAnchor.constraint(equalToConstant: 48),

      cassetteActivityIndicator.centerXAnchor
        .constraint(equalTo: cassetteSignInContainer.centerXAnchor),
      cassetteActivityIndicator.topAnchor.constraint(
        equalTo: cassetteSignInButton.bottomAnchor,
        constant: 12
      ),

      manualSetupButton.centerXAnchor.constraint(equalTo: cassetteSignInContainer.centerXAnchor),
      manualSetupButton.topAnchor.constraint(
        equalTo: cassetteActivityIndicator.bottomAnchor,
        constant: 12
      ),
      manualSetupButton.bottomAnchor.constraint(equalTo: cassetteSignInContainer.bottomAnchor),
    ])

    view.addSubview(amperfyLabel)
    view.addSubview(serverDescriptionLabel)
    view.addSubview(cassetteSignInContainer) // Patch 013: primary sign-in section
    view.addSubview(formGlassContainer)
    view.addSubview(loginGlassContainer)
    view.addSubview(navidromeHelpButton)
    view.addSubview(closeButton)

    // cassette Patch 013: hide manual form behind "Use manual setup" link by default
    formGlassContainer.isHidden = true
    loginGlassContainer.isHidden = true
    navidromeHelpButton.isHidden = true

    formLeadingConstraing = formGlassContainer.leadingAnchor.constraint(
      equalTo: view.leadingAnchor,
      constant: 12
    )
    formLeadingConstraing?.priority = .defaultHigh
    formTrailingConstraing = formGlassContainer.trailingAnchor.constraint(
      equalTo: view.trailingAnchor,
      constant: -12
    )
    formTrailingConstraing?.priority = .defaultHigh
    formWitdhConstraing = formGlassContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 600)
    formWitdhConstraing?.priority = .required

    NSLayoutConstraint.activate([
      // App title
      amperfyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      amperfyLabel.bottomAnchor.constraint(
        equalTo: serverDescriptionLabel.topAnchor,
        constant: -8
      ),
      amperfyLabel.heightAnchor.constraint(equalToConstant: 60),

      // Onboarding subtitle — sits between title and form glass
      serverDescriptionLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      serverDescriptionLabel.leadingAnchor.constraint(
        greaterThanOrEqualTo: view.leadingAnchor,
        constant: 24
      ),
      serverDescriptionLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: view.trailingAnchor,
        constant: -24
      ),
      serverDescriptionLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 400),
      serverDescriptionLabel.bottomAnchor.constraint(
        equalTo: formGlassContainer.topAnchor,
        constant: -14
      ),

      // Login form
      formGlassContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      formGlassContainer.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 20),
      formWitdhConstraing!,
      formLeadingConstraing!,
      formTrailingConstraing!,

      // Login button
      loginGlassContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      loginGlassContainer.topAnchor.constraint(
        equalTo: formGlassContainer.bottomAnchor,
        constant: 30
      ),
      loginGlassContainer.widthAnchor.constraint(equalToConstant: 140),
      loginGlassContainer.heightAnchor.constraint(equalToConstant: 40),

      // Navidrome help link below login button
      navidromeHelpButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      navidromeHelpButton.topAnchor.constraint(
        equalTo: loginGlassContainer.bottomAnchor,
        constant: 16
      ),

      // cassette Patch 013: Cassette sign-in section — centered at same Y as form
      cassetteSignInContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      cassetteSignInContainer.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 20),
      cassetteSignInContainer.leadingAnchor.constraint(
        greaterThanOrEqualTo: view.leadingAnchor, constant: 32
      ),
      cassetteSignInContainer.trailingAnchor.constraint(
        lessThanOrEqualTo: view.trailingAnchor, constant: -32
      ),
      cassetteSignInContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 400),

      // Close button top-right
      closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
      closeButton.trailingAnchor.constraint(
        equalTo: view.safeAreaLayoutGuide.trailingAnchor,
        constant: -16
      ),
    ])

    // Show close button only when presented as a sheet/modal
    let isModal = presentingViewController != nil || navigationController?
      .presentingViewController != nil
    closeButton.isHidden = !isModal
  }

  override func updateProperties() {
    super.updateProperties()

    var outerInset: CGFloat = 25
    if traitCollection.horizontalSizeClass == .compact {
      outerInset = 20
    } else {
      outerInset = 40
    }

    mainContainerPaddingLeadingConstraint?.constant = outerInset
    mainContainerPaddingTrailingConstraint?.constant = -outerInset
    mainContainerPaddingTopConstraint?.constant = outerInset
    mainContainerPaddingBottomConstraint?.constant = -outerInset + 6
  }

  override func viewWillLayoutSubviews() {
    let glassEffect = UIGlassEffect(style: .regular)
    glassEffect.isInteractive = false
    // cassette Patch 052 (Phase G): see formGlassContainer rationale.
    glassEffect.tintColor = UIColor.cassette(.hairline)
      .withAlphaComponent(0.08)
    formGlassContainer.effect = glassEffect

    if formGlassContainer.frame.width < 600 {
      formLeadingConstraing?.priority = .required
      formTrailingConstraing?.priority = .required
      formWitdhConstraing?.priority = .defaultHigh
    } else {
      formLeadingConstraing?.priority = .defaultHigh
      formTrailingConstraing?.priority = .defaultHigh
      formWitdhConstraing?.priority = .required
    }
  }

  override func viewIsAppearing(_ animated: Bool) {
    super.viewIsAppearing(animated)
    if let credentials = appDelegate.storage.settings.accounts.getSetting(nil).read
      .loginCredentials {
      serverUrlTF.text = credentials.serverUrl
      usernameTF.text = credentials.username
    }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    let isModal = presentingViewController != nil || navigationController?
      .presentingViewController != nil
    closeButton.isHidden = !isModal
  }

  #if DEBUG || PERF_PROBE
    /// Simulator check only: `-cassette.debug.signIn noComputer` signs in the way an account
    /// with no computer does (the stand-in login, no Cassette token), without the web sheet.
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      let launch = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
      guard launch["cassette.debug.signIn"] as? String == "noComputer",
            appDelegate.storage.settings.accounts.active == nil
      else { return }
      signIn(token: nil, credentials: CassetteComputerLogin.noComputerCredentials())
    }
  #endif

  func updateApiSelectorText() {
    apiSelectorButton.setTitle("\(selectedApiType.selectorDescription)", for: .normal)
  }
}

// MARK: ASWebAuthenticationPresentationContextProviding

// cassette Patch 013: ASWebAuthenticationSession needs a presentation context
extension LoginVC: ASWebAuthenticationPresentationContextProviding {
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    view.window ?? UIWindow()
  }
}

// MARK: - CassetteAuthPreservingDelegate

// cassette Patch 014: Preserve the Authorization header on HTTP redirects.
// URLSession.shared drops Authorization when following any redirect (standard iOS
// security behaviour — prevents credential leakage to third-party hosts). Any
// 301/302 Vercel or a CDN edge emits before the Next.js route handler runs causes
// the header to vanish. A dedicated session with this delegate re-attaches it.
private final class CassetteAuthPreservingDelegate: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest: URLRequest,
    completionHandler: @escaping (URLRequest?) -> ()
  ) {
    var req = newRequest
    // Only onto Cassette's own hosts over https (BUG-878).
    if let auth = task.originalRequest?.value(forHTTPHeaderField: "Authorization"),
       let url = newRequest.url, url.scheme == "https",
       ["cassette.digital", "www.cassette.digital"].contains(url.host?.lowercased() ?? "") {
      req.setValue(auth, forHTTPHeaderField: "Authorization")
    }
    completionHandler(req)
  }
}

// MARK: - CassetteComputerLogin

/// The account's computer as the cloud knows it (`GET /api/player/me`), and the login check, shared
/// by the sign-in and by a phone that signed in before its account had a computer (BUG-876,
/// BUG-899: `AppDelegate.connectComputerIfReady`).
enum CassetteComputerLogin {
  enum Answer {
    /// The computer's login, ready to sign in with.
    case computer(LoginCredentials)
    /// The account has no computer yet.
    case none
    /// Anything else, with what to tell the person.
    case failed(String)
  }

  static let apiBase = "https://cassette.digital"

  /// Asks the cloud for the account's computer.
  static func fetch(token: String) async -> Answer {
    guard let url = URL(string: "\(apiBase)/api/player/me") else {
      return .failed("Couldn't find your computer. Try again.")
    }
    var request = URLRequest(url: url)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.timeoutInterval = 15

    // A dedicated ephemeral session with CassetteAuthPreservingDelegate, so the Authorization
    // header survives any redirect Vercel may issue before the route handler runs.
    // URLSession.shared drops Authorization on redirect.
    let session = URLSession(
      configuration: .ephemeral,
      delegate: CassetteAuthPreservingDelegate(),
      delegateQueue: nil
    )
    defer { session.finishTasksAndInvalidate() }
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      return .failed("Couldn't reach Cassette. Check your connection and try again.")
    }
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    if code == 404 { return .none }
    guard code == 200 else { return .failed("Couldn't find your computer. Try again.") }

    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let lanHostname = json["lanHostname"] as? String,
          let lanPort = json["lanPort"] as? Int,
          let subsonicUsername = json["subsonicUsername"] as? String,
          let subsonicPassword = json["subsonicPassword"] as? String
    else {
      return .failed("Unexpected response from Cassette. Try again.")
    }

    // 3-param init computes passwordHash via SHA-256 internally. The login keeps the http
    // address as its own (the library is filed under it); the address in use is https when
    // the cloud has the computer's key (CassetteHubTrust, BUG-879).
    let serverUrl = "http://\(lanHostname):\(lanPort)"
    CassetteHubTrust.recordPin(
      (json["lanTlsPin"] as? String).flatMap { $0.isEmpty ? nil : $0 },
      host: lanHostname
    )
    var credentials = LoginCredentials(
      serverUrl: serverUrl,
      username: subsonicUsername,
      password: subsonicPassword,
      backendApi: .subsonic
    )
    credentials.activeBackendServerUrl = CassetteHubTrust.activeAddress(for: serverUrl)
    return .computer(credentials)
  }

  /// The stand-in login for an account with no computer yet: an address that never resolves
  /// (`CassetteSyncStatus.noComputerHost`), so Home reads "Not set up" until the computer
  /// signs in and its real login takes over.
  static func noComputerCredentials() -> LoginCredentials {
    let serverUrl = "http://\(CassetteSyncStatus.noComputerHost):4533"
    var credentials = LoginCredentials(
      serverUrl: serverUrl,
      // `cassette-`, like the logins pairing mints, so Settings treats it as Cassette's own
      // (AccountSettingsView.isCassetteAccount) rather than a Subsonic server's.
      username: "cassette-no-computer",
      password: UUID().uuidString,
      backendApi: .subsonic
    )
    credentials.activeBackendServerUrl = serverUrl
    return credentials
  }

  /// The login check before signing in. The computer only has to answer for its login to be
  /// checked, not for the phone to sign in (BUG-876): away from home, asleep, with the Local
  /// Network question still on screen, or no computer yet, the login is taken as it is. Home,
  /// Radio and previews need no computer, the first library read on this phone needs none
  /// either, and the music comes across the next time the phone reaches it.
  @MainActor
  static func authenticate(
    _ credentials: LoginCredentials,
    meta: MetaManager
  ) async throws -> BackenApiType {
    if CassetteSyncStatus.isNoComputer(serverUrl: credentials.serverUrl) { return .subsonic }
    guard await computerAnswers(credentials.activeBackendServerUrl) else { return .subsonic }
    do {
      return try await meta.backendApi.login(apiType: .subsonic, credentials: credentials)
    } catch AuthenticationError.downloadError, AuthenticationError.requestStatusError {
      // It answered, but not at the address the login check reads (the computer's gateway
      // only passes the music server's own paths): its login stands as handed over.
      return .subsonic
    }
  }

  /// Whether the computer answers on this network within a few seconds. Any reply counts; only
  /// no reply at all means it can't be reached from here right now.
  private static func computerAnswers(_ serverUrl: String) async -> Bool {
    guard let url = URL(string: serverUrl) else { return false }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 4
    config.waitsForConnectivity = false
    let session = URLSession(configuration: config, delegate: CassetteHubTrust.Delegate(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    return (try? await session.data(from: url).1) is HTTPURLResponse
  }
}
