// Turns raw touches into actions. No Windows calls in here. Same rules as mac/Sources/Core.swift.
using System;
using System.Collections.Generic;
using System.Linq;

public struct Touch
{
    public long Id; public double X, Y;   // 0..1, origin at the bottom-left of the touchpad
    public Touch(long id, double x, double y) { Id = id; X = x; Y = y; }
}

public enum Zone { None, Top, Left, Right, Bottom, Middle }
public enum Behaviour { Off, Slider, Steps, Buttons }

public interface IPadOutput
{
    void SliderBegan(Zone z);
    void SliderMoved(Zone z, double delta);
    void Step(Zone z, int direction);
    void Hover(Zone z, int index);   // -1 = nothing
    void Fire(Zone z, int index);
    void Ended();
}

public class PadController
{
    public const double SideWidth = 0.12, StripHeight = 0.18;
    public IPadOutput Output;
    public Dictionary<Zone, Behaviour> Layout = new Dictionary<Zone, Behaviour>();
    public Dictionary<Zone, int> ButtonCounts = new Dictionary<Zone, int>();
    public double EdgeSize = 1, Sensitivity = 1;
    public bool Active { get; private set; }
    public Zone Zone { get; private set; }
    /// True while a finger is working an edge; the cursor is held still only then.
    public bool Capturing { get { return Zone != Zone.None && Zone != Zone.Middle; } }

    long? current;
    double start, anchor, last;
    bool stepped;
    int hovered = -1;
    HashSet<long> present = new HashSet<long>();
    HashSet<long> ignored = new HashSet<long>();   // fingers that were down before they could count

    Behaviour At(Zone z) { Behaviour b; return Layout.TryGetValue(z, out b) ? b : Behaviour.Off; }

    public Zone ZoneAt(double x, double y)
    {
        double w = SideWidth * EdgeSize, h = StripHeight * EdgeSize;
        if (y > 1 - h && At(Zone.Top) != Behaviour.Off) return Zone.Top;
        if (x < w && At(Zone.Left) != Behaviour.Off) return Zone.Left;
        if (x > 1 - w && At(Zone.Right) != Behaviour.Off) return Zone.Right;
        if (y < h && At(Zone.Bottom) != Behaviour.Off) return Zone.Bottom;
        return Zone.Middle;
    }

    public void SetActive(bool on)
    {
        if (on == Active) return;
        Active = on;
        ignored = new HashSet<long>(present);
        Cancel();
    }

    public void Update(IList<Touch> touches)
    {
        present = new HashSet<long>(touches.Select(t => t.Id));
        if (!Active) return;
        ignored.IntersectWith(present);
        if (current.HasValue)
        {
            if (present.Contains(current.Value)) Move(touches.First(t => t.Id == current.Value)); else Lift();
        }
        else if (touches.Any(t => !ignored.Contains(t.Id))) Begin(touches.First(t => !ignored.Contains(t.Id)));
        // Extra fingers never take over when the first one lifts.
        foreach (long id in present) if (id != current) ignored.Add(id);
    }

    static bool Side(Zone z) { return z == Zone.Left || z == Zone.Right; }
    static double Along(Touch t, Zone z) { return Side(z) ? t.Y : t.X; }
    static double Away(Touch t, Zone z) { return z == Zone.Left ? t.X : z == Zone.Right ? 1 - t.X : z == Zone.Top ? 1 - t.Y : t.Y; }

    void Begin(Touch t)
    {
        current = t.Id; Zone = ZoneAt(t.X, t.Y);
        start = anchor = last = Along(t, Zone); stepped = false;
        if (At(Zone) == Behaviour.Slider) Output.SliderBegan(Zone);
        if (At(Zone) == Behaviour.Buttons) SetHover(t);
    }

    void Move(Touch t)
    {
        last = Along(t, Zone);
        Behaviour b = At(Zone);
        if (b == Behaviour.Slider) Output.SliderMoved(Zone, (last - start) * 1.25 * Sensitivity);
        else if (b == Behaviour.Buttons) SetHover(t);
        else if (b == Behaviour.Steps)
            while (Math.Abs(last - anchor) >= 0.08 / Sensitivity)
            {
                int dir = last > anchor ? 1 : -1;
                anchor += dir * 0.08 / Sensitivity; stepped = true;
                Output.Step(Zone, dir);
            }
    }

    void SetHover(Touch t)
    {
        // Buttons on the sides read top to bottom. Sliding well away from the edge cancels.
        int n; ButtonCounts.TryGetValue(Zone, out n);
        double p = Side(Zone) ? 1 - t.Y : t.X;
        int i = n == 0 || Away(t, Zone) > 0.4 ? -1 : Math.Min(n - 1, Math.Max(0, (int)(p * n)));
        if (i != hovered) { hovered = i; Output.Hover(Zone, i); }
    }

    void Lift()
    {
        Zone z = Zone; int h = hovered;
        Cancel();
        if (At(z) == Behaviour.Buttons && h >= 0) Output.Fire(z, h);
        if (At(z) == Behaviour.Steps && !stepped) Output.Step(z, last < 0.5 ? -1 : 1);
    }

    void Cancel()
    {
        bool had = current.HasValue;
        current = null; Zone = Zone.None; hovered = -1;
        if (had) Output.Ended();
    }
}

/// Decides whether the chosen key is being held by itself.
public class TriggerState
{
    public static readonly string[][] Choices = {
        new[] { "ctrl", "Either Ctrl" }, new[] { "rightCtrl", "Right Ctrl" }, new[] { "leftCtrl", "Left Ctrl" },
        new[] { "alt", "Either Alt" }, new[] { "rightAlt", "Right Alt" }, new[] { "leftAlt", "Left Alt" } };
    static readonly HashSet<int> modifiers = new HashSet<int> { 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0x5B, 0x5C };
    readonly HashSet<int> mine, down = new HashSet<int>();
    bool spoiled;   // another key was pressed, so this is a normal shortcut
    public readonly bool IsAlt;

    public TriggerState(string id)
    {
        IsAlt = id != null && id.ToLowerInvariant().Contains("alt");
        int left = IsAlt ? 0xA4 : 0xA2, right = left + 1;
        mine = new HashSet<int>();
        if (id == null || !id.StartsWith("right")) mine.Add(left);
        if (id == null || !id.StartsWith("left")) mine.Add(right);
    }
    public IEnumerable<int> HeldKeys { get { return down.Where(mine.Contains).ToList(); } }
    public bool Active { get { return down.Any(mine.Contains) && !spoiled; } }

    public void Key(int vk, bool isDown)
    {
        if (isDown)
        {
            if (modifiers.Contains(vk)) down.Add(vk);
            if (down.Any(mine.Contains) && (!mine.Contains(vk) || down.Any(k => !mine.Contains(k)))) spoiled = true;
        }
        else
        {
            down.Remove(vk);
            if (!down.Any(mine.Contains)) spoiled = false;
        }
    }
    /// Key releases can be missed while the PC is locked.
    public void Reset() { down.Clear(); spoiled = false; }
}

/// Joins touchpad reports into frames: some touchpads send one finger per report.
public class FrameAssembler
{
    readonly List<Touch> pending = new List<Touch>();
    int expected, received;

    /// slots: every contact slot in this report; down = finger is touching. Returns a full frame or null.
    public List<Touch> Add(int contactCount, IList<KeyValuePair<Touch, bool>> slots)
    {
        if (contactCount > 0) { pending.Clear(); expected = contactCount; received = 0; }
        foreach (var s in slots)
        {
            if (received >= expected) break;   // unused slots hold stale data
            received++;
            if (s.Value) pending.Add(s.Key);
        }
        if (expected == 0 || received < expected) return null;
        expected = 0;
        return new List<Touch>(pending);
    }
}
