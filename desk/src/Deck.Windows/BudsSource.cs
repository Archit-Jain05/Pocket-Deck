using Deck.Core;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace Deck.Windows;

/// Galaxy Buds connected to this laptop: opens their serial link, takes the
/// status they send (or sends a setting), and lets go. The buds take one
/// program on that link at a time, so while Samsung's own app has it, this
/// can't.
public sealed class BudsSource : IBuds
{
    const int InUse = unchecked((int)0x80072740); // WSAEADDRINUSE
    static readonly TimeSpan Wait = TimeSpan.FromSeconds(3);
    BudsState? _last;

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

    public async Task<BudsState> ReadAsync()
    {
        using var timeout = new CancellationTokenSource(Wait);
        var (name, socket) = await OpenAsync(timeout.Token);
        if (name is null) return _last = new BudsState(null, false, null, null, null, null, null);
        if (socket is null) return _last = new BudsState(name, true, null, null, null, null, null, Busy: true);
        using (socket)
        {
            var now = await Listen(socket, timeout.Token);
            return _last = now is null
                ? _last is { Name: var n } old && n == name ? old with { Connected = true, Busy = false } : new BudsState(name, true, null, null, null, null, null)
                : new BudsState(name, true, now.Left, now.Right, now.Case, now.LeftPlace, now.RightPlace);
        }
    }

    public async Task SetNoiseAsync(int mode)
    {
        using var timeout = new CancellationTokenSource(Wait);
        var (name, socket) = await OpenAsync(timeout.Token);
        if (socket is null) throw new IOException(name is null ? "No buds connected." : "The buds' link is taken.");
        using (socket)
        {
            using var writer = new DataWriter(socket.OutputStream);
            writer.WriteBytes(GalaxyBuds.NoiseControl(mode));
            await writer.StoreAsync().AsTask(timeout.Token);
            await Task.Delay(400, timeout.Token); // let it arrive before the link closes
        }
    }

    static async Task<BudsReading?> Listen(StreamSocket socket, CancellationToken ct)
    {
        using var reader = new DataReader(socket.InputStream) { InputStreamOptions = InputStreamOptions.Partial };
        var buffer = new List<byte>();
        try
        {
            while (true)
            {
                var n = await reader.LoadAsync(512).AsTask(ct);
                var bytes = new byte[n];
                reader.ReadBytes(bytes);
                buffer.AddRange(bytes);
                foreach (var frame in GalaxyBuds.Frames(buffer))
                    if (GalaxyBuds.Parse(frame) is { } reading) return reading;
            }
        }
        catch (Exception e) when (e is OperationCanceledException or System.Runtime.InteropServices.COMException or IOException) { return null; }
    }
}
