# Drakehopper-GH

Custom Grasshopper components for Rhino 8, written in C#. All components are found under **Drakehopper > Util**, except Auto Internalise (**Params > Util**).

| Component | What it does |
|---|---|
| [Auto Internalise](#auto-internalise) | Keeps a definition runnable on its own by internalizing data referenced from Rhino and Rhino.Inside.Revit. |
| [Segment Curve](#segment-curve) | Splits a curve into straight runs of whole elements within a deviation and angle limit (fast, greedy). |
| [Segment Curve (Optimized)](#segment-curve-optimized) | Same rules, but searches the whole curve with backtracking so it finds a solution whenever one exists. |
| [Divide Dist Along Curve](#divide-dist-along-curve) | Divide Distance with a different chord distance per step. |
| [Section Plane](#section-plane) | Turns a section line/curve into a plane at a curve parameter. |
## Auto Internalise

Found under **Params → Util → Auto Internalise**.

A Grasshopper definition that references geometry in a Rhino file, or reads elements from Revit through
Rhino.Inside.Revit, stops working when that file or model isn't there. This component internalizes that
data into the `.gh` file so the definition keeps running standalone.

### Inputs

All inputs default to `False`.

| Input | Mode | Behaviour |
|---|---|---|
| **Rhino** | Continuous | Internalizes geometry referenced from the Rhino file ("Set one curve", etc.): the geometry is stored in the `.gh` file and the link to the Rhino object is dropped. |
| **Revit** | Continuous | Internalizes the data coming *out of* Rhino.Inside.Revit components (e.g. the Geometry output of Element Geometry) into the first regular Grasshopper parameter it flows into, and removes that wire. Everything downstream then runs without Revit. |
| **All (once)** | One-off | Each time it switches to `True`: internalizes every parameter that supports it, including all wired inputs (wires are removed). |

**Continuous** means:

- Switching the toggle on runs immediately.
- After that it runs at most once every **15 minutes**. Rhino and Revit share this cooldown and run together.
- It always runs when the file is **saved**, ignoring the cooldown, and then saves the file again so the file on disk is standalone.

The line under the node shows the state, e.g. `Auto Rhino+Revit / 15 min · next 14:35`.

### Outputs

| Output | Contents |
|---|---|
| **Internalized Nodes** | Nodes this component internalized since a toggle was last switched on. |
| **All Internalized Nodes** | Every node in the file that holds internalized data, whether internalized manually or by this component. Default values of component inputs and still-linked Rhino references are not counted. |
| **Details** | Per item: node, Rhino object ID, type, name and layer, or the number of items taken from wires. |
| **Failed** | What couldn't be internalized and why (see below). |

Internalized nodes are outlined in orange on the canvas until a toggle is switched on again. Every run is a
single undo step.

### Things to know

- **Internalizing freezes the link.** Once a wire from Revit is removed, later changes in the Revit model no
  longer reach that part of the definition. To pick up changes: switch Revit off, reconnect, let it
  recompute, switch Revit on again.
- **Revit must deliver data at capture time.** If Revit isn't running, the model is closed or the Revit
  component has an error, nothing is overwritten; the parameter is listed under Failed and retried later.
- **Revit elements themselves can't be stored standalone.** If the data is still Revit elements (e.g. fed
  into a generic Data parameter), feed it through Element Geometry or another component that outputs Rhino
  data first.
- **Rhino references need the Rhino file open once.** References to objects that aren't in the open Rhino
  file can't be loaded; they're listed under Failed.
- **Not covered:** components that read the Rhino model at runtime instead of holding a reference, such as
  Geometry Pipeline, the Rhino 8 model components (Query Model Objects, Model Object, …) and scripts that
  read the Rhino document.


## Segment Curve

Nickname `SegCrv`.

Splits a reference curve into straight runs made of whole elements (default 1400 mm each). Each run holds
at least **Min** elements, starts and ends on the curve, and stays within **Dev** of it. The angle
between consecutive runs never exceeds **Ang**. It walks the curve once from the start and never backtracks,
so it is fast but can stop early on tight bends. Use the Optimized version for those.

| Input | Meaning |
|---|---|
| **C** | Reference curve or polyline. |
| **Min** | Minimum elements per straight run (10 = 10 x element length). |
| **Max** | Optional. Maximum elements per straight run. Not set or 0 = as long as the rules allow. |
| **Dev** | Maximum distance from the reference curve, in mm. |
| **Len** | Element length in mm (default 1400). |
| **Ang** | Maximum angle between runs, in degrees (default 5). |
| **Last** | Draw the leftover part shorter than Min as one final run if it keeps Dev and Ang (default true). |
| **Obj** | Optional. 0 = Longest runs (default), 1 = Lowest deviation per run. |

Outputs: **PL** (segmented polyline), **Pts** (run start/end points), **I** (report with sections, max angle,
max deviation, and the reason if it fails or leaves part of the curve unsegmented).

## Segment Curve (Optimized)

Nickname `SegOpt`. Same inputs and outputs as Segment Curve.

Searches the whole curve: if a run choice makes a later run impossible, earlier runs are changed
(backtracking), so run end points can differ from Segment Curve. Slower.

| **Obj** | Meaning |
|---|---|
| 0 | Longest (default): the first complete solution when trying the longest runs first. |
| 1 | Lowest deviation: the complete solution with the lowest maximum deviation. |

## Divide Dist Along Curve

Nickname `DivDist`.

Like Divide Distance, but with a different chord (straight-line) distance per step. Starting at the curve
start, each point lies exactly the given distance from the previous point.

| Input | Meaning |
|---|---|
| **C** | Reference curve. |
| **Dist** | List of chord distances, one per step (individual spacings, not cumulative). 0 returns the current point; a leading 0 gives the curve start. |

Output: **Pts**. If a distance runs past the end of the curve, a warning is shown and the remaining points are not placed.

## Section Plane

Nickname `SecPlane`.

Creates a plane on a curve at a parameter. By default the plane stands upright and perpendicular to the
curve, with its Y axis along world Z (the same as HFrame, DePlane and Plane(O, X, Z)).

| Input | Meaning |
|---|---|
| **C** | Section line or curve. |
| **t** | Raw curve parameter (default 0). Reparametrize the curve upstream if you need 0-1. |
| **Pe** | True (default): perpendicular to the curve. False: parallel to the curve. |
| **Ve** | True (default): upright. False: lies flat. |
| **Z** | True (default): use world Z as up, so upright planes stay vertical. False: follow the curve's slope, so a perpendicular plane is exactly 90 degrees to the curve. |

Output: **Pl**.
## Installing

Download only [`Install-Drakehopper.ps1`](https://raw.githubusercontent.com/Stibbz/Drakehopper-GH/main/Install-Drakehopper.ps1), close Rhino, and run it:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-Drakehopper.ps1
```

It opens a small installer window, downloads the latest release from GitHub and installs `Drakehopper.gha` into Grasshopper's Libraries folder. No .NET SDK needed. Restart Rhino and Grasshopper afterwards.

## Building

Requires the .NET SDK (the Grasshopper NuGet package is used, so Rhino is not needed to build).

```powershell
dotnet build Drakehopper -c Release
```

## Releasing

Publish a GitHub Release with a tag like `v1.1.0`. The `Release Drakehopper` workflow builds the plugin and attaches `Drakehopper.gha` to it.
