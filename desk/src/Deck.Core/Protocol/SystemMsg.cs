namespace Deck.Core;

// Laptop → phone: everything the system stats screen shows beyond `stats`.
// Sent after each `stats` while a phone is subscribed.

/// Loads and the page file in %, clocks in MHz, power in W, memory in bytes.
/// Null (or an empty list) is something the laptop can't read.
public sealed record SystemStats(
    IReadOnlyList<double> Cores, double? CpuClock,
    long? CommitUsed, long? CommitLimit, double? PageFile,
    bool GpuAsleep, double? GpuClock, double? GpuMemClock, long? GpuMemUsed, long? GpuMemTotal, double? GpuPower, double? GpuPowerLimit,
    IReadOnlyList<DiskItem> Disks, IReadOnlyList<NetItem> Nets, IReadOnlyList<TempItem> Temps, IReadOnlyList<FanItem> Fans,
    BatteryItem? Battery, double? FrameMsMax) : Msg;

/// Space in bytes, rates in B/s.
public sealed record DiskItem(string Name, long Used, long Total, double? Read, double? Write);
public sealed record NetItem(string Name, double Down, double Up);
public sealed record TempItem(string Name, double C);
public sealed record FanItem(string Name, int Rpm);

/// Watts is positive charging, negative draining. Minutes is to full while charging, else left.
public sealed record BatteryItem(double Percent, bool Charging, bool Plugged, double? Watts, int? Minutes);
