namespace Deck.Core;

/// The only keys a phone can press: modifiers, then one key from a fixed list.
public static class KeyCombo
{
    static readonly Dictionary<string, ushort> Modifiers = new() { ["ctrl"] = 0x11, ["shift"] = 0x10, ["alt"] = 0x12, ["win"] = 0x5B };

    static readonly Dictionary<string, ushort> Keys = BuildKeys();

    static Dictionary<string, ushort> BuildKeys()
    {
        var k = new Dictionary<string, ushort>
        {
            ["enter"] = 0x0D, ["esc"] = 0x1B, ["tab"] = 0x09, ["space"] = 0x20, ["backspace"] = 0x08,
            ["delete"] = 0x2E, ["insert"] = 0x2D, ["home"] = 0x24, ["end"] = 0x23, ["pgup"] = 0x21, ["pgdn"] = 0x22,
            ["up"] = 0x26, ["down"] = 0x28, ["left"] = 0x25, ["right"] = 0x27, ["printscreen"] = 0x2C,
        };
        for (var c = 'a'; c <= 'z'; c++) k[c.ToString()] = (ushort)char.ToUpperInvariant(c);
        for (var c = '0'; c <= '9'; c++) k[c.ToString()] = c;
        for (var n = 1; n <= 24; n++) k[$"f{n}"] = (ushort)(0x70 + n - 1);
        // The phone's keyboard page: punctuation by name ('+' separates a combo), Win on its own, and the numpad.
        foreach (var (name, vk) in new (string, ushort)[]
        {
            ("backtick", 0xC0), ("minus", 0xBD), ("equals", 0xBB), ("lbracket", 0xDB), ("rbracket", 0xDD), ("backslash", 0xDC),
            ("semicolon", 0xBA), ("quote", 0xDE), ("comma", 0xBC), ("period", 0xBE), ("slash", 0xBF),
            ("capslock", 0x14), ("menu", 0x5D), ("win", 0x5B), ("numlock", 0x90),
            ("numdivide", 0x6F), ("nummultiply", 0x6A), ("numsubtract", 0x6D), ("numadd", 0x6B), ("numdecimal", 0x6E),
        }) k[name] = vk;
        for (var n = 0; n <= 9; n++) k[$"num{n}"] = (ushort)(0x60 + n);
        return k;
    }

    /// Virtual-key codes, modifiers first, in the order given. Throws FormatException otherwise.
    public static IReadOnlyList<ushort> Parse(string combo)
    {
        var tokens = combo.ToLowerInvariant().Split('+').Select(t => t.Trim()).ToArray();
        var vks = new List<ushort>();
        for (var i = 0; i < tokens.Length - 1; i++)
        {
            if (!Modifiers.TryGetValue(tokens[i], out var mod) || vks.Contains(mod)) throw new FormatException($"Not a valid shortcut: {combo}");
            vks.Add(mod);
        }
        if (!Keys.TryGetValue(tokens[^1], out var key)) throw new FormatException($"Not a valid shortcut: {combo}");
        vks.Add(key);
        return vks;
    }

    public static ushort MediaKey(string op) => op switch
    {
        "playpause" => 0xB3,
        "next" => 0xB0,
        "prev" => 0xB1,
        "stop" => 0xB2,
        _ => throw new ArgumentException($"Unknown media op: {op}", nameof(op)),
    };
}
