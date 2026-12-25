"""Exercise retained frames, settings and Analyse with a hidden Win32 window."""
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import CURRENT, build, execute, hidden, replace_once


def driver():
    src = hidden(CURRENT.read_text(encoding="utf-8-sig")).split("\nInitDpiScale()\n")[0]
    assert "#RDW_ERASE | #RDW_ALLCHILDREN" not in src
    assert src.count("StartDrawing(CanvasOutput(") == 1  # subclass failure only
    src = replace_once(src, "Procedure.s ViewPreferencesPath()", """
Procedure.s ViewPreferencesPath()
  ProcedureReturn GetCurrentDirectory() + "view.ini" """.rstrip())
    src = replace_once(src, r"  HideWindow(viewer\win, #False)", "")
    src = replace_once(src, r"  SetActiveWindow(viewer\win)", "")
    return src + r'''
OpenConsole()
InitDpiScale()
BuildGUI()
Define id.i, pass.i, w.i, h.i, sample.i, dc.i, copy.i, frames.i, old.i, color.i, diff.i
Define before.i, after.i, x.i, y.i
For id = 0 To #G_Count - 1
  If IsGadget(id) And GadgetType(id) = #PB_GadgetType_Canvas
    If Not canvasProc(id) Or Not canvasFrame(id) : PrintN("Missing frame " + Str(id)) : End 1 : EndIf
    If Not CanvasSize(id, @w, @h) Or w <> ImageWidth(canvasFrame(id)) Or h <> ImageHeight(canvasFrame(id)) : End 2 : EndIf
    frames + 1
  EndIf
Next
If frames <> 12 : PrintN(Str(frames)) : End 3 : EndIf

Procedure TestPixels(id.i)
  Protected w.i, h.i, bmp.i, dc.i, x.i, y.i, pixel.l, got.l, varied.i, initial.i = -1, surface.i
  If Not CanvasSize(id, @w, @h) : End 4 : EndIf
  surface = CreateImage(#PB_Any, w, h, 24)
  dc = StartDrawing(ImageOutput(surface))
  SendMessage_(GadgetID(id), #WM_PRINTCLIENT, dc, #PRF_CLIENT)
  SendMessage_(GadgetID(id), #WM_ERASEBKGND, dc, 0)
  StopDrawing()
  Protected ix.i, iy.i
  For iy = 0 To 24
    y = iy * (h - 1) / 24
    For ix = 0 To 60
      x = ix * (w - 1) / 60
      StartDrawing(ImageOutput(canvasFrame(id)))
      pixel = Point(x, y) & $FFFFFF
      StopDrawing()
      StartDrawing(ImageOutput(surface))
      got = Point(x, y) & $FFFFFF
      StopDrawing()
      If pixel <> got : PrintN("Pixel mismatch " + Str(id)) : End 5 : EndIf
      If initial = -1 : initial = got : EndIf
      If initial <> got : varied = 1 : EndIf
    Next
  Next
  FreeImage(surface)
  If Not varied : PrintN("Blank " + Str(id)) : End 6 : EndIf
EndProcedure
DrawProgressCanvas(45, #True)
TestPixels(#G_Progress)
TestPixels(#G_TitleBar)
TestPixels(#G_PanelWork)
TestPixels(#G_PlotCanvas)
TestPixels(#G_Derived)
TestPixels(#G_PlotInfo)

; Find a solid point on the reference curve, away from the waiting badge.
Procedure CheckWaitingPlot()
  Protected w.i, h.i, x.i, y.i, faded.l, originalLimit.i = configuredPlotThreshold
  configuredPlotThreshold = 100
  UpdateDistributionPlot()
  If Not deviationStatsCountAtOrAboveThreshold : End 26 : EndIf
  If Not CanvasSize(#G_PlotCanvas, @w, @h) : End 27 : EndIf
  StartDrawing(ImageOutput(canvasFrame(#G_PlotCanvas)))
  y = h * 2 / 3
  For x = 1 To w / 3
    If (Point(x, y) & $FFFFFF) = uiAccent : Break : EndIf
  Next
  StopDrawing()
  If x > w / 3 : End 28 : EndIf

  simulationIsRunning = #True
  runLiveGraphEnabled = #True
  gAwaitingFirstPlot = #True
  ResetDeviationStats()
  configuredPlotThreshold = originalLimit
  plotHalfStep = 0.5
  UpdateDistributionPlot()
  TestPixels(#G_PlotCanvas)
  StartDrawing(ImageOutput(canvasFrame(#G_PlotCanvas)))
  faded = Point(x, y) & $FFFFFF
  StopDrawing()
  If Red(faded) <= Red(uiAccent) Or Red(faded) >= 255 : End 29 : EndIf
  UpdateDistributionPlot()
  StartDrawing(ImageOutput(canvasFrame(#G_PlotCanvas)))
  If (Point(x, y) & $FFFFFF) <> faded : End 30 : EndIf
  StopDrawing()
  If Not gAwaitingFirstPlot Or deviationStatsCount Or deviationStatsCountAtOrAboveThreshold : End 31 : EndIf

  ; Only the new batch contributes to the next frame and threshold tally.
  MergeDeviationStats(2, 1500.5, 4500000.0, 3000.5)
  plotFrequency(0) = 1
  plotFrequency(3000) = 1
  UpdateDistributionPlot()
  If gAwaitingFirstPlot Or deviationStatsCount <> 2 Or deviationStatsCountAtOrAboveThreshold <> 1 : End 32 : EndIf
  simulationIsRunning = #False
  LoadEmbeddedDeviationData()
  PrintN("Waiting graph retained, faded once and replaced with fresh statistics")
EndProcedure
CheckWaitingPlot()
BeginUiRedrawBatch()
BeginUiRedrawBatch()
old = canvasFrame(#G_PlotCanvas)
gInSizeMove = 1
gViewScalePct = 75
ApplyLayout()
If canvasFrame(#G_PlotCanvas) <> old Or gRedrawBatchDepth <> 2 : End 7 : EndIf
EndUiRedrawBatch()
gInSizeMove = 0
ApplyLayout()
If canvasFrame(#G_PlotCanvas) = old Or gRedrawBatchDepth <> 1 : End 8 : EndIf
EndUiRedrawBatch()
If gRedrawBatchDepth : End 9 : EndIf
TestPixels(#G_PlotCanvas)
For pass = 0 To 35
  gViewScalePct = 50 + 25 * (pass % 5)
  ApplyTheme(pass % 6)
  DrawProgressCanvas(pass, #True)
  If pass = 11 : before = GetGuiResources_(GetCurrentProcess_(), 0) : EndIf
Next
after = GetGuiResources_(GetCurrentProcess_(), 0)
PrintN(Str(frames) + " frames, GDI " + Str(before) + " to " + Str(after))
If after > before + 6 Or gRedrawBatchDepth : End 10 : EndIf
SetGadgetState(#G_BinomMethod, 2)
HandleConfigurationComboChange(#G_BinomMethod, #PB_EventType_Change)
If FindString(GetGadgetText(#G_CltLimit), "unreachable") Or GetGadgetText(#G_BinomK) <> "32" Or CltHeadLimit(350757, 32) <> 2901 : End 11 : EndIf
If ValidateSettings() <> "" Or configuredLocalBatchSamples <> 10000 : End 12 : EndIf
SetGadgetText(#G_BinomK, "28000")
If ValidateSettings() <> "" Or configuredLocalBatchSamples <> 35 : End 12 : EndIf
SetGadgetText(#G_BinomK, "24")
UpdateDerivedInfo()
If Not FindString(GetGadgetText(#G_CltLimit), "2,658 unreachable") Or CltHeadLimit(350757, 24) <> 2512 : End 13 : EndIf
ResetToDefaults()
If GetGadgetText(#G_BinomK) <> "32" : End 14 : EndIf
Define a.s = "---- Run V1.19 ----"+#LF$+"CPU: Ryzen"+#LF$+"Plan: 1,000 samples | 350,757 cf/sample | threads 24"+#LF$+
             "Output: off"+#LF$+"Graph: selected"+#LF$+"Stats: 1 sigma = 296.12 heads"+#LF$+
             "Mode: BINOMIAL | CLT K=24"+#LF$+"Finished: complete | elapsed 12 ms"+#LF$+
             "Result: max 1,234 heads | 4.17s"+#LF$+"Speed: 900 cf/ms"+#LF$+"Threshold 2,658 or more | one sample example"+#LF$
Define b.s = ReplaceString(ReplaceString(a, "selected", "not selected"), "900 cf/ms", "1,000 cf/ms")
Define result.s = BuildLogAnalysisSummary(a+b)
PrintN(result)
If Not FindString(result, "on 10% lower") Or Not FindString(result, "2,658 unreachable") : End 14 : EndIf
If FindString(BuildLogAnalysisSummary(a+ReplaceString(b,"1,000 samples","2,000 samples")), "on 10%") : End 15 : EndIf
If FindString(BuildLogAnalysisSummary(a+ReplaceString(b,"K=24","K=27")), "on 10%") : End 16 : EndIf
If FindString(BuildLogAnalysisSummary(a+ReplaceString(b,"off"+#LF$+"Graph","file"+#LF$+"Graph")), "on 10%") : End 17 : EndIf
If FindString(BuildLogAnalysisSummary(a+ReplaceString(b,"threads 24","threads 48")), "on 10%") : End 18 : EndIf
If Not FindString(BuildLogAnalysisSummary(ReplaceString(a,"BINOMIAL | CLT K=24","BIT-EXACT | AVX2 RandomData")), "Bit-Exact / Buffered RandomData") : End 19 : EndIf
If Not FindString(BuildLogAnalysisSummary(a+ReplaceString(b,"complete","speed test")), "1 complete") : End 20 : EndIf
SetGadgetText(#G_Log, a+b)
ShowLogAnalysis()
If Not viewer\win Or Not IsGadget(viewer\editor) Or gAnalysisWindow <> viewer\win : End 22 : EndIf
If Not FindString(GetGadgetText(viewer\editor), "2 complete") : End 23 : EndIf
Define reportWindow.i = viewer\win
SetGadgetText(#G_Log, a)
ShowLogAnalysis()
If viewer\win <> reportWindow Or Not FindString(GetGadgetText(viewer\editor), "1 complete") : End 24 : EndIf
PostEvent(#PB_Event_Gadget, #WinMain, #G_Stop, #PB_EventType_LeftClick)
PostEvent(#PB_Event_Gadget, viewer\win, viewer\close, #PB_EventType_LeftClick)
Define eventID.i, gotStop.i, deadline.q = ElapsedMilliseconds() + 2000
While viewer\win And ElapsedMilliseconds() < deadline
  eventID = WaitWindowEvent(50)
  If Not HandleViewerEvent(eventID) And eventID = #PB_Event_Gadget And EventGadget() = #G_Stop
    gotStop = 1
  EndIf
Wend
If Not gotStop Or viewer\win Or gAnalysisWindow Or gAnalysisOldProc : End 25 : EndIf
PrintN("Modeless report refresh, Stop routing and clean close passed")
CloseWindow(#WinMain)
For id = 0 To #G_Count - 1
  If canvasFrame(id) Or canvasProc(id) : End 21 : EndIf
Next
PrintN("PASS")
'''


if __name__ == "__main__":
    with TemporaryDirectory() as tmp:
        out = execute(build(driver(), Path(tmp), "redraw"))
        assert out.endswith("PASS"), out
        print(out.replace("σ", " sigma"))
