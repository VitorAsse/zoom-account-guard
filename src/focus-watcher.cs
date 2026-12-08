// Zoom Account Guard - focus watcher.
// Remembers the last windows you had in front (and their titles), so the guard can
// tell where a meeting link was clicked: a Chrome profile, a Slack workspace, etc.
// Writes only to %LOCALAPPDATA%\zoom-account-guard\focus.log (last 60 entries).
// Nothing leaves the computer. Loaded by focus-watcher.ps1 (Add-Type) in Windows PowerShell.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class FocusWatcher {
    delegate void WinEventProc(IntPtr hook, uint ev, IntPtr hwnd, int idObject, int idChild, uint thread, uint time);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint tid, uint flags);
    [DllImport("user32.dll")] static extern bool GetMessage(out MSG m, IntPtr h, uint a, uint b);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr h; public uint m; public IntPtr w; public IntPtr l; public uint t; public int x; public int y; }

    const uint EVENT_SYSTEM_FOREGROUND = 0x0003, EVENT_OBJECT_NAMECHANGE = 0x800C;
    static readonly List<string> lines = new List<string>();
    static string logPath;
    static WinEventProc keep;           // keeps the delegate alive
    static IntPtr lastHwnd = IntPtr.Zero;
    static string lastTitle = "";
    static readonly Dictionary<uint, string> procNames = new Dictionary<uint, string>();

    public static void Run() {
        bool created;
        var mutex = new Mutex(true, "Local\\ZoomAccountGuardFocusWatcher", out created);
        if (!created) return;            // already running
        string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "zoom-account-guard");
        Directory.CreateDirectory(dir);
        logPath = Path.Combine(dir, "focus.log");
        keep = OnEvent;
        SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, IntPtr.Zero, keep, 0, 0, 0);
        SetWinEventHook(EVENT_OBJECT_NAMECHANGE, EVENT_OBJECT_NAMECHANGE, IntPtr.Zero, keep, 0, 0, 0);
        Record(GetForegroundWindow());
        MSG msg;
        while (GetMessage(out msg, IntPtr.Zero, 0, 0)) { }
        GC.KeepAlive(mutex);
    }

    static void OnEvent(IntPtr hook, uint ev, IntPtr hwnd, int idObject, int idChild, uint thread, uint time) {
        if (idObject != 0 || hwnd == IntPtr.Zero) return;                       // window objects only
        if (ev == EVENT_OBJECT_NAMECHANGE && hwnd != GetForegroundWindow()) return; // title changes of the window in front
        Record(hwnd);
    }

    static string ProcName(uint pid) {
        string n;
        if (procNames.TryGetValue(pid, out n)) return n;
        try { n = Process.GetProcessById((int)pid).ProcessName.ToLowerInvariant(); } catch { n = "?"; }
        procNames[pid] = n;
        return n;
    }

    static void Record(IntPtr hwnd) {
        if (hwnd == IntPtr.Zero) return;
        var sb = new StringBuilder(512);
        GetWindowText(hwnd, sb, sb.Capacity);
        string title = sb.ToString().Replace('\t', ' ').Replace('\n', ' ');
        if (hwnd == lastHwnd && title == lastTitle) return;
        lastHwnd = hwnd; lastTitle = title;
        uint pid; GetWindowThreadProcessId(hwnd, out pid);
        lines.Add(string.Format("{0}\t{1}\t{2}\t{3}", DateTime.UtcNow.ToString("o"), hwnd.ToInt64(), ProcName(pid), title));
        if (lines.Count > 60) lines.RemoveRange(0, lines.Count - 60);
        try { File.WriteAllLines(logPath, lines.ToArray(), Encoding.UTF8); } catch { }
    }
}
