using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Windows.Forms;
using Microsoft.Win32;

/// Draws the touchpad picture for both the overlay and the settings window.
public static class PadPainter
{
    public static readonly Zone[] Edges = { Zone.Top, Zone.Left, Zone.Right, Zone.Bottom };
    static Color ColorOf(Zone z) { return z == Zone.Top ? Color.Orange : z == Zone.Left ? Color.Gold : z == Zone.Right ? Color.Turquoise : Color.LimeGreen; }

    public static RectangleF Rect(Config c, Zone z, float w, float h)
    {
        float sw = w * (float)(PadController.SideWidth * c.edgeSize), sh = h * (float)(PadController.StripHeight * c.edgeSize);
        return z == Zone.Top ? new RectangleF(0, 0, w, sh) : z == Zone.Left ? new RectangleF(0, sh, sw, h - sh)
            : z == Zone.Right ? new RectangleF(w - sw, sh, sw, h - sh) : new RectangleF(sw, h - sh, w - 2 * sw, sh);
    }
    public static GraphicsPath Round(RectangleF r, float radius)
    {
        var p = new GraphicsPath(); float d = radius * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure(); return p;
    }
    static void Text(Graphics g, string s, Font f, RectangleF r, bool vertical)
    {
        using (var mid = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap })
        {
            if (!vertical) { g.DrawString(s, f, Brushes.White, r, mid); return; }
            var state = g.Save();
            g.TranslateTransform(r.X + r.Width / 2, r.Y + r.Height / 2); g.RotateTransform(-90);
            g.DrawString(s, f, Brushes.White, new RectangleF(-r.Height / 2, -r.Width / 2, r.Height, r.Width), mid);
            g.Restore(state);
        }
    }
    public static void Draw(Graphics g, Config c, float w, float h, Zone lit, int hovered, Touch? finger)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        using (var font = new Font("Segoe UI", 11, FontStyle.Bold, GraphicsUnit.Pixel))
            foreach (var z in Edges)
            {
                Edge e = c[z]; bool on = lit == z, side = z == Zone.Left || z == Zone.Right;
                Color col = e.kind == "off" ? Color.Gray : ColorOf(z);
                RectangleF r = Rect(c, z, w, h); r.Inflate(-3, -3);
                using (var p = Round(r, 9))
                using (var fill = new SolidBrush(Color.FromArgb(on ? 130 : 36, col)))
                using (var pen = new Pen(Color.FromArgb(on ? 255 : 150, col), on ? 2 : 1.5f)) { g.FillPath(fill, p); g.DrawPath(pen, p); }
                if (e.kind == "buttons" && e.buttons.Count > 0)
                {
                    int n = e.buttons.Count;
                    for (int i = 0; i < n; i++)
                    {
                        var b = side ? new RectangleF(r.X, r.Y + i * r.Height / n, r.Width, r.Height / n) : new RectangleF(r.X + i * r.Width / n, r.Y, r.Width / n, r.Height);
                        if (on && i == hovered) { var q = b; q.Inflate(-3, -3); using (var p = Round(q, 6)) using (var fill = new SolidBrush(col)) g.FillPath(fill, p); }
                        Text(g, e.buttons[i].label, font, b, side);
                    }
                }
                else if (e.kind == "steps") Text(g, "\u2039    " + e.Summary() + "    \u203A", font, r, side);
                else Text(g, e.Summary(), font, r, side);
            }
        if (finger.HasValue) g.FillEllipse(Brushes.White, (float)finger.Value.X * w - 8, (float)(1 - finger.Value.Y) * h - 8, 16, 16);
    }
}

public class PadView : Control
{
    public Config Config; public Zone Selected = Zone.Top, Lit; public Touch? Finger; public Action<Zone> Picked;
    readonly float k;
    public PadView(float scale) { k = scale; DoubleBuffered = true; BackColor = Color.FromArgb(28, 28, 30); Cursor = Cursors.Hand; }
    float W { get { return Width / k - 20; } }
    float H { get { return Height / k - 20; } }
    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.ScaleTransform(k, k); e.Graphics.TranslateTransform(10, 10);
        PadPainter.Draw(e.Graphics, Config, W, H, Lit != Zone.None ? Lit : Selected, -1, Finger);
    }
    protected override void OnMouseDown(MouseEventArgs e)
    {
        foreach (var z in PadPainter.Edges)
            if (PadPainter.Rect(Config, z, W, H).Contains(e.X / k - 10, e.Y / k - 10)) { Selected = z; Invalidate(); Picked(z); return; }
    }
}

/// Small dialog that listens for a shortcut. Windows keeps the Win key to itself, so that is a tick box.
public class ShortcutDialog : Form
{
    public string Combo;
    readonly CheckBox win = new CheckBox { Text = "Include the Windows key", AutoSize = true };
    public ShortcutDialog(float k)
    {
        Text = "Keyboard shortcut"; Font = new Font("Segoe UI", 10); FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = MinimizeBox = false;
        StartPosition = FormStartPosition.CenterParent; ClientSize = new Size((int)(320 * k), (int)(110 * k));
        Controls.Add(new Label { Text = "Press the keys you want, for example Ctrl + Shift + T.", Location = new Point((int)(16 * k), (int)(16 * k)), Size = new Size((int)(290 * k), (int)(44 * k)) });
        win.Location = new Point((int)(18 * k), (int)(70 * k)); win.TabStop = false; Controls.Add(win);
    }
    static string NameOf(Keys key)
    {
        if (key >= Keys.A && key <= Keys.Z) return key.ToString().ToLowerInvariant();
        if (key >= Keys.D0 && key <= Keys.D9) return ((int)key - (int)Keys.D0).ToString();
        if (key >= Keys.F1 && key <= Keys.F24) return key.ToString().ToLowerInvariant();
        switch (key)
        {
            case Keys.Left: return "left"; case Keys.Right: return "right"; case Keys.Up: return "up"; case Keys.Down: return "down";
            case Keys.Space: return "space"; case Keys.Enter: return "enter"; case Keys.Tab: return "tab"; case Keys.Escape: return "escape";
            case Keys.Delete: return "delete"; case Keys.OemMinus: return "minus"; case Keys.Oemplus: return "equal"; default: return null;
        }
    }
    protected override bool ProcessCmdKey(ref Message m, Keys data)
    {
        string n = NameOf(data & Keys.KeyCode);
        if (n == null) return true;
        Combo = (win.Checked ? "win+" : "") + ((data & Keys.Control) != 0 ? "ctrl+" : "") + ((data & Keys.Alt) != 0 ? "alt+" : "") + ((data & Keys.Shift) != 0 ? "shift+" : "") + n;
        DialogResult = DialogResult.OK;
        return true;
    }
}

public class SettingsForm : Form
{
    public Action Changed;                       // the config was edited: save and apply it
    public Func<string> ProblemText;             // null when all is well
    Config config;
    readonly float k;
    readonly PadView pad;
    readonly Panel inspector = new Panel();
    readonly Label status = new Label(), key = new Label();
    readonly ComboBox trigger = new ComboBox();
    readonly TrackBar size = new TrackBar(), speed = new TrackBar();
    readonly CheckBox startup = new CheckBox();
    readonly Timer timer = new Timer { Interval = 500 };
    bool loading;
    public const string Version = "0.6.0";
    const string SiteUrl = "https://anothervivek.com", Email = "hello@anothervivek.com", Releases = "https://github.com/anothervivek/edgepad/releases";
    static void Open(string url) { try { System.Diagnostics.Process.Start(url); } catch { MessageBox.Show(url, "EdgePad"); } }
    void ShowAbout()
    {
        using (var f = new Form { Text = "About EdgePad", Font = Font, BackColor = Color.White, AutoScaleMode = AutoScaleMode.None, FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, ShowInTaskbar = false, StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(S(340), S(360)) })
        {
            var middle = ContentAlignment.MiddleCenter;
            var icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            Put(f, new PictureBox { Image = icon.ToBitmap(), SizeMode = PictureBoxSizeMode.Zoom }, 138, 24, 64, 64);
            Put(f, new Label { Text = "EdgePad", TextAlign = middle, Font = new Font("Segoe UI", 16, FontStyle.Bold) }, 10, 94, 320, 34);
            Put(f, new Label { Text = "Version " + Version, TextAlign = middle, ForeColor = Color.DimGray }, 10, 128, 320, 22);
            Action<string, int, int, string> link = (text, start, y, url) =>
            {
                var l = Put(f, new LinkLabel { Text = text, TextAlign = middle, LinkArea = new LinkArea(start, text.Length - start) }, 10, y, 320, 24);
                l.LinkClicked += (s, e) => Open(url);
            };
            link("Made with \u2665 by @anothervivek", 15, 164, SiteUrl);
            Put(f, new Label { Text = "Feedback and anything else", TextAlign = middle, ForeColor = Color.DimGray }, 10, 200, 320, 22);
            link(Email, 0, 222, "mailto:" + Email + "?subject=EdgePad%20" + Version + "%20feedback");
            link("anothervivek.com", 0, 246, SiteUrl);
            link("Check for updates", 0, 282, Releases);
            Put(f, new Label { Text = "\u00A9 2026 anothervivek", TextAlign = middle, ForeColor = Color.Gray }, 10, 326, 320, 22);
            f.ShowDialog(this);
        }
    }
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    int S(float v) { return (int)(v * k); }
    T Put<T>(Control parent, T c, int x, int y, int w, int h) where T : Control { c.SetBounds(S(x), S(y), S(w), S(h)); parent.Controls.Add(c); return c; }

    public SettingsForm(Config c)
    {
        using (var g = Graphics.FromHwnd(IntPtr.Zero)) k = g.DpiX / 96f;
        AutoScaleMode = AutoScaleMode.None; Text = "EdgePad"; Font = new Font("Segoe UI", 9.5f); BackColor = Color.White;
        FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false; StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(S(900), S(590));

        Put(this, new Label { Text = "EdgePad", Font = new Font("Segoe UI", 17, FontStyle.Bold) }, 18, 12, 200, 36);
        Put(this, new Label { Text = "Click an edge to choose what it does. Changes save by themselves.", ForeColor = Color.DimGray }, 20, 48, 520, 22);
        key.TextAlign = ContentAlignment.MiddleCenter; Put(this, key, 660, 20, 220, 34);
        status.ForeColor = Color.Firebrick; Put(this, status, 20, 72, 860, 22);

        pad = Put(this, new PadView(k), 20, 100, 420, 270);
        pad.Picked = z => BuildInspector();
        Put(this, new Label { Text = "Touch the touchpad to see where your finger lands.", ForeColor = Color.DimGray }, 20, 376, 420, 22);

        Put(this, new Label { Text = "Key to hold" }, 20, 412, 90, 22);
        trigger.DropDownStyle = ComboBoxStyle.DropDownList;
        foreach (var t in TriggerState.Choices) trigger.Items.Add(t[1]);
        Put(this, trigger, 116, 408, 180, 28);
        trigger.SelectedIndexChanged += (s, e) => Edit(() => config.trigger = TriggerState.Choices[trigger.SelectedIndex][0]);
        Put(this, new Label { Text = "Edge size" }, 20, 454, 90, 22);
        size.Minimum = 60; size.Maximum = 140; size.TickStyle = TickStyle.None; Put(this, size, 110, 450, 330, 32);
        size.ValueChanged += (s, e) => Edit(() => config.edgeSize = size.Value / 100.0);
        Put(this, new Label { Text = "Sensitivity" }, 20, 496, 90, 22);
        speed.Minimum = 50; speed.Maximum = 200; speed.TickStyle = TickStyle.None; Put(this, speed, 110, 492, 330, 32);
        speed.ValueChanged += (s, e) => Edit(() => config.sensitivity = speed.Value / 100.0);

        inspector.BackColor = Color.FromArgb(245, 245, 247); Put(this, inspector, 460, 100, 420, 424);

        startup.Text = "Start with Windows"; Put(this, startup, 20, 546, 220, 26);
        startup.CheckedChanged += (s, e) => { if (!loading) SetStartup(startup.Checked); };
        var reset = Put(this, new Button { Text = "Reset to defaults", FlatStyle = FlatStyle.System }, 740, 542, 140, 30);
        var about = Put(this, new Button { Text = "About", FlatStyle = FlatStyle.System }, 630, 542, 100, 30);
        about.Click += (s, e) => ShowAbout();
        reset.Click += (s, e) =>
        {
            if (MessageBox.Show(this, "Reset every edge and button? Your current setup will be replaced.", "EdgePad", MessageBoxButtons.OKCancel) != DialogResult.OK) return;
            var d = Config.Defaults();
            config.trigger = d.trigger; config.edgeSize = d.edgeSize; config.sensitivity = d.sensitivity;
            config.top = d.top; config.left = d.left; config.right = d.right; config.bottom = d.bottom;
            Changed(); Load(config);
        };
        timer.Tick += (s, e) => status.Text = ProblemText() ?? "";
        VisibleChanged += (s, e) => { timer.Enabled = Visible; if (Visible) status.Text = ProblemText() ?? ""; };
        FormClosing += (s, e) => { if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); } };
        Load(c);
    }

    new void Load(Config c)
    {
        loading = true;
        config = c; pad.Config = c;
        trigger.SelectedIndex = Math.Max(0, Array.FindIndex(TriggerState.Choices, t => t[0] == c.trigger));
        size.Value = (int)(c.edgeSize * 100); speed.Value = (int)(c.sensitivity * 100);
        using (var r = Registry.CurrentUser.OpenSubKey(RunKey)) startup.Checked = r != null && r.GetValue("EdgePad") != null;
        loading = false;
        ShowKey(false); pad.Invalidate(); BuildInspector();
    }
    void Edit(Action change)
    {
        if (loading) return;
        change(); Changed(); ShowKey(false); pad.Invalidate();
    }
    void SetStartup(bool on)
    {
        try
        {
            using (var r = Registry.CurrentUser.CreateSubKey(RunKey))
                if (on) r.SetValue("EdgePad", "\"" + Application.ExecutablePath + "\""); else r.DeleteValue("EdgePad", false);
        }
        catch (Exception x) { MessageBox.Show(this, x.Message, "Couldn't change startup"); }
    }

    public void ShowKey(bool held)
    {
        key.Text = held ? "\u2713  Key held" : "Hold " + TriggerState.Choices[Math.Max(0, trigger.SelectedIndex)][1].Replace("Either ", "");
        key.BackColor = held ? Color.FromArgb(190, 235, 200) : Color.FromArgb(238, 238, 240);
    }
    public void ShowTouch(Zone lit, Touch? finger) { pad.Lit = lit; pad.Finger = finger; pad.Invalidate(); }

    void BuildInspector()
    {
        Zone z = pad.Selected; Edge e = config[z];
        inspector.SuspendLayout();
        while (inspector.Controls.Count > 0) inspector.Controls[0].Dispose();
        Put(inspector, new Label { Text = z + " edge", Font = new Font("Segoe UI", 13, FontStyle.Bold) }, 14, 12, 300, 28);
        Put(inspector, new Label { Text = "Does" }, 16, 52, 44, 22);
        var kind = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
        kind.Items.AddRange(new object[] { "Volume", "Screen brightness", "Buttons" });
        foreach (var p in StepPreset.All) kind.Items.Add(p.Name);
        kind.Items.Add("Custom slide"); kind.Items.Add("Nothing");
        var match = StepPreset.Match(e);
        int custom = 3 + StepPreset.All.Length;
        kind.SelectedIndex = e.kind == "volume" ? 0 : e.kind == "brightness" ? 1 : e.kind == "buttons" ? 2 : e.kind != "steps" ? custom + 1
            : match == null ? custom : 3 + Array.IndexOf(StepPreset.All, match);
        Put(inspector, kind, 64, 48, 220, 28);
        kind.SelectionChangeCommitted += (s, a) =>
        {
            int i = kind.SelectedIndex;
            Edit(() =>
            {
                if (i < 3) e.kind = new[] { "volume", "brightness", "buttons" }[i];
                else if (i < custom) { e.kind = "steps"; e.back = StepPreset.All[i - 3].Back; e.forward = StepPreset.All[i - 3].Forward; }
                else if (i == custom) { e.kind = "steps"; e.back = e.forward = ""; }
                else e.kind = "off";
            });
            Rebuild();
        };
        bool side = z == Zone.Left || z == Zone.Right;
        string help = e.kind == "buttons" ? "Slide to a button and lift to run it. Slide away to cancel." : e.kind == "steps" ? "Slide to repeat, or tap either end once."
            : e.kind == "off" ? "This edge stays part of the normal touchpad." : "Slide along the edge to change it.";
        Put(inspector, new Label { Text = help, ForeColor = Color.DimGray }, 16, 86, 390, 22);
        if (e.kind == "steps")
        {
            Put(inspector, new Label { Text = side ? "Down" : "Left" }, 16, 122, 50, 22); ActionButton(70, 118, 240, e.back, a => e.back = a);
            Put(inspector, new Label { Text = side ? "Up" : "Right" }, 16, 158, 50, 22); ActionButton(70, 154, 240, e.forward, a => e.forward = a);
        }
        if (e.kind == "buttons")
        {
            for (int n = 0; n < e.buttons.Count; n++)
            {
                int i = n, y = 116 + n * 33; PadButton b = e.buttons[i];
                var name = Put(inspector, new TextBox { Text = b.label, AccessibleName = "Name" }, 16, y + 1, 110, 26);
                name.TextChanged += (s, a) => Edit(() => b.label = name.Text);
                ActionButton(134, y, 178, b.action, a =>
                {
                    b.action = a;
                    if (string.IsNullOrEmpty(b.label) || b.label == "New") b.label = Actions.Name(a).Replace("Open ", "").Replace("Press ", "");
                });
                var up = Put(inspector, new Button { Text = "\u2191", Enabled = i > 0, AccessibleName = "Move up", FlatStyle = FlatStyle.System }, 320, y, 36, 28);
                up.Click += (s, a) => { Edit(() => { e.buttons.RemoveAt(i); e.buttons.Insert(i - 1, b); }); Rebuild(); };
                var del = Put(inspector, new Button { Text = "\u2715", AccessibleName = "Remove", FlatStyle = FlatStyle.System }, 362, y, 36, 28);
                del.Click += (s, a) => { Edit(() => e.buttons.Remove(b)); Rebuild(); };
            }
            var add = Put(inspector, new Button { Text = "+ Add button", Enabled = e.buttons.Count < 8, FlatStyle = FlatStyle.System }, 16, 118 + e.buttons.Count * 33, 120, 30);
            add.Click += (s, a) => { Edit(() => e.buttons.Add(new PadButton { label = "New", action = "" })); Rebuild(); };
        }
        inspector.ResumeLayout();
    }
    // Waits until the click that asked for it has finished, since it removes the clicked control.
    void Rebuild() { BeginInvoke((Action)BuildInspector); }

    void ActionButton(int x, int y, int w, string action, Action<string> set)
    {
        var b = Put(inspector, new Button { Text = Actions.Name(action), TextAlign = ContentAlignment.MiddleLeft, AutoEllipsis = true }, x, y, w, 28);
        Action<string> pick = a => { Edit(() => set(a)); Rebuild(); };
        var m = new ContextMenuStrip();
        m.Items.Add("Open app...", null, (s, e) =>
        {
            using (var d = new OpenFileDialog { Filter = "Apps|*.exe;*.lnk", InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms), DereferenceLinks = false })
                if (d.ShowDialog(this) == DialogResult.OK) pick("app:" + d.FileName);
        });
        m.Items.Add("Open website...", null, (s, e) =>
        {
            string u = AskUrl(action != null && action.StartsWith("url:") ? action.Substring(4) : "https://");
            if (u != null) pick("url:" + u);
        });
        m.Items.Add("Keyboard shortcut...", null, (s, e) => { using (var d = new ShortcutDialog(k)) if (d.ShowDialog(this) == DialogResult.OK) pick("key:" + d.Combo); });
        m.Items.Add(new ToolStripSeparator());
        foreach (var a in Actions.Simple) { string id = a[0]; m.Items.Add(a[1], null, (s, e) => pick(id)); }
        b.Click += (s, e) => m.Show(b, 0, b.Height);
        b.Disposed += (s, e) => m.Dispose();
    }
    string AskUrl(string current)
    {
        using (var f = new Form { Text = "Website to open", Font = Font, FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(S(360), S(92)) })
        {
            var t = Put(f, new TextBox { Text = current }, 14, 14, 332, 26);
            f.AcceptButton = Put(f, new Button { Text = "Save", DialogResult = DialogResult.OK }, 266, 50, 80, 30);
            if (f.ShowDialog(this) != DialogResult.OK) return null;
            string s = t.Text.Trim(); Uri u;
            if (!s.Contains("://")) s = "https://" + s;
            if (Uri.TryCreate(s, UriKind.Absolute, out u) && (u.Scheme == "http" || u.Scheme == "https")) return u.AbsoluteUri;
            MessageBox.Show(this, "That doesn't look like a web address.", "EdgePad");
            return null;
        }
    }
}
