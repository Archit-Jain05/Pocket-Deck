using Deck.Core;
using NAudio.CoreAudioApi;

namespace Deck.Windows;

/// The default output device's master volume, following it when the default changes.
public sealed class Volume : IDisposable
{
    readonly MMDeviceEnumerator _devices = new();
    readonly MMDeviceNotificationClient _notifications;
    readonly Lock _gate = new();
    readonly System.Threading.Timer _debounce;
    MMDevice? _device;

    /// Level 0..1 and mute, at most every 100 ms.
    public event Action<double, bool>? Changed;

    Volume()
    {
        _debounce = new System.Threading.Timer(_ => Changed?.Invoke(Level, Muted));
        Bind();
        _notifications = _devices.CreateNotificationClient(useSynchronizationContext: false);
        _notifications.DefaultDeviceChanged += (_, e) =>
        {
            if (e.Flow == DataFlow.Render && e.Role == Role.Multimedia) ThreadPool.QueueUserWorkItem(_ => Bind());
        };
    }

    /// Null when the laptop has no audio system to control.
    public static Volume? TryOpen()
    {
        try { return new Volume(); }
        catch (Exception) { return null; }
    }

    public double Level { get { lock (_gate) return _device?.AudioEndpointVolume.MasterVolumeLevelScalar ?? 0; } }
    public bool Muted { get { lock (_gate) return _device?.AudioEndpointVolume.Mute ?? false; } }

    /// up, down, mute or set (with level). Throws ArgumentException otherwise.
    public void Apply(string op, double? level)
    {
        lock (_gate)
        {
            if (_device is null) return;
            var v = _device.AudioEndpointVolume;
            var (to, muted) = VolumeStep.Next(op, v.MasterVolumeLevelScalar, v.Mute, level);
            v.MasterVolumeLevelScalar = (float)to;
            v.Mute = muted;
        }
    }

    void Bind()
    {
        lock (_gate)
        {
            if (_device is not null) _device.AudioEndpointVolume.OnVolumeNotification -= OnVolume;
            _device?.Dispose();
            _device = _devices.TryGetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia, out var d) ? d : null;
            if (_device is not null) _device.AudioEndpointVolume.OnVolumeNotification += OnVolume;
        }
        ChangedSoon();
    }

    void OnVolume(AudioVolumeNotificationData _) => ChangedSoon();

    void ChangedSoon() => _debounce.Change(100, Timeout.Infinite);

    public void Dispose()
    {
        _notifications.Dispose();
        _debounce.Dispose();
        lock (_gate) _device?.Dispose();
        _devices.Dispose();
    }
}
