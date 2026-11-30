using System.Runtime.InteropServices;

namespace Deck.Windows;

/// Whether the NVIDIA GPU is powered, from what Plug and Play already knows
/// about the device. Asking this way doesn't wake a sleeping one; asking NVML does.
public static partial class NvidiaPower
{
    const string DisplayClass = "{4d36e968-e325-11ce-bfc1-08002be10318}";
    const uint ByClass = 0x200, PresentOnly = 0x100;
    const int AsleepD3 = 4; // DEVICE_POWER_STATE PowerDeviceD3

    /// True whenever it can't be told (no such device, or the call fails).
    public static Func<bool> AwakeCheck()
    {
        if (Find() is not { } device) return () => true;
        return () =>
        {
            var key = new PropertyKey(new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), 32); // DEVPKEY_Device_PowerData
            var data = new byte[128]; // CM_POWER_DATA: its size, then the most recent power state
            var size = (uint)data.Length;
            return CM_Get_DevNode_PropertyW(device, in key, out _, data, ref size, 0) != 0 || BitConverter.ToInt32(data, 4) != AsleepD3;
        };
    }

    static uint? Find()
    {
        if (CM_Get_Device_ID_List_SizeW(out var length, DisplayClass, ByClass | PresentOnly) != 0) return null;
        var ids = new char[length];
        if (CM_Get_Device_ID_ListW(DisplayClass, ids, length, ByClass | PresentOnly) != 0) return null;
        var id = new string(ids).Split('\0').FirstOrDefault(i => i.StartsWith(@"PCI\VEN_10DE", StringComparison.OrdinalIgnoreCase));
        return id is not null && CM_Locate_DevNodeW(out var device, id, 0) == 0 ? device : null;
    }

    [StructLayout(LayoutKind.Sequential)]
    readonly record struct PropertyKey(Guid Category, uint Id);

    [LibraryImport("cfgmgr32.dll", StringMarshalling = StringMarshalling.Utf16)]
    private static partial int CM_Get_Device_ID_List_SizeW(out uint length, string filter, uint flags);

    [LibraryImport("cfgmgr32.dll", StringMarshalling = StringMarshalling.Utf16)]
    private static partial int CM_Get_Device_ID_ListW(string filter, [Out] char[] buffer, uint length, uint flags);

    [LibraryImport("cfgmgr32.dll", StringMarshalling = StringMarshalling.Utf16)]
    private static partial int CM_Locate_DevNodeW(out uint device, string id, uint flags);

    [LibraryImport("cfgmgr32.dll")]
    private static partial int CM_Get_DevNode_PropertyW(uint device, in PropertyKey key, out uint type, [Out] byte[] buffer, ref uint size, uint flags);
}
