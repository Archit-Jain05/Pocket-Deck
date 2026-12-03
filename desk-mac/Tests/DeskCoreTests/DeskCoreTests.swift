import Foundation
import Testing
@testable import DeskCore

final class FakeConn: Connection {
    let id: String
    let overNetwork: Bool
    var sent: [Msg] = []
    init(_ id: String, overNetwork: Bool = false) { self.id = id; self.overNetwork = overNetwork }
    func send(_ m: Msg) { sent.append(m) }
    func close() {}
}

final class FakeHandler: CommandHandler {
    var commands: [String] = []
    var paired = 0
    func onCommand(from c: Connection, _ m: Msg) { commands.append(m["t"] as! String) }
    func onPaired(_ c: Connection) { paired += 1 }
}

func tempFile() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("paired-\(UUID().uuidString).json") }

@Suite struct FramerTests {
    @Test func joinsSplitLinesAndDropsCarriageReturns() throws {
        let f = LineFramer()
        #expect(try f.push(Data("{\"t\":\"ap".utf8)) == [])
        #expect(try f.push(Data("ps_get\"}\r\n{\"t\":\"x\"}\n".utf8)) == ["{\"t\":\"apps_get\"}", "{\"t\":\"x\"}"])
    }

    @Test func rejectsALineOverOneMebibyte() {
        #expect(throws: ProtocolError.self) { try LineFramer().push(Data(repeating: 0x61, count: 1_048_577)) }
    }
}

@Suite struct HubTests {
    let pairing = PairingStore(path: tempFile())
    let handler = FakeHandler()
    var hub: Hub

    init() {
        hub = Hub(pairing: pairing, laptop: "Mac")
        hub.handler = handler
    }

    @Test func unpairedHelloIsDeniedAndCommandsAreIgnored() {
        let a = FakeConn("a")
        hub.onLine(a, #"{"t":"hello","v":1,"device":"iPhone"}"#)
        hub.onLine(a, #"{"t":"launch","id":"x"}"#)
        #expect(a.sent.count == 1)
        #expect(a.sent[0]["reason"] as? String == "pair")
        #expect(handler.commands.isEmpty)
    }

    @Test func overTheNetworkAPairedPhoneGetsInButANewOneCantPair() {
        let code = pairing.open()
        let wifi = FakeConn("wifi", overNetwork: true)
        hub.onLine(wifi, #"{"t":"pair","code":"\#(code)","device":"iPhone"}"#)
        #expect(wifi.sent.map { $0["t"] as? String } == ["denied"]) // the right code, but pairing takes the cable
        let cable = FakeConn("cable")
        hub.onLine(cable, #"{"t":"pair","code":"\#(code)","device":"iPhone"}"#)
        let token = cable.sent[0]["token"] as! String
        let back = FakeConn("wifi2", overNetwork: true)
        hub.onLine(back, #"{"t":"hello","v":1,"device":"iPhone","token":"\#(token)"}"#)
        #expect(back.sent[0]["t"] as? String == "welcome")
    }

    @Test func welcomeSaysWhereTheMacIsOnTheNetworkWhenItListensThere() {
        let a = FakeConn("a")
        hub.onLine(a, #"{"t":"pair","code":"\#(pairing.open())","device":"iPhone"}"#)
        #expect(a.sent[0]["wifi"] == nil)
        hub.wifi = { ["host": "Mac.local", "addresses": ["192.168.1.5"], "port": 47322, "cert": "AAAA"] }
        let b = FakeConn("b")
        hub.onLine(b, #"{"t":"hello","v":1,"device":"iPhone","token":"\#(a.sent[0]["token"] as! String)"}"#)
        #expect((b.sent[0]["wifi"] as? Msg)?["host"] as? String == "Mac.local")
    }

    @Test func welcomeNamesTheMacsBluetoothServiceWhenItAdvertisesOne() {
        hub.bluetooth = { ["id": "6F1A8F2E-0000-4000-8000-000000000001"] }
        let a = FakeConn("a")
        hub.onLine(a, #"{"t":"pair","code":"\#(pairing.open())","device":"iPhone"}"#)
        #expect((a.sent[0]["bluetooth"] as? Msg)?["id"] as? String == "6F1A8F2E-0000-4000-8000-000000000001")
    }

    @Test func theRightCodePairsAndTheTokenWorksNextTime() {
        let a = FakeConn("a")
        hub.onLine(a, #"{"t":"pair","code":"\#(pairing.open())","device":"iPhone"}"#)
        let token = a.sent[0]["token"] as! String
        #expect(a.sent[0]["laptop"] as? String == "Mac")
        let b = FakeConn("b")
        hub.onLine(b, #"{"t":"hello","v":1,"device":"iPhone","token":"\#(token)"}"#)
        #expect(b.sent[0]["t"] as? String == "welcome")
        hub.onLine(b, #"{"t":"launch","id":"x"}"#)
        #expect(handler.commands == ["launch"])
        #expect(handler.paired == 2)
    }

    @Test func anotherVersionIsDenied() {
        let a = FakeConn("a")
        hub.onLine(a, #"{"t":"hello","v":2,"device":"iPhone"}"#)
        #expect(a.sent[0]["reason"] as? String == "version")
    }

    @Test func fiveWrongCodesClosePairing() {
        let code = pairing.open()
        let wrong = code == "000000" ? "111111" : "000000"
        for _ in 0..<5 { _ = pairing.tryPair(code: wrong, device: "x") }
        #expect(pairing.tryPair(code: code, device: "x") == nil)
    }

    @Test func pairingsSurviveARestart() {
        let path = tempFile()
        let token = PairingStore(path: path).tryPairOpened()
        #expect(PairingStore(path: path).isKnown(token))
    }
}

extension PairingStore {
    func tryPairOpened() -> String { tryPair(code: open(), device: "iPhone")! }
}

@Suite struct KeyComboTests {
    @Test func modifiersThenOneKey() throws {
        let p = try KeyCombo.parse("win+shift+m")
        #expect(p.modifiers == [.win, .shift])
        #expect(p.key == 0x2E)
    }

    @Test func badShortcutsThrow() {
        for bad in ["win+win+a", "hyper+a", "ctrl+", "f24", ""] {
            #expect(throws: ProtocolError.self) { try KeyCombo.parse(bad) }
        }
    }

    @Test func printScreenIsTheMacScreenshot() throws {
        #expect(try KeyCombo.parse("printscreen") == .init(modifiers: [.win, .shift], key: 0x14))
    }
}

@Suite struct WindowOrderTests {
    func w(_ id: Int, _ title: String = "") -> WinItem { WinItem(hwnd: id, title: title, exe: "", icon: "", active: false, minimised: false) }

    @Test func tilesKeepTheirPlace() {
        let kept = WinItem.keep([w(1), w(2), w(3)], [w(3, "new title"), w(4), w(1)])
        #expect(kept.map(\.hwnd) == [1, 3, 4])
        #expect(kept[1].title == "new title")
    }
}

@Suite struct UsbmuxTests {
    @Test func thePortGoesInNetworkByteOrder() {
        #expect(Usbmux.networkOrder(47321) == 55736)
    }

    @Test func aFrameHasALittleEndianHeaderAndReadsBack() {
        let f = Usbmux.frame(Usbmux.connect(device: 7, port: 47321), tag: 2)
        #expect(Array(f[4..<16]) == [1, 0, 0, 0, 8, 0, 0, 0, 2, 0, 0, 0])
        #expect(Int(f[0]) | Int(f[1]) << 8 == f.count)
        let r = Usbmux.Reader()
        #expect(r.push(f.prefix(10)).isEmpty)
        let back = r.push(f.dropFirst(10)).first!
        #expect(back["MessageType"] as? String == "Connect")
        #expect(back["DeviceID"] as? Int == 7)
        #expect(back["PortNumber"] as? Int == 55736)
    }

    @Test func bytesAfterAResultStayForTheDevice() {
        let r = Usbmux.Reader()
        var chunk = Usbmux.frame(["MessageType": "Result", "Number": 0], tag: 1)
        chunk.append(Data("{\"t\":\"hello\"}\n".utf8))
        #expect(Usbmux.event(r.pushOne(chunk)!) == .result(0))
        #expect(String(decoding: r.rest, as: UTF8.self) == "{\"t\":\"hello\"}\n")
    }

    @Test func onlyUsbDevicesCountAsUsb() {
        let e = Usbmux.event(["MessageType": "Attached", "DeviceID": 3, "Properties": ["ConnectionType": "Network", "SerialNumber": "X"]])
        #expect(e == .attached(device: 3, usb: false, serial: "X"))
    }
}

@Suite struct AiLimitsTests {
    let cswap = """
    {"accounts":[
      {"number":1,"email":"sam@example.com","active":true,"usageStatus":"ok",
       "usage":{"fiveHour":{"pct":39.5,"resetsAt":"2026-12-02T10:30:00.095413+00:00"},"sevenDay":{"pct":13.5,"resetsAt":null}}},
      {"number":2,"email":"alex@example.com","active":false,"usageStatus":"relogin_required","usage":null}
    ]}
    """

    @Test func accountsKeepOnlyTheNameTheirUseAndNumber() {
        let m = AiLimits.message(fromCswap: Data(cswap.utf8))
        #expect(m["available"] as? Bool == true)
        let accounts = m["accounts"] as! [Msg]
        #expect(accounts.map { $0["name"] as? String } == ["sam", "alex"])
        #expect(accounts[0]["number"] as? Int == 1)
        let five = accounts[0]["fiveHour"] as! Msg
        #expect(five["pct"] as? Double == 39.5)
        #expect(five["resetsAt"] as? Int == 1_796_207_400)
        #expect((accounts[0]["week"] as! Msg)["resetsAt"] is NSNull)
        #expect(accounts[1]["fiveHour"] is NSNull) // usage only counts when cswap says it's ok
    }

    @Test func anythingButJsonIsUnavailable() {
        #expect(AiLimits.message(fromCswap: Data("cswap: not logged in".utf8))["available"] as? Bool == false)
        #expect(AiLimits.message(fromCswap: nil)["available"] as? Bool == false)
    }
}

@Suite struct YouTubeTests {
    @Test func aTabReportsItsTrack() {
        let tab = YouTubeTab.parse(#"{"playing":true,"position":12.5,"duration":215,"title":"Weightless","artist":"Marconi Union","art":"https://i.ytimg.com/vi/UfcAVejslrU/maxresdefault.jpg","id":"UfcAVejslrU","music":false}"#)
        #expect(tab?.playing == true)
        #expect(tab?.duration == 215)
        #expect(tab?.cover?.absoluteString == "https://i.ytimg.com/vi/UfcAVejslrU/maxresdefault.jpg")
    }

    @Test func noVideoNoTrack() {
        #expect(YouTubeTab.parse("") == nil)
        #expect(YouTubeTab.parse(#"{"title":""}"#) == nil)
    }

    @Test func coversComeOnlyFromThePlayersServers() {
        var tab = YouTubeTab.parse(#"{"title":"x","art":"https://evil.example/cover.jpg","id":"UfcAVejslrU"}"#)!
        #expect(tab.cover?.absoluteString == "https://i.ytimg.com/vi/UfcAVejslrU/hqdefault.jpg") // the thumbnail instead
        tab.art = "http://i.ytimg.com/a.jpg"; tab.id = "../../etc"
        #expect(tab.cover == nil)
        #expect(Cover.allowed("https://i.scdn.co/image/ab67616d") != nil)
        #expect(Cover.allowed("https://scdn.co.evil.example/x") == nil)
    }

    @Test func theScriptFitsInAnAppleScriptString() {
        #expect(!YouTubeTab.script.contains("\"") && !YouTubeTab.script.contains("\\"))
        for liked in [true, false] {
            #expect(!YouTubeTab.likeScript(liked).contains("\"") && !YouTubeTab.likeScript(liked).contains("\\"))
            #expect(YouTubeTab.likeScript(liked).contains("var want=\(liked);"))
        }
        #expect(YouTubeTab.parse(#"{"title":"x","liked":true}"#)?.liked == true)
        #expect(YouTubeTab.parse(#"{"title":"x","liked":null}"#)?.liked == nil)
        #expect(YouTubeTab.isYouTube("https://www.youtube.com/watch?v=UfcAVejslrU"))
        #expect(!YouTubeTab.isYouTube("https://www.youtube.com/"))
    }
}

@Suite struct ClaudeTests {
    @Test func onlyAShellIsHungUpToCloseTheTab() {
        #expect(["-zsh", "zsh", "bash", "fish"].allSatisfy(ClaudeSessions.isShell))
        #expect(!["stable", "Terminal", "tmux", "node", "claude", "login", ""].contains(where: ClaudeSessions.isShell))
    }

    @Test func openSessionsAreTheInteractiveOnesStillRunning() {
        let a = "5d54f340-eb79-465f-8698-fed061f4cc04", b = "57c474a7-ccbc-4c64-aafa-7ce0eff8de17", c = "9b285f4c-0000-4000-8000-000000000001"
        let files = [
            #"{"pid":1641,"sessionId":"\#(a)","cwd":"/x","kind":"interactive","status":"busy"}"#, // open
            #"{"pid":39597,"sessionId":"\#(b)","kind":"bg"}"#, // in the background: no terminal
            #"{"pid":777,"sessionId":"\#(c)","kind":"interactive"}"#, // its process has gone
            #"{"pid":12,"sessionId":"not a session"}"#,
            "{cut off",
        ].map { Data($0.utf8) }
        #expect(ClaudeSessions.running(files, isClaude: { $0 != 777 }) == [a: 1641])
    }

    @Test func yourNameBeatsClaudesTitle() {
        let lines = [
            #"{"type":"ai-title","aiTitle":"Fix   the\nbuild"}"#,
            #"{"type":"custom-title","customTitle":"api"}"#,
            #"{"type":"ai-title","aiTitle":"Later title"}"#,
        ]
        #expect(ClaudeSessions.name(in: lines) == "api")
        #expect(ClaudeSessions.name(in: [lines[0]]) == "Fix the build")
        #expect(ClaudeSessions.name(in: [#"{"type":"user"}"#, "{cut off"]) == nil)
    }

    @Test func theFolderItIsKeptUnderWins() {
        let lines = [#"{"cwd":"/Users/sam/other"}"#, #"{"cwd":"/Users/sam/Pocket-Deck"}"#]
        #expect(ClaudeSessions.project(of: "/Users/sam/Pocket-Deck") == "-Users-sam-Pocket-Deck")
        #expect(ClaudeSessions.folder(in: lines, project: "-Users-sam-Pocket-Deck") == "/Users/sam/Pocket-Deck")
        #expect(ClaudeSessions.folder(in: lines, project: "-elsewhere") == "/Users/sam/other")
    }

    @Test func aCarriedOnChatShowsOnce() {
        let old = ClaudeSession(id: "a", name: "old", folder: "/x"), new = ClaudeSession(id: "b", name: "new", folder: "/x")
        let into = ClaudeSessions.continuedIn([#"{"type":"continued-in","continuedInSessionId":"b"}"#])
        #expect(into == "b")
        #expect(ClaudeSessions.current([(new, nil), (old, into)]) == [new])
        #expect(ClaudeSessions.continuedIn([#"{"type":"continued-in","continuedInSessionId":"b"}"#, #"{"type":"user"}"#]) == nil)
        #expect(ClaudeSessions.isSessionId("0f8fad5b-d9cb-469f-a165-70867728950e"))
        #expect(!ClaudeSessions.isSessionId("0f8fad5b; rm -rf ~"))
    }
}

@Suite struct GitHubTests {
    @Test func contributionsAndRepositories() {
        let reply = """
        {"data":{"viewer":{"login":"sam","followers":{"totalCount":3},
          "contributionsCollection":{"contributionCalendar":{"totalContributions":12,"weeks":[
            {"contributionDays":[{"date":"2026-11-22","weekday":0,"contributionLevel":"NONE"},{"date":"2026-11-23","weekday":1,"contributionLevel":"FOURTH_QUARTILE"}]}]}},
          "repositories":{"totalCount":2,"nodes":[
            {"name":"deck","url":"https://github.com/sam/deck","isPrivate":false,"stargazerCount":5,"pushedAt":"2026-12-01T10:00:00Z","primaryLanguage":{"name":"Dart","color":"#00B4AB"}},
            {"name":"elsewhere","url":"https://evil.example/x","isPrivate":true,"stargazerCount":0,"pushedAt":null,"primaryLanguage":null}]}}}}
        """
        let (m, urls) = GitHub.parse(Data(reply.utf8))
        #expect(m["available"] as? Bool == true)
        #expect(m["weeks"] as? [String] == ["04....."])
        #expect(m["from"] as? String == "2026-11-22")
        let repos = m["repos"] as! [Msg]
        #expect(repos.count == 1) // only github.com addresses
        #expect(urls[repos[0]["id"] as! String] == "https://github.com/sam/deck")
        #expect(repos[0]["pushedAt"] as? Int == 1_796_119_200)
        #expect(GitHub.parse(Data("gh: not logged in".utf8)).message["available"] as? Bool == false)
    }
}

@Suite struct SpotifyAuthTests {
    @Test func pkceChallengeMatchesTheStandardsExample() {
        // RFC 7636, appendix B
        #expect(SpotifyAuth.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let v = SpotifyAuth.randomVerifier()
        #expect(v.count == 64 && v != SpotifyAuth.randomVerifier())
    }

    @Test func onlyTheSignInWithOurStateCounts() {
        #expect(SpotifyAuth.callback("GET /callback?code=abc&state=s1 HTTP/1.1", state: "s1") == .code("abc"))
        #expect(SpotifyAuth.callback("GET /callback?error=access_denied&state=s1 HTTP/1.1", state: "s1") == .refused("access_denied"))
        #expect(SpotifyAuth.callback("GET /callback?code=abc&state=other HTTP/1.1", state: "s1") == .other)
        #expect(SpotifyAuth.callback("GET /favicon.ico HTTP/1.1", state: "s1") == .other)
    }

    @Test func theAuthorizeAddressAndForms() {
        let url = SpotifyAuth.authorizeURL(clientId: "0123456789abcdef0123456789abcdef", redirect: SpotifyAuth.redirect(port: 51234), state: "s", challenge: "c").absoluteString
        #expect(url.hasPrefix("https://accounts.spotify.com/authorize?response_type=code&client_id=0123456789abcdef0123456789abcdef"))
        #expect(url.contains("redirect_uri=http://127.0.0.1:51234/callback") && url.contains("code_challenge_method=S256"))
        #expect(String(decoding: SpotifyAuth.form([("a", "x y&z"), ("b", "1")]), as: UTF8.self) == "a=x%20y%26z&b=1")
        #expect(SpotifyAuth.isClientId("0123456789abcdef0123456789abcdef") && !SpotifyAuth.isClientId("nope"))
        #expect(SpotifyAuth.isTrack("spotify:track:4uLU6hMCjMI75M1A2tKUQC"))
        #expect(!SpotifyAuth.isTrack("spotify:local:Artist:Album:Song:200") && !SpotifyAuth.isTrack("spotify:track:x&uris=y"))
    }
}

@Suite struct GameDetectorTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let steam = "/Users/me/Library/Application Support/Steam/steamapps/common"

    func detector(always: Set<String> = [], never: Set<String> = GameRules.defaultNever) -> GameDetector {
        GameDetector(rules: GameRules(folders: [steam], always: always, never: never))
    }

    func app(_ id: String, pid: Int32 = 42, path: String = "/Applications/X.app", category: String? = nil, covers: Bool = false) -> FrontApp {
        FrontApp(pid: pid, id: id, name: "Game \(pid)", path: path, category: category, coversScreen: covers)
    }

    /// Feeds the same front app for `seconds`, one sample a second; the events that came out.
    func run(_ d: GameDetector, _ front: FrontApp?, from: Int = 0, seconds: Int, gpu: Double? = nil, running: Set<Int32> = [42]) -> [GameEvent] {
        (from..<(from + seconds)).compactMap { d.sample(GameSample(at: t0.addingTimeInterval(TimeInterval($0)), front: front, gpuLoad: gpu, running: running)) }
    }

    @Test func aGameByItsCategoryStartsAfterThreeSecondsInFront() {
        let d = detector()
        let g = app("com.larian.bg3", category: "public.app-category.role-playing-games")
        #expect(run(d, g, seconds: 3).isEmpty)
        #expect(run(d, g, from: 3, seconds: 1) == [GameEvent(state: "started", name: "Game 42", pid: 42)])
        #expect(d.current?.state == "started")
    }

    @Test func steamFoldersAndMarkedAppsCountWhateverTheirCategory() {
        #expect(detector().isCandidate(app("x", path: steam + "/Hades/Hades.app"), gpuLoad: 0))
        #expect(detector(always: ["com.me.thing"]).isCandidate(app("com.me.thing"), gpuLoad: 0))
        #expect(!detector().isCandidate(app("com.apple.Notes", category: "public.app-category.productivity"), gpuLoad: 0))
    }

    @Test func fullScreenWithABusyGpuCountsButBrowsersNever() {
        let d = detector()
        #expect(d.isCandidate(app("com.unknown.port", covers: true), gpuLoad: 75))
        #expect(!d.isCandidate(app("com.unknown.port", covers: true), gpuLoad: 30))
        #expect(!d.isCandidate(app("com.unknown.port", covers: false), gpuLoad: 99))
        #expect(!d.isCandidate(app("com.google.Chrome", covers: true), gpuLoad: 99))
    }

    @Test func goingToTheBackgroundDoesNotEndItQuittingDoes() {
        let d = detector()
        let g = app("com.larian.bg3", category: "public.app-category.games")
        _ = run(d, g, seconds: 4)
        #expect(run(d, app("com.apple.finder", pid: 7), from: 4, seconds: 5).isEmpty)
        #expect(run(d, nil, from: 9, seconds: 1, running: []) == [GameEvent(state: "ended", name: "Game 42", pid: 42)])
        #expect(d.current == nil)
    }

    @Test func switchingAwayBeforeItSettlesStartsNothing() {
        let d = detector()
        let g = app("com.larian.bg3", category: "public.app-category.games")
        _ = run(d, g, seconds: 2)
        _ = run(d, app("com.apple.finder", pid: 7), from: 2, seconds: 1)
        #expect(run(d, g, from: 3, seconds: 3).isEmpty) // the clock starts again
    }

    @Test func markingItNotAGameEndsIt() {
        let d = detector(never: [])
        let g = app("com.larian.bg3", category: "public.app-category.games")
        _ = run(d, g, seconds: 4)
        d.rules.never.insert("com.larian.bg3")
        #expect(run(d, g, from: 4, seconds: 1).first?.state == "ended")
        #expect(run(d, g, from: 5, seconds: 5).isEmpty)
    }

    @Test func theMessageIsTheProtocols() {
        let m = GameEvent(state: "started", name: "Hades", pid: 9).json
        #expect(m["t"] as? String == "game" && m["name"] as? String == "Hades" && m["pid"] as? Int == 9)
    }
}

/// Bluetooth hands Desk a pair of byte streams; bound streams stand in for the radio.
@Suite struct StreamConnectionTests {
    final class Phone {
        let out: OutputStream, inbox: InputStream
        var heard = Data()
        init(out: OutputStream, inbox: InputStream) {
            self.out = out
            self.inbox = inbox
            out.open()
            // On a run loop, as a real reader is: a bound pair only tells the writer
            // there's room again when its reading end is scheduled.
            inbox.schedule(in: .current, forMode: .default)
            inbox.open()
        }
        func say(_ line: String) {
            let bytes = Array((line + "\n").utf8)
            #expect(out.write(bytes, maxLength: bytes.count) == bytes.count)
        }
        /// Spins the run loop until `count` lines have come, or two seconds pass.
        func hear(_ count: Int = 1) -> [Msg] {
            let end = Date().addingTimeInterval(2)
            var buffer = [UInt8](repeating: 0, count: 4096)
            while heard.filter({ $0 == 0x0A }).count < count, Date() < end {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
                while inbox.hasBytesAvailable {
                    let n = inbox.read(&buffer, maxLength: buffer.count)
                    if n <= 0 { break }
                    heard.append(contentsOf: buffer[0..<n])
                }
            }
            let lines = heard.split(separator: 0x0A).map { String(decoding: $0, as: UTF8.self) }
            heard = Data()
            return lines.compactMap(Protocol.parse)
        }
    }

    /// A Mac end and a phone end joined by two bound stream pairs.
    func link(_ hub: Hub) -> (StreamConnection, Phone) {
        var macIn: InputStream?, phoneOut: OutputStream?, phoneIn: InputStream?, macOut: OutputStream?
        Stream.getBoundStreams(withBufferSize: 4096, inputStream: &macIn, outputStream: &phoneOut)
        Stream.getBoundStreams(withBufferSize: 4096, inputStream: &phoneIn, outputStream: &macOut)
        let c = StreamConnection(id: "bt-1", input: macIn!, output: macOut!, hub: hub, runLoop: .current)
        c.start()
        return (c, Phone(out: phoneOut!, inbox: phoneIn!))
    }

    @Test func aPairedPhoneIsHeardAndAnsweredInFullButCantPairOverIt() {
        let pairing = PairingStore(path: tempFile())
        let hub = Hub(pairing: pairing, laptop: "Mac")
        let (c, phone) = link(hub)
        phone.say(#"{"t":"pair","code":"\#(pairing.open())","device":"iPhone"}"#)
        #expect(phone.hear().map { $0["t"] as? String } == ["denied"])

        let cable = FakeConn("cable")
        hub.onLine(cable, #"{"t":"pair","code":"\#(pairing.open())","device":"iPhone"}"#)
        phone.say(#"{"t":"hello","v":1,"device":"iPhone","token":"\#(cable.sent[0]["token"] as! String)"}"#)
        #expect(phone.hear().first?["t"] as? String == "welcome")
        #expect(hub.connected(where: { $0.id.hasPrefix("bt-") }) == 1)

        // Far more than the stream holds at once: it goes out as room is made.
        let art = String(repeating: "a", count: 50_000)
        c.send(["t": "art", "data": art])
        #expect(phone.hear().first?["data"] as? String == art)
    }

    @Test func thePhoneGoingAwayClosesIt() {
        let hub = Hub(pairing: PairingStore(path: tempFile()), laptop: "Mac")
        let (c, phone) = link(hub)
        var finished = false
        c.onFinished = { finished = true }
        phone.say(#"{"t":"hello","v":1,"device":"iPhone","token":"nope"}"#)
        #expect(phone.hear().first?["reason"] as? String == "token")
        #expect(hub.isOpen(c))
        phone.out.close()
        let end = Date().addingTimeInterval(2)
        while !finished, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        #expect(finished)
        #expect(!hub.isOpen(c))
    }
}

@Suite struct AppTapTests {
    @Test func inFrontItIsPutAwayAndTheNextTapBringsItBack() {
        #expect(AppTap.decide(inFront: true, showing: 2, putAway: 0) == .minimise)
        #expect(AppTap.decide(inFront: false, showing: 0, putAway: 2) == .restore)
        #expect(AppTap.decide(inFront: true, showing: 0, putAway: 2) == .restore) // macOS may keep it active with no windows up
    }

    @Test func behindAnotherAppOrWithNothingToBringBackItOpensAsBefore() {
        #expect(AppTap.decide(inFront: false, showing: 1, putAway: 0) == .open)
        #expect(AppTap.decide(inFront: false, showing: 1, putAway: 1) == .open) // shown again by hand: just come forward
        #expect(AppTap.decide(inFront: true, showing: 0, putAway: 0) == .open) // minimised by hand: opening shows a window
        #expect(AppTap.decide(inFront: false, showing: 0, putAway: 0) == .open)
    }
}
