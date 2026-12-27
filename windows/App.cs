using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

/// The on-screen picture of the touchpad. Never takes focus or clicks.
public class Overlay : Form
{
    public Config Config;
    public Zone Active; public int Hovered = -1; public Touch? Finger;
    public string Title = ""; public double? Level;
    readonly float scale;

    public Overlay()
    {
        using (var g = Graphics.FromHwnd(IntPtr.Zero)) scale = g.DpiX / 96f;
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; TopMost = true; DoubleBuffered = true;
        StartPosition = FormStartPosition.Manual; AutoScaleMode = AutoScaleMode.None;
        BackColor = Color.FromArgb(18, 18, 20); Opacity = 0.9;
        Size = new Size((int)(464 * scale), (int)(294 * scale));
        using (var p = PadPainter.Round(new RectangleF(0, 0, Width, Height), 22 * scale)) Region = new Region(p);
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams
    {
        get { var c = base.CreateParams; c.ExStyle |= 0x08000000 | 0x20 | 0x80 | 0x80000 | 0x8; return c; }   // no-activate, click-through, tool window, layered, topmost
    }
    public void Popup()
    {
        if (Visible) return;
        var a = Screen.FromPoint(Cursor.Position).WorkingArea;
        Location = new Point(a.Left + (a.Width - Width) / 2, a.Bottom - Height - (int)(40 * scale));
        Show();
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.ScaleTransform(scale, scale); g.TranslateTransform(12, 12);
        const float w = 440, h = 270;
        PadPainter.Draw(g, Config, w, h, Active, Hovered, Finger);
        using (var big = new Font("Segoe UI", 18, FontStyle.Bold, GraphicsUnit.Pixel))
        using (var mid = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
        {
            g.DrawString(Title, big, Brushes.White, new RectangleF(70, h / 2 - 34, w - 140, 30), mid);
            if (!Level.HasValue) return;
            using (var back = new SolidBrush(Color.FromArgb(70, 255, 255, 255))) g.FillRectangle(back, w / 2 - 110, h / 2 + 10, 180, 6);
            g.FillRectangle(Brushes.White, w / 2 - 110, h / 2 + 10, (float)(180 * Level.Value), 6);
            g.DrawString(Math.Round(Level.Value * 100).ToString(), big, Brushes.White, new RectangleF(w / 2 + 74, h / 2 - 2, 50, 30), mid);
        }
    }
}

public class App : Form, IPadOutput
{
    readonly PadController pad = new PadController();
    readonly TouchpadReader reader = new TouchpadReader();
    readonly Overlay overlay = new Overlay();
    readonly NotifyIcon tray = new NotifyIcon();
    readonly System.Windows.Forms.Timer showSoon = new System.Windows.Forms.Timer { Interval = 200 };
    readonly HashSet<int> swallowedUps = new HashSet<int>();
    readonly Hooks hooks;
    readonly SettingsForm settings;
    readonly bool hasPad = TouchpadReader.HasPrecisionTouchpad();
    Config config;
    TriggerState trigger;
    bool enabled = true;
    double level;
    string problem;

    public App()
    {
        try { config = Config.Load(); }
        catch (Exception) { config = Config.Defaults(); problem = "Your settings file couldn't be read, so defaults are in use. Any change here replaces it."; }
        pad.Output = this;
        Apply();
        reader.OnFrame = Touches;
        bool registered = reader.Register(Handle);   // creates the handle; this window itself is never shown
        Brightness.Start();
        // The overlay shows after a short wait, so ordinary shortcuts don't make it flash.
        showSoon.Tick += (s, e) => { showSoon.Stop(); if (pad.Active) overlay.Popup(); };

        settings = new SettingsForm(config) { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath) };
        settings.Changed = () =>
        {
            try { config.Save(); problem = null; } catch (Exception x) { problem = "Couldn't save: " + x.Message; }
            Apply();
        };
        hooks = new Hooks { OnKey = Key, OnMouse = Mouse };
        settings.ProblemText = () => problem != null ? problem
            : !hasPad ? "No Precision Touchpad was found, so EdgePad can't read your fingers on this PC."
            : !registered || !hooks.Installed ? "Windows didn't let EdgePad watch the touchpad and keyboard. Try restarting it." : null;

        var menu = new ContextMenuStrip();
        menu.Items.Add("Customise...", null, (s, e) => ShowSettings());
        var on = new ToolStripMenuItem("Enabled") { Checked = true };
        on.Click += (s, e) => { enabled = on.Checked = !enabled; if (!enabled) SetActive(false); };
        menu.Items.Add(on);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit EdgePad", null, (s, e) => { hooks.Dispose(); tray.Visible = false; Application.Exit(); });
        tray.Icon = settings.Icon; tray.Text = "EdgePad"; tray.ContextMenuStrip = menu; tray.Visible = true;
        tray.DoubleClick += (s, e) => ShowSettings();
        SystemEvents.SessionSwitch += (s, e) => BeginInvoke((Action)(() => { trigger.Reset(); SetActive(false); }));
        ShowSettings();
    }
    void ShowSettings() { settings.Show(); settings.WindowState = FormWindowState.Normal; settings.Activate(); }
    protected override void SetVisibleCore(bool v) { base.SetVisibleCore(false); }
    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0xFF) reader.Handle(m.LParam);
        base.WndProc(ref m);
    }

    void Apply()
    {
        SetActive(false);
        trigger = new TriggerState(config.trigger);
        foreach (var z in PadPainter.Edges) { pad.Layout[z] = config[z].Behaviour(); pad.ButtonCounts[z] = config[z].buttons.Count; }
        pad.EdgeSize = config.edgeSize; pad.Sensitivity = config.sensitivity;
        overlay.Config = config;
    }

    void Key(int vk, bool down)
    {
        trigger.Key(vk, down);
        bool on = enabled && trigger.Active;
        if (on != pad.Active) BeginInvoke((Action)(() => SetActive(enabled && trigger.Active)));   // keep the hook itself quick
    }
    bool Mouse(int msg)
    {
        // 0x201/0x204/0x207/0x20B are button-down messages; the matching up is one higher.
        if (msg == 0x201 || msg == 0x204 || msg == 0x207 || msg == 0x20B)
        {
            if (!pad.Capturing) return false;
            swallowedUps.Add(msg + 1); return true;
        }
        if (msg == 0x202 || msg == 0x205 || msg == 0x208 || msg == 0x20C) return swallowedUps.Remove(msg);
        return pad.Capturing;   // moves and scrolling
    }

    void SetActive(bool on)
    {
        if (on == pad.Active) return;
        pad.SetActive(on);
        Clear(); overlay.Finger = null;
        settings.ShowKey(on);
        if (on) { Brightness.Refresh(); showSoon.Start(); }
        else { showSoon.Stop(); overlay.Hide(); settings.ShowTouch(Zone.None, null); }
    }
    void Touches(List<Touch> t)
    {
        bool was = pad.Capturing;
        pad.Update(t);
        Touch? finger = t.Count > 0 ? (Touch?)t[0] : null;
        Zone lit = pad.Capturing ? pad.Zone : Zone.None;
        if (settings.Visible) settings.ShowTouch(lit, finger);
        if (!pad.Active) return;
        if (pad.Capturing && !was)
        {
            // A lone Alt press opens menus on release; an unused key in between prevents that.
            if (trigger.IsAlt) { Keys2.Send(0xE8, true); Keys2.Send(0xE8, false); }
            overlay.Popup();
        }
        overlay.Finger = finger; overlay.Active = lit;
        overlay.Invalidate();
    }

    void Clear() { overlay.Title = ""; overlay.Level = null; overlay.Hovered = -1; overlay.Active = Zone.None; }
    void Say(string title, double? v = null) { overlay.Title = title; overlay.Level = v; overlay.Invalidate(); }

    public void SliderBegan(Zone z)
    {
        bool volume = config[z].kind == "volume";
        double? v = volume ? Volume.Get() : Brightness.Get();
        level = v ?? -1;
        if (v.HasValue) SliderMoved(z, 0); else Say(volume ? "No volume control" : "Brightness not available");
    }
    public void SliderMoved(Zone z, double delta)
    {
        if (level < 0) return;
        double v = Math.Min(1, Math.Max(0, level + delta));
        if (delta != 0) { if (config[z].kind == "volume") Volume.Set(v); else Brightness.Set(v); }
        Say(config[z].Summary(), v);
    }
    public void Step(Zone z, int d)
    {
        string a = d > 0 ? config[z].forward : config[z].back;
        Say((d > 0 ? "\u203A  " : "\u2039  ") + (StepPreset.Match(config[z]) != null ? config[z].Summary() : Actions.Name(a)));
        Run(a);
    }
    public void Hover(Zone z, int i) { overlay.Hovered = i; if (i >= 0) Say(config[z].buttons[i].label); else Clear(); }
    public void Ended() { overlay.Hovered = -1; overlay.Active = Zone.None; }
    public void Fire(Zone z, int i)
    {
        if (i >= config[z].buttons.Count) return;
        Say(config[z].buttons[i].label);
        Run(config[z].buttons[i].action);
    }

    void Run(string a)
    {
        a = a ?? "";
        if (a == "mute") { Say(Volume.ToggleMute() ? "Muted" : "Unmuted"); return; }
        var simple = Actions.Simple.FirstOrDefault(x => x[0] == a);
        if (simple != null) a = simple[2];
        if (a.StartsWith("app:") || a.StartsWith("url:"))
        {
            try { Process.Start(a.Substring(4)); } catch (Exception) { Say("Couldn't open it"); }
            return;
        }
        // Let go of the held key first, or it would be mixed into the shortcut.
        foreach (int vk in trigger.HeldKeys) Keys2.Send(vk, false);
        if (a.StartsWith("vk:")) { int vk = int.Parse(a.Substring(3)); Keys2.Send(vk, true); Keys2.Send(vk, false); }
        else if (!a.StartsWith("key:") || !Keys2.Press(a.Substring(4))) Say("Nothing chosen yet");
    }

    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [STAThread]
    static void Main()
    {
        bool first;
        using (new Mutex(true, "EdgePad.SingleInstance", out first))
        {
            if (!first) { MessageBox.Show("EdgePad is already running. Look for its icon in the system tray, near the clock.", "EdgePad"); return; }
            SetProcessDPIAware();
            Application.EnableVisualStyles();
            Application.Run(new App());
        }
    }
}
