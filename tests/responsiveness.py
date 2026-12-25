"""Time posted window messages and the Stop event with live workers and graph."""
from pathlib import Path
import statistics
from tempfile import TemporaryDirectory

from benchmark import CURRENT, ROOT, build, execute, hidden, replace_once


def driver(path):
    src = hidden(path.read_text(encoding="utf-8-sig"))
    src = replace_once(src, "Procedure.i MainWinCB(", """
Global Dim delayMS.q(150)
Global arrived.i, stopPosted.q, stopSeen.q, monitorThread.i, ticksSeen.i
Procedure.i MainWinCB(""")
    src = replace_once(src, "  Static maximizePressed.i", """
  Static maximizePressed.i
  If uMsg = #WM_APP + 811
    delayMS(wParam) = ElapsedMilliseconds() - lParam
    arrived + 1
    ProcedureReturn 0
  EndIf""")
    src = replace_once(src, "Procedure StopSimulation()", """
Procedure StopSimulation()
  stopSeen = ElapsedMilliseconds()""")
    src = replace_once(src, "      currentSamples = totalSamplesWritten", """
      ticksSeen + 1
      currentSamples = totalSamplesWritten""")
    if "Procedure CloseTextViewer()" in src:
        src = replace_once(src, r"  HideWindow(viewer\win, #False)", "")
        src = replace_once(src, r"  SetActiveWindow(viewer\win)", "")
    return src.split("\nInitDpiScale()\n")[0] + r'''
Procedure Ping(hwnd.i)
  Protected i.i
  SetThreadPriority_(GetCurrentThread_(), #THREAD_PRIORITY_ABOVE_NORMAL)
  For i = 1 To 120
    Delay(25)
    PostMessage_(hwnd, #WM_APP + 811, i, ElapsedMilliseconds())
  Next
  stopPosted = ElapsedMilliseconds()
  PostEvent(#PB_Event_Gadget, #WinMain, #G_Stop, #PB_EventType_LeftClick)
EndProcedure
OpenConsole()
InitDpiScale()
BuildGUI()
SetGadgetText(#G_Runs, "2000")
Define testMethod.i
Select ProgramParameter(0)
  Case "Bit", "Buffered"
    SetGadgetState(#G_SamplerMode, 0)
    HandleConfigurationComboChange(#G_SamplerMode, #PB_EventType_Change)
    testMethod = Bool(ProgramParameter(0) = "Buffered")
  Case "BTPE-ASM" : testMethod = 4
  Case "BTRD" : testMethod = 1
  Case "CLT"
    testMethod = 2
    SetGadgetText(#G_BinomK, "32")
  Case "CPython" : testMethod = 3
EndSelect
CompilerIf Defined(SelectedSampler, #PB_Procedure)
  SetGadgetState(#G_BinomMethod, testMethod)
  HandleConfigurationComboChange(#G_BinomMethod, #PB_EventType_Change)
CompilerEndIf
selectedRunSeed = 123456789
SetGadgetState(#G_LiveGraph, 1)
ApplyPlotUIRules()
CompilerIf Defined(CloseTextViewer, #PB_Procedure)
  If ProgramParameter(0) = "CLT" : ShowLogAnalysis() : EndIf
CompilerEndIf
StartSimulation()
If Not simulationIsRunning : End 2 : EndIf
CompilerIf Defined(SelectedSampler, #PB_Procedure)
  If configuredSamplerMode <> SelectedSampler() : End 6 : EndIf
  If configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod <> testMethod : End 7 : EndIf
  If ProgramParameter(0) = "CLT" And configuredBinomialCltK <> 32 : End 8 : EndIf
CompilerEndIf
monitorThread = CreateThread(@Ping(), WindowID(#WinMain))
''' + "\nDefine ev.i\n" + src.split("\nDefine ev.i\n")[1].split("\nForEver\n\nShutdownWorkerPool()")[0] + r'''
  If simulationIsRunning = 0 : Break : EndIf
ForEver
WaitThread(monitorThread)
If arrived <> 120 Or stopSeen = 0 Or totalSamplesWritten <> deviationStatsCount : End 4 : EndIf
PrintN(Str(workerThreadCount) + " " + Str(ticksSeen) + " " + Str(stopSeen-stopPosted) + " " + Str(ElapsedMilliseconds()-stopPosted) + " " + Str(Int(totalSamplesWritten*1000.0/WorkerElapsedMs(runEndTicks))))
For ev = 1 To arrived
  PrintN(Str(delayMS(ev)))
Next
ShutdownWorkerPool()
CompilerIf Defined(CloseTextViewer, #PB_Procedure)
  If uiPriorityRaised : End 5 : EndIf
  CloseTextViewer()
CompilerEndIf
CloseWindow(#WinMain)
'''


def main():
    import sys
    with TemporaryDirectory() as folder:
        paths = [Path(sys.argv[sys.argv.index("--source") + 1]) if "--source" in sys.argv else CURRENT]
        if "--compare" in sys.argv:
            paths.insert(0, ROOT / "Coinflip_V1.23.pb")
        for path in paths:
            exe = build(driver(path), Path(folder), path.stem)
            methods = ["BTPE-ASM", "BTPE", "BTRD", "CPython", "CLT", "Bit", "Buffered"]
            for mode in (["BTPE", "Bit"] if path.name == "Coinflip_V1.23.pb" else methods):
                data = execute(exe, mode, timeout=40).split()
                workers, ticks, stop, finish, speed = map(int, data[:5])
                delays = sorted(map(int, data[5:]))
                assert len(delays) == 120 and speed > 0
                print(path.stem, mode, workers, "updates", ticks, "median/p95/max ms",
                      statistics.median(delays), delays[113], delays[-1], "stop/finished ms",
                      stop, finish, "samples/s", speed, flush=True)


if __name__ == "__main__":
    main()
