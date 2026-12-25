"""Exercise the real planner, worker pool and independent clock in a hidden build."""
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import CURRENT, build, execute, hidden


def driver():
    source = hidden(CURRENT.read_text(encoding="utf-8-sig")).split("\nInitDpiScale()\n")[0]
    return source + r'''
Procedure Verify(ok.i, stage.s)
  If Not ok
    PrintN("FAILED " + stage)
    End 1
  EndIf
EndProcedure

Procedure RunToEnd(cancelAfter.i = 0)
  Protected started.q = ElapsedMilliseconds()
  Protected problem.s = ValidateSettings()
  Verify(Bool(problem = ""), problem)
  StartSimulation()
  Verify(simulationIsRunning, "start")
  Verify(Bool(IsWindowEnabled_(GadgetID(#G_PlanMode)) = 0), "controls locked")
  If cancelAfter : Delay(cancelAfter) : StopSimulation() : EndIf
  ; Deliberately leave the UI message queue unserviced during the test.
  While workerThreadsFinished < workerThreadsTotal
    Verify(Bool(ElapsedMilliseconds() - started < 7000), "worker timeout")
    Delay(1)
  Wend
  FinalizeSimulation()
  Verify(Bool(Not fatalErrorFlag And Not stopClockThread), "shutdown")
  Verify(Bool(totalSamplesWritten > 0 And totalSamplesWritten = deviationStatsCount), "complete histogram")
  Verify(Bool(IsWindowEnabled_(GadgetID(#G_PlanMode)) <> 0), "controls restored")
  PrintN("Plan " + Str(runPlan) + " took " + StrD(WorkerElapsedMs(runEndTicks), 2) + " ms for " + Str(totalSamplesWritten) + " samples")
EndProcedure

OpenConsole()
InitDpiScale()
BuildGUI()
If ProgramParameter(0) = "measure"
  Define testMode.i = Val(ProgramParameter(1))
  SetGadgetState(#G_SamplerMode, Bool(testMode = #MODE_BINOMIAL))
  HandleConfigurationComboChange(#G_SamplerMode, #PB_EventType_Change)
  If testMode <> #MODE_BINOMIAL
    SetGadgetState(#G_BinomMethod, Bool(testMode = #MODE_BUFFERED))
    HandleConfigurationComboChange(#G_BinomMethod, #PB_EventType_Change)
  EndIf
  SetGadgetState(#G_PlanMode, #PlanDuration)
  SetGadgetState(#G_Unit, 0)
  SetGadgetText(#G_Duration, "4")
  RefreshPlanControls()
  measureRequested = 1
  RunToEnd()
  measureRequested = 0
  UpdateDerivedInfo()
  Verify(Bool(timerFinished And WorkerElapsedMs(runEndTicks) >= 2000 And WorkerElapsedMs(runEndTicks) < 2500), "default worker calibration time")
  Verify(Bool(ValidateSettings() = "" And runForecast > 0), "matching forecast")
  RunToEnd()
  Verify(Bool(timerFinished And WorkerElapsedMs(runEndTicks) >= 4000 And WorkerElapsedMs(runEndTicks) < 4500), "duration time")
  PrintN("Workers " + Str(workerThreadCount) + " forecast " + Str(runForecast) + " actual " + Str(totalSamplesWritten))
  ShutdownWorkerPool()
  CloseWindow(#WinMain)
  End
EndIf
Define rest.q, huge.s = "4,040,720,640,000,000,000,000", n.q = 350757
Verify(Bool(FlipText(11520000000000000, n) = huge), "large product")
Verify(Bool(WholeSamples(huge, n, @rest) = 11520000000000000 And rest = 0), "large division")
Verify(Bool(WholeSamples(FlipText(#MAX_COUNT - 1, #MAX_FLIPS), #MAX_FLIPS, @rest) = #MAX_COUNT - 1), "maximum")
Verify(Bool(WholeSamples("9223372036854775808", 1, @rest) < 0), "overflow")
Verify(Bool(WholeSamples("35,07", n, @rest) < 0 And WholeSamples("-1", n, @rest) < 0), "bad inputs")
Verify(Bool(FormatDuration(366 * 86400) = "8784h:00m:00s"), "long duration")
Define jan.q = ConvertDate(Date(2028,1,31,12,0,0), #PB_Date_UTC)
Define feb.q = ConvertDate(Date(2028,2,29,12,0,0), #PB_Date_UTC)
Define nextFeb.q = ConvertDate(Date(2029,2,28,12,0,0), #PB_Date_UTC)
Verify(Bool(DurationSeconds(1, 4, jan) = feb - jan), "January month end")
Verify(Bool(DurationSeconds(1, 5, feb) = nextFeb - feb), "leap day")
Verify(Bool(DurationSeconds(4, 1, jan) = 240 And DurationSeconds(2, 2, jan) = 7200 And DurationSeconds(3, 3, jan) = 259200), "time units")
Verify(Bool(DurationSeconds(0, 2, jan) = 0 And DurationSeconds(101, 5, jan) = 0), "invalid duration")
SetGadgetState(#G_ThreadPolicy, 2)
SetGadgetText(#G_CustomThreads, "4")
SetGadgetState(#G_LiveGraph, 1)
SetGadgetState(#G_SaveToFile, 0)
SetGadgetState(#G_SamplerMode, #MODE_BIT)
SetGadgetText(#G_Flips, Str(n))
SetGadgetText(#G_Flips, "0")
Verify(Bool(ValidateSettings() <> ""), "invalid flips")
SetGadgetText(#G_Flips, Str(n))
selectedRunSeed = 55
UpdateDerivedInfo()
Verify(Bool(SelectedPlan() = #PlanTotal And autoGoal), "initial target")
Verify(Bool(GetGadgetText(#G_PlanToggle) = "Basic"), "planner offers Basic")
SetGadgetText(#G_FlipGoal, "350758")
UpdateDerivedInfo()
Verify(Bool(Not autoGoal And ValidateSettings() = "" And totalSamplesPlanned = 1), "round down")
RunToEnd()
Verify(Bool(totalSamplesWritten = 1), "fewer samples than workers")
StepPlan(1)
Verify(Bool(GetGadgetText(#G_FlipGoal) = "3,507,570"), "multiply")
StepPlan(-1)
Verify(Bool(GetGadgetText(#G_FlipGoal) = "350,757"), "divide")
SetGadgetText(#G_FlipGoal, FlipText(40013, n))
SetGadgetState(#G_SaveToFile, 1)
SetGadgetText(#G_OutputPath, GetCurrentDirectory() + "partial.cfdata")
SetGadgetText(#G_BufferMiB, "1")
RunToEnd()
Verify(Bool(totalSamplesWritten = 40013 And FileSize("partial.cfdata") = 16 + 40013 * 4), "uneven last block")
SetGadgetText(#G_CustomThreads, "3")
Verify(Bool(ValidateSettings() = "" And totalSamplesPlanned = 40013), "fixed worker change")
SetGadgetState(#G_SaveToFile, 0)
advancedPlan = #True
RefreshPlanControls()
Verify(Bool(SelectedPlan() = #PlanBlocks And GetGadgetText(#G_PlanToggle) = "Advanced"), "block fields offer Advanced")
SetGadgetText(#G_Runs, "5")
RunToEnd()
Verify(Bool(totalSamplesWritten = 150000), "basic block count")
advancedPlan = #False
SetGadgetState(#G_PlanMode, #PlanDuration)
SetGadgetState(#G_Unit, 0)
SetGadgetText(#G_Duration, "1")
RefreshPlanControls()
UpdateDerivedInfo()
Verify(Bool(GetGadgetText(#G_PlanToggle) = "Basic"), "duration offers Basic")
StepPlan(1)
Verify(Bool(PlanSeconds(#PlanDuration) = 2), "duration plus")
StepPlan(-1)
SetGadgetState(#G_SaveToFile, 1)
SetGadgetText(#G_OutputPath, GetCurrentDirectory() + "test-speed.cfdata")
measureRequested = 1
RunToEnd()
measureRequested = 0
Verify(Bool(FileSize("test-speed.cfdata") = -1 And GetGadgetState(#G_SaveToFile) = 1), "no test output")
Verify(Bool(timerFinished And WorkerElapsedMs(runEndTicks) >= 2000 And WorkerElapsedMs(runEndTicks) < 2600), "speed test time")
Verify(Bool(MeasuredSpeed(3, n, 0) > 0 And MeasuredSpeed(4, n, 0) = 0), "rate after test")
SetGadgetState(#G_SaveToFile, 0)
SetGadgetState(#G_SamplerMode, #MODE_BINOMIAL)
Verify(Bool(MeasuredSpeed(3, n, 0) = 0), "sampler-specific estimate")
SetGadgetState(#G_SamplerMode, #MODE_BIT)
UpdateDerivedInfo()
Verify(Bool(ValidateSettings() = "" And runForecast > 0), "duration estimate")
; An intentionally low forecast must never terminate the run.
sessionSpeed(runSpeedKey) = 1
RunToEnd()
Verify(Bool(runForecast = 1 And totalSamplesWritten > 1 And timerFinished And progressPercent = 100), "clock owns stop")
Verify(Bool(WorkerElapsedMs(runEndTicks) >= 1000 And WorkerElapsedMs(runEndTicks) < 1600), "one second")
SetGadgetState(#G_SaveToFile, 1)
SetGadgetText(#G_OutputPath, GetCurrentDirectory() + "timed.cfdata")
RunToEnd()
Verify(Bool(timerFinished And FileSize("timed.cfdata") = 16 + totalSamplesWritten * 4), "timed file")
SetGadgetState(#G_SaveToFile, 0)
SetGadgetState(#G_Unit, 5)
UpdateDerivedInfo()
Verify(Bool(ValidateSettings() = "" And runForecast > 0 And runDuration > 30000000), "year estimate")
SetGadgetState(#G_SaveToFile, 1)
Verify(Bool(ValidateSettings() <> ""), "insufficient disk space")
SetGadgetState(#G_SaveToFile, 0)
RunToEnd(100)
Verify(Bool(Not timerFinished And progressPercent < 100), "manual stop")
SetGadgetState(#G_PlanMode, #PlanUntil)
RefreshPlanControls()
SetGadgetState(#G_StopDay, Date() - 86400)
Verify(Bool(ValidateSettings() <> ""), "past date")
Define localStop.q = Date() + 3
SetGadgetState(#G_StopDay, localStop)
SetGadgetState(#G_StopTime, localStop)
Verify(Bool(StopDateUTC() = ConvertDate(localStop, #PB_Date_UTC)), "local date and time")
RunToEnd()
Verify(Bool(DateUTC() >= runUntilUTC And DateUTC() - runUntilUTC <= 1 And timerFinished And progressPercent = 100), "stop at date")
Verify(Bool(FindString(BuildLogAnalysisSummary(GetGadgetText(#G_Log)), "6 complete")), "exclude test and stopped run")
ResetToDefaults()
Verify(Bool(SelectedPlan() = #PlanTotal And GetGadgetText(#G_PlanToggle) = "Basic"), "reset opens planner")
ShutdownWorkerPool()
CloseWindow(#WinMain)
PrintN("Planner checks passed")
'''


if __name__ == "__main__":
    with TemporaryDirectory() as work:
        exe = build(driver(), Path(work), "planner")
        print(execute(exe, timeout=40), flush=True)
        for mode in (0, 1):
            print(execute(exe, "measure", mode, timeout=20), flush=True)
