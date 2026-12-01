import Foundation
import Testing
@testable import DeskCore

final class FakeConn: Connection {
    let id: String
    var sent: [Msg] = []
    init(_ id: String) { self.id = id }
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
        #expect(YouTubeTab.isYouTube("https://www.youtube.com/watch?v=UfcAVejslrU"))
        #expect(!YouTubeTab.isYouTube("https://www.youtube.com/"))
    }
}
