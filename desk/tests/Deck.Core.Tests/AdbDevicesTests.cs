namespace Deck.Core.Tests;

public class AdbDevicesTests
{
    [Fact] public void Only_ready_devices_count() => Assert.Equal(
        new[] { "RZCY621AGJF", "192.168.29.24:44141" },
        AdbDevices.ParseSerials("List of devices attached\nRZCY621AGJF\tdevice\nemulator-5554\toffline\n192.168.29.24:44141\tdevice\nX\tunauthorized\n\n"));

    [Fact] public void Windows_line_endings_and_daemon_noise_are_fine() => Assert.Equal(
        new[] { "RZCY621AGJF" },
        AdbDevices.ParseSerials("* daemon not running; starting now at tcp:5037\r\n* daemon started successfully\r\nList of devices attached\r\nRZCY621AGJF\tdevice\r\n\r\n"));

    // `adb track-devices`: each list is a 4-hex-digit length then the list; Windows adds \r that the length doesn't count.
    [Fact] public void A_tracked_list_gives_its_ready_devices() {
        var (lists, rest) = AdbDevices.ParseTrack("001b192.168.29.57:43305\tdevice\r\n");
        Assert.Equal(["192.168.29.57:43305"], lists.Single());
        Assert.Equal("", rest);
    }

    [Fact] public void An_empty_list_and_back_to_back_lists_are_read() {
        var (lists, _) = AdbDevices.ParseTrack("00000019RZCY621AGJF\tunauthorized\r\n0013RZCY621AGJF\tdevice\r\n");
        Assert.Equal(3, lists.Count);
        Assert.Empty(lists[0]);
        Assert.Empty(lists[1]); // not ready yet
        Assert.Equal(["RZCY621AGJF"], lists[2]);
    }

    [Fact] public void A_partial_list_waits_for_the_rest() {
        var (lists, rest) = AdbDevices.ParseTrack("0013RZCY62");
        Assert.Empty(lists);
        Assert.Equal("0013RZCY62", rest);
        Assert.Equal(["RZCY621AGJF"], AdbDevices.ParseTrack(rest + "1AGJF\tdevice\r\n").Lists.Single());
    }

    [Theory]
    [InlineData("RZCY621AGJF tcp:47321 tcp:47321\n", true)]
    [InlineData("UsbFfs tcp:47321 tcp:47321\r\n", true)]
    [InlineData("RZCY621AGJF tcp:8081 tcp:8081\n", false)]
    [InlineData("RZCY621AGJF tcp:147321 tcp:147321\n", false)]
    [InlineData("", false)]
    public void Reverse_is_spotted(string list, bool expected) => Assert.Equal(expected, AdbDevices.HasReverse(list, 47321));

    const string Mdns = "List of discovered mdns services\nadb-RZCY621AGJF-x9xE0q\t_adb-tls-connect._tcp\t192.168.29.24:33629\nadb-OTHERNEIGHBOUR-aB3dEf\t_adb-tls-connect._tcp\t192.168.29.77:41000\nadb-RZCY621AGJF-x9xE0q\t_adb-tls-pairing._tcp\t192.168.29.24:40001\n";

    [Fact] public void Wireless_debugging_services_on_the_network_are_read() => Assert.Equal(
        [("RZCY621AGJF", "192.168.29.24:33629"), ("OTHERNEIGHBOUR", "192.168.29.77:41000")],
        AdbDevices.ParseMdns(Mdns)); // pairing offers are not for connecting

    [Fact] public void Only_a_phone_this_laptop_has_used_is_reconnected() {
        Assert.Equal(["192.168.29.24:33629"], AdbDevices.ToConnect(Mdns, known: ["RZCY621AGJF"], ready: []));
        Assert.Empty(AdbDevices.ToConnect(Mdns, known: [], ready: [])); // a stranger's phone is never knocked on
        Assert.Empty(AdbDevices.ToConnect(Mdns, known: ["RZCY621AGJF"], ready: ["192.168.29.24:33629"])); // already connected
        Assert.Empty(AdbDevices.ToConnect(Mdns, known: ["RZCY621AGJF"], ready: ["RZCY621AGJF"])); // plugged in already
        Assert.Empty(AdbDevices.ToConnect("", known: ["RZCY621AGJF"], ready: []));
    }

    [Theory]
    [InlineData("RZCY621AGJF", true)]
    [InlineData("192.168.29.24:44141", false)]
    [InlineData("adb-RZCY621AGJF-x9xE0q._adb-tls-connect._tcp", false)]
    [InlineData("emulator-5554", false)]
    public void Only_a_serial_that_names_the_phone_is_remembered(string serial, bool remembered) =>
        Assert.Equal(remembered, AdbDevices.IsPhoneSerial(serial));
}
