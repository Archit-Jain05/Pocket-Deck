/// What a tap on an app's tile does when the app is running: like a tap on
/// its window's tile, a second tap puts it away and a third brings it back.
public enum AppTap: Equatable {
    case minimise, restore, open

    /// `inFront`: it's the active app. `showing`: its windows on screen.
    /// `putAway`: the windows the last tap minimised that are still minimised.
    public static func decide(inFront: Bool, showing: Int, putAway: Int) -> AppTap {
        if inFront && showing > 0 { return .minimise }
        if showing == 0 && putAway > 0 { return .restore }
        return .open // behind another app, or nothing of ours to bring back: open it as usual
    }
}
