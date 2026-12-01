using System.Diagnostics;
using System.Runtime.InteropServices;
using Deck.Core;

namespace Deck.Windows;

public static class Launcher
{
    /// Opens a catalogue entry as the signed-in user, never elevated like
    /// Desk: the running shell (explorer) opens it for us. Asking the shell
    /// directly is ~2 s faster than starting a new explorer.exe to hand it
    /// over; that stays as the fallback.
    public static void Start(AppEntry app, bool maximised = false)
    {
        try
        {
            ShellExecuteAsDesktopUser(app.Path, "", "", maximised ? 3 /* SW_SHOWMAXIMIZED */ : 1 /* SW_SHOWNORMAL */);
        }
        catch (Exception)
        {
            var psi = new ProcessStartInfo("explorer.exe") { UseShellExecute = false };
            psi.ArgumentList.Add(app.Path);
            Process.Start(psi)?.Dispose();
        }
    }

    /// Runs a command from Desk's settings.json, unelevated. No fallback:
    /// explorer.exe can't pass arguments on, and starting the program
    /// ourselves would run it as admin.
    public static void Run(string path, string args) =>
        ShellExecuteAsDesktopUser(path, args, Path.GetDirectoryName(path) ?? "", 1 /* SW_SHOWNORMAL */);

    /// Opens a web page in the default browser, as the user.
    public static void Open(string url)
    {
        if (!url.StartsWith("https://", StringComparison.Ordinal)) throw new ArgumentException("Not a web address.", nameof(url));
        ShellExecuteAsDesktopUser(url, "", "", 1 /* SW_SHOWNORMAL */);
    }

    // The desktop's folder view → its Shell.Application → ShellExecute, all
    // running inside explorer. (The documented way to launch unelevated from
    // an elevated process.)
    static void ShellExecuteAsDesktopUser(string path, string args, string folder, int show)
    {
        dynamic shellWindows = Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39"))!)!;
        object desktop = 0; // CSIDL_DESKTOP
        object root = new VariantWrapper(null);
        object found = shellWindows.FindWindowSW(ref desktop, ref root, 8 /* SWC_DESKTOP */, out int _, 1 /* SWFO_NEEDDISPATCH */);
        try
        {
            var topLevel = new Guid("4C96BE40-915C-11CF-99D3-00AA004AE837"); // SID_STopLevelBrowser
            var shellBrowserIid = typeof(IShellBrowser).GUID;
            Marshal.ThrowExceptionForHR(((IServiceProvider)found).QueryService(ref topLevel, ref shellBrowserIid, out var browserObj));
            var browser = (IShellBrowser)browserObj;
            Marshal.ThrowExceptionForHR(browser.QueryActiveShellView(out var view));
            var dispatchIid = new Guid("00020400-0000-0000-C000-000000000046"); // IID_IDispatch
            Marshal.ThrowExceptionForHR(view.GetItemObject(0 /* SVGIO_BACKGROUND */, ref dispatchIid, out var folderView));
            dynamic shell = ((dynamic)folderView).Application;
            shell.ShellExecute(path, args, folder, "", show);
        }
        finally
        {
            Marshal.FinalReleaseComObject(found);
            Marshal.FinalReleaseComObject(shellWindows);
        }
    }

    /// What the app's window will be: its Store app ID, or the exe its
    /// shortcut (or path) runs. Both null when it can't be told in advance.
    public static (string? Exe, string? AppId) Identity(AppEntry app)
    {
        const string appsFolder = @"shell:AppsFolder\";
        if (app.Path.StartsWith(appsFolder, StringComparison.OrdinalIgnoreCase)) return (null, app.Path[appsFolder.Length..]);
        if (app.Path.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) return (Path.GetFileName(app.Path), null);
        if (!app.Path.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase)) return (null, null);
        try
        {
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell")!)!;
            string target = shell.CreateShortcut(app.Path).TargetPath;
            return (target.Length > 0 ? Path.GetFileName(target) : null, null);
        }
        catch (Exception)
        {
            return (null, null);
        }
    }

    [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IServiceProvider
    {
        [PreserveSig] int QueryService(ref Guid service, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object obj);
    }

    // Only QueryActiveShellView is used; the methods before it hold its vtable slot.
    [ComImport, Guid("000214E2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellBrowser
    {
        void GetWindow();
        void ContextSensitiveHelp();
        void InsertMenusSB();
        void SetMenuSB();
        void RemoveMenusSB();
        void SetStatusTextSB();
        void EnableModelessSB();
        void TranslateAcceleratorSB();
        void BrowseObject();
        void GetViewStateStream();
        void GetControlWindow();
        void SendControlMsg();
        [PreserveSig] int QueryActiveShellView(out IShellView view);
    }

    // Only GetItemObject is used; the methods before it hold its vtable slot.
    [ComImport, Guid("000214E3-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellView
    {
        void GetWindow();
        void ContextSensitiveHelp();
        void TranslateAccelerator();
        void EnableModeless();
        void UIActivate();
        void Refresh();
        void CreateViewWindow();
        void DestroyViewWindow();
        void GetCurrentInfo();
        void AddPropertySheetPages();
        void SaveViewState();
        void SelectItem();
        [PreserveSig] int GetItemObject(uint item, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object obj);
    }
}
