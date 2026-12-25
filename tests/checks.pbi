; Appended to a temporary copy by regression.py, never included in a release.
OpenConsole()
Macro Check(test)
  If Not (test)
    PrintN("FAIL on test line " + Str(#PB_Compiler_Line))
    End 1
  EndIf
EndMacro

Check(ParseIntQFromString("1e6", -1) = -1)
Check(ParseIntQFromString("1,234,567", -1) = 1234567)
Check(ParseIntQFromString("123,45", -1) = -1)
Check(ParseIntQFromString("9223372036854775808", -1) = -1)
Check(ParseIntQFromString("9223372036854775807", -1) = #MAX_COUNT)
Check(BlockSamples(576, 10000, 20) = 115200000)
Check(DeviationText(0.5) = "0")
Check(DeviationText(1717.5) = "1,717")
Check(DeviationText(1718.0) = "1,718")
Check(WholePercent(0.49) = "<1%")
; Keep at most four digits after rounding. The full total remains separate.
Check(FormatSD(Sqr(350757 * 0.25)) = "296.12")
Check(FormatSD(6) = "6.00")
Check(FormatNamedNumber(0) = "0")
Check(FormatNamedNumber(999) = "999")
Check(FormatNamedNumber(1000) = "1 thousand")
Check(FormatNamedNumber(999499) = "999 thousand")
Check(FormatNamedNumber(999500) = "1 million")
Check(FormatNamedNumber(999499999999) = "999 billion")
Check(FormatNamedNumber(999500000000) = "1 trillion")
Check(FormatNamedCoinFlips(1683633600000) = "2 trillion coin flips")
Check(FormatNamedCoinFlips(16836336000000) = "17 trillion coin flips")
Check(FormatNamedCoinFlips(168363360000000) = "168 trillion coin flips")
Check(FormatNamedCoinFlipRate(2714847092) = "3 billion coin flips per millisecond")
Check(FormatCompactCfMs(2714847092) = "3B")
Check(FormatCompactCfMs(71202853527) = "71B")
Check(FormatCompactCfMs(-1) = "n/a")
Check(FormatNamedNumber(#MAX_COUNT) = "9 quintillion")
PrintN("Three-digit summaries, unit changes and rates passed")
Check(Abs(SigmaFromWholeHeads("max 1,717 heads | <1% | 6s", 350757) * Sqr(350757 * 0.25) - 1717.5) < 0.000001)
Check(Abs(SigmaFromWholeHeads("max 1,717 heads | <1% | 6s", 350758) * Sqr(350758 * 0.25) - 1717) < 0.000001)
Check(BlockSamples(576, #MAX_COUNT, 20) < 0)
Check(BlockSamples(1, 1, 0) < 0)
Check(BlockSamples(1, 1000000000000, 100000000) < 0)
; Validate the actual byte distances and capacity at the last worker.
Check(@perThreadRngState(1) - @perThreadRngState(0) = 128)
Check(@rngSpare(1) - @rngSpare(0) = 128)
Check(@rngHasSpare(1) - @rngHasSpare(0) = 128)
Check(ArraySize(rngStateSlots()) >= (#POOL_MAX_THREADS - 1) * #RNG_QUAD_STRIDE)
Check(ArraySize(rngSpareSlots()) >= (#POOL_MAX_THREADS - 1) * #RNG_QUAD_STRIDE)
Check(ArraySize(rngFlagSlots()) >= (#POOL_MAX_THREADS - 1) * #RNG_SPACING_BYTES)
Check(ResolveThreadCount(1, 9) = GetCpuCountCached())
Check(ResolveThreadCount(2, 9) = 9)
Check(ResolveThreadCount(3, -1) = 1024)
Check(ResolveThreadCount(0, 9) = ClampQ(GetCpuCountCached() * GetCpuCountCached(), 1, #POOL_MAX_THREADS))
Define nTest.i, t.i, jTest.i, hTest.i, avg.d, mTest.d, engine.i, listTest.s
perThreadRngState(0) = InitThreadRngState(123456789, 0)
listTest = "1,2,3,4,5,6,7,8,9,10,11,19,20,21,59,60,61,100,350757"
For engine = 0 To 2
  For t = 1 To CountString(listTest, ",") + 1
    nTest = Val(StringField(listTest, t, ","))
    Select engine
      Case 0 : Check(InitBinomialHalf_BTPE(nTest))
      Case 1 : InitBinomialHalf_BTRD(nTest)
      Case 2 : Check(InitBinomialHalf_CPython(nTest))
    EndSelect
    avg = 0 : mTest = 0
    For jTest = 1 To 100000
      Select engine
        Case 0 : hTest = BinomialHeads_BTPE_Exact(nTest, 0, Sqr(nTest * 0.25))
        Case 1 : hTest = BinomialHeads_BTRD_Exact(nTest, 0)
        Case 2 : hTest = BinomialHeads_CPython_Exact(nTest, 0)
      EndSelect
      Check(hTest >= 0 And hTest <= nTest)
      avg + hTest
      mTest + (hTest - nTest * 0.5) * (hTest - nTest * 0.5)
    Next
    Check(Abs(avg / 100000.0 - nTest * 0.5) < 6 * Sqr(nTest * 0.25 / 100000.0))
    Check(Abs(mTest / (25000.0 * nTest) - 1.0) < 0.03)
  Next
Next
Check(InitBinomialHalf_CPython(1000))
Check(InitBinomialHalf_BTPE(100))
Check(InitBinomialHalf_CPython(1000))
Check(ArraySize(btpeLogFact()) = 1000)
Check(InitBinomialHalf_BTPE(100))
Check(ArraySize(btpeLogFact()) = 100)
PrintN("Exact samplers and cache switching passed")
ioMutex = CreateMutex()
fileMutex = CreateMutex()
configuredSamplerMode = #MODE_BUFFERED
configuredWorkBlocksPerThread = 1
configuredLocalBatchSamples = 11
configuredInstancesPerWorkBlock = @count@
configuredOutputBufferSizeBytes = 1048576
runLiveGraphEnabled = 1
isFileOutputEnabled = 1
IsAVXSupported()
If detectedSupportsAVX
  Check(Kernel_AVX_PSHUFB_Popcnt(0,-1,0) = 0)
EndIf
If detectedSupportsAVX2
  Check(Kernel_AVX2_PSHUFB_Popcnt(0,-1,0) = 0)
EndIf
listTest = "@lengths@"
For engine = 0 To 4
  configuredKernelPolicy = engine
  SetKernelModeFromForce()
  If activeKernelSupportLevel <> engine : Continue : EndIf
  fixture = ReadFile(#PB_Any, "bits.bin")
  Check(fixture <> 0)
  For t = 1 To CountString(listTest, ",") + 1
    configuredFlipsPerSample = Val(StringField(listTest, t, ","))
    outputFilePath = "kernel_" + Str(engine) + "_" + Str(configuredFlipsPerSample) + ".cfdata"
    Check(OpenRunOutput(outputFilePath, 0))
    CoinFlipSimulation64_RunOnce(0)
    Check(CommitRunOutput(@count@))
  Next
  CloseFile(fixture)
  fixture = 0
Next

activeKernelSupportLevel = 0
configuredInstancesPerWorkBlock = 10
configuredFlipsPerSample = 100
configuredLocalBatchSamples = 4
interrupt = 1
For t = 0 To 3
  runLiveGraphEnabled = t & 1
  isFileOutputEnabled = (t >> 1)
  stopRequested = 0
  totalSamplesWritten = 0
  maxDeviationAbsoluteOverall = 0
  ResetDeviationStats()
  outputFilePath = "stopped.data"
  If isFileOutputEnabled
    Check(OpenRunOutput(outputFilePath, 1))
  EndIf
  CoinFlipSimulation64_RunOnce(0)
  Check(totalSamplesWritten = 7 And maxDeviationAbsoluteOverall = 50)
  If runLiveGraphEnabled
    Check(deviationStatsMaxValue = 50 And deviationStatsCount = 7)
  EndIf
  If isFileOutputEnabled
    Check(CommitRunOutput(7))
  EndIf
Next
interrupt = 0
stopRequested = 0
configuredInstancesPerWorkBlock = 1
configuredFlipsPerSample = 350757
For t = 0 To 1
  ResetDeviationStats()
  outputFilePath = "high.data"
  If t : outputFilePath = "wide.cfdata" : EndIf
  Check(OpenRunOutput(outputFilePath, 0))
  CoinFlipSimulation64_RunOnce(0)
  Check(CommitRunOutput(1))
  Check(maxDeviationAbsoluteOverall = 175378.5 And deviationStatsMaxValue = 175378.5)
Next
Check(ReadDeviationFile("wide.cfdata") = "")
Check(deviationStatsMaxValue = 175378.5)
Check(ReadDeviationFile("legacy.data") = "")
Check(deviationStatsMaxValue = 65535 And deviationStatsCount = 5)
Check(ReadDeviationFile("bad.data") <> "")
Check(ReadDeviationFile("bad.cfdata") <> "")
Check(ReadDeviationFile("parity.cfdata") <> "")
Check(ReadDeviationFile("range.cfdata") <> "")
Check(ReadDeviationFile("negative.cfdata") <> "")
Check(ReadDeviationFile("short.cfdata") <> "")
Check(deviationStatsMaxValue = 65535 And deviationStatsCount = 5)
configuredPlotThreshold = 9
UpdateDistributionPlot()
Check(deviationStatsCountAtOrAboveThreshold = 4)
configuredPlotThreshold = 65535
UpdateDistributionPlot()
Check(deviationStatsCountAtOrAboveThreshold = 1)
outputFilePath = "preserve.data"
Check(OpenRunOutput(outputFilePath, 1))
Check(CommitRunOutput(10) = 0)
; Simulate a second file appearing between authorization and the final rename.
Check(OpenRunOutput(outputFilePath, 0))
Define testWord.u = 12
StoreBatch(@testWord, 1)
Check(CommitRunOutput(1) = 0)
Check(FileSize(outputTempPath) = 2)
PrintN("Partial blocks, saved files and thresholds passed")
Define logTest.s = "---- Run V1.12 ----"+#LF$+"Mode: BINOMIAL | BTPE exact"+#LF$+"Finished: stopped early | elapsed 1s"+#LF$+"Result: max 1 heads | 0.01% | 0.01s"+#LF$+"Speed: 1,234 cf/ms"
Check(FindString(BuildLogAnalysisSummary(logTest), "No complete runs") > 0)
Check(FindString(BuildLogAnalysisSummary(ReplaceString(logTest,"stopped early","failed")), "No complete runs") > 0)
Check(FindString(BuildLogAnalysisSummary(ReplaceString(logTest,"stopped early","complete")), "1 complete") > 0)

Check(CountText(59507268263759547) = "59,507,268,263,759,547")
Check(CountText(#MAX_COUNT) = "9,223,372,036,854,775,807")
Check(CountText(0) = "0")
InitDpiScale()
BuildGUI()
Check(IsMenu(#MENU_RUN) And IsMenu(#MENU_VIEW) And IsMenu(#MENU_HELP))
Check(GetMenuItemState(#MENU_VIEW, #Menu_ViewFit) = 1)
Check(FindString(GetMenuItemText(#MENU_HELP, #Menu_HelpPaper), "350,757") > 0)
Check(GetGadgetState(#G_LiveGraph) = 1 And liveGraphEnabled = 1)
Check(GetProp_(GadgetID(#G_LiveGraph), #CHECK_PROC_KEY) <> 0)
Check(GetProp_(GadgetID(#G_SaveToFile), #CHECK_PROC_KEY) <> 0)
Check(GetProp_(GadgetID(#G_AppendFiles), #CHECK_PROC_KEY) <> 0)

; Test the real controls and canvas bounds at every View setting.
Macro InsidePanel(child, panel)
  Check(GadgetX(child) > GadgetX(panel) And GadgetY(child) > GadgetY(panel))
  Check(GadgetX(child) + GadgetWidth(child) < GadgetX(panel) + GadgetWidth(panel))
  Check(GadgetY(child) + GadgetHeight(child) < GadgetY(panel) + GadgetHeight(panel))
EndMacro
Define initialScale.i = gViewScalePct, testScale.i
For testScale = 50 To 150 Step 25
  gViewScalePct = testScale
  EnsureUiFontsForScale()
  ApplyLayout()
  Check(GadgetY(#G_MainScroll) = GadgetHeight(#G_TitleBar))
  Check(GadgetY(#G_MenuRun) = GadgetHeight(#G_Minimize))
  Check(GadgetX(#G_MenuView) >= GadgetX(#G_MenuRun) + GadgetWidth(#G_MenuRun))
  Check(GadgetX(#G_MenuHelp) >= GadgetX(#G_MenuView) + GadgetWidth(#G_MenuView))
  InsidePanel(#G_LblSettings, #G_PanelWork)
  InsidePanel(#G_LocalBatch, #G_PanelWork)
  InsidePanel(#G_ForceKernel, #G_PanelSampler)
  InsidePanel(#G_Derived, #G_PanelWorkers)
  InsidePanel(#G_BufferMiB, #G_PanelFile)
  InsidePanel(#G_OutputInfo, #G_PanelFile)
  InsidePanel(#G_Log, #G_PanelRun)
  InsidePanel(#G_PlotInfo, #G_PanelPlot)
  InsidePanel(#G_PlotCanvas, #G_PanelPlot)
  Check(GadgetX(#G_PanelWork) + GadgetWidth(#G_PanelWork) <= GadgetX(#G_PanelSampler))
  Check(GadgetX(#G_PanelFile) + GadgetWidth(#G_PanelFile) <= GadgetX(#G_PanelRun))
  Check(GadgetY(#G_PanelWork) + GadgetHeight(#G_PanelWork) <= GadgetY(#G_PanelWorkers))
  Check(GadgetY(#G_PanelRun) + GadgetHeight(#G_PanelRun) <= GadgetY(#G_PanelPlot))
Next
gViewScalePct = initialScale
EnsureUiFontsForScale()
ApplyLayout()
PrintN("Panel placement passed at all five view scales")
Define checkAvg.d, checkLive.d
ResetLiveRates()
ReadLiveRates(12, 350757, 100, @checkAvg, @checkLive)
Check(checkAvg = -1 And checkLive = -1)
ReadLiveRates(115200000, 350757, 500, @checkAvg, @checkLive)
Check(checkAvg = 80814412800 And checkLive = checkAvg)
ReadLiveRates(126720000, 350757, 600, @checkAvg, @checkLive)
Check(checkAvg = 74079878400 And Abs(checkLive - 72732971520) < 0.001)
ReadLiveRates(126720000, 350757, 600, @checkAvg, @checkLive)
Check(Abs(checkLive - 72732971520) < 0.001)
ResetLiveRates()
ReadLiveRates(11520000000, 350757, 49734.6076, @checkAvg, @checkLive)
Check(FormatCfMs(checkAvg) = "81,245,652,373 cf/ms")
Check(FormatCfMs(RateCfMs(480000000,350757,55578.8958)) = "3,029,267,811 cf/ms")
SetPlotStatusLine("Running", 59, 20, 79550041313, 77406943836, 1974.5, 0.5629, 6.67, #True)
Check(FindString(lastPlotStatusText, "6.67σ") > 0)
Check(FindString(lastPlotStatusText, "79,550,041,313 cf/ms") > 0)
Check(FindString(lastPlotStatusText, "77,406,943,836 cf/ms") > 0)
PrintN("Full header rates, start delay, moving average, repeated tick and reset passed")
Check(IsWindowEnabled_(GadgetID(#G_BufferMiB)) = 0)
SetGadgetState(#G_SaveToFile, 1)
ApplySaveUIRules()
Check(IsWindowEnabled_(GadgetID(#G_BufferMiB)) <> 0)
Define initialOutputPath.s = GetGadgetText(#G_OutputPath)
Define samplePlan.q = workerThreadCount * #INSTANCES_TO_SIMULATE * #SIMULATION_RUNS
SetGadgetText(#G_OutputPath, "preview.cfdata")
UpdateDerivedInfo()
Check(FindString(uiOutputCanvas\text, "Exact (.cfdata)") > 0)
Check(FindString(uiOutputCanvas\text, DisplayFileSize(samplePlan * 4 + 16)) > 0)
SetGadgetText(#G_OutputPath, "preview.data")
UpdateDerivedInfo()
Check(FindString(uiOutputCanvas\text, "Legacy (.data)") > 0)
Check(FindString(uiOutputCanvas\text, DisplayFileSize(samplePlan * 2)) > 0)
SetGadgetText(#G_OutputPath, initialOutputPath)
SetGadgetState(#G_SaveToFile, 0)
ApplySaveUIRules()
UpdateDerivedInfo()
Check(FindString(uiOutputCanvas\text, "File size" + #TAB$ + "Off") > 0)
PrintN("File output summary passed for exact, legacy and disabled output")
Check(GetGadgetState(#G_ThreadPolicy) = #THREAD_POLICY_AUTO)
Check(CountGadgetItems(#G_ThreadPolicy) = 5)
Procedure SelectEngineForTest(engine.i)
  SetGadgetState(#G_SamplerMode, Bool(engine = #MODE_BINOMIAL))
  HandleConfigurationComboChange(#G_SamplerMode, #PB_EventType_Change)
  If engine <> #MODE_BINOMIAL
    SetGadgetState(#G_BinomMethod, Bool(engine = #MODE_BUFFERED))
    HandleConfigurationComboChange(#G_BinomMethod, #PB_EventType_Change)
  EndIf
EndProcedure

Check(CountGadgetItems(#G_SamplerMode) = 2)
Check(GetGadgetItemText(#G_SamplerMode, 0) = "Bit-Exact" And GetGadgetItemText(#G_SamplerMode, 1) = "Binomial")
Check(CountGadgetItems(#G_BinomMethod) = 4)
SetGadgetState(#G_BinomMethod, 2)
HandleConfigurationComboChange(#G_BinomMethod, #PB_EventType_Change)
Check(IsWindowEnabled_(GadgetID(#G_BinomK)) And Not IsWindowEnabled_(GadgetID(#G_ForceKernel)))
SelectEngineForTest(#MODE_BUFFERED)
Check(CountGadgetItems(#G_BinomMethod) = 2 And IsWindowEnabled_(GadgetID(#G_BinomMethod)))
Check(Not IsWindowEnabled_(GadgetID(#G_BinomK)) And IsWindowEnabled_(GadgetID(#G_ForceKernel)))
Check(SelectedSampler() = #MODE_BUFFERED)
SelectEngineForTest(#MODE_BINOMIAL)
Check(GetGadgetState(#G_BinomMethod) = 2 And IsWindowEnabled_(GadgetID(#G_BinomK)))
SetGadgetState(#G_SamplerMode, #MODE_BIT)
HandleConfigurationComboChange(#G_SamplerMode, #PB_EventType_Change)
Check(SelectedSampler() = #MODE_BUFFERED)
ResetToDefaults()
Check(GetGadgetState(#G_BinomMethod) = 0 And SelectedSampler() = #MODE_BINOMIAL)
PrintN("Two sampler families, method memory, K and kernel controls passed")
Define squaredTest.q = ClampQ(GetCpuCountCached() * GetCpuCountCached(), 1, #POOL_MAX_THREADS)
Check(ValidateSettings() = "" And workerThreadCount = squaredTest)
For engine = 0 To 2
  SelectEngineForTest(engine)
  Check(GetGadgetState(#G_LiveGraph) = 1)
  Check(liveGraphEnabled = GetGadgetState(#G_LiveGraph))
  Define wantedWorkers.q = GetCpuCountCached()
  If engine = #MODE_BINOMIAL : wantedWorkers = squaredTest : EndIf
  If engine = #MODE_BUFFERED : wantedWorkers = ClampQ(GetCpuCountCached() * 10, 1, #POOL_MAX_THREADS) : EndIf
  Check(workerThreadCount = wantedWorkers)
  Check(GetGadgetText(#G_CustomThreads) = Str(wantedWorkers))
  Check(ValidateSettings() = "" And workerThreadCount = wantedWorkers)
Next
SelectEngineForTest(#MODE_BIT)
; Every explicit policy must survive a trip through all three worker defaults.
Define manualPolicy.i, manualCount.q
For manualPolicy = 0 To 3
  SetGadgetState(#G_ThreadPolicy, manualPolicy)
  SetGadgetText(#G_CustomThreads, "9")
  ApplyThreadUIRules()
  manualCount = ResolveThreadCount(manualPolicy, 9)
  For engine = 0 To 2
    SelectEngineForTest(engine)
    Check(GetGadgetState(#G_ThreadPolicy) = manualPolicy)
    Check(GetGadgetText(#G_CustomThreads) = Str(manualCount))
    Check(ValidateSettings() = "" And workerThreadCount = manualCount)
  Next
Next
SetGadgetState(#G_ThreadPolicy, #THREAD_POLICY_AUTO)
ApplyThreadUIRules()
Check(workerThreadCount = ClampQ(GetCpuCountCached() * 10, 1, #POOL_MAX_THREADS))
PrintN("Automatic and manual worker policies passed across all samplers")
SetGadgetState(#G_LiveGraph, 1)
ApplyPlotUIRules()
SelectEngineForTest(#MODE_BIT)
Check(liveGraphEnabled = 1)
SetGadgetState(#G_LiveGraph, 0)
ApplyPlotUIRules()
SelectEngineForTest(#MODE_BINOMIAL)
Check(liveGraphEnabled = 1)
SelectEngineForTest(#MODE_BUFFERED)
Check(liveGraphEnabled = 0)
selectedRunSeed = 617
ResetToDefaults()
Check(liveGraphEnabled = 1 And bitGraphChoice = 1 And binomialGraphChoice = 1)
Check(selectedRunSeed = -1 And GetGadgetState(#G_ThreadPolicy) = #THREAD_POLICY_AUTO)
Check(ValidateSettings() = "" And workerThreadCount = squaredTest)
Check(FindString(GetGadgetItemText(#G_ThreadPolicy, 3), "1,024") > 0)
SetGadgetState(#G_ThreadPolicy, 3)
ApplyThreadUIRules()
UpdateDerivedInfo()
Check(workerThreadCount = 1024)
Check(GetGadgetText(#G_CustomThreads) = "1024")
Check(IsWindowEnabled_(GadgetID(#G_CustomThreads)) = 0)
Check(ValidateSettings() = "" And workerThreadCount = 1024)
SetGadgetState(#G_ThreadPolicy, 2)
ApplyThreadUIRules()
Check(IsWindowEnabled_(GadgetID(#G_CustomThreads)) <> 0)
PrintN("128-byte RNG spacing, automatic workers, sampler changes, reset, 1024 preset and custom input passed")
SetGadgetText(#G_CustomThreads, "2")
SetGadgetText(#G_Runs, "3")
SetGadgetText(#G_Instances, "50001")
SetGadgetText(#G_BufferMiB, "1")
SetGadgetText(#G_Flips, "350757")
SetGadgetText(#G_LocalBatch, "10000")
SetGadgetState(#G_SaveToFile, 1)
SetGadgetState(#G_LiveGraph, 1)
SetGadgetText(#G_PlotThreshold, "300")
For t = 0 To 1
  Define nameTest.s = "test"+Str(t)+".cfdata"
  SetGadgetText(#G_OutputPath, GetCurrentDirectory()+nameTest)
  SetGadgetState(#G_BinomMethod, t*3)
  StartSimulation()
  Check(simulationIsRunning)
  Check(IsWindowEnabled_(GadgetID(#G_ThreadPolicy)) = 0)
  Check(IsWindowEnabled_(GadgetID(#G_BinomMethod)) = 0)
  Check(IsWindowEnabled_(GadgetID(#G_OutputPath)) = 0)
  While workerThreadsFinished < workerThreadsTotal : Delay(1) : Wend
  FinalizeSimulation()
  Check(fatalErrorFlag = 0 And totalSamplesWritten = totalSamplesPlanned)
  Check(deviationStatsCount = totalSamplesWritten And progressPercent = 100)
  Check(IsWindowEnabled_(GadgetID(#G_ThreadPolicy)) <> 0)
  PrintN("RUN "+nameTest+" "+StrD(deviationStatsMean,10)+" "+StrD(deviationStatsM2/deviationStatsCount,10)+" "+StrD(maxDeviationAbsoluteOverall,1)+" "+Str(deviationStatsCountAtOrAboveThreshold))
Next
Define currentText.s = GetGadgetText(#G_Log)
Check(FindString(currentText, "1 sigma = 296.12") > 0)
Check(CountString(currentText, "Absolute deviation: mean ") = 2)
Check(CountString(currentText, " samples/s") = 2)
Check(CountString(currentText, "Fair coin | ") = 2)
Check(CountString(currentText, "Maximum percentile") = 2)
Check(CountString(currentText, "Threshold 300 or more") = 2)
Check(CountString(currentText, "Average wait for a threshold hit") = 2)
Check(FindString(currentText, "SD 178.51") > 0)
Check(CountString(currentText, "90% range") = 2)
Check(CountString(currentText, "cf/ms equivalent") = 2)
Check(CountString(currentText, "at or above 300 heads: ") = 2)
Check(CountString(currentText, "σ") >= 2)
Check(FindString(currentText, "SD " + FormatSD(Sqr(deviationStatsM2 / deviationStatsCount))) > 0)
Check(FindString(BuildLogAnalysisSummary(currentText), FormatSD(maxDeviationAbsoluteOverall / sigmaHeads) + "σ") > 0)
Check(FindString(lastPlotStatusText, FormatCfMs(RateCfMs(totalSamplesWritten, configuredFlipsPerSample, WorkerElapsedMs(runEndTicks)))) > 0)
Check(FindString(BuildLogAnalysisSummary(currentText), "2 complete") > 0)
PrintN("Two-decimal SD, whole-head display and old and new run-log analysis passed")
ShutdownWorkerPool()
CloseWindow(#WinMain)
PrintN("PASS")
End
