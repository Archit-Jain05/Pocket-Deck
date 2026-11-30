using System.Runtime.InteropServices;
using Deck.Core;
using Microsoft.Win32.SafeHandles;

namespace Deck.Windows;

/// Drive temperatures from the storage driver. Needs no admin rights: the drive
/// is opened for no access, only to ask it about itself.
public static partial class DiskTemps
{
    const uint ShareReadWrite = 3, OpenExisting = 3, QueryProperty = 0x002D1400;
    const int TemperatureProperty = 52;

    /// The drives that report one (USB drives mostly don't).
    public static IReadOnlyList<TempItem> Read()
    {
        var temps = new List<TempItem>();
        for (var drive = 0; drive < 8; drive++)
        {
            using var handle = CreateFileW($@"\\.\PhysicalDrive{drive}", 0, ShareReadWrite, 0, OpenExisting, 0, 0);
            if (handle.IsInvalid) continue;
            var query = new byte[12]; // STORAGE_PROPERTY_QUERY
            BitConverter.TryWriteBytes(query, TemperatureProperty);
            // STORAGE_TEMPERATURE_DATA_DESCRIPTOR: the sensor count at 12, the first sensor's °C at 26.
            var data = new byte[256];
            if (!DeviceIoControl(handle, QueryProperty, query, query.Length, data, data.Length, out var got, 0) || got < 28) continue;
            var celsius = BitConverter.ToInt16(data, 26);
            if (BitConverter.ToUInt16(data, 12) > 0 && celsius is > 0 and < 150) temps.Add(new TempItem($"Disk {drive}", celsius));
        }
        return temps;
    }

    [LibraryImport("kernel32.dll", StringMarshalling = StringMarshalling.Utf16)]
    private static partial SafeFileHandle CreateFileW(string name, uint access, uint share, nint security, uint disposition, uint flags, nint template);

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool DeviceIoControl(SafeFileHandle device, uint code, byte[] input, int inputSize, [Out] byte[] output, int outputSize, out int returned, nint overlapped);
}
