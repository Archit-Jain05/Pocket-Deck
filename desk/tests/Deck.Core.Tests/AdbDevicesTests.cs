namespace Deck.Core.Tests;

public class AdbDevicesTests
{
    [Fact] public void Only_ready_devices_count() => Assert.Equal(
        new[] { "RZCY621AGJF", "192.168.29.24:44141" },
        AdbDevices.ParseSerials("List of devices attached\nRZCY621AGJF\tdevice\nemulator-5554\toffline\n192.168.29.24:44141\tdevice\nX\tunauthorized\n\n"));

    [Fact] public void Windows_line_endings_and_daemon_noise_are_fine() => Assert.Equal(
        new[] { "RZCY621AGJF" },
        AdbDevices.ParseSerials("* daemon not running; starting now at tcp:5037\r\n* daemon started successfully\r\nList of devices attached\r\nRZCY621AGJF\tdevice\r\n\r\n"));

    [Theory]
    [InlineData("RZCY621AGJF tcp:47321 tcp:47321\n", true)]
    [InlineData("UsbFfs tcp:47321 tcp:47321\r\n", true)]
    [InlineData("RZCY621AGJF tcp:8081 tcp:8081\n", false)]
    [InlineData("RZCY621AGJF tcp:147321 tcp:147321\n", false)]
    [InlineData("", false)]
    public void Reverse_is_spotted(string list, bool expected) => Assert.Equal(expected, AdbDevices.HasReverse(list, 47321));
}
