using System.Diagnostics;
using System.Net.NetworkInformation;
using Deck.Core;
using Windows.Win32;
using Windows.Win32.System.SystemInformation;

namespace Deck.Windows;

/// One `stats` reading. CPU and RAM always work; anything else that fails is null.
public sealed class MetricsSampler : IDisposable
{
    readonly PerformanceCounter? _cpu = OpenCpuCounter();
    readonly CpuTemp? _cpuTemp = CpuTemp.TryOpen();
    readonly GpuPoller _gpu;
    GpuReading? _gpuNow;
    SystemSampler? _system;
    RateMeter _down = new(), _up = new();

    // NVML opens on the first read, so a sleeping GPU is not woken just by starting to watch.
    Nvml? _nvml;
    bool _nvmlTried;

    public MetricsSampler() => _gpu = new GpuPoller(NvidiaPower.AwakeCheck(), ReadGpu, TimeProvider.System);

    GpuReading? ReadGpu()
    {
        if (!_nvmlTried) (_nvml, _nvmlTried) = (Nvml.TryOpen(), true);
        return _nvml?.Read();
    }

    /// GPU busy right now, for the game check: null without a GPU, or while it sleeps.
    public double? GpuLoad() => _gpu.LoadNow();

    /// Starts rates afresh, so a pause in sampling isn't averaged in.
    public void Restart()
    {
        (_down, _up) = (new RateMeter(), new RateMeter());
        DropDetails();
    }

    /// The rest of the system, from the same moment as the last [Sample].
    public SystemStats Details(double? worstFrameMs) => (_system ??= new SystemSampler()).Sample(_gpuNow, worstFrameMs);

    /// No phone is watching: let the details' sources go.
    public void DropDetails()
    {
        _system?.Dispose();
        _system = null;
    }

    public Stats Sample(double? fps)
    {
        var (used, total) = Memory();
        var (rx, tx) = NetworkTotals();
        var now = DateTimeOffset.UtcNow;
        _gpuNow = _gpu.Poll();
        return new Stats(
            Cpu: Math.Clamp(_cpu?.NextValue() ?? 0, 0, 100),
            Gpu: _gpuNow?.Load,
            CpuTemp: _cpuTemp?.Read(),
            GpuTemp: _gpuNow?.Temp,
            RamUsed: used,
            RamTotal: total,
            Down: _down.Add(rx, now) ?? 0,
            Up: _up.Add(tx, now) ?? 0,
            Fps: fps);
    }

    static PerformanceCounter? OpenCpuCounter()
    {
        foreach (var (category, counter) in new[] { ("Processor Information", "% Processor Utility"), ("Processor", "% Processor Time") })
        {
            try
            {
                var c = new PerformanceCounter(category, counter, "_Total");
                _ = c.NextValue(); // the first reading is always 0
                return c;
            }
            catch (Exception)
            {
                // that counter isn't there (or is localised): try the next
            }
        }
        return null;
    }

    static unsafe (long Used, long Total) Memory()
    {
        var m = new MEMORYSTATUSEX { dwLength = (uint)sizeof(MEMORYSTATUSEX) };
        if (!PInvoke.GlobalMemoryStatusEx(ref m)) return (0, 0);
        return ((long)(m.ullTotalPhys - m.ullAvailPhys), (long)m.ullTotalPhys);
    }

    static (long Received, long Sent) NetworkTotals()
    {
        long rx = 0, tx = 0;
        foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (!Counts(nic)) continue;
            var s = nic.GetIPStatistics();
            rx += s.BytesReceived;
            tx += s.BytesSent;
        }
        return (rx, tx);
    }

    /// An adapter that's up and carries real traffic.
    internal static bool Counts(NetworkInterface nic) =>
        nic.OperationalStatus == OperationalStatus.Up
        && nic.NetworkInterfaceType is not (NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel)
        && AdapterRules.IsAdapter(nic.Name);

    public void Dispose()
    {
        _cpu?.Dispose();
        _cpuTemp?.Dispose();
        _nvml?.Dispose();
        _system?.Dispose();
    }
}
