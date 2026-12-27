using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

public class PadButton { public string label { get; set; } public string action { get; set; } }

public class Edge
{
    public string kind { get; set; }       // volume, brightness, steps, buttons, off
    public string back { get; set; }       // used by steps
    public string forward { get; set; }
    public List<PadButton> buttons { get; set; }
    public Edge() { kind = "off"; back = "key:left"; forward = "key:right"; buttons = new List<PadButton>(); }

    public Behaviour Behaviour()
    {
        return kind == "volume" || kind == "brightness" ? global::Behaviour.Slider
            : kind == "steps" ? global::Behaviour.Steps : kind == "buttons" ? global::Behaviour.Buttons : global::Behaviour.Off;
    }
    public string Summary()
    {
        if (kind == "steps") { var p = StepPreset.Match(this); return p == null ? "Custom" : p.Name; }
        return kind == "volume" ? "Volume" : kind == "brightness" ? "Brightness" : kind == "buttons" ? "Buttons" : "Nothing";
    }
}

public class StepPreset
{
    public string Name, Back, Forward;
    public static readonly StepPreset[] All = {
        new StepPreset { Name = "Skip through video", Back = "key:left", Forward = "key:right" },
        new StepPreset { Name = "Previous / next track", Back = "prevTrack", Forward = "nextTrack" },
        new StepPreset { Name = "Switch tabs", Back = "key:ctrl+shift+tab", Forward = "key:ctrl+tab" },
        new StepPreset { Name = "Switch desktops", Back = "key:win+ctrl+left", Forward = "key:win+ctrl+right" },
        new StepPreset { Name = "Zoom", Back = "key:ctrl+minus", Forward = "key:ctrl+equal" },
        new StepPreset { Name = "Undo / redo", Back = "key:ctrl+z", Forward = "key:ctrl+y" } };
    public static StepPreset Match(Edge e) { return All.FirstOrDefault(p => p.Back == e.back && p.Forward == e.forward); }
}

/// Actions are stored as text: a name below, app:<path>, url:<address> or key:<win+shift+s>.
public static class Actions
{
    // id, name, what it runs
    public static readonly string[][] Simple = {
        new[] { "playPause", "Play / Pause", "vk:179" }, new[] { "nextTrack", "Next track", "vk:176" }, new[] { "prevTrack", "Previous track", "vk:177" },
        new[] { "mute", "Mute", "" }, new[] { "showDesktop", "Show desktop", "key:win+d" }, new[] { "taskView", "Task view", "key:win+tab" },
        new[] { "screenshot", "Screenshot", "key:win+printscreen" } };
    public static string Name(string a)
    {
        a = a ?? "";
        var s = Simple.FirstOrDefault(x => x[0] == a);
        if (s != null) return s[1];
        if (a.StartsWith("app:")) return "Open " + a.Substring(a.LastIndexOfAny(new[] { ':', '\\', '/' }) + 1).Replace(".exe", "").Replace(".lnk", "");
        if (a.StartsWith("url:")) return "Open website";
        if (a.StartsWith("key:")) return "Press " + a.Substring(4);
        return "Choose...";
    }
}

public class Config
{
    public string trigger { get; set; }
    public double edgeSize { get; set; }
    public double sensitivity { get; set; }
    public Edge top { get; set; }
    public Edge left { get; set; }
    public Edge right { get; set; }
    public Edge bottom { get; set; }

    public Edge this[Zone z] { get { return z == Zone.Top ? top : z == Zone.Left ? left : z == Zone.Right ? right : bottom; } }

    public static readonly string FilePath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "EdgePad", "config.json");

    public static Config Defaults()
    {
        return new Config
        {
            trigger = "ctrl", edgeSize = 1, sensitivity = 1,
            top = new Edge { kind = "buttons", buttons = new List<PadButton> {
                new PadButton { label = "Notepad", action = "app:notepad.exe" }, new PadButton { label = "Screenshot", action = "screenshot" },
                new PadButton { label = "Desktop", action = "showDesktop" }, new PadButton { label = "Play/Pause", action = "playPause" }, new PadButton { label = "Mute", action = "mute" } } },
            left = new Edge { kind = "brightness" }, right = new Edge { kind = "volume" }, bottom = new Edge { kind = "steps" }
        };
    }
    public static string ToJson(Config c) { return new JavaScriptSerializer().Serialize(new { c.trigger, c.edgeSize, c.sensitivity, c.top, c.left, c.right, c.bottom }); }
    public static Config Parse(string json)
    {
        var c = new JavaScriptSerializer().Deserialize<Config>(json);
        if (c == null || c.top == null || c.left == null || c.right == null || c.bottom == null) throw new FormatException("Some edges are missing.");
        foreach (var e in new[] { c.top, c.left, c.right, c.bottom }) if (e.buttons == null) e.buttons = new List<PadButton>();
        c.edgeSize = Math.Min(1.4, Math.Max(0.6, c.edgeSize)); c.sensitivity = Math.Min(2, Math.Max(0.5, c.sensitivity));
        return c;
    }
    public static Config Load() { return File.Exists(FilePath) ? Parse(File.ReadAllText(FilePath)) : Defaults(); }
    public void Save() { Directory.CreateDirectory(Path.GetDirectoryName(FilePath)); File.WriteAllText(FilePath, ToJson(this)); }
}
