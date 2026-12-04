using Deck.Core;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace Deck.Windows;

/// Galaxy Buds connected to this laptop. While a phone looks, one serial link
/// to them stays open: what they send is kept as the latest state, and a
/// setting goes out on it at once. The buds take one program on that link at
/// a time, so while Samsung's own app has it, this can't.
public sealed class BudsSource : IBuds
{
    static readonly TimeSpan Wait = TimeSpan.FromSeconds(3);

    readonly SemaphoreSlim _gate = new(1, 1); // opening or closing the link
    StreamSocket? _socket;
    DataWriter? _writer;
    BudsState? _last;
    TaskCompletionSource _first = new();

    /// The connected buds' name and an open link to them. Null name: none connected.
    /// Null socket with a name: the link is taken.
    static async Task<(string? Name, StreamSocket? Socket)> OpenAsync(CancellationToken ct)
    {
        var paired = await DeviceInformation.FindAllAsync(BluetoothDevice.GetDeviceSelectorFromPairingState(true));
        foreach (var info in paired)
        {
            using var device = await BluetoothDevice.FromIdAsync(info.Id);
            if (device is null || device.ConnectionStatus != BluetoothConnectionStatus.Connected) continue;
            var services = await device.GetRfcommServicesForIdAsync(RfcommServiceId.FromUuid(GalaxyBuds.Service), BluetoothCacheMode.Uncached);
            if (services.Services.Count == 0) continue; // headphones of another make
            var socket = new StreamSocket();
            try
            {
                await socket.ConnectAsync(services.Services[0].ConnectionHostName, services.Services[0].ConnectionServiceName).AsTask(ct);
                return (device.Name, socket);
            }
            catch (Exception e) when (e is OperationCanceledException or System.Runtime.InteropServices.COMException or IOException)
            {
                socket.Dispose();
                return (device.Name, null);
            }
        }
        return (null, null);
    }

    /// Opens the link if it isn't open. Null: it is (a state to send instead when it isn't).
    async Task<BudsState?> EnsureAsync()
    {
        if (_socket is not null) return null;
        using var timeout = new CancellationTokenSource(Wait);
        var (name, socket) = await OpenAsync(timeout.Token);
        if (name is null) return new BudsState(null, false, null, null, null, null, null);
        if (socket is null) return new BudsState(name, true, null, null, null, null, null, Busy: true);
        _socket = socket;
        _writer = new DataWriter(socket.OutputStream);
        _last = new BudsState(name, true, null, null, null, null, null);
        _first = new();
        _ = Task.Run(() => PumpAsync(socket, name));
        return null;
    }

    /// Keeps the latest status the buds send, until the link goes.
    async Task PumpAsync(StreamSocket socket, string name)
    {
        try
        {
            using var reader = new DataReader(socket.InputStream) { InputStreamOptions = InputStreamOptions.Partial };
            var buffer = new List<byte>();
            while (true)
            {
                var n = await reader.LoadAsync(512);
                if (n == 0) break;
                var bytes = new byte[n];
                reader.ReadBytes(bytes);
                buffer.AddRange(bytes);
                foreach (var frame in GalaxyBuds.Frames(buffer))
                    if (GalaxyBuds.Parse(frame) is { } r)
                    {
                        _last = new BudsState(name, true, r.Left, r.Right, r.Case, r.LeftPlace, r.RightPlace, Equaliser: r.Equaliser);
                        _first.TrySetResult();
                    }
            }
        }
        catch (Exception e) when (e is OperationCanceledException or System.Runtime.InteropServices.COMException or IOException or ObjectDisposedException) { }
        finally
        {
            await _gate.WaitAsync();
            try
            {
                if (_socket == socket) { _socket = null; _writer = null; }
                socket.Dispose();
            }
            finally { _gate.Release(); }
        }
    }

    public async Task<BudsState> ReadAsync()
    {
        await _gate.WaitAsync();
        TaskCompletionSource first;
        try
        {
            if (await EnsureAsync() is { } instead) return _last = instead;
            first = _first;
        }
        finally { _gate.Release(); }
        await Task.WhenAny(first.Task, Task.Delay(Wait)); // only just opened: the buds send their status at once
        return _last!;
    }

    public async Task SetAsync(string op, int value)
    {
        await _gate.WaitAsync();
        try
        {
            if (await EnsureAsync() is { } instead) throw new IOException(instead.Busy ? "The buds' link is taken." : "No buds connected.");
            _writer!.WriteBytes(GalaxyBuds.Command(op, value));
            await _writer.StoreAsync().AsTask(new CancellationTokenSource(Wait).Token);
        }
        finally { _gate.Release(); }
    }

    /// Nobody is looking: let go, so the buds' own app can have the link.
    public void Release()
    {
        _gate.Wait();
        try
        {
            _socket?.Dispose(); // the reading ends, and clears the link
        }
        finally { _gate.Release(); }
    }
}
