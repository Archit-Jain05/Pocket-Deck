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
    RateMeter _down = new(), _up = new();

    public Nvml? Nvml { get; } = Nvml.TryOpen();

    /// Starts network rates afresh, so a pause in sampling isn't averaged in.
    public void Restart() => (_down, _up) = (new RateMeter(), new RateMeter());

    public Stats Sample(double? fps)
    {
        var (used, total) = Memory();
        var (rx, tx) = NetworkTotals();
        var now = DateTimeOffset.UtcNow;
        return new Stats(
            Cpu: Math.Clamp(_cpu?.NextValue() ?? 0, 0, 100),
            Gpu: Nvml?.GpuLoad(),
            CpuTemp: _cpuTemp?.Read(),
            GpuTemp: Nvml?.GpuTemp(),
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
            if (nic.OperationalStatus != OperationalStatus.Up || nic.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel || !AdapterRules.IsAdapter(nic.Name)) continue;
            var s = nic.GetIPStatistics();
            rx += s.BytesReceived;
            tx += s.BytesSent;
        }
        return (rx, tx);
    }

    public void Dispose()
    {
        _cpu?.Dispose();
        _cpuTemp?.Dispose();
        Nvml?.Dispose();
    }
}
