import Foundation
import UIKit
import Cordova

@objc(CDVSystemBarsPlugin)
public class CDVSystemBarsPlugin: CDVPlugin {

    fileprivate static var currentStyle: UIStatusBarStyle = .default
    fileprivate static var isHidden: Bool = false
    fileprivate static var isHomeIndicatorHidden: Bool = false
    fileprivate static var currentAnimation: UIStatusBarAnimation = .fade

    private static let validAnimations: [String: UIStatusBarAnimation] = [
        "NONE": .none,
        "FADE": .fade
    ]
    private static let validStyles: Set<String> = ["DARK", "LIGHT", "DEFAULT"]
    private static let validBars: Set<String> = ["StatusBar", "NavigationBar"]

    public override func pluginInitialize() {
        super.pluginInitialize()
        DispatchQueue.main.async {
            self.viewController?.setNeedsStatusBarAppearanceUpdate()
        }
    }

    @objc(setStyle:)
    func setStyle(_ command: CDVInvokedUrlCommand) {
        let opts = command.argument(at: 0) as? [String: Any] ?? [:]
        let style = (opts["style"] as? String) ?? "DEFAULT"
        let bar = opts["bar"] as? String

        guard CDVSystemBarsPlugin.validStyles.contains(style) else {
            sendError(command, .invalidInput(
                method: .setStyle,
                reason: "'style' must be one of \(Self.validStyleKeys()) (got '\(style)')."
            ))
            return
        }
        if let bar = bar, !CDVSystemBarsPlugin.validBars.contains(bar) {
            sendError(command, .invalidInput(
                method: .setStyle,
                reason: "'bar' must be one of \(Self.validBarKeys()) (got '\(bar)')."
            ))
            return
        }

        // 'bar' is validated but otherwise ignored — Capacitor's iOS setStyle reads only
        // 'style'; the status bar is the only stylable bar on iOS.

        // DARK/LIGHT name the background, not the icons (Capacitor semantics): DARK → light icons.
        let newStyle: UIStatusBarStyle
        switch style {
        case "DARK":  newStyle = .lightContent
        case "LIGHT": newStyle = .darkContent
        default:      newStyle = .default
        }

        applyAppearanceUpdate(for: command) {
            CDVSystemBarsPlugin.currentStyle = newStyle
        }
    }

    @objc(setAnimation:)
    func setAnimation(_ command: CDVInvokedUrlCommand) {
        let opts = command.argument(at: 0) as? [String: Any] ?? [:]
        let animation = (opts["animation"] as? String) ?? "FADE"

        guard let value = CDVSystemBarsPlugin.validAnimations[animation] else {
            sendError(command, .invalidInput(
                method: .setAnimation,
                reason: "'animation' must be one of \(Self.validAnimationKeys()) (got '\(animation)')."
            ))
            return
        }
        DispatchQueue.main.async {
            CDVSystemBarsPlugin.currentAnimation = value
            self.sendOK(command)
        }
    }

    @objc(show:)
    func show(_ command: CDVInvokedUrlCommand) {
        setVisibility(hidden: false, for: command)
    }

    @objc(hide:)
    func hide(_ command: CDVInvokedUrlCommand) {
        setVisibility(hidden: true, for: command)
    }

    // MARK: - Helpers

    // 'StatusBar' (or no bar) drives the status bar; 'NavigationBar' (or no bar) drives
    // the home indicator's auto-hide — iOS has no navigation bar. A per-call 'animation'
    // persists as the current animation. Both behaviors mirror Capacitor's iOS SystemBars.
    private func setVisibility(hidden: Bool, for command: CDVInvokedUrlCommand) {
        let opts = command.argument(at: 0) as? [String: Any] ?? [:]
        let bar = opts["bar"] as? String

        if let bar = bar, !CDVSystemBarsPlugin.validBars.contains(bar) {
            sendError(command, .invalidInput(
                method: hidden ? .hide : .show,
                reason: "'bar' must be one of \(Self.validBarKeys()) (got '\(bar)')."
            ))
            return
        }

        var newAnimation: UIStatusBarAnimation?
        if let raw = opts["animation"] as? String {
            guard let value = CDVSystemBarsPlugin.validAnimations[raw] else {
                sendError(command, .invalidInput(
                    method: hidden ? .hide : .show,
                    reason: "'animation' must be one of \(Self.validAnimationKeys()) (got '\(raw)')."
                ))
                return
            }
            newAnimation = value
        }

        let affectsStatusBar = bar == nil || bar == "StatusBar"
        let affectsHomeIndicator = bar == nil || bar == "NavigationBar"

        applyAppearanceUpdate(for: command) {
            if let newAnimation = newAnimation {
                CDVSystemBarsPlugin.currentAnimation = newAnimation
            }
            if affectsStatusBar {
                CDVSystemBarsPlugin.isHidden = hidden
            }
            if affectsHomeIndicator {
                CDVSystemBarsPlugin.isHomeIndicatorHidden = hidden
            }
        }
    }

    // All static-state writes happen inside the main-thread block — UIKit reads these
    // statics from the preferredStatusBar*/prefersHomeIndicator* overrides.
    private func applyAppearanceUpdate(
        for command: CDVInvokedUrlCommand,
        applyChanges: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            guard let viewController = self.viewController else {
                self.sendError(command, .viewControllerUnavailable)
                return
            }
            applyChanges()
            UIView.animate(withDuration: CDVSystemBarsPlugin.animationDuration()) {
                viewController.setNeedsStatusBarAppearanceUpdate()
            }
            viewController.setNeedsUpdateOfHomeIndicatorAutoHidden()
            self.sendOK(command)
        }
    }

    private func sendOK(_ command: CDVInvokedUrlCommand) {
        commandDelegate.send(
            CDVPluginResult(status: CDVCommandStatus_OK),
            callbackId: command.callbackId
        )
    }

    private func sendError(_ command: CDVInvokedUrlCommand, _ error: OSSystemBarsError) {
        commandDelegate.send(
            CDVPluginResult(status: CDVCommandStatus_ERROR, messageAs: error.toDictionary()),
            callbackId: command.callbackId
        )
    }

    private static func validAnimationKeys() -> String {
        return validAnimations.keys.sorted().joined(separator: ", ")
    }

    private static func validStyleKeys() -> String {
        return validStyles.sorted().joined(separator: ", ")
    }

    private static func validBarKeys() -> String {
        return validBars.sorted().joined(separator: ", ")
    }

    private static func animationDuration() -> TimeInterval {
        switch currentAnimation {
        case .none: return 0
        default:    return 0.25
        }
    }
}

// MARK: - Status-bar overrides

// Cordova's root VC is a CDVViewController; UIKit reads the status-bar overrides from here.
extension CDVViewController {
    open override var preferredStatusBarStyle: UIStatusBarStyle {
        return CDVSystemBarsPlugin.currentStyle
    }

    open override var prefersStatusBarHidden: Bool {
        return CDVSystemBarsPlugin.isHidden
    }

    open override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation {
        return CDVSystemBarsPlugin.currentAnimation
    }

    open override var prefersHomeIndicatorAutoHidden: Bool {
        return CDVSystemBarsPlugin.isHomeIndicatorHidden
    }
}

// On ODC the root VC is CAPBridgeViewController (not a CDVViewController), so it needs
// the same overrides. The guard compiles this only when Capacitor is in the build.
// prefersHomeIndicatorAutoHidden is deliberately NOT overridden here: Capacitor's own
// SystemBars.swift already installs that exact category on CAPBridgeViewController, and
// a second category on the same property would collide nondeterministically.
#if canImport(Capacitor)
import Capacitor

extension CAPBridgeViewController {
    open override var preferredStatusBarStyle: UIStatusBarStyle {
        return CDVSystemBarsPlugin.currentStyle
    }

    open override var prefersStatusBarHidden: Bool {
        return CDVSystemBarsPlugin.isHidden
    }

    open override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation {
        return CDVSystemBarsPlugin.currentAnimation
    }
}
#endif
