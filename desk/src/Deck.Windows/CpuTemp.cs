using LibreHardwareMonitor.Hardware;

namespace Deck.Windows;

/// CPU temperature through LibreHardwareMonitorLib (0.9.6: the PawnIO driver,
/// not the WinRing0 one Defender blocks). Without PawnIO installed, or not
/// elevated, readings come back null.
public sealed class CpuTemp : IDisposable
{
    readonly Computer _computer;
    readonly IHardware _cpu;

    CpuTemp(Computer computer, IHardware cpu) => (_computer, _cpu) = (computer, cpu);

    public static CpuTemp? TryOpen()
    {
        try
        {
            var computer = new Computer { IsCpuEnabled = true };
            computer.Open();
            var cpu = computer.Hardware.FirstOrDefault(h => h.HardwareType == HardwareType.Cpu);
            if (cpu is not null) return new CpuTemp(computer, cpu);
            computer.Close();
        }
        catch (Exception)
        {
            // no driver, no CPU support: no temperature
        }
        return null;
    }

    /// °C: "CPU Package" (Intel) or "Core (Tctl/Tdie)" (AMD), else the hottest CPU sensor.
    public double? Read()
    {
        try
        {
            _cpu.Update();
            var temps = _cpu.Sensors.Where(s => s.SensorType == SensorType.Temperature && s.Value is > 0).ToList();
            var pick = temps.FirstOrDefault(s => s.Name is "CPU Package" or "Core (Tctl/Tdie)") ?? temps.MaxBy(s => s.Value);
            return pick?.Value;
        }
        catch (Exception)
        {
            return null;
        }
    }

    public void Dispose() => _computer.Close();
}
