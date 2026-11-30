using System.Management;
using Deck.Core;

namespace Deck.Windows;

/// Fan speeds from a Lenovo gaming laptop's WMI classes (Legion, LOQ), read
/// only. They need admin rights, which Desk has. Other machines have no fans here.
// ponytail: Lenovo only (LibreHardwareMonitor finds no fans on this laptop); add its motherboard sensors for other machines.
public sealed class LenovoFans : IDisposable
{
    readonly ManagementObject _source;
    readonly (string Name, Func<ManagementObject, int> Rpm)[] _fans;

    LenovoFans(ManagementObject source, (string, Func<ManagementObject, int>)[] fans) => (_source, _fans) = (source, fans);

    /// Newer models answer through LENOVO_OTHER_METHOD, older ones through LENOVO_FAN_METHOD.
    public static LenovoFans? TryOpen() =>
        TryOpen("LENOVO_OTHER_METHOD", [("CPU", o => Feature(o, 0x04030001)), ("GPU", o => Feature(o, 0x04030002))])
        ?? TryOpen("LENOVO_FAN_METHOD", [("Fan 1", o => Fan(o, 0)), ("Fan 2", o => Fan(o, 1))]);

    static LenovoFans? TryOpen(string type, (string, Func<ManagementObject, int>)[] fans)
    {
        try
        {
            using var search = new ManagementObjectSearcher(@"root\WMI", $"SELECT * FROM {type}");
            if (search.Get().Cast<ManagementObject>().FirstOrDefault() is not { } source) return null;
            var found = new LenovoFans(source, fans);
            if (found.Read().Count > 0) return found;
            found.Dispose();
        }
        catch (Exception)
        {
            // not this machine, or no admin rights
        }
        return null;
    }

    public IReadOnlyList<FanItem> Read()
    {
        var speeds = new List<FanItem>();
        foreach (var (name, rpm) in _fans)
        {
            try { speeds.Add(new FanItem(name, rpm(_source))); }
            catch (Exception) { } // that fan isn't there
        }
        return speeds;
    }

    static int Feature(ManagementObject source, uint id) => Call(source, "GetFeatureValue", "IDs", id, "Value");

    static int Fan(ManagementObject source, byte fan) => Call(source, "Fan_GetCurrentFanSpeed", "FanID", fan, "CurrentFanSpeed");

    static int Call(ManagementObject source, string method, string argument, object value, string result)
    {
        using var input = source.GetMethodParameters(method);
        input[argument] = value;
        using var output = source.InvokeMethod(method, input, null);
        return Convert.ToInt32(output[result]);
    }

    public void Dispose() => _source.Dispose();
}
