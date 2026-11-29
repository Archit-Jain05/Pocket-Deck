using System.Runtime.InteropServices;

namespace Deck.Windows;

/// The first NVIDIA GPU, through nvml.dll from the driver.
public sealed partial class Nvml : IDisposable
{
    readonly nint _device;

    Nvml(nint device) => _device = device;

    /// Null without an NVIDIA driver or GPU.
    public static Nvml? TryOpen()
    {
        try
        {
            if (nvmlInit_v2() != 0) return null;
            if (nvmlDeviceGetHandleByIndex_v2(0, out var device) == 0) return new Nvml(device);
            nvmlShutdown();
            return null;
        }
        catch (Exception e) when (e is DllNotFoundException or EntryPointNotFoundException)
        {
            return null;
        }
    }

    /// GPU busy, 0..100.
    public double? GpuLoad() => nvmlDeviceGetUtilizationRates(_device, out var u) == 0 ? u.Gpu : null;

    /// °C.
    public double? GpuTemp() => nvmlDeviceGetTemperature(_device, 0 /* NVML_TEMPERATURE_GPU */, out var t) == 0 ? t : null;

    public void Dispose() => nvmlShutdown();

    [StructLayout(LayoutKind.Sequential)]
    struct Utilization { public uint Gpu, Memory; }

    [LibraryImport("nvml.dll")] private static partial int nvmlInit_v2();
    [LibraryImport("nvml.dll")] private static partial int nvmlShutdown();
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetHandleByIndex_v2(uint index, out nint device);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetUtilizationRates(nint device, out Utilization utilization);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetTemperature(nint device, int sensor, out uint temp);
}
