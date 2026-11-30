using System.Management;
using System.Runtime.InteropServices;
using Deck.Core;
using NAudio.CoreAudioApi;
using global::Windows.Devices.Radios;
using global::Windows.Networking.Connectivity;
using global::Windows.System.Power;
using PowerLineStatus = System.Windows.Forms.PowerLineStatus;

namespace Deck.Windows;

/// Quick settings through supported Windows APIs. Nothing is held between
/// calls; a setting that can't be read is null ("this laptop can't offer it").
/// Airplane mode, night light and Do Not Disturb have no supported API, and
/// battery saver can only be read.
public sealed class WindowsControls : ISystemControls
{
    public async Task<SystemState> ReadAsync()
    {
        IReadOnlyList<Radio> radios = [];
        try { radios = await Radio.GetRadiosAsync(); }
        catch (Exception) { } // no radio access: both show as unavailable

        return new SystemState(
            RadioOn(radios, RadioKind.WiFi),
            Try(WifiName),
            RadioOn(radios, RadioKind.Bluetooth),
            Try(Brightness),
            Try(MicMuted),
            Try(PowerMode),
            Try(BatterySaver));
    }

    public async Task SetAsync(string op, int value)
    {
        switch (op)
        {
            case "wifi": await SetRadioAsync(RadioKind.WiFi, value == 1); break;
            case "bluetooth": await SetRadioAsync(RadioKind.Bluetooth, value == 1); break;
            case "mic_mute": SetMicMuted(value == 1); break;
            case "brightness": SetBrightness((byte)value); break;
            case "power_mode": SetPowerMode(value); break;
            default: throw new ArgumentException($"Unknown system op: {op}", nameof(op));
        }
    }

    static T? Try<T>(Func<T> read)
    {
        try { return read(); }
        catch (Exception) { return default; }
    }

    // Radios (Wi-Fi, Bluetooth)

    static bool? RadioOn(IReadOnlyList<Radio> radios, RadioKind kind)
    {
        var ofKind = radios.Where(r => r.Kind == kind).ToList();
        return ofKind.Count == 0 ? null : ofKind.Any(r => r.State == RadioState.On);
    }

    static async Task SetRadioAsync(RadioKind kind, bool on)
    {
        if (await Radio.RequestAccessAsync() != RadioAccessStatus.Allowed) throw new UnauthorizedAccessException("Radio access refused.");
        var ofKind = (await Radio.GetRadiosAsync()).Where(r => r.Kind == kind).ToList();
        if (ofKind.Count == 0) throw new InvalidOperationException("No such radio.");
        foreach (var radio in ofKind)
        {
            if (await radio.SetStateAsync(on ? RadioState.On : RadioState.Off) != RadioAccessStatus.Allowed)
                throw new UnauthorizedAccessException("The radio wouldn't change.");
        }
    }

    /// The joined Wi-Fi network's name, or null.
    static string? WifiName() => NetworkInformation.GetConnectionProfiles()
        .FirstOrDefault(p => p.IsWlanConnectionProfile && p.GetNetworkConnectivityLevel() != NetworkConnectivityLevel.None)
        ?.ProfileName;

    // Brightness: WMI, which covers the laptop's own panel.
    // ponytail: external monitors (DDC/CI, SetMonitorBrightness) aren't handled; add if the lid is ever closed in use.

    static ManagementObjectCollection Panels(string wmiClass)
    {
        using var search = new ManagementObjectSearcher(@"root\wmi", $"SELECT * FROM {wmiClass} WHERE Active = TRUE");
        return search.Get();
    }

    static int? Brightness()
    {
        using var panels = Panels("WmiMonitorBrightness");
        foreach (ManagementObject panel in panels)
            using (panel) return (byte)panel["CurrentBrightness"];
        return null;
    }

    static void SetBrightness(byte percent)
    {
        using var panels = Panels("WmiMonitorBrightnessMethods");
        var set = false;
        foreach (ManagementObject panel in panels)
        {
            using (panel) panel.InvokeMethod("WmiSetBrightness", [1u, percent]); // timeout in seconds, level
            set = true;
        }
        if (!set) throw new InvalidOperationException("No screen takes a brightness.");
    }

    // Microphone: the default device for calls and the default one, which are usually the same.

    static void WithMics(Action<AudioEndpointVolume> act)
    {
        using var devices = new MMDeviceEnumerator();
        foreach (var role in new[] { Role.Communications, Role.Multimedia })
        {
            if (!devices.TryGetDefaultAudioEndpoint(DataFlow.Capture, role, out var mic)) continue;
            using (mic) act(mic.AudioEndpointVolume);
        }
    }

    /// Muted only if every one of those is: never claim a live microphone is muted.
    static bool? MicMuted()
    {
        bool? muted = null;
        WithMics(v => muted = (muted ?? true) && v.Mute);
        return muted;
    }

    static void SetMicMuted(bool muted)
    {
        var any = false;
        WithMics(v => { v.Mute = muted; any = true; });
        if (!any) throw new InvalidOperationException("No microphone.");
    }

    // Power mode (Settings' "Power mode", Windows 11), kept separately for plugged in and on battery.

    static readonly Guid[] PowerModes =
    [
        new("961cc777-2547-4f9d-8174-7d86181b8a7a"), // best power efficiency
        Guid.Empty,                                  // balanced
        new("ded574b5-45a0-4f42-8737-46345c09c238"), // best performance
    ];

    static bool OnBattery => System.Windows.Forms.SystemInformation.PowerStatus.PowerLineStatus == PowerLineStatus.Offline;

    static int? PowerMode()
    {
        Guid mode;
        var error = OnBattery ? PowerGetUserConfiguredDCPowerMode(out mode) : PowerGetUserConfiguredACPowerMode(out mode);
        var at = Array.IndexOf(PowerModes, mode);
        return error != 0 || at < 0 ? null : at;
    }

    static void SetPowerMode(int mode)
    {
        var guid = PowerModes[mode];
        var error = OnBattery ? PowerSetUserConfiguredDCPowerMode(in guid) : PowerSetUserConfiguredACPowerMode(in guid);
        if (error != 0) throw new System.ComponentModel.Win32Exception((int)error);
    }

    [DllImport("powrprof.dll")] static extern uint PowerGetUserConfiguredACPowerMode(out Guid mode);
    [DllImport("powrprof.dll")] static extern uint PowerGetUserConfiguredDCPowerMode(out Guid mode);
    [DllImport("powrprof.dll")] static extern uint PowerSetUserConfiguredACPowerMode(in Guid mode);
    [DllImport("powrprof.dll")] static extern uint PowerSetUserConfiguredDCPowerMode(in Guid mode);

    /// Null on a machine without a battery.
    static bool? BatterySaver() =>
        PowerManager.BatteryStatus == BatteryStatus.NotPresent ? null : PowerManager.EnergySaverStatus == EnergySaverStatus.On;
}
