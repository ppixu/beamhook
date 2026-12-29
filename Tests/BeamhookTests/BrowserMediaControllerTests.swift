import XCTest
import CoreServices
import BeamhookKit
@testable import Beamhook

final class BrowserMediaControllerTests: XCTestCase {
    private func makeController<T: BrowserScriptExecuting & ChromiumTabEvaluating>(
        _ executor: T
    ) -> BrowserMediaController {
        BrowserMediaController(executor: executor, tabEvaluator: executor,
                               resolveTarget: { ChromiumTarget(browser: $0, processID: 1234) })
    }

    func testCandidateIdentitySurvivesTabReordering() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let sourceID = "550e8400-e29b-41d4-a716-446655440000"

        executor.output = scanOutput(window: 1, tab: 2, sourceID: sourceID)
        let first = controller.scan(.chrome).candidates.first
        executor.output = scanOutput(window: 4, tab: 9, sourceID: sourceID)
        let reordered = controller.scan(.chrome).candidates.first

        XCTAssertEqual(first?.id, reordered?.id)
        XCTAssertEqual(first?.id, "chrome:\(sourceID)")
        XCTAssertEqual(first?.windowIndex, 1)
        XCTAssertEqual(first?.tabIndex, 2)
        XCTAssertEqual(reordered?.windowIndex, 4)
        XCTAssertEqual(reordered?.tabIndex, 9)
    }

    func testInvalidPageSuppliedSourceIdentityIsRejected() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = scanOutput(window: 1, tab: 1,
                                     sourceID: "'; do shell script \"bad\"; '")

        XCTAssertTrue(controller.scan(.safari).candidates.isEmpty)
    }

    func testSelectionResolvesSourceIdentityInsideBrowser() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let candidate = makeCandidate()

        XCTAssertTrue(controller.select(candidate))

        let script = try? XCTUnwrap(executor.scripts.last)
        XCTAssertTrue(script?.contains(candidate.sourceID) == true)
        XCTAssertTrue(script?.contains("repeat with browserWindow in windows") == true)
        XCTAssertFalse(script?.contains("set targetTab to tab") == true)
    }

    func testVolumeWriteResolvesSourceIdentityInsideBrowser() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let candidate = makeCandidate()

        XCTAssertTrue(controller.setVolume(75, for: candidate))

        let script = try? XCTUnwrap(executor.scripts.last)
        XCTAssertTrue(script?.contains(candidate.sourceID) == true)
        XCTAssertTrue(script?.contains("x.volume = 75 / 100") == true)
        XCTAssertTrue(script?.contains("set candidateTab to tab 9 of window 4") == true)
        XCTAssertTrue(script?.contains("targetFound is false") == true)
    }

    func testPlayPauseResolvesExactSourceIdentityInsideBrowser() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let candidate = makeCandidate()

        XCTAssertTrue(controller.togglePlayPause(candidate))

        let script = try? XCTUnwrap(executor.scripts.last)
        XCTAssertTrue(script?.contains(candidate.sourceID) == true)
        XCTAssertTrue(script?.contains("repeat with browserWindow in windows") == true)
        XCTAssertTrue(script?.contains("set candidateTab to tab 9 of window 4") == true)
        XCTAssertTrue(script?.contains("if targetFound then") == true)
        let cachedLookup = script?.range(of: "set candidateTab to tab 9 of window 4")
        let fallbackLookup = script?.range(of: "repeat with browserWindow in windows")
        XCTAssertNotNil(cachedLookup)
        XCTAssertNotNil(fallbackLookup)
        if let cachedLookup, let fallbackLookup {
            XCTAssertLessThan(cachedLookup.lowerBound, fallbackLookup.lowerBound)
        }
        XCTAssertTrue(script?.contains("p.el.pause()") == true)
        XCTAssertTrue(script?.contains("p.el.play()") == true)
        XCTAssertFalse(script?.contains("set targetTab to tab") == true)
    }

    func testPlaybackStateReadsExactSourceIdentity() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let candidate = makeCandidate()

        executor.output = "PLAYING"
        XCTAssertEqual(controller.isPlaying(candidate), true)
        executor.output = "PAUSED"
        XCTAssertEqual(controller.isPlaying(candidate), false)

        let script = try? XCTUnwrap(executor.scripts.last)
        XCTAssertTrue(script?.contains(candidate.sourceID) == true)
        XCTAssertTrue(script?.contains("set candidateTab to tab 9 of window 4") == true)
        XCTAssertTrue(script?.contains("repeat with browserWindow in windows") == true)
        let cachedLookup = script?.range(of: "set candidateTab to tab 9 of window 4")
        let fallbackLookup = script?.range(of: "repeat with browserWindow in windows")
        XCTAssertNotNil(cachedLookup)
        XCTAssertNotNil(fallbackLookup)
        if let cachedLookup, let fallbackLookup {
            XCTAssertLessThan(cachedLookup.lowerBound, fallbackLookup.lowerBound)
        }
    }

    func testPlaybackStateReturnsNilWhenExactSourceCannotBeRead() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = "NO"

        XCTAssertNil(controller.isPlaying(makeCandidate()))

        executor.succeeds = false
        XCTAssertNil(controller.isPlaying(makeCandidate()))
    }

    func testTargetedSafariPlaybackStateAppleScriptCompiles() throws {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = "PLAYING"

        XCTAssertEqual(controller.isPlaying(makeCandidate(browser: .safari)), true)

        let source = try XCTUnwrap(executor.scripts.last)
        let script = try XCTUnwrap(NSAppleScript(source: source))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), "\(error ?? [:])")
    }

    func testNextAndPreviousUseValidatedCachedTarget() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let candidate = makeCandidate()

        XCTAssertTrue(controller.perform(.next, on: candidate))
        XCTAssertTrue(executor.scripts.last?.contains(".ytp-next-button") == true)
        XCTAssertTrue(executor.scripts.last?.contains(
            "set candidateTab to tab 9 of window 4"
        ) == true)

        XCTAssertTrue(controller.perform(.previous, on: candidate))
        XCTAssertTrue(executor.scripts.last?.contains(".ytp-prev-button") == true)
    }

    func testTargetedSafariActionAppleScriptCompiles() throws {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)

        XCTAssertTrue(controller.togglePlayPause(makeCandidate(browser: .safari)))

        let source = try XCTUnwrap(executor.scripts.last)
        let script = try XCTUnwrap(NSAppleScript(source: source))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), "\(error ?? [:])")
    }

    func testFocusResolvesSourceIdentityInsideBrowser() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let candidate = makeCandidate()

        XCTAssertTrue(controller.focus(candidate))

        let script = try? XCTUnwrap(executor.scripts.last)
        // Focus must be aimed by the page-owned identity, never by the cached
        // position alone: raising the wrong tab is a visible, focus-stealing
        // mistake, and the cache is stale the moment a tab moves.
        XCTAssertTrue(script?.contains(candidate.sourceID) == true)
        XCTAssertTrue(script?.contains("repeat with browserWindow in windows") == true)
        XCTAssertTrue(script?.contains("targetFound is false") == true)
    }

    func testFocusRaisesTheMatchingTabAndItsWindow() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)

        XCTAssertTrue(controller.focus(makeCandidate(browser: .safari)))
        let safari = try? XCTUnwrap(executor.scripts.last)
        XCTAssertTrue(safari?.contains("set current tab of browserWindow") == true)
        XCTAssertTrue(safari?.contains("set index of browserWindow to 1") == true)

        XCTAssertTrue(controller.focus(makeCandidate(browser: .chrome)))
        let chrome = try? XCTUnwrap(executor.scripts.last)
        XCTAssertTrue(chrome?.contains("set active tab index of browserWindow") == true)
        XCTAssertTrue(chrome?.contains("set index of browserWindow to 1") == true)
    }

    func testSafariFocusAppleScriptCompiles() throws {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)

        XCTAssertTrue(controller.focus(makeCandidate(browser: .safari)))

        let source = try XCTUnwrap(executor.scripts.last)
        let script = try XCTUnwrap(NSAppleScript(source: source))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), "\(error ?? [:])")
    }

    func testChromiumFocusAppleScriptCompiles() throws {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)

        XCTAssertTrue(controller.focus(makeCandidate(browser: .brave)))

        let source = try XCTUnwrap(executor.scripts.last)
        let script = try XCTUnwrap(NSAppleScript(source: source))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), "\(error ?? [:])")
    }

    // MARK: - Frozen Chromium tabs

    func testChromiumScanAsksEveryTabAtOnce() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102"), (2, 1, "103")])
        let controller = makeController(executor)

        let scan = controller.scan(.chrome)

        // Chrome answers a frozen tab never, so each one waits out its timeout.
        // Asked one after another, a window of frozen tabs took minutes.
        XCTAssertEqual(executor.batches.map(\.count), [3])
        XCTAssertTrue(scan.injectionAvailable)
        XCTAssertEqual(Set(scan.candidates.map(\.tabIndex)), [1, 2])
        XCTAssertEqual(scan.candidates.count, 3)
    }

    func testChromiumScanAsksTabsWithoutTheAppleScriptInterpreter() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102")])
        let controller = makeController(executor)

        _ = controller.scan(.chrome)

        // Scripts running at once inside the interpreter corrupted 1.5.3's heap.
        // They also queue behind every row's own script, so a scan runs none.
        XCTAssertTrue(executor.scripts.isEmpty)
        XCTAssertEqual(executor.evaluations, 2)
    }

    func testSafariScanAsksEveryTabAtOnceWithoutTheAppleScriptInterpreter() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "1"), (1, 2, "2"), (3, 1, "1")])
        let controller = makeController(executor)

        let scan = controller.scan(.safari)

        XCTAssertTrue(scan.injectionAvailable)
        XCTAssertEqual(scan.candidates.map(\.windowIndex), [1, 1, 3])
        XCTAssertTrue(executor.scripts.isEmpty)
        XCTAssertEqual(executor.batches.map(\.count), [3])
    }

    func testScanFallsBackToAScriptWhenTheListingEventIsNotUnderstood() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102")])
        executor.listsTabsByEvent = false
        let controller = makeController(executor)

        XCTAssertEqual(controller.scan(.arc).candidates.count, 2)
        XCTAssertEqual(executor.scripts.count, 1)
    }

    func testTabListReplyKeepsWindowPositions() {
        func list(_ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
            let result = NSAppleEventDescriptor.list()
            for (index, item) in items.enumerated() { result.insert(item, at: index + 1) }
            return result
        }
        let text = NSAppleEventDescriptor.init(string:)
        let missing = NSAppleEventDescriptor(typeCode: fourCharCode("msng"))

        // A window without tabs still counts, or later windows would shift.
        XCTAssertEqual(AppleEventTabEvaluator.tabIDs(
            fromReply: list([list([text("11"), text("12")]), list([]), missing, list([text("41")])])),
            [["11", "12"], [], [], ["41"]])
        XCTAssertEqual(AppleEventTabEvaluator.tabIDs(fromReply: list([])), [])
        XCTAssertNil(AppleEventTabEvaluator.tabIDs(fromReply: list([text("11")])))
        XCTAssertNil(AppleEventTabEvaluator.tabIDs(fromReply: text("11")))
    }

    func testBatchMatchesRepliesToTheirEvents() throws {
        let server = try EchoServer(silent: [])
        defer { server.stop() }

        let replies = AppleEventBatch.replies(to: (1...40).map(server.event), timeout: 5)

        XCTAssertEqual(replies.map(EchoServer.text), (1...40).map { "\($0)" })
    }

    func testBatchGivesTabsKnownToBeSilentOnlyTheGracePeriod() throws {
        let server = try EchoServer(silent: ["2"])
        defer { server.stop() }

        let start = Date()
        let replies = AppleEventBatch.replies(to: (1...3).map(server.event), unlikely: [false, true, true],
                                              timeout: 5, grace: 0.2)

        // The third was silent last time and has revived since.
        XCTAssertEqual(replies.map(EchoServer.text), ["1", nil, "3"])
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testBatchWaitsOutTheTimeoutForAnUnexpectedlySilentTab() throws {
        let server = try EchoServer(silent: ["1"])
        defer { server.stop() }

        let start = Date()
        let replies = AppleEventBatch.replies(to: (1...2).map(server.event), timeout: 0.4, grace: 0.1)

        XCTAssertEqual(replies.map(EchoServer.text), [nil, "2"])
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.35)
    }

    func testExecuteEventUsesSafarisDoJavaScript() throws {
        let target = ChromiumTarget(browser: .safari, processID: 42)
        let event = AppleEventTabEvaluator.executeEvent("1 + 1", in: target, window: 2, tab: 3)

        XCTAssertEqual(event.eventClass, fourCharCode("sfri"))
        XCTAssertEqual(event.eventID, fourCharCode("dojs"))
        XCTAssertEqual(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue, "1 + 1")
        let tab = try XCTUnwrap(specifier(event.paramDescriptor(forKeyword: fourCharCode("dcnm"))))
        XCTAssertEqual(tab.desiredClass, fourCharCode("bTab"))
        XCTAssertEqual(tab.index, 3)
        XCTAssertEqual(try XCTUnwrap(specifier(tab.container)).index, 2)
    }

    func testExecuteEventAddressesAChromeTabByPosition() throws {
        let target = ChromiumTarget(browser: .chrome, processID: 1234)
        let event = AppleEventTabEvaluator.executeEvent("1 + 1", in: target, window: 2, tab: 3)

        XCTAssertEqual(event.eventClass, fourCharCode("CrSu"))
        XCTAssertEqual(event.eventID, fourCharCode("ExJa"))
        XCTAssertEqual(event.paramDescriptor(forKeyword: fourCharCode("JvSc"))?.stringValue, "1 + 1")
        XCTAssertEqual(event.attributeDescriptor(forKeyword: AEKeyword(keyAddressAttr)),
                       NSAppleEventDescriptor(processIdentifier: target.processID))
        let tab = try XCTUnwrap(specifier(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))))
        XCTAssertEqual(tab.desiredClass, fourCharCode("CrTb"))
        XCTAssertEqual(tab.index, 3)
        let window = try XCTUnwrap(specifier(tab.container))
        XCTAssertEqual(window.desiredClass, fourCharCode("cwin"))
        XCTAssertEqual(window.index, 2)
        XCTAssertEqual(window.container?.descriptorType, DescType(typeNull))
    }

    func testExecuteEventUsesArcsOwnClassCodes() throws {
        let target = ChromiumTarget(browser: .arc, processID: 5678)
        let event = AppleEventTabEvaluator.executeEvent("1 + 1", in: target, window: 1, tab: 4)

        // Arc's dictionary names its windows and tabs differently from Chromium's.
        let tab = try XCTUnwrap(specifier(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))))
        XCTAssertEqual(tab.desiredClass, fourCharCode("tAbB"))
        XCTAssertEqual(try XCTUnwrap(specifier(tab.container)).desiredClass, fourCharCode("WiND"))
        XCTAssertEqual(event.attributeDescriptor(forKeyword: AEKeyword(keyAddressAttr)),
                       NSAppleEventDescriptor(processIdentifier: target.processID))
    }

    func testSilentChromiumTabIsLeftOutAndSkippedByTheWalks() throws {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102"), (1, 3, "103")])
        executor.silentTabIDs = ["102"]
        let controller = makeController(executor)

        let scan = controller.scan(.chrome)

        XCTAssertTrue(scan.injectionAvailable)
        XCTAssertEqual(scan.candidates.map(\.tabIndex).sorted(), [1, 3])
        let candidate = try XCTUnwrap(scan.candidates.first)
        _ = controller.select(candidate)
        XCTAssertTrue(executor.scripts.last?.contains(#"set silentTabIDs to {"102"}"#) == true)
        _ = controller.focus(candidate)
        XCTAssertTrue(executor.scripts.last?.contains(#"set silentTabIDs to {"102"}"#) == true)
        _ = controller.togglePlayPause(candidate)
        XCTAssertTrue(executor.scripts.last?.contains(#"set silentTabIDs to {"102"}"#) == true)
    }

    func testChromiumTabThatAnswersAgainIsNoLongerSkipped() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102")])
        executor.silentTabIDs = ["102"]
        let controller = makeController(executor)
        _ = controller.scan(.chrome)

        // A frozen tab revives when the user switches to it, and may start playing.
        executor.silentTabIDs = []
        let scan = controller.scan(.chrome)

        // Told apart, so the frozen ones do not hold up the tabs that answer.
        XCTAssertEqual(executor.batches.map { $0.filter(\.wasSilent).map(\.id) }, [[], ["102"]])
        XCTAssertEqual(scan.candidates.count, 2)
        _ = controller.select(scan.candidates[0])
        XCTAssertTrue(executor.scripts.last?.contains("set silentTabIDs to {}") == true)
    }

    func testChromiumScanWhereNoTabAnswersIsUnavailable() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102")])
        executor.silentTabIDs = ["101", "102"]
        let controller = makeController(executor)

        XCTAssertFalse(controller.scan(.chrome).injectionAvailable)
    }

    func testScanResolvesOneProcessForTheListingAndEveryTab() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102")])
        var lookups: Int32 = 0
        let controller = BrowserMediaController(executor: executor, tabEvaluator: executor) { browser in
            lookups += 1
            return ChromiumTarget(browser: browser, processID: lookups)
        }

        XCTAssertEqual(controller.scan(.chrome).candidates.count, 2)
        XCTAssertEqual(lookups, 1)
        XCTAssertEqual(executor.targetPIDs, [1, 1])
    }

    func testHeadlessOnlyBrowserReceivesNoScanOrTabCommands() {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101")])
        let controller = BrowserMediaController(executor: executor, tabEvaluator: executor,
                                               resolveTarget: { _ in nil })

        XCTAssertFalse(controller.scan(.chrome).injectionAvailable)
        XCTAssertFalse(controller.togglePlayPause(makeCandidate(browser: .chrome)))
        XCTAssertTrue(executor.scripts.isEmpty)
        XCTAssertEqual(executor.evaluations, 0)
    }

    func testChromiumScanWithoutWindowsIsAvailableAndEmpty() {
        let executor = ChromiumTabsExecutor(tabs: [])
        let controller = makeController(executor)

        let scan = controller.scan(.chrome)

        XCTAssertTrue(scan.injectionAvailable)
        XCTAssertTrue(scan.candidates.isEmpty)
    }

    func testChromiumScanAndWalkAppleScriptsCompile() throws {
        let executor = ChromiumTabsExecutor(tabs: [(1, 1, "101"), (1, 2, "102")])
        executor.silentTabIDs = ["102"]
        executor.listsTabsByEvent = false
        let controller = makeController(executor)
        _ = controller.scan(.safari)
        let candidate = try XCTUnwrap(controller.scan(.brave).candidates.first)
        _ = controller.select(candidate)
        _ = controller.togglePlayPause(candidate)
        _ = controller.isPlaying(candidate)
        _ = controller.transportFacts(candidate)
        _ = controller.focus(candidate)

        for source in Set(executor.scripts) {
            let script = try XCTUnwrap(NSAppleScript(source: source))
            var error: NSDictionary?
            XCTAssertTrue(script.compileAndReturnError(&error), "\(error ?? [:])\n\(source)")
        }
    }

    func testCallTabIsListedButCannotBeDrivenByTransport() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = scanOutput(window: 1, tab: 1,
                                     sourceID: "550e8400-e29b-41d4-a716-446655440000",
                                     live: true)

        let candidates = controller.scan(.chrome).candidates

        // A meeting keeps its row — the volume slider is the point — but must
        // never offer transport: pausing a live MediaStream freezes the call.
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.supportsTransport, false)
    }

    func testRegularMediaTabSupportsTransport() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = scanOutput(window: 1, tab: 1,
                                     sourceID: "550e8400-e29b-41d4-a716-446655440000")

        XCTAssertEqual(controller.scan(.chrome).candidates.first?.supportsTransport, true)
    }

    func testEachSourceCarriesItsOwnTransportCapability() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        let meeting = "550e8400-e29b-41d4-a716-446655440000"
        let video = "6ba7b810-9dad-11d1-80b4-00c04fd430c8"
        executor.output = """
        OK
        \(row(window: 1, tab: 1, sourceID: meeting, live: true))
        \(row(window: 1, tab: 2, sourceID: video, live: false))
        """

        let candidates = controller.scan(.safari).candidates

        XCTAssertEqual(candidates.count, 2)
        XCTAssertEqual(candidates.first(where: { $0.sourceID == meeting })?.supportsTransport,
                       false)
        XCTAssertEqual(candidates.first(where: { $0.sourceID == video })?.supportsTransport,
                       true)
    }

    func testScanCarriesTheTabHostname() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = scanOutput(window: 1, tab: 1,
                                     sourceID: "550e8400-e29b-41d4-a716-446655440000",
                                     host: "music.youtube.com")

        // The hostname is what badges the menu-bar icon; the title can't stand in
        // for it, since a page is free to call itself anything.
        XCTAssertEqual(controller.scan(.chrome).candidates.first?.host, "music.youtube.com")
    }

    func testTabWithoutAHostStillYieldsACandidate() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = """
        OK
        1\t1\t{"sourceID":"550e8400-e29b-41d4-a716-446655440000","title":"Local file","artist":"","playing":true,"selected":false,"live":false,"volume":50}
        """

        // A file:// or about: tab reports no host. That costs the icon its badge,
        // never the tab its row.
        let candidates = controller.scan(.safari).candidates
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.host, "")
    }

    func testTransportScriptsDeclineALiveStream() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)

        _ = controller.togglePlayPause(makeCandidate())
        let playPause = executor.scripts.last
        _ = controller.setVolume(30, for: makeCandidate())
        let volume = executor.scripts.last

        // The backstop behind the hidden UI control: even a stale selection that
        // reaches a call tab must refuse to touch its transport. Volume, which is
        // meaningful on a call, carries no such guard and writes the whole group.
        XCTAssertTrue(playPause?.contains("if (!p || p.live) return 'NO'") == true)
        XCTAssertTrue(volume?.contains("p.group.forEach") == true)
        XCTAssertFalse(volume?.contains("p.live") == true)
    }

    private func makeCandidate(browser: BrowserKind = .chrome) -> BrowserMediaCandidate {
        BrowserMediaCandidate(
            browser: browser,
            sourceID: "550e8400-e29b-41d4-a716-446655440000",
            windowIndex: 4,
            tabIndex: 9,
            title: "Test video",
            artist: "Test artist",
            host: "www.youtube.com",
            isPlaying: true,
            isSelected: false,
            supportsTransport: true,
            volume: 50
        )
    }

    private func scanOutput(window: Int, tab: Int, sourceID: String,
                            live: Bool = false, host: String = "www.youtube.com") -> String {
        """
        OK
        \(row(window: window, tab: tab, sourceID: sourceID, live: live, host: host))
        """
    }

    private func row(window: Int, tab: Int, sourceID: String, live: Bool,
                     host: String = "www.youtube.com") -> String {
        let escapedID = sourceID
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        \(window)\t\(tab)\t{"sourceID":"\(escapedID)","title":"Test","artist":"","host":"\(host)","playing":true,"selected":false,"live":\(live),"volume":50}
        """
    }

    // MARK: - Short skip

    func testTransportFactsDecodeThePagesAnswer() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = #"{"host":"youtube.com","duration":3600.5,"hasListParam":false,"nextButton":"enabled","live":false}"#
        let facts = controller.transportFacts(makeCandidate())
        XCTAssertEqual(facts, BrowserPlaybackFacts(host: "youtube.com", duration: 3600.5,
                                                   hasListParam: false, nextButton: .enabled, live: false))
        let script = executor.scripts.last ?? ""
        XCTAssertTrue(script.contains("550e8400-e29b-41d4-a716-446655440000"))
        XCTAssertTrue(script.contains("hasListParam"))
        XCTAssertTrue(script.contains("ytmusic-player-bar .next-button"))
        XCTAssertTrue(script.contains(".inline_player .nextbutton"))
    }

    func testTransportFactsAreNilWhenTheSourceIsGoneOrScriptFails() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        executor.output = "NO"
        XCTAssertNil(controller.transportFacts(makeCandidate()))
        executor.output = "{}"
        executor.succeeds = false
        XCTAssertNil(controller.transportFacts(makeCandidate()))
    }

    func testSeekMovesCurrentTimeBySignedSeconds() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        XCTAssertTrue(controller.seek(by: -10, on: makeCandidate()))
        let script = executor.scripts.last ?? ""
        XCTAssertTrue(script.contains("currentTime"))
        XCTAssertTrue(script.contains("(-10)"))
    }

    func testBrowserScriptsKeepJavaScriptFreeOfDoubleQuotes() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        _ = controller.transportFacts(makeCandidate())
        _ = controller.seek(by: 15, on: makeCandidate())
        let prefix = "set javascriptSource to \""
        for script in executor.scripts {
            // Take the whole line after the prefix and drop only the final
            // closing quote, so a mid-line quote can't hide.
            let line = script.components(separatedBy: prefix).dropFirst().first?
                .components(separatedBy: "\n").first ?? ""
            XCTAssertTrue(line.hasSuffix("\""))
            let js = String(line.dropLast())
            XCTAssertFalse(js.isEmpty)
            XCTAssertFalse(js.contains("\""))
            XCTAssertFalse(js.contains("\\"))
        }
    }

    func testNextAndPreviousAlsoReachBandcampAndYouTubeMusicButtons() {
        let executor = RecordingScriptExecutor()
        let controller = makeController(executor)
        _ = controller.perform(.next, on: makeCandidate())
        _ = controller.perform(.previous, on: makeCandidate())
        XCTAssertTrue(executor.scripts[0].contains(".inline_player .nextbutton"))
        XCTAssertTrue(executor.scripts[1].contains(".inline_player .prevbutton"))
        XCTAssertFalse(executor.scripts[0].contains("'.nextbutton"))
        XCTAssertFalse(executor.scripts[1].contains("'.prevbutton"))
        XCTAssertTrue(executor.scripts[0].contains("document.querySelector('ytmusic-player-bar .next-button') || document.querySelector('.ytp-next-button')"))
        XCTAssertTrue(executor.scripts[1].contains("document.querySelector('ytmusic-player-bar .previous-button') || document.querySelector('.ytp-prev-button')"))
        XCTAssertTrue(executor.scripts[0].contains("ytmusic-player-bar .next-button"))
        XCTAssertTrue(executor.scripts[1].contains("ytmusic-player-bar .previous-button"))
    }
}

final class PlaybackStatusTests: XCTestCase {
    func testUnknownPlaybackIsNotRenderedOrToggledAsPaused() {
        let music = context(target: "music", revision: 1)
        var status = PlaybackStatus()
        status.reset(for: music)
        XCTAssertEqual(PlaybackStatus.symbol(for: status.isPlaying), "playpause.fill")
        XCTAssertTrue(status.beginToggle(for: music))
        XCTAssertNil(status.isPlaying)
        status.finishToggle(succeeded: false, confirmedState: nil, previousState: nil, for: music)
        XCTAssertNil(status.isPlaying)
    }

    func testFirstGrantedCommandUsesConfirmedState() {
        let music = context(target: "music", revision: 1)
        var status = PlaybackStatus()
        status.reset(for: music)
        XCTAssertTrue(status.beginToggle(for: music))
        status.finishToggle(succeeded: true, confirmedState: false, previousState: nil, for: music)
        XCTAssertEqual(status.isPlaying, false)
        XCTAssertEqual(PlaybackStatus.symbol(for: status.isPlaying), "play.fill")
        XCTAssertEqual(PlaybackStatus.symbol(for: true), "pause.fill")
    }

    func testLatePollFromPreviousTargetIsIgnored() throws {
        let safari = context(target: "safari-youtube", source: "safari:video", revision: 1)
        let spotify = context(target: "spotify", revision: 2)
        var status = PlaybackStatus()

        status.reset(for: safari)
        observe(true, for: safari, with: &status)
        let staleObservation = try XCTUnwrap(status.observation(for: safari))
        status.reset(for: spotify)
        observe(false, for: spotify, with: &status)
        status.accept(true, from: staleObservation)

        XCTAssertEqual(status.context, spotify)
        XCTAssertEqual(status.isPlaying, false)
    }

    func testLateCommandCompletionCannotOverwriteNewTarget() {
        let safari = context(target: "safari-youtube", source: "safari:video", revision: 1)
        let spotify = context(target: "spotify", revision: 2)
        var status = PlaybackStatus()

        status.reset(for: safari)
        observe(true, for: safari, with: &status)
        XCTAssertTrue(status.beginToggle(for: safari))
        status.reset(for: spotify)
        observe(true, for: spotify, with: &status)
        status.finishToggle(
            succeeded: false,
            confirmedState: nil,
            previousState: true,
            for: safari
        )

        XCTAssertEqual(status.context, spotify)
        XCTAssertEqual(status.isPlaying, true)
        XCTAssertFalse(status.commandInFlight)
    }

    func testOldCompletionIsIgnoredAfterSwitchingBackToSameTarget() {
        let firstSafari = context(
            target: "safari-youtube",
            source: "safari:video",
            revision: 1
        )
        let spotify = context(target: "spotify", revision: 2)
        let secondSafari = context(
            target: "safari-youtube",
            source: "safari:video",
            revision: 3
        )
        var status = PlaybackStatus()

        status.reset(for: firstSafari)
        XCTAssertTrue(status.beginToggle(for: firstSafari))
        status.reset(for: spotify)
        status.reset(for: secondSafari)
        observe(false, for: secondSafari, with: &status)
        status.finishToggle(
            succeeded: true,
            confirmedState: true,
            previousState: false,
            for: firstSafari
        )

        XCTAssertEqual(status.context, secondSafari)
        XCTAssertEqual(status.isPlaying, false)
    }

    func testStaleConfirmationDoesNotReverseOptimisticToggle() {
        let spotify = context(target: "spotify", revision: 1)
        var status = PlaybackStatus()

        status.reset(for: spotify)
        observe(false, for: spotify, with: &status)
        XCTAssertTrue(status.beginToggle(for: spotify))
        XCTAssertEqual(status.isPlaying, true)
        status.finishToggle(
            succeeded: true,
            confirmedState: false,
            previousState: false,
            for: spotify
        )

        XCTAssertEqual(status.isPlaying, true)
        XCTAssertFalse(status.commandInFlight)
    }

    func testPollStartedBeforeToggleIsIgnoredAfterCommandFinishes() throws {
        let spotify = context(target: "spotify", revision: 1)
        var status = PlaybackStatus()

        status.reset(for: spotify)
        observe(false, for: spotify, with: &status)
        let preCommandObservation = try XCTUnwrap(status.observation(for: spotify))
        XCTAssertTrue(status.beginToggle(for: spotify))
        status.finishToggle(
            succeeded: true,
            confirmedState: true,
            previousState: false,
            for: spotify
        )
        status.accept(false, from: preCommandObservation)

        XCTAssertEqual(status.isPlaying, true)
    }

    func testMatchingConfirmationKeepsOptimisticState() {
        let spotify = context(target: "spotify", revision: 1)
        var status = PlaybackStatus()

        status.reset(for: spotify)
        observe(false, for: spotify, with: &status)
        XCTAssertTrue(status.beginToggle(for: spotify))
        status.finishToggle(
            succeeded: true,
            confirmedState: true,
            previousState: false,
            for: spotify
        )

        XCTAssertEqual(status.isPlaying, true)
        XCTAssertFalse(status.commandInFlight)
    }

    func testFailedToggleRestoresPreviousState() {
        let spotify = context(target: "spotify", revision: 1)
        var status = PlaybackStatus()

        status.reset(for: spotify)
        observe(false, for: spotify, with: &status)
        XCTAssertTrue(status.beginToggle(for: spotify))
        status.finishToggle(
            succeeded: false,
            confirmedState: nil,
            previousState: false,
            for: spotify
        )

        XCTAssertEqual(status.isPlaying, false)
        XCTAssertFalse(status.commandInFlight)
    }

    private func observe(
        _ value: Bool?,
        for context: PlaybackTargetContext,
        with status: inout PlaybackStatus
    ) {
        guard let observation = status.observation(for: context) else {
            XCTFail("Expected playback observation")
            return
        }
        status.accept(value, from: observation)
    }

    private func context(
        target: String?,
        source: String? = nil,
        revision: UInt64
    ) -> PlaybackTargetContext {
        PlaybackTargetContext(
            targetID: target,
            browserMediaID: source,
            revision: revision
        )
    }
}

private func fourCharCode(_ code: String) -> FourCharCode {
    code.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
}

/// The class, index and container of an index-form object specifier.
private func specifier(_ descriptor: NSAppleEventDescriptor?)
    -> (desiredClass: FourCharCode, index: Int32, container: NSAppleEventDescriptor?)? {
    guard let descriptor, descriptor.descriptorType == DescType(typeObjectSpecifier),
          let record = descriptor.coerce(toDescriptorType: DescType(typeAERecord)),
          let desiredClass = record.forKeyword(AEKeyword(keyAEDesiredClass))?.typeCodeValue,
          let index = record.forKeyword(AEKeyword(keyAEKeyData))?.int32Value
    else { return nil }
    return (desiredClass, index, record.forKeyword(AEKeyword(keyAEContainer)))
}

/// Plays a Chromium browser for the two-step scan: the tab listing script, then
/// one page evaluation per tab, run concurrently. A tab in `silentTabIDs` fails
/// the way a frozen tab does — the send times out — and every other tab answers
/// with media.
private final class ChromiumTabsExecutor: BrowserScriptExecuting, ChromiumTabEvaluating,
                                          @unchecked Sendable {
    let tabs: [(window: Int, tab: Int, id: String)]
    var silentTabIDs: Set<String> = []
    var listsTabsByEvent = true
    private let lock = NSLock()
    private var recordedBatches: [[BrowserTabPosition]] = []
    var batches: [[BrowserTabPosition]] { lock.withLock { recordedBatches } }
    var evaluations: Int { batches.joined().count }
    private var recorded: [String] = []
    var scripts: [String] { lock.withLock { recorded } }

    init(tabs: [(window: Int, tab: Int, id: String)]) {
        self.tabs = tabs
    }

    private var pids: [pid_t] = []
    var targetPIDs: [pid_t] { lock.withLock { pids } }

    func tabIDs(in target: ChromiumTarget, timeout: TimeInterval) -> [[String]]? {
        guard listsTabsByEvent else { return nil }
        lock.withLock { pids.append(target.processID) }
        return tabIDsByWindow(tabs)
    }

    func run(_ source: String, targeting target: ChromiumTarget) -> ScriptResult {
        lock.withLock { pids.append(target.processID) }
        return run(source)
    }

    func run(_ source: String) -> ScriptResult {
        lock.withLock { recorded.append(source) }
        if source.contains("id of tab") {
            let rows = tabs.map { "\($0.window)\t\($0.tab)\t\($0.id)" }
            return ScriptResult(output: (["OK"] + rows).joined(separator: "\n"), succeeded: true)
        }
        return ScriptResult(output: "true", succeeded: true)
    }

    func evaluate(_ javascript: String, in target: ChromiumTarget,
                  tabs asked: [BrowserTabPosition], timeout: TimeInterval) -> [ScriptResult] {
        lock.withLock {
            pids.append(target.processID)
            recordedBatches.append(asked)
        }
        return asked.map(answer)
    }

    private func answer(_ asked: BrowserTabPosition) -> ScriptResult {
        guard let entry = tabs.first(where: { $0.window == asked.window && $0.tab == asked.tab }),
              !silentTabIDs.contains(entry.id) else {
            return ScriptResult(output: nil, succeeded: false)
        }
        let sourceID = "550e8400-e29b-41d4-a716-44665544\(entry.id.suffix(4).padding(toLength: 4, withPad: "0", startingAt: 0))"
        return ScriptResult(
            output: #"{"sourceID":"\#(sourceID)","title":"Test","artist":"","host":"www.youtube.com","playing":true,"selected":false,"live":false,"volume":50}"#,
            succeeded: true)
    }
}

/// Answers each Apple Event sent to its port with the event's own text, except
/// for the texts it is told to ignore.
private final class EchoServer: @unchecked Sendable {
    private var port = mach_port_t(MACH_PORT_NULL)
    private let silent: Set<String>
    private let finished = DispatchSemaphore(value: 0)

    init(silent: Set<String>) throws {
        self.silent = silent
        XCTAssertEqual(mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &port), KERN_SUCCESS)
        XCTAssertEqual(mach_port_insert_right(mach_task_self_, port, port,
                                              mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND)), KERN_SUCCESS)
        Thread { [self] in
            while answerNext() {}
            finished.signal()
        }.start()
    }

    func stop() {
        mach_port_mod_refs(mach_task_self_, port, MACH_PORT_RIGHT_RECEIVE, -1)
        finished.wait()
        mach_port_deallocate(mach_task_self_, port)
    }

    func event(_ number: Int) -> NSAppleEventDescriptor {
        let target = NSAppleEventDescriptor(descriptorType: DescType(typeMachPort), bytes: &port,
                                            length: MemoryLayout<mach_port_t>.size)!
        let event = NSAppleEventDescriptor.appleEvent(
            withEventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEGetData),
            targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: "\(number)"), forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    static func text(_ event: NSAppleEventDescriptor?) -> String? {
        event?.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue
    }

    private func answerNext() -> Bool {
        let size = 16 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        let header = buffer.bindMemory(to: mach_msg_header_t.self, capacity: 1)
        guard mach_msg(header, MACH_RCV_MSG, 0, mach_msg_size_t(size), port, 0,
                       mach_port_name_t(MACH_PORT_NULL)) == MACH_MSG_SUCCESS else { return false }
        var event = AppleEvent(), reply = AppleEvent()
        guard AEDecodeMessage(header, &event, &reply) == noErr else { return true }
        let received = NSAppleEventDescriptor(aeDescNoCopy: &event)
        let answer = NSAppleEventDescriptor(aeDescNoCopy: &reply)
        guard let text = Self.text(received), !silent.contains(text) else { return true }
        answer.setParam(NSAppleEventDescriptor(string: text), forKeyword: AEKeyword(keyDirectObject))
        AESendMessage(answer.aeDesc, nil, AESendMode(kAENoReply), 60)
        return true
    }
}

private func tabIDsByWindow(_ tabs: [(window: Int, tab: Int, id: String)]) -> [[String]] {
    (0..<(tabs.map(\.window).max() ?? 0)).map { index in
        let own = tabs.filter { $0.window == index + 1 }
        return (0..<(own.map(\.tab).max() ?? 0)).map { tab in
            own.first { $0.tab == tab + 1 }?.id ?? "0"
        }
    }
}

/// Answers every script with `output`. As a Chromium browser it lists the rows
/// of `output` as its tabs, and each tab's page answers with its row's JSON.
private final class RecordingScriptExecutor: BrowserScriptExecuting, ChromiumTabEvaluating,
                                             @unchecked Sendable {
    var scripts: [String] = []
    var output: String? = "true"
    var succeeds = true

    func run(_ source: String, targeting target: ChromiumTarget) -> ScriptResult {
        run(source)
    }

    func run(_ source: String) -> ScriptResult {
        scripts.append(source)
        return ScriptResult(output: output, succeeded: succeeds)
    }

    func tabIDs(in target: ChromiumTarget, timeout: TimeInterval) -> [[String]]? { nil }

    func evaluate(_ javascript: String, in target: ChromiumTarget,
                  tabs: [BrowserTabPosition], timeout: TimeInterval) -> [ScriptResult] {
        tabs.map { tab in
            let row = output?.split(separator: "\n").dropFirst().first {
                $0.hasPrefix("\(tab.window)\t\(tab.tab)\t")
            }
            return ScriptResult(output: row.map { String($0.split(separator: "\t", maxSplits: 2)[2]) },
                                succeeded: succeeds)
        }
    }
}
