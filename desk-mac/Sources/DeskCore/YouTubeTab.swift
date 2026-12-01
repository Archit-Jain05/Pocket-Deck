import Foundation

/// A YouTube (or YouTube Music) tab, as the script run in it reports it.
public struct YouTubeTab: Equatable {
    public var playing: Bool
    public var position: Double
    public var duration: Double // 0 for a live stream
    public var title: String
    public var artist: String
    public var art: String
    public var id: String // the video id
    public var music: Bool
    /// The page's like button: nil where there isn't one.
    public var liked: Bool?

    /// Run in the tab by the browser. Single quotes only and no backslashes:
    /// it travels inside an AppleScript string. Empty when the tab has no video.
    public static let script = """
        (function(){var v=document.querySelector('video');if(!v||!v.currentSrc)return '';\
        var m=navigator.mediaSession&&navigator.mediaSession.metadata;\
        var a=m&&m.artwork&&m.artwork.length?m.artwork[m.artwork.length-1].src:'';\
        var r=document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer');\
        var l=document.querySelector('like-button-view-model button');\
        return JSON.stringify({playing:!v.paused&&!v.ended,position:v.currentTime,\
        duration:isFinite(v.duration)?v.duration:0,\
        title:(m&&m.title)||document.title.replace(/ - YouTube( Music)?$/,''),artist:(m&&m.artist)||'',art:a,\
        id:new URLSearchParams(location.search).get('v')||'',music:location.host.indexOf('music.')===0,\
        liked:r?r.getAttribute('like-status')==='LIKE':(l?l.getAttribute('aria-pressed')==='true':null)})})()
        """

    /// Presses the tab's like button if it isn't already as `liked` asks.
    /// 'none' when the page has no like button. Same quoting rules as `script`.
    public static func likeScript(_ liked: Bool) -> String {
        """
        (function(){var want=\(liked);\
        var r=document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer');\
        if(r){if((r.getAttribute('like-status')==='LIKE')!==want){\
        var b=r.querySelector('#button-shape-like button')||r.querySelector('.like');if(!b)return 'none';b.click();}return 'ok';}\
        var l=document.querySelector('like-button-view-model button');if(!l)return 'none';\
        if((l.getAttribute('aria-pressed')==='true')!==want)l.click();return 'ok';})()
        """
    }

    /// Which tabs are asked.
    public static func isYouTube(_ url: String) -> Bool {
        url.contains("youtube.com/watch") || url.contains("music.youtube.com")
    }

    public static func parse(_ json: String) -> YouTubeTab? {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              let title = o["title"] as? String, !title.isEmpty else { return nil }
        return YouTubeTab(
            playing: o["playing"] as? Bool ?? false,
            position: (o["position"] as? NSNumber)?.doubleValue ?? 0,
            duration: (o["duration"] as? NSNumber)?.doubleValue ?? 0,
            title: title, artist: o["artist"] as? String ?? "", art: o["art"] as? String ?? "",
            id: o["id"] as? String ?? "", music: o["music"] as? Bool ?? false, liked: o["liked"] as? Bool)
    }

    /// The page's own cover if it's on YouTube's image servers, else the video's thumbnail.
    public var cover: URL? {
        if let url = Cover.allowed(art) { return url }
        guard id.count == 11, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
    }
}

/// Covers are only fetched over https from the players' own image servers
/// (Spotify's, YouTube's and YouTube Music's).
public enum Cover {
    static let hosts = ["scdn.co", "spotifycdn.com", "ytimg.com", "googleusercontent.com", "ggpht.com"]

    public static func allowed(_ s: String) -> URL? {
        guard let url = URL(string: s), url.scheme == "https", let host = url.host?.lowercased(),
              hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        return url
    }
}
