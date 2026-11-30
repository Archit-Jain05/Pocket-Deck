using Deck.Core;

namespace Desk;

/// Shows the pairing code until a phone pairs, the code runs out, or it's
/// cancelled. A window, not a notification: Windows can drop or hide those,
/// and this code is what lets a phone in.
public sealed class PairingWindow : Form
{
    readonly PairingStore _pairing;
    readonly Label _left;
    readonly System.Windows.Forms.Timer _tick = new() { Interval = 500 };

    public PairingWindow(PairingStore pairing, string code)
    {
        _pairing = pairing;
        Text = "Pair a device · PocketDeck";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        TopMost = true;
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(360, 240);
        BackColor = Color.Black;
        ForeColor = Color.White;

        var codeLabel = new Label
        {
            Text = $"{code[..3]} {code[3..]}",
            Font = new Font("Consolas", 40, FontStyle.Bold),
            ForeColor = Color.FromArgb(0x2F, 0x95, 0xFF),
            Dock = DockStyle.Top,
            Height = 104,
            TextAlign = ContentAlignment.MiddleCenter,
        };
        var hint = new Label
        {
            Text = "Type this code on the phone.",
            Font = new Font("Segoe UI", 12),
            Dock = DockStyle.Top,
            Height = 32,
            TextAlign = ContentAlignment.MiddleCenter,
        };
        _left = new Label
        {
            Font = new Font("Segoe UI", 10),
            ForeColor = Color.FromArgb(0xB2, 0xB2, 0xBC),
            Dock = DockStyle.Top,
            Height = 32,
            TextAlign = ContentAlignment.MiddleCenter,
        };
        var cancel = new Button
        {
            Text = "Cancel",
            Dock = DockStyle.Bottom,
            Height = 48,
            FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(0x23, 0x24, 0x28),
        };
        cancel.FlatAppearance.BorderSize = 0;
        cancel.Click += (_, _) => Close();
        CancelButton = cancel;

        Controls.Add(_left); // Dock.Top stacks in reverse order of adding
        Controls.Add(hint);
        Controls.Add(codeLabel);
        Controls.Add(cancel);

        _tick.Tick += (_, _) => ShowTimeLeft();
        _tick.Start();
        ShowTimeLeft();
        FormClosed += (_, _) =>
        {
            _tick.Dispose();
            _pairing.Close(); // closing cancels; after a pairing it's already closed
        };
    }

    void ShowTimeLeft()
    {
        var left = _pairing.TimeLeft;
        if (left == TimeSpan.Zero)
        {
            Close(); // paired, expired, or five wrong tries
            return;
        }
        _left.Text = $"Works for {left:m\\:ss} more, for one device.";
    }
}
