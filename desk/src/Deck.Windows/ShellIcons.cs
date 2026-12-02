using Windows.Win32;
using Windows.Win32.System.Threading;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace Deck.Windows;

/// What the taskbar knows about a window: its app ID (an Edge/Chrome app,
/// a Store app, or an app that sets one), and that app's icon from the
/// Start menu's apps folder.
static class ShellIcons
{
    const string AppsFolder = @"shell:AppsFolder\";

    /// The window's AppUserModelID, or null when it has none (most plain programs).
    public static string? AppId(long hwnd)
    {
        if (SHGetPropertyStoreForWindow((nint)hwnd, typeof(IPropertyStore).GUID, out var store) != 0) return null;
        try
        {
            var key = new PropertyKey(new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), 5); // PKEY_AppUserModel_ID
            if (store.GetValue(ref key, out var value) != 0) return null;
            try { return value.Type == 31 /* VT_LPWSTR */ ? Marshal.PtrToStringUni(value.Pointer) : null; }
            finally { PropVariantClear(ref value); }
        }
        finally
        {
            Marshal.ReleaseComObject(store);
        }
    }

    /// The app ID of a Store app's process, taken from its package: such apps
    /// (WhatsApp, for one) often don't put one on their windows. Null for plain programs.
    public static unsafe string? PackagedAppId(uint pid)
    {
        var process = PInvoke.OpenProcess(PROCESS_ACCESS_RIGHTS.PROCESS_QUERY_LIMITED_INFORMATION, false, pid);
        if (process.IsNull) return null;
        try
        {
            var buf = new char[256]; // an app ID is at most 130
            uint size = (uint)buf.Length;
            fixed (char* p = buf)
                return PInvoke.GetApplicationUserModelId(process, &size, p) == 0 && size > 1 ? new string(p, 0, (int)size - 1) : null;
        }
        finally
        {
            PInvoke.CloseHandle(process);
        }
    }

    public static string SourceFor(string appId) => AppsFolder + appId;

    public static bool IsShellSource(string source) => source.StartsWith(AppsFolder, StringComparison.OrdinalIgnoreCase);

    /// The app's icon as the shell draws it, size × size with transparency, or null.
    public static Bitmap? Render(string source, int size)
    {
        if (SHCreateItemFromParsingName(source, 0, typeof(IShellItemImageFactory).GUID, out var factory) != 0) return null;
        try
        {
            if (factory.GetImage(new Size(size, size), 0x4 /* SIIGBF_ICONONLY */, out var hbitmap) != 0) return null;
            try { return FromDib(hbitmap); }
            finally { DeleteObject(hbitmap); }
        }
        finally
        {
            Marshal.ReleaseComObject(factory);
        }
    }

    /// A 32-bit DIB section with alpha, copied top-down into a Bitmap (Image.FromHbitmap would drop the alpha).
    static unsafe Bitmap? FromDib(nint hbitmap)
    {
        Dib dib;
        if (GetObject(hbitmap, sizeof(Dib), &dib) == 0 || dib.BitsPixel != 32 || dib.Bits == 0) return null;
        var bmp = new Bitmap(dib.Width, dib.Height, PixelFormat.Format32bppPArgb);
        var data = bmp.LockBits(new Rectangle(0, 0, dib.Width, dib.Height), ImageLockMode.WriteOnly, PixelFormat.Format32bppPArgb);
        try
        {
            var rowBytes = dib.Width * 4;
            for (var y = 0; y < dib.Height; y++)
            {
                var from = (byte*)dib.Bits + (long)(dib.Height - 1 - y) * dib.WidthBytes; // DIB sections are bottom-up
                Buffer.MemoryCopy(from, (byte*)data.Scan0 + (long)y * data.Stride, rowBytes, rowBytes);
            }
        }
        finally
        {
            bmp.UnlockBits(data);
        }
        return bmp;
    }

    [StructLayout(LayoutKind.Sequential)] struct PropertyKey(Guid format, uint id) { public Guid Format = format; public uint Id = id; }

    [StructLayout(LayoutKind.Explicit, Size = 24)]
    struct PropVariant { [FieldOffset(0)] public ushort Type; [FieldOffset(8)] public nint Pointer; }

    [StructLayout(LayoutKind.Sequential)]
    struct Dib { public int Type, Width, Height, WidthBytes; public ushort Planes, BitsPixel; public nint Bits; }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int GetAt(uint index, out PropertyKey key);
        [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant value);
    }

    [ComImport, Guid("BCC18B79-BA16-442F-80C4-8A59C30C463B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellItemImageFactory
    {
        [PreserveSig] int GetImage(Size size, int flags, out nint hbitmap);
    }

    [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(nint hwnd, in Guid riid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHCreateItemFromParsingName(string path, nint bindContext, in Guid riid, [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory item);
    [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVariant value);
    [DllImport("gdi32.dll")] static extern unsafe int GetObject(nint obj, int size, void* buffer);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(nint obj);
}
