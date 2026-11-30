using System.Diagnostics;
using System.Net.NetworkInformation;
using Deck.Core;
using Windows.Win32;
using Windows.Win32.System.SystemInformation;
using SystemInformation = System.Windows.Forms.SystemInformation;

namespace Deck.Windows;

/// One `system` reading. Rates and per-core loads need two readings, so the
/// first one lacks them. Whatever fails is null or left out.
public sealed class SystemSampler : IDisposable
{
    static readonly TimeSpan SlowEvery = TimeSpan.FromSeconds(10);

    readonly LenovoFans? _fans = LenovoFans.TryOpen();
    readonly Dictionary<string, (RateMeter In, RateMeter Out)> _rates = [];
    InstanceDataCollectionCollection? _cpuBefore;
    IReadOnlyList<TempItem> _temps = [];
    DateTime _tempsAt;

    public SystemStats Sample(GpuReading? gpu, double? worstFrameMs)
    {
        var now = DateTimeOffset.UtcNow;
        var (cores, clock) = Processor();
        var (commitUsed, commitLimit) = Commit();
        if (DateTime.UtcNow - _tempsAt >= SlowEvery) (_temps, _tempsAt) = (Try(DiskTemps.Read) ?? [], DateTime.UtcNow);
        return new SystemStats(
            cores, clock,
            commitUsed, commitLimit, PageFile(),
            gpu?.Asleep ?? false, gpu?.Clock, gpu?.MemClock, gpu?.MemUsed, gpu?.MemTotal, gpu?.Power, gpu?.PowerLimit,
            Try(() => Disks(now)) ?? [], Try(() => Nets(now)) ?? [], _temps, _fans?.Read() ?? [],
            Try(Battery), worstFrameMs);
    }

    static T? Try<T>(Func<T?> read) where T : class
    {
        try { return read(); }
        catch (Exception) { return null; }
    }

    static InstanceDataCollectionCollection? Counters(string category) => Try(() => new PerformanceCounterCategory(category).ReadCategory());

    /// Each logical processor's load, and the clock the way Task Manager works it out.
    (IReadOnlyList<double> Cores, double? Clock) Processor()
    {
        var before = _cpuBefore;
        var after = _cpuBefore = Counters("Processor Information");
        if (before is null || after is null) return ([], null);
        try
        {
            double Value(string counter, string instance) => CounterSample.Calculate(before[counter]![instance]!.Sample, after[counter]![instance]!.Sample);
            var instances = CoreInstances.Order(after["% Processor Utility"]!.Keys.Cast<string>());
            return (
                [.. instances.Select(i => Math.Round(Math.Clamp(Value("% Processor Utility", i), 0, 100)))],
                Math.Round(after["Processor Frequency"]!["_Total"]!.RawValue * Value("% Processor Performance", "_Total") / 100));
        }
        catch (Exception)
        {
            return ([], null); // a counter isn't there (or is localised)
        }
    }

    static unsafe (long? Used, long? Limit) Commit()
    {
        var m = new MEMORYSTATUSEX { dwLength = (uint)sizeof(MEMORYSTATUSEX) };
        if (!PInvoke.GlobalMemoryStatusEx(ref m)) return (null, null);
        return ((long)(m.ullTotalPageFile - m.ullAvailPageFile), (long)m.ullTotalPageFile);
    }

    static double? PageFile()
    {
        try { return Math.Round(CounterSample.Calculate(Counters("Paging File")!["% Usage"]!["_Total"]!.Sample), 1); }
        catch (Exception) { return null; } // no page file
    }

    (double? In, double? Out) Rates(string key, long totalIn, long totalOut, DateTimeOffset now)
    {
        if (!_rates.TryGetValue(key, out var meters)) _rates[key] = meters = (new RateMeter(), new RateMeter());
        return (meters.In.Add(totalIn, now), meters.Out.Add(totalOut, now));
    }

    List<DiskItem> Disks(DateTimeOffset now)
    {
        var io = Counters("LogicalDisk");
        var disks = new List<DiskItem>();
        // Network drives are left out: asking an unreachable one hangs.
        foreach (var drive in DriveInfo.GetDrives().Where(d => d.DriveType is DriveType.Fixed or DriveType.Removable))
        {
            try
            {
                if (!drive.IsReady) continue;
                var name = drive.Name.TrimEnd('\\');
                // The "per second" counters' raw values are running byte totals.
                var read = io?["Disk Read Bytes/sec"]?[name];
                var write = io?["Disk Write Bytes/sec"]?[name];
                var (r, w) = read is null || write is null ? (null, null) : Rates(name, read.RawValue, write.RawValue, now);
                disks.Add(new DiskItem(name, drive.TotalSize - drive.TotalFreeSpace, drive.TotalSize, r, w));
            }
            catch (IOException) { } // pulled out mid-read
        }
        return disks;
    }

    /// Adapters that are up and have ever carried anything.
    List<NetItem> Nets(DateTimeOffset now)
    {
        var nets = new List<NetItem>();
        foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (!MetricsSampler.Counts(nic)) continue;
            var s = nic.GetIPStatistics();
            if (s.BytesReceived + s.BytesSent == 0) continue;
            var (down, up) = Rates(nic.Id, s.BytesReceived, s.BytesSent, now);
            nets.Add(new NetItem(nic.Name, down ?? 0, up ?? 0));
        }
        return nets;
    }

    static BatteryItem? Battery()
    {
        var windows = SystemInformation.PowerStatus;
        if (windows.BatteryChargeStatus.HasFlag(BatteryChargeStatus.NoSystemBattery)) return null;
        var report = global::Windows.Devices.Power.Battery.AggregateBattery.GetReport();
        return BatteryRules.From(
            plugged: windows.PowerLineStatus == PowerLineStatus.Online,
            rateMw: report.ChargeRateInMilliwatts,
            remainingMwh: report.RemainingCapacityInMilliwattHours,
            fullMwh: report.FullChargeCapacityInMilliwattHours,
            percent: windows.BatteryLifePercent is >= 0 and <= 1 ? windows.BatteryLifePercent * 100 : null,
            secondsLeft: windows.BatteryLifeRemaining);
    }

    public void Dispose() => _fans?.Dispose();
}
