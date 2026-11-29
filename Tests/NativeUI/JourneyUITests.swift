import XCTest
import UIKit

/// Adaptive-layout (#264) and guest service-journey (#265, #273) checks that run
/// on both a phone and an iPad simulator in their own CI job
/// (`native-ios-journeys`, scripts/native-smoke/run_journey_ci.py).
///
/// This class lives in the same UI test bundle as StudioSmokeUITests but is
/// never selected by the sharded smoke run: each shard passes explicit
/// `-only-testing:StickDeathInfinityUITests/StudioSmokeUITests/<case>()`
/// selectors, and its receipt gate accepts only that class. The journey job
/// selects only this class.
///
/// The app is the same offline build the smoke shards use (empty public
/// settings, verified by prepare_offline_run.py), so community screens must
/// show their truthful not-configured and sign-in states. Signed-in feed,
/// room, War Room, approval-history and policy-acceptance journeys run
/// natively in Tests/AuthState/ServiceJourneyTests.swift over a local
/// URLProtocol fixture. Screenshots are kept as same-size visual evidence;
/// they are not a pixel-parity claim.
final class JourneyUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    // AX CGRect subtraction can report a 44-point edge as 43.99999999999997.
    // This is numerical noise far below one physical pixel; 42x10 still fails.
    private let hitTargetRoundingEpsilon: CGFloat = 1e-9

    @MainActor private var idiom: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "phone" }
    /// Smallest canvas side that still counts as a usable, uncollapsed canvas.
    @MainActor private var minimumCanvasSide: CGFloat { UIDevice.current.userInterfaceIdiom == .pad ? 300 : 150 }

    // MARK: #264 adaptive layouts

    @MainActor
    func testAdaptiveStudioCanvasToolbarAndFrameTimelineInBothOrientations() throws {
        executionTimeAllowance = 180
        let app = try launchGuestStudio(); defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        let projectName = try createProject(app)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            try rotate(app, to: orientation)
            let canvas = try settledCanvas(app)
            let back = app.buttons["studio.back"]
            XCTAssertTrue(back.exists && back.isHittable, "Back is the editor's persistent navigation control")
            XCTAssertGreaterThanOrEqual(back.frame.width + hitTargetRoundingEpsilon, 44)
            XCTAssertGreaterThanOrEqual(back.frame.height + hitTargetRoundingEpsilon, 44)
            XCTAssertFalse(app.buttons["desktop.menu.sdi"].exists, "The desktop app menu occupies editor canvas space")
            XCTAssertFalse(app.descendants(matching: .any)["desktop.window.studio.title"].firstMatch.exists,
                           "The Projects title bar must be hidden while editing")
            for subject in ["home", "challenges", "studio", "rooms", "profile"] {
                XCTAssertFalse(app.buttons["desktop.nav." + subject].exists,
                               "The optional desktop dock must not cover the editor")
            }
            let toolbar = app.descendants(matching: .any)["studio.toolbar"].firstMatch
            XCTAssertTrue(toolbar.waitForExistence(timeout: 5), "Primary toolbar missing (\(orientation.rawValue))")
            XCTAssertTrue(app.frame.contains(toolbar.frame.insetBy(dx: 1, dy: 1)) || app.frame.intersects(toolbar.frame),
                          "Primary toolbar is off screen")
            let timeline = app.scrollViews["studio.frame-timeline"]
            XCTAssertTrue(timeline.waitForExistence(timeout: 5), "Frame timeline missing")
            XCTAssertTrue(app.frame.intersects(timeline.frame), "Frame timeline is off screen")
            let overlap = timeline.frame.intersection(canvas.frame)
            XCTAssertTrue(overlap.isNull || overlap.width * overlap.height < canvas.frame.width * canvas.frame.height * 0.1,
                          "Frame timeline covers the canvas")
            capture(app, name: "journey-\(idiom)-studio-\(orientation == .portrait ? "portrait" : "landscape")", entireScreen: orientation.isLandscape)
        }
        try rotate(app, to: .portrait)
        app.buttons["studio.back"].tap()
        let library = app.scrollViews["studio.library.scroll"]
        XCTAssertTrue(library.waitForExistence(timeout: 8), "Back did not restore the same Projects window")
        XCTAssertTrue(app.buttons["desktop.menu.sdi"].exists, "Desktop navigation did not return with Projects")
        let project = app.buttons.matching(NSPredicate(format: "label == %@", projectName)).firstMatch
        for _ in 0..<8 where !project.isHittable { library.swipeUp() }
        XCTAssertTrue(project.exists && project.isHittable, "The saved project must be reachable in the restored library")
        capture(app, name: "journey-\(idiom)-projects-after-back")
        project.tap()
        _ = try settledCanvas(app)
        XCTAssertFalse(app.buttons["desktop.menu.sdi"].exists, "Reopening did not restore the full-canvas editor")
        XCTAssertTrue(app.buttons["studio.back"].isHittable)
        capture(app, name: "journey-\(idiom)-studio-reopened-after-back")
    }

    @MainActor
    func testAdaptiveAudioWorkspaceKeepsCanvasAndControlsReachable() throws {
        // iOS 26.2 CI spent ~87s establishing automation and reached the
        // landscape capture at 197s; retain both orientations within 300s.
        executionTimeAllowance = 300
        let app = try launchGuestStudio(); defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        try createProject(app)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            try rotate(app, to: orientation)
            _ = try settledCanvas(app)
            let open = app.buttons["studio.audio.open"]
            XCTAssertTrue(open.waitForExistence(timeout: 5) && open.isHittable, "Audio entry unreachable")
            open.tap()
            var sizes: [String] = []
            for id in ["studio.audio.library.open", "studio.audio.close", "studio.audio.snap", "studio.audio.timelinePlay"] {
                let control = app.buttons[id]
                XCTAssertTrue(control.waitForExistence(timeout: 5), "Missing audio control \(id)")
                XCTAssertTrue(control.isHittable, "Audio control \(id) is not reachable")
                let frame = control.frame
                XCTAssertTrue(app.frame.contains(frame), "Audio control \(id) is clipped")
                sizes.append("\(id) \(frame.width)x\(frame.height) pt")
                if id == "studio.audio.close" || id == "studio.audio.snap" {
                    XCTAssertGreaterThanOrEqual(min(frame.width, frame.height) + hitTargetRoundingEpsilon, 44,
                                                "Audio control \(id) needs a 44 pt touch target; actual \(frame)")
                }
            }
            // Keep the Snap control operable in both orientations and restore
            // its original value before recording the workspace.
            let snap = app.buttons["studio.audio.snap"]
            let originalSnapLabel = snap.label
            XCTAssertTrue(["Snap: ON", "Snap: OFF"].contains(originalSnapLabel))
            let toggledSnapLabel = originalSnapLabel == "Snap: ON" ? "Snap: OFF" : "Snap: ON"
            snap.tap()
            XCTAssertTrue(expectation(for: NSPredicate(format: "label == %@", toggledSnapLabel), evaluatedWith: snap)
                .waitUntilFulfilled(timeout: 5), "Audio snapping did not toggle")
            snap.tap()
            XCTAssertTrue(expectation(for: NSPredicate(format: "label == %@", originalSnapLabel), evaluatedWith: snap)
                .waitUntilFulfilled(timeout: 5), "Audio snapping did not restore")
            let measured = XCTAttachment(string: sizes.joined(separator: "\n"))
            measured.name = "journey-\(idiom)-audio-touch-targets-\(orientation == .portrait ? "portrait" : "landscape")"
            measured.lifetime = .keepAlways
            add(measured)
            XCTAssertEqual(app.staticTexts["studio.audio.clip-count"].label, "0 clips")
            let canvas = app.descendants(matching: .any)["studio.canvas"].firstMatch
            XCTAssertTrue(canvas.exists, "Opening audio removed the canvas")
            XCTAssertGreaterThan(canvas.frame.height, 80, "Audio workspace collapsed the canvas")
            XCTAssertGreaterThan(canvas.frame.width, 80, "Audio workspace collapsed the canvas")
            capture(app, name: "journey-\(idiom)-audio-\(orientation == .portrait ? "portrait" : "landscape")", entireScreen: orientation.isLandscape)
            app.buttons["studio.audio.close"].tap()
            XCTAssertTrue(waitUntilGone(app.buttons["studio.audio.close"]), "Audio workspace did not close")
        }
    }

    @MainActor
    func testAdaptiveOptionsPopoverStaysInsideWindowAndDismisses() throws {
        executionTimeAllowance = 180
        let app = try launchGuestStudio(); defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        try createProject(app)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            try rotate(app, to: orientation)
            let canvas = try settledCanvas(app)
            let before = canvas.frame
            try railControl("studio.tool.pencil", app: app).tap()
            let popup = app.descendants(matching: .any)["studio.tool-settings"].firstMatch
            XCTAssertTrue(popup.waitForExistence(timeout: 10), "Options popup did not open")
            XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(popup.frame), "Options popup extends outside the window")
            let close = app.buttons["studio.tool-settings.close"]
            XCTAssertTrue(close.isHittable && min(close.frame.width, close.frame.height) + hitTargetRoundingEpsilon >= 44, "Popup close unreachable")
            capture(app, name: "journey-\(idiom)-options-\(orientation == .portrait ? "portrait" : "landscape")", entireScreen: orientation.isLandscape)
            close.tap()
            XCTAssertTrue(waitUntilGone(popup), "Options popup did not dismiss")
            let after = try settledCanvas(app)
            XCTAssertEqual(after.frame, before, "Opening and dismissing options moved the canvas")
        }
    }

    @MainActor
    func testMirrorMenuChoicesAccessibilityAndOlderSystemFallback() throws {
        executionTimeAllowance = 420
        let app = try launchGuestStudio()
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        try createProject(app)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            try rotate(app, to: orientation)
            _ = try settledCanvas(app)
            try railControl("studio.tool.pencil", app: app).tap()
            let popup = app.descendants(matching: .any)["studio.tool-settings"].firstMatch
            XCTAssertTrue(popup.waitForExistence(timeout: 10))
            let mirror = app.buttons["studio.drawing.mirror"]
            let options = popup.scrollViews.firstMatch
            let side = orientation == .portrait ? "portrait" : "landscape"
            var revealFrames: [String] = []
            for attempt in 0..<12 {
                let scrollExists = options.exists
                let scrollID = scrollExists ? options.identifier : "<missing>"
                let viewport = scrollExists
                    ? options.frame.intersection(popup.frame).intersection(app.frame) : CGRect.null
                let target = mirror.exists ? mirror.frame : CGRect.null
                let fullyVisible = target.width > 0 && target.height > 0
                    && viewport.width > 0 && viewport.height > 0
                    && viewport.insetBy(dx: -hitTargetRoundingEpsilon, dy: -hitTargetRoundingEpsilon).contains(target)
                revealFrames.append("attempt=\(attempt);scroll=\(scrollID);viewport=\(viewport);mirror=\(target);visible=\(fullyVisible)")
                if fullyVisible && mirror.isHittable { break }
                guard viewport.width > 0 && viewport.height > 0 else { break }
                // Full flicks overshot this 98 pt viewport in the hosted run.
                // Keep both endpoints in its middle, measure toward the target,
                // and hold before release so the pan does not add momentum.
                guard !fullyVisible, target.width > 0, target.height > 0,
                      target.width <= viewport.width, target.height <= viewport.height else { break }
                let deltaY = viewport.midY - target.midY
                let travel = min(abs(deltaY), viewport.height * 0.4)
                guard travel > 0 else { break }
                let direction: CGFloat = deltaY < 0 ? -1 : 1
                let start = CGPoint(x: viewport.midX, y: viewport.midY - direction * travel / 2)
                let end = CGPoint(x: start.x, y: start.y + direction * travel)
                let bounds = app.frame
                guard bounds.width > 0 && bounds.height > 0 else { break }
                let from = app.coordinate(withNormalizedOffset: CGVector(
                    dx: (start.x - bounds.minX) / bounds.width,
                    dy: (start.y - bounds.minY) / bounds.height))
                let to = app.coordinate(withNormalizedOffset: CGVector(
                    dx: (end.x - bounds.minX) / bounds.width,
                    dy: (end.y - bounds.minY) / bounds.height))
                revealFrames.append("drag=\(start)->\(end);travel=\(travel)")
                from.press(forDuration: 0.1, thenDragTo: to,
                           withVelocity: .slow, thenHoldForDuration: 0.25)
            }
            let viewport = options.exists
                ? options.frame.intersection(popup.frame).intersection(app.frame) : CGRect.null
            let target = mirror.exists ? mirror.frame : CGRect.null
            let fullyVisible = target.width > 0 && target.height > 0
                && viewport.width > 0 && viewport.height > 0
                && viewport.insetBy(dx: -hitTargetRoundingEpsilon, dy: -hitTargetRoundingEpsilon).contains(target)
            if !fullyVisible || !mirror.isHittable {
                revealFrames.append("final viewport=\(viewport);mirror=\(target);visible=\(fullyVisible)")
                let diagnostic = XCTAttachment(string: revealFrames.joined(separator: "\n"))
                diagnostic.name = "native-mirror-reveal-frames-" + side
                diagnostic.lifetime = .keepAlways
                add(diagnostic)
                capture(app, name: "native-mirror-reveal-failed-" + side, entireScreen: true)
            }
            XCTAssertTrue(mirror.isHittable, "Mirror trigger must be reachable in Pencil options")
            XCTAssertTrue(fullyVisible, "Mirror must be fully inside its visible options viewport")
            XCTAssertEqual(mirror.label, "Mirror")
            XCTAssertEqual(mirror.value as? String, "Off", "New project must default to Mirror Off")
            XCTAssertGreaterThanOrEqual(min(mirror.frame.width, mirror.frame.height) + hitTargetRoundingEpsilon, 44,
                                            "Mirror needs a 44 pt touch target; actual \(mirror.frame)")
            XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(popup.frame))
            capture(app, name: "native-font-pencil-mirror-\(side)", entireScreen: true)
            var measured = ["orientation=\(side)", "os=\(ProcessInfo.processInfo.operatingSystemVersionString)",
                            "window=\(app.frame)", "popup=\(popup.frame)", "mirror=\(mirror.frame)",
                            "label=\(mirror.label)", "value=\(mirror.value as? String ?? "nil")"]
            if let cg = XCUIScreen.main.screenshot().image.cgImage {
                measured.append("screenshotPixels=\(cg.width)x\(cg.height)")
            }
            for selected in ["Vertical", "Horizontal", "Both", "Off"] {
                mirror.tap()
                for title in ["Off", "Vertical", "Horizontal", "Both"] {
                    let choice = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
                    let available = choice.waitForExistence(timeout: 5) && choice.isHittable
                    if !available {
                        let diagnostic = XCTAttachment(string: app.debugDescription)
                        diagnostic.name = "native-mirror-choice-unavailable-" + side + "-" + title
                        diagnostic.lifetime = .keepAlways
                        add(diagnostic)
                        capture(app, name: "native-mirror-choice-unavailable-" + side + "-" + title, entireScreen: true)
                    }
                    XCTAssertTrue(available, "Missing native Mirror choice: \(title)")
                }
                capture(app, name: "native-mirror-menu-\(side)-select-\(selected)", entireScreen: true)
                app.buttons.matching(NSPredicate(format: "label == %@", selected)).firstMatch.tap()
                XCTAssertEqual(mirror.value as? String, selected, "Mirror selection did not update its AX value")
                XCTAssertTrue(popup.exists, "Choosing a Mirror mode dismissed its options context")
                measured.append("selected=\(selected);value=\(mirror.value as? String ?? "nil")")
            }
            let attachment = XCTAttachment(string: measured.joined(separator: "\n"))
            attachment.name = "native-mirror-measurements-\(side)"; attachment.lifetime = .keepAlways; add(attachment)
            app.buttons["studio.tool-settings.close"].tap()
            XCTAssertTrue(waitUntilGone(popup), "Pencil options did not dismiss after changing Mirror")
            _ = try settledCanvas(app)
        }
        // On iOS 18.6 the actual production availability branch must stay disabled.
        // This route only checks the truthful fallback and leaves generation uninvoked.
        try rotate(app, to: .portrait)
        try studioCommand("studio.menu.open", in: app).tap()
        let spatter = app.buttons["studio.spatter.open"]
        for _ in 0..<6 where !spatter.isHittable { app.scrollViews["studio.menu.scroll"].swipeUp(velocity: .slow) }
        XCTAssertTrue(spatter.isHittable); spatter.tap()
        let local = app.buttons["spatter.studio.local-motion"]
        XCTAssertTrue(local.waitForExistence(timeout: 8) && local.isHittable); local.tap()
        let generate = app.buttons["spatter.ondevice.generate"]
        let scroll = app.scrollViews["spatter.motion.scroll"]
        for _ in 0..<24 {
            if generate.exists && scroll.frame.intersects(generate.frame) { break }
            scroll.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(generate.exists, "Actual on-device composer is missing")
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26 {
            XCTAssertFalse(generate.isEnabled, "Older systems must not attempt model generation")
            let unavailable = app.staticTexts["On-device generation requires iOS 26 and an available Apple Intelligence model. Local instructions still work."]
            XCTAssertTrue(unavailable.exists, "Older systems must explain that local instructions remain available")
        }
        let availability = XCTAttachment(string: "os=\(ProcessInfo.processInfo.operatingSystemVersionString)\ngenerateEnabled=\(generate.isEnabled)\n" + app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("on-device") || $0.contains("Apple Intelligence") }.joined(separator: "\n"))
        availability.name = "native-ondevice-availability"; availability.lifetime = .keepAlways; add(availability)
        XCTAssertTrue(app.textViews["spatter.motion.input"].exists, "The existing editable local instruction route must remain present")
        capture(app, name: "native-ios18-ondevice-unavailable-local-fallback", entireScreen: true)
    }

    // MARK: #265 guest journeys and #273 onboarding

    @MainActor
    func testGuestFeedRoomsAndWarRoomShowTruthfulUnconfiguredStates() throws {
        executionTimeAllowance = 180
        let app = try launchAtWelcome(); defer { app.terminate() }
        try tapWelcomeAction("welcome.guest", in: app)
        try waitForButton("Skip Tutorial", in: app).tap()
        let notConfigured = NSPredicate(format: "label CONTAINS %@", "not configured in this build")
        try openDesktopSubject("home", in: app)
        XCTAssertTrue(app.buttons["feed.home.sign-in"].waitForExistence(timeout: 5), "Feed must ask a guest to sign in")
        XCTAssertTrue(app.staticTexts.matching(notConfigured).firstMatch.exists, "Feed must say services are not configured")
        XCTAssertFalse(app.descendants(matching: .any)["feed.card"].exists, "No feed card may appear without a service")
        capture(app, name: "journey-\(idiom)-feed-guest")
        try openDesktopSubject("profile", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["profile.identity"].firstMatch.waitForExistence(timeout: 5), "Guest Profile identity must appear")
        _ = try desktopButton("profile.sign-in", in: app,
                              deadline: ProcessInfo.processInfo.systemUptime + 10)
        capture(app, name: "journey-\(idiom)-profile-guest")
        try openDesktopSubject("rooms", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["rooms.not-configured"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["rooms.sign-in"].exists, "Rooms must ask a guest to sign in")
        XCTAssertFalse(app.descendants(matching: .any)["rooms.browser.room"].exists, "No room may appear without a service")
        capture(app, name: "journey-\(idiom)-rooms-guest")
        let warRoom = app.descendants(matching: .any)["rooms.warRoom"].firstMatch
        for _ in 0..<3 where !warRoom.isHittable { app.swipeUp() }
        XCTAssertTrue(warRoom.isHittable, "War Room entry unreachable")
        warRoom.tap()
        XCTAssertTrue(app.descendants(matching: .any)["warRoom.screen"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(notConfigured).firstMatch.exists, "War Room must say services are not configured")
        XCTAssertFalse(app.staticTexts["warRoom.match.result"].exists, "No invented result may appear")
        XCTAssertFalse(app.buttons["warRoom.match.play-left"].exists, "No invented matchup may appear")
        capture(app, name: "journey-\(idiom)-war-room-guest")
    }

    @MainActor
    func testGuidePolicyStepIsTruthfulWithoutServicesAndNeverBlocksStudio() throws {
        executionTimeAllowance = 180
        let app = try launchAtWelcome(); defer { app.terminate() }
        try tapWelcomeAction("welcome.guide", in: app)
        XCTAssertTrue(app.staticTexts["onboarding.position"].waitForExistence(timeout: 5))
        app.buttons["onboarding.dot.4"].tap()
        XCTAssertEqual(app.staticTexts["onboarding.position"].label, "5 of 5")
        let state = app.descendants(matching: .any)["onboarding.policies.not-configured"].firstMatch
        for _ in 0..<3 where !state.exists { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(state.waitForExistence(timeout: 5), "Offline build must state that acceptance is unavailable")
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.policies.terms"].firstMatch.exists, "Terms link missing")
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.policies.privacy"].firstMatch.exists, "Privacy link missing")
        XCTAssertFalse(app.buttons["onboarding.policies.accept"].exists, "Nothing may be accepted without a configured service")
        capture(app, name: "journey-\(idiom)-guide-policies")
        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.isHittable, "Open Studio must stay reachable")
        next.tap()
        capture(app, name: "journey-\(idiom)-guide-after-open-studio")
        try waitForButton("Skip Tutorial", in: app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["studio.library"].firstMatch.waitForExistence(timeout: 8),
                      "The policy step blocked Studio")
    }

    // MARK: Helpers (file-private; StudioSmokeUITests keeps its own)

    @MainActor private func launchAtWelcome() throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        XCTAssertEqual(env["SDI_SMOKE_OFFLINE_PREFLIGHT"], "1", "Run the built-app configuration preflight before launching")
        let source = try XCTUnwrap(env["SDI_SMOKE_SOURCE_COMMIT"])
        XCTAssertNotNil(source.range(of: "^[0-9a-f]{40}$", options: .regularExpression))
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(bundleIdentifier: "com.willisbmb.StickDeathInfinity")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-sdi.guest.chosen.v1", "NO", "-tutorial_completed", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["welcome.guest"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor private func launchGuestStudio() throws -> XCUIApplication {
        let app = try launchAtWelcome()
        try tapWelcomeAction("welcome.guest", in: app)
        try waitForButton("Skip Tutorial", in: app).tap()
        try openDesktopSubject("studio", in: app)
        return app
    }

    /// Exercise the primary native navigation without relying on the optional dock.
    /// These existing full-page journeys use real maximize controls so persisted
    /// desktop placements cannot change their editor and sheet geometry.
    @MainActor
    private func openDesktopSubject(_ subject: String, in app: XCUIApplication) throws {
        // Each native menu transition retains a bounded ten-second readiness
        // allowance. Hosted iOS 26 automation consumed the former shared budget
        // before an existing size button received its first hittability poll.
        try desktopButton("desktop.menu.subjects", in: app,
                          deadline: ProcessInfo.processInfo.systemUptime + 10).tap()
        try desktopButton("desktop.open." + subject, in: app,
                          deadline: ProcessInfo.processInfo.systemUptime + 10).tap()
        try maximizeDesktopSubject(subject, in: app)
    }

    @MainActor
    private func maximizeDesktopSubject(_ subject: String, in app: XCUIApplication,
                                        deadline: TimeInterval = ProcessInfo.processInfo.systemUptime + 10) throws {
        let prefix = "desktop.window." + subject
        let maximize = app.buttons[prefix + ".maximize"]
        let restored = app.buttons[prefix + ".restore-size"]
        let available = NSPredicate { _, _ in maximize.exists || restored.exists }
        XCTAssertTrue(expectation(for: available, evaluatedWith: nil)
            .waitUntilFulfilled(timeout: max(0, deadline - ProcessInfo.processInfo.systemUptime)),
            "Missing native subject size control: " + subject)
        if maximize.exists {
            try desktopButton(prefix + ".maximize", in: app, deadline: deadline).tap()
        }
        _ = try desktopButton(prefix + ".restore-size", in: app, deadline: deadline)
    }

    @MainActor
    private func desktopButton(_ identifier: String, in app: XCUIApplication,
                               deadline: TimeInterval) throws -> XCUIElement {
        let element = app.buttons[identifier]
        XCTAssertTrue(element.waitUntilPresent(timeout: max(0, deadline - ProcessInfo.processInfo.systemUptime)),
            "Missing native button: " + identifier)
        XCTAssertTrue(expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: element)
            .waitUntilFulfilled(timeout: max(0, deadline - ProcessInfo.processInfo.systemUptime)),
            "Native button is not reachable: " + identifier)
        return element
    }

    @MainActor private func tapWelcomeAction(_ identifier: String, in app: XCUIApplication) throws {
        let action = app.buttons[identifier]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        let content = app.scrollViews["welcome.content"]
        for _ in 0..<3 where !action.isHittable { content.swipeUp() }
        XCTAssertTrue(action.isHittable)
        action.tap()
    }

    @MainActor @discardableResult
    private func waitForButton(_ label: String, in app: XCUIApplication, timeout: TimeInterval = 10) throws -> XCUIElement {
        let element = app.buttons.matching(NSPredicate(format: "label == %@ OR label ENDSWITH %@", label, ", " + label)).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing native button: \(label)")
        let hittable = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: timeout), .completed, "Native button is not reachable: \(label)")
        return element
    }

    /// Resolve a real project command through Back's primary-action Menu. A
    /// normal Back tap would save and leave Studio, so it is never used here.
    @MainActor private func studioCommand(_ identifier: String, in app: XCUIApplication,
                                          timeout: TimeInterval = 5) throws -> XCUIElement {
        let command = app.buttons[identifier]
        if command.exists && command.isHittable { return command }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let back = app.buttons["studio.back"]
        let backReady = expectation(for: NSPredicate(format: "exists == true AND hittable == true"), evaluatedWith: back)
        XCTAssertTrue(backReady.waitUntilFulfilled(timeout: max(0, deadline - ProcessInfo.processInfo.systemUptime)),
                      "Back must be reachable to open Studio commands")
        guard back.exists && back.isHittable else { throw NSError(domain: "NativeStudioCommand", code: 1) }
        back.press(forDuration: 0.6)
        let ready = expectation(for: NSPredicate(format: "exists == true AND hittable == true"), evaluatedWith: command)
        XCTAssertTrue(ready.waitUntilFulfilled(timeout: max(0, deadline - ProcessInfo.processInfo.systemUptime)),
                      "Back hold menu did not expose " + identifier)
        guard command.exists && command.isHittable else { throw NSError(domain: "NativeStudioCommand", code: 2) }
        return command
    }

    @MainActor @discardableResult private func createProject(_ app: XCUIApplication) throws -> String {
        let library = app.descendants(matching: .any)["studio.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 8), "Studio library missing")
        let create = app.buttons["studio.new-project"]
        XCTAssertTrue(create.waitForExistence(timeout: 5)); create.tap()
        let name = app.textFields["studio.project-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap()
        let projectName = "Journey \(UUID().uuidString.prefix(8))"
        name.typeText(projectName + "\n")
        let confirm = app.buttons["studio.create-project"]
        let scroll = app.scrollViews["studio.library.scroll"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        for _ in 0..<8 where !(confirm.isHittable && !app.keyboards.firstMatch.exists) { scroll.swipeUp() }
        XCTAssertTrue(confirm.isHittable, "Create must be reachable")
        confirm.tap()
        return projectName
    }

    @MainActor private func rotate(_ app: XCUIApplication, to orientation: UIDeviceOrientation) throws {
        XCUIDevice.shared.orientation = orientation
        let landscape = orientation.isLandscape
        let settled = NSPredicate { _, _ in (app.frame.width > app.frame.height) == landscape }
        let wait = expectation(for: settled, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 8), .completed, "Window did not reach orientation \(orientation.rawValue)")
    }

    /// Waits for unchanged canvas geometry for one second, then requires a
    /// usable size. A canvas narrower than the idiom's minimum is a collapse.
    @MainActor private func settledCanvas(_ app: XCUIApplication) throws -> XCUIElement {
        let canvas = app.descendants(matching: .any)["studio.canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 8), "Canvas missing")
        var last = CGRect.null, since = Date()
        let stable = NSPredicate { _, _ in
            let frame = canvas.frame
            guard frame.width > 80, frame.height > 80 else { since = Date(); return false }
            if frame != last { last = frame; since = Date(); return false }
            return Date().timeIntervalSince(since) >= 1
        }
        let wait = expectation(for: stable, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 10), .completed, "Canvas geometry did not settle")
        let visible = canvas.frame.intersection(app.frame)
        // The canvas aspect-fits the project document, so a portrait document in
        // a short landscape phone stage is narrow by design (the 2026-10-20 run
        // measured 108 x 192 pt filling the whole stage height). A collapse is a
        // short long side, or a canvas that fills neither axis of the space the
        // docked toolbar leaves.
        XCTAssertGreaterThanOrEqual(max(visible.width, visible.height), minimumCanvasSide,
                                    "Canvas collapsed to \(visible.size) on \(idiom)")
        let available = availableCanvasArea(app)
        XCTAssertTrue(visible.width >= available.width * 0.75 || visible.height >= available.height * 0.75,
                      "Canvas \(visible.size) does not fill the available \(available) on \(idiom)")
        return canvas
    }

    /// The stage minus the side the primary toolbar occupies (a vertical rail
    /// docks beside the canvas; a horizontal rail sits above it).
    @MainActor private func availableCanvasArea(_ app: XCUIApplication) -> CGSize {
        let stage = app.descendants(matching: .any)["studio.toolbar.stage"].firstMatch
        XCTAssertTrue(stage.exists, "Studio stage missing")
        let bounds = stage.frame.intersection(app.frame)
        let rail = app.descendants(matching: .any)["studio.toolbar"].firstMatch
        guard rail.exists else { return bounds.size }
        let railFrame = rail.frame.intersection(bounds)
        guard !railFrame.isNull else { return bounds.size }
        return railFrame.height > railFrame.width
            ? CGSize(width: max(0, bounds.width - railFrame.width), height: bounds.height)
            : CGSize(width: bounds.width, height: max(0, bounds.height - railFrame.height))
    }

    /// Scrolls the snapping toolbar until the control is fully visible and hittable.
    @MainActor private func railControl(_ id: String, app: XCUIApplication) throws -> XCUIElement {
        let rail = app.descendants(matching: .any)["studio.toolbar"].firstMatch
        let element = app.buttons[id], scroll = rail.scrollViews.firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: 5) && scroll.exists, "Toolbar missing")
        let vertical = rail.value as? String == "Vertical"
        for attempt in 0..<12 {
            let viewport = scroll.frame.insetBy(dx: 1, dy: 1)
            if element.exists, viewport.contains(element.frame), element.isHittable { return element }
            let forward = attempt < 6
            let end = forward ? 0.2 : 0.8
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset:
                    CGVector(dx: vertical ? 0.5 : end, dy: vertical ? end : 0.5)),
                    withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        XCTFail("Toolbar control unreachable: " + id)
        throw NSError(domain: "JourneyUITests", code: 1)
    }

    @MainActor private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }

    @MainActor private func capture(_ app: XCUIApplication, name: String, entireScreen: Bool = false) {
        // Application-scoped captures can crop a rotated Simulator window even
        // after the orientation and canvas geometry assertions have settled.
        let screenshot = entireScreen ? XCUIScreen.main.screenshot() : app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension XCTestExpectation {
    func waitUntilFulfilled(timeout: TimeInterval) -> Bool {
        XCTWaiter.wait(for: [self], timeout: timeout) == .completed
    }
}

// The recorded 5a6963a failure spent a one-second initial XCTest poll on
// already-present controls. Keep the same bounded wait for absent controls;
// presence alone does not replace any existing hittability/geometry assertion.
private extension XCUIElement {
    @MainActor func waitUntilPresent(timeout: TimeInterval) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        if exists { return true }
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        return remaining > 0 && waitForExistence(timeout: remaining)
    }
}
