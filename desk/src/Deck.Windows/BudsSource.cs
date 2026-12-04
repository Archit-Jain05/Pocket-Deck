using Deck.Core;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace Deck.Windows;

/// Galaxy Buds connected to this laptop: opens their serial link, takes the
/// status they send, and lets go. Sends them nothing.
public sealed class BudsSource : IBuds
{
    static readonly TimeSpan Wait = TimeSpan.FromSeconds(3);
    BudsState? _last;

    public async Task<BudsState> ReadAsync()
    {
        var paired = await DeviceInformation.FindAllAsync(BluetoothDevice.GetDeviceSelectorFromPairingState(true));
        foreach (var info in paired)
        {
            using var device = await BluetoothDevice.FromIdAsync(info.Id);
            if (device is null || device.ConnectionStatus != BluetoothConnectionStatus.Connected) continue;
            var services = await device.GetRfcommServicesForIdAsync(RfcommServiceId.FromUuid(GalaxyBuds.Service), BluetoothCacheMode.Uncached);
            if (services.Services.Count == 0) continue; // headphones of another make
            var now = await Listen(services.Services[0]);
            var state = now is null
                ? _last is { } old && old.Name == device.Name ? old with { Connected = true } : new BudsState(device.Name, true, null, null, null, null, null)
                : new BudsState(device.Name, true, now.Left, now.Right, now.Case, now.LeftPlace, now.RightPlace);
            return _last = state;
        }
        return _last = new BudsState(null, false, null, null, null, null, null);
    }

    static async Task<BudsReading?> Listen(RfcommDeviceService service)
    {
        using var socket = new StreamSocket();
        using var timeout = new CancellationTokenSource(Wait);
        try
        {
            await socket.ConnectAsync(service.ConnectionHostName, service.ConnectionServiceName).AsTask(timeout.Token);
            using var reader = new DataReader(socket.InputStream) { InputStreamOptions = InputStreamOptions.Partial };
            var buffer = new List<byte>();
            while (true)
            {
                var n = await reader.LoadAsync(512).AsTask(timeout.Token);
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
