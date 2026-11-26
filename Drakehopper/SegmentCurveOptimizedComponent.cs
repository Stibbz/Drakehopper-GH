using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using Grasshopper.Kernel;
using Rhino.Geometry;

namespace Drakehopper
{
  /// <summary>
  /// Like Segment Curve, but searches the whole curve (depth-first with backtracking) instead of committing
  /// to each run as it goes. Run lengths earlier in the curve are changed when that lets later runs fit.
  /// </summary>
  public class SegmentCurveOptimizedComponent : GH_Component
  {
    private const double Sample = 25.0;
    private const int NodeBudget = 300000;

    public SegmentCurveOptimizedComponent()
      : base("Segment Curve (Optimized)", "SegOpt",
             "Splits a curve into straight runs of whole elements by searching the WHOLE curve: if a run choice " +
             "makes a later run impossible, earlier runs are changed (backtracking). Run end points therefore " +
             "move compared to Segment Curve. Each run holds at least Min elements, starts and ends on the curve, " +
             "stays within Dev of it, and the angle between runs never exceeds Ang. " +
             "Objective 0 = longest runs, 1 = lowest maximum deviation. Slower than Segment Curve.",
             "Drakehopper", "Util")
    { }

    public override Guid ComponentGuid => new Guid("5e9b1a3c-8d27-4f64-b0c1-2a7d94e6f518");
    protected override Bitmap Icon => null;
    public override GH_Exposure Exposure => GH_Exposure.primary;

    protected override void RegisterInputParams(GH_InputParamManager pManager)
    {
      pManager.AddCurveParameter("Curve", "C", "Reference curve or polyline.", GH_ParamAccess.item);
      pManager.AddIntegerParameter("Min elements", "Min", "Minimum elements per straight run (10 = 10 x element length).", GH_ParamAccess.item);
      pManager.AddIntegerParameter("Max elements", "Max", "Optional maximum elements per straight run. Not set (or 0) = no limit.", GH_ParamAccess.item);
      pManager.AddNumberParameter("Max deviation", "Dev", "Maximum distance between runs and the reference curve, in mm.", GH_ParamAccess.item);
      pManager.AddNumberParameter("Element length", "Len", "Element length in mm. Default 1400.", GH_ParamAccess.item, 1400.0);
      pManager.AddNumberParameter("Max angle", "Ang", "Maximum angle between consecutive runs, in degrees. Default 5.", GH_ParamAccess.item, 5.0);
      pManager.AddBooleanParameter("Connect last", "Last",
        "Draw the final leftover part (shorter than Min elements) as one run of round(rest / element length) elements, " +
        "if it keeps Dev and Ang. Default true.", GH_ParamAccess.item, true);
      pManager.AddIntegerParameter("Objective", "Obj",
        "Optional. What the whole-curve search aims for. " +
        "0 = Longest (default): the first complete solution when trying the longest runs first. " +
        "1 = Lowest deviation: the complete solution with the lowest maximum deviation (found by tightening Dev " +
        "until no complete solution exists). Both use backtracking, so a solution is found whenever one exists.",
        GH_ParamAccess.item, 0);
      pManager[2].Optional = true;
      pManager[7].Optional = true;
    }

    protected override void RegisterOutputParams(GH_OutputParamManager pManager)
    {
      pManager.AddCurveParameter("Polyline", "PL", "Segmented polyline.", GH_ParamAccess.item);
      pManager.AddPointParameter("Points", "Pts", "Start and end points of each run (polyline vertices).", GH_ParamAccess.list);
      pManager.AddTextParameter("Info", "I", "Report: sections, max angle, max deviation, failure reason.", GH_ParamAccess.item);
    }

    protected override void SolveInstance(IGH_DataAccess DA)
    {
      Curve crv = null;
      int minElem = 0, maxElem = 0, objective = 0;
      double maxDev = 0, elemLen = 1400.0, maxAngle = 5.0;
      bool connectLast = true;
      DA.GetData(0, ref crv);
      if (!DA.GetData(1, ref minElem)) return;
      DA.GetData(2, ref maxElem);
      if (!DA.GetData(3, ref maxDev)) return;
      DA.GetData(4, ref elemLen);
      DA.GetData(5, ref maxAngle);
      DA.GetData(6, ref connectLast);
      DA.GetData(7, ref objective);
      if (elemLen <= 0) elemLen = 1400.0;
      if (maxAngle <= 0) maxAngle = 5.0;

      var points = new List<Point3d>();
      string info = Execute(crv, minElem, maxElem, maxDev, elemLen, maxAngle, connectLast, objective == 1, points);

      if (points.Count >= 2)
      {
        DA.SetData(0, new PolylineCurve(points));
        DA.SetDataList(1, points);
      }
      DA.SetData(2, info);
      if (info.StartsWith("RESULT: FAILED"))
        AddRuntimeMessage(GH_RuntimeMessageLevel.Warning, info.Split('\n').Skip(1).FirstOrDefault() ?? "Failed");
    }

    private sealed class RunInfo
    {
      public Point3d End;
      public int N;
      public double Dev, Ang;
    }

    private enum Status { Ok, Short, Dev, Ang }

    private sealed class Solver
    {
      public List<Point3d> X;
      public double[] S;
      public int N, nMin, maxN;
      public double elem, angMax, devLimit, total, minRun;
      public bool connectLast;

      public List<RunInfo> Stack = new List<RunInfo>();
      public List<RunInfo> Deepest = new List<RunInfo>();
      public double DeepestPos = -1;
      public Point3d DeepStart;
      public int DeepI;
      public Vector3d? DeepPrev;
      public int iFinal;           // sample index after the last placed run in a complete solution
      public bool OutOfBudget;

      private int nodes;
      private readonly HashSet<(int, int, int, int)> failed = new HashSet<(int, int, int, int)>();

      public (Status st, Point3d end, int j, double dev, double ang) Attempt(Point3d start, int iCur, int j, Vector3d? prevDir, int n)
      {
        double L = n * elem;
        while (j < N && start.DistanceTo(X[j]) < L) j++;
        if (j >= N) return (Status.Short, Point3d.Unset, j, 0.0, 0.0);
        double d0 = start.DistanceTo(X[j - 1]), d1 = start.DistanceTo(X[j]);
        double f = d1 == d0 ? 0.0 : (L - d0) / (d1 - d0);
        Point3d a = X[j - 1], b = X[j];
        Point3d end = a + (b - a) * f;
        double dev = 0.0;
        for (int k = iCur; k <= j; k++) dev = Math.Max(dev, SegmentCurveComponent.SegDist(X[k], start, end));
        double ang = SegmentCurveComponent.AngleDeg(prevDir, start, end);
        if (dev > devLimit) return (Status.Dev, end, j, dev, ang);
        if (ang > angMax + 1e-9) return (Status.Ang, end, j, dev, ang);
        return (Status.Ok, end, j, dev, ang);
      }

      public bool Dfs(Point3d start, int iCur, Vector3d? prev)
      {
        if (++nodes > NodeBudget) { OutOfBudget = true; return false; }
        double pos = S[Math.Min(iCur + 1, N - 1)];
        if (pos > DeepestPos)
        {
          DeepestPos = pos;
          Deepest = new List<RunInfo>(Stack);
          DeepStart = start; DeepI = iCur; DeepPrev = prev;
        }
        var key = (iCur,
                   (int)Math.Round(start.X / 10.0),
                   (int)Math.Round(start.Y / 10.0),
                   prev.HasValue ? (int)Math.Round(Math.Atan2(prev.Value.Y, prev.Value.X) * 180.0 / Math.PI) : int.MinValue);
        if (failed.Contains(key)) return false;

        var cands = new List<(RunInfo run, int j)>();
        int n = nMin, jj = iCur + 1;
        while (true)
        {
          var r = Attempt(start, iCur, jj, prev, n);
          jj = r.j;
          if (r.st == Status.Ok)
          {
            cands.Add((new RunInfo { End = r.end, N = n, Dev = r.dev, Ang = r.ang }, r.j));
            if (n >= maxN) break;
            n++;
            continue;
          }
          if (r.st == Status.Ang && n < maxN) { n++; continue; }
          break;
        }

        // longest first
        for (int c = cands.Count - 1; c >= 0; c--)
        {
          Stack.Add(cands[c].run);
          if (Dfs(cands[c].run.End, cands[c].j - 1, SegmentCurveComponent.Unit(start, cands[c].run.End))) return true;
          Stack.RemoveAt(Stack.Count - 1);
          if (OutOfBudget) return false;
        }

        double rem = total - pos;
        if (cands.Count == 0 && rem < minRun && Stack.Count > 0)
        {
          iFinal = iCur;
          if (connectLast && elem * 0.5 < rem)
          {
            int nLast = Math.Max(1, (int)Math.Floor(rem / elem + 0.5));
            for (int m = Math.Min(nLast, nMin - 1); m > 0; m--)
            {
              var r = Attempt(start, iCur, iCur + 1, prev, m);
              if (r.st != Status.Ok) continue;
              Stack.Add(new RunInfo { End = r.end, N = m, Dev = r.dev, Ang = r.ang });
              iFinal = r.j - 1;
              break;
            }
          }
          return true;
        }
        failed.Add(key);
        return false;
      }

      public bool Solve()
      {
        Stack.Clear();
        return Dfs(X[0], 0, null);
      }
    }

    private static string Execute(Curve crv, int minElemIn, int maxElem, double maxDev, double elem, double angMax,
                                  bool connectLast, bool minDev, List<Point3d> outPts)
    {
      if (crv == null) return "RESULT: FAILED\nCause: no curve input";
      int nMin = Math.Max(1, minElemIn);
      double total = crv.GetLength();
      double minRun = nMin * elem;
      if (minRun > total)
        return string.Join("\n",
          "RESULT: FAILED",
          "Cause: min elements too large",
          $"  - Minimum run: {nMin} x {elem:F0} = {minRun:F0} mm",
          $"  - Curve length: {total:F0} mm",
          $"Fix: lower min elements to at most {(int)Math.Floor(total / elem)}.");

      double[] ts = crv.DivideByLength(Sample, true);
      if (ts == null || ts.Length < 2)
        ts = crv.DivideByCount(Math.Max(2, (int)(total / Sample)), true);
      var X = ts.Select(t => crv.PointAt(t)).ToList();
      if (X[X.Count - 1].DistanceTo(crv.PointAtEnd) > 1e-6) X.Add(crv.PointAtEnd);
      int N = X.Count;
      var S = new double[N];
      for (int i = 1; i < N; i++) S[i] = S[i - 1] + X[i - 1].DistanceTo(X[i]);

      int maxN = maxElem > 0 ? Math.Max(nMin, maxElem) : int.MaxValue;

      Solver Make(double dev) => new Solver
      {
        X = X, S = S, N = N, nMin = nMin, maxN = maxN, elem = elem, angMax = angMax,
        devLimit = dev, total = total, minRun = minRun, connectLast = connectLast,
      };

      var best = Make(maxDev);
      bool ok = best.Solve();
      if (ok && minDev)
      {
        double lo = 0.0, hi = maxDev;
        for (int it = 0; it < 14 && hi - lo > 0.05; it++)
        {
          double mid = (lo + hi) / 2.0;
          var s = Make(mid);
          if (s.Solve()) { best = s; hi = mid; }
          else lo = mid;
        }
      }

      List<RunInfo> runs = ok ? best.Stack : best.Deepest;
      int iEnd = ok ? best.iFinal : best.DeepI;
      if (runs.Count == 0)
      {
        var r0 = best.Attempt(X[0], 0, 1, null, nMin);
        string[] cause;
        if (r0.st == Status.Dev)
          cause = new[] { "Cause: deviation too large",
            $"  - Shortest allowed run: {minRun:F0} mm ({nMin} elements)",
            $"  - Deviation from curve: {r0.dev:F1} mm",
            $"  - Limit (max deviation): {maxDev:F1} mm",
            $"Fix: raise max deviation to at least {r0.dev:F1} mm, or lower min elements." };
        else
          cause = new[] { $"Cause: no run of {minRun:F0} mm ({nMin} elements) fits",
            "  - The curve is too short or folds back on itself", "Fix: lower min elements." };
        return string.Join("\n", new[] { "RESULT: FAILED" }.Concat(cause));
      }

      outPts.Add(X[0]);
      foreach (var r in runs) outPts.Add(r.End);

      double remaining = total - S[Math.Min(iEnd + 1, N - 1)];
      bool incomplete = remaining > elem * 0.5;
      bool failed = !ok || remaining >= minRun;
      var counts = runs.Select(r => r.N).ToList();
      string perSection = counts.Distinct().Count() == 1 ? $"{counts[0]} each" : string.Join(", ", counts);
      var angs = runs.Skip(1).Select(r => r.Ang).ToList();
      var lines = new List<string>
      {
        "RESULT: " + (failed ? "FAILED" : "OK"),
        $"- Straight sections: {runs.Count}",
        $"- Elements: {counts.Sum()} total ({perSection})",
        $"- Run length: {counts.Min() * elem:F0} - {counts.Max() * elem:F0} mm",
        $"- Max angle: {(angs.Count > 0 ? angs.Max() : 0.0):F2} deg (limit {angMax:F1} deg)",
        $"- Max deviation: {runs.Max(r => r.Dev):F1} mm (limit {maxDev:F1} mm)",
      };
      if (best.OutOfBudget && !ok)
        lines.Add("- Search stopped at its step limit; a solution may still exist. Try a larger Min or Dev.");
      if (incomplete)
      {
        lines.Add($"- Not segmented: {remaining:F0} mm of {total:F0} mm");
        if (!ok)
        {
          var r = best.Attempt(best.DeepStart, best.DeepI, best.DeepI + 1, best.DeepPrev, nMin);
          if (r.st == Status.Dev)
            lines.Add($"  Reason: no way found to continue; the next run of {nMin} elements deviates {r.dev:F1} mm (limit {maxDev:F1} mm) for every option tried");
          else if (r.st == Status.Ang)
            lines.Add($"  Reason: no way found to continue; the next run of {nMin} elements kinks {r.ang:F1} deg (limit {angMax:F1} deg) for every option tried");
          else
            lines.Add($"  Reason: remaining curve is shorter than the minimum run ({minRun:F0} mm)");
        }
        else lines.Add($"  Reason: remaining curve is shorter than the minimum run ({minRun:F0} mm)");
      }
      return string.Join("\n", lines);
    }
  }
}
