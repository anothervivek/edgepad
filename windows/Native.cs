using System;
using System.Collections.Generic;
using System.Management;
using System.Runtime.InteropServices;
using System.Threading;

/// Reads finger positions from a Windows Precision Touchpad through Raw Input.
public class TouchpadReader
{
    public Action<List<Touch>> OnFrame;
    public int FramesSeen;

    [StructLayout(LayoutKind.Sequential)] struct RAWINPUTDEVICE { public ushort Page, Usage; public uint Flags; public IntPtr Hwnd; }
    [StructLayout(LayoutKind.Sequential)] struct RAWINPUTDEVICELIST { public IntPtr Device; public uint Type; }
    [StructLayout(LayoutKind.Sequential)] struct RAWINPUTHEADER { public uint Type, Size; public IntPtr Device, WParam; }
    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] d, uint n, uint size);
    [DllImport("user32.dll", SetLastError = true)] static extern uint GetRawInputData(IntPtr h, uint cmd, IntPtr data, ref uint size, uint header);
    [DllImport("user32.dll", SetLastError = true)] static extern uint GetRawInputDeviceList([Out] RAWINPUTDEVICELIST[] list, ref uint n, uint size);
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern uint GetRawInputDeviceInfoW(IntPtr dev, uint cmd, IntPtr data, ref uint size);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr pre, byte[] caps);
    [DllImport("hid.dll")] static extern int HidP_GetValueCaps(int type, byte[] caps, ref ushort n, IntPtr pre);
    [DllImport("hid.dll")] static extern int HidP_GetUsageValue(int type, ushort page, ushort link, ushort usage, out uint value, IntPtr pre, byte[] report, uint len);
    [DllImport("hid.dll")] static extern int HidP_GetUsages(int type, ushort page, ushort link, [Out] ushort[] usages, ref uint n, IntPtr pre, byte[] report, uint len);
    const int OK = 0x00110000;

    class Slot { public ushort Link; public double MinX, MaxX, MinY, MaxY; public bool HasX, HasY, HasId; }
    class Pad { public IntPtr Pre; public List<Slot> Slots = new List<Slot>(); public FrameAssembler Frames = new FrameAssembler(); public List<Touch> Last = new List<Touch>(); }
    readonly Dictionary<IntPtr, Pad> pads = new Dictionary<IntPtr, Pad>();

    public bool Register(IntPtr hwnd)
    {
        // Page 0x0D usage 0x05 = touchpad; INPUTSINK = also while other apps are in front.
        var d = new[] { new RAWINPUTDEVICE { Page = 0x0D, Usage = 0x05, Flags = 0x100, Hwnd = hwnd } };
        return RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)));
    }

    public static bool HasPrecisionTouchpad()
    {
        uint n = 0, size = (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICELIST));
        GetRawInputDeviceList(null, ref n, size);
        var list = new RAWINPUTDEVICELIST[n];
        uint got = GetRawInputDeviceList(list, ref n, size);
        if (got == uint.MaxValue) return false;
        IntPtr info = Marshal.AllocHGlobal(32);   // RID_DEVICE_INFO
        try
        {
            for (int i = 0; i < got; i++)
            {
                uint len = 32; Marshal.WriteInt32(info, 32);
                if (list[i].Type != 2 || GetRawInputDeviceInfoW(list[i].Device, 0x2000000b, info, ref len) == uint.MaxValue) continue;
                if (Marshal.ReadInt16(info, 20) == 0x0D && Marshal.ReadInt16(info, 22) == 0x05) return true;
            }
        }
        finally { Marshal.FreeHGlobal(info); }
        return false;
    }

    Pad GetPad(IntPtr dev)
    {
        Pad p;
        if (pads.TryGetValue(dev, out p)) return p;
        uint size = 0;
        GetRawInputDeviceInfoW(dev, 0x20000005, IntPtr.Zero, ref size);
        if (size == 0) return null;
        p = new Pad { Pre = Marshal.AllocHGlobal((int)size) };   // kept for the life of the app
        if (GetRawInputDeviceInfoW(dev, 0x20000005, p.Pre, ref size) == uint.MaxValue) return null;

        var caps = new byte[64];
        if (HidP_GetCaps(p.Pre, caps) != OK) return null;
        ushort n = BitConverter.ToUInt16(caps, 48);              // NumberInputValueCaps
        var v = new byte[72 * n];                                // sizeof(HIDP_VALUE_CAPS) == 72
        if (n == 0 || HidP_GetValueCaps(0, v, ref n, p.Pre) != OK) return null;
        var slots = new SortedDictionary<ushort, Slot>();
        for (int i = 0; i < n; i++)
        {
            int o = i * 72;
            ushort page = BitConverter.ToUInt16(v, o), link = BitConverter.ToUInt16(v, o + 6), usage = BitConverter.ToUInt16(v, o + 56);
            double min = BitConverter.ToInt32(v, o + 40), max = BitConverter.ToInt32(v, o + 44);
            Slot s;
            if (!slots.TryGetValue(link, out s)) slots[link] = s = new Slot { Link = link };
            if (page == 0x01 && usage == 0x30) { s.HasX = true; s.MinX = min; s.MaxX = max; }
            if (page == 0x01 && usage == 0x31) { s.HasY = true; s.MinY = min; s.MaxY = max; }
            if (page == 0x0D && usage == 0x51) s.HasId = true;
        }
        foreach (var s in slots.Values) if (s.HasX && s.HasY && s.HasId && s.MaxX > s.MinX && s.MaxY > s.MinY) p.Slots.Add(s);
        pads[dev] = p;
        return p;
    }

    /// Call for every WM_INPUT message.
    public void Handle(IntPtr lParam)
    {
        uint size = 0, head = (uint)Marshal.SizeOf(typeof(RAWINPUTHEADER));
        GetRawInputData(lParam, 0x10000003, IntPtr.Zero, ref size, head);
        if (size == 0) return;
        IntPtr buf = Marshal.AllocHGlobal((int)size);
        try
        {
            if (GetRawInputData(lParam, 0x10000003, buf, ref size, head) != size) return;
            var h = (RAWINPUTHEADER)Marshal.PtrToStructure(buf, typeof(RAWINPUTHEADER));
            if (h.Type != 2) return;
            Pad pad = GetPad(h.Device);
            if (pad == null) return;
            int len = Marshal.ReadInt32(buf, (int)head), count = Marshal.ReadInt32(buf, (int)head + 4);
            for (int i = 0; i < count; i++)
            {
                var report = new byte[len];
                Marshal.Copy(IntPtr.Add(buf, (int)head + 8 + i * len), report, 0, len);
                Parse(pad, report);
            }
        }
        finally { Marshal.FreeHGlobal(buf); }
    }

    void Parse(Pad pad, byte[] r)
    {
        uint contacts, len = (uint)r.Length;
        if (HidP_GetUsageValue(0, 0x0D, 0, 0x54, out contacts, pad.Pre, r, len) != OK) return;
        var slots = new List<KeyValuePair<Touch, bool>>();
        foreach (var s in pad.Slots)
        {
            uint x, y, id;
            if (HidP_GetUsageValue(0, 0x01, s.Link, 0x30, out x, pad.Pre, r, len) != OK ||
                HidP_GetUsageValue(0, 0x01, s.Link, 0x31, out y, pad.Pre, r, len) != OK ||
                HidP_GetUsageValue(0, 0x0D, s.Link, 0x51, out id, pad.Pre, r, len) != OK) continue;
            var on = new ushort[16]; uint n = 16;
            bool down = HidP_GetUsages(0, 0x0D, s.Link, on, ref n, pad.Pre, r, len) == OK && Array.IndexOf(on, (ushort)0x42, 0, (int)n) >= 0;
            slots.Add(new KeyValuePair<Touch, bool>(
                new Touch(id, (x - s.MinX) / (s.MaxX - s.MinX), 1 - (y - s.MinY) / (s.MaxY - s.MinY)), down));
        }
        var frame = pad.Frames.Add((int)contacts, slots);
        if (frame == null) return;
        FramesSeen++;
        if (OnFrame != null) OnFrame(frame);
    }
}

/// Keyboard and mouse hooks. OnMouse returns true to swallow the event; keys are only watched.
public class Hooks : IDisposable
{
    public Action<int, bool> OnKey;        // virtual key, is down
    public Func<int, bool> OnMouse;          // window message
    delegate IntPtr Proc(int code, IntPtr w, IntPtr l);
    [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int id, Proc p, IntPtr mod, uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int code, IntPtr w, IntPtr l);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
    readonly Proc keyProc, mouseProc;        // fields, so the garbage collector keeps them alive
    readonly IntPtr keyHook, mouseHook;
    public bool Installed { get { return keyHook != IntPtr.Zero && mouseHook != IntPtr.Zero; } }

    public Hooks()
    {
        keyProc = (c, w, l) =>
        {
            // KBDLLHOOKSTRUCT: vkCode, scanCode, flags, time, dwExtraInfo
            bool ours = c == 0 && Marshal.ReadIntPtr(l, 16) == Keys2.Marker;
            int m = w.ToInt32();
            if (c == 0 && !ours) OnKey(Marshal.ReadInt32(l), m == 0x100 || m == 0x104);
            return CallNextHookEx(IntPtr.Zero, c, w, l);
        };
        mouseProc = (c, w, l) => c == 0 && OnMouse(w.ToInt32()) ? (IntPtr)1 : CallNextHookEx(IntPtr.Zero, c, w, l);
        IntPtr mod = GetModuleHandle(null);
        keyHook = SetWindowsHookEx(13, keyProc, mod, 0);
        mouseHook = SetWindowsHookEx(14, mouseProc, mod, 0);
    }
    public void Dispose() { UnhookWindowsHookEx(keyHook); UnhookWindowsHookEx(mouseHook); }
}

public static class Keys2
{
    public static readonly IntPtr Marker = (IntPtr)0x45444745;   // tags our own key presses

    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort Vk, Scan; public uint Flags, Time; public IntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int X, Y; public uint Data, Flags, Time; public IntPtr Extra; }
    [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT Mouse; [FieldOffset(0)] public KEYBDINPUT Key; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint Type; public UNION U; }
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] i, int size);

    static readonly HashSet<int> extended = new HashSet<int> { 0x25, 0x26, 0x27, 0x28, 0x2C, 0x2E, 0x5B, 0xA3, 0xA5, 0xB0, 0xB1, 0xB3 };

    public static void Send(int vk, bool down)
    {
        var i = new INPUT { Type = 1 };
        i.U.Key = new KEYBDINPUT { Vk = (ushort)vk, Flags = (down ? 0u : 2u) | (extended.Contains(vk) ? 1u : 0u), Extra = Marker };
        SendInput(1, new[] { i }, Marshal.SizeOf(typeof(INPUT)));
    }

    /// "win+shift+s" -> key codes, or null if a name is unknown.
    public static List<int> Parse(string combo)
    {
        var r = new List<int>();
        foreach (var part in combo.ToLowerInvariant().Split('+'))
        {
            int f;
            if (part == "win") r.Add(0x5B);
            else if (part == "ctrl") r.Add(0xA2);
            else if (part == "shift") r.Add(0xA0);
            else if (part == "alt") r.Add(0xA4);
            else if (part == "printscreen") r.Add(0x2C);
            else if (part == "left") r.Add(0x25);
            else if (part == "up") r.Add(0x26);
            else if (part == "right") r.Add(0x27);
            else if (part == "down") r.Add(0x28);
            else if (part == "space") r.Add(0x20);
            else if (part == "enter") r.Add(0x0D);
            else if (part == "tab") r.Add(0x09);
            else if (part == "escape") r.Add(0x1B);
            else if (part == "delete") r.Add(0x2E);
            else if (part == "minus") r.Add(0xBD);
            else if (part == "equal") r.Add(0xBB);
            else if (part.Length == 1 && char.IsLetterOrDigit(part[0]) && part[0] < 128) r.Add(char.ToUpperInvariant(part[0]));
            else if (part.StartsWith("f") && int.TryParse(part.Substring(1), out f) && f >= 1 && f <= 24) r.Add(0x6F + f);
            else return null;
        }
        return r;
    }
    public static bool Press(string combo)
    {
        var k = Parse(combo);
        if (k == null) return false;
        foreach (int vk in k) Send(vk, true);
        for (int i = k.Count - 1; i >= 0; i--) Send(k[i], false);
        return true;
    }
}

public static class Volume
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class Enumerator { }
    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int flow, int mask, out IntPtr devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice device);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice { [PreserveSig] int Activate(ref Guid id, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioEndpointVolume
    {
        [PreserveSig] int RegisterControlChangeNotify(IntPtr n);
        [PreserveSig] int UnregisterControlChangeNotify(IntPtr n);
        [PreserveSig] int GetChannelCount(out uint n);
        [PreserveSig] int SetMasterVolumeLevel(float db, ref Guid ctx);
        [PreserveSig] int SetMasterVolumeLevelScalar(float v, ref Guid ctx);
        [PreserveSig] int GetMasterVolumeLevel(out float db);
        [PreserveSig] int GetMasterVolumeLevelScalar(out float v);
        [PreserveSig] int SetChannelVolumeLevel(uint c, float db, ref Guid ctx);
        [PreserveSig] int SetChannelVolumeLevelScalar(uint c, float v, ref Guid ctx);
        [PreserveSig] int GetChannelVolumeLevel(uint c, out float db);
        [PreserveSig] int GetChannelVolumeLevelScalar(uint c, out float v);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool m, ref Guid ctx);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool m);
    }
    static Guid none = Guid.Empty;

    static IAudioEndpointVolume Endpoint()
    {
        IMMDevice d; object o; Guid id = typeof(IAudioEndpointVolume).GUID;
        var e = (IMMDeviceEnumerator)new Enumerator();
        if (e.GetDefaultAudioEndpoint(0, 1, out d) != 0 || d.Activate(ref id, 23, IntPtr.Zero, out o) != 0) return null;
        return (IAudioEndpointVolume)o;
    }
    public static double? Get()
    {
        var e = Endpoint(); float v;
        return e != null && e.GetMasterVolumeLevelScalar(out v) == 0 ? (double?)v : null;
    }
    public static void Set(double v)
    {
        var e = Endpoint(); if (e == null) return;
        e.SetMasterVolumeLevelScalar((float)v, ref none);
        if (v > 0) e.SetMute(false, ref none);
    }
    /// Returns the new state.
    public static bool ToggleMute()
    {
        var e = Endpoint(); bool m;
        if (e == null || e.GetMute(out m) != 0) return false;
        e.SetMute(!m, ref none);
        return !m;
    }
}

/// Built-in display only. WMI is slow, so writes happen on a worker that keeps just the newest value.
public static class Brightness
{
    static readonly AutoResetEvent wake = new AutoResetEvent(false);
    static int target = -1;
    static volatile int known = -1;

    public static void Start()
    {
        var t = new Thread(() =>
        {
            Read();
            while (true)
            {
                wake.WaitOne();
                int v = Interlocked.Exchange(ref target, -1);
                if (v < 0) { Read(); continue; }
                try
                {
                    using (var s = new ManagementObjectSearcher(@"root\wmi", "SELECT * FROM WmiMonitorBrightnessMethods WHERE Active=TRUE"))
                        foreach (ManagementObject o in s.Get()) o.InvokeMethod("WmiSetBrightness", new object[] { 0u, (byte)v });
                    known = v;
                }
                catch (Exception) { known = -1; }
            }
        });
        t.IsBackground = true; t.Start();
    }
    static void Read()
    {
        try
        {
            using (var s = new ManagementObjectSearcher(@"root\wmi", "SELECT CurrentBrightness FROM WmiMonitorBrightness WHERE Active=TRUE"))
                foreach (ManagementObject o in s.Get()) { known = Convert.ToInt32(o["CurrentBrightness"]); return; }
        }
        catch (Exception) { }   // no built-in display, or the driver doesn't support it
        known = -1;
    }
    /// Picks up changes made elsewhere, ready for the next slide.
    public static void Refresh() { wake.Set(); }
    public static double? Get() { return known < 0 ? (double?)null : known / 100.0; }
    public static void Set(double v) { Interlocked.Exchange(ref target, (int)Math.Round(v * 100)); wake.Set(); }
}
