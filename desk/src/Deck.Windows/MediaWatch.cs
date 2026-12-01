using System.Diagnostics;
using Deck.Core;
using Icon = Deck.Core.Icon;
using Windows.ApplicationModel;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;
using Manager = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager;
using Session = Windows.Media.Control.GlobalSystemMediaTransportControlsSession;
using Status = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionPlaybackStatus;

namespace Deck.Windows;

/// What Windows says is playing (the session the media keys act on: Spotify,
/// browsers, VLC...), told by its events. Reads it, and seeks when asked.
public sealed class MediaWatch : IDisposable
{
    static readonly TimeSpan Settle = TimeSpan.FromMilliseconds(100); // events that come together, one read
    static readonly MediaState Nothing = new("stopped", "", "", "", 0, 0, false);

    readonly Lock _gate = new();
    readonly SemaphoreSlim _reading = new(1, 1);
    readonly System.Threading.Timer _debounce;
    readonly List<Icon> _art = []; // the last two: a phone may ask just as the track changes
    Manager? _manager;
    Session? _session;
    MediaState _last = Nothing;
    long _readAt;
    double _rate = 1;
    bool _disposed;
    bool _pending; // a read is already on its way

    // The artwork is only decoded again after the track's properties change:
    // timeline events can come every second, in the middle of a game.
    volatile bool _artStale = true;
    string? _artKey;

    /// Within a moment of a change, and only when something differs.
    public event Action<MediaState>? Changed;

    public MediaWatch() => _debounce = new System.Threading.Timer(_ => _ = ReadAsync());

    /// Starts listening. Without the Windows service, nothing ever plays.
    public async Task StartAsync()
    {
        try
        {
            var manager = await Manager.RequestAsync();
            manager.CurrentSessionChanged += (_, _) => Attach();
            manager.SessionsChanged += (_, _) => Attach();
            _manager = manager;
            Attach();
        }
        catch (Exception)
        {
            // no media controls on this Windows
        }
    }

    /// The last state read, with the position moved on to now.
    public MediaState Current
    {
        get
        {
            lock (_gate)
                return _last with { Position = MediaRules.PositionNow(_last.Position, Stopwatch.GetElapsedTime(_readAt), _last.State == "playing", _rate, _last.Duration) };
        }
    }

    /// The `icon` reply for an artwork key, if it is one of ours.
    public Icon? Art(string key)
    {
        lock (_gate) return _art.Find(a => a.Key == key);
    }

    /// Moves playback to [position] seconds from the start, if the app allows it.
    public async Task SeekAsync(double position)
    {
        try
        {
            Session? s;
            lock (_gate) s = _session;
            if (s is null || !s.GetPlaybackInfo().Controls.IsPlaybackPositionEnabled) return;
            var t = s.GetTimelineProperties();
            var to = t.StartTime + TimeSpan.FromSeconds(MediaRules.ClampSeek(position, (t.EndTime - t.StartTime).TotalSeconds));
            await s.TryChangePlaybackPositionAsync(to.Ticks);
        }
        catch (Exception)
        {
            // the app closed or refused: the phone keeps showing where it really is
        }
    }

    void Attach()
    {
        try
        {
            lock (_gate)
            {
                if (_disposed) return;
                Detach();
                _session = _manager?.GetCurrentSession();
                if (_session is not null)
                {
                    _session.MediaPropertiesChanged += OnMedia;
                    _session.PlaybackInfoChanged += OnPlayback;
                    _session.TimelinePropertiesChanged += OnTimeline;
                }
            }
        }
        catch (Exception)
        {
            // the session vanished while we took it: the next change brings another
        }
        _artStale = true;
        Soon();
    }

    void Detach()
    {
        if (_session is null) return;
        try
        {
            _session.MediaPropertiesChanged -= OnMedia;
            _session.PlaybackInfoChanged -= OnPlayback;
            _session.TimelinePropertiesChanged -= OnTimeline;
        }
        catch (Exception)
        {
            // its app has gone
        }
        _session = null;
    }

    void OnMedia(Session s, object e)
    {
        _artStale = true;
        Soon();
    }

    void OnPlayback(Session s, object e) => Soon();
    void OnTimeline(Session s, object e) => Soon();

    void Soon()
    {
        lock (_gate)
        {
            // Not put off by later events: a track change brings several in a row.
            if (_disposed || _pending) return;
            _pending = true;
            _debounce.Change(Settle, Timeout.InfiniteTimeSpan);
        }
    }

    async Task ReadAsync()
    {
        await _reading.WaitAsync();
        lock (_gate) _pending = false; // changes from here on need another read
        try
        {
            Session? s;
            lock (_gate) s = _session;
            var (state, rate) = s is null ? (Nothing, 1) : await ReadAsync(s);
            lock (_gate)
            {
                if (_disposed) return;
                (_readAt, _rate) = (Stopwatch.GetTimestamp(), rate);
                if (state == _last) return;
                _last = state;
            }
            Changed?.Invoke(state);
        }
        catch (Exception)
        {
            // half-gone session: the next event reads again
        }
        finally { _reading.Release(); }
    }

    async Task<(MediaState State, double Rate)> ReadAsync(Session s)
    {
        var newArt = _artStale;
        _artStale = false; // before reading: a change from here on marks it again
        var properties = await s.TryGetMediaPropertiesAsync();
        if (newArt) _artKey = await ReadArtAsync(properties?.Thumbnail);
        var info = s.GetPlaybackInfo();
        var t = s.GetTimelineProperties();
        var state = info.PlaybackStatus switch { Status.Playing => "playing", Status.Paused or Status.Changing => "paused", _ => "stopped" };
        var rate = info.PlaybackRate ?? 1;
        var duration = Math.Max(0, (t.EndTime - t.StartTime).TotalSeconds);
        // Some apps never date their timeline (it reads as the year 1601).
        var age = t.LastUpdatedTime.Year < 2000 ? TimeSpan.Zero : DateTimeOffset.Now - t.LastUpdatedTime;
        var position = MediaRules.PositionNow((t.Position - t.StartTime).TotalSeconds, age, state == "playing", rate, duration);
        return (new MediaState(
            state,
            MediaRules.Trim(properties?.Title ?? ""),
            MediaRules.Trim(properties?.Artist ?? ""),
            MediaRules.Trim(AppName(s.SourceAppUserModelId)),
            position,
            duration,
            duration > 0 && info.Controls.IsPlaybackPositionEnabled,
            _artKey), rate);
    }

    static string AppName(string id)
    {
        try { return AppInfo.GetFromAppUserModelId(id).DisplayInfo.DisplayName; }
        catch (Exception) { return MediaRules.AppName(id); } // not a registered app
    }

    /// The thumbnail as a small JPEG (a few kB, so it's there at once), kept for
    /// the phones; its key, or null.
    async Task<string?> ReadArtAsync(IRandomAccessStreamReference? thumbnail)
    {
        if (thumbnail is null) return null;
        try
        {
            using var source = await thumbnail.OpenReadAsync();
            var decoder = await BitmapDecoder.CreateAsync(source);
            var (width, height) = MediaRules.ArtSize(decoder.PixelWidth, decoder.PixelHeight);
            var scale = new BitmapTransform { ScaledWidth = width, ScaledHeight = height, InterpolationMode = BitmapInterpolationMode.Fant };
            using var bitmap = await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Ignore,
                scale, ExifOrientationMode.IgnoreExifOrientation, ColorManagementMode.DoNotColorManage);
            using var target = new InMemoryRandomAccessStream();
            var encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.JpegEncoderId, target);
            encoder.SetSoftwareBitmap(bitmap);
            await encoder.FlushAsync();
            var image = new byte[target.Size];
            using (var reader = new DataReader(target.GetInputStreamAt(0)))
            {
                await reader.LoadAsync((uint)image.Length);
                reader.ReadBytes(image);
            }
            var key = MediaRules.ArtKey(image);
            if (MediaRules.ArtMessage(key, image) is not { } message) return null;
            lock (_gate)
            {
                _art.RemoveAll(a => a.Key == key);
                _art.Add(message);
                if (_art.Count > 2) _art.RemoveAt(0);
            }
            return key;
        }
        catch (Exception)
        {
            return null; // unreadable artwork: show none
        }
    }

    public void Dispose()
    {
        lock (_gate)
        {
            _disposed = true;
            Detach();
        }
        _debounce.Dispose();
    }
}
