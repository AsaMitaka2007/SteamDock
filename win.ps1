# Window helpers shared by the main script and the focus helper.
# Listing and focusing use only what every Windows since Vista ships with (User32), no extra downloads.

if (-not ('SteamDock.Win' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace SteamDock
{
    public class WinInfo { public IntPtr Handle; public string Title; public string Exe; public uint Pid; }

    public static class Win
    {
        public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hWnd);
        [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr hWnd);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
        [DllImport("user32.dll")] static extern Boolean IsIconic(IntPtr hWnd);
        [DllImport("user32.dll")] static extern Boolean SetForegroundWindow(IntPtr hWnd);
        [DllImport("user32.dll")] static extern Boolean ShowWindow(IntPtr hWnd, int cmd);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern Boolean AttachThreadInput(uint a, uint b, Boolean attach);
        [DllImport("user32.dll")] static extern Boolean BringWindowToTop(IntPtr hWnd);
        [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")] static extern Boolean SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);

        public static List<WinInfo> TopWindows()
        {
            var list = new List<WinInfo>();
            EnumWindows((h, l) =>
            {
                if (!IsWindowVisible(h)) return true;
                int n = GetWindowTextLength(h);
                if (n == 0) return true;
                var sb = new StringBuilder(n + 1);
                GetWindowText(h, sb, sb.Capacity);
                string title = sb.ToString();
                if (title.Length == 0) return true;
                uint pid; GetWindowThreadProcessId(h, out pid);
                string exe = "";
                try { exe = System.Diagnostics.Process.GetProcessById((int)pid).ProcessName + ".exe"; } catch (Exception) { }
                list.Add(new WinInfo { Handle = h, Title = title, Exe = exe, Pid = pid });
                return true;
            }, IntPtr.Zero);
            return list;
        }

        public static string ListTitles()
        {
            var sb = new StringBuilder();
            foreach (var w in TopWindows()) sb.Append(w.Title.Replace('\n', ' ')).Append('\u0001');
            return sb.ToString();
        }

        // SetForegroundWindow is refused when the calling process does not own the foreground window
        // unless it was started by the foreground process, received the last input event, or the
        // foreground window is not in the foreground lock timeout. SteamDock is started by EdgeDock,
        // which is often not the foreground window, so the plain call silently fails. The classic
        // workaround: make this thread share input state with the foreground thread and with the
        // target's thread, then call SetForegroundWindow. If the window is minimised, restore first
        // (SW_RESTORE) - SW_SHOW alone leaves a minimised window minimised.
        [DllImport("user32.dll")] static extern Boolean IsWindow(IntPtr hWnd);
        [DllImport("user32.dll")] static extern Boolean IsWindowEnabled(IntPtr hWnd);

        public static bool Focus(IntPtr h)
        {
            if (h == IntPtr.Zero || !IsWindow(h)) return false;
            IntPtr fg = GetForegroundWindow();
            if (IsIconic(h)) ShowWindow(h, 9); // SW_RESTORE
            else ShowWindow(h, 5);             // SW_SHOW

            uint fgPid, tgPid;
            uint fgThread = GetWindowThreadProcessId(fg, out fgPid);
            uint tgThread = GetWindowThreadProcessId(h, out tgPid);
            uint me = GetCurrentThreadId();
            bool a1 = false, a2 = false;
            try
            {
                if (fgThread != 0 && fgThread != me) a1 = AttachThreadInput(me, fgThread, true);
                if (tgThread != 0 && tgThread != me) a2 = AttachThreadInput(me, tgThread, true);
                BringWindowToTop(h);
                SetForegroundWindow(h);
                if (GetForegroundWindow() != h)
                {
                    // some apps only honour the "switch to this window" message
                    SetForegroundWindow(GetForegroundWindow());
                    SwitchToThisWindow(h, true);
                }
            }
            finally
            {
                if (a1) AttachThreadInput(me, fgThread, false);
                if (a2) AttachThreadInput(me, tgThread, false);
            }
            return GetForegroundWindow() == h;
        }

        [DllImport("user32.dll")] static extern void SwitchToThisWindow(IntPtr hWnd, bool fAltTab);
    }
}
'@
}
