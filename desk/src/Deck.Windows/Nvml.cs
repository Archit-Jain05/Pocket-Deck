using System.Runtime.InteropServices;
using Deck.Core;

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

    /// Everything at once; a figure the card doesn't report is null.
    public GpuReading Read()
    {
        var hasMemory = nvmlDeviceGetMemoryInfo(_device, out var m) == 0;
        return new GpuReading(
            Load: nvmlDeviceGetUtilizationRates(_device, out var u) == 0 ? u.Gpu : null,
            Temp: nvmlDeviceGetTemperature(_device, 0 /* NVML_TEMPERATURE_GPU */, out var t) == 0 ? t : null,
            Clock: nvmlDeviceGetClockInfo(_device, 0 /* NVML_CLOCK_GRAPHICS */, out var core) == 0 ? core : null,
            MemClock: nvmlDeviceGetClockInfo(_device, 2 /* NVML_CLOCK_MEM */, out var memory) == 0 ? memory : null,
            MemUsed: hasMemory ? (long)m.Used : null,
            MemTotal: hasMemory ? (long)m.Total : null,
            Power: nvmlDeviceGetPowerUsage(_device, out var draw) == 0 ? draw / 1000.0 : null, // mW
            PowerLimit: nvmlDeviceGetEnforcedPowerLimit(_device, out var limit) == 0 ? limit / 1000.0 : null);
    }

    public void Dispose() => nvmlShutdown();

    [StructLayout(LayoutKind.Sequential)]
    struct Utilization { public uint Gpu, Memory; }

    [StructLayout(LayoutKind.Sequential)]
    struct Memory { public ulong Total, Free, Used; }

    [LibraryImport("nvml.dll")] private static partial int nvmlInit_v2();
    [LibraryImport("nvml.dll")] private static partial int nvmlShutdown();
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetHandleByIndex_v2(uint index, out nint device);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetUtilizationRates(nint device, out Utilization utilization);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetTemperature(nint device, int sensor, out uint temp);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetClockInfo(nint device, int clock, out uint mhz);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetMemoryInfo(nint device, out Memory memory);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetPowerUsage(nint device, out uint milliwatts);
    [LibraryImport("nvml.dll")] private static partial int nvmlDeviceGetEnforcedPowerLimit(nint device, out uint milliwatts);
}
