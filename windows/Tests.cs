using System;
using System.Collections.Generic;
using System.Linq;

class Log : IPadOutput
{
    public List<string> E = new List<string>();
    public void SliderBegan(Zone z) { E.Add("began " + z); }
    public void SliderMoved(Zone z, double d) { E.Add(z + " " + Math.Round(d * 100)); }
    public void Step(Zone z, int d) { E.Add("step " + d); }
    public void Hover(Zone z, int i) { E.Add("hover " + i); }
    public void Fire(Zone z, int i) { E.Add("fire " + z + " " + i); }
    public void Ended() { E.Add("end"); }
}
static class Tests
{
    static int failed;
    static void Report(string name, string got, string want)
    {
        if (got != want) failed++;
        Console.WriteLine(got == want ? "ok    " + name : "FAIL  " + name + ": got " + got + " want " + want);
    }
    static void Check(string name, string want, Action<PadController> run)
    {
        var l = new Log(); var c = new PadController { Output = l };
        c.Layout[Zone.Left] = c.Layout[Zone.Right] = Behaviour.Slider; c.Layout[Zone.Top] = Behaviour.Buttons; c.Layout[Zone.Bottom] = Behaviour.Steps;
        c.ButtonCounts[Zone.Top] = 5; run(c);
        Report(name, string.Join(",", l.E), want);
    }
    static Touch T(double x, double y, long id = 1) { return new Touch(id, x, y); }
    static void U(PadController c, params Touch[] t) { c.Update(t); }
    static KeyValuePair<Touch, bool> S(long id, bool down) { return new KeyValuePair<Touch, bool>(T(0.5, 0.5, id), down); }
    static string F(List<Touch> f) { return f == null ? "null" : "[" + string.Join(" ", f.Select(t => t.Id)) + "]"; }

    static int Main()
    {
        Check("inactive does nothing", "", c => { U(c, T(.95, .5)); U(c); });
        Check("right edge slides", "began Right,Right 25,end", c => { c.SetActive(true); U(c, T(.95, .4)); U(c, T(.95, .6)); U(c); });
        Check("slider keeps zone", "began Left,Left -25", c => { c.SetActive(true); U(c, T(.05, .5)); U(c, T(.5, .3)); });
        Check("top fires on lift", "hover 1,hover 2,end,fire Top 2", c => { c.SetActive(true); U(c, T(.3, .95)); U(c, T(.5, .95)); U(c); });
        Check("top cancelled", "hover 1,hover -1,end", c => { c.SetActive(true); U(c, T(.3, .95)); U(c, T(.3, .3)); U(c); });
        Check("key release cancels", "hover 1,end", c => { c.SetActive(true); U(c, T(.3, .95)); c.SetActive(false); U(c); });
        Check("bottom slide skips", "step 1,step 1,step -1,end", c => { c.SetActive(true); U(c, T(.4, .05)); U(c, T(.57, .05)); U(c, T(.47, .05)); U(c); });
        Check("bottom tap skips", "end,step -1", c => { c.SetActive(true); U(c, T(.2, .05)); U(c); });
        Check("resting finger ignored", "began Right", c => { U(c, T(.95, .5)); c.SetActive(true); U(c, T(.95, .6)); U(c); U(c, T(.95, .5, 2)); });
        Check("second finger never takes over", "began Right,end", c => { c.SetActive(true); U(c, T(.95, .5)); U(c, T(.05, .5, 2)); U(c, T(.05, .6, 2)); });

        Check("side buttons read top to bottom", "hover 0,hover 1,end,fire Left 1", c => { c.Layout[Zone.Left] = Behaviour.Buttons; c.ButtonCounts[Zone.Left] = 2; c.SetActive(true); U(c, T(.05, .8)); U(c, T(.05, .1)); U(c); });
        Check("edge set to nothing leaves cursor free", "end", c => { c.Layout[Zone.Left] = Behaviour.Off; c.SetActive(true); U(c, T(.05, .5)); if (c.Capturing) throw new Exception(); U(c); });

        var k = new TriggerState("ctrl");
        k.Key(0xA2, true); Report("left ctrl works", k.Active + "", "True");
        k.Key(0x43, true); Report("ctrl+c is a shortcut", k.Active + "", "False");
        k.Key(0xA2, true); Report("auto-repeat doesn't revive it", k.Active + "", "False");
        k.Key(0xA2, false); k.Key(0xA3, true); Report("right ctrl works after release", k.Active + "", "True");
        k.Key(0xA3, false); k.Key(0xA2, true); k.Key(0xA5, true); Report("AltGr is not ctrl", k.Active + "", "False");
        k = new TriggerState("rightAlt"); k.Key(0xA4, true); Report("right alt ignores left", k.Active + "", "False");
        k = new TriggerState("ctrl"); k.Key(0xA0, true); k.Key(0xA2, true); Report("shift first is a shortcut", k.Active + "", "False");

        string json = Config.ToJson(Config.Defaults());
        Report("settings survive a save", Config.ToJson(Config.Parse(json)), json);
        Report("shortcut names parse", (Keys2.Parse("ctrl+shift+tab") != null && Keys2.Parse("ctrl+minus") != null && Keys2.Parse("win+nope") == null) + "", "True");
        Report("every built-in action is runnable", string.Join(",", Actions.Simple.Where(x => x[2].StartsWith("key:") && Keys2.Parse(x[2].Substring(4)) == null).Select(x => x[0])), "");
        Report("every slide preset is runnable", StepPreset.All.Count(p => (p.Back.StartsWith("key:") && Keys2.Parse(p.Back.Substring(4)) == null) || (p.Forward.StartsWith("key:") && Keys2.Parse(p.Forward.Substring(4)) == null)) + "", "0");

        var a = new FrameAssembler();
        Report("one report, stale slots dropped", F(a.Add(1, new[] { S(1, true), S(9, true) })), "[1]");
        Report("split frame waits", F(a.Add(2, new[] { S(1, true) })), "null");
        Report("split frame completes", F(a.Add(0, new[] { S(2, true) })), "[1 2]");
        Report("lift gives empty frame", F(a.Add(1, new[] { S(1, false) })), "[]");
        Console.WriteLine(failed == 0 ? "all passed" : failed + " failed");
        return failed;
    }
}
