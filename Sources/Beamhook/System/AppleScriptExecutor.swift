import AppKit
import CoreServices
import BeamhookKit

/// Runs AppleScript via NSAppleScript. Blocks the calling thread until the target
/// replies, so it must be driven from a `ScriptRunning` serial queue — never the
/// main thread.
///
/// One script at a time, process-wide. Beamhook runs scripts on several queues
/// at once (commands, polls, browser walks), and every `NSAppleScript` in a
/// process shares one AppleScript component instance: two running at once break
/// each other — the loser fails immediately with -1751. 1.5.3 gave each thread
/// its own OSAKit instance so they could truly run concurrently, and crashed on
/// a corrupted heap during exactly that. So scripts take turns here, and the one
/// job that needs real parallelism — asking every Chromium tab during a scan —
/// bypasses the interpreter with `AppleEventTabEvaluator`. Each send is bounded
/// by `timeoutSeconds`, so a wedged target delays the next script at most that.
final class AppleScriptExecutor: BrowserScriptExecuting {
    private static let lock = NSLock()

    /// Cap on how long a single send waits for the target's Apple-event reply.
    /// NSAppleScript otherwise uses the ~60s default, so one beachballing/network-
    /// stalled (but already-launched) app could occupy the scripting queue for a
    /// minute and starve the next command. `with timeout` bounds the wait and raises
    /// errAETimeout (-1712), which we surface as a failed result (a safe no-op).
    private static let timeoutSeconds = 5

    func run(_ source: String) -> ScriptResult {
        return Self.lock.withLock {
            guard let script = NSAppleScript(source: bounded(source)) else {
                return ScriptResult(output: nil, succeeded: false)
            }
            var errorInfo: NSDictionary?
            let descriptor = script.executeAndReturnError(&errorInfo)
            if let errorInfo {
                NSLog("AppleScript error: \(errorInfo)")
                return ScriptResult(output: nil, succeeded: false)
            }
            return ScriptResult(output: descriptor.stringValue, succeeded: true)
        }
    }

    func run(_ source: String, targeting target: ChromiumTarget) -> ScriptResult {
        Self.lock.withLock { target.execute(bounded(source)) }
    }

    private func bounded(_ source: String) -> String {
        "with timeout of \(Self.timeoutSeconds) seconds\n\(source)\nend timeout"
    }
}

extension ScriptResult {
    static var scriptFailed: Self { Self(output: nil, succeeded: false) }
}

protocol BrowserScriptExecuting: ScriptExecuting {
    func run(_ source: String, targeting target: ChromiumTarget) -> ScriptResult
}

/// One tab a scan asks, by its position in the browser.
struct BrowserTabPosition: Equatable, Sendable {
    let window: Int
    let tab: Int
    let id: String
    /// The latest scan got no answer from this tab, so it is probably frozen.
    var wasSilent = false
}

/// Asks browser tabs questions without a script. Blocks its (background) caller.
protocol ChromiumTabEvaluating: Sendable {
    /// Every tab's id, one array per window in the browser's window order, or
    /// nil when the browser did not give a usable answer.
    func tabIDs(in target: ChromiumTarget, timeout: TimeInterval) -> [[String]]?

    /// Each page's result as text, in the order of `tabs` — `nil` output for a
    /// `null`/`undefined` result — or `succeeded == false` for a tab that did
    /// not answer within `timeout`.
    func evaluate(_ javascript: String, in target: ChromiumTarget,
                  tabs: [BrowserTabPosition], timeout: TimeInterval) -> [ScriptResult]
}

/// Posts Apple Events without blocking on each, and collects the replies on a
/// port of its own.
///
/// Blocking sends cannot be overlapped: as soon as two threads of one process
/// wait for replies at once, one of them sits out a fixed ~500 ms even though
/// the browser answered in 8. Queued replies have no such stall — 70 tabs across
/// three browsers answer in ~35 ms. They go to a private port rather than the
/// app's event queue because that queue stands still while the main thread
/// tracks a menu or a slider, which would make every tab look silent.
enum AppleEventBatch {
    /// Sends every event at once and returns their replies in order, nil for one
    /// that failed or missed `timeout`. Events marked `unlikely` are given only
    /// `grace` once all the others are in.
    static func replies(to events: [NSAppleEventDescriptor], unlikely: [Bool]? = nil,
                        timeout: TimeInterval, grace: TimeInterval = 0) -> [NSAppleEventDescriptor?] {
        var results = [NSAppleEventDescriptor?](repeating: nil, count: events.count)
        var port = mach_port_t(MACH_PORT_NULL)
        guard mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &port) == KERN_SUCCESS else {
            return results
        }
        // Closing the port discards whatever arrives after the deadline.
        defer { mach_port_mod_refs(mach_task_self_, port, MACH_PORT_RIGHT_RECEIVE, -1) }
        // A port holds 5 messages by default; make room for a reply per tab.
        var limits = mach_port_limits(mpl_qlimit: mach_port_msgcount_t(MACH_PORT_QLIMIT_LARGE))
        _ = withUnsafeMutablePointer(to: &limits) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                mach_port_set_attributes(mach_task_self_, port, MACH_PORT_LIMITS_INFO, $0, 1)
            }
        }

        let start = Date()
        let deadline = start.addingTimeInterval(timeout)
        let replyPort = NSAppleEventDescriptor(descriptorType: DescType(typeMachPort), bytes: &port,
                                               length: MemoryLayout<mach_port_t>.size)!
        // Never interact: a frozen tab must cost its timeout, nothing more.
        let mode = AESendMode(kAEQueueReply) | AESendMode(kAENeverInteract)
        var pending: [Int32: Int] = [:]
        for (index, event) in events.enumerated() {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { break }
            event.setAttribute(replyPort, forKeyword: AEKeyword(keyReplyPortAttr))
            guard let id = returnID(event),
                  AESendMessage(event.aeDesc, nil, mode, max(1, Int(remaining * 60))) == noErr
            else { continue }
            pending[id] = index
        }

        while !pending.isEmpty {
            let onlyUnlikely = pending.values.allSatisfy { unlikely?[$0] == true }
            let limit = onlyUnlikely ? min(deadline, start.addingTimeInterval(grace)) : deadline
            guard let reply = receive(on: port, before: limit) else { break }
            if let id = returnID(reply), let index = pending.removeValue(forKey: id) {
                results[index] = reply
            }
        }
        return results
    }

    /// The next reply on `port`, or nil once `limit` has passed.
    private static func receive(on port: mach_port_t, before limit: Date) -> NSAppleEventDescriptor? {
        var size = 16 * 1024
        while true {
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
            defer { buffer.deallocate() }
            let header = buffer.bindMemory(to: mach_msg_header_t.self, capacity: 1)
            // Replies already waiting are taken even when the limit has passed.
            let milliseconds = mach_msg_timeout_t(max(0, limit.timeIntervalSinceNow * 1000))
            let status = mach_msg(header, MACH_RCV_MSG | MACH_RCV_TIMEOUT | MACH_RCV_LARGE, 0,
                                  mach_msg_size_t(size), port, milliseconds, mach_port_name_t(MACH_PORT_NULL))
            if status == MACH_RCV_TOO_LARGE {
                // The message stays queued and the header says how big it is.
                size = Int(header.pointee.msgh_size) + 1024
                continue
            }
            guard status == MACH_MSG_SUCCESS else { return nil }
            var event = AppleEvent()
            guard AEDecodeMessage(header, &event, nil) == noErr else { continue }
            return NSAppleEventDescriptor(aeDescNoCopy: &event)
        }
    }

    private static func returnID(_ event: NSAppleEventDescriptor) -> Int32? {
        event.attributeDescriptor(forKeyword: AEKeyword(keyReturnIDAttr))?.int32Value
    }
}

/// Sends Chromium's `execute javascript` Apple Event (`CrSu`/`ExJa`), or Safari's
/// `do JavaScript` (`sfri`/`dojs`), straight to the browser, without the AppleScript interpreter, so a scan can ask every tab
/// at once while scripts keep taking turns in `AppleScriptExecutor`. The tab is addressed as
/// `tab <tab> of window <window>`, built from the browser's own class codes.
struct AppleEventTabEvaluator: ChromiumTabEvaluating {
    /// How long a tab that ignored the latest scan is given once the others are in.
    /// One the user has revived answers as quickly as they do.
    private static let silentTabGrace: TimeInterval = 0.25

    /// `id of every tab of every window` in one round trip (Safari's tabs have no
    /// id, so their `index` stands in). The equivalent script takes ~400 ms, most
    /// of it interpreter setup, and waits its turn for the script lock first.
    func tabIDs(in target: ChromiumTarget, timeout: TimeInterval) -> [[String]]? {
        let (windowClass, tabClass) = Self.classCodes(target.browser)
        let event = Self.event("core", "getd", to: target)
        let tabs = Self.everySpecifier(tabClass, in: Self.everySpecifier(windowClass, in: .null()))
        let property = NSAppleEventDescriptor(
            typeCode: Self.code(target.browser == .safari ? "pidx" : "ID  "))
        event.setParam(Self.specifier("prop", form: OSType(formPropertyID), key: property, in: tabs),
                       forKeyword: AEKeyword(keyDirectObject))
        guard let reply = AppleEventBatch.replies(to: [event], timeout: timeout)[0],
              !Self.isError(reply),
              let result = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
        else { return nil }
        return Self.tabIDs(fromReply: result)
    }

    /// A list of windows, each a list of ids. A window that has no tabs (Safari's
    /// Settings) keeps its place, because tabs are addressed by window position.
    static func tabIDs(fromReply reply: NSAppleEventDescriptor) -> [[String]]? {
        guard reply.descriptorType == DescType(typeAEList) else { return nil }
        var windows: [[String]] = []
        for index in 0..<reply.numberOfItems {
            guard let window = reply.atIndex(index + 1) else { return nil }
            if window.descriptorType == DescType(typeAEList) {
                windows.append((0..<window.numberOfItems).map { window.atIndex($0 + 1)?.stringValue ?? "" })
            } else if window.descriptorType == DescType(typeType),
                      window.typeCodeValue == code("msng") {
                windows.append([])
            } else {
                return nil
            }
        }
        return windows
    }

    func evaluate(_ javascript: String, in target: ChromiumTarget,
                  tabs: [BrowserTabPosition], timeout: TimeInterval) -> [ScriptResult] {
        let events = tabs.map {
            Self.executeEvent(javascript, in: target, window: $0.window, tab: $0.tab)
        }
        return AppleEventBatch.replies(
            to: events, unlikely: tabs.map(\.wasSilent),
            timeout: timeout, grace: Self.silentTabGrace
        ).map { reply in
            guard let reply, !Self.isError(reply) else { return .scriptFailed }
            // A page answering `null` comes back as `missing value`, which has no
            // string value — the same nil the scan script used to return as "OK".
            let result = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
            return ScriptResult(output: result?.stringValue, succeeded: true)
        }
    }

    private static func isError(_ reply: NSAppleEventDescriptor) -> Bool {
        (reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0) != noErr
    }

    static func executeEvent(_ javascript: String, in target: ChromiumTarget,
                             window: Int, tab: Int) -> NSAppleEventDescriptor {
        let (windowClass, tabClass) = classCodes(target.browser)
        let tabSpecifier = indexSpecifier(tabClass, tab,
                                          in: indexSpecifier(windowClass, window, in: .null()))
        let source = NSAppleEventDescriptor(string: javascript)
        // Safari takes the script as the direct object and the tab as `in`.
        guard target.browser != .safari else {
            let event = event("sfri", "dojs", to: target)
            event.setParam(source, forKeyword: AEKeyword(keyDirectObject))
            event.setParam(tabSpecifier, forKeyword: code("dcnm"))
            return event
        }
        let event = event("CrSu", "ExJa", to: target)
        event.setParam(tabSpecifier, forKeyword: AEKeyword(keyDirectObject))
        event.setParam(source, forKeyword: code("JvSc"))
        return event
    }

    /// Safari's and Arc's dictionaries have their own window or tab classes; the
    /// rest share Chromium's.
    private static func classCodes(_ browser: BrowserKind) -> (window: String, tab: String) {
        switch browser {
        case .safari: ("cwin", "bTab")
        case .arc: ("WiND", "tAbB")
        case .chrome, .brave, .vivaldi: ("cwin", "CrTb")
        }
    }

    private static func event(_ eventClass: String, _ eventID: String,
                              to target: ChromiumTarget) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor.appleEvent(
            withEventClass: code(eventClass), eventID: code(eventID),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: target.processID),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
    }

    /// `<class> <index> of <container>`.
    private static func indexSpecifier(_ desiredClass: String, _ index: Int,
                                       in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(desiredClass, form: OSType(formAbsolutePosition),
                  key: NSAppleEventDescriptor(int32: Int32(index)), in: container)
    }

    /// `every <class> of <container>`.
    private static func everySpecifier(_ desiredClass: String,
                                       in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        var all = OSType(kAEAll)
        let ordinal = NSAppleEventDescriptor(descriptorType: DescType(typeAbsoluteOrdinal),
                                             bytes: &all, length: MemoryLayout<OSType>.size)!
        return specifier(desiredClass, form: OSType(formAbsolutePosition), key: ordinal, in: container)
    }

    private static func specifier(_ desiredClass: String, form: OSType, key: NSAppleEventDescriptor,
                                  in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(desiredClass)),
                             forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: form),
                             forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return record.coerce(toDescriptorType: DescType(typeObjectSpecifier))!
    }

    private static func code(_ fourCharacters: String) -> FourCharCode {
        fourCharacters.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}

enum BrowserKind: String, CaseIterable, Sendable {
    case safari, chrome, brave, arc, vivaldi

    static func target(id: String?) -> BrowserKind? {
        switch id {
        case "safari-youtube": return .safari
        case "chrome-youtube": return .chrome
        case "brave-youtube": return .brave
        case "arc-youtube": return .arc
        case "vivaldi-youtube": return .vivaldi
        default: return nil
        }
    }

    static func browser(bundleID: String) -> BrowserKind? {
        allCases.first { $0.bundleID == bundleID }
    }

    var desktopApplication: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { $0.activationPolicy == .regular && !$0.isTerminated }
    }

    var applicationName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .brave: "Brave Browser"
        case .arc: "Arc"
        case .vivaldi: "Vivaldi"
        }
    }

    var bundleID: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .brave: "com.brave.Browser"
        case .arc: "company.thebrowser.Browser"
        case .vivaldi: "com.vivaldi.Vivaldi"
        }
    }
}

struct BrowserMediaCandidate: Identifiable, Hashable, Sendable {
    let browser: BrowserKind
    /// Random identifier owned by the current page. Unlike browser window/tab
    /// indexes, it remains stable when the user reorders tabs and is discarded
    /// on cross-origin navigation rather than ever pointing at a different page.
    let sourceID: String
    /// Last position observed by the browser scan. This is only a fast-path cache:
    /// every action validates `sourceID` in the page before doing anything, and
    /// falls back to an identity-based browser-wide search if the tab moved.
    let windowIndex: Int
    let tabIndex: Int
    let title: String
    let artist: String
    /// Hostname of the page, used to badge the menu-bar icon. Empty when the scan
    /// predates this field or the page has no host (a `file://` or `about:` tab).
    let host: String
    let isPlaying: Bool
    let isSelected: Bool
    /// False for a call/conference tab, whose only media is a live `MediaStream`.
    /// Volume still applies; play/pause does not, since pausing a live stream
    /// just freezes the user's view of the meeting.
    let supportsTransport: Bool
    var volume: Int?

    var id: String { "\(browser.rawValue):\(sourceID)" }
    var label: String { artist.isEmpty ? title : "\(title) — \(artist)" }
}

struct BrowserMediaScan: Sendable {
    let injectionAvailable: Bool
    let candidates: [BrowserMediaCandidate]
}

/// Discovers media-bearing tabs and marks one tab for the static browser command
/// scripts in BeamhookKit. Runs only on a ScriptRunner queue.
///
/// Chromium browsers freeze and discard background tabs (Memory Saver), and a
/// frozen tab never answers `execute javascript`: every call to one waits out
/// its whole AppleEvent timeout. Walking a few dozen tabs one after another at
/// 5 s apiece took minutes, so playing tabs never reached the menu. Chromium
/// scans therefore ask every tab at once — as direct Apple Events through
/// `tabEvaluator`, never as scripts — each call bounded by
/// `tabTimeoutSeconds`, and remember which tabs stayed silent so the all-tab
/// walks (selection, focus, the identity fallbacks) step over them. A frozen
/// tab cannot be playing — Chrome never freezes an audible one — and the next
/// scan asks it again, so a tab the user revives is found.
final class BrowserMediaController: @unchecked Sendable {
    private let executor: BrowserScriptExecuting
    private let resolveTarget: (BrowserKind) -> ChromiumTarget?
    private let tabEvaluator: ChromiumTabEvaluating
    private static let tabTimeoutSeconds = 2
    /// Safari answers all its tabs from one thread, so a slow page holds up the rest.
    private static let safariTabTimeoutSeconds = 5
    private static let listTimeoutSeconds = 5
    private let silentTabsLock = NSLock()
    /// Per browser, the tabs that did not answer the latest scan, by the
    /// browser's own tab `id`.
    private var silentTabIDs: [BrowserKind: [String]] = [:]

    private struct Payload: Decodable {
        let sourceID: String
        let title: String
        let artist: String
        /// Optional so a page that answers without it still yields a usable
        /// candidate — a missing host only costs the icon its badge.
        let host: String?
        let playing: Bool
        let selected: Bool
        let live: Bool
        let volume: Int?
    }

    init(executor: BrowserScriptExecuting = AppleScriptExecutor(),
         tabEvaluator: ChromiumTabEvaluating = AppleEventTabEvaluator(),
         resolveTarget: @escaping (BrowserKind) -> ChromiumTarget? = ChromiumTarget.desktop) {
        self.resolveTarget = resolveTarget
        self.executor = executor
        self.tabEvaluator = tabEvaluator
    }

    func scan(_ browser: BrowserKind) -> BrowserMediaScan {
        guard let target = resolveTarget(browser) else {
            return BrowserMediaScan(injectionAvailable: false, candidates: [])
        }
        let tabs: [BrowserTabPosition]
        if let windows = tabEvaluator.tabIDs(in: target, timeout: TimeInterval(Self.listTimeoutSeconds)) {
            let silent = Set(silentTabsLock.withLock { silentTabIDs[browser] ?? [] })
            tabs = windows.enumerated().flatMap { window, ids in
                ids.enumerated().map { tab, id in
                    BrowserTabPosition(window: window + 1, tab: tab + 1, id: id,
                                       wasSilent: browser != .safari && silent.contains(id))
                }
            }
        } else if browser == .safari {
            return scanSafariByScript()
        } else if let listed = listTabsByScript(browser, in: target) {
            tabs = listed
        } else {
            return BrowserMediaScan(injectionAvailable: false, candidates: [])
        }
        guard !tabs.isEmpty else {
            setSilentTabIDs([], for: browser)
            return BrowserMediaScan(injectionAvailable: true, candidates: [])
        }

        let answers = tabEvaluator.evaluate(
            Self.scanJavaScript, in: target, tabs: tabs,
            timeout: TimeInterval(browser == .safari ? Self.safariTabTimeoutSeconds
                                                     : Self.tabTimeoutSeconds))
        var silent: [String] = []
        var answered = false
        var candidates: [BrowserMediaCandidate] = []
        for (tab, answer) in zip(tabs, answers) {
            guard answer.succeeded else {
                if Self.isValidTabID(tab.id) { silent.append(tab.id) }
                continue
            }
            answered = true
            // A page without media answers `null`.
            guard let json = answer.output, json != "null",
                  let candidate = candidate(fromJSON: json, browser: browser,
                                            window: tab.window, tab: tab.tab)
            else { continue }
            candidates.append(candidate)
        }
        setSilentTabIDs(silent, for: browser)
        // As before, a browser counts as scriptable once any one tab answered.
        // Every tab failing is what a disabled "Allow JavaScript from Apple
        // Events" looks like.
        return BrowserMediaScan(injectionAvailable: answered, candidates: candidates)
    }

    /// Fallback for a browser that does not answer the listing event.
    private func listTabsByScript(_ browser: BrowserKind, in target: ChromiumTarget) -> [BrowserTabPosition]? {
        let listing = executor.run(tabListScript(browser), targeting: target)
        guard listing.succeeded, let output = listing.output, output.hasPrefix("OK") else { return nil }
        return output.split(separator: "\n", omittingEmptySubsequences: true).dropFirst()
            .compactMap { row -> BrowserTabPosition? in
                let fields = row.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                guard fields.count == 3, let window = Int(fields[0]), let tab = Int(fields[1]) else {
                    return nil
                }
                return BrowserTabPosition(window: window, tab: tab, id: String(fields[2]))
            }
    }

    /// Fallback for a Safari that does not answer the listing event.
    private func scanSafariByScript() -> BrowserMediaScan {
        let result = executor.run(scanScript(.safari))
        guard result.succeeded, let output = result.output, output.hasPrefix("OK") else {
            return BrowserMediaScan(injectionAvailable: false, candidates: [])
        }
        return BrowserMediaScan(injectionAvailable: true,
                                candidates: candidates(from: output, browser: .safari))
    }

    private func candidates(from output: String, browser: BrowserKind) -> [BrowserMediaCandidate] {
        let rows = output.split(separator: "\n", omittingEmptySubsequences: true).dropFirst()
        return rows.compactMap { row -> BrowserMediaCandidate? in
            let fields = row.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3, let window = Int(fields[0]), let tab = Int(fields[1]) else {
                return nil
            }
            return candidate(fromJSON: String(fields[2]), browser: browser, window: window, tab: tab)
        }
    }

    /// One page's scan answer, as produced by `scanJavaScript`.
    private func candidate(fromJSON json: String, browser: BrowserKind,
                           window: Int, tab: Int) -> BrowserMediaCandidate? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8)),
              Self.isValidSourceID(payload.sourceID)
        else { return nil }
        // Positions are retained only as a fast-path cache. Every later action
        // validates the page-owned source id before using them.
        return BrowserMediaCandidate(
            browser: browser, sourceID: payload.sourceID,
            windowIndex: window, tabIndex: tab,
            title: payload.title, artist: payload.artist,
            host: payload.host ?? "",
            isPlaying: payload.playing, isSelected: payload.selected,
            supportsTransport: !payload.live,
            volume: payload.volume.map { min(max($0, 0), 100) })
    }

    private func setSilentTabIDs(_ ids: [String], for browser: BrowserKind) {
        silentTabsLock.withLock { silentTabIDs[browser] = ids }
    }

    /// The walk scripts' list of tabs to step over, as an AppleScript literal.
    /// Every id passed `isValidTabID`, so none can break out of its quotes.
    private func silentTabsLiteral(_ browser: BrowserKind) -> String {
        let ids = silentTabsLock.withLock { silentTabIDs[browser] ?? [] }
        return "{" + ids.map { "\"\($0)\"" }.joined(separator: ", ") + "}"
    }

    private func run(_ source: String, in browser: BrowserKind) -> ScriptResult {
        if browser == .safari { return executor.run(source) }
        guard let target = resolveTarget(browser) else { return .scriptFailed }
        return executor.run(source, targeting: target)
    }

    func select(_ candidate: BrowserMediaCandidate) -> Bool {
        run(selectionScript(candidate), in: candidate.browser).succeeded
    }

    /// Make one exact browser source the frontmost tab of the frontmost window.
    /// The caller activates the browser afterwards; this only arranges what the
    /// user will land on. Unlike `select`, which marks a tab in the page and
    /// deliberately leaves ordering alone, this is the one action that moves the
    /// browser's own selection — so it is aimed by the page-owned source ID and
    /// never by the scan's cached position.
    func focus(_ candidate: BrowserMediaCandidate) -> Bool {
        run(focusScript(candidate), in: candidate.browser).succeeded
    }

    func setVolume(_ percent: Int, for candidate: BrowserMediaCandidate) -> Bool {
        run(volumeScript(percent, candidate: candidate), in: candidate.browser).succeeded
    }

    /// Discovery is an explicit request to start playback, never to toggle a
    /// source that may have started since the scan completed.
    func play(_ candidate: BrowserMediaCandidate) -> Bool {
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; \(BrowserJS.pick) const p = bhPick(); if (!p || p.live) return 'NO'; if (p.el.paused || p.el.ended) void p.el.play(); return 'MATCH'; })()
        """
        return run(targetedActionScript(js, candidate: candidate), in: candidate.browser).succeeded
    }

    func togglePlayPause(_ candidate: BrowserMediaCandidate) -> Bool {
        perform(.playPause, on: candidate)
    }

    /// Read one exact browser source using the scan's cached location as a fast
    /// path and its page-owned source ID as the authority.
    func isPlaying(_ candidate: BrowserMediaCandidate) -> Bool? {
        let result = run(playbackStateScript(candidate), in: candidate.browser)
        guard result.succeeded else { return nil }
        switch result.output?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "PLAYING": return true
        case "PAUSED": return false
        default: return nil
        }
    }

    func perform(_ command: MediaCommand, on candidate: BrowserMediaCandidate) -> Bool {
        let script: String
        switch command {
        case .playPause: script = playPauseScript(candidate)
        case .next: script = nextScript(candidate)
        case .previous: script = previousScript(candidate)
        }
        return run(script, in: candidate.browser).succeeded
    }

    /// What the page says about its media right now, for the short-skip
    /// decision. nil when the tab is gone or the script fails — the caller then
    /// keeps the plain track command.
    func transportFacts(_ candidate: BrowserMediaCandidate) -> BrowserPlaybackFacts? {
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; \(BrowserJS.pick) const p = bhPick(); if (!p) return 'NO'; const d = p.el.duration; const nb = document.querySelector('ytmusic-player-bar .next-button') || document.querySelector('.ytp-next-button') || document.querySelector('.inline_player .nextbutton'); const disabled = nb && (nb.getAttribute('aria-disabled') === 'true' || nb.classList.contains('hiddenelem') || nb.style.display === 'none'); return JSON.stringify({host: location.hostname.replace(/^www[.]/, ''), duration: isFinite(d) && d > 0 ? d : null, hasListParam: new URLSearchParams(location.search).has('list'), nextButton: !nb ? 'absent' : (disabled ? 'disabled' : 'enabled'), live: p.live}); })()
        """
        let result = run(targetedQueryScript(js, candidate: candidate), in: candidate.browser)
        guard result.succeeded,
              let output = result.output?.trimmingCharacters(in: .whitespacesAndNewlines),
              output.hasPrefix("{") else { return nil }
        return try? JSONDecoder().decode(BrowserPlaybackFacts.self, from: Data(output.utf8))
    }

    /// Jumps the page's media by `seconds`, clamped inside its length.
    func seek(by seconds: Int, on candidate: BrowserMediaCandidate) -> Bool {
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; \(BrowserJS.pick) const p = bhPick(); if (!p || p.live) return 'NO'; const d = p.el.duration; if (!isFinite(d) || d <= 0) return 'NO'; p.el.currentTime = Math.max(0, Math.min(d - 0.5, p.el.currentTime + (\(seconds)))); return 'MATCH'; })()
        """
        return run(targetedActionScript(js, candidate: candidate), in: candidate.browser).succeeded
    }

    private static let scanJavaScript = """
        (() => { \(BrowserJS.pick) const p = bhPick(); const md = navigator.mediaSession && navigator.mediaSession.metadata; if (!p && !md) return null; const key = '__beamhookSourceID_v1'; const makeID = () => globalThis.crypto && globalThis.crypto.randomUUID ? globalThis.crypto.randomUUID() : [Date.now().toString(36), Math.random().toString(36).slice(2)].join('-'); const sourceID = globalThis[key] || (globalThis[key] = makeID()); return JSON.stringify({sourceID,title:(md && md.title) || document.title || location.hostname,artist:(md && md.artist) || '',host:location.hostname || '',playing:p ? (!p.el.paused && !p.el.ended) : navigator.mediaSession.playbackState === 'playing',live:p ? p.live : false,selected:sessionStorage.getItem('beamhook-selected') === '1',volume:p ? Math.round(p.el.volume * 100) : null}); })()
        """

    /// Every tab's position and id, one `window<TAB>tab<TAB>id` row each. No
    /// page is asked anything, so a frozen tab answers this like any other.
    private func tabListScript(_ browser: BrowserKind) -> String {
        """
        set tabRows to {}
        tell application "\(browser.applicationName)"
            repeat with windowIndex from 1 to count of windows
                set windowTabIDs to id of tabs of window windowIndex
                repeat with tabIndex from 1 to count of windowTabIDs
                    set end of tabRows to (windowIndex as text) & (ASCII character 9) & (tabIndex as text) & (ASCII character 9) & (item tabIndex of windowTabIDs as text)
                end repeat
            end repeat
        end tell
        set oldDelimiters to AppleScript's text item delimiters
        set AppleScript's text item delimiters to linefeed
        set joinedRows to tabRows as text
        set AppleScript's text item delimiters to oldDelimiters
        if joinedRows is "" then return "OK"
        return "OK" & linefeed & joinedRows
        """
    }

    /// The opening line of a script that walks every tab: the tabs it skips.
    private func walkPreamble(_ browser: BrowserKind) -> String {
        browser == .safari ? "" : "set silentTabIDs to \(silentTabsLiteral(browser))"
    }

    /// The statement a walk uses to ask `candidateTab` the page for `variable`.
    /// In a Chromium browser it raises — which the walk's `try` treats as "not
    /// this tab" — for a tab the latest scan found silent, and bounds the send
    /// so a tab that froze since then costs seconds rather than the full timeout.
    private func walkEvaluate(_ browser: BrowserKind, into variable: String) -> String {
        guard browser != .safari else {
            return "set \(variable) to do JavaScript javascriptSource in candidateTab"
        }
        return """
        set tabID to ""
        try
            set tabID to (id of candidateTab) as text
        end try
        if silentTabIDs contains tabID then error "This tab did not answer the last scan"
        with timeout of \(Self.tabTimeoutSeconds) seconds
            set \(variable) to execute candidateTab javascript javascriptSource
        end timeout
        """
    }

    /// Safari's fallback scan: one script walks every tab.
    private func scanScript(_ browser: BrowserKind) -> String {
        let evaluate = "do JavaScript javascriptSource in candidateTab"
        return """
        set outputRows to {}
        set injectionWorked to false
        set javascriptSource to "\(Self.scanJavaScript)"
        tell application "\(browser.applicationName)"
            if not (exists front window) then return "OK"
            repeat with windowIndex from 1 to count of windows
                repeat with tabIndex from 1 to count of tabs of window windowIndex
                    set candidateTab to tab tabIndex of window windowIndex
                    try
                        set mediaInfo to \(evaluate)
                        set injectionWorked to true
                        if mediaInfo is not missing value and mediaInfo is not "null" then
                            set end of outputRows to (windowIndex as text) & (ASCII character 9) & (tabIndex as text) & (ASCII character 9) & mediaInfo
                        end if
                    end try
                end repeat
            end repeat
        end tell
        if injectionWorked is false then error "Browser tab JavaScript is unavailable"
        set oldDelimiters to AppleScript's text item delimiters
        set AppleScript's text item delimiters to linefeed
        set joinedRows to outputRows as text
        set AppleScript's text item delimiters to oldDelimiters
        if joinedRows is "" then return "OK"
        return "OK" & linefeed & joinedRows
        """
    }

    private func volumeScript(_ percent: Int, candidate: BrowserMediaCandidate) -> String {
        let clamped = min(max(percent, 0), 100)
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; \(BrowserJS.pick) const p = bhPick(); if (!p) return 'NO'; p.group.forEach(x => { x.volume = \(clamped) / 100; if (\(clamped) > 0) x.muted = false; }); return 'MATCH'; })()
        """
        return targetedActionScript(js, candidate: candidate)
    }

    private func playPauseScript(_ candidate: BrowserMediaCandidate) -> String {
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; \(BrowserJS.pick) const p = bhPick(); if (!p || p.live) return 'NO'; const youtube = document.querySelector('.ytp-play-button'); if (youtube) youtube.click(); else if (p.el.paused || p.el.ended) void p.el.play(); else p.el.pause(); return 'MATCH'; })()
        """
        return targetedActionScript(js, candidate: candidate)
    }

    private func playbackStateScript(_ candidate: BrowserMediaCandidate) -> String {
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; \(BrowserJS.pick) const p = bhPick(); if (!p) return 'NO'; return (!p.el.paused && !p.el.ended) ? 'PLAYING' : 'PAUSED'; })()
        """
        let evaluate = candidate.browser == .safari
            ? "do JavaScript javascriptSource in candidateTab"
            : "execute candidateTab javascript javascriptSource"
        return """
        set javascriptSource to "\(js)"
        \(walkPreamble(candidate.browser))
        set targetFound to false
        set playbackState to "NO"
        tell application "\(candidate.browser.applicationName)"
            try
                set candidateTab to tab \(candidate.tabIndex) of window \(candidate.windowIndex)
                set queryResult to \(evaluate)
                if queryResult is not "NO" then
                    set targetFound to true
                    set playbackState to queryResult
                end if
            end try
            if targetFound is false then
                repeat with browserWindow in windows
                    repeat with candidateTab in tabs of browserWindow
                        try
                            \(walkEvaluate(candidate.browser, into: "queryResult"))
                            if queryResult is not "NO" then
                                set targetFound to true
                                set playbackState to queryResult
                                exit repeat
                            end if
                        end try
                    end repeat
                    if targetFound then
                        exit repeat
                    end if
                end repeat
            end if
        end tell
        if targetFound is false then error "Selected browser media source is no longer available"
        return playbackState
        """
    }

    private func nextScript(_ candidate: BrowserMediaCandidate) -> String {
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; const b = document.querySelector('ytmusic-player-bar .next-button') || document.querySelector('.ytp-next-button') || document.querySelector('.inline_player .nextbutton'); if (!b) return 'NO'; b.click(); return 'MATCH'; })()
        """
        return targetedActionScript(js, candidate: candidate)
    }

    private func previousScript(_ candidate: BrowserMediaCandidate) -> String {
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; if (globalThis[key] !== '\(candidate.sourceID)') return 'NO'; const b = document.querySelector('ytmusic-player-bar .previous-button') || document.querySelector('.ytp-prev-button') || document.querySelector('.inline_player .prevbutton'); if (!b) return 'NO'; b.click(); return 'MATCH'; })()
        """
        return targetedActionScript(js, candidate: candidate)
    }

    /// Try the scan's last-known tab first, but treat it strictly as a cache. The
    /// page-owned source id is validated before the JS can act, so a reordered or
    /// replaced tab is harmless. A cache miss falls back to the safe identity scan.
    private func targetedActionScript(
        _ javascript: String,
        candidate: BrowserMediaCandidate
    ) -> String {
        let evaluate = candidate.browser == .safari
            ? "do JavaScript javascriptSource in candidateTab"
            : "execute candidateTab javascript javascriptSource"
        return """
        set javascriptSource to "\(javascript)"
        \(walkPreamble(candidate.browser))
        set targetFound to false
        tell application "\(candidate.browser.applicationName)"
            try
                set candidateTab to tab \(candidate.tabIndex) of window \(candidate.windowIndex)
                set actionResult to \(evaluate)
                if actionResult is "MATCH" then set targetFound to true
            end try
            if targetFound is false then
                repeat with browserWindow in windows
                    repeat with candidateTab in tabs of browserWindow
                        try
                            \(walkEvaluate(candidate.browser, into: "actionResult"))
                            if actionResult is "MATCH" then
                                set targetFound to true
                                exit repeat
                            end if
                        end try
                    end repeat
                    if targetFound then
                        exit repeat
                    end if
                end repeat
            end if
        end tell
        if targetFound is false then error "Selected browser media source is no longer available"
        return true
        """
    }

    /// Like `targetedActionScript`, but returns whatever the page answered
    /// instead of `true`. Any answer other than `NO` counts as the match.
    private func targetedQueryScript(
        _ javascript: String,
        candidate: BrowserMediaCandidate
    ) -> String {
        let evaluate = candidate.browser == .safari
            ? "do JavaScript javascriptSource in candidateTab"
            : "execute candidateTab javascript javascriptSource"
        return """
        set javascriptSource to "\(javascript)"
        \(walkPreamble(candidate.browser))
        set pageAnswer to "NO"
        tell application "\(candidate.browser.applicationName)"
            try
                set candidateTab to tab \(candidate.tabIndex) of window \(candidate.windowIndex)
                set pageAnswer to \(evaluate)
            end try
            if pageAnswer is "NO" or pageAnswer is missing value then
                repeat with browserWindow in windows
                    repeat with candidateTab in tabs of browserWindow
                        try
                            \(walkEvaluate(candidate.browser, into: "pageAnswer"))
                            if pageAnswer is not "NO" and pageAnswer is not missing value then exit repeat
                        end try
                    end repeat
                    if pageAnswer is not "NO" and pageAnswer is not missing value then exit repeat
                end repeat
            end if
        end tell
        return pageAnswer
        """
    }

    private func selectionScript(_ candidate: BrowserMediaCandidate) -> String {
        let evaluate: String
        if candidate.browser == .safari {
            evaluate = "do JavaScript javascriptSource in candidateTab"
        } else {
            evaluate = "execute candidateTab javascript javascriptSource"
        }
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; const matches = globalThis[key] === '\(candidate.sourceID)'; if (matches) sessionStorage.setItem('beamhook-selected','1'); else sessionStorage.removeItem('beamhook-selected'); return matches ? 'MATCH' : 'NO'; })()
        """
        return """
        set javascriptSource to "\(js)"
        \(walkPreamble(candidate.browser))
        set targetFound to false
        tell application "\(candidate.browser.applicationName)"
            repeat with browserWindow in windows
                repeat with candidateTab in tabs of browserWindow
                    try
                        \(walkEvaluate(candidate.browser, into: "actionResult"))
                        if actionResult is "MATCH" then set targetFound to true
                    end try
                end repeat
            end repeat
        end tell
        if targetFound is false then error "Selected browser media source is no longer available"
        return true
        """
    }

    /// Walk every window and tab, identify the tab from inside the page, and raise
    /// it. The loop is index-based rather than `for tab in tabs` because the
    /// Chromium browsers address their selection by index (`active tab index`)
    /// while Safari addresses it by object (`current tab`) — this needs both.
    ///
    /// Raising happens in its own `try` so a window that refuses to come forward
    /// (minimized, in another Space, a browser that dislikes the property) still
    /// counts as found. The user gets the browser either way, which beats
    /// reporting failure over a tab we located successfully.
    private func focusScript(_ candidate: BrowserMediaCandidate) -> String {
        let evaluate = candidate.browser == .safari
            ? "do JavaScript javascriptSource in candidateTab"
            : "execute candidateTab javascript javascriptSource"
        let raise = candidate.browser == .safari
            ? "set current tab of browserWindow to candidateTab"
            : "set active tab index of browserWindow to tabIndex"
        let js = """
        (() => { const key = '__beamhookSourceID_v1'; return globalThis[key] === '\(candidate.sourceID)' ? 'MATCH' : 'NO'; })()
        """
        return """
        set javascriptSource to "\(js)"
        \(walkPreamble(candidate.browser))
        set targetFound to false
        tell application "\(candidate.browser.applicationName)"
            repeat with browserWindow in windows
                repeat with tabIndex from 1 to (count of tabs of browserWindow)
                    try
                        set candidateTab to tab tabIndex of browserWindow
                        \(walkEvaluate(candidate.browser, into: "actionResult"))
                        if actionResult is "MATCH" then set targetFound to true
                    end try
                    if targetFound then
                        try
                            \(raise)
                            set index of browserWindow to 1
                        end try
                        exit repeat
                    end if
                end repeat
                if targetFound then
                    exit repeat
                end if
            end repeat
        end tell
        if targetFound is false then error "Selected browser media source is no longer available"
        return true
        """
    }

    /// Chromium tab ids are numbers (Arc's may be UUIDs); anything else is not
    /// interpolated into a script.
    private static func isValidTabID(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count) && value.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90)
                || ($0 >= 97 && $0 <= 122) || $0 == 45
        }
    }

    private static func isValidSourceID(_ value: String) -> Bool {
        guard (8...64).contains(value.utf8.count) else { return false }
        return value.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90)
                || ($0 >= 97 && $0 <= 122) || $0 == 45
        }
    }
}
