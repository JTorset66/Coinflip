; =============================================================================
; Coinflip  |  Coin-Flip Deviation Simulator  |  Windows x64, PureBasic 6.50
; Author    |  John Torset
; License   |  MIT (see LICENSE)
; =============================================================================
; Build with the thread-safe runtime and optimizer. The inline assembly targets
; Windows x64. SetKernelModeFromForce checks CPU and OS support before dispatch.
;
; Reading guide
;   StartSimulation                 validate the plan, seed streams, release pool
;   CoinFlipWorkerLoop              assign a logical index at the start barrier
;   CoinFlipSimulation64_RunOnce    sample, collect locally, publish, stop safely
;   FinalizeSimulation              finish output and report the measured interval
;   BuildGUI / ResetToDefaults      construct controls and restore automatic mode
;
; Statistical contract
;   Bit-Exact generates one bit per flip. The default stream fuses generation
;   and counting. Buffered RandomData is the alternative Bit-Exact method.
;   Binomial generates the number of heads directly. Only CLT is approximate.
;   For n flips and h heads the stored quantity is |2h - n|. This is an integer
;   even when h - n/2 is a half step. Round only when drawing or printing.
;   Exact .cfdata uses a 16-byte header and four bytes per sample. Raw .data
;   uses an integer midpoint and one unsigned word per sample. .cf16 and
;   .cfcomp store whole distances and restore the half step from the header.
;   .cfcomp uses adaptive Rice blocks. Old CFPACK1 files remain readable.
;
; Ownership and synchronization
;   The GUI fixes settings before releasing workers. A logical worker owns its
;   RNG and its current batch. fileMutex serializes output and ioMutex protects
;   shared counts, extrema and the plot. Never hold both locks at once.
;   In Basic, total samples = workers x blocks per worker x samples per block.
;   In Advanced, the target or clock takes precedence over the initial total.

; =============================================================================
; Constants
; =============================================================================
#AppVersion$     = "1.24.2612.35795"
#ProgramVersion$ = "V" + #AppVersion$
#PI_D            = 3.1415926535897931

; Workload and file format
#INSTANCES_TO_SIMULATE = 10000               ; samples per block
#SIMULATION_RUNS       = 20                  ; blocks per worker
#FLIPS_NEEDED          = 350757              ; flips per sample
#BUFFER_SIZE           = 100 * 1024 * 1024   ; 100 MiB
#MAX_FLIPS             = $7FFFFFFF
#MAX_COUNT             = $7FFFFFFFFFFFFFFF
#SMALL_BINOMIAL        = 60
#DATA_MAGIC            = $0031415441444643   ; ASCII CFDATA1 and NUL, little-endian
#DATA_HEADER           = 16

; Keep the numeric menu IDs stable for existing benchmark scripts.
#POOL_MAX_THREADS   = 4096
#PRESET_WORKERS     = 1024
#THREAD_POLICY_1024 = 3
#THREAD_POLICY_AUTO = 4
#MODE_BIT           = 0
#MODE_BINOMIAL      = 1
#MODE_BUFFERED      = 2
; Buffered RandomData benefits from additional workers on the reference Ryzen.
; This multiplier only applies to Automatic. All policies share the pool limit.
#BUFFERED_WORKERS_PER_CPU = 10

; =============================================================================
; Live plot settings (distribution chart)
; =============================================================================
#PLOT_THRESHOLD            = 2658   ; Same threshold used in DesktopCoinFlip.py (>= 2658)

; Embedded demo/initial plot data (WORD deviations, same format as .data output files).
; Used on startup and when Reset is clicked (no disk I/O).
#EMBEDDED_PLOT_WORDS       = 24

Structure POWER_NAME_ROW
  zeros.i
  name.s
  scale.d
EndStructure

#POWER_NAME_COUNT = 21
Global Dim powerNameTable.POWER_NAME_ROW(#POWER_NAME_COUNT - 1)
Global powerNameTableReady.i

; Plot update behavior:
; - Show the first batch promptly, then refresh every #PLOT_UPDATE_INTERVAL_MS.
; - You can disable live updates for maximum simulation speed (plot stays visible but frozen).
#PLOT_UPDATE_INTERVAL_MS   = 2000

; Shared palette for Windows controls, chart, progress and run summary.
Global uiBackdrop.l, uiSummary.l, uiInk.l, uiMuted.l
Global uiAccent.l, uiWash.l, uiRule.l
Global uiPaper.l = RGB(255,255,255)
Global uiPeak.l = RGB(42,82,176)
Global uiLimit.l = RGB(164,74,14)
Global uiBand.l, uiGrid.l, uiHover.l
Global uiShadowLight.l, uiShadowMid.l, uiShadowDark.l
Global gTheme.i

; The graph receives all remaining space above this minimum height.
#PLOT_MIN_HEIGHT           = 228

; -----------------------------------------------------------------------------
; Embedded deviation data used for the initial plot (and on Reset).
; Source: embedded demo distribution from an older Coinflip data file (WORDs, little-endian)
; Values are deviations (|heads - n/2|) in "heads" units.
; -----------------------------------------------------------------------------
DataSection
  EmbeddedDeviationData:
    Data.w 192, 80, 66, 114, 146, 454, 44, 18, 143, 585, 35, 268
    Data.w 63, 166, 96, 156, 44, 88, 106, 528, 104, 515, 367, 167

  ; Short-scale power-of-10 names used for human-readable speed summaries.
  ; Power | Zeros | Name
  ; 10^3  | 3     | thousand
  ; 10^6  | 6     | million
  ; 10^9  | 9     | billion
  ; 10^12 | 12    | trillion
  ; 10^15 | 15    | quadrillion
  ; 10^18 | 18    | quintillion
  ; 10^21 | 21    | sextillion
  ; 10^24 | 24    | septillion
  ; 10^27 | 27    | octillion
  ; 10^30 | 30    | nonillion
  ; 10^33 | 33    | decillion
  ; 10^36 | 36    | undecillion
  ; 10^39 | 39    | duodecillion
  ; 10^42 | 42    | tredecillion
  ; 10^45 | 45    | quattuordecillion
  ; 10^48 | 48    | quindecillion
  ; 10^51 | 51    | sexdecillion
  ; 10^54 | 54    | septendecillion
  ; 10^57 | 57    | octodecillion
  ; 10^60 | 60    | novemdecillion
  ; 10^63 | 63    | vigintillion
  PowerOfTenNameTable:
    Data.i 3  : Data.s "thousand"
    Data.i 6  : Data.s "million"
    Data.i 9  : Data.s "billion"
    Data.i 12 : Data.s "trillion"
    Data.i 15 : Data.s "quadrillion"
    Data.i 18 : Data.s "quintillion"
    Data.i 21 : Data.s "sextillion"
    Data.i 24 : Data.s "septillion"
    Data.i 27 : Data.s "octillion"
    Data.i 30 : Data.s "nonillion"
    Data.i 33 : Data.s "decillion"
    Data.i 36 : Data.s "undecillion"
    Data.i 39 : Data.s "duodecillion"
    Data.i 42 : Data.s "tredecillion"
    Data.i 45 : Data.s "quattuordecillion"
    Data.i 48 : Data.s "quindecillion"
    Data.i 51 : Data.s "sexdecillion"
    Data.i 54 : Data.s "septendecillion"
    Data.i 57 : Data.s "octodecillion"
    Data.i 60 : Data.s "novemdecillion"
    Data.i 63 : Data.s "vigintillion"
EndDataSection

; =============================================================================
; Layout Guide (GUI)
; =============================================================================
; Change UI sizing/spacing from ONE place by editing the constants in this section.
; Common tweaks:
;   - Main window bootstrap: #WIN_W, #WIN_H, #WIN_MIN_W, #WIN_MIN_H
;   - Column widths:        #COL1_W, #COL2_W, #RIGHT_MIN_W
;   - Global spacing:       #MARGIN, #GAP_X, #GAP_Y
;   - Row/button sizes:     #ROW_H, #BTN_H, #SMALLBTN_H
;   - Plot sizing:          #PLOT_MIN_HEIGHT, #PLOT_BAR_H
; =============================================================================
#WIN_W         = 1200
#WIN_H         = 760
#WIN_MIN_W     = 900
#WIN_MIN_H     = 700
#WIN_SCREEN_MARGIN = 24
#SCROLLAREA_EDGE_PAD = 4
#UI_DPI_BOOST_NUM = 9      ; 9/8 = render like 225% DPI on a 200% display
#UI_DPI_BOOST_DEN = 8
#UI_FONT_SIZE     = 10     ; slightly larger than the default 200% Segoe UI look
#VIEW_SCALE_DEFAULT = 100

#MARGIN         = 12     ; space outside all panels
#PANEL_GAP      = 12     ; room for the shadow on both sides of the gap
#PANEL_PAD      = 10
#PANEL_HALO     = 5
#GAP_X          = 8
#GAP_Y          = 5

#TITLE_H        = 19
#ROW_H          = 24     ; typical input row height (String/Combo/CheckBox)
#BTN_H          = 30     ; Start/Stop/Reset button height
#SMALLBTN_H     = 24     ; small button height (Clear/Copy/Load)

#INPUT_W       = 106    ; width of left-side numeric input fields
#BROWSE_W      = 38     ; width of the "..." browse button

#RIGHT_MIN_W    = 450

#LOG_BTN_W     = 66     ; width of compact log action buttons
#PLOT_BAR_H     = #ROW_H + 2
#COL1_W         = 288    ; includes the padding on both sides
#COL2_W         = 306
#PROG_H         = 20
#PLOT_CHECK_W  = 103    ; width of the "Live graph" checkbox
#PLOT_LOAD_W   = 102    ; width of the "Load data..." button
#PLOT_THR_LABEL_W = 76     ; width of the "Threshold:" label
#PLOT_THR_INPUT_W = 82     ; width of the threshold input
#PLOT_STATUS_MIN_W = 240   ; minimum width for status text in the plot bar
#MIN_LABEL_W    = 40     ; clamp for header label width
#LOG_MIN_H      = 240    ; minimum log editor height

; Document/About text dialog sizing
#TEXTDLG_W      = 760
#TEXTDLG_H      = 700
#ANALYSISDLG_W  = 820
#ANALYSISDLG_H  = 500
#TEXTDLG_MARGIN = 10
#TEXTDLG_BTN_W  = 80
#TEXTDLG_COPY_W = 80
#TEXTDLG_SAVE_W = 80
#TEXTDLG_APPEND_W = 86
#TEXTDLG_BTN_H  = 24

#LOG_MAX_CHARS         = 1200000
#LOG_TRIM_TARGET_CHARS = 900000
#LOG_THROUGHPUT_INTERVAL_MS = 30000
#THROUGHPUT_MIN_ELAPSED_MS = 500      ; hide ETA/throughput during startup transients
#THROUGHPUT_EWMA_ALPHA_D  = 0.20     ; short-window live speed smoothing

#KEEP_CONSOLE_MS       = 36000000                  ; keep console open for 10 hours on exit paths

; Kernel IDs 0 through 4 follow IsAVXSupported(). ID 5 asks for automatic selection.
#FORCE_KERNEL          = 5
#SAMPLER_MODE          = #MODE_BINOMIAL

; Default chosen for <1% relative tail error at 2,658 in 350,757 flips.
; See tests/clt_tail.py. The approximation remains optional and adjustable.
#BINOMIAL_CLT_K        = 28000

; Local batching reduces mutex overhead:
#LOCAL_BATCH_SAMPLES   = 10000   ; one standard block, still flush partial batches
#PRIVATE_BINS          = 1024    ; common magnitudes stay in a 4 KiB worker histogram
#FAST_MOMENT_LIMIT     = 370000  ; n^2 * 65,535 < 2^53 throughout this range

#SAVE_TO_FILE           = 0

; Windows edit-control messages (for fast EditorGadget append)
#EM_SETSEL      = $00B1
#EM_REPLACESEL  = $00C2
#EM_SCROLLCARET = $00B7

; =============================================================================
; Logical right shift masks (constant shifts only)
; =============================================================================
#LSR_MASK_1    = $7FFFFFFFFFFFFFFF  ; keep low 63 bits
#LSR_MASK_2    = $3FFFFFFFFFFFFFFF  ; keep low 62 bits
#LSR_MASK_4    = $0FFFFFFFFFFFFFFF  ; keep low 60 bits

#LSR_MASK_11   = $001FFFFFFFFFFFFF  ; keep low 53 bits (after >> 11)
#LSR_MASK_12   = $000FFFFFFFFFFFFF  ; keep low 52 bits
#LSR_MASK_27   = $0000001FFFFFFFFF  ; keep low 37 bits
#LSR_MASK_33   = $000000007FFFFFFF  ; keep low 31 bits

; =============================================================================
; Custom events used for thread-to-UI signaling
; =============================================================================
Enumeration #PB_Event_FirstCustomValue
  #EventThreadFinished
  #EventFatal
  #EventEditCommit
  #EventRefreshDpi
EndEnumeration

Enumeration Windows
  #WinMain
EndEnumeration

Enumeration MenuItems 1
  #Menu_RunStart
  #Menu_RunStop
  #Menu_RunReset
  #Menu_RunSeed
  #Menu_ViewScale50
  #Menu_ViewScale75
  #Menu_ViewScale100
  #Menu_ViewScale125
  #Menu_ViewScale150
  #Menu_HelpManual
  #Menu_HelpReadme
  #Menu_HelpLicense
  #Menu_HelpThirdParty
  #Menu_HelpAbout
  #Menu_LogCopy
  #Menu_AnalysisCopy
  #Menu_ViewFit
  #Menu_HelpPaper
  #Menu_OpenRun
  #Menu_OpenView
  #Menu_OpenHelp
  #Menu_OpenTheme
  #Menu_ThemeTeal
  #Menu_ThemeSky
  #Menu_ThemeSage
  #Menu_ThemeLavender
  #Menu_ThemeRose
  #Menu_ThemePeach
EndEnumeration

; =============================================================================
; Globals (shared)
; =============================================================================
Global outputFile                 ; File handle for writing binary deviations
Global ioMutex                      ; Mutex for shared statistics (GUI reads these)
Global fileMutex                    ; Mutex for buffered file output (WriteData/FlushBuffer)
Global isFileOutputEnabled.i = #SAVE_TO_FILE
Global completedWorkBlockCount.q         ; Completed run-blocks (threads * workBlocksPerThread)
Global workerThreadCount.q               ; Number of worker threads
Global workBlocksPerThread.q               ; Run-blocks per thread
Global totalSamplesWritten.q              ; Total samples written
Global maxDeviationPercentOverall.d       ; Global max deviation percent

; =============================================================================
; Live distribution statistics (for the bell-curve plot)
; These are computed on-the-fly while the simulation runs (no file read needed).
; Keep a running mean + M2 (Welford) so std-dev stays stable for huge sample counts.
; =============================================================================
Global deviationStatsCount.q
Global deviationStatsMean.d
Global deviationStatsM2.d
Global deviationStatsCountAtOrAboveThreshold.q
Global deviationStatsMaxValue.d

; Plot UI state:
#DEFAULT_LIVE_GRAPH = #True
Global bitGraphChoice.i = #DEFAULT_LIVE_GRAPH
Global binomialGraphChoice.i = #DEFAULT_LIVE_GRAPH
Global liveGraphEnabled.i = #DEFAULT_LIVE_GRAPH
Global runLiveGraphEnabled.i = liveGraphEnabled  ; immutable until all workers finish
Global loadedDataFilePath.s = ""           ; When a .data file is loaded (only when not running), this holds the path
Global lastPlotThresholdText.s = ""
Global loadedDataIsActive.i = 0            ; 1 if plot currently shows loaded file stats (not live run stats)

; One bin per selectable integer threshold. The last bin includes all larger
; values. The moments and maximum are always calculated before binning.
Global Dim plotFrequency.q(65535)
Global plotHalfStep.d

Structure LogAnalysisRun
  version.s
  cpu.s
  system.s
  mode.s
  plan.s
  duration.s
  work.s
  output.s
  graphState.s
  elapsed.s
  result.s
  rate.s
  comparison.s
  chance.s
  threshold.s
  reach.s
  waitModel.s
  observed.s
  samples.q
  flips.q
  wholeHeads.i
  complete.i
  speed.d
EndStructure

Structure LogAnalysisGroup
  label.s
  count.i
  sumSpeed.d
  bestSpeed.d
  worstSpeed.d
  graphOnCount.i
  graphOffCount.i
  graphOnSpeedSum.d
  graphOffSpeedSum.d
EndStructure

Global maxDeviationAbsoluteOverall.d
Global runStartTicks.q, runEndTicks.q, runTickFrequency.q
Global activeKernelSupportLevel.i              ; Selected kernel level (after forcing policy)
Global kernelSelectionSuffix.s             ; e.g. " (auto)" / " (forced POPCNT)" / etc.
Global kernelSelectionWarning.s            ; Printed once if forcing falls back / is informational

; Cached CPU/OS capability flags (set by IsAVXSupported())
Global detectedSupportsAVX.i
Global detectedSupportsAVX2.i
Global detectedSupportsAVX512.i
Global detectedSupportsPOPCNT.i

; A negative value requests a fresh seed on each run.
Global selectedRunSeed.q = -1
; Two adjacent words per worker, 128 bytes between workers.
#RNG_SPACING_BYTES = 128
#RNG_QUAD_STRIDE = #RNG_SPACING_BYTES / SizeOf(Quad)
Global Dim rngStateSlots.q(#POOL_MAX_THREADS * #RNG_QUAD_STRIDE - 1)

Macro perThreadRngState(worker)
  rngStateSlots((worker) * #RNG_QUAD_STRIDE)
EndMacro

Macro BinomialPartner(worker)
  rngStateSlots((worker) * #RNG_QUAD_STRIDE + 1)
EndMacro

; Workload shared across threads; avoids pointer/structure passing.
Global configuredInstancesPerWorkBlock.q

; =============================================================================
; Runtime-config (GUI) variables (defaults come from the constants above)
; =============================================================================
Global configuredWorkBlocksPerThread.q     = #SIMULATION_RUNS
Global configuredFlipsPerSample.q          = #FLIPS_NEEDED
Global configuredSamplerMode.i             = #SAMPLER_MODE
Global configuredBinomialMethod.i          = 0  ; BTPE, BTRD, CLT, CPython, BTPE x64
Global configuredBinomialCltK.i            = #BINOMIAL_CLT_K
Global configuredLocalBatchSamples.i       = #LOCAL_BATCH_SAMPLES
Global configuredPlotThreshold.i           = #PLOT_THRESHOLD
Global configuredKernelPolicy.i            = #FORCE_KERNEL
Global configuredThreadPolicy.i            = #THREAD_POLICY_AUTO

Global configuredOutputBufferSizeBytes.q
Global outputSampleBytes.i, outputHeaderBytes.i
Global outputTempPath.s, outputReplaceAllowed.i
Global outputFailed.i, fatalReported.i

; Run control / progress (shared)
Global simulationIsRunning.i
Global stopRequested.i
Global workerThreadsFinished.i
Global workerThreadsTotal.i
Global fatalErrorFlag.i
Global fatalErrorMessage.s

Global resetAfterStop.i
Global quitAfterStop.i
Global flipsPerMillisecond.d             ; cumulative throughput (completed flips / elapsed ms)
Global liveFlipsPerMillisecond.d         ; short-window EWMA throughput (cf/ms)
Global estimatedSecondsRemaining.d
Global sigmaHeads.d
Global expectedMaxSigmaMean.d
Global expectedMaxSigmaP05.d
Global expectedMaxSigmaP95.d
Global expectedMaxDeviationMeanHeads.d
Global expectedMaxDeviationP05Heads.d
Global expectedMaxDeviationP95Heads.d
Global totalSamplesPlanned.q
; A sample target is split exactly, even when there are more workers than
; samples. Timed plans use a safety ceiling, never the estimated sample count.
Enumeration
  #PlanTotal
  #PlanDuration
  #PlanUntil
  #PlanBlocks
  #PlanTest
EndEnumeration
Global advancedPlan.i, autoGoal.i = #True, lastAutoGoal.s, updatingPlan.i
Global runPlan.i, measureRequested.i, runLimit.q, runDuration.q, runUntilUTC.q
Global timerFinished.i, stopClockThread.i, cancelClock.i
Global runSpeedKey.s, runForecast.q, lastPlanRefresh.q
Global NewMap sessionSpeed.d()
Global NewMap sessionSeconds.d()
Global runPrediction.d

; Keep sustained rates apart from short measurements, which can include
; a short burst of extra CPU speed. Only the UI thread touches these maps.
#MIN_LEARNING_SECONDS = 30
#SPEED_PROFILE_LIMIT = 128
Structure SustainedRate
  samplesPerSecond.d
  seconds.i
  updated.q
  factor.d
  pairedSeconds.i
EndStructure
Structure SpeedTest
  rate.d
  finished.q
EndStructure
Global NewMap lastTest.SpeedTest()
Global NewMap sustained.SustainedRate()
Global speedHistoryPath.s, speedMachine.s
Global sigmaTailCap.d
Global progressPercent.i
Global nextThroughputLogMillis.q
Global throughputWindowPrevMillis.d
Global throughputWindowPrevSamples.q
Global throughputWindowEWMAFlipsPerMs.d

; =============================================================================
; Persistent worker pool (threads are created once and reused across runs)
; =============================================================================
Global poolRunSemaphore.i
Global poolQuitFlag.i
Global workerPoolCreated.i
Global workerPoolThreadCount.i
Global Dim workerPoolThreadID.i(#POOL_MAX_THREADS - 1)       ; up to #POOL_MAX_THREADS threads
Global poolActiveThreadCount.i          ; active threads for the current run (<= #POOL_MAX_THREADS)
Global poolRunTicket.i                 ; assigns logical [0..poolActiveThreadCount-1] to whichever physical threads wake
Global poolTicketMutex.i              ; protects poolRunTicket assignment (portable, avoids missing Atomic/Interlocked)

Global poolGoSemaphore.i             ; barrier 'GO' semaphore (released after timestamp)
Global poolReadyAllSem.i             ; signaled once when all active workers are armed
Global poolReadyMutex.i              ; protects poolReadyCount
Global poolReadyCount.i              ; number of active workers armed for the current run

; Allocated only when saving.
Global *outputBuffer, outputBytesUsed.i

; =============================================================================
; Fatal error helper: keeps console open even on ERROR exits
; =============================================================================
Procedure FatalError(message.s)
  ; Thread-safe fatal: signal GUI and request stop
  If ioMutex : LockMutex(ioMutex) : EndIf
  If fatalErrorFlag = 0
    fatalErrorMessage = message
    fatalErrorFlag = 1
    stopRequested = 1
    PostEvent(#EventFatal, #WinMain, 0, 0, 0)
  EndIf
  If ioMutex : UnlockMutex(ioMutex) : EndIf
EndProcedure

; =============================================================================
; Macros
; =============================================================================
; (compat) Avoid Max/IIf macros for widest PureBasic build support.

; SWAR popcount (logical shift emulation by masking after >>)
Macro SWAR_POPCOUNT64(valueVar, outVar)
  valueVar - (((valueVar >> 1) & #LSR_MASK_1) & $5555555555555555)
  valueVar = (valueVar & $3333333333333333) + (((valueVar >> 2) & #LSR_MASK_2) & $3333333333333333)
  valueVar = (valueVar + ((valueVar >> 4) & #LSR_MASK_4)) & $0F0F0F0F0F0F0F0F
  valueVar = valueVar * $0101010101010101
  outVar = ((valueVar >> 56) & $FF)
EndMacro

; =============================================================================
; Feature detection
; =============================================================================
Procedure.i IsAVXSupported()

  ; This function does two things:
  ; (1) Detects CPU + OS support for AVX/AVX2/AVX-512 state (XGETBV).
  ; (2) Publishes capability flags for force-policy decisions.
  ;
  ; Return value is the *best* usable BIT-EXACT kernel level:
  ;   4 = AVX-512 VPOPCNTQ
  ;   3 = AVX2 (256-bit PSHUFB popcount emulation)
  ;   2 = AVX  (128-bit PSHUFB popcount emulation)
  ;   1 = POPCNT
  ;   0 = SWAR fallback

  Shared detectedSupportsAVX.i, detectedSupportsAVX2.i, detectedSupportsAVX512.i, detectedSupportsPOPCNT.i

  Protected supportsAVX.i = #False
  Protected supportsAVX2.i = #False
  Protected supportsAVX512.i = #False
  Protected supportsAVX512State.i = #False
  Protected supportsPOPCNT.i = #False
  Protected supportsSSSE3.i = #False

  Protected eax.q, ebx.q, ecx.q
  Protected xcr0.q
  Protected ecx7.q
  Protected saveRbx.q

  ; Default published flags
  detectedSupportsAVX = 0
  detectedSupportsAVX2 = 0
  detectedSupportsAVX512 = 0
  detectedSupportsPOPCNT = 0

  !MOV [p.v_saveRbx], rbx
  !XOR rax, rax
  !CPUID
  !MOV [p.v_eax], rax
  !MOV rbx, [p.v_saveRbx]

  If eax >= 1

    !MOV [p.v_saveRbx], rbx
    !MOV rax, 1
    !CPUID
    !MOV [p.v_ecx], rcx
    !MOV rbx, [p.v_saveRbx]

    If (ecx & (1 << 23))
      supportsPOPCNT = #True
    EndIf

    If (ecx & (1 << 9))
      supportsSSSE3 = #True
    EndIf

    ; AVX requires both CPU feature bits AND OS state enabled (XCR0[1:2])
    If (ecx & (1 << 27)) And (ecx & (1 << 28))
      !XOR rcx, rcx
      !XGETBV
      !MOV [p.v_xcr0], rax

      If (xcr0 & $6) = $6
        supportsAVX = #True

        ; AVX-512 requires additional state enabled (ZMM/opmask): XCR0[5:7] + [2:1]
        If (xcr0 & $E6) = $E6
          supportsAVX512State = #True
        EndIf
      EndIf
    EndIf

    If eax >= 7
      !MOV [p.v_saveRbx], rbx

      !MOV rax, 7
      !XOR rcx, rcx
      !CPUID
      !MOV [p.v_ebx],  rbx
      !MOV [p.v_ecx7], rcx

      !MOV rbx, [p.v_saveRbx]

      ; AVX2 is only usable if AVX OS state is enabled as well
      If supportsAVX And supportsSSSE3 And (ebx & (1 << 5))
        supportsAVX2 = #True
      EndIf

      If supportsAVX And supportsAVX512State
        ; AVX-512F (EBX bit 16) + AVX-512VPOPCNTDQ (ECX bit 14)
        If (ebx & (1 << 16)) And (ecx7 & (1 << 14))
          supportsAVX512 = #True
        EndIf
      EndIf
    EndIf

  EndIf

  ; Publish capability flags (used by SetKernelModeFromForce())
  detectedSupportsAVX = Bool(supportsAVX And supportsSSSE3)
  detectedSupportsAVX2 = Bool(supportsAVX2)
  detectedSupportsAVX512 = Bool(supportsAVX512)
  detectedSupportsPOPCNT = Bool(supportsPOPCNT)

  If supportsAVX512
    ProcedureReturn 4
  ElseIf supportsAVX2
    ProcedureReturn 3
  ElseIf supportsAVX And supportsSSSE3
    ProcedureReturn 2
  ElseIf supportsPOPCNT
    ProcedureReturn 1
  Else
    ProcedureReturn 0
  EndIf

EndProcedure

; =============================================================================
; System information helpers (CPU / OS)
; =============================================================================

Structure RTL_OSVERSIONINFOW
  dwOSVersionInfoSize.l
  dwMajorVersion.l
  dwMinorVersion.l
  dwBuildNumber.l
  dwPlatformId.l
  szCSDVersion.w[128]
EndStructure

CompilerIf Defined(PB_OS_Windows_NT3_51, #PB_Constant) = 0
  #PB_OS_Windows_NT3_51 = -1001
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_95, #PB_Constant) = 0
  #PB_OS_Windows_95 = -1002
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_98, #PB_Constant) = 0
  #PB_OS_Windows_98 = -1003
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_ME, #PB_Constant) = 0
  #PB_OS_Windows_ME = -1004
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_NT4_0, #PB_Constant) = 0
  #PB_OS_Windows_NT4_0 = -1005
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_2000, #PB_Constant) = 0
  #PB_OS_Windows_2000 = -1006
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_XP, #PB_Constant) = 0
  #PB_OS_Windows_XP = -1007
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2003, #PB_Constant) = 0
  #PB_OS_Windows_Server_2003 = -1008
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Vista, #PB_Constant) = 0
  #PB_OS_Windows_Vista = -1009
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2008, #PB_Constant) = 0
  #PB_OS_Windows_Server_2008 = -1010
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_7, #PB_Constant) = 0
  #PB_OS_Windows_7 = -1011
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2008_R2, #PB_Constant) = 0
  #PB_OS_Windows_Server_2008_R2 = -1012
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_8, #PB_Constant) = 0
  #PB_OS_Windows_8 = -1013
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2012, #PB_Constant) = 0
  #PB_OS_Windows_Server_2012 = -1014
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_8_1, #PB_Constant) = 0
  #PB_OS_Windows_8_1 = -1015
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2012_R2, #PB_Constant) = 0
  #PB_OS_Windows_Server_2012_R2 = -1016
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_10, #PB_Constant) = 0
  #PB_OS_Windows_10 = -1017
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_11, #PB_Constant) = 0
  #PB_OS_Windows_11 = -1018
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2016, #PB_Constant) = 0
  #PB_OS_Windows_Server_2016 = -1019
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2019, #PB_Constant) = 0
  #PB_OS_Windows_Server_2019 = -1020
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2022, #PB_Constant) = 0
  #PB_OS_Windows_Server_2022 = -1021
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Server_2025, #PB_Constant) = 0
  #PB_OS_Windows_Server_2025 = -1022
CompilerEndIf
CompilerIf Defined(PB_OS_Windows_Future, #PB_Constant) = 0
  #PB_OS_Windows_Future = -1023
CompilerEndIf

Procedure.s GetWindowsVersionString()
  Protected v.RTL_OSVERSIONINFOW
  Protected h.i, *fn
  Protected ok.i = 0
  Protected name.s
  Protected osId.i = OSVersion()

  ; Get accurate major/minor/build from ntdll (unaffected by manifest compatibility shims).
  v\dwOSVersionInfoSize = SizeOf(RTL_OSVERSIONINFOW)

  h = OpenLibrary(#PB_Any, "ntdll.dll")
  If h
    *fn = GetFunction(h, "RtlGetVersion")
    If *fn
      CallFunctionFast(*fn, @v)
      ok = 1
    EndIf
    CloseLibrary(h)
  EndIf

  ; Primary mapping uses PureBasic's OSVersion() constants.
  Select osId
    Case #PB_OS_Windows_NT3_51      : name = "Windows NT 3.51"
    Case #PB_OS_Windows_95          : name = "Windows 95"
    Case #PB_OS_Windows_98
      If ok And v\dwBuildNumber >= 2222
        name = "Windows 98 SE"
      Else
        name = "Windows 98"
      EndIf
    Case #PB_OS_Windows_ME          : name = "Windows ME"
    Case #PB_OS_Windows_NT4_0       : name = "Windows NT 4.0"
    Case #PB_OS_Windows_2000        : name = "Windows 2000"
    Case #PB_OS_Windows_XP          : name = "Windows XP"
    Case #PB_OS_Windows_Server_2003 : name = "Windows Server 2003"
    Case #PB_OS_Windows_Vista       : name = "Windows Vista"
    Case #PB_OS_Windows_Server_2008 : name = "Windows Server 2008"
    Case #PB_OS_Windows_7           : name = "Windows 7"
    Case #PB_OS_Windows_Server_2008_R2 : name = "Windows Server 2008 R2"
    Case #PB_OS_Windows_8           : name = "Windows 8"
    Case #PB_OS_Windows_Server_2012 : name = "Windows Server 2012"
    Case #PB_OS_Windows_8_1         : name = "Windows 8.1"
    Case #PB_OS_Windows_Server_2012_R2 : name = "Windows Server 2012 R2"
    Case #PB_OS_Windows_10
      If ok And v\dwBuildNumber >= 22000
        name = "Windows 11"
      Else
        name = "Windows 10"
      EndIf
    Case #PB_OS_Windows_11          : name = "Windows 11"
    Case #PB_OS_Windows_Server_2016 : name = "Windows Server 2016"
    Case #PB_OS_Windows_Server_2019 : name = "Windows Server 2019"
    Case #PB_OS_Windows_Server_2022 : name = "Windows Server 2022"
    Case #PB_OS_Windows_Server_2025 : name = "Windows Server 2025"
    Case #PB_OS_Windows_Future      : name = "Windows (future version)"
  EndSelect
  ; Fallback if OSVersion() returned an unknown/unsupported id.
  If name = ""
    If ok
      Select v\dwMajorVersion
        Case 3
          Select v\dwMinorVersion
            Case 0  : name = "Windows 3.0"
            Case 10 : name = "Windows 3.1"
            Default : name = "Windows 3.x"
          EndSelect

        Case 4
          Select v\dwMinorVersion
            Case 0  : name = "Windows 95"
            Case 10
              If v\dwBuildNumber >= 2222
                name = "Windows 98 SE"
              Else
                name = "Windows 98"
              EndIf
            Case 90 : name = "Windows ME"
            Default : name = "Windows 4.x"
          EndSelect

        Case 5
          Select v\dwMinorVersion
            Case 0 : name = "Windows 2000"
            Case 1 : name = "Windows XP"
            Case 2 : name = "Windows Server 2003"
            Default : name = "Windows 5.x"
          EndSelect

        Case 6
          Select v\dwMinorVersion
            Case 0 : name = "Windows Vista / Server 2008"
            Case 1 : name = "Windows 7 / Server 2008 R2"
            Case 2 : name = "Windows 8 / Server 2012"
            Case 3 : name = "Windows 8.1 / Server 2012 R2"
            Default : name = "Windows 6.x"
          EndSelect

        Case 10
          If v\dwBuildNumber >= 22000
            name = "Windows 11"
          Else
            name = "Windows 10"
          EndIf

        Default
          name = "Windows " + Str(v\dwMajorVersion) + "." + Str(v\dwMinorVersion)
      EndSelect
    Else
      name = "Windows"
    EndIf
  EndIf

  If ok
    ProcedureReturn name + " (build " + Str(v\dwBuildNumber) + ")"
  EndIf

  ProcedureReturn name
EndProcedure

Procedure.s GetCpuBrandString()
  Protected *buf
  Protected brand.s
  Protected maxLeaf.q
  Protected leaf.q
  Protected eax.q, ebx.q, ecx.q, edx.q
  Protected saveRbx.q
  Protected i.i, off.i

  *buf = AllocateMemory(49)
  If *buf = 0
    ProcedureReturn "Unknown CPU"
  EndIf
  FillMemory(*buf, 49, 0)

  leaf = $80000000
  !MOV [p.v_saveRbx], rbx
  !MOV eax, [p.v_leaf]
  !CPUID
  !MOV [p.v_maxLeaf], rax
  !MOV rbx, [p.v_saveRbx]

  If maxLeaf >= $80000004
    For i = 0 To 2
      leaf = $80000002 + i

      !MOV [p.v_saveRbx], rbx
      !MOV eax, [p.v_leaf]
      !CPUID
      !MOV [p.v_eax], rax
      !MOV [p.v_ebx], rbx
      !MOV [p.v_ecx], rcx
      !MOV [p.v_edx], rdx
      !MOV rbx, [p.v_saveRbx]

      off = i * 16
      PokeL(*buf + off + 0, eax)
      PokeL(*buf + off + 4, ebx)
      PokeL(*buf + off + 8, ecx)
      PokeL(*buf + off + 12, edx)
    Next
  EndIf

  brand = Trim(PeekS(*buf, -1, #PB_Ascii))
  FreeMemory(*buf)
  If brand = ""
    brand = "Unknown CPU"
  EndIf
  ProcedureReturn brand
EndProcedure

;
; -----------------------------------------------------------------------------
; The UI prepares the binomial tables before releasing the workers.
; Both BTPE methods use the same tables, coordinates and acceptance tests.
; The separate CLT generator keeps its original seeded sequence.
; -----------------------------------------------------------------------------
Macro CLT_NEXT64(stateVar, outVar)
  stateVar ! ((stateVar >> 12) & #LSR_MASK_12)
  stateVar ! (stateVar << 25)
  stateVar ! ((stateVar >> 27) & #LSR_MASK_27)
  outVar = stateVar * 2685821657736338717
EndMacro

Declare ApplyLayout()
Declare ResizeUI()
Declare ApplyViewScale(percent.i)
Declare StartSimulation()
Declare RequestReset()
Declare OpenUserManual()
Declare OpenReadme()
Declare OpenLicense()
Declare OpenThirdPartyNotices()
Declare ShowTextDialog(title.s, body.s, requestedW.i = #TEXTDLG_W, requestedH.i = #TEXTDLG_H)
Declare ShowAbout()

Declare MergeDeviationStats(batchCount.q, batchMean.d, batchM2.d, batchMaxValue.d)
Declare ResetDeviationStats()
Declare UpdateDistributionPlot()

; Exact binomial methods use xoroshiro128++ 1.0 (Blackman and Vigna).
; One full draw per coordinate. The centres of the 2^52 cells are
; representable doubles strictly inside (0,1), including the last cell.
; CLT keeps its original stream. Bit-Exact has separate stream kernels.
#OPEN_SCALE = 2.2204460492503131e-16
#OPEN_MIN = 1.1102230246251565e-16
#METHOD_ASM = 4
Macro DrawOpen(first, second, result)
  mixWord = first + second
  mixWord = ((mixWord << 17) | ((mixWord >> 47) & $1FFFF)) + first
  second ! first
  first = ((first << 49) | ((first >> 15) & $1FFFFFFFFFFFF)) ! second ! (second << 21)
  second = (second << 28) | ((second >> 36) & $FFFFFFF)
  gridPoint = (mixWord >> 12) & #LSR_MASK_12
  result = (gridPoint + 0.5) * #OPEN_SCALE
EndMacro

; A single, read-only parameter block for the x64 triangle fast path.
Structure BtpeConstants
  half.d
  scale.d
  p1.d
  p4.d
  xm.d
EndStructure
Global btpeFast.BtpeConstants

; BTPE globals (initialized once for constant n)
Global binomialTablesInitialized.i
Global binomialTablesMutex.i
Global binomialParamN.i
Global binomialParamM.i
Global.d btpeXnpq
Global.d btpeParameterP1, btpeModeXm, btpeLeftBoundXl, btpeRightBoundXr, btpeConstantC
Global.d btpeRegionLeftXll, btpeRegionLeftXlr, btpeParameterP2, btpeParameterP3, btpeParameterP4

; BTPE fast accept/reject helpers (precomputed once per constant n)
Global btpeLogFactN.i
Global.d btpeLogRatioConst
Global btpeKThreshold.i
Global Dim btpeLogFact.d(0)
Global Dim btpeRatioPos.d(20) ; ratio C(n,m+delta)/C(n,m), delta=0..20
Global Dim btpeRatioNeg.d(20) ; ratio C(n,m-delta)/C(n,m), delta=0..20

; -----------------------------------------------------------------------------
; BINOMIAL (EXACT) alternative engine: BTRD (Hormann 1993)
; -----------------------------------------------------------------------------
Global btrdTablesInitialized.i
Global btrdTablesMutex.i
Global btrdParamN.i
Global.d btrdParamP
Global btrdIsFlipped.i
Global btrdModeM.i
Global.d btrd_r, btrd_nr, btrd_npq
Global.d btrd_a, btrd_b, btrd_c, btrd_alpha, btrd_vr, btrd_urvr

; -----------------------------------------------------------------------------
; BINOMIAL (EXACT) reference engine: CPython random.binomialvariate (BG + BTRS)
; -----------------------------------------------------------------------------
Global cpyTablesInitialized.i
Global cpyTablesMutex.i
Global cpyParamN.i
Global.d cpyParamP
Global cpyIsFlipped.i
Global cpyModeM.i
Global.d cpy_spq, cpy_a, cpy_b, cpy_c, cpy_alpha, cpy_vr
Global.d cpy_lpq, cpy_h
Global.d cpyLog2_1mp

Declare InitBinomialHalf_BTRD(n.i)
Declare.i BinomialHeads_BTRD_Exact(n.i, threadIndex.i)

; Both exact methods use one immutable table. Refresh it independently of
; either method's cached envelope, including when returning to an old n.
Procedure.i PrepareLogFactorials(n.i)
  Protected i.i
  If btpeLogFactN = n And ArraySize(btpeLogFact()) = n : ProcedureReturn #True : EndIf
  btpeLogFactN = 0
  Dim btpeLogFact.d(n)
  If @btpeLogFact() = 0 Or ArraySize(btpeLogFact()) <> n : ProcedureReturn #False : EndIf
  For i = 1 To n
    btpeLogFact(i) = btpeLogFact(i - 1) + Log(i)
  Next
  btpeLogFactN = n
  ProcedureReturn #True
EndProcedure

; The UI and sampler use identical floating-point boundaries. Computing
; the envelope alone needs no factorial table and never touches live state.
Structure BtpeEnvelope
  p1.d : p2.d : p3.d : p4.d
  xm.d : xl.d : xr.d : c.d
  xll.d : xlr.d
EndStructure

Procedure BuildEnvelope(n.i, *e.BtpeEnvelope)
  Protected centre.d = n * 0.5 + 0.5, mode.i = Int(centre), slope.d
  *e\p1 = Int(2.195 * Sqr(n * 0.25) - 2.3) + 0.5
  *e\xm = mode + 0.5
  *e\xl = *e\xm - *e\p1
  *e\xr = *e\xm + *e\p1
  *e\c = 0.134 + 20.5 / (15.3 + mode)
  slope = (centre - *e\xl) / (centre - *e\xl * 0.5)
  *e\xll = slope * (1.0 + 0.5 * slope)
  slope = (*e\xr - centre) / (*e\xr * 0.5)
  *e\xlr = slope * (1.0 + 0.5 * slope)
  *e\p2 = *e\p1 * (1.0 + *e\c + *e\c)
  *e\p3 = *e\p2 + *e\c / *e\xll
  *e\p4 = *e\p3 + *e\c / *e\xlr
EndProcedure

Procedure.i InitBinomialHalf_BTPE(n.i)
  Protected e.BtpeEnvelope
  Protected i.i
  If n <= #SMALL_BINOMIAL
    InitBinomialHalf_BTRD(n)
    ProcedureReturn #True
  EndIf
  If Not PrepareLogFactorials(n) : ProcedureReturn #False : EndIf
  If binomialTablesMutex = 0
    binomialTablesMutex = CreateMutex()
  EndIf

  LockMutex(binomialTablesMutex)
  If binomialTablesInitialized = 0 Or binomialParamN <> n

    BuildEnvelope(n, @e)
    binomialParamM = (n + 1) >> 1
    btpeXnpq = n * 0.25
    btpeParameterP1 = e\p1
    btpeModeXm = e\xm
    btpeLeftBoundXl = e\xl
    btpeRightBoundXr = e\xr
    btpeConstantC = e\c
    btpeRegionLeftXll = e\xll
    btpeRegionLeftXlr = e\xlr
    btpeParameterP2 = e\p2
    btpeParameterP3 = e\p3
    btpeParameterP4 = e\p4
    btpeFast\half = 0.5 : btpeFast\scale = #OPEN_SCALE
    btpeFast\p1 = e\p1 : btpeFast\p4 = e\p4 : btpeFast\xm = e\xm

    btpeLogRatioConst = btpeLogFact(binomialParamM) + btpeLogFact(n - binomialParamM)
    btpeKThreshold = Int(btpeXnpq * 0.5 - 1.0)

    btpeRatioPos(0) = 1.0
    btpeRatioNeg(0) = 1.0
    For i = 1 To 20
      btpeRatioPos(i) = btpeRatioPos(i - 1) * ((n - (binomialParamM + i - 1)) / (binomialParamM + i))
      btpeRatioNeg(i) = btpeRatioNeg(i - 1) * ((binomialParamM - i + 1) / (n - binomialParamM + i))
    Next

    binomialParamN = n
    binomialTablesInitialized = 1
  EndIf
  UnlockMutex(binomialTablesMutex)
  ProcedureReturn #True
EndProcedure

; The triangle accounts for most proposals. Both engines share the
; rectangle, exponential tails and acceptance tests. -1 requests a retry.
Procedure.i BtpeOuter(n.i, u.d, v.d)
  Protected ix.i, k.i, delta.i
  Protected.d x, amaxp, ynorm, alv, logRatio
  If u <= btpeParameterP2
    ; PARALLELOGRAM region
    x = btpeLeftBoundXl + (u - btpeParameterP1) / btpeConstantC
    v = v * btpeConstantC + 1.0 - Abs(btpeModeXm - x) / btpeParameterP1
    If v > 1.0 Or v <= 0.0
      ProcedureReturn -1
    EndIf
    ix = Int(x)
    If ix < 0 Or ix > n
      ProcedureReturn -1
    EndIf

  Else
    ; EXPONENTIAL tails
    If u <= btpeParameterP3
      ; LEFT tail
      ix = Round(btpeLeftBoundXl + Log(v) / btpeRegionLeftXll, #PB_Round_Down)
      If ix < 0
        ProcedureReturn -1
      EndIf
      v = v * (u - btpeParameterP2) * btpeRegionLeftXll
    Else
      ; RIGHT tail
      ix = Int(btpeRightBoundXr - Log(v) / btpeRegionLeftXlr)
      If ix > n
        ProcedureReturn -1
      EndIf
      v = v * (u - btpeParameterP3) * btpeRegionLeftXlr
    EndIf
  EndIf

  ; ---------------------------------------------------------------------------
  ; Accept / Reject (parallelogram + tails only)
  ; ---------------------------------------------------------------------------
  k = Abs(ix - binomialParamM)

  ; Near the mode: exact precomputed ratios (fastest)
  If k <= 20
    If ix >= binomialParamM
      delta = ix - binomialParamM
      If v > btpeRatioPos(delta)
        ProcedureReturn -1
      EndIf
    Else
      delta = binomialParamM - ix
      If v > btpeRatioNeg(delta)
        ProcedureReturn -1
      EndIf
    EndIf
    ProcedureReturn ix
  EndIf

  ; Extreme tails: use exact log-factorial ratio (avoids huge multiplicative loops)
  If k >= btpeKThreshold
    If v <= 0.0
      ProcedureReturn -1
    EndIf
    alv = Log(v)
    logRatio = btpeLogRatioConst - btpeLogFact(ix) - btpeLogFact(n - ix)
    If alv > logRatio
      ProcedureReturn -1
    EndIf
    ProcedureReturn ix
  EndIf

  ; Squeezing bounds on log(f(x))
  amaxp = (k / btpeXnpq) * ((k * (k / 3.0 + 0.625) + 0.1666666666666) / btpeXnpq + 0.5)
  ynorm = -(k * k) / (2.0 * btpeXnpq)

  If v <= 0.0
    ProcedureReturn -1
  EndIf
  alv = Log(v)

  If alv < ynorm - amaxp
    ProcedureReturn ix
  EndIf
  If alv > ynorm + amaxp
    ProcedureReturn -1
  EndIf

  ; Final acceptance using exact log-factorial ratio:
  ; log( C(n,ix) / C(n,m) )  (the 2^-n term cancels for p=q=0.5)
  logRatio = btpeLogRatioConst - btpeLogFact(ix) - btpeLogFact(n - ix)
  If alv > logRatio
    ProcedureReturn -1
  EndIf

  ProcedureReturn ix
EndProcedure

Procedure.i BinomialHeads_BTPE_Exact(n.i, threadIndex.i, sigma.d)
  If n <= #SMALL_BINOMIAL : ProcedureReturn BinomialHeads_BTRD_Exact(n, threadIndex) : EndIf
  Protected a.q = perThreadRngState(threadIndex), b.q = BinomialPartner(threadIndex)
  Protected mixWord.q, gridPoint.q, u.d, v.d, heads.i
  Repeat
    DrawOpen(a, b, u)
    DrawOpen(a, b, v)
    u * btpeParameterP4
    If u <= btpeParameterP1
      heads = Int(btpeModeXm - btpeParameterP1 * v + u)
    Else
      heads = BtpeOuter(n, u, v)
    EndIf
  Until heads >= 0 And heads <= n
  perThreadRngState(threadIndex) = a
  BinomialPartner(threadIndex) = b
  ProcedureReturn heads
EndProcedure

; x64 / SSE2. Keep both state words in volatile registers, rotate with
; ROL and generate two coordinates without any spare-word branches.
; The multiply/subtract/add order matches PureBasic exactly (no FMA).
Procedure.i BinomialHeads_BTPE_ASM(n.i, threadIndex.i)
  If n <= #SMALL_BINOMIAL : ProcedureReturn BinomialHeads_BTRD_Exact(n, threadIndex) : EndIf
  Protected address.i = @perThreadRngState(threadIndex), params.i = @btpeFast
  Protected u.d, v.d, heads.i
  Repeat
    !mov r8, [p.v_address]
    !mov r9, [p.v_params]
    !mov rax, [r8]
    !mov rdx, [r8+8]
    !lea r10, [rax+rdx]
    !rol r10, 17
    !add r10, rax
    !xor rdx, rax
    !rol rax, 49
    !mov rcx, rdx
    !shl rcx, 21
    !xor rax, rdx
    !rol rdx, 28
    !xor rax, rcx
    !shr r10, 12
    !cvtsi2sd xmm0, r10
    !addsd xmm0, [r9]
    !mulsd xmm0, [r9+8]
    !lea r11, [rax+rdx]
    !rol r11, 17
    !add r11, rax
    !xor rdx, rax
    !rol rax, 49
    !mov rcx, rdx
    !shl rcx, 21
    !xor rax, rdx
    !rol rdx, 28
    !xor rax, rcx
    !mov [r8], rax
    !mov [r8+8], rdx
    !shr r11, 12
    !cvtsi2sd xmm1, r11
    !addsd xmm1, [r9]
    !mulsd xmm1, [r9+8]
    !mulsd xmm0, [r9+24]
    !movsd xmm2, [r9+16]
    !comisd xmm0, xmm2
    !ja coinflip_btpe_outer
    !mulsd xmm1, xmm2
    !movsd xmm3, [r9+32]
    !subsd xmm3, xmm1
    !addsd xmm3, xmm0
    !cvttsd2si rax, xmm3
    !mov [p.v_heads], rax
    !jmp coinflip_btpe_test
    !coinflip_btpe_outer:
    !movsd [p.v_u], xmm0
    !movsd [p.v_v], xmm1
    heads = BtpeOuter(n, u, v)
    !coinflip_btpe_test:
  Until heads >= 0 And heads <= n
  ProcedureReturn heads
EndProcedure

; =============================================================================
; BINOMIAL (EXACT) - BTRD (Hormann transformed rejection / decomposition)
; =============================================================================
; This is a direct port of the BTRD algorithm as implemented in Boost.
; Exact Binomial(t, p) generator. This program uses p=0.5,
; but the code keeps the p<=0.5 symmetry so it stays correct if extended later.
;
; References:
; - Wolfgang Hormann (1993), "The generation of binomial random variates"
; - Boost: boost/random/binomial_distribution.hpp
;
; Notes:
; - For small mean (m < 11), fall back to direct Bernoulli counting. This is exact,
;   simple, and only used for very small problems.
; - Uses the same 52-bit open draws as BTPE.

#BTRD_FC_TABLE0 = 0.08106146679532726
#BTRD_FC_TABLE1 = 0.04134069595540929
#BTRD_FC_TABLE2 = 0.02767792568499834
#BTRD_FC_TABLE3 = 0.02079067210376509
#BTRD_FC_TABLE4 = 0.01664469118982119
#BTRD_FC_TABLE5 = 0.01387612882307075
#BTRD_FC_TABLE6 = 0.01189670994589177
#BTRD_FC_TABLE7 = 0.01041126526197209
#BTRD_FC_TABLE8 = 0.009255462182712733
#BTRD_FC_TABLE9 = 0.008330563433362871

; Correction factor for Stirling approximation of log(k!)
Procedure.d BTRD_Fc(k.i)
  Protected.d ikp1, t
  Select k
    Case 0 : ProcedureReturn #BTRD_FC_TABLE0
    Case 1 : ProcedureReturn #BTRD_FC_TABLE1
    Case 2 : ProcedureReturn #BTRD_FC_TABLE2
    Case 3 : ProcedureReturn #BTRD_FC_TABLE3
    Case 4 : ProcedureReturn #BTRD_FC_TABLE4
    Case 5 : ProcedureReturn #BTRD_FC_TABLE5
    Case 6 : ProcedureReturn #BTRD_FC_TABLE6
    Case 7 : ProcedureReturn #BTRD_FC_TABLE7
    Case 8 : ProcedureReturn #BTRD_FC_TABLE8
    Case 9 : ProcedureReturn #BTRD_FC_TABLE9
  EndSelect

  ikp1 = 1.0 / (k + 1.0)
  t = (1.0/12.0 - (1.0/360.0 - (1.0/1260.0) * (ikp1*ikp1)) * (ikp1*ikp1)) * ikp1
  ProcedureReturn t
EndProcedure

Procedure InitBinomialHalf_BTRD(n.i)
  ; p is fixed to 0.5 for this simulator
  Protected.d p, q, spq
  Protected.d sqrt_npq

  If btrdTablesMutex = 0
    btrdTablesMutex = CreateMutex()
  EndIf

  LockMutex(btrdTablesMutex)
  If btrdTablesInitialized = 0 Or btrdParamN <> n

    p = 0.5
    q = 1.0 - p

    btrdParamP = p
    btrdIsFlipped = 0

    ; Mode m = floor((t+1)*p)
    btrdModeM = Round((n + 1.0) * p, #PB_Round_Down)

    ; BTRD is safe when n*p >= 10. Boost uses m < 11 as the small-mean cutoff.
    ; Keep that cutoff and use direct Bernoulli counting in that case.
    ; (Exact, and only used when the mean is tiny.)
    If btrdModeM < 11
      btrd_r = 0.0 : btrd_nr = 0.0 : btrd_npq = 0.0
      btrd_a = 0.0 : btrd_b = 0.0 : btrd_c = 0.0
      btrd_alpha = 0.0 : btrd_vr = 0.0 : btrd_urvr = 0.0
    Else
      btrd_r  = p / (1.0 - p)
      btrd_nr = (n + 1.0) * btrd_r
      btrd_npq = n * p * (1.0 - p)

      sqrt_npq = Sqr(btrd_npq)
      btrd_b = 1.15 + 2.53 * sqrt_npq
      btrd_a = -0.0873 + 0.0248 * btrd_b + 0.01 * p
      btrd_c = n * p + 0.5
      btrd_alpha = (2.83 + 5.1 / btrd_b) * sqrt_npq
      btrd_vr = 0.92 - 4.2 / btrd_b
      btrd_urvr = 0.86 * btrd_vr
    EndIf

    btrdParamN = n
    btrdTablesInitialized = 1
  EndIf
  UnlockMutex(btrdTablesMutex)
EndProcedure

Procedure.i BinomialHeads_BTRD_Exact(n.i, threadIndex.i)
  ; Exact Binomial(n, 0.5) via BTRD (Hormann).
  ; Keep the two random state words local until acceptance.
  If btrdTablesInitialized = 0 Or btrdParamN <> n
    InitBinomialHalf_BTRD(n)
  EndIf

  Protected xst.q, partner.q, mixWord.q, gridPoint.q
  Protected.d u, v, us, km, rho, tval, h, f
  Protected k.i, i.i, nm.i, nk.i
  Protected.d absu, denom, vk
  Protected result.i

  xst = perThreadRngState(threadIndex)
  partner = BinomialPartner(threadIndex)

  ; Small-mean fallback (exact, but only used when mean is tiny):
  ; Direct Bernoulli counting is simplest and stays exact.
  If btrdModeM < 11
    result = 0
    For i = 1 To n
      ; u in (0,1)
      DrawOpen(xst, partner, u)
      If u < btrdParamP
        result + 1
      EndIf
    Next
    Goto btrd_done
  EndIf

btrd_loop:
  ; v = U(0,1)
  DrawOpen(xst, partner, v)

  If v <= btrd_urvr
    u = v / btrd_vr - 0.43
    denom = 0.5 - Abs(u)
    If denom <= 0.0
      Goto btrd_loop
    EndIf
    k = Round(( (2.0 * btrd_a / denom + btrd_b) * u + btrd_c ), #PB_Round_Down)
    If k < 0 Or k > n
      Goto btrd_loop
    EndIf
    result = k
    Goto btrd_done
  EndIf

  If v >= btrd_vr
    ; u = U01 - 0.5
    DrawOpen(xst, partner, u)
    u - 0.5
  Else
    u = v / btrd_vr - 0.93
    If u < 0.0
      u = -0.5 - u
    Else
      u = 0.5 - u
    EndIf
    ; v = U01 * v_r
    DrawOpen(xst, partner, v)
    v * btrd_vr
  EndIf

  us = 0.5 - Abs(u)
  If us <= 0.0
    Goto btrd_loop
  EndIf

  k = Round(( (2.0 * btrd_a / us + btrd_b) * u + btrd_c ), #PB_Round_Down)
  If k < 0 Or k > n
    Goto btrd_loop
  EndIf

  v = v * btrd_alpha / (btrd_a / (us*us) + btrd_b)

  km = Abs(k - btrdModeM)

  If km <= 15.0
    f = 1.0
    If btrdModeM < k
      i = btrdModeM
      Repeat
        i + 1
        f * (btrd_nr / i - btrd_r)
      Until i = k
    ElseIf btrdModeM > k
      i = k
      Repeat
        i + 1
        v * (btrd_nr / i - btrd_r)
      Until i = btrdModeM
    EndIf
    If v <= f
      result = k
      Goto btrd_done
    Else
      Goto btrd_loop
    EndIf
  EndIf

  ; Final acceptance/rejection
  If v <= 0.0
    Goto btrd_loop
  EndIf
  vk = Log(v)

  rho = (km / btrd_npq) * ( (( (km/3.0 + 0.625) * km + (1.0/6.0) ) / btrd_npq) + 0.5 )
  tval = -(km * km) / (2.0 * btrd_npq)

  If vk < tval - rho
    result = k
    Goto btrd_done
  EndIf
  If vk > tval + rho
    Goto btrd_loop
  EndIf

  nm = n - btrdModeM + 1
  h = (btrdModeM + 0.5) * Log( (btrdModeM + 1.0) / (btrd_r * nm) ) + BTRD_Fc(btrdModeM) + BTRD_Fc(n - btrdModeM)

  nk = n - k + 1
  If vk <= h + (n + 1.0) * Log(nm / nk) + (k + 0.5) * Log( (nk * btrd_r) / (k + 1.0) ) - BTRD_Fc(k) - BTRD_Fc(n - k)
    result = k
    Goto btrd_done
  EndIf

  Goto btrd_loop

btrd_done:
  perThreadRngState(threadIndex) = xst
  BinomialPartner(threadIndex) = partner
  ProcedureReturn result
EndProcedure

; =============================================================================
; BINOMIAL (EXACT) - CPython random.binomialvariate (BG + BTRS)
; =============================================================================
; Ported (algorithmically) from CPython Lib/random.py.
; - For n*p < 10: BG (geometric method) -- O(n*p) expected time.
; - Else: BTRS (transformed rejection with squeeze) by Hormann.
;
; In this simulator p is fixed at 0.5, so symmetry is usually a no-op, but
; keep it for completeness.

#LOG2_D = 0.6931471805599453

Procedure.i InitBinomialHalf_CPython(n.i)
  If n >= 20 And Not PrepareLogFactorials(n) : ProcedureReturn #False : EndIf
  ; p fixed to 0.5
  Protected.d p, q

  If cpyTablesMutex = 0
    cpyTablesMutex = CreateMutex()
  EndIf

  LockMutex(cpyTablesMutex)
  If cpyTablesInitialized = 0 Or cpyParamN <> n

    p = 0.5
    q = 1.0 - p

    cpyParamP = p
    cpyIsFlipped = 0

    ; Precompute constants used by CPython's BTRS branch.
    cpy_spq = Sqr(n * p * q)
    cpy_b = 1.15 + 2.53 * cpy_spq
    cpy_a = -0.0873 + 0.0248 * cpy_b + 0.01 * p
    cpy_c = n * p + 0.5
    cpy_vr = 0.92 - 4.2 / cpy_b

    cpy_alpha = (2.83 + 5.1 / cpy_b) * cpy_spq
    cpy_lpq = Log(p / q)

    cpyModeM = Round((n + 1.0) * p, #PB_Round_Down)
    If n >= 20
      cpy_h = btpeLogFact(cpyModeM) + btpeLogFact(n - cpyModeM)
    EndIf
    ; BG method constant: c = log2(1-p)
    cpyLog2_1mp = Log(1.0 - p) / #LOG2_D

    cpyParamN = n
    cpyTablesInitialized = 1
  EndIf
  UnlockMutex(cpyTablesMutex)
  ProcedureReturn #True
EndProcedure

Procedure.i BinomialHeads_CPython_Exact(n.i, threadIndex.i)

  Protected xst.q, partner.q, mixWord.q, gridPoint.q
  Protected.d p, q
  Protected.d u, v, us
  Protected k.i
  Protected setupP.d
  Protected x.i, y.i
  Protected.d cLog2.d

  xst = perThreadRngState(threadIndex)
  partner = BinomialPartner(threadIndex)

  p = cpyParamP
  q = 1.0 - p

  ; Fast path
  If n = 1
    ; u in (0,1)
    DrawOpen(xst, partner, u)
    If u < p
      k = 1
    Else
      k = 0
    EndIf
    Goto cpy_done
  EndIf

  ; BG method when mean is small: n*p < 10
  If (n * p) < 10.0
    x = 0
    y = 0
    cLog2 = cpyLog2_1mp
    If cLog2 = 0.0
      k = 0
      Goto cpy_done
    EndIf
    Repeat
      ; y += floor(log2(U)/c) + 1
      ; U must be in (0,1).
      DrawOpen(xst, partner, u)
      y + Round( ( (Log(u) / #LOG2_D) / cLog2 ), #PB_Round_Down ) + 1
      If y > n
        k = x
        Break
      EndIf
      x + 1
    ForEver
    Goto cpy_done
  EndIf

  ; BTRS (Hormann): transformed rejection with squeeze
cpy_loop:
  ; u = U01 - 0.5
  DrawOpen(xst, partner, u)
  u - 0.5

  us = 0.5 - Abs(u)
  If us <= 0.0
    Goto cpy_loop
  EndIf

  k = Round(( (2.0 * cpy_a / us + cpy_b) * u + cpy_c ), #PB_Round_Down)
  If k < 0 Or k > n
    Goto cpy_loop
  EndIf

  ; v = U01
  DrawOpen(xst, partner, v)

  If us >= 0.07 And v <= cpy_vr
    Goto cpy_accept
  EndIf

  v = v * cpy_alpha / (cpy_a / (us*us) + cpy_b)
  If v <= 0.0
    Goto cpy_loop
  EndIf

  ; Acceptance-rejection test:
  ; CPython compares log(v) to the log of the rescaled binomial distribution.
  ; Use precomputed log-factorials (exact for integer inputs).
  If Log(v) <= cpy_h - btpeLogFact(k) - btpeLogFact(n - k) + (k - cpyModeM) * cpy_lpq
    Goto cpy_accept
  EndIf

  Goto cpy_loop

cpy_accept:
  ; Symmetry (kept for completeness)
  If cpyIsFlipped
    k = n - k
  EndIf

cpy_done:
  perThreadRngState(threadIndex) = xst
  BinomialPartner(threadIndex) = partner
  ProcedureReturn k
EndProcedure

; =============================================================================
; Kernel selection helper (applies #FORCE_KERNEL safely)
; =============================================================================
Procedure SetKernelModeFromForce()
  Shared configuredKernelPolicy
  Shared detectedSupportsAVX.i, detectedSupportsAVX2.i, detectedSupportsAVX512.i, detectedSupportsPOPCNT.i

  Protected detected.i

  detected = IsAVXSupported()
  kernelSelectionSuffix = ""
  kernelSelectionWarning = ""

  Select configuredKernelPolicy

    Case 5
      activeKernelSupportLevel = detected
      kernelSelectionSuffix = " (auto)"

    Case 4
      If detectedSupportsAVX512
        activeKernelSupportLevel = 4
        kernelSelectionSuffix = " (forced AVX-512)"
      Else
        activeKernelSupportLevel = detected
        kernelSelectionSuffix = " (forced AVX-512 unavailable -> auto)"
        kernelSelectionWarning = "Kernel note: forced AVX-512 unavailable; auto level " + Str(detected) + "."
      EndIf

    Case 3
      If detectedSupportsAVX2
        activeKernelSupportLevel = 3
        kernelSelectionSuffix = " (forced AVX2)"
      Else
        activeKernelSupportLevel = detected
        kernelSelectionSuffix = " (forced AVX2 unavailable -> auto)"
        kernelSelectionWarning = "Kernel note: forced AVX2 unavailable; auto level " + Str(detected) + "."
      EndIf

    Case 2
      If detectedSupportsAVX
        activeKernelSupportLevel = 2
        kernelSelectionSuffix = " (forced AVX)"
      Else
        activeKernelSupportLevel = detected
        kernelSelectionSuffix = " (forced AVX unavailable -> auto)"
        kernelSelectionWarning = "Kernel note: forced AVX unavailable; auto level " + Str(detected) + "."
      EndIf

    Case 1
      If detectedSupportsPOPCNT
        activeKernelSupportLevel = 1
        kernelSelectionSuffix = " (forced POPCNT)"
      Else
        activeKernelSupportLevel = detected
        kernelSelectionSuffix = " (forced POPCNT unavailable -> auto)"
        kernelSelectionWarning = "Kernel note: forced POPCNT unavailable; auto level " + Str(detected) + "."
      EndIf

    Default
      activeKernelSupportLevel = 0
      kernelSelectionSuffix = " (forced SWAR)"

  EndSelect

EndProcedure

; =============================================================================
; Buffered binary output
; =============================================================================
; File capacity is calculated in whole samples. Count * bits can overflow a
; signed 64-bit integer even when the resulting number of bytes fits.
#PACK_MAGIC = $00314B4341504643    ; CFPACK1 followed by NUL
#PACK_HEADER = 24
; Positive widths are fixed byte counts. Zero denotes the original CFPACK1.
#Adaptive = -1
#DirectWords = -2
#RICE_MAGIC = $0031454349524643    ; CFRICE1 followed by NUL
#WORD_MAGIC = $003144524F574643    ; CFWORD1 followed by NUL
#RICE_BLOCK = 1024
#WORD_ESCAPE = 65535
#DISK_CHUNK = 8388608

Structure SaveVolume
  folder.s
  root.s
  fs.s
  serial.l
  cluster.q
  available.q
  reserve.q
  ceiling.q
  budget.q
EndStructure

Global saveDisk.SaveVolume
Global uiSaveSamples.q
Global outputWritten.q, outputIssue.s, outputBits.i, packedPending.i, packedWord.q

; These fields belong to the single writer under fileMutex.
Global Dim riceRemainder.l(#RICE_BLOCK - 1)
Global riceCount.i, encodedSamples.q, encodedBytes.q

Procedure.i SampleBits(width.i, flips.q)
  If width = #DirectWords : ProcedureReturn 16 : EndIf
  If width > 0 : ProcedureReturn width * 8 : EndIf
  ; |2H - N| has the parity of N, so the low bit is redundant.
  Protected value.q = flips >> 1, bits.i = 1
  While value > 1
    value >> 1
    bits + 1
  Wend
  ProcedureReturn bits
EndProcedure

Procedure.i HeaderBytes(width.i)
  If width <= 0 : ProcedureReturn #PACK_HEADER : EndIf
  If width = 4 : ProcedureReturn #DATA_HEADER : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.q SavedBytes(samples.q, bits.i, header.i)
  If samples < 0 Or bits < 1 Or bits > 48 : ProcedureReturn -1 : EndIf
  Protected extra.i = header + ((samples % 8) * bits + 7) / 8
  If (samples / 8) > (#MAX_COUNT - extra) / bits : ProcedureReturn -1 : EndIf
  ProcedureReturn (samples / 8) * bits + extra
EndProcedure

Procedure.q SampleCapacity(bytes.q, bits.i, header.i)
  If bytes <= header Or bits < 1 Or bits > 48 : ProcedureReturn 0 : EndIf
  bytes - header
  If bytes / bits > #MAX_COUNT / 8 : ProcedureReturn #MAX_COUNT - 1 : EndIf
  Protected samples.q = (bytes / bits) * 8 + ((bytes % bits) * 8) / bits
  If samples = #MAX_COUNT : samples - 1 : EndIf
  ProcedureReturn samples
EndProcedure

; Fixed planning and clock stops both use the worst case, never a forecast.
; A block can always fall back to its original bit width. Each block has
; one control byte, and only the last one can end in a partial byte.
Procedure.i LimitBits(width.i, flips.q)
  If width = #DirectWords And (flips >> 1) >= #WORD_ESCAPE : ProcedureReturn 48 : EndIf
  ProcedureReturn SampleBits(width, flips)
EndProcedure

Procedure.q MaxFileBytes(samples.q, width.i, flips.q)
  Protected size.q = SavedBytes(samples, LimitBits(width, flips), HeaderBytes(width))
  If width = #Adaptive And samples > 0
    Protected blocks.q = 1 + (samples - 1) / #RICE_BLOCK
    If size < 0 Or size > #MAX_COUNT - blocks : ProcedureReturn -1 : EndIf
    size + blocks
  EndIf
  ProcedureReturn size
EndProcedure

Procedure.q OutputCapacity(bytes.q, width.i, flips.q)
  Protected bits.i = LimitBits(width, flips)
  If width <> #Adaptive : ProcedureReturn SampleCapacity(bytes, bits, HeaderBytes(width)) : EndIf
  If bytes <= #PACK_HEADER : ProcedureReturn 0 : EndIf
  bytes - #PACK_HEADER
  Protected stride.i = 1 + (#RICE_BLOCK / 8) * bits
  Protected blocks.q = bytes / stride, tail.i = bytes % stride
  If blocks >= #MAX_COUNT / #RICE_BLOCK : ProcedureReturn #MAX_COUNT - 1 : EndIf
  ProcedureReturn blocks * #RICE_BLOCK + SampleCapacity(tail, bits, 1)
EndProcedure

; The typical Rice length is k+1 plus the mean quotient. For fair flips
; the mean distance is about sigma * sqrt(2/pi). Integrate the half-normal
; density in uniform steps for the estimate only. No simulation uses it.
Procedure.q TypicalFileBytes(samples.q, width.i, flips.q)
  If width <> #Adaptive : ProcedureReturn SavedBytes(samples, SampleBits(width, flips), HeaderBytes(width)) : EndIf
  Protected limit.q = MaxFileBytes(samples, width, flips)
  If limit < 0 Or flips < 2 Or samples <= 0 : ProcedureReturn limit : EndIf
  Protected sigma.d = Sqr(flips) * 0.5, avg.i = Int(sigma * 0.79788456), k.i
  While avg > 1 : avg >> 1 : k + 1 : Wend
  Protected i.i, x.d, weight.d, mass.d, cost.d, stride.i = 1 << k
  For i = 0 To 511
    x = (i + 0.5) / 64.0
    weight = Exp(-0.5 * x * x)
    mass + weight
    cost + weight * Int((sigma * x) / stride)
  Next
  Protected blocks.q = 1 + (samples - 1) / #RICE_BLOCK
  Protected estimate.d = #PACK_HEADER + blocks * 1.5 + samples * ((k + 1 + cost / mass) / 8.0)
  If estimate >= limit : ProcedureReturn limit : EndIf
  ProcedureReturn Round(estimate, #PB_Round_Up)
EndProcedure

; .cfcomp can carry either the original fixed stream or adaptive blocks.
; Compare predicted payloads at this sample size, including block overhead.
; Use a full block for a timed job with no speed measurement yet.
Procedure.i PreferredWidth(width.i, flips.q, samples.q)
  If width <> #Adaptive Or flips <= 0 : ProcedureReturn width : EndIf
  If samples < 1 : samples = #RICE_BLOCK : EndIf
  Protected plain.q = SavedBytes(samples, SampleBits(0, flips), #PACK_HEADER)
  Protected adaptive.q = TypicalFileBytes(samples, #Adaptive, flips)
  If plain >= 0 And (adaptive < 0 Or plain <= adaptive) : ProcedureReturn 0 : EndIf
  ProcedureReturn #Adaptive
EndProcedure

; Limits are for one regular file, never a promise of available space.
; Use a conservative bound for NTFS, including its 64 KiB end allowance.
; Btrfs, XFS, APFS and HFS+ also meet the signed file-offset ceiling.
Procedure.q SingleFileLimit(fs.s, unit.q)
  Select UCase(fs)
    Case "FAT", "FAT12", "FAT16", "FAT32", "VFAT", "MSDOS"
      ProcedureReturn $FFFFFFFF
    Case "NTFS"
      If unit < 512 Or unit > 2097152 : ProcedureReturn 0 : EndIf
      ProcedureReturn ($100000000 * unit) - 65536
    Case "REFS"
      ; Restrict older Windows drivers to the documented cluster bound.
      If unit < 512 Or unit > 2097152 : ProcedureReturn 0 : EndIf
      ProcedureReturn $FFFFFFFF * unit
    Case "EXT4"
      If unit < 1024 Or unit > 65536 : ProcedureReturn 0 : EndIf
      ; Bound an extents file by its logical block range.
      ProcedureReturn ($100000000 * unit) - unit
    Case "EXFAT", "BTRFS", "XFS", "APFS", "HFS+", "HFSX", "HFSPLUS"
      ProcedureReturn #MAX_COUNT
  EndSelect
  ProcedureReturn 0
EndProcedure

Procedure SetStorageBudget(*disk.SaveVolume, capacity.q)
  ; Leave 5% on small volumes and at most 8 GiB on large ones.
  *disk\reserve = capacity / 20
  If *disk\reserve < 67108864 : *disk\reserve = 67108864 : EndIf
  If *disk\reserve > 8589934592 : *disk\reserve = 8589934592 : EndIf
  *disk\budget = 0
  If *disk\available <= *disk\reserve Or *disk\cluster <= 0 : ProcedureReturn : EndIf
  *disk\budget = ((*disk\available - *disk\reserve) / *disk\cluster) * *disk\cluster
  If *disk\budget > *disk\ceiling : *disk\budget = *disk\ceiling : EndIf
EndProcedure

CompilerIf #PB_Compiler_OS = #PB_OS_Windows
  Import "kernel32.lib"
    ResolveStoragePath.l(handle.i, *path, length.l, flags.l) As "GetFinalPathNameByHandleW"
    FindStorageMount.l(*path, *root, length.l) As "GetVolumePathNameW"
  EndImport

  Procedure.s FullOutputPath(path.s)
    Protected full.s = Space(1024)
    Protected n.i = GetFullPathName_(path, 1024, @full, 0)
    If n < 1 Or n >= 260 : ProcedureReturn "" : EndIf
    full = PeekS(@full)
    If Left(full, 2) = "\\" Or Mid(full, 2, 2) <> ":\" Or FindString(full, ":", 3)
      ProcedureReturn ""
    EndIf
    ProcedureReturn full
  EndProcedure

  Procedure.s PhysicalSavePath(handle.i)
    Protected buf.s = Space(1024)
    Protected n.i = ResolveStoragePath(handle, @buf, 1024, 0)
    If n < 1 Or n >= 1024 : ProcedureReturn "" : EndIf
    buf = PeekS(@buf)
    If Left(buf, 4) = "\\?\" And Mid(buf, 6, 2) = ":\" : ProcedureReturn Mid(buf, 5) : EndIf
    ProcedureReturn ""
  EndProcedure

  Procedure.s InspectSaveVolume(path.s, *disk.SaveVolume)
    Protected full.s = FullOutputPath(path), folder.s, fs.s = Space(256), root.s = Space(1024)
    Protected handle.i, sectors.l, sectorBytes.l, capacity.q, flags.l
    Protected inaccessible.s = "Cannot verify the save folder. Choose an accessible local folder."
    Protected remote.s = "Choose a local drive. Coinflip cannot verify the file limit behind a network share."
    ClearStructure(*disk, SaveVolume)
    If Left(path, 2) = "\\" : ProcedureReturn remote : EndIf
    If full = "" : ProcedureReturn "Choose a shorter local file path without an alternate stream." : EndIf
    folder = GetPathPart(full)
    If Len(folder) > 245 : ProcedureReturn "Choose a shorter folder path for the temporary file." : EndIf
    If GetDriveType_(Left(full, 3)) = #DRIVE_REMOTE : ProcedureReturn remote : EndIf

    ; Resolve junctions and symbolic links. The drive shown in the text
    ; field is not necessarily the drive that will receive the data.
    handle = CreateFile_(folder, 0, 7, 0, #OPEN_EXISTING, $02000000, 0)
    If handle = #INVALID_HANDLE_VALUE : ProcedureReturn inaccessible : EndIf
    folder = PhysicalSavePath(handle)
    CloseHandle_(handle)
    If folder = "" : ProcedureReturn inaccessible : EndIf
    If Right(folder, 1) <> "\" : folder + "\" : EndIf
    If Not FindStorageMount(@folder, @root, 1024) : ProcedureReturn inaccessible : EndIf
    root = PeekS(@root)
    If GetDriveType_(root) = #DRIVE_REMOTE : ProcedureReturn remote : EndIf
    If Not GetVolumeInformation_(root, 0, 0, @*disk\serial, 0, @flags, @fs, 256) : ProcedureReturn inaccessible : EndIf
    If flags & $80000 : ProcedureReturn "The selected volume is read-only." : EndIf
    If Not GetDiskFreeSpace_(root, @sectors, @sectorBytes, 0, 0) : ProcedureReturn inaccessible : EndIf
    If Not GetDiskFreeSpaceEx_(folder, @*disk\available, @capacity, 0) : ProcedureReturn inaccessible : EndIf
    *disk\folder = folder
    *disk\root = root
    *disk\fs = UCase(PeekS(@fs))
    *disk\cluster = sectors * sectorBytes
    *disk\ceiling = SingleFileLimit(*disk\fs, *disk\cluster)
    If *disk\ceiling <= 0 Or *disk\available < 0 Or capacity <= 0
      ProcedureReturn "Cannot verify the file limit for " + *disk\fs + ". Choose a different drive."
    EndIf
    SetStorageBudget(*disk, capacity)
    ProcedureReturn ""
  EndProcedure
CompilerEndIf

Procedure.i CheckWriteSpace(bytes.i)
  Protected available.q, serial.l
  If bytes <= 0 Or outputWritten > saveDisk\budget - bytes : ProcedureReturn #False : EndIf
  If Not GetVolumeInformation_(saveDisk\root, 0, 0, @serial, 0, 0, 0, 0) Or serial <> saveDisk\serial
    ProcedureReturn #False
  EndIf
  If Not GetDiskFreeSpaceEx_(saveDisk\folder, @available, 0, 0) : ProcedureReturn #False : EndIf
  ; The last allocated cluster may still have room for part of this write.
  Protected tail.q = outputWritten % saveDisk\cluster, allocated.q = bytes
  If tail : allocated - (saveDisk\cluster - tail) : EndIf
  If allocated < 0 : allocated = 0 : EndIf
  allocated = ((allocated + saveDisk\cluster - 1) / saveDisk\cluster) * saveDisk\cluster
  ProcedureReturn Bool(available >= saveDisk\reserve And available - saveDisk\reserve >= allocated)
EndProcedure

Procedure StopFileWrite(message.s)
  ; Called under fileMutex. Do not take ioMutex or show a dialog here.
  outputIssue = message
  outputFailed = #True
  stopRequested = #True
EndProcedure

Procedure FlushBuffer()
  Protected offset.i, bytes.i
  While offset < outputBytesUsed And Not outputFailed
    bytes = outputBytesUsed - offset
    If bytes > #DISK_CHUNK : bytes = #DISK_CHUNK : EndIf
    If Not CheckWriteSpace(bytes)
      StopFileWrite("Saving stopped. The drive changed, its limit was reached or free space fell below the reserve.")
    ElseIf WriteData(outputFile, *outputBuffer + offset, bytes) <> bytes
      StopFileWrite("The drive could not accept the complete write.")
    Else
      outputWritten + bytes
      offset + bytes
    EndIf
  Wend
  outputBytesUsed = 0
EndProcedure

; One block, least significant bit first. Pick k from this block's mean.
; Code a quotient as q zeroes and a one, followed by k remainder bits.
; A very long unary code or a poor compression ratio selects raw bits
; instead. Even a block of all heads fits the preflight size bound.
Procedure.i EncodeRiceBlock(*src, count.i, bits.i, *dest)
  Protected i.i, sum.q, k.i, mask.q, x.q, q.i, word.q, used.i, pos.i, length.i
  Protected raw.i, occupied.q, fixedBits.i = 1
  For i = 0 To count - 1
    x = PeekL(*src + 4 * i) >> 1
    sum + x : occupied | x
  Next
  ; OR gives the highest occupied bit, including a single extreme value.
  While occupied > 1 : occupied >> 1 : fixedBits + 1 : Wend
  raw = 1 + (count * fixedBits + 7) / 8
  sum / count
  While sum > 1 : sum >> 1 : k + 1 : Wend
  If k + 1 < fixedBits
    PokeA(*dest, k)
    mask = (1 << k) - 1
    pos = 1
    For i = 0 To count - 1
      x = PeekL(*src + 4 * i) >> 1
      q = x >> k
      length = k + 1 + q
      If length > 32 : Break : EndIf
      word | ((((x & mask) << 1) | 1) << (used + q))
      used + length
      If used >= 32
        If pos + 4 > raw : Break : EndIf
        PokeL(*dest + pos, word)
        word >> 32 : used - 32 : pos + 4
      EndIf
    Next
    If i = count And pos + (used + 7) / 8 < raw
      If used : CopyMemory(@word, *dest + pos, (used + 7) / 8) : EndIf
      ProcedureReturn pos + (used + 7) / 8
    EndIf
  EndIf

  bits = fixedBits
  PokeA(*dest, 128 + bits)
  pos = 1 : word = 0 : used = 0
  For i = 0 To count - 1
    x = PeekL(*src + 4 * i) >> 1
    word | (x << used)
    used + bits
    If used >= 32
      PokeL(*dest + pos, word)
      word >> 32 : used - 32 : pos + 4
    EndIf
  Next
  If used : CopyMemory(@word, *dest + pos, (used + 7) / 8) : EndIf
  ProcedureReturn raw
EndProcedure

Procedure AppendRiceBlock(*src, count.i)
  If outputBytesUsed + 1 + #RICE_BLOCK * 4 > configuredOutputBufferSizeBytes : FlushBuffer() : EndIf
  If outputFailed : ProcedureReturn : EndIf
  Protected size.i = EncodeRiceBlock(*src, count, outputBits, *outputBuffer + outputBytesUsed)
  outputBytesUsed + size
  encodedBytes + size
  encodedSamples + count
EndProcedure

; Block boundaries are independent of worker count, batch size and Stop.
; Pass full blocks straight through. Keep only one partial block.
Procedure StoreAdaptive(*src, count.i)
  Protected take.i
  While count > 0 And Not outputFailed
    If riceCount = 0 And count >= #RICE_BLOCK
      AppendRiceBlock(*src, #RICE_BLOCK)
      take = #RICE_BLOCK
    Else
      take = #RICE_BLOCK - riceCount
      If count < take : take = count : EndIf
      CopyMemory(*src, @riceRemainder(riceCount), 4 * take)
      riceCount + take
      If riceCount = #RICE_BLOCK
        AppendRiceBlock(@riceRemainder(), riceCount)
        riceCount = 0
      EndIf
    EndIf
    count - take : *src + 4 * take
  Wend
EndProcedure

; Normally one unsigned word per sample. The reserved word is followed
; by the complete 32-bit distance so a rare record cannot be clipped.
Procedure StoreDirectWords(*src, count.i)
  Protected i.i, v.i, start.i
  If outputBytesUsed + count * 6 > configuredOutputBufferSizeBytes : FlushBuffer() : EndIf
  If outputFailed : ProcedureReturn : EndIf
  start = outputBytesUsed
  For i = 0 To count - 1
    v = PeekL(*src + i * 4) >> 1
    If v < #WORD_ESCAPE
      PokeU(*outputBuffer + outputBytesUsed, v)
    Else
      PokeU(*outputBuffer + outputBytesUsed, #WORD_ESCAPE)
      PokeL(*outputBuffer + outputBytesUsed + 2, v)
      outputBytesUsed + 4
    EndIf
    outputBytesUsed + 2
  Next
  encodedBytes + outputBytesUsed - start
  encodedSamples + count
EndProcedure

; The largest worker batch contains 65,535 values. Even all extended
; records fit the minimum 1 MiB output buffer.
Procedure StoreBatch(*values, count.i)
  Protected bytes.i = count * outputSampleBytes, i.i, word.q, used.i
  If outputFailed Or count <= 0 : ProcedureReturn : EndIf
  If outputSampleBytes = #Adaptive : StoreAdaptive(*values, count) : ProcedureReturn : EndIf
  If outputSampleBytes = #DirectWords : StoreDirectWords(*values, count) : ProcedureReturn : EndIf
  If outputBytesUsed + count * 4 + 4 > configuredOutputBufferSizeBytes : FlushBuffer() : EndIf
  If outputFailed : ProcedureReturn : EndIf
  If outputSampleBytes
    CopyMemory(*values, *outputBuffer + outputBytesUsed, bytes)
    outputBytesUsed + bytes
  Else
    word = packedWord : used = packedPending
    For i = 0 To count - 1
      word | ((PeekL(*values + i * 4) >> 1) << used)
      used + outputBits
      If used >= 32
        PokeL(*outputBuffer + outputBytesUsed, word)
        outputBytesUsed + 4
        word >> 32 : used - 32
      EndIf
    Next
    packedWord = word : packedPending = used
  EndIf
EndProcedure

; =============================================================================
; Small helpers
; =============================================================================
Procedure.i MinIntValue(value1.i, value2.i)
  Protected mask.i
  mask = (value1 - value2) >> 63
  ProcedureReturn (value1 & mask) | (value2 & ~mask)
EndProcedure
Procedure.i MaxIntValue(a.i, b.i)
  If a > b : ProcedureReturn a : EndIf
  ProcedureReturn b
EndProcedure

Procedure.s FormatDuration(seconds.d)
  Protected total.q, h.q, m.q, s.q

  If seconds <= 0.0
    ProcedureReturn "000h:00m:00s"
  EndIf

  total = Int(seconds)
  h = total / 3600
  m = (total % 3600) / 60
  s = total % 60

  Protected hours.s = Str(h)
  If h < 100 : hours = RSet(hours, 3, "0") : EndIf
  ProcedureReturn hours + "h:" + RSet(Str(m), 2, "0") + "m:" + RSet(Str(s), 2, "0") + "s"
EndProcedure

; =============================================================================
; Binomial sampling   |   worker-local generator and CLT approximation
; =============================================================================

; Seed mix function to decorrelate thread seeds.
Procedure.q Mix64(x.q)
  x ! ((x >> 33) & #LSR_MASK_33)
  x * $FF51AFD7ED558CCD
  x ! ((x >> 33) & #LSR_MASK_33)
  x * $C4CEB9FE1A85EC53
  x ! ((x >> 33) & #LSR_MASK_33)
  ProcedureReturn x
EndProcedure

Procedure.q InitThreadRngState(base.q, threadIndex.i)
  Protected s.q
  s = base + (threadIndex * $9E3779B97F4A7C15)
  s = Mix64(s)
  If s = 0
    s = $D1B54A32D192ED03
  EndIf
  ProcedureReturn s
EndProcedure

; Approximate Binomial(n,0.5) heads count using CLT normal approximation.
Procedure.i BinomialHeads_CLT_K(n.i, threadIndex.i, sigma.d, k.i, kHalf.d, zScale.d)
  Protected sumU.d
  Protected i.i
  Protected z.d
  Protected headsD.d
  Protected headsI.i

  ; Load and store the CLT state once per sample.
  Protected localX.q = perThreadRngState(threadIndex), draw.q, mantissa.q
  sumU = 0.0
  For i = 1 To k
    CLT_NEXT64(localX, draw)
    mantissa = (draw >> 11) & #LSR_MASK_11
    sumU + mantissa * 1.1102230246251565e-16
  Next
  perThreadRngState(threadIndex) = localX

  z = (sumU - kHalf) * zScale
  headsD = (n * 0.5) + (z * sigma)

  headsI = Int(headsD + 0.5)
  If headsI < 0 : headsI = 0 : EndIf
  If headsI > n : headsI = n : EndIf

  ProcedureReturn headsI
EndProcedure

; =============================================================================
; Kernels (BIT-EXACT mode, full 16-quad blocks only)
; Shared nibble tables for Bit-Exact kernels

; -----------------------------------------------------------------------------
; AVX2 popcount emulation tables (32 bytes each, used with VPSHUFB)
; - AVX2 has no native vector popcount.
; - Emulate popcount by counting low/high nibbles via a 16-entry LUT.
; -----------------------------------------------------------------------------
DataSection
  AVX2_PopcntLUT:
    Data.a 0,1,1,2,1,2,2,3,1,2,2,3,2,3,3,4
    Data.a 0,1,1,2,1,2,2,3,1,2,2,3,2,3,3,4

  AVX2_LowNibbleMask:
    Data.a $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F
    Data.a $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F
EndDataSection

; =============================================================================
; Bit-Exact streams   |   xoshiro256++ 1.0   |   eight lanes per logical worker
; =============================================================================
; Public-domain algorithms by David Blackman and Sebastiano Vigna
;   https://prng.di.unimi.it/xoshiro256plusplus.c
;   https://prng.di.unimi.it/splitmix64.c
;
; A round emits eight 64-bit words. A narrow CPU processes the same lanes in
; several passes. Summing heads in any order preserves the result. Even a short
; final round advances every lane, so the next sample starts in the same state
; on every CPU. This generator is intended for statistical simulation.
;
; Layout used by the assembly below, in bytes from the worker's base pointer
;     0, 64, 128, 192     four rows of eight 64-bit state words (a, b, c, d)
;   256                   final-round masks, one per lane
;   320                   private scratch space for reduction or saved registers
#BIT_LANES         = 8
#BIT_ROUND_BITS    = 512
#BIT_WORKER_QUADS  = 48
Global Dim bitStreams.q(#POOL_MAX_THREADS * #BIT_WORKER_QUADS - 1)

Procedure.q SplitMixNext(*seed.Quad)
  Protected word.q

  *seed\q + $9E3779B97F4A7C15
  word = *seed\q
  word = (word ! ((word >> 30) & $3FFFFFFFF)) * $BF58476D1CE4E5B9
  word = (word ! ((word >> 27) & #LSR_MASK_27)) * $94D049BB133111EB
  ProcedureReturn word ! ((word >> 31) & $1FFFFFFFF)
EndProcedure

; The published jump polynomial advances the state by 2^128 transitions.
; This is done once per stream before releasing the worker pool.
Procedure SeedBitStreams(seed.q, workers.i)
  Protected a.q, b.q, c.q, d.q, shifted.q
  Protected nextA.q, nextB.q, nextC.q, nextD.q
  Protected worker.i, lane.i, slot.i, coefficient.i, bit.i
  Protected Dim jump.q(3)

  jump(0) = $180EC6D33CFD0ABA
  jump(1) = $D5A61266F0C9392C
  jump(2) = $A9582618E03FC9AA
  jump(3) = $39ABDC4529B1661C

  a = SplitMixNext(@seed)
  b = SplitMixNext(@seed)
  c = SplitMixNext(@seed)
  d = SplitMixNext(@seed)

  For worker = 0 To workers - 1
    For lane = 0 To #BIT_LANES - 1
      slot = worker * #BIT_WORKER_QUADS + lane
      bitStreams(slot)      = a
      bitStreams(slot + 8)  = b
      bitStreams(slot + 16) = c
      bitStreams(slot + 24) = d

      nextA = 0
      nextB = 0
      nextC = 0
      nextD = 0
      For coefficient = 0 To 3
        For bit = 0 To 63
          If jump(coefficient) & (1 << bit)
            nextA ! a
            nextB ! b
            nextC ! c
            nextD ! d
          EndIf
          shifted = b << 17
          c ! a
          d ! b
          b ! c
          a ! d
          c ! shifted
          d = (d << 45) | ((d >> 19) & $1FFFFFFFFFFF)
        Next
      Next
      a = nextA
      b = nextB
      c = nextC
      d = nextD
    Next
  Next
EndProcedure

; Keep 1..512 bits of the final round. A full round needs eight all-one masks.
; The explicit 64-bit case avoids a shift by the width of the register.
Procedure SetBitMasks(state.i, flips.q)
  Protected lane.i, mask.q
  Protected remaining.i = 1 + ((flips - 1) % #BIT_ROUND_BITS)

  For lane = 0 To #BIT_LANES - 1
    If remaining >= 64
      mask = -1
    ElseIf remaining > 0
      mask = (1 << remaining) - 1
    Else
      mask = 0
    EndIf
    PokeQ(state + 256 + lane * SizeOf(Quad), mask)
    remaining - 64
  Next
EndProcedure

; The five kernels below return raw head counts. "rounds" includes the last
; masked round and is always positive. No instruction from a higher CPU tier
; may be used on a lower tier, including during setup or tail handling.
;
; Scalar registers r8..r11 hold a..d. Emit rotl(a + d, 23) + a in rax,
; then advance the recurrence. All additions wrap modulo 2^64.
Macro NextScalarWord()
  !LEA  rax, [r8 + r11]
  !MOV  rdx, r9
  !ROL  rax, 23
  !SHL  rdx, 17
  !ADD  rax, r8
  !XOR  r10, r8
  !XOR  r11, r9
  !XOR  r9, r10
  !XOR  r8, r11
  !XOR  r10, rdx
  !ROL  r11, 45
EndMacro

; Fold adjacent bits, then pairs and nibbles. Multiplication sums the bytes.
Macro CountScalarSWAR()
  !MOV  rdx, rax
  !SHR  rdx, 1
  !AND  rdx, rbx
  !SUB  rax, rdx
  !MOV  rdx, rax
  !SHR  rdx, 2
  !AND  rax, r12
  !AND  rdx, r12
  !ADD  rax, rdx
  !MOV  rdx, rax
  !SHR  rdx, 4
  !ADD  rax, rdx
  !AND  rax, r13
  !IMUL rax, r14
  !SHR  rax, 56
EndMacro

; One lane per pass. Save nonvolatile registers in this worker's scratch row.
Procedure.q BitHeads_SWAR(state.i, rounds.q)
  Protected heads.q

  !MOV  rax, [p.v_state]
  !MOV  [rax + 320], rsi
  !MOV  [rax + 328], rdi
  !MOV  [rax + 336], rbx
  !MOV  [rax + 344], r12
  !MOV  [rax + 352], r13
  !MOV  [rax + 360], r14
  !MOV  rbx, 0x5555555555555555
  !MOV  r12, 0x3333333333333333
  !MOV  r13, 0x0F0F0F0F0F0F0F0F
  !MOV  r14, 0x0101010101010101
  !MOV  rsi, rax
  !XOR  rdi, rdi

  !bit_swar_lane:
  !MOV  r8,  [rsi]
  !MOV  r9,  [rsi + 64]
  !MOV  r10, [rsi + 128]
  !MOV  r11, [rsi + 192]
  !MOV  rcx, [p.v_rounds]
  !DEC  rcx
  !JZ   bit_swar_last

  !bit_swar_loop:
    NextScalarWord()
    CountScalarSWAR()
    !ADD  rdi, rax
    !DEC  rcx
    !JNZ  bit_swar_loop

  !bit_swar_last:
  NextScalarWord()
  !AND  rax, [rsi + 256]
  CountScalarSWAR()
  !ADD  rdi, rax

  !MOV  [rsi],       r8
  !MOV  [rsi + 64],  r9
  !MOV  [rsi + 128], r10
  !MOV  [rsi + 192], r11
  !ADD  rsi, 8
  !MOV  rax, [p.v_state]
  !LEA  rdx, [rax + 64]
  !CMP  rsi, rdx
  !JB   bit_swar_lane

  !MOV  [p.v_heads], rdi
  !MOV  rsi, [rax + 320]
  !MOV  rdi, [rax + 328]
  !MOV  rbx, [rax + 336]
  !MOV  r12, [rax + 344]
  !MOV  r13, [rax + 352]
  !MOV  r14, [rax + 360]
  ProcedureReturn heads
EndProcedure

; One lane per pass. Save nonvolatile registers in this worker's scratch row.
Procedure.q BitHeads_POPCNT(state.i, rounds.q)
  Protected heads.q

  !MOV  rax, [p.v_state]
  !MOV  [rax + 320], rsi
  !MOV  [rax + 328], rdi
  !MOV  rsi, rax
  !XOR  rdi, rdi

  !bit_popcnt_lane:
  !MOV  r8,  [rsi]
  !MOV  r9,  [rsi + 64]
  !MOV  r10, [rsi + 128]
  !MOV  r11, [rsi + 192]
  !MOV  rcx, [p.v_rounds]
  !DEC  rcx
  !JZ   bit_popcnt_last

  !bit_popcnt_loop:
    NextScalarWord()
    !POPCNT rax, rax
    !ADD  rdi, rax
    !DEC  rcx
    !JNZ  bit_popcnt_loop

  !bit_popcnt_last:
  NextScalarWord()
  !AND  rax, [rsi + 256]
  !POPCNT rax, rax
  !ADD  rdi, rax

  !MOV  [rsi],       r8
  !MOV  [rsi + 64],  r9
  !MOV  [rsi + 128], r10
  !MOV  [rsi + 192], r11
  !ADD  rsi, 8
  !MOV  rax, [p.v_state]
  !LEA  rdx, [rax + 64]
  !CMP  rsi, rdx
  !JB   bit_popcnt_lane

  !MOV  [p.v_heads], rdi
  !MOV  rsi, [rax + 320]
  !MOV  rdi, [rax + 328]
  ProcedureReturn heads
EndProcedure

; AVX processes 2 lanes at once. Registers 0..3 hold a..d, register 4
; holds the output and register 5 is temporary. Rotations use two shifts and OR.
Macro NextWords_AVX()
  !VPADDQ   xmm4, xmm0, xmm3
  !VPSLLQ   xmm5, xmm4, 23
  !VPSRLQ   xmm4, xmm4, 41
  !VPOR     xmm4, xmm4, xmm5
  !VPSLLQ   xmm5, xmm1, 17
  !VPADDQ   xmm4, xmm4, xmm0
  !VPXOR    xmm2, xmm2, xmm0
  !VPXOR    xmm3, xmm3, xmm1
  !VPXOR    xmm1, xmm1, xmm2
  !VPXOR    xmm0, xmm0, xmm3
  !VPXOR    xmm2, xmm2, xmm5
  !VPSLLQ   xmm5, xmm3, 45
  !VPSRLQ   xmm3, xmm3, 19
  !VPOR     xmm3, xmm3, xmm5
EndMacro

; Look up the two nibbles per byte, then sum byte counts into 64-bit lanes.
Macro CountWords_AVX()
  !VPSRLW   xmm5, xmm4, 4
  !VPAND    xmm4, xmm4, xmm8
  !VPAND    xmm5, xmm5, xmm8
  !VPSHUFB  xmm4, xmm7, xmm4
  !VPSHUFB  xmm5, xmm7, xmm5
  !VPADDB   xmm4, xmm4, xmm5
  !VPSADBW  xmm4, xmm4, xmm9
  !VPADDQ   xmm6, xmm6, xmm4
EndMacro

Procedure.q BitHeads_AVX(state.i, rounds.q)
  Protected heads.q
  Protected lutPtr.i  = ?AVX2_PopcntLUT
  Protected maskPtr.i = ?AVX2_LowNibbleMask

  !MOV       r8, [p.v_state]
  !LEA       r9, [r8 + 64]

  ; Windows x64 preserves the low 128 bits of vector registers 6..15.
  !VMOVDQU   [r8 + 320], xmm6
  !VMOVDQU   [r8 + 336], xmm7
  !VMOVDQU   [r8 + 352], xmm8
  !VMOVDQU   [r8 + 368], xmm9
  !MOV       rax, [p.v_lutPtr]
  !VMOVDQU   xmm7, [rax]
  !MOV       rax, [p.v_maskPtr]
  !VMOVDQU   xmm8, [rax]
  !VPXOR     xmm9, xmm9, xmm9
  !VPXOR     xmm6, xmm6, xmm6

  !bit_avx_lanes:
  !VMOVDQU   xmm0, [r8]
  !VMOVDQU   xmm1, [r8 + 64]
  !VMOVDQU   xmm2, [r8 + 128]
  !VMOVDQU   xmm3, [r8 + 192]
  !MOV       rcx, [p.v_rounds]
  !DEC       rcx
  !JZ        bit_avx_last

  !bit_avx_loop:
    NextWords_AVX()
    CountWords_AVX()
    !DEC     rcx
    !JNZ     bit_avx_loop

  !bit_avx_last:
  NextWords_AVX()
  !VPAND     xmm4, xmm4, [r8 + 256]
  CountWords_AVX()
  !VMOVDQU   [r8],       xmm0
  !VMOVDQU   [r8 + 64],  xmm1
  !VMOVDQU   [r8 + 128], xmm2
  !VMOVDQU   [r8 + 192], xmm3
  !ADD       r8, 16
  !CMP       r8, r9
  !JB        bit_avx_lanes

  !MOV       r8, [p.v_state]
  !VMOVDQU   xmm7, [r8 + 336]
  !VMOVDQU   xmm8, [r8 + 352]
  !VMOVDQU   xmm9, [r8 + 368]
  !VMOVDQU   xmm5, [r8 + 320]

  ; Horizontal reduction happens once per sample.
  !VMOVDQU   [r8 + 320], xmm6
  !VMOVDQA   xmm6, xmm5
  !VZEROUPPER
  !MOV       rax, [r8 + 320]
  !ADD       rax, [r8 + 328]
  !MOV       [p.v_heads], rax
  ProcedureReturn heads
EndProcedure

; AVX2 processes 4 lanes at once. Registers 0..3 hold a..d, register 4
; holds the output and register 5 is temporary. Rotations use two shifts and OR.
Macro NextWords_AVX2()
  !VPADDQ   ymm4, ymm0, ymm3
  !VPSLLQ   ymm5, ymm4, 23
  !VPSRLQ   ymm4, ymm4, 41
  !VPOR     ymm4, ymm4, ymm5
  !VPSLLQ   ymm5, ymm1, 17
  !VPADDQ   ymm4, ymm4, ymm0
  !VPXOR    ymm2, ymm2, ymm0
  !VPXOR    ymm3, ymm3, ymm1
  !VPXOR    ymm1, ymm1, ymm2
  !VPXOR    ymm0, ymm0, ymm3
  !VPXOR    ymm2, ymm2, ymm5
  !VPSLLQ   ymm5, ymm3, 45
  !VPSRLQ   ymm3, ymm3, 19
  !VPOR     ymm3, ymm3, ymm5
EndMacro

; Look up the two nibbles per byte, then sum byte counts into 64-bit lanes.
Macro CountWords_AVX2()
  !VPSRLW   ymm5, ymm4, 4
  !VPAND    ymm4, ymm4, ymm8
  !VPAND    ymm5, ymm5, ymm8
  !VPSHUFB  ymm4, ymm7, ymm4
  !VPSHUFB  ymm5, ymm7, ymm5
  !VPADDB   ymm4, ymm4, ymm5
  !VPSADBW  ymm4, ymm4, ymm9
  !VPADDQ   ymm6, ymm6, ymm4
EndMacro

Procedure.q BitHeads_AVX2(state.i, rounds.q)
  Protected heads.q
  Protected lutPtr.i  = ?AVX2_PopcntLUT
  Protected maskPtr.i = ?AVX2_LowNibbleMask

  !MOV       r8, [p.v_state]
  !LEA       r9, [r8 + 64]

  ; Windows x64 preserves the low 128 bits of vector registers 6..15.
  !VMOVDQU   [r8 + 320], xmm6
  !VMOVDQU   [r8 + 336], xmm7
  !VMOVDQU   [r8 + 352], xmm8
  !VMOVDQU   [r8 + 368], xmm9
  !MOV       rax, [p.v_lutPtr]
  !VMOVDQU   ymm7, [rax]
  !MOV       rax, [p.v_maskPtr]
  !VMOVDQU   ymm8, [rax]
  !VPXOR     ymm9, ymm9, ymm9
  !VPXOR     ymm6, ymm6, ymm6

  !bit_avx2_lanes:
  !VMOVDQU   ymm0, [r8]
  !VMOVDQU   ymm1, [r8 + 64]
  !VMOVDQU   ymm2, [r8 + 128]
  !VMOVDQU   ymm3, [r8 + 192]
  !MOV       rcx, [p.v_rounds]
  !DEC       rcx
  !JZ        bit_avx2_last

  !bit_avx2_loop:
    NextWords_AVX2()
    CountWords_AVX2()
    !DEC     rcx
    !JNZ     bit_avx2_loop

  !bit_avx2_last:
  NextWords_AVX2()
  !VPAND     ymm4, ymm4, [r8 + 256]
  CountWords_AVX2()
  !VMOVDQU   [r8],       ymm0
  !VMOVDQU   [r8 + 64],  ymm1
  !VMOVDQU   [r8 + 128], ymm2
  !VMOVDQU   [r8 + 192], ymm3
  !ADD       r8, 32
  !CMP       r8, r9
  !JB        bit_avx2_lanes

  !MOV       r8, [p.v_state]
  !VMOVDQU   xmm7, [r8 + 336]
  !VMOVDQU   xmm8, [r8 + 352]
  !VMOVDQU   xmm9, [r8 + 368]
  !VMOVDQU   xmm5, [r8 + 320]

  ; Horizontal reduction happens once per sample.
  !VMOVDQU   [r8 + 320], ymm6
  !VMOVDQA   xmm6, xmm5
  !VZEROUPPER
  !MOV       rax, [r8 + 320]
  !ADD       rax, [r8 + 328]
  !ADD       rax, [r8 + 336]
  !ADD       rax, [r8 + 344]
  !MOV       [p.v_heads], rax
  ProcedureReturn heads
EndProcedure

; AVX512 processes 8 lanes at once. Registers 0..3 hold a..d, register 4
; holds the output and register 5 is temporary. ZMM16 accumulates the counts.
Macro NextWords_AVX512()
  ; XOR three inputs with truth table $96. Both operations read the old a
  ; and the first one also reads the old c, before those registers change.
  !VPADDQ     zmm4, zmm0, zmm3
  !VPSLLQ     zmm5, zmm1, 17
  !VPXORQ     zmm3, zmm3, zmm1
  !VPROLQ     zmm4, zmm4, 23
  !VPTERNLOGQ zmm1, zmm0, zmm2, 0x96
  !VPTERNLOGQ zmm2, zmm0, zmm5, 0x96
  !VPADDQ     zmm4, zmm4, zmm0
  !VPXORQ     zmm0, zmm0, zmm3
  !VPROLQ     zmm3, zmm3, 45
EndMacro

; Count eight words with the native 64-bit population count instruction.
Macro CountWords_AVX512()
  !VPOPCNTQ zmm4, zmm4
  !VPADDQ   zmm16, zmm16, zmm4
EndMacro

Procedure.q BitHeads_AVX512(state.i, rounds.q)
  Protected heads.q

  !MOV       r8, [p.v_state]
  !VPXORQ    zmm16, zmm16, zmm16
  !VMOVDQU64 zmm0, [r8]
  !VMOVDQU64 zmm1, [r8 + 64]
  !VMOVDQU64 zmm2, [r8 + 128]
  !VMOVDQU64 zmm3, [r8 + 192]
  !MOV       rcx, [p.v_rounds]
  !DEC       rcx
  !JZ        bit_avx512_last

  ; Reserve the masked final round and process full rounds in groups of 4.
  !MOV       rdx, rcx
  !AND       rdx, 3
  !SHR       rcx, 2
  !JZ        bit_avx512_remainder

  !bit_avx512_loop:
    NextWords_AVX512()
    CountWords_AVX512()
    NextWords_AVX512()
    CountWords_AVX512()
    NextWords_AVX512()
    CountWords_AVX512()
    NextWords_AVX512()
    CountWords_AVX512()
    !DEC     rcx
    !JNZ     bit_avx512_loop

  !bit_avx512_remainder:
  !TEST      rdx, rdx
  !JZ        bit_avx512_last
  !bit_avx512_single:
    NextWords_AVX512()
    CountWords_AVX512()
    !DEC     rdx
    !JNZ     bit_avx512_single

  !bit_avx512_last:
  NextWords_AVX512()
  !VPANDQ    zmm4, zmm4, [r8 + 256]
  CountWords_AVX512()
  !VMOVDQU64 [r8],       zmm0
  !VMOVDQU64 [r8 + 64],  zmm1
  !VMOVDQU64 [r8 + 128], zmm2
  !VMOVDQU64 [r8 + 192], zmm3

  ; Fold 8 lanes to 4, then 2, then 1. AVX-512F suffices for all shuffles.
  !VSHUFI64X2 zmm4, zmm16, zmm16, 0x4E
  !VPADDQ     zmm4, zmm4, zmm16
  !VSHUFI64X2 zmm5, zmm4, zmm4, 0xB1
  !VPADDQ     zmm4, zmm4, zmm5
  !VPSHUFD    zmm5, zmm4, 0x4E
  !VPADDQ     zmm4, zmm4, zmm5
  !VMOVQ      [p.v_heads], xmm4
  !VZEROUPPER
  ProcedureReturn heads
EndProcedure

; =============================================================================
; Buffered Bit-Exact compatibility kernels   |   complete 16-word groups
; =============================================================================
; Unlike BitHeads_* above, these return heads minus half the processed bits.
; The worker applies the mask to any remaining words before combining results.

Procedure.q Kernel_AVX512_VPOPCNTQ(arrayPtr.i, quadEnd.q, zmmSumBuffer.i)
  Protected result.q

  If quadEnd < 0 : ProcedureReturn 0 : EndIf
  If zmmSumBuffer = 0
    FatalError("AVX-512 sum buffer unavailable.")
    ProcedureReturn 0
  EndIf

  !MOV r8,  [p.v_arrayPtr]
  !MOV r9,  [p.v_quadEnd]
  !XOR rcx, rcx
  !XOR r10, r10
  !VPXORQ zmm2, zmm2, zmm2

  !quadloop_avx512:
    !CMP rcx, r9
    !JG  endloop_avx512

    !VMOVDQU64 zmm0, [r8 + rcx*8]
    !VMOVDQU64 zmm1, [r8 + rcx*8 + 64]

    !VPOPCNTQ  zmm0, zmm0
    !VPOPCNTQ  zmm1, zmm1

    !VPADDQ    zmm0, zmm0, zmm1
    !VPADDQ    zmm2, zmm2, zmm0

    !ADD rcx, 16
    !INC r10
    !JMP quadloop_avx512

  !endloop_avx512:

  !MOV rdx, [p.v_zmmSumBuffer]
  !VMOVDQU64 [rdx], zmm2

  !MOV r11, [rdx + 0]
  !ADD r11, [rdx + 8]
  !ADD r11, [rdx + 16]
  !ADD r11, [rdx + 24]
  !ADD r11, [rdx + 32]
  !ADD r11, [rdx + 40]
  !ADD r11, [rdx + 48]
  !ADD r11, [rdx + 56]

  !MOV rax, r10
  !SHL rax, 9
  !SUB r11, rax

  !VZEROUPPER
  !MOV [p.v_result], r11
  ProcedureReturn result
EndProcedure

Procedure.q Kernel_AVX_PSHUFB_Popcnt(arrayPtr.i, quadEnd.q, xmmSumBuffer.i)
  If quadEnd < 0 : ProcedureReturn 0 : EndIf
  Protected result.q
  Protected saved6Low.q, saved6High.q, saved7Low.q, saved7High.q
  !VMOVQ   [p.v_saved6Low], xmm6
  !VPEXTRQ [p.v_saved6High], xmm6, 1
  !VMOVQ   [p.v_saved7Low], xmm7
  !VPEXTRQ [p.v_saved7High], xmm7, 1
  Protected lutPtr.i  = ?AVX2_PopcntLUT
  Protected maskPtr.i = ?AVX2_LowNibbleMask

  !MOV  r8,  [p.v_arrayPtr]        ; r8  = base pointer (bytes)
  !MOV  r9,  [p.v_quadEnd]         ; r9  = inclusive quad index
  !INC  r9                         ; r9  = quadEnd+1
  !SHR  r9,  4                     ; r9  = blocks = (quadEnd+1)/16
  !MOV  r10, r9                    ; r10 = blocks (saved for expected subtract)

  !TEST r9,  r9
  !JZ   endloop_avx_popcnt

  ; Load LUT + mask (first 16 bytes used)
  !MOV      rdx, [p.v_lutPtr]
  !VMOVDQU  xmm3, [rdx]
  !MOV      rdx, [p.v_maskPtr]
  !VMOVDQU  xmm4, [rdx]

  ; Two accumulators reduce VPADDQ dependency pressure, xmm7 stays zero for VPSADBW
  !VPXOR xmm5, xmm5, xmm5
  !VPXOR xmm6, xmm6, xmm6
  !VPXOR xmm7, xmm7, xmm7

  !quadloop_avx_popcnt:

    ; 8 x 16B = 128B (16 quads)
    !VMOVDQU xmm0, [r8 + 0]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm5, xmm5, xmm1

    !VMOVDQU xmm0, [r8 + 16]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm6, xmm6, xmm1

    !VMOVDQU xmm0, [r8 + 32]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm5, xmm5, xmm1

    !VMOVDQU xmm0, [r8 + 48]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm6, xmm6, xmm1

    !VMOVDQU xmm0, [r8 + 64]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm5, xmm5, xmm1

    !VMOVDQU xmm0, [r8 + 80]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm6, xmm6, xmm1

    !VMOVDQU xmm0, [r8 + 96]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm5, xmm5, xmm1

    !VMOVDQU xmm0, [r8 + 112]
    !VPAND   xmm1, xmm0, xmm4
    !VPSRLW  xmm2, xmm0, 4
    !VPAND   xmm2, xmm2, xmm4
    !VPSHUFB xmm1, xmm3, xmm1
    !VPSHUFB xmm2, xmm3, xmm2
    !VPADDB  xmm1, xmm1, xmm2
    !VPSADBW xmm1, xmm1, xmm7
    !VPADDQ  xmm6, xmm6, xmm1

    !ADD r8, 128
    !DEC r9
    !JNZ quadloop_avx_popcnt

  !endloop_avx_popcnt:

  !VPADDQ  xmm5, xmm5, xmm6

  ; In-register horizontal sum (avoid temporary buffer store/load)
  !VPEXTRQ r11, xmm5, 0
  !VPEXTRQ rax, xmm5, 1
  !ADD r11, rax

  ; subtract expectation: blocks * 512
  !MOV rax, r10
  !SHL rax, 9
  !SUB r11, rax

  !VMOVQ   xmm6, [p.v_saved6Low]
  !VPINSRQ xmm6, xmm6, [p.v_saved6High], 1
  !VMOVQ   xmm7, [p.v_saved7Low]
  !VPINSRQ xmm7, xmm7, [p.v_saved7High], 1
  !VZEROUPPER
  !MOV [p.v_result], r11
  ProcedureReturn result
EndProcedure

Procedure.q Kernel_AVX2_PSHUFB_Popcnt(arrayPtr.i, quadEnd.q, ymmSumBuffer.i)
  If quadEnd < 0 : ProcedureReturn 0 : EndIf
  Protected result.q
  Protected saved6Low.q, saved6High.q, saved7Low.q, saved7High.q
  !VMOVQ   [p.v_saved6Low], xmm6
  !VPEXTRQ [p.v_saved6High], xmm6, 1
  !VMOVQ   [p.v_saved7Low], xmm7
  !VPEXTRQ [p.v_saved7High], xmm7, 1
  Protected lutPtr.i  = ?AVX2_PopcntLUT
  Protected maskPtr.i = ?AVX2_LowNibbleMask

  ; blocks = (quadEnd+1)/16  (quadEnd is inclusive, and expected to be (16N-1))
  !MOV  r8,  [p.v_arrayPtr]        ; r8  = base pointer (bytes)
  !MOV  r9,  [p.v_quadEnd]
  !INC  r9                         ; r9  = quadEnd+1
  !SHR  r9,  4                     ; r9  = blocks
  !MOV  r10, r9                    ; r10 = blocks (saved for expected subtraction)

  !TEST r9,  r9
  !JZ   endloop_avx2_popcnt

  ; Load LUT + mask
  !MOV     rdx, [p.v_lutPtr]
  !VMOVDQU ymm3, [rdx]             ; ymm3 = nibble popcount LUT (0..15)
  !MOV     rdx, [p.v_maskPtr]
  !VMOVDQU ymm4, [rdx]             ; ymm4 = 0x0F mask per byte

  ; Two accumulators reduce VPADDQ chain depth; ymm6 stays zero for VPSADBW
  !VPXOR ymm5, ymm5, ymm5          ; accumulator A
  !VPXOR ymm6, ymm6, ymm6          ; zero vector
  !VPXOR ymm7, ymm7, ymm7          ; accumulator B

  !quadloop_avx2_popcnt:

    ; ---- 32 bytes @ +0 ----
    !VMOVDQU ymm0, [r8 + 0]
    !VPAND   ymm1, ymm0, ymm4
    !VPSRLW  ymm2, ymm0, 4
    !VPAND   ymm2, ymm2, ymm4
    !VPSHUFB ymm1, ymm3, ymm1
    !VPSHUFB ymm2, ymm3, ymm2
    !VPADDB  ymm1, ymm1, ymm2
    !VPSADBW ymm1, ymm1, ymm6      ; sums bytes -> 4x qword
    !VPADDQ  ymm5, ymm5, ymm1

    ; ---- 32 bytes @ +32 ----
    !VMOVDQU ymm0, [r8 + 32]
    !VPAND   ymm1, ymm0, ymm4
    !VPSRLW  ymm2, ymm0, 4
    !VPAND   ymm2, ymm2, ymm4
    !VPSHUFB ymm1, ymm3, ymm1
    !VPSHUFB ymm2, ymm3, ymm2
    !VPADDB  ymm1, ymm1, ymm2
    !VPSADBW ymm1, ymm1, ymm6
    !VPADDQ  ymm7, ymm7, ymm1

    ; ---- 32 bytes @ +64 ----
    !VMOVDQU ymm0, [r8 + 64]
    !VPAND   ymm1, ymm0, ymm4
    !VPSRLW  ymm2, ymm0, 4
    !VPAND   ymm2, ymm2, ymm4
    !VPSHUFB ymm1, ymm3, ymm1
    !VPSHUFB ymm2, ymm3, ymm2
    !VPADDB  ymm1, ymm1, ymm2
    !VPSADBW ymm1, ymm1, ymm6
    !VPADDQ  ymm5, ymm5, ymm1

    ; ---- 32 bytes @ +96 ----
    !VMOVDQU ymm0, [r8 + 96]
    !VPAND   ymm1, ymm0, ymm4
    !VPSRLW  ymm2, ymm0, 4
    !VPAND   ymm2, ymm2, ymm4
    !VPSHUFB ymm1, ymm3, ymm1
    !VPSHUFB ymm2, ymm3, ymm2
    !VPADDB  ymm1, ymm1, ymm2
    !VPSADBW ymm1, ymm1, ymm6
    !VPADDQ  ymm7, ymm7, ymm1

    !ADD r8, 128
    !DEC r9
    !JNZ quadloop_avx2_popcnt

  !endloop_avx2_popcnt:

  !VPADDQ  ymm5, ymm5, ymm7

  ; In-register horizontal reduction of 4x qword accumulator
  !VEXTRACTI128 xmm0, ymm5, 1
  !VPADDQ       xmm5, xmm5, xmm0
  !VPEXTRQ      r11, xmm5, 0
  !VPEXTRQ      rax, xmm5, 1
  !ADD          r11, rax

  ; subtract expectation: blocks * 512
  !MOV rax, r10
  !SHL rax, 9
  !SUB r11, rax

  !VMOVQ   xmm6, [p.v_saved6Low]
  !VPINSRQ xmm6, xmm6, [p.v_saved6High], 1
  !VMOVQ   xmm7, [p.v_saved7Low]
  !VPINSRQ xmm7, xmm7, [p.v_saved7High], 1
  !VZEROUPPER
  !MOV [p.v_result], r11
  ProcedureReturn result
EndProcedure

Procedure.q Kernel_POPCNT_Tuned(arrayPtr.i, quadEnd.q)
  Protected result.q

  !MOV r8,  [p.v_arrayPtr]
  !MOV r9,  [p.v_quadEnd]
  !INC r9
  !SHR r9, 4

  !XOR r10, r10
  !TEST r9, r9
  !JZ  endloop_popcnt_tuned

  !quadloop_popcnt_tuned:

    !POPCNT r11, [r8 + 0]
    !POPCNT rax, [r8 + 8]
    !ADD    r11, rax
    !POPCNT rax, [r8 + 16]
    !ADD    r11, rax
    !POPCNT rax, [r8 + 24]
    !ADD    r11, rax
    !POPCNT rax, [r8 + 32]
    !ADD    r11, rax
    !POPCNT rax, [r8 + 40]
    !ADD    r11, rax
    !POPCNT rax, [r8 + 48]
    !ADD    r11, rax
    !POPCNT rax, [r8 + 56]
    !ADD    r11, rax

    !POPCNT rdx, [r8 + 64]
    !POPCNT rax, [r8 + 72]
    !ADD    rdx, rax
    !POPCNT rax, [r8 + 80]
    !ADD    rdx, rax
    !POPCNT rax, [r8 + 88]
    !ADD    rdx, rax
    !POPCNT rax, [r8 + 96]
    !ADD    rdx, rax
    !POPCNT rax, [r8 + 104]
    !ADD    rdx, rax
    !POPCNT rax, [r8 + 112]
    !ADD    rdx, rax
    !POPCNT rax, [r8 + 120]
    !ADD    rdx, rax

    !ADD r11, rdx
    !LEA r10, [r10 + r11 - 512]

    !ADD r8, 128
    !DEC r9
    !JNZ quadloop_popcnt_tuned

  !endloop_popcnt_tuned:
  !MOV [p.v_result], r10
  ProcedureReturn result
EndProcedure

Procedure.q Kernel_SWAR_Unroll8(Array randomQuadBuffer.q(1), quadEnd.q)
  Protected headsSum.q, expected.q
  Protected quadIndex.q
  Protected integerValue.q
  Protected headsCount.i

  headsSum = 0

  For quadIndex = 0 To quadEnd Step 8

    integerValue = randomQuadBuffer(quadIndex + 0)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

    integerValue = randomQuadBuffer(quadIndex + 1)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

    integerValue = randomQuadBuffer(quadIndex + 2)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

    integerValue = randomQuadBuffer(quadIndex + 3)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

    integerValue = randomQuadBuffer(quadIndex + 4)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

    integerValue = randomQuadBuffer(quadIndex + 5)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

    integerValue = randomQuadBuffer(quadIndex + 6)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

    integerValue = randomQuadBuffer(quadIndex + 7)
    SWAR_POPCOUNT64(integerValue, headsCount)
    headsSum + headsCount

  Next

  expected = (quadEnd + 1) * 32
  ProcedureReturn (headsSum - expected)
EndProcedure

; =============================================================================
; Simulation worker   |   prepare buffers, run blocks and publish results
; =============================================================================
; When live drawing is off, all common distances need just one private
; counter increment. Size for eight standard deviations; a larger value
; still goes into the shared histogram and is never discarded.
Procedure.i FinalBinCount(n.q)
  ProcedureReturn MinIntValue(65535, MinIntValue((n >> 1) + 1, Int(4 * Sqr(n)) + 8))
EndProcedure

Procedure CountFarDistance(twice.i)
  Protected bin.i = twice >> 1, value.d = twice * 0.5
  LockMutex(ioMutex)
  If bin >= 65535
    plotFrequency(65535) + 1
    ; These values share a display bin. Keep the actual moments separately.
    MergeDeviationStats(1, value, 0.0, value)
  Else
    plotFrequency(bin) + 1
  EndIf
  UnlockMutex(ioMutex)
EndProcedure

Procedure CoinFlipSimulation64_RunOnce(threadIndex.q)

  Protected runIndex.q
  Protected maxDeviation.d, magnitude2.i, parity.i
  Protected lastWorker.i, j.i, bin.i

  Protected flipsNeeded.q
  Protected instancesToSimulate.q

  ; The fused path keeps its four state rows and masks in worker-owned memory.
  Protected stream.i, rounds.q

  ; Buffered Bit-Exact compatibility path
  Protected coinFlipResult.q
  Protected quadsNeeded.q
  Protected unusedBits.q, validBitsToUse.q, bitMask.q
  Protected one.q = 1
  Protected integerValue.q
  Protected headsCount.i
  Protected flipIndex.q, quadIndex.q
  Protected Dim randomQuadBuffer.q(1)
  Protected arrayPtr.i
  Protected quadEnd.q
  Protected zmmSumBuffer.i
  Protected ymmSumBuffer.i
  Protected xmmSumBuffer.i
  Protected kernelResult.q
  Protected startIndex.q

  ; BINOMIAL variables
  Protected n.i, expectedHeads.i
  Protected sigma.d
  Protected k.i
  Protected kHalf.d
  Protected zScale.d
  Protected headsI.i
  Protected diffI.i

  ; The output array is required only for saved runs. With the graph on, the
  ; overflow list can hold a full batch even if every result is an outlier.
  Protected localBatchSamples.i = configuredLocalBatchSamples
  Protected plotCollectEnabled.i = runLiveGraphEnabled
  Protected useHistogram.i = Bool(plotCollectEnabled And localBatchSamples >= 2048 And configuredFlipsPerSample <= 2000000)
  Protected fastMoments.i = Bool(configuredFlipsPerSample <= #FAST_MOMENT_LIMIT)
  Protected firstTwice.q, sumOffset.q, sumSquares.q, offsetTwice.q
  Protected overflowCount.i, highestBin.i
  Protected maxTwice.i
  Protected fastGraph.i = Bool(useHistogram And fastMoments And Not isFileOutputEnabled)
  Protected Dim localBatch.l(0)
  Protected Dim localBins.u(0)
  Protected Dim privateBins.l(0)
  Protected finalOnly.i = Bool(Not runLiveGraphEnabled)
  Protected Dim endBins.q(0)
  Protected endCount.i
  If finalOnly
    endCount = FinalBinCount(configuredFlipsPerSample)
    ReDim endBins.q(endCount - 1)
    If ArraySize(endBins()) <> endCount - 1
      endCount = 0
      FatalError("Could not allocate final histogram.")
      Goto thread_done
    EndIf
  EndIf

  If isFileOutputEnabled : ReDim localBatch.l(localBatchSamples - 1) : EndIf
  If plotCollectEnabled : ReDim localBins.u(localBatchSamples - 1) : EndIf
  If useHistogram : ReDim privateBins.l(#PRIVATE_BINS - 1) : EndIf
  If (isFileOutputEnabled And ArraySize(localBatch()) <> localBatchSamples - 1) Or
     (plotCollectEnabled And ArraySize(localBins()) <> localBatchSamples - 1) Or
     (useHistogram And ArraySize(privateBins()) <> #PRIVATE_BINS - 1)
    FatalError("Could not allocate local sample buffers.")
    Goto thread_done
  EndIf
  Protected localCount.i
  Protected localFlushLimit.i
  Protected firstFlushLimit.i
  Protected progressPublishLimit.i
  Protected flushJitter.i

  ; Keep steady-state batches full-sized for throughput. Only the first flush is
  ; staggered, which avoids a startup convoy without doubling long-run lock cost.
  localFlushLimit = localBatchSamples
  firstFlushLimit = localBatchSamples
  If localBatchSamples >= 32
    flushJitter = (threadIndex * 37) % (localBatchSamples / 2)
    firstFlushLimit = localBatchSamples - flushJitter
    If firstFlushLimit < (localBatchSamples / 2) : firstFlushLimit = localBatchSamples / 2 : EndIf
    If firstFlushLimit < 16 : firstFlushLimit = 16 : EndIf
  EndIf
  localFlushLimit = firstFlushLimit

  ; No-graph/no-file runs should stay very fast. Publish progress coarsely so
  ; the UI has movement without making the hot loop lock every small batch.
  progressPublishLimit = localBatchSamples * 16
  If progressPublishLimit < 4096 : progressPublishLimit = 4096 : EndIf

  Protected batchMean.d, batchM2.d, batchValue.d, batchDelta.d
  Protected collectToBatch.i
  Shared outputFile, ioMutex, isFileOutputEnabled
  Shared completedWorkBlockCount.q, workerThreadCount.q, totalSamplesWritten.q
  Shared maxDeviationPercentOverall.d, maxDeviationAbsoluteOverall.d
  Shared activeKernelSupportLevel.i

  Shared configuredInstancesPerWorkBlock.q, configuredWorkBlocksPerThread.q, configuredFlipsPerSample.q
  Shared configuredSamplerMode.i, configuredBinomialMethod.i, configuredBinomialCltK.i
  Shared configuredLocalBatchSamples.i
  Shared simulationIsRunning.i, stopRequested.i, workerThreadsFinished.i, workerThreadsTotal.i
  Shared progressPercent.i
  Shared fatalErrorFlag.i
  Shared runLiveGraphEnabled.i

  flipsNeeded = configuredFlipsPerSample
  instancesToSimulate = configuredInstancesPerWorkBlock
  Protected blocks.q = configuredWorkBlocksPerThread, finalBlock.q
  If runLimit > 0
    Protected share.q = runLimit / workerThreadCount
    If threadIndex < (runLimit % workerThreadCount) : share + 1 : EndIf
    If share = 0 : Goto thread_done : EndIf
    blocks = 1 + (share - 1) / instancesToSimulate
    finalBlock = 1 + (share - 1) % instancesToSimulate
  EndIf

  parity = flipsNeeded & 1
  collectToBatch = Bool(isFileOutputEnabled Or plotCollectEnabled)
  If Not collectToBatch : localFlushLimit = progressPublishLimit : EndIf
  If configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod = 2
    localFlushLimit = MinIntValue(localFlushLimit, localBatchSamples)
  EndIf
  ; ---------------------------
  ; BIT-EXACT setup
  ; ---------------------------
  If configuredSamplerMode = #MODE_BIT
    stream = @bitStreams(threadIndex * #BIT_WORKER_QUADS)
    rounds = (flipsNeeded + #BIT_ROUND_BITS - 1) / #BIT_ROUND_BITS
    SetBitMasks(stream, flipsNeeded)
  ElseIf configuredSamplerMode = #MODE_BUFFERED

    quadsNeeded = (flipsNeeded + 63) / 64
    ; Only complete 1,024-bit groups go to the kernel. A partial word
    ; always goes through the scalar mask, even when word count % 16 = 0.
    startIndex = (flipsNeeded / 1024) * 16
    quadEnd = startIndex - 1
    ReDim randomQuadBuffer.q(quadsNeeded - 1)
    If @randomQuadBuffer() = 0 Or ArraySize(randomQuadBuffer()) <> quadsNeeded - 1
      FatalError("Could not allocate the bit buffer.")
      Goto thread_done
    EndIf

    zmmSumBuffer = 0
    ymmSumBuffer = 0
    xmmSumBuffer = 0

    If activeKernelSupportLevel = 4
      zmmSumBuffer = AllocateMemory(64)
      If zmmSumBuffer = 0
        FatalError("Memory allocation failed (zmmSumBuffer).")
        Goto thread_done
      EndIf
    EndIf

  EndIf

  ; ---------------------------
  ; BINOMIAL setup
  ; ---------------------------
  If configuredSamplerMode = #MODE_BINOMIAL
    n = flipsNeeded
    expectedHeads = n / 2
    sigma = Sqr(n * 0.25)

    ; CLT parameters are only needed when Binomial method = 2 (CLT K approx).
    If configuredBinomialMethod = 2
      k = configuredBinomialCltK
      If k < 1 : k = 1 : EndIf
      kHalf = k * 0.5
      zScale = Sqr(12.0 / k)
    Else
      k = 1 : kHalf = 0.5 : zScale = 1.0
    EndIf
  EndIf

  ; A partial final block is still made up of complete samples.
  For runIndex = 1 To blocks
    If runIndex = blocks And finalBlock : instancesToSimulate = finalBlock : EndIf

    If stopRequested Or fatalErrorFlag
      Goto thread_done
    EndIf

    localCount = 0
    batchMean = 0.0
    batchM2 = 0.0
    For flipIndex = 1 To instancesToSimulate

      ; -----------------------------------------------------------------------
      ; BINOMIAL mode
      ; -----------------------------------------------------------------------
      If configuredSamplerMode = #MODE_BINOMIAL
        Select configuredBinomialMethod
          Case 0
            headsI = BinomialHeads_BTPE_Exact(n, threadIndex, sigma) ; Exact BTPE
          Case #METHOD_ASM
            headsI = BinomialHeads_BTPE_ASM(n, threadIndex)
          Case 1
            headsI = BinomialHeads_BTRD_Exact(n, threadIndex)        ; Exact BTRD (Hormann)
          Case 2
            headsI = BinomialHeads_CLT_K(n, threadIndex, sigma, k, kHalf, zScale) ; Approx CLT (K uniforms)
          Case 3
            headsI = BinomialHeads_CPython_Exact(n, threadIndex)     ; Exact CPython (BG+BTRS)
          Default
            headsI = BinomialHeads_BTPE_Exact(n, threadIndex, sigma)
        EndSelect
        diffI = headsI - expectedHeads
      ElseIf configuredSamplerMode = #MODE_BIT
        ; Every path advances the same eight streams and counts identical bits.
        Select activeKernelSupportLevel
          Case 4
            headsI = BitHeads_AVX512(stream, rounds)
          Case 3
            headsI = BitHeads_AVX2(stream, rounds)
          Case 2
            headsI = BitHeads_AVX(stream, rounds)
          Case 1
            headsI = BitHeads_POPCNT(stream, rounds)
          Default
            headsI = BitHeads_SWAR(stream, rounds)
        EndSelect
        diffI = headsI - flipsNeeded / 2

      Else
        ; Buffered mode preserves V1.14's source of bits and its tail convention.
        coinFlipResult = 0

        RandomData(@randomQuadBuffer(), quadsNeeded * SizeOf(Quad))
        arrayPtr = @randomQuadBuffer()

        If startIndex > 0

          Select activeKernelSupportLevel
            Case 4
              kernelResult = Kernel_AVX512_VPOPCNTQ(arrayPtr, quadEnd, zmmSumBuffer)
            Case 3
              kernelResult = Kernel_AVX2_PSHUFB_Popcnt(arrayPtr, quadEnd, ymmSumBuffer)
            Case 2
              kernelResult = Kernel_AVX_PSHUFB_Popcnt(arrayPtr, quadEnd, xmmSumBuffer)
            Case 1
              kernelResult = Kernel_POPCNT_Tuned(arrayPtr, quadEnd)
            Default
              kernelResult = Kernel_SWAR_Unroll8(randomQuadBuffer(), quadEnd)
          EndSelect

          coinFlipResult + kernelResult
        EndIf

        For quadIndex = startIndex To quadsNeeded - 1

          integerValue = randomQuadBuffer(quadIndex)

          If quadIndex = quadsNeeded - 1
            unusedBits = (quadsNeeded * 64) - flipsNeeded
            validBitsToUse = 64 - unusedBits

            ; Build mask safely (avoid $FFFFFFFFFFFFFFFF >> unusedBits issues)
            If unusedBits = 0
              bitMask = -1
            Else
              ; validBitsToUse is 1..63 here
              bitMask = (one << validBitsToUse) - 1
            EndIf

            integerValue & bitMask
          EndIf

          SWAR_POPCOUNT64(integerValue, headsCount)

          If quadIndex = quadsNeeded - 1
            coinFlipResult + ((2 * headsCount - validBitsToUse + (validBitsToUse % 2)) / 2)
          Else
            coinFlipResult + (headsCount - 32)
          EndIf

        Next

        diffI = coinFlipResult
      EndIf

      ; Work in twice-head units to preserve both sides of an odd midpoint.
      magnitude2 = Abs(2 * diffI - parity)
      If finalOnly
        bin = magnitude2 >> 1
        If bin < endCount
          endBins(bin) + 1
        Else
          CountFarDistance(magnitude2)
        EndIf
        If magnitude2 > maxTwice : maxTwice = magnitude2 : EndIf
        If isFileOutputEnabled
          If outputSampleBytes = 2
            PokeU(@localBatch() + localCount * 2, MinIntValue(Abs(diffI), 65535))
          Else
            localBatch(localCount) = magnitude2
          EndIf
        EndIf
      ElseIf fastGraph
        ; The common graph-only path keeps every sample in integer half-head
        ; units. Defer conversion and merging until the entire batch is ready.
        bin = magnitude2 >> 1
        If bin < #PRIVATE_BINS
          privateBins(bin) + 1
        Else
          ; Only the display bin saturates. Outliers still enter all moments.
          If bin > 65535 : bin = 65535 : EndIf
          localBins(overflowCount) = bin
          overflowCount + 1
        EndIf
        If magnitude2 > maxTwice : maxTwice = magnitude2 : EndIf
        If localCount = 0 : firstTwice = magnitude2 : EndIf
        offsetTwice = magnitude2 - firstTwice
        sumOffset + offsetTwice
        sumSquares + offsetTwice * offsetTwice
      Else
        batchValue = magnitude2 * 0.5
        If batchValue > maxDeviation : maxDeviation = batchValue : EndIf
        If isFileOutputEnabled
          If outputSampleBytes <> 2
            localBatch(localCount) = magnitude2
          Else
            ; Explicit legacy export preserves V1.12's integer convention.
            PokeU(@localBatch() + localCount * 2, MinIntValue(Abs(diffI), 65535))
          EndIf
        EndIf
        If plotCollectEnabled
          bin = MinIntValue(magnitude2 >> 1, 65535)
          If useHistogram And bin < #PRIVATE_BINS
            privateBins(bin) + 1
            If bin > highestBin : highestBin = bin : EndIf
          Else
            localBins(overflowCount) = bin
            overflowCount + 1
          EndIf

          ; Center on the first sample. Squaring integer offsets is exact within
          ; the stated bound. Larger workloads retain Welford's running update.
          If fastMoments
            If localCount = 0
              firstTwice = magnitude2
              sumOffset = 0
              sumSquares = 0
            EndIf
            offsetTwice = magnitude2 - firstTwice
            sumOffset + offsetTwice
            sumSquares + offsetTwice * offsetTwice
          Else
            batchDelta = batchValue - batchMean
            batchMean + batchDelta / (localCount + 1)
            batchM2 + batchDelta * (batchValue - batchMean)
          EndIf
        EndIf
      EndIf
      localCount + 1

      ; All modes publish complete and stopped batches through this path.
      If localCount >= localFlushLimit Or flipIndex = instancesToSimulate Or stopRequested
        If isFileOutputEnabled
          LockMutex(fileMutex)
          StoreBatch(@localBatch(), localCount)
          UnlockMutex(fileMutex)
        EndIf
        If finalOnly Or fastGraph : maxDeviation = maxTwice * 0.5 : EndIf
        If fastGraph
          highestBin = #PRIVATE_BINS - 1   ; merge the entire 4 KiB instead of testing each hit
        EndIf
        If plotCollectEnabled And fastMoments
          batchDelta = (0.5 * sumOffset) / localCount
          batchMean = 0.5 * firstTwice + batchDelta
          batchM2 = 0.25 * sumSquares - batchDelta * batchDelta * localCount
          If batchM2 < 0 : batchM2 = 0 : EndIf
        EndIf

        LockMutex(ioMutex)
        totalSamplesWritten + localCount
        If maxDeviation > maxDeviationAbsoluteOverall
          maxDeviationAbsoluteOverall = maxDeviation
          maxDeviationPercentOverall = maxDeviation * 100.0 / flipsNeeded
        EndIf
        If plotCollectEnabled
          MergeDeviationStats(localCount, batchMean, batchM2, maxDeviation)
          If useHistogram
            For j = 0 To highestBin
              plotFrequency(j) + privateBins(j)
            Next
          EndIf
          For j = 0 To overflowCount - 1
            bin = localBins(j)
            plotFrequency(bin) + 1
          Next
        EndIf
        If flipIndex = instancesToSimulate : completedWorkBlockCount + 1 : EndIf
        UnlockMutex(ioMutex)
        If stopRequested : Goto thread_done : EndIf
        ; Clear the private counters outside the critical section.
        If useHistogram
          FillMemory(@privateBins(), (highestBin + 1) * SizeOf(Long))
          highestBin = 0
        EndIf
        If fastGraph
          sumOffset = 0
          sumSquares = 0
        EndIf
        overflowCount = 0
        localCount = 0
        batchMean = 0.0
        batchM2 = 0.0
        If collectToBatch : localFlushLimit = localBatchSamples : EndIf
      EndIf
    Next
  Next

  thread_done:
  If zmmSumBuffer : FreeMemory(zmmSumBuffer) : EndIf
  LockMutex(ioMutex)
  ; One merge per worker, including a partial batch after Stop. Include the
  ; cost in the worker timer, just as for a live histogram.
  If finalOnly And endCount And Not fatalErrorFlag
    For j = 0 To MinIntValue(endCount - 1, maxTwice >> 1)
      plotFrequency(j) + endBins(j)
    Next
  EndIf
  workerThreadsFinished + 1
  If workerThreadsFinished = workerThreadsTotal
    QueryPerformanceCounter_(@runEndTicks)
    lastWorker = #True
  EndIf
  UnlockMutex(ioMutex)
  If lastWorker : PostEvent(#EventThreadFinished, #WinMain, 0, 0, 0) : EndIf

EndProcedure

; =============================================================================
; Persistent worker loop (thread pool)
; - Threads are created once and then wait on poolRunSemaphore for each run.
; - StartSimulation() signals poolRunSemaphore N times to release all workers.
; - To shut down cleanly, set poolQuitFlag=1 and signal N times.
; =============================================================================
Procedure CoinFlipWorkerLoop(threadIndex.q)
  ; Note: Physical threadIndex is fixed at pool creation time (0..#POOL_MAX_THREADS-1).
  ; For each run, assign a *logical* thread index [0..poolActiveThreadCount-1]
  ; using a ticket. Runs can start with any thread count without caring
  ; which physical threads wake first.
  ;
  ; Accuracy improvement:
  ; - Workers first wake on poolRunSemaphore and "arm" at a start barrier.
  ; - When all active workers are armed, the main thread captures runStartTicks
  ;   and releases poolGoSemaphore so hot loops begin after the timestamp.
  Shared poolRunSemaphore.i, poolGoSemaphore.i, poolReadyAllSem.i
  Shared poolQuitFlag.i, poolActiveThreadCount.i
  Shared poolRunTicket.i, poolTicketMutex.i
  Shared poolReadyCount.i, poolReadyMutex.i

  Protected logicalIndex.i
  Protected readyNow.i
  ; Leave the GUI, desktop and stop clock ahead of queued compute work.
  ; Set this once on each persistent worker, including a manually sized pool.
  SetThreadPriority_(GetCurrentThread_(), #THREAD_PRIORITY_BELOW_NORMAL)

  While #True
    WaitSemaphore(poolRunSemaphore)

    If poolQuitFlag
      Break
    EndIf

    ; Assign logical index for this run
    LockMutex(poolTicketMutex)
    logicalIndex = poolRunTicket
    poolRunTicket + 1
    UnlockMutex(poolTicketMutex)

    ; Robustness: normal operation signals exactly poolActiveThreadCount times,
    ; so logicalIndex will always be in range.
    If logicalIndex < 0 Or logicalIndex >= poolActiveThreadCount
      Continue
    EndIf

    ; Arm at the start line (barrier)
    LockMutex(poolReadyMutex)
    poolReadyCount + 1
    readyNow = poolReadyCount
    UnlockMutex(poolReadyMutex)

    If readyNow = poolActiveThreadCount
      SignalSemaphore(poolReadyAllSem) ; last armed worker notifies main thread
    EndIf

    ; Wait for GO signal after timestamp is taken
    WaitSemaphore(poolGoSemaphore)

    If poolQuitFlag
      Break
    EndIf

    CoinFlipSimulation64_RunOnce(logicalIndex)
  Wend
EndProcedure

Global outputFilePath.s

; =============================================================================
; Main program (GUI)
; =============================================================================

Enumeration Gadgets
  #G_MainScroll
  #G_Instances
  #G_Runs
  #G_Flips
  #G_BufferMiB
  #G_LocalBatch
  #G_SamplerMode
  #G_BinomMethod
  #G_BinomK
  #G_ForceKernel
  #G_SaveToFile
  #G_OutputFormat
  #G_OutputPath
  #G_BrowsePath
  #G_ThreadPolicy
  #G_CustomThreads
  #G_Start
  #G_Stop
  #G_Progress
  #G_Derived
  #G_OutputInfo
  #G_Log
  #G_AnalyseLog
  #G_LoadLog
  #G_SaveLog
  #G_AppendFiles
  #G_CopyLog
  #G_ClearLog
  #G_Reset
  #G_LiveGraph
  #G_LoadData
  #G_LblPlotThreshold
  #G_PlotThreshold
  #G_PlotInfo
  #G_PlotCanvas

  ; Static labels and section headings
  #G_LblSettings
  #G_LblInstances
  #G_LblRuns
  #G_LblFlips
  #G_LblBufferMiB
  #G_LblLocalBatch
  #G_LblSamplerHeader
  #G_LblBinomHeader
  #G_LblBinomK
  #G_CltLimit
  #G_LblKernelHeader
  #G_LblThreadHeader
  #G_LblCustomThreads
  #G_LblOutputHeader
  #G_PlanToggle
  #G_PlanLabel
  #G_PlanMode
  #G_PlanLess
  #G_FlipGoal
  #G_PlanMore
  #G_Duration
  #G_Unit
  #G_StopDay
  #G_StopTime
  #G_Estimate
  #G_TestSpeed
  #G_LblLogHeader
  ; Panels are decorative siblings behind the native controls.
  #G_PanelWork
  #G_PanelSampler
  #G_PanelWorkers
  #G_PanelFile
  #G_PanelRun
  #G_PanelPlot
  #G_TitleBar
  #G_MenuRun
  #G_MenuView
  #G_MenuTheme
  #G_MenuHelp
  #G_Minimize
  #G_Maximize
  #G_CloseMain
  #G_Count
EndEnumeration

#TIMER_UI      = 1
#TIMER_UI_MS   = 100
#TIMER_PLOT    = 2
#TIMER_PLOT_MS = #PLOT_UPDATE_INTERVAL_MS

; ----------------------------------------------------------------------------
; Window callback: detect interactive move/resize (for smooth UI)
; ----------------------------------------------------------------------------
#MSG_WM_ENTERSIZEMOVE = $0231
#MSG_WM_EXITSIZEMOVE  = $0232

#MSG_WM_SETREDRAW     = $000B
#MSG_WM_COPY          = $0301
#MSG_EM_GETSEL        = $00B0
#MSG_EM_SETTARGETDEVICE = $0400 + 72
#MSG_WM_KEYDOWN       = $0100
#VK_RETURN            = $0D

; Context-menu handling for the log (EditorGadget / RichEdit)
#MSG_WM_CONTEXTMENU   = $007B
#MSG_WM_NULL          = $0000
#GWL_WNDPROC          = -4
#GWL_STYLE            = -16
#GWL_EXSTYLE          = -20
#TPM_RIGHTBUTTON      = $0002
#ES_AUTOHSCROLL       = $0080
#WS_HSCROLL           = $00100000
#SW_SHOWNORMAL        = 1

Structure WORKAREA_RECT
  left.l
  top.l
  right.l
  bottom.l
EndStructure

Structure LOGPOINT
  x.l
  y.l
EndStructure

Global gLogOldProc.i
Global gAnalysisOldProc.i
Global gAnalysisWindow.i

; SetWindowPos flags (local definitions for portability)
#SWP_NOSIZE      = $0001
#SWP_NOMOVE      = $0002
#SWP_NOZORDER    = $0004
#SWP_NOACTIVATE  = $0010
#WS_CLIPCHILDREN  = $02000000
#WS_CLIPSIBLINGS  = $04000000
#RDW_INVALIDATE  = $0001
#RDW_NOERASE      = $0020
#RDW_ALLCHILDREN = $0080
#RDW_UPDATENOW   = $0100

Global gInSizeMove.i
Global gNeedPlotRedraw.i
Global gAwaitingFirstPlot.i   ; UI thread only, until the first live frame is ready
Global gBaseTitle.s
Global gFontUi.i, gFontHeading.i
Global gFontUiSize.i
Global gViewScalePct.i = #VIEW_SCALE_DEFAULT
Global gAppendLogExports.i = 0
Global gAppendAnalysisExports.i = 0
Global gRedrawBatchDepth.i
Global gHandlingConfigComboEvent.i
Global previousUiPriority.i, uiPriorityRaised.i
Global gLastSamplerMode.i = -1
Global gLastBinomialMethod.i, gLastBitMethod.i
Global Dim gCommitEditOldProc.i(#G_Count - 1)

; Win32 handles the actual frame and its resize borders. The client area owns
; both visible rows so that zooming Coinflip never changes Windows preferences.
#MENU_RUN = 3
#MENU_VIEW = 0
#MENU_HELP = 4
#MENU_THEME = 5
#THEME_LAST = #Menu_ThemePeach - #Menu_ThemeTeal
#TITLE_BAR_H = 32
#MENU_STRIP_H = 26
#CF_DPICHANGED = $02E0
Global monitorDpi.i = 96, fitWindow.i = #True, titlePixels.i
Global virtualScale.d = 1.125, dpiForWindowFn.i
Global chromeHot.i = -1, chromeReady.i
Global restoredFrameDepth.i
#BAR_PROC = "Coinflip.BarProc"
#BAR_ID = "Coinflip.BarId"

Structure CoinMonitor
  size.l
  screen.RECT
  work.RECT
  flags.l
EndStructure

Structure CoinMouse
  size.l
  flags.l
  hwnd.i
  hover.l
EndStructure

; Native checkboxes keep their tab order, keyboard and accessibility behaviour.
; Store each original window procedure on its own control for safe forwarding.
#CHECK_PROC_KEY = "Coinflip.CheckProc"

; Compose a checkbox or title button in a private DC, including its background.
Structure ControlBuffer
  dc.i
  bitmap.i
  previous.i
  size.RECT
EndStructure

Procedure.i BeginControlBuffer(hwnd.i, target.i, *b.ControlBuffer)
  If Not target Or Not GetClientRect_(hwnd, @*b\size) : ProcedureReturn 0 : EndIf
  If *b\size\right < 1 Or *b\size\bottom < 1 : ProcedureReturn 0 : EndIf
  *b\dc = CreateCompatibleDC_(target)
  If Not *b\dc : ProcedureReturn 0 : EndIf
  *b\bitmap = CreateCompatibleBitmap_(target, *b\size\right, *b\size\bottom)
  If *b\bitmap
    *b\previous = SelectObject_(*b\dc, *b\bitmap)
    If *b\previous : ProcedureReturn *b\dc : EndIf
    DeleteObject_(*b\bitmap)
  EndIf
  DeleteDC_(*b\dc)
  ProcedureReturn 0
EndProcedure

Procedure EndControlBuffer(target.i, *b.ControlBuffer)
  BitBlt_(target, 0, 0, *b\size\right, *b\size\bottom, *b\dc, 0, 0, #SRCCOPY)
  SelectObject_(*b\dc, *b\previous)
  DeleteObject_(*b\bitmap)
  DeleteDC_(*b\dc)
EndProcedure

Procedure PaintOptionCheck(hwnd.i, dc.i)
  Protected area.RECT, square.RECT, caption.RECT
  Protected brush.i, pen.i, oldPen.i, oldFont.i, font.i, side.i, x.i, y.i
  Protected colour.l = RGB(14, 52, 127)
  Protected foreground.l = uiInk
  Protected checked.i = Bool(SendMessage_(hwnd, #BM_GETCHECK, 0, 0) = #BST_CHECKED)
  GetClientRect_(hwnd, @area)
  If area\right < 2 Or area\bottom < 2 : ProcedureReturn : EndIf
  If Not IsWindowEnabled_(hwnd) : foreground = uiMuted : EndIf
  brush = CreateSolidBrush_(uiPaper)
  FillRect_(dc, @area, brush)
  DeleteObject_(brush)

  side = MaxIntValue(10, area\bottom * 3 / 5)
  x = 1
  y = (area\bottom - side) / 2
  SetRect_(@square, x, y, x + side, y + side)
  FillRect_(dc, @square, GetStockObject_(#WHITE_BRUSH))
  If checked
    brush = CreateSolidBrush_(colour)
  Else
    brush = CreateSolidBrush_(uiMuted)
  EndIf
  FrameRect_(dc, @square, brush)
  If side >= 18
    InflateRect_(@square, -1, -1)
    FrameRect_(dc, @square, brush)
  EndIf
  DeleteObject_(brush)
  If checked
    pen = CreatePen_(#PS_SOLID, MaxIntValue(2, side / 6), colour)
    oldPen = SelectObject_(dc, pen)
    MoveToEx_(dc, x + side / 5, y + side / 2, 0)
    LineTo_(dc, x + side * 2 / 5, y + side * 3 / 4)
    LineTo_(dc, x + side * 4 / 5, y + side / 4)
    SelectObject_(dc, oldPen)
    DeleteObject_(pen)
  EndIf

  font = SendMessage_(hwnd, #WM_GETFONT, 0, 0)
  If font : oldFont = SelectObject_(dc, font) : EndIf
  SetBkMode_(dc, #TRANSPARENT)
  SetTextColor_(dc, foreground)
  SetRect_(@caption, x + side + side / 3, 0, area\right, area\bottom)
  Protected label.s = Space(64)
  GetWindowText_(hwnd, @label, 65)
  DrawText_(dc, label, -1, @caption, #DT_LEFT | #DT_VCENTER | #DT_SINGLELINE)
  If GetFocus_() = hwnd : DrawFocusRect_(dc, @caption) : EndIf
  If oldFont : SelectObject_(dc, oldFont) : EndIf
EndProcedure

Procedure.i OptionCheckWndProc(hwnd.i, msg.i, wp.i, lp.i)
  Protected paint.PAINTSTRUCT, dc.i, result.i
  Protected original.i = GetProp_(hwnd, #CHECK_PROC_KEY)
  If Not original : ProcedureReturn DefWindowProc_(hwnd, msg, wp, lp) : EndIf
  Select msg
    Case #WM_NCDESTROY
      RemoveProp_(hwnd, #CHECK_PROC_KEY)
      ProcedureReturn CallWindowProc_(original, hwnd, msg, wp, lp)
    Case #WM_PAINT
      dc = BeginPaint_(hwnd, @paint)
      Protected scratch.ControlBuffer
      If gRedrawBatchDepth = 0 And BeginControlBuffer(hwnd, dc, @scratch)
        PaintOptionCheck(hwnd, scratch\dc)
        EndControlBuffer(dc, @scratch)
      EndIf
      EndPaint_(hwnd, @paint)
      ProcedureReturn 0
    Case #WM_PRINTCLIENT
      If wp : PaintOptionCheck(hwnd, wp) : EndIf
      ProcedureReturn 0
    Case #WM_ERASEBKGND
      ProcedureReturn 1
    Case #BM_SETCHECK, #BM_SETSTATE, #WM_ENABLE, #WM_SETFOCUS, #WM_KILLFOCUS, #WM_SETFONT, #WM_LBUTTONUP, #WM_KEYUP
      result = CallWindowProc_(original, hwnd, msg, wp, lp)
      InvalidateRect_(hwnd, 0, #False)
      ProcedureReturn result
  EndSelect
  ProcedureReturn CallWindowProc_(original, hwnd, msg, wp, lp)
EndProcedure

Procedure StyleCheckBox(gadget.i)
  Protected hwnd.i = GadgetID(gadget)
  Protected original.i = GetWindowLongPtr_(hwnd, #GWL_WNDPROC)
  If original And SetProp_(hwnd, #CHECK_PROC_KEY, original)
    If Not SetWindowLongPtr_(hwnd, #GWL_WNDPROC, @OptionCheckWndProc())
      RemoveProp_(hwnd, #CHECK_PROC_KEY)
    EndIf
  EndIf
EndProcedure

; The shell tracks the maximize target on the top-level window. Use the
; button's actual screen rectangle so DPI rounding and negative origins agree.
Procedure.i IsMaximizePoint(x.i, y.i)
  Protected box.RECT
  If chromeReady And IsGadget(#G_Maximize) And GetWindowRect_(GadgetID(#G_Maximize), @box)
    ProcedureReturn Bool(x >= box\left And x < box\right And y >= box\top And y < box\bottom)
  EndIf
  ProcedureReturn #False
EndProcedure

; The title covers the restored top edge. Keep that edge draggable for
; resizing, leaving the centre of even a small caption button clickable.
Procedure.i TopResizeHit(hwnd.i, packed.i)
  Protected bounds.RECT
  Protected x.w = packed & $FFFF, y.w = (packed >> 16) & $FFFF
  Protected depth.i = MinIntValue(restoredFrameDepth, titlePixels / 3)
  If depth <= 0 Or IsZoomed_(hwnd) Or Not GetWindowRect_(hwnd, @bounds) : ProcedureReturn 0 : EndIf
  If y < bounds\top Or y >= bounds\top + depth Or x < bounds\left Or x >= bounds\right
    ProcedureReturn 0
  EndIf
  If x < bounds\left + restoredFrameDepth + depth : ProcedureReturn #HTTOPLEFT : EndIf
  If x >= bounds\right - restoredFrameDepth - depth : ProcedureReturn #HTTOPRIGHT : EndIf
  ProcedureReturn #HTTOP
EndProcedure

Procedure.i MainWinCB(hWnd.i, uMsg.i, wParam.i, lParam.i)
  Protected *rect.RECT, oldTop.i, oldBottom.i, cursor.POINT
  Static maximizePressed.i
  ; PureBasic can forward child messages to this callback. Only the top-level
  ; frame has our caption. A scroll area must keep its native client origin.
  If hWnd <> WindowID(#WinMain) : ProcedureReturn #PB_ProcessPureBasicEvents : EndIf
  Select uMsg
    Case #WM_NCCALCSIZE
      ; Let Windows size the sides and bottom. A maximized frame extends
      ; above the work area. On restore or Snap, paint up to the top edge.
      If lParam
        *rect = lParam
        oldTop = *rect\top
        oldBottom = *rect\bottom
        DefWindowProc_(hWnd, uMsg, wParam, lParam)
        *rect\top = oldTop
        If IsZoomed_(hWnd)
          *rect\top + (oldBottom - *rect\bottom)
        ElseIf Not IsIconic_(hWnd)
          restoredFrameDepth = MaxIntValue(0, oldBottom - *rect\bottom)
        EndIf
        ProcedureReturn 0
      EndIf
    Case #WM_NCHITTEST
      Protected edge.i = TopResizeHit(hWnd, lParam)
      If edge : ProcedureReturn edge : EndIf
      ; Signed coordinates also work to the left of the primary display.
      cursor\x = (lParam & $FFFF)
      cursor\y = (lParam >> 16) & $FFFF
      If cursor\x >= 32768 : cursor\x - 65536 : EndIf
      If cursor\y >= 32768 : cursor\y - 65536 : EndIf
      If IsMaximizePoint(cursor\x, cursor\y) : ProcedureReturn #HTMAXBUTTON : EndIf
      ScreenToClient_(hWnd, @cursor)
      Protected bounds.RECT
      GetClientRect_(hWnd, @bounds)
      If cursor\x >= 0 And cursor\x < bounds\right And cursor\y >= 0 And cursor\y < bounds\bottom
        If cursor\y < titlePixels
          If cursor\x < titlePixels : ProcedureReturn #HTSYSMENU : EndIf
          ProcedureReturn #HTCAPTION
        EndIf
        ProcedureReturn #HTCLIENT
      EndIf
    Case #WM_NCLBUTTONDOWN, #WM_NCLBUTTONDBLCLK
      ; The system's click tracker uses its own caption dimensions. Keep the
      ; press inside our scaled button and send the standard command on release.
      If wParam = #HTMAXBUTTON And chromeReady
        SetCapture_(hWnd)
        maximizePressed = Bool(GetCapture_() = hWnd)
        ProcedureReturn 0
      EndIf
    Case #WM_LBUTTONUP, #WM_NCLBUTTONUP
      If maximizePressed
        maximizePressed = #False
        If GetCapture_() = hWnd : ReleaseCapture_() : EndIf
        If GetCursorPos_(@cursor) And IsMaximizePoint(cursor\x, cursor\y)
          If IsZoomed_(hWnd)
            PostMessage_(hWnd, #WM_SYSCOMMAND, #SC_RESTORE, 0)
          Else
            PostMessage_(hWnd, #WM_SYSCOMMAND, #SC_MAXIMIZE, 0)
          EndIf
        EndIf
        ProcedureReturn 0
      EndIf
    Case #WM_CAPTURECHANGED, #WM_CANCELMODE
      maximizePressed = #False
    Case #WM_NCMOUSEMOVE
      ; Windows handles the hover delay and the Snap Layouts flyout.
      If wParam = #HTMAXBUTTON And chromeReady
        If chromeHot <> #G_Maximize
          Protected track.CoinMouse
          track\size = SizeOf(CoinMouse)
          track\flags = #TME_NONCLIENT | #TME_LEAVE
          track\hwnd = hWnd
          TrackMouseEvent_(@track)
          chromeHot = #G_Maximize
          InvalidateRect_(GadgetID(#G_Maximize), 0, #False)
        EndIf
      ElseIf chromeHot = #G_Maximize
        chromeHot = -1
        InvalidateRect_(GadgetID(#G_Maximize), 0, #False)
      EndIf
    Case #WM_NCMOUSELEAVE
      If chromeHot = #G_Maximize And IsGadget(#G_Maximize)
        chromeHot = -1
        InvalidateRect_(GadgetID(#G_Maximize), 0, #False)
      EndIf
    Case #CF_DPICHANGED
      monitorDpi = wParam & $FFFF
      *rect = lParam
      If *rect And Not IsIconic_(hWnd)
        SetWindowPos_(hWnd, 0, *rect\left, *rect\top, *rect\right - *rect\left, *rect\bottom - *rect\top, #SWP_NOZORDER | #SWP_NOACTIVATE)
      EndIf
      If chromeReady : PostEvent(#EventRefreshDpi, #WinMain, 0, 0, 0) : EndIf
      ProcedureReturn 0
    Case #WM_DISPLAYCHANGE, #WM_SETTINGCHANGE
      If chromeReady : PostEvent(#EventRefreshDpi, #WinMain, 0, 0, 0) : EndIf
    Case #MSG_WM_ENTERSIZEMOVE
      gInSizeMove = 1

    Case #MSG_WM_EXITSIZEMOVE
      gInSizeMove = 0
      gNeedPlotRedraw = 1
  EndSelect

  ProcedureReturn #PB_ProcessPureBasicEvents

EndProcedure

; ----------------------------------------------------------------------------
; Log control subclass: show popup menu on right-click even when PB gadget events
; don't report #PB_EventType_RightClick for the EditorGadget / RichEdit.
; ----------------------------------------------------------------------------
Procedure.i LogWndProc(hWnd.i, uMsg.i, wParam.i, lParam.i)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows

    Select uMsg
      Case #MSG_WM_CONTEXTMENU
        ; lParam = screen coordinates (x,y). If -1, Windows indicates "keyboard context menu".
        Protected x.i = lParam & $FFFF
        Protected y.i = (lParam >> 16) & $FFFF

        If x = $FFFF And y = $FFFF
          Protected pt.LOGPOINT
          GetCursorPos_(@pt)
          x = pt\x
          y = pt\y
        EndIf

        ; Use the WinAPI popup tracking so it always appears at the requested point.
        ; This will generate a normal #PB_Event_Menu in the main event loop.
        SetForegroundWindow_(WindowID(#WinMain))
        TrackPopupMenu_(MenuID(1), #TPM_RIGHTBUTTON, x, y, 0, WindowID(#WinMain), 0)
        PostMessage_(WindowID(#WinMain), #MSG_WM_NULL, 0, 0)

        ProcedureReturn 0
    EndSelect

    If gLogOldProc
      ProcedureReturn CallWindowProc_(gLogOldProc, hWnd, uMsg, wParam, lParam)
    Else
      ProcedureReturn DefWindowProc_(hWnd, uMsg, wParam, lParam)
    EndIf

  CompilerEndIf

  ProcedureReturn 0
EndProcedure

Procedure.i AnalysisWndProc(hWnd.i, uMsg.i, wParam.i, lParam.i)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows

    Select uMsg
      Case #MSG_WM_CONTEXTMENU
        Protected x.i = lParam & $FFFF
        Protected y.i = (lParam >> 16) & $FFFF

        If x = $FFFF And y = $FFFF
          Protected pt.LOGPOINT
          GetCursorPos_(@pt)
          x = pt\x
          y = pt\y
        EndIf

        If gAnalysisWindow And IsWindow(gAnalysisWindow)
          SetForegroundWindow_(WindowID(gAnalysisWindow))
          TrackPopupMenu_(MenuID(2), #TPM_RIGHTBUTTON, x, y, 0, WindowID(gAnalysisWindow), 0)
          PostMessage_(WindowID(gAnalysisWindow), #MSG_WM_NULL, 0, 0)
        EndIf

        ProcedureReturn 0
    EndSelect

    If gAnalysisOldProc
      ProcedureReturn CallWindowProc_(gAnalysisOldProc, hWnd, uMsg, wParam, lParam)
    Else
      ProcedureReturn DefWindowProc_(hWnd, uMsg, wParam, lParam)
    EndIf

  CompilerEndIf

  ProcedureReturn 0
EndProcedure

Procedure.i CommitEditGadgetFromHwnd(hWnd.i)
  Protected gadget.i

  For gadget = 0 To #G_Count - 1
    If IsGadget(gadget) And GadgetID(gadget) = hWnd
      ProcedureReturn gadget
    EndIf
  Next

  ProcedureReturn -1
EndProcedure

Procedure.i CommitEditWndProc(hWnd.i, uMsg.i, wParam.i, lParam.i)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    Protected gadget.i = CommitEditGadgetFromHwnd(hWnd)

    If uMsg = #MSG_WM_KEYDOWN And wParam = #VK_RETURN
      If gadget >= 0
        PostEvent(#EventEditCommit, #WinMain, gadget, 0, gadget)
        ProcedureReturn 0
      EndIf
    EndIf

    If gadget >= 0 And gCommitEditOldProc(gadget)
      ProcedureReturn CallWindowProc_(gCommitEditOldProc(gadget), hWnd, uMsg, wParam, lParam)
    EndIf

    ProcedureReturn DefWindowProc_(hWnd, uMsg, wParam, lParam)
  CompilerEndIf

  ProcedureReturn 0
EndProcedure

Procedure SubclassCommitEditGadget(gadget.i)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    If gadget >= 0 And gadget < #G_Count And IsGadget(gadget)
      If gCommitEditOldProc(gadget) = 0
        gCommitEditOldProc(gadget) = SetWindowLongPtr_(GadgetID(gadget), #GWL_WNDPROC, @CommitEditWndProc())
      EndIf
    EndIf
  CompilerEndIf
EndProcedure

Procedure SubclassCommitEditGadgets()
  SubclassCommitEditGadget(#G_Instances)
  SubclassCommitEditGadget(#G_Runs)
  SubclassCommitEditGadget(#G_Flips)
  SubclassCommitEditGadget(#G_BufferMiB)
  SubclassCommitEditGadget(#G_LocalBatch)
  SubclassCommitEditGadget(#G_BinomK)
  SubclassCommitEditGadget(#G_CustomThreads)
  SubclassCommitEditGadget(#G_PlotThreshold)
EndProcedure

Procedure EnableStableChildRedrawHwnd(hWnd.i)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    If hWnd
      ; Keep parent paints out of child controls, especially the six panel faces.
      Protected style.i = GetWindowLongPtr_(hWnd, #GWL_STYLE)
      Protected newStyle.i = style | #WS_CLIPCHILDREN | #WS_CLIPSIBLINGS
      If newStyle <> style
        SetWindowLongPtr_(hWnd, #GWL_STYLE, newStyle)
      EndIf
    EndIf
  CompilerEndIf
EndProcedure

Procedure BeginUiRedrawBatch()
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    If gRedrawBatchDepth = 0
      If IsWindow(#WinMain)
        SendMessage_(WindowID(#WinMain), #MSG_WM_SETREDRAW, 0, 0)
      EndIf
      If IsGadget(#G_MainScroll)
        SendMessage_(GadgetID(#G_MainScroll), #MSG_WM_SETREDRAW, 0, 0)
      EndIf
    EndIf
    gRedrawBatchDepth + 1
  CompilerEndIf
EndProcedure

; Only composite the whole tree for a layout change. Live updates normally
; invalidate just one control, even on very wide monitors.
Procedure PresentLayout()
  Protected main.i = WindowID(#WinMain), parent.i, style.i = GetWindowLongPtr_(main, #GWL_EXSTYLE)
  Protected composite.i = Bool((GetClassLongPtr_(main, #GCL_STYLE) & (#CS_OWNDC | #CS_CLASSDC | #CS_PARENTDC)) = 0 And (style & #WS_EX_COMPOSITED) = 0)
  If composite : SetWindowLongPtr_(main, #GWL_EXSTYLE, style | #WS_EX_COMPOSITED) : EndIf
  RedrawWindow_(main, 0, 0, #RDW_INVALIDATE | #RDW_NOERASE | #RDW_ALLCHILDREN | #RDW_FRAME)
  ; Only the clipped parent margins need a fresh background after a resize.
  parent = GetParent_(GadgetID(#G_PanelWork))
  While parent
    RedrawWindow_(parent, 0, 0, #RDW_INVALIDATE | #RDW_ERASE | #RDW_NOCHILDREN)
    If parent = main : Break : EndIf
    parent = GetParent_(parent)
  Wend
  RedrawWindow_(main, 0, 0, #RDW_UPDATENOW | #RDW_ALLCHILDREN)
  If composite : SetWindowLongPtr_(main, #GWL_EXSTYLE, style) : EndIf
EndProcedure

Procedure EndUiRedrawBatch()
  If gRedrawBatchDepth < 1 : ProcedureReturn : EndIf
  gRedrawBatchDepth - 1
  If gRedrawBatchDepth : ProcedureReturn : EndIf
  If IsGadget(#G_MainScroll)
    SendMessage_(GadgetID(#G_MainScroll), #MSG_WM_SETREDRAW, 1, 0)
  EndIf
  If IsWindow(#WinMain)
    SendMessage_(WindowID(#WinMain), #MSG_WM_SETREDRAW, 1, 0)
    PresentLayout()
  EndIf
EndProcedure

; Keep each finished image until its replacement is complete. Paint messages
; during a drag can reuse the last graph without rerunning the histogram pass.
#FRAME_ID = "Coinflip.FrameId"
Global Dim canvasFrame.i(#G_Count - 1)
Global Dim canvasProc.i(#G_Count - 1)

Procedure.i CanvasSize(id.i, *w.Integer, *h.Integer)
  Protected area.RECT
  If Not GetClientRect_(GadgetID(id), @area) : ProcedureReturn #False : EndIf
  *w\i = area\right : *h\i = area\bottom
  ProcedureReturn Bool(*w\i > 0 And *h\i > 0)
EndProcedure

Procedure PaintCanvasFrame(id.i, target.i)
  Protected frame.i = canvasFrame(id), w.i, h.i, dc.i, old.i
  If Not target Or Not frame Or Not CanvasSize(id, @w, @h) : ProcedureReturn : EndIf
  dc = CreateCompatibleDC_(target)
  If dc
    old = SelectObject_(dc, ImageID(frame))
    If old
      If ImageWidth(frame) = w And ImageHeight(frame) = h
        BitBlt_(target, 0, 0, w, h, dc, 0, 0, #SRCCOPY)
      Else
        StretchBlt_(target, 0, 0, w, h, dc, 0, 0, ImageWidth(frame), ImageHeight(frame), #SRCCOPY)
      EndIf
      SelectObject_(dc, old)
    EndIf
    DeleteDC_(dc)
  EndIf
EndProcedure

Procedure.i CanvasFrameProc(hwnd.i, msg.i, wp.i, lp.i)
  Protected id.i = GetProp_(hwnd, #FRAME_ID) - 1, paint.PAINTSTRUCT, dc.i
  If id < 0 Or id >= #G_Count : ProcedureReturn DefWindowProc_(hwnd, msg, wp, lp) : EndIf
  Protected original.i = canvasProc(id)
  Select msg
    Case #WM_NCDESTROY
      RemoveProp_(hwnd, #FRAME_ID)
      If canvasFrame(id) : FreeImage(canvasFrame(id)) : canvasFrame(id) = 0 : EndIf
      canvasProc(id) = 0
    Case #WM_ERASEBKGND
      ProcedureReturn 1
    Case #WM_PAINT
      dc = BeginPaint_(hwnd, @paint)
      If gRedrawBatchDepth = 0 : PaintCanvasFrame(id, dc) : EndIf
      EndPaint_(hwnd, @paint)
      ProcedureReturn 0
    Case #WM_PRINTCLIENT, #WM_PRINT
      PaintCanvasFrame(id, wp)
      ProcedureReturn 0
  EndSelect
  ProcedureReturn CallWindowProc_(original, hwnd, msg, wp, lp)
EndProcedure

Procedure InstallCanvasFrames()
  Protected id.i, hwnd.i
  EnableStableChildRedrawHwnd(GetParent_(GadgetID(#G_PanelWork)))
  For id = 0 To #G_Count - 1
    If IsGadget(id) And GadgetType(id) = #PB_GadgetType_Canvas
      hwnd = GadgetID(id)
      EnableStableChildRedrawHwnd(hwnd)
      If id >= #G_PanelWork And id <= #G_PanelPlot
        SetWindowPos_(hwnd, #HWND_BOTTOM, 0, 0, 0, 0, #SWP_NOMOVE | #SWP_NOSIZE | #SWP_NOACTIVATE)
      EndIf
      If SetProp_(hwnd, #FRAME_ID, id + 1)
        canvasProc(id) = SetWindowLongPtr_(hwnd, #GWL_WNDPROC, @CanvasFrameProc())
        If Not canvasProc(id) : RemoveProp_(hwnd, #FRAME_ID) : EndIf
      EndIf
    EndIf
  Next
EndProcedure

Procedure PresentBufferedCanvasImage(id.i, image.i)
  If Not image : ProcedureReturn : EndIf
  If IsGadget(id) And GadgetType(id) = #PB_GadgetType_Canvas
    If canvasProc(id)
      Protected old.i = canvasFrame(id)
      canvasFrame(id) = image
      If old : FreeImage(old) : EndIf
      If gRedrawBatchDepth = 0 : InvalidateRect_(GadgetID(id), 0, #False) : EndIf
      ProcedureReturn
    EndIf
    ; Fallback if Windows refused to subclass this control.
    If StartDrawing(CanvasOutput(id))
      DrawImage(ImageID(image), 0, 0)
      StopDrawing()
    EndIf
  EndIf
  FreeImage(image)
EndProcedure

; ------------------------------------------------------------------------------
; DPI / scaling helpers
; ------------------------------------------------------------------------------
; PureBasic gadget/window coordinates are DPI-aware logical units. Keep layout
; constants in those units and bridge only when calling Win32 APIs, which return
; or expect physical pixels.
; ------------------------------------------------------------------------------
; GetSystemMetrics indices (for portability)
#SM_CXSCREEN = 0
#SM_CYSCREEN = 1
#SM_CXVSCROLL = 2
#SM_CYHSCROLL = 3
#SPI_GETWORKAREA = 48

Procedure InitDpiScale()
  ; Request per-monitor v2 before creating any windows. Keep a system-DPI
  ; fallback for versions of Windows without these two entry points.
  Protected user.i = GetModuleHandle_("user32.dll")
  Protected setContext.i = GetProcAddress_(user, "SetThreadDpiAwarenessContext")
  dpiForWindowFn = GetProcAddress_(user, "GetDpiForWindow")
  If setContext : CallFunctionFast(setContext, -4) : EndIf
  monitorDpi = MaxIntValue(1, DesktopScaledX(96))
EndProcedure

Procedure.i PhysToPB_X(px.i)
  ProcedureReturn DesktopUnscaledX(px)
EndProcedure

Procedure.i PhysToPB_Y(py.i)
  ProcedureReturn DesktopUnscaledY(py)
EndProcedure

Procedure.i PBToPhys_X(x.i)
  ProcedureReturn DesktopScaledX(x)
EndProcedure

Procedure.i PBToPhys_Y(y.i)
  ProcedureReturn DesktopScaledY(y)
EndProcedure

Procedure.i GetMainWorkAreaPhys(*work.WORKAREA_RECT)
  If *work = 0 : ProcedureReturn 0 : EndIf

  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    Protected info.CoinMonitor, monitor.i
    If IsWindow(#WinMain)
      monitor = MonitorFromWindow_(WindowID(#WinMain), 2)
      info\size = SizeOf(CoinMonitor)
      If monitor And GetMonitorInfo_(monitor, @info)
        CopyMemory(@info\work, *work, SizeOf(RECT))
        ProcedureReturn 1
      EndIf
    EndIf
    If SystemParametersInfo_(#SPI_GETWORKAREA, 0, *work, 0)
      ProcedureReturn 1
    EndIf

    *work\left = 0
    *work\top = 0
    *work\right = GetSystemMetrics_(#SM_CXSCREEN)
    *work\bottom = GetSystemMetrics_(#SM_CYSCREEN)
    If *work\right > 0 And *work\bottom > 0
      ProcedureReturn 1
    EndIf
  CompilerEndIf

  ProcedureReturn 0
EndProcedure

Procedure SetMainWindowFrameSize(frameW_PB.i, frameH_PB.i)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    Protected hWnd.i = WindowID(#WinMain)
    If hWnd
      ; SetWindowPos() uses physical pixels; the caller passes PureBasic units.
      SetWindowPos_(hWnd, 0, 0, 0, PBToPhys_X(frameW_PB), PBToPhys_Y(frameH_PB), #SWP_NOMOVE | #SWP_NOZORDER | #SWP_NOACTIVATE)
    EndIf
  CompilerEndIf
EndProcedure

Declare.i UiScaleXInt(value.i)
Declare.i UiScaleYInt(value.i)
Declare SetMainWindowStartupFrame(preferredW_PB.i, preferredH_PB.i)

Procedure ApplyMainWindowScaleBounds()
  Protected work.WORKAREA_RECT, dpi.i
  If dpiForWindowFn
    dpi = CallFunctionFast(dpiForWindowFn, WindowID(#WinMain))
    If dpi > 0 : monitorDpi = dpi : EndIf
  EndIf
  If GetMainWorkAreaPhys(@work)
    ; Minimize the frame constraint on small displays. Scroll only when the
    ; configured zoom or the readability floor needs more room.
    ; Accept narrow Snap Layout zones. The main scroll area keeps every
    ; control reachable below the minimum readable scale.
    Protected minW.i = MinIntValue(330 * monitorDpi / 96, (work\right - work\left) * 9 / 10)
    Protected minH.i = MinIntValue(260 * monitorDpi / 96, (work\bottom - work\top) * 9 / 10)
    WindowBounds(#WinMain, PhysToPB_X(minW), PhysToPB_Y(minH), #PB_Ignore, #PB_Ignore)
  EndIf
EndProcedure

Procedure SetMainWindowStartupFrame(preferredW_PB.i, preferredH_PB.i)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    Protected hWnd.i = WindowID(#WinMain)
    If hWnd = 0 : ProcedureReturn : EndIf

    Protected work.WORKAREA_RECT
    Protected marginX.i = #WIN_SCREEN_MARGIN
    Protected marginY.i = #WIN_SCREEN_MARGIN
    Protected workW.i, workH.i, targetW.i, targetH.i, targetX.i, targetY.i
    Protected minW.i = UiScaleXInt(#WIN_MIN_W)
    Protected minH.i = UiScaleYInt(#WIN_MIN_H)

    If marginX < 8 : marginX = 8 : EndIf
    If marginY < 8 : marginY = 8 : EndIf

    If GetMainWorkAreaPhys(@work)
      workW = work\right - work\left
      workH = work\bottom - work\top
    Else
      work\left = 0
      work\top = 0
      workW = GetSystemMetrics_(#SM_CXSCREEN)
      workH = GetSystemMetrics_(#SM_CYSCREEN)
    EndIf

    ; Win32 window positioning uses physical pixels. Keep all work-area math in
    ; physical pixels, then PureBasic gadget layout converts back to PB units.
    targetW = PBToPhys_X(preferredW_PB)
    targetH = PBToPhys_Y(preferredH_PB)

    If targetW > workW - (marginX * 2) : targetW = workW - (marginX * 2) : EndIf
    If targetH > workH - (marginY * 2) : targetH = workH - (marginY * 2) : EndIf

    If targetW < minW : targetW = minW : EndIf
    If targetH < minH : targetH = minH : EndIf
    If targetW > workW : targetW = workW : EndIf
    If targetH > workH : targetH = workH : EndIf

    targetX = work\left + (workW - targetW) / 2
    targetY = work\top + (workH - targetH) / 2
    If targetX < work\left : targetX = work\left : EndIf
    If targetY < work\top : targetY = work\top : EndIf

    SetWindowPos_(hWnd, 0, targetX, targetY, targetW, targetH, #SWP_NOZORDER | #SWP_NOACTIVATE)
  CompilerElse
    SetMainWindowFrameSize(preferredW_PB, preferredH_PB)
  CompilerEndIf
EndProcedure

Procedure UpdateMainWindowTitle()
  If IsWindow(#WinMain) = 0 : ProcedureReturn : EndIf

  SetWindowTitle(#WinMain, gBaseTitle)
EndProcedure

Procedure.i ClampUiFontSize(fontSize.i)
  If fontSize < 5 : fontSize = 5 : EndIf
  If fontSize > 64 : fontSize = 64 : EndIf
  ProcedureReturn fontSize
EndProcedure

Procedure.i NormalizeViewScale(percent.i)
  Select percent
    Case 50, 75, 100, 125, 150
      ProcedureReturn percent
  EndSelect
  ProcedureReturn #VIEW_SCALE_DEFAULT
EndProcedure

Procedure.s ViewPreferencesPath()
  Protected dir.s

  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    dir = GetEnvironmentVariable("APPDATA")
    If dir <> ""
      dir + "\Coinflip"
      CreateDirectory(dir)
      ProcedureReturn dir + "\Coinflip.ini"
    EndIf
  CompilerEndIf

  ProcedureReturn GetHomeDirectory() + "Coinflip.ini"
EndProcedure

; Keep white fields, the dark blue tick and both plot markers consistent.
; Store the theme as a zero-based preference independent of the menu IDs.
Procedure SetPalette(choice.i)
  If choice < 0 Or choice > #THEME_LAST : choice = 0 : EndIf
  gTheme = choice
  Select #Menu_ThemeTeal + choice
    Case #Menu_ThemeSky
      uiBackdrop = RGB(230,240,252) : uiSummary = RGB(235,244,255)
      uiInk = RGB(27,54,87) : uiMuted = RGB(71,95,123)
      uiAccent = RGB(34,94,156) : uiWash = RGB(225,240,255)
      uiRule = RGB(205,223,243) : uiBand = RGB(181,216,251)
      uiGrid = RGB(234,242,251) : uiHover = RGB(52,88,119)
      uiShadowLight = RGB(223,234,250) : uiShadowMid = RGB(216,228,244) : uiShadowDark = RGB(200,216,237)

    Case #Menu_ThemeSage
      uiBackdrop = RGB(232,241,232) : uiSummary = RGB(237,246,237)
      uiInk = RGB(34,62,51) : uiMuted = RGB(72,100,83)
      uiAccent = RGB(46,105,75) : uiWash = RGB(227,242,231)
      uiRule = RGB(207,223,210) : uiBand = RGB(185,221,196)
      uiGrid = RGB(235,243,235) : uiHover = RGB(64,94,77)
      uiShadowLight = RGB(225,235,225) : uiShadowMid = RGB(217,229,218) : uiShadowDark = RGB(203,218,206)

    Case #Menu_ThemeLavender
      uiBackdrop = RGB(238,234,248) : uiSummary = RGB(243,239,252)
      uiInk = RGB(54,41,79) : uiMuted = RGB(98,86,118)
      uiAccent = RGB(105,69,148) : uiWash = RGB(239,231,251)
      uiRule = RGB(222,213,239) : uiBand = RGB(213,194,242)
      uiGrid = RGB(240,236,250) : uiHover = RGB(85,65,111)
      uiShadowLight = RGB(232,226,244) : uiShadowMid = RGB(225,218,240) : uiShadowDark = RGB(212,203,231)

    Case #Menu_ThemeRose
      uiBackdrop = RGB(250,234,238) : uiSummary = RGB(255,240,243)
      uiInk = RGB(80,43,60) : uiMuted = RGB(116,84,99)
      uiAccent = RGB(150,61,98) : uiWash = RGB(252,230,237)
      uiRule = RGB(237,211,222) : uiBand = RGB(244,190,210)
      uiGrid = RGB(249,237,242) : uiHover = RGB(113,70,90)
      uiShadowLight = RGB(245,226,232) : uiShadowMid = RGB(239,218,225) : uiShadowDark = RGB(230,203,213)

    Case #Menu_ThemePeach
      uiBackdrop = RGB(249,238,228) : uiSummary = RGB(255,243,233)
      uiInk = RGB(79,52,41) : uiMuted = RGB(115,89,78)
      uiAccent = RGB(146,70,49) : uiWash = RGB(252,235,224)
      uiRule = RGB(239,217,202) : uiBand = RGB(245,200,173)
      uiGrid = RGB(251,239,231) : uiHover = RGB(112,77,64)
      uiShadowLight = RGB(244,231,221) : uiShadowMid = RGB(238,224,213) : uiShadowDark = RGB(228,210,197)

    Default  ; Original teal colours, including for older settings files.
      uiBackdrop = RGB(234,240,247) : uiSummary = RGB(236,244,249)
      uiInk = RGB(24,44,66) : uiMuted = RGB(74,96,117)
      uiAccent = RGB(0,105,108) : uiWash = RGB(228,243,243)
      uiRule = RGB(213,224,234) : uiBand = RGB(183,228,225)
      uiGrid = RGB(235,241,247) : uiHover = RGB(48,72,95)
      uiShadowLight = RGB(228,235,243) : uiShadowMid = RGB(221,230,240) : uiShadowDark = RGB(209,220,233)
  EndSelect
EndProcedure

Procedure LoadViewPreference()
  Protected path.s = ViewPreferencesPath()
  If path <> "" And OpenPreferences(path)
    PreferenceGroup("View")
    gViewScalePct = NormalizeViewScale(ReadPreferenceInteger("ScalePercent", #VIEW_SCALE_DEFAULT))
    fitWindow = Bool(ReadPreferenceInteger("FitWindow", 1))
    SetPalette(ReadPreferenceInteger("Theme", 0))
    PreferenceGroup("Files")
    gAppendLogExports = Bool(ReadPreferenceInteger("AppendLogExports", ReadPreferenceInteger("AppendTextExports", 0)))
    gAppendAnalysisExports = Bool(ReadPreferenceInteger("AppendAnalysisExports", ReadPreferenceInteger("AppendTextExports", 0)))
    ClosePreferences()
  Else
    SetPalette(0)
    gViewScalePct = #VIEW_SCALE_DEFAULT
    gAppendLogExports = 0
    gAppendAnalysisExports = 0
  EndIf
EndProcedure

Procedure SaveViewPreference()
  Protected path.s = ViewPreferencesPath()
  If path <> "" And CreatePreferences(path)
    PreferenceGroup("View")
    WritePreferenceInteger("ScalePercent", gViewScalePct)
    WritePreferenceInteger("FitWindow", fitWindow)
    WritePreferenceInteger("Theme", gTheme)
    PreferenceGroup("Files")
    WritePreferenceInteger("AppendLogExports", Bool(gAppendLogExports))
    WritePreferenceInteger("AppendAnalysisExports", Bool(gAppendAnalysisExports))
    ClosePreferences()
  EndIf
EndProcedure

; Convert Windows DPI to PB logical coordinates exactly once. Fit uses the
; limiting dimension, so a 32:9 screen cannot inflate the title past the plot.
Procedure.d ChooseScale(width.i, height.i, dpi.i, pbDpi.i, percent.i, fit.i)
  Protected factor.d = dpi / (1.0 * MaxIntValue(1, pbDpi))
  Protected choice.d = factor * #UI_DPI_BOOST_NUM / #UI_DPI_BOOST_DEN * percent / 100.0
  If fit
    Protected capacity.d = width / 1130.0
    If height / 730.0 < capacity : capacity = height / 730.0 : EndIf
    ; Large monitors have spare logical pixels. Enlarge the reference size
    ; smoothly, with a separate minimum for small windows and a scroll fallback.
    Protected room.d = capacity / (1.50 * factor)
    If room > 1.0 : choice * room : EndIf
    If choice > capacity : choice = capacity : EndIf
    If choice < 0.68 * factor And percent >= 75 : choice = 0.68 * factor : EndIf
    If choice < 0.55 * factor : choice = 0.55 * factor : EndIf
  EndIf
  ProcedureReturn choice
EndProcedure

Procedure.i UiScaleInt(value.i)
  Protected scaled.i = Int(value * virtualScale + 0.5)
  If value > 0 And scaled < 1 : scaled = 1 : EndIf
  ProcedureReturn scaled
EndProcedure

Procedure.i UiScaleXInt(value.i)
  ProcedureReturn UiScaleInt(value)
EndProcedure

Procedure.i UiScaleYInt(value.i)
  ProcedureReturn UiScaleInt(value)
EndProcedure

Procedure EnsureUiFontsForScale()
  Protected gadget.i
  Protected newFont.i
  Protected oldFont.i, oldHeading.i
  Protected fontSize.i = ClampUiFontSize(Int(#UI_FONT_SIZE * virtualScale * #UI_DPI_BOOST_DEN / #UI_DPI_BOOST_NUM + 0.5))

  Static controlsStyled.i, styledTheme.i = -1
  If gFontUi And gFontUiSize = fontSize And controlsStyled And styledTheme = gTheme : ProcedureReturn : EndIf
  styledTheme = gTheme
  controlsStyled = IsGadget(#G_LblLogHeader)
  If gFontUi = 0 Or gFontUiSize <> fontSize
    newFont = LoadFont(#PB_Any, "Segoe UI", fontSize)
    If newFont
      oldFont = gFontUi
      gFontUi = newFont
      gFontUiSize = fontSize
      oldHeading = gFontHeading
      gFontHeading = LoadFont(#PB_Any, "Segoe UI", fontSize, #PB_Font_Bold)
    EndIf
  EndIf

  If gFontUi
    SetGadgetFont(#PB_Default, FontID(gFontUi))
    If chromeReady
      For gadget = #G_MenuRun To #G_CloseMain
        SetGadgetFont(gadget, FontID(gFontUi))
      Next
    EndIf
    For gadget = #G_MainScroll To #G_LblLogHeader
      If IsGadget(gadget)
        SetGadgetFont(gadget, FontID(gFontUi))
        Select gadget
          Case #G_LblSettings, #G_LblSamplerHeader, #G_LblOutputHeader, #G_LblThreadHeader, #G_LblLogHeader
            If gFontHeading : SetGadgetFont(gadget, FontID(gFontHeading)) : EndIf
            SetGadgetColor(gadget, #PB_Gadget_FrontColor, uiAccent)
            SetGadgetColor(gadget, #PB_Gadget_BackColor, uiPaper)
          Case #G_Estimate, #G_CltLimit
            SetGadgetColor(gadget, #PB_Gadget_BackColor, uiWash)
            SetGadgetColor(gadget, #PB_Gadget_FrontColor, uiAccent)
          Case #G_LiveGraph, #G_SaveToFile, #G_AppendFiles
            SetGadgetColor(gadget, #PB_Gadget_BackColor, uiPaper)
          Case #G_LblBinomHeader, #G_LblKernelHeader, #G_LblInstances, #G_LblRuns, #G_LblFlips, #G_LblBufferMiB, #G_LblLocalBatch, #G_LblBinomK, #G_LblCustomThreads, #G_LblPlotThreshold, #G_PlanLabel
            SetGadgetColor(gadget, #PB_Gadget_FrontColor, uiInk)
            SetGadgetColor(gadget, #PB_Gadget_BackColor, uiPaper)
          Case #G_Log
            SetGadgetColor(gadget, #PB_Gadget_BackColor, RGB(255,255,255))
            SetGadgetColor(gadget, #PB_Gadget_FrontColor, uiInk)
          Case #G_MainScroll
            SetGadgetColor(gadget, #PB_Gadget_BackColor, uiBackdrop)
        EndSelect
      EndIf
    Next
  EndIf

  If oldHeading : FreeFont(oldHeading) : EndIf
  If oldFont
    FreeFont(oldFont)
  EndIf
EndProcedure

; Use the same measurements to place controls and size the scrollable area.
Procedure.i GetScaledMinimumContentWidth()
  ProcedureReturn 2 * UiScaleXInt(#MARGIN) + UiScaleXInt(#COL1_W) + UiScaleXInt(#COL2_W) +
                  2 * UiScaleXInt(#PANEL_GAP) + UiScaleXInt(#RIGHT_MIN_W) + 2 * UiScaleXInt(#PANEL_PAD)
EndProcedure

Procedure.i SettingsPanelHeight()
  ProcedureReturn 2 * UiScaleYInt(#PANEL_PAD) + UiScaleYInt(#TITLE_H) +
                  4 * (UiScaleYInt(#ROW_H) + UiScaleYInt(#GAP_Y))
EndProcedure

Procedure.i GetScaledMinimumTopHeight()
  Protected pad.i = UiScaleYInt(#PANEL_PAD)
  Protected gap.i = UiScaleYInt(#GAP_Y)
  Protected bottomRow.i = 2 * pad + UiScaleYInt(#TITLE_H) + gap +
                          3 * (UiScaleYInt(#ROW_H) + gap) + UiScaleYInt(46)
  Protected runPanel.i = 2 * pad + UiScaleYInt(#BTN_H) + UiScaleYInt(#SMALLBTN_H) +
                         2 * gap + UiScaleYInt(#LOG_MIN_H)
  ProcedureReturn MaxIntValue(SettingsPanelHeight() + UiScaleYInt(#PANEL_GAP) + bottomRow, runPanel)
EndProcedure

Procedure.i GetScaledMinimumContentHeight()
  ProcedureReturn 2 * UiScaleYInt(#MARGIN) + GetScaledMinimumTopHeight() + UiScaleYInt(#PANEL_GAP) +
                  2 * UiScaleYInt(#PANEL_PAD) + UiScaleYInt(#PLOT_BAR_H) + UiScaleYInt(#GAP_Y) + UiScaleYInt(#PLOT_MIN_HEIGHT)
EndProcedure

; ----------------------------------------------------------------------------
; Progress bar (custom-drawn Canvas)
; ----------------------------------------------------------------------------
; Custom canvas drawing keeps the percent label:
;   - white text
;   - black outline
;   - centered (stable)
; Avoids theme-dependent repaint issues with native ProgressBar controls.
; ----------------------------------------------------------------------------
Global uiLastProgressPercent.i
Global uiLastProgressDrawnPercent.i = -1
Global uiLastProgressDrawnW.i = -1
Global uiLastProgressDrawnH.i = -1
Global uiLastPlotInfoDrawnText.s
Global uiLastPlotInfoDrawnW.i = -1
Global uiLastPlotInfoDrawnH.i = -1

Structure BufferedTextCanvasState
  text.s
  w.i
  h.i
EndStructure

Global uiDerivedCanvas.BufferedTextCanvasState
Global uiOutputCanvas.BufferedTextCanvasState
uiDerivedCanvas\w = -1
uiDerivedCanvas\h = -1
uiOutputCanvas\w = -1
uiOutputCanvas\h = -1
Global logLinesSinceTrimCheck.i

Procedure DrawProgressCanvas(percent.i, forceRedraw.i = #False)
  If percent < 0 : percent = 0 : EndIf
  If percent > 100 : percent = 100 : EndIf
  uiLastProgressPercent = percent

  If IsGadget(#G_Progress) = 0 : ProcedureReturn : EndIf
  If GadgetType(#G_Progress) <> #PB_GadgetType_Canvas : ProcedureReturn : EndIf

  If forceRedraw = #False And percent = uiLastProgressDrawnPercent And uiLastProgressDrawnW > 0 And uiLastProgressDrawnH > 0
    ProcedureReturn
  EndIf

  Protected w.i
  Protected h.i
  If Not CanvasSize(#G_Progress, @w, @h) : ProcedureReturn : EndIf

  If forceRedraw = #False
    If percent = uiLastProgressDrawnPercent And w = uiLastProgressDrawnW And h = uiLastProgressDrawnH
      ProcedureReturn
    EndIf
  EndIf

  Protected bufferImage.i = CreateImage(#PB_Any, w, h, 32)
  If bufferImage = 0 : ProcedureReturn : EndIf

  If StartDrawing(ImageOutput(bufferImage))
    If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf

    ; The percentage has its own space and remains legible at any fill level.
    Box(0, 0, w, h, uiPaper)
    DrawingMode(#PB_2DDrawing_Transparent)
    If gFontHeading : DrawingFont(FontID(gFontHeading)) : EndIf
    Protected s.s = Str(percent) + "%"
    Protected trackH.i = MaxIntValue(4, h / 3)
    Protected trackW.i = w - TextWidth("100%  ")
    Protected trackY.i = (h - trackH) / 2
    Protected radius.i = trackH / 2
    If trackW > 0
      RoundBox(0, trackY, trackW, trackH, radius, radius, uiRule)
      Protected fillW.i = (trackW * percent) / 100
      If fillW > 0 : RoundBox(0, trackY, fillW, trackH, radius, radius, uiAccent) : EndIf
    EndIf
    DrawText(w - TextWidth(s), (h - TextHeight(s)) / 2, s, uiInk)

    StopDrawing()
    PresentBufferedCanvasImage(#G_Progress, bufferImage)
    uiLastProgressDrawnPercent = percent
    uiLastProgressDrawnW = w
    uiLastProgressDrawnH = h
  Else
    FreeImage(bufferImage)
  EndIf
EndProcedure

Procedure DrawPlotStatusCanvas(text.s, forceRedraw.i = #False)
  If IsGadget(#G_PlotInfo) = 0 : ProcedureReturn : EndIf

  If GadgetType(#G_PlotInfo) <> #PB_GadgetType_Canvas
    SetGadgetText(#G_PlotInfo, text)
    ProcedureReturn
  EndIf

  Protected w.i
  Protected h.i
  If Not CanvasSize(#G_PlotInfo, @w, @h) : ProcedureReturn : EndIf

  If forceRedraw = #False And text = uiLastPlotInfoDrawnText And w = uiLastPlotInfoDrawnW And h = uiLastPlotInfoDrawnH
    ProcedureReturn
  EndIf

  Protected bufferImage.i = CreateImage(#PB_Any, w, h, 32)
  If bufferImage = 0 : ProcedureReturn : EndIf

  If StartDrawing(ImageOutput(bufferImage))
    If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf

    Protected padX.i = TextHeight("Ag") / 2
    Protected visible.s = text
    Box(0, 0, w, h, uiPaper)
    RoundBox(0, 0, w, h, padX, padX, uiWash)
    DrawingMode(#PB_2DDrawing_Transparent)
    ; Remove complete trailing fields as space shrinks, keeping the rates.
    Protected separator.s = "   |   "
    Protected fields.i = CountString(visible, separator) + 1
    While fields > 1 And TextWidth(visible) > w - 2 * padX
      If fields = 3 And FindString(visible, "Live  ")
        ; Progress is already on the progress bar.
        visible = StringField(visible, 2, separator) + separator + StringField(visible, 3, separator)
      Else
        visible = Left(visible, Len(visible) - Len(StringField(visible, fields, separator)) - Len(separator))
      EndIf
      fields - 1
    Wend
    DrawText(padX, (h - TextHeight(visible)) / 2, visible, uiAccent)

    StopDrawing()
    PresentBufferedCanvasImage(#G_PlotInfo, bufferImage)
    uiLastPlotInfoDrawnText = text
    uiLastPlotInfoDrawnW = w
    uiLastPlotInfoDrawnH = h
  Else
    FreeImage(bufferImage)
  EndIf
EndProcedure

Procedure DrawBufferedTextCanvas(gadget.i, text.s, *state.BufferedTextCanvasState, forceRedraw.i = #False)
  If IsGadget(gadget) = 0 : ProcedureReturn : EndIf
  If *state = 0 : ProcedureReturn : EndIf

  If GadgetType(gadget) <> #PB_GadgetType_Canvas
    If forceRedraw Or GetGadgetText(gadget) <> text
      SetGadgetText(gadget, text)
    EndIf
    ProcedureReturn
  EndIf

  Protected w.i
  Protected h.i
  If Not CanvasSize(gadget, @w, @h) : ProcedureReturn : EndIf

  If forceRedraw = #False And text = *state\text And w = *state\w And h = *state\h
    ProcedureReturn
  EndIf

  Protected bufferImage.i = CreateImage(#PB_Any, w, h, 32)
  If bufferImage = 0 : ProcedureReturn : EndIf

  If StartDrawing(ImageOutput(bufferImage))
    If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf

    Protected lineH.i = TextHeight("Ag")
    Protected padX.i = lineH * 2 / 3
    Protected lineY.i, i.i, line.s, label.s, value.s
    Protected lines.i = CountString(text, #LF$) + 1
    Protected stepY.i = (h - padX) / lines
    Box(0, 0, w, h, uiPaper)
    RoundBox(0, 0, w, h, padX, padX, uiSummary)
    DrawingMode(#PB_2DDrawing_Transparent)
    For i = 1 To lines
      line = StringField(text, i, #LF$)
      label = StringField(line, 1, #TAB$)
      value = StringField(line, 2, #TAB$)
      lineY = padX / 2 + (i - 1) * stepY + (stepY - lineH) / 2
      If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf
      If gadget = #G_OutputInfo And (label = "Too large" Or label = "Check folder")
        DrawText(padX, lineY, label, uiLimit)
      Else
        DrawText(padX, lineY, label, uiMuted)
      EndIf
      If gFontHeading And TextWidth(label) + TextWidth(value) < w - padX * 5
        DrawingFont(FontID(gFontHeading))
      EndIf
      DrawText(w - padX - TextWidth(value), lineY, value, uiInk)
    Next

    StopDrawing()
    PresentBufferedCanvasImage(gadget, bufferImage)
    *state\text = text
    *state\w = w
    *state\h = h
  Else
    FreeImage(bufferImage)
  EndIf
EndProcedure

Procedure DrawDerivedCanvas(text.s, forceRedraw.i = #False)
  DrawBufferedTextCanvas(#G_Derived, text, @uiDerivedCanvas, forceRedraw)
EndProcedure

Procedure DrawOutputInfo(text.s, forceRedraw.i = #False)
  DrawBufferedTextCanvas(#G_OutputInfo, text, @uiOutputCanvas, forceRedraw)
EndProcedure
Declare StopSimulation()
Declare ApplyPlotUIRules()
Declare LoadDeviationDataFile(filePath.s)

Procedure LogLine(msg.s)
  Protected t.s = FormatDate("%hh:%ii:%ss", Date()) + "  " + msg
  Protected h.i = GadgetID(#G_Log)
  Protected s.s = t + #CRLF$

  ; Append efficiently to the read-only EditorGadget. Suppress redraw while the
  ; RichEdit moves the caret, appends text, trims old text, and scrolls.
  SendMessage_(h, #MSG_WM_SETREDRAW, 0, 0)
  SendMessage_(h, #EM_SETSEL, -1, -1)
  SendMessage_(h, #EM_REPLACESEL, 0, @s)

  ; Keep log memory bounded for long runs.
  logLinesSinceTrimCheck + 1
  If logLinesSinceTrimCheck >= 25
    logLinesSinceTrimCheck = 0

    If GetWindowTextLength_(h) > #LOG_MAX_CHARS
      Protected logText.s = GetGadgetText(#G_Log)
      If Len(logText) > #LOG_TRIM_TARGET_CHARS
        logText = Right(logText, #LOG_TRIM_TARGET_CHARS)
        Protected cutPos.i = FindString(logText, #LF$, 1)
        If cutPos > 0
          logText = Mid(logText, cutPos + 1)
        EndIf
        SetGadgetText(#G_Log, logText)
        SendMessage_(h, #EM_SETSEL, -1, -1)
      EndIf
    EndIf
  EndIf

  SendMessage_(h, #EM_SCROLLCARET, 0, 0)
  SendMessage_(h, #MSG_WM_SETREDRAW, 1, 0)
  RedrawWindow_(h, 0, 0, #RDW_INVALIDATE | #RDW_NOERASE | #RDW_UPDATENOW)
EndProcedure

Procedure.s ShortLogText(text.s, maxLen.i)
  text = ReplaceString(text, #CR$, "")
  text = ReplaceString(text, #LF$, "")
  text = ReplaceString(Trim(text), #TAB$, " ")
  While FindString(text, "  ", 1)
    text = ReplaceString(text, "  ", " ")
  Wend

  If maxLen > 3 And Len(text) > maxLen
    ProcedureReturn Left(text, maxLen - 3) + "..."
  EndIf

  ProcedureReturn text
EndProcedure

Procedure.s CleanLogValue(text.s)
  text = ReplaceString(text, #CR$, "")
  text = ReplaceString(text, #LF$, "")
  text = ReplaceString(text, #TAB$, " ")
  ProcedureReturn Trim(text)
EndProcedure

Procedure.i StartsWithNumber(text.s)
  Protected first.s = Left(CleanLogValue(text), 1)
  ProcedureReturn Bool((first >= "0" And first <= "9") Or first = "-" Or first = "+" Or first = ".")
EndProcedure

; Use the Unicode code point even when a standalone compiler reads an
; unmarked source file in the current Windows code page.
Global sigmaUnit.s = Chr($03C3)

; Never send counts through floating point. Above 2^53 adjacent integers
; can have the same Double representation. Insert separators into Str(q).
Procedure.s CountText(value.q)
  Protected digits.s = Str(value), pos.i = Len(digits) - 3
  While pos > 0
    digits = Left(digits, pos) + "," + Mid(digits, pos + 1)
    pos - 3
  Wend
  ProcedureReturn digits
EndProcedure

Procedure.s FormatSD(value.d)
  ; Only display precision changes. Rates and whole-head counts stay integers.
  ProcedureReturn FormatNumber(value, 2, ".", ",")
EndProcedure

Procedure.s FormatCfMs(speed.d)
  If speed < 0.0
    ProcedureReturn "n/a"
  EndIf

  ProcedureReturn FormatNumber(speed, 0, ".", ",") + " cf/ms"
EndProcedure

Procedure.d ParseSpeedCfMsFromLine(line.s)
  line = CleanLogValue(line)
  Protected start.i = FindString(line, "Speed:", 1)
  Protected stop.i
  Protected valueText.s

  If start = 0 : ProcedureReturn -1.0 : EndIf
  start + Len("Speed:")
  stop = FindString(line, "cf/ms", start)
  If stop = 0 : ProcedureReturn -1.0 : EndIf

  valueText = Mid(line, start, stop - start)
  valueText = ReplaceString(valueText, ",", "")
  valueText = ReplaceString(valueText, " ", "")
  ProcedureReturn ValD(valueText)
EndProcedure

Procedure.d ParseResultSigmaFromText(text.s)
  text = CleanLogValue(text)
  Protected partCount.i
  Protected i.i
  Protected valueText.s

  partCount = CountString(text, "|") + 1
  For i = partCount To 1 Step -1
    valueText = CleanLogValue(StringField(text, i, "|"))
    If (Right(valueText, 1) = "s" Or Right(valueText, 1) = sigmaUnit) And StartsWithNumber(valueText)
      valueText = Left(valueText, Len(valueText) - 1)
      valueText = CleanLogValue(valueText)
      If valueText <> ""
        ProcedureReturn ValD(valueText)
      EndIf
    EndIf
  Next

  ProcedureReturn -1.0
EndProcedure


Procedure.s ExtractLogPayload(line.s)
  line = CleanLogValue(line)
  ; Log lines start with HH:MM:SS. Strip that prefix when present.
  If Len(line) >= 10 And Mid(line, 3, 1) = ":" And Mid(line, 6, 1) = ":"
    ProcedureReturn CleanLogValue(Mid(line, 10))
  EndIf

  ProcedureReturn CleanLogValue(line)
EndProcedure

Procedure.i LogPayloadHasLabel(payload.s, label.s)
  payload = CleanLogValue(payload)
  ProcedureReturn Bool(Left(UCase(payload), Len(UCase(label))) = UCase(label))
EndProcedure

Procedure.s LogPayloadValue(payload.s, label.s)
  payload = CleanLogValue(payload)
  If LogPayloadHasLabel(payload, label)
    ProcedureReturn CleanLogValue(Mid(payload, Len(label) + 1))
  EndIf

  ProcedureReturn ""
EndProcedure

; The whole-number display is deliberately separate from the measurements.
; Keep small nonzero percentages visible instead of labelling them as zero.
Procedure.s WholePercent(value.d)
  If value > 0 And value < 1 : ProcedureReturn "<1%" : EndIf
  ProcedureReturn FormatNumber(value, 0, ".", ",") + "%"
EndProcedure

Procedure.s DisplayFileSize(bytes.q)
  If bytes < 0 : ProcedureReturn "Too large" : EndIf
  If bytes >= 1125899906842624 : ProcedureReturn FormatNumber(bytes / 1125899906842624.0, 0, ".", ",") + " PiB" : EndIf
  If bytes >= 1099511627776 : ProcedureReturn FormatNumber(bytes / 1099511627776.0, 0, ".", ",") + " TiB" : EndIf
  If bytes >= 1073741824 : ProcedureReturn FormatNumber(bytes / 1073741824.0, 0, ".", ",") + " GiB" : EndIf
  If bytes < 1024 : ProcedureReturn Str(bytes) + " bytes" : EndIf
  If bytes < 1048576 : ProcedureReturn FormatNumber(bytes / 1024.0, 0, ".", ",") + " KiB" : EndIf
  ProcedureReturn FormatNumber(bytes / 1048576.0, 0, ".", ",") + " MiB"
EndProcedure

; A raw .data word holds a distance of up to 65,535. Only even flip
; counts have an integer midpoint. The second limit is a probability
; benchmark, verified on both sides in tests/storage.py. Neither limit
; changes the writer or restricts the user's choice of sample size.
#DATA_EVEN_GUARANTEE = 2 * 65535
#DATA_EVEN_BENCHMARK = 100873860

Procedure.s RawDataDetails(flips.q)
  Protected info.s = ".data is easy to read. Each sample is two bytes, unsigned and little-endian. There is no header. Values above 65,535 are stored as 65,535."
  If flips & 1
    info + #LF$ + "For " + CountText(flips) + " flips it counts from " + CountText(flips >> 1) + " heads. Use .cfcomp for exact half steps."
  ElseIf flips <= #DATA_EVEN_GUARANTEE
    info + #LF$ + "At this even sample size every possible deviation fits exactly."
  ElseIf flips <= #DATA_EVEN_BENCHMARK
    info + #LF$ + "For this even sample size, the chance of any value exceeding the limit is below one in a trillion over five billion years at one billion independent fair-coin samples per second."
  Else
    info + #LF$ + "This even sample size gives exact whole heads up to the limit. Use .cfcomp to keep larger values too."
  EndIf
  ProcedureReturn info
EndProcedure

Procedure.s RawDataResult(flips.q, largest.d)
  If flips & 1
    ProcedureReturn ".data uses whole heads from " + CountText(flips >> 1) + ". The live results keep half steps."
  EndIf
  If largest > 65535
    ProcedureReturn ".data stored deviations above 65,535 as 65,535. The live results keep the full values."
  EndIf
  ProcedureReturn ".data stored every deviation exactly."
EndProcedure

; Keep the main panel to two lines. The tooltip and click panel include
; the complete format description even when saving is switched off.
Procedure.s FormatSummary(width.i, flips.q)
  Select width
    Case #Adaptive    : ProcedureReturn "Adaptive, lossless"
    Case #DirectWords : ProcedureReturn "16-bit, lossless"
    Case 0            : ProcedureReturn Str(SampleBits(0, flips)) + "-bit packed, exact"
    Case 2
      If flips & 1 : ProcedureReturn "16-bit, whole heads" : EndIf
      If flips <= #DATA_EVEN_GUARANTEE : ProcedureReturn "16-bit, exact" : EndIf
      ProcedureReturn "16-bit, direct"
  EndSelect
  ProcedureReturn "32-bit, exact"
EndProcedure

Procedure.s FormatDetails(width.i, flips.q)
  Select width
    Case #Adaptive
      ProcedureReturn ".cfcomp uses flips per sample and run length to choose how to save. Each group of up to 1,024 distances uses Rice coding or fixed bits, whichever takes fewer bytes. Half steps and outliers are preserved."
    Case #DirectWords
      ProcedureReturn ".cf16 stores one whole distance per 16-bit word. A word of 65,535 means the next four bytes hold the value. Add half a head for odd flip counts. The file is binary."
    Case 0
      ProcedureReturn "Fixed packing uses " + Str(SampleBits(0, flips)) + " bits per distance at this sample size. The flip count restores half steps. Old .cfpack files use this layout."
    Case 2
      ProcedureReturn RawDataDetails(flips)
  EndSelect
  ProcedureReturn ".cfdata uses four bytes per distance, measured in half heads. Divide by two to read the exact value. Use it with earlier Coinflip versions."
EndProcedure

Procedure.s SaveLimitDetails(*disk.SaveVolume, width.i, flips.q, samples.q = 0)
  Protected cap.q = OutputCapacity(*disk\budget, width, flips)
  Protected msg.s = *disk\folder + "  (" + *disk\fs + ")" + #LF$
  msg + "Free " + CountText(*disk\available) + " bytes. Reserve " + DisplayFileSize(*disk\reserve) + "." + #LF$
  msg + "Single-file ceiling " + CountText(*disk\ceiling) + " bytes." + #LF$
  msg + "Save limit " + CountText(*disk\budget) + " bytes, up to " + CountText(cap) + " complete samples."
  If samples > 0 And width < 0
    msg + #LF$ + "Typical size " + DisplayFileSize(TypicalFileBytes(samples, width, flips)) +
          ". Upper bound for this sample count " + DisplayFileSize(MaxFileBytes(samples, width, flips)) + "."
  EndIf
  If width = 4 Or width = #DirectWords
    msg + #LF$ + "Choose .cfcomp beside Save sample data to save space."
  EndIf
  ProcedureReturn msg
EndProcedure

Procedure.s NormalizeAnalysisMode(mode.s)
  Protected text.s = CleanLogValue(mode)

  If Left(text, Len("BIT-EXACT | ")) = "BIT-EXACT | "
    text = Mid(text, Len("BIT-EXACT | ") + 1)
  ElseIf Left(text, Len("BINOMIAL | ")) = "BINOMIAL | "
    text = Mid(text, Len("BINOMIAL | ") + 1)
  EndIf

  ProcedureReturn text
EndProcedure

Procedure.s AnalysisMethod(mode.s)
  Protected detail.s = NormalizeAnalysisMode(mode), name.s = Trim(StringField(detail, 1, "|"))
  If Left(mode, 9) = "BIT-EXACT"
    If FindString(name, "xoshiro256++")
      ProcedureReturn "Bit-Exact / xoshiro256++  |  " + Trim(ReplaceString(name, " xoshiro256++", ""))
    ElseIf FindString(name, "RandomData")
      ProcedureReturn "Bit-Exact / Buffered RandomData  |  " + Trim(ReplaceString(name, " RandomData", ""))
    EndIf
    ; Older versions did not always identify the bit generator.
    ProcedureReturn "Bit-Exact / " + name
  EndIf
  If Left(mode, 8) = "BINOMIAL"
    If Left(name, 3) = "CLT" : name = ReplaceString(name, "CLT ", "CLT approximation ") : EndIf
    If name = "CPython exact" : name + " (BG + BTRS)" : EndIf
    ProcedureReturn "Binomial / " + name
  EndIf
  ProcedureReturn mode
EndProcedure



Procedure InitPowerNameTable()
  If powerNameTableReady
    ProcedureReturn
  EndIf

  Protected i.i, p.i
  Protected zeros.i
  Protected name.s
  Protected scale.d

  Restore PowerOfTenNameTable
  For i = 0 To #POWER_NAME_COUNT - 1
    Read.i zeros
    Read.s name

    scale = 1.0
    For p = 1 To zeros
      scale * 10.0
    Next

    powerNameTable(i)\zeros = zeros
    powerNameTable(i)\name = name
    powerNameTable(i)\scale = scale
  Next

  powerNameTableReady = 1
EndProcedure

; Pick the smallest unit that will fit after rounding to a whole number.
; The promotion point is 999.5 because the next rounded integer has four
; digits. Rescale the original value each time, to avoid rounding twice.
; Full counts and cf/ms continue to be printed independently in the run log.
Procedure.s FormatNamedNumber(value.d, compact.i = #False)
  Protected magnitude.d = Abs(value)
  Protected scaled.d = magnitude
  Protected unit.i = -1
  Protected digits.s, suffix.s

  InitPowerNameTable()
  While scaled >= 999.5 And unit < #POWER_NAME_COUNT - 1
    unit + 1
    scaled = magnitude / powerNameTable(unit)\scale
  Wend

  digits = FormatNumber(Int(scaled + 0.5), 0, ".", ",")
  If value < 0 And digits <> "0" : digits = "-" + digits : EndIf
  If unit < 0 : ProcedureReturn digits : EndIf

  If compact
    ; The Analyse table reserves eight characters per speed.
    Select powerNameTable(unit)\zeros
      Case 3  : suffix = "K"
      Case 6  : suffix = "M"
      Case 9  : suffix = "B"
      Case 12 : suffix = "T"
      Default : suffix = "e" + Str(powerNameTable(unit)\zeros)
    EndSelect
  Else
    suffix = " " + powerNameTable(unit)\name
  EndIf
  ProcedureReturn digits + suffix
EndProcedure

Procedure.s FormatCompactCfMs(speed.d)
  If speed < 0.0 : ProcedureReturn "n/a" : EndIf
  ProcedureReturn FormatNamedNumber(speed, #True)
EndProcedure

Procedure.s FormatNamedCoinFlipRate(speedCfPerMs.d)
  ProcedureReturn FormatNamedNumber(speedCfPerMs) + " coin flips per millisecond"
EndProcedure

Procedure.s FormatNamedCoinFlips(totalCf.d)
  ProcedureReturn FormatNamedNumber(totalCf) + " coin flips"
EndProcedure

; Use the same monotonic clock and units for the header, log and final rate.
; All workers publish completed samples under ioMutex. A snapshot never
; includes estimates for work that is still private to a worker.
Procedure.d WorkerElapsedMs(snapshotTicks.q)
  If snapshotTicks <= runStartTicks Or runTickFrequency <= 0 : ProcedureReturn 0.0 : EndIf
  ProcedureReturn (snapshotTicks - runStartTicks) * 1000.0 / runTickFrequency
EndProcedure

Procedure.d RateCfMs(samples.q, flips.q, elapsedMs.d)
  If elapsedMs <= 0 Or samples < 0 Or flips <= 0 : ProcedureReturn -1.0 : EndIf
  ; A multi-year run can exceed 64 bits in flips while the count of complete
  ; samples still fits. Only rates and approximate labels use floating point.
  ProcedureReturn (1.0 * samples * flips) / elapsedMs
EndProcedure

Procedure ResetLiveRates()
  throughputWindowPrevMillis = 0.0
  throughputWindowPrevSamples = 0
  throughputWindowEWMAFlipsPerMs = -1.0
EndProcedure

Procedure ReadLiveRates(samples.q, flips.q, elapsedMs.d, *average.Double, *live.Double)
  Protected intervalMs.d, recent.d
  *average\d = -1.0
  *live\d = -1.0
  If elapsedMs < #THROUGHPUT_MIN_ELAPSED_MS Or samples <= 0 : ProcedureReturn : EndIf

  *average\d = RateCfMs(samples, flips, elapsedMs)
  intervalMs = elapsedMs - throughputWindowPrevMillis
  If intervalMs > 0 And samples >= throughputWindowPrevSamples
    ; Seed the moving average with the first complete startup interval.
    recent = RateCfMs(samples - throughputWindowPrevSamples, flips, intervalMs)
    If throughputWindowEWMAFlipsPerMs < 0
      throughputWindowEWMAFlipsPerMs = recent
    Else
      throughputWindowEWMAFlipsPerMs + #THROUGHPUT_EWMA_ALPHA_D * (recent - throughputWindowEWMAFlipsPerMs)
    EndIf
    throughputWindowPrevMillis = elapsedMs
    throughputWindowPrevSamples = samples
  EndIf
  *live\d = throughputWindowEWMAFlipsPerMs
EndProcedure

Procedure MaybeLogPeriodicThroughput(elapsedMs.d, progress.i, etaSeconds.d, throughputFlipsPerMs.d, liveThroughputFlipsPerMs.d, samples.q, peak.d)
  Protected pct.i = progress
  Protected msg.s

  If simulationIsRunning = 0 Or nextThroughputLogMillis <= 0 Or elapsedMs < nextThroughputLogMillis
    ProcedureReturn
  EndIf

  If pct < 0 : pct = 0 : EndIf
  If pct > 100 : pct = 100 : EndIf

  msg = "Run " + Str(pct) + "% | time " + FormatDuration(elapsedMs / 1000.0)

  If etaSeconds >= 0.0
    msg + " | eta " + FormatDuration(etaSeconds)
  EndIf

  If throughputFlipsPerMs >= 0.0
    msg + " | avg " + FormatCfMs(throughputFlipsPerMs)
  EndIf

  If liveThroughputFlipsPerMs >= 0.0
    msg + " | live " + FormatCfMs(liveThroughputFlipsPerMs)
  EndIf

  LogLine(msg)
  Protected detail.s = "So far | " + CountText(samples) + " samples | max " + CountText(Int(peak)) + " heads"
  If sigmaHeads > 0.0 : detail + " | " + FormatSD(peak / sigmaHeads) + sigmaUnit : EndIf
  LogLine(detail)

  Repeat
    nextThroughputLogMillis + #LOG_THROUGHPUT_INTERVAL_MS
  Until nextThroughputLogMillis > elapsedMs
EndProcedure

; Accept unsigned decimal integers with optional groups of three digits
; separated by commas. Reject malformed input before a multiply can overflow.
Procedure.q ParseIntQFromString(text.s, defaultValue.q)
  Protected value.q, i.i, digit.i, group.i, comma.i
  text = Trim(text)
  If text = "" : ProcedureReturn defaultValue : EndIf
  For i = 1 To Len(text)
    digit = Asc(Mid(text, i, 1)) - 48
    If Mid(text, i, 1) = ","
      If group = 0 Or group > 3 Or (comma And group <> 3) : ProcedureReturn defaultValue : EndIf
      group = 0
      comma = #True
    Else
      If digit < 0 Or digit > 9 Or value > (#MAX_COUNT - digit) / 10 : ProcedureReturn defaultValue : EndIf
      value = value * 10 + digit
      group + 1
    EndIf
  Next
  If comma And group <> 3 : ProcedureReturn defaultValue : EndIf
  ProcedureReturn value
EndProcedure

; The sample count is the only fixed counter shared by all run types.
; Validate before each multiplication so very large inputs cannot wrap.
Procedure.q BlockSamples(threads.q, inst.q, runs.q)
  If threads < 1 Or threads > #POOL_MAX_THREADS Or inst < 1 Or runs < 1 : ProcedureReturn -1 : EndIf
  If inst > (#MAX_COUNT - 1) / threads : ProcedureReturn -1 : EndIf
  If runs > (#MAX_COUNT - 1) / (threads * inst) : ProcedureReturn -1 : EndIf
  ProcedureReturn threads * inst * runs
EndProcedure

; Keep the combo, save dialog and extensions in the same order.
; .cfpack is the original name for the lossless CFPACK1 format.
Enumeration
  #OutputCompact
  #OutputWords
  #OutputExact
  #OutputLegacy
EndEnumeration

Procedure.s OutputExtension(choice.i)
  Select choice
    Case #OutputWords  : ProcedureReturn ".cf16"
    Case #OutputExact  : ProcedureReturn ".cfdata"
    Case #OutputLegacy : ProcedureReturn ".data"
  EndSelect
  ProcedureReturn ".cfcomp"
EndProcedure

Procedure.i OutputFormatIndex(path.s)
  Select LCase(GetExtensionPart(path))
    Case "cfcomp", "cfpack" : ProcedureReturn #OutputCompact
    Case "cf16"             : ProcedureReturn #OutputWords
    Case "cfdata"           : ProcedureReturn #OutputExact
    Case "data"             : ProcedureReturn #OutputLegacy
  EndSelect
  ProcedureReturn -1
EndProcedure

Procedure.i OutputWidthBytes(path.s)
  Select OutputFormatIndex(path)
    Case #OutputCompact
      If LCase(GetExtensionPart(path)) = "cfpack" : ProcedureReturn 0 : EndIf
      ProcedureReturn #Adaptive
    Case #OutputWords   : ProcedureReturn #DirectWords
    Case #OutputLegacy  : ProcedureReturn 2
  EndSelect
  ProcedureReturn 4
EndProcedure

Procedure.s WithOutputFormat(path.s, choice.i)
  Protected ext.s = GetExtensionPart(path)
  If ext <> "" : path = Left(path, Len(path) - Len(ext) - 1) : EndIf
  If Right(path, 1) = "." : path = Left(path, Len(path) - 1) : EndIf
  ProcedureReturn path + OutputExtension(choice)
EndProcedure

; Find an unused name for the selected format, including after Stop.
Procedure.s GetDefaultOutputFilePath()
  Protected prefix.s = GetUserDirectory(#PB_Directory_Documents) + "Coinflip_" + #ProgramVersion$ + "_" + FormatDate("%yyyy%mm%dd_%hh%ii%ss", Date())
  Protected ext.s = OutputExtension(GetGadgetState(#G_OutputFormat))
  Protected name.s = prefix + ext, i.i
  While FileSize(name) <> -1
    i + 1
    name = prefix + "_" + Str(i) + ext
  Wend
  ProcedureReturn name
EndProcedure

; A recognised typed suffix selects the format. Leave an unfinished path
; alone while typing and apply the selected suffix for estimates and Start.
Procedure.s SelectedOutputPath()
  Protected path.s = Trim(GetGadgetText(#G_OutputPath))
  If path = "" : ProcedureReturn GetDefaultOutputFilePath() : EndIf
  If GetExtensionPart(path) = ""
    ProcedureReturn WithOutputFormat(path, GetGadgetState(#G_OutputFormat))
  EndIf
  ProcedureReturn path
EndProcedure

Procedure SyncOutputFormat()
  Protected choice.i = OutputFormatIndex(Trim(GetGadgetText(#G_OutputPath)))
  If choice >= 0 And choice <> GetGadgetState(#G_OutputFormat)
    SetGadgetState(#G_OutputFormat, choice)
  EndIf
EndProcedure

Procedure ApplyOutputFormat()
  If simulationIsRunning : ProcedureReturn : EndIf
  Protected choice.i = GetGadgetState(#G_OutputFormat)
  Protected path.s = Trim(GetGadgetText(#G_OutputPath))
  If choice < 0 : ProcedureReturn : EndIf
  If path = ""
    path = GetDefaultOutputFilePath()
  Else
    path = WithOutputFormat(path, choice)
  EndIf
  If path <> GetGadgetText(#G_OutputPath) : SetGadgetText(#G_OutputPath, path) : EndIf
EndProcedure

Procedure.s OutputDialogPath(path.s, previous.s, choice.i)
  ; Windows can retain the suggested suffix when a new filter is chosen.
  Protected ext.s = LCase(GetExtensionPart(path))
  If choice < 0 : choice = GetGadgetState(#G_OutputFormat) : EndIf
  If ext = "" Or (choice <> OutputFormatIndex(previous) And ext = LCase(GetExtensionPart(previous)))
    ProcedureReturn WithOutputFormat(path, choice)
  EndIf
  ProcedureReturn path
EndProcedure

; Parse integer from a gadget text field.
Procedure.q ParseIntQFromGadget(gadget.i, defaultValue.q)
  ProcedureReturn ParseIntQFromString(GetGadgetText(gadget), defaultValue)
EndProcedure

; Cache CPU count once for consistent thread policy behavior and lower UI overhead.
Procedure.i GetCpuCountCached()
  Static cachedCount.i

  If cachedCount < 1
    cachedCount = CountCPUs()
    If cachedCount < 1
      cachedCount = 1
    EndIf
  EndIf

  ProcedureReturn cachedCount
EndProcedure

Procedure.q ClampQ(value.q, minValue.q, maxValue.q)
  If value < minValue : ProcedureReturn minValue : EndIf
  If value > maxValue : ProcedureReturn maxValue : EndIf
  ProcedureReturn value
EndProcedure

; Keep automatic mode as a distinct choice. An explicit count or preset
; survives a sampler switch, including a switch to buffered Bit-Exact.
Procedure.q ResolveThreadCount(policy.i, customThreads.q, sampler.i = #SAMPLER_MODE)
  Protected cpuCount.q = GetCpuCountCached()
  Protected threads.q

  Select policy
    Case #THREAD_POLICY_AUTO
      Select sampler
        Case #MODE_BUFFERED
          threads = cpuCount * #BUFFERED_WORKERS_PER_CPU
        Case #MODE_BINOMIAL
          threads = cpuCount * cpuCount
        Default
          threads = cpuCount
      EndSelect
    Case 1
      threads = cpuCount
    Case 2
      threads = customThreads
    Case #THREAD_POLICY_1024
      threads = #PRESET_WORKERS
    Default
      threads = cpuCount * cpuCount
  EndSelect

  ProcedureReturn ClampQ(threads, 1, #POOL_MAX_THREADS)
EndProcedure

Procedure.i IsCommitEditEvent(eventType.i, eventData.i)
  If eventType = #PB_EventType_LostFocus
    ProcedureReturn #True
  EndIf

  ; Enter key fallback for StringGadget edits (compiler-version safe).
  If eventType = #PB_EventType_KeyDown And eventData = #PB_Shortcut_Return
    ProcedureReturn #True
  EndIf

  ProcedureReturn #False
EndProcedure

; -------------------------------------------------------------- Run planner
; Use decimal long multiplication and division only at the UI boundary.
; Even 1 year of Binomial can exceed the 19 digits of a signed quad.
Procedure.s FlipText(samples.q, flips.q)
  Protected s.s = Str(samples), carry.q, i.i, digits.s, col.i
  For i = Len(s) To 1 Step -1
    carry + (Asc(Mid(s, i, 1)) - 48) * flips
    If col = 3 : digits = "," + digits : col = 0 : EndIf
    digits = Str(carry % 10) + digits
    col + 1 : carry / 10
  Next
  While carry
    If col = 3 : digits = "," + digits : col = 0 : EndIf
    digits = Str(carry % 10) + digits
    col + 1 : carry / 10
  Wend
  ProcedureReturn digits
EndProcedure

Procedure.q WholeSamples(text.s, flips.q, *remainder.Quad)
  Protected i.i, digit.i, group.i, comma.i, part.q, result.q
  *remainder\q = 0
  text = Trim(text)
  If flips < 1 Or flips > #MAX_FLIPS Or Len(text) > 40 : ProcedureReturn -1 : EndIf
  For i = 1 To Len(text)
    digit = Asc(Mid(text, i, 1)) - 48
    If Mid(text, i, 1) = ","
      If group < 1 Or group > 3 Or (comma And group <> 3) : ProcedureReturn -1 : EndIf
      group = 0 : comma = 1
    Else
      If digit < 0 Or digit > 9 : ProcedureReturn -1 : EndIf
      part = part * 10 + digit
      digit = part / flips
      If result > (#MAX_COUNT - digit) / 10 : ProcedureReturn -1 : EndIf
      result = result * 10 + digit
      part = part % flips
      group + 1
    EndIf
  Next
  If comma And group <> 3 : ProcedureReturn -1 : EndIf
  *remainder\q = part
  ProcedureReturn result
EndProcedure

Procedure.i SelectedPlan()
  If advancedPlan : ProcedureReturn #PlanBlocks : EndIf
  ProcedureReturn GetGadgetState(#G_PlanMode)
EndProcedure

Procedure RefreshPlanControls()
  Protected mode.i = SelectedPlan(), blocks.i = Bool(mode = #PlanBlocks)
  Protected untilDate.i = Bool(mode = #PlanUntil)
  Protected duration.i = Bool(mode = #PlanDuration)
  Protected spin.i = Bool(mode = #PlanTotal Or duration)
  HideGadget(#G_Instances, 1 - blocks) : HideGadget(#G_LblInstances, 1 - blocks)
  HideGadget(#G_Runs, 1 - blocks) : HideGadget(#G_LblRuns, 1 - blocks)
  HideGadget(#G_LocalBatch, 1 - blocks) : HideGadget(#G_LblLocalBatch, 1 - blocks)
  HideGadget(#G_PlanMode, blocks) : HideGadget(#G_PlanLabel, blocks)
  HideGadget(#G_PlanLess, 1 - spin) : HideGadget(#G_PlanMore, 1 - spin)
  HideGadget(#G_FlipGoal, Bool(mode <> #PlanTotal))
  HideGadget(#G_Duration, 1 - duration) : HideGadget(#G_Unit, 1 - duration)
  HideGadget(#G_StopDay, 1 - untilDate) : HideGadget(#G_StopTime, 1 - untilDate)
  HideGadget(#G_Estimate, blocks) : HideGadget(#G_TestSpeed, blocks)
  If blocks
    SetGadgetText(#G_PlanToggle, "Advanced")
  Else
    SetGadgetText(#G_PlanToggle, "Basic")
  EndIf
  If duration
    SetGadgetText(#G_PlanLess, "-") : SetGadgetText(#G_PlanMore, "+")
    GadgetToolTip(#G_PlanLess, "Shorten by one unit.")
    GadgetToolTip(#G_PlanMore, "Extend by one unit.")
  Else
    SetGadgetText(#G_PlanLess, Chr(247) + " 10") : SetGadgetText(#G_PlanMore, Chr(215) + " 10")
    GadgetToolTip(#G_PlanLess, "One tenth as many samples, down to one sample.")
    GadgetToolTip(#G_PlanMore, "Ten times as many samples.")
  EndIf
EndProcedure

Procedure.q StopDateUTC()
  Protected dayPart.q = GetGadgetState(#G_StopDay), timePart.q = GetGadgetState(#G_StopTime)
  Protected localDate.q = dayPart - dayPart % 86400 + timePart % 86400
  Protected utc.q = ConvertDate(localDate, #PB_Date_UTC)
  If utc < 1 Or ConvertDate(utc, #PB_Date_LocalTime) <> localDate : ProcedureReturn 0 : EndIf
  ProcedureReturn utc
EndProcedure

; Fixed units are elapsed time. Calendar units end at the equivalent local
; time next month/year, clamping month ends (including leap day).
Procedure.q DurationSeconds(amount.q, unit.i, nowUTC.q)
  Protected today.q, target.q, months.i
  If amount < 1 : ProcedureReturn 0 : EndIf
  Select unit
    Case 0 : If amount <= 3162240000 : ProcedureReturn amount : EndIf
    Case 1 : If amount <= 52704000 : ProcedureReturn amount * 60 : EndIf
    Case 2 : If amount <= 878400 : ProcedureReturn amount * 3600 : EndIf
    Case 3 : If amount <= 36600 : ProcedureReturn amount * 86400 : EndIf
    Case 4, 5
      If amount > 1200 Or (unit = 5 And amount > 100) : ProcedureReturn 0 : EndIf
      months = amount : If unit = 5 : months * 12 : EndIf
      today = ConvertDate(nowUTC, #PB_Date_LocalTime)
      target = AddDate(today, #PB_Date_Month, months)
      ProcedureReturn ConvertDate(target, #PB_Date_UTC) - nowUTC
  EndSelect
  ProcedureReturn 0
EndProcedure

Procedure.q PlanSeconds(mode.i)
  Select mode
    Case #PlanDuration
      ProcedureReturn DurationSeconds(ParseIntQFromGadget(#G_Duration, 0), GetGadgetState(#G_Unit), DateUTC())
    Case #PlanUntil
      ProcedureReturn StopDateUTC() - DateUTC()
    Case #PlanTest
      ProcedureReturn 2
  EndSelect
  ProcedureReturn 0
EndProcedure

; Speeds are comparable only for matching settings. Keep the destination
; folder private when retaining the cost of writing sample files.
UseSHA2Fingerprint()

; The two Bit-Exact methods keep their original engine IDs for the worker
; defaults, speed history, seed handling and CPU dispatch.
Procedure.i SelectedSampler()
  If GetGadgetState(#G_SamplerMode) = #MODE_BINOMIAL : ProcedureReturn #MODE_BINOMIAL : EndIf
  If GetGadgetState(#G_BinomMethod) = 1 : ProcedureReturn #MODE_BUFFERED : EndIf
  ProcedureReturn #MODE_BIT
EndProcedure

Procedure.s SpeedKey(threads.q, flips.q, writing.i)
  Protected sampler.i = SelectedSampler(), method.i = GetGadgetState(#G_BinomMethod)
  Protected key.s = Str(threads) + "|" + Str(flips) + "|" + Str(sampler) + "|" + Str(GetGadgetState(#G_LiveGraph))
  If sampler = #MODE_BINOMIAL
    key + "|B" + Str(method)
    ; Do not train the new samplers on measurements from the old 32-bit paths.
    If method <> 2 : key + "p52" : EndIf
    If method = 2 : key + "|" + Str(ParseIntQFromGadget(#G_BinomK, 0)) : EndIf
  Else
    key + "|K" + Str(GetGadgetState(#G_ForceKernel))
  EndIf
  key + "|" + Str(ParseIntQFromGadget(#G_LocalBatch, 0)) + "|" + Str(ParseIntQFromGadget(#G_Instances, 0))
  If writing
    key + "|W" + StringFingerprint(LCase(GetPathPart(SelectedOutputPath())), #PB_Cipher_SHA2, 256)
    key + "|" + Str(OutputWidthBytes(SelectedOutputPath())) + "|" + Str(ParseIntQFromGadget(#G_BufferMiB, 0))
  EndIf
  ProcedureReturn key
EndProcedure

; Store no runs, seeds or samples. A new file is written beside the old one
; and only replaces it on a successful write. Tests use a temporary path.
Procedure.i SaveSpeedHistory()
  If speedHistoryPath = "" : ProcedureReturn #True : EndIf
  Protected temp.s = speedHistoryPath + "." + Str(GetCurrentProcessId_()) + ".tmp"
  Protected file.i = CreateFile(#PB_Any, temp), row.s, ok.i = #True
  If Not file : ProcedureReturn #False : EndIf
  If Not WriteStringN(file, speedMachine, #PB_UTF8) : ok = #False : EndIf
  ForEach sustained()
    row = MapKey(sustained()) + #TAB$ + StrD(sustained()\samplesPerSecond, 8) + #TAB$ + Str(sustained()\seconds) + #TAB$ + Str(sustained()\updated)
    row + #TAB$ + StrD(sustained()\factor, 10) + #TAB$ + Str(sustained()\pairedSeconds)
    If Not WriteStringN(file, row, #PB_UTF8) : ok = #False : Break : EndIf
  Next
  CloseFile(file)
  If ok
    If MoveFileEx_(temp, speedHistoryPath, #MOVEFILE_REPLACE_EXISTING) : ProcedureReturn #True : EndIf
  EndIf
  DeleteFile(temp)
  ProcedureReturn #False
EndProcedure

Procedure LoadSpeedHistory(path.s, machine.s)
  Protected file.i, key.s, row.s, seconds.i, rate.d, stamp.q, paired.i, factor.d
  speedHistoryPath = path : speedMachine = machine
  ClearMap(sustained()) : ClearMap(lastTest())
  ClearMap(sessionSpeed()) : ClearMap(sessionSeconds())
  If path = "" Or FileSize(path) <= 0 Or FileSize(path) > 65536 : ProcedureReturn : EndIf
  file = ReadFile(#PB_Any, path)
  If Not file : ProcedureReturn : EndIf
  If ReadString(file, #PB_UTF8) = machine
    While Not Eof(file) And MapSize(sustained()) < #SPEED_PROFILE_LIMIT
      row = ReadString(file, #PB_UTF8)
      If CountString(row, #TAB$) <> 5 : Continue : EndIf
      key = StringField(row, 1, #TAB$)
      rate = ValD(StringField(row, 2, #TAB$))
      seconds = Val(StringField(row, 3, #TAB$))
      stamp = Val(StringField(row, 4, #TAB$))
      If Len(key) > 0 And Len(key) <= 240 And rate > 0 And rate < 1.0e15 And seconds >= #MIN_LEARNING_SECONDS And seconds <= 600 And stamp > 0
        sustained(key)\samplesPerSecond = rate
        sustained()\seconds = seconds
        sustained()\updated = stamp
        factor = ValD(StringField(row, 5, #TAB$))
        paired = Val(StringField(row, 6, #TAB$))
        If paired >= #MIN_LEARNING_SECONDS And paired <= 600 And factor >= 0.5 And factor <= 1.5
          sustained()\factor = factor
          sustained()\pairedSeconds = paired
        EndIf
      EndIf
    Wend
  EndIf
  CloseFile(file)
EndProcedure

Procedure InitSpeedHistory()
  Protected dir.s = GetEnvironmentVariable("LOCALAPPDATA")
  If dir = "" : ProcedureReturn : EndIf
  dir + "\Coinflip"
  CreateDirectory(dir)
  LoadSpeedHistory(dir + "\speed-v1.tsv", GetCpuBrandString() + "|" + Str(GetCpuCountCached()))
EndProcedure

; Each sustained run contributes its duration, up to five minutes. Keep
; at most ten minutes of past weight so a change of power mode can be learned.
Procedure RecordRunSpeed(key.s, samples.q, elapsedMs.d, test.i, completed.i, failed.i)
  Protected speed.d, seconds.i, prior.i, oldest.s, stamp.q = #MAX_COUNT
  If failed Or elapsedMs < 250.0 Or samples < 1 Or key = "" : ProcedureReturn : EndIf
  speed = samples * 1000.0 / elapsedMs
  If test Or elapsedMs < #MIN_LEARNING_SECONDS * 1000
    If completed
      sessionSpeed(key) = speed
      sessionSeconds(key) = elapsedMs / 1000.0
      If test
        sessionSeconds(key) = 2.0
        lastTest(key)\rate = speed
        lastTest()\finished = DateUTC()
      EndIf
    EndIf
    ProcedureReturn
  EndIf
  ; A manual stop after 30 seconds has a valid elapsed time and completed count.
  If Not FindMapElement(sustained(), key) And MapSize(sustained()) >= #SPEED_PROFILE_LIMIT
    ForEach sustained()
      If sustained()\updated < stamp
        stamp = sustained()\updated
        oldest = MapKey(sustained())
      EndIf
    Next
    DeleteMapElement(sustained(), oldest)
  EndIf
  seconds = MinIntValue(300, Int(elapsedMs / 1000.0))
  prior = sustained(key)\seconds
  sustained()\samplesPerSecond = (sustained()\samplesPerSecond * prior + speed * seconds) / (prior + seconds)
  sustained()\seconds = MinIntValue(600, prior + seconds)
  sustained()\updated = DateUTC()
  ; Pair a test with the first matching long run begun within ten minutes.
  ; Learn how much of the short speed this particular workload sustains.
  If FindMapElement(lastTest(), key)
    Protected age.q = DateUTC() - lastTest()\finished - Int(elapsedMs / 1000.0)
    Protected factor.d = speed / lastTest()\rate
    If age >= -1 And age <= 600 And factor >= 0.5 And factor <= 1.5
      prior = sustained()\pairedSeconds
      sustained()\factor = (sustained()\factor * prior + factor * seconds) / (prior + seconds)
      sustained()\pairedSeconds = MinIntValue(600, prior + seconds)
    EndIf
    DeleteMapElement(lastTest(), key)
  EndIf
  If Not SaveSpeedHistory()
    LogLine("Speed history could not be saved. This estimate is available until exit.")
  EndIf
EndProcedure

; Baselines from the measured V1.22 trials on the Ryzen AI 9 HX 370.
; Ratios compare samples per second, including the measured timer overrun.
; Apply them only to the graph-on, no-file workloads actually tested.
Procedure.d InitialSpeedFactor(key.s, seconds.d, machine.s)
  If seconds <= 2.0 Or Not FindString(machine, "Ryzen AI 9 HX 370") : ProcedureReturn 1.0 : EndIf
  Protected shortFactor.d, longFactor.d
  Select key
    Case "24|350757|0|1|K5|10000|10000"
      shortFactor = 0.984692 : longFactor = shortFactor
    Case "576|350757|1|1|B0|10000|10000", "576|350757|1|1|B0p52|10000|10000"
      shortFactor = 0.963951 : longFactor = 0.954787
    Default
      ProcedureReturn 1.0
  EndSelect
  If seconds < 4.0 : ProcedureReturn 1.0 + (shortFactor - 1.0) * (seconds - 2.0) / 2.0 : EndIf
  If seconds >= 60.0 : ProcedureReturn longFactor : EndIf
  ProcedureReturn shortFactor + (longFactor - shortFactor) * (seconds - 4.0) / 56.0
EndProcedure

Procedure.d PredictedRate(key.s, seconds.d)
  Protected shortSpeed.d, measuredFor.d = 2.0, longSpeed.d, weight.d
  If FindMapElement(sessionSpeed(), key) : shortSpeed = sessionSpeed() : EndIf
  If FindMapElement(sessionSeconds(), key) : measuredFor = sessionSeconds() : EndIf
  If FindMapElement(sustained(), key)
    longSpeed = sustained()\samplesPerSecond
    If sustained()\pairedSeconds > 0 And FindMapElement(lastTest(), key)
      If DateUTC() - lastTest()\finished <= 600
        longSpeed = lastTest()\rate * sustained()\factor
      EndIf
    EndIf
  EndIf
  If shortSpeed <= 0 : ProcedureReturn longSpeed : EndIf
  If seconds <= measuredFor : ProcedureReturn shortSpeed : EndIf
  If longSpeed > 0
    ; Use this PC's own sustained measurements instead of the starting factors.
    If seconds >= #MIN_LEARNING_SECONDS : ProcedureReturn longSpeed : EndIf
    weight = (1.0 - measuredFor / seconds) / (1.0 - measuredFor / #MIN_LEARNING_SECONDS)
    ProcedureReturn shortSpeed + weight * (longSpeed - shortSpeed)
  EndIf
  ; A short ordinary run may already include some slowdown. Correct only
  ; for the extra time beyond that measurement, once.
  ProcedureReturn shortSpeed * InitialSpeedFactor(key, seconds, speedMachine) / InitialSpeedFactor(key, measuredFor, speedMachine)
EndProcedure

Procedure.d MeasuredSpeed(threads.q, flips.q, writing.i, seconds.d = 60.0, samples.q = 0)
  Protected key.s = SpeedKey(threads, flips, writing)
  Protected speed.d = PredictedRate(key, seconds), i.i
  If samples > 0 And speed > 0.0
    ; A fixed target has no duration yet. Refine the initial time estimate.
    For i = 1 To 3
      speed = PredictedRate(key, samples / speed)
    Next
  EndIf
  ProcedureReturn speed
EndProcedure

Procedure.q ForecastSamples(speed.d, seconds.q)
  If speed <= 0 Or seconds <= 0 : ProcedureReturn 0 : EndIf
  If speed * seconds >= 9.22e18 : ProcedureReturn -1 : EndIf
  ProcedureReturn Int(speed * seconds)
EndProcedure

Procedure.s TimeHint(seconds.d)
  If seconds < 1.0 : ProcedureReturn "Under 1 second" : EndIf
  If seconds > 3155760000.0 : ProcedureReturn "Over 100 years" : EndIf
  If seconds >= 86400 : ProcedureReturn "About " + CountText(Int(seconds / 86400.0 + 0.5)) + " d" : EndIf
  If seconds < 60 : ProcedureReturn "About " + Str(Int(seconds + 0.5)) + " s" : EndIf
  ProcedureReturn "About " + FormatDuration(seconds)
EndProcedure

Procedure SetPlanHint(hint.s)
  If GetGadgetText(#G_Estimate) <> hint : SetGadgetText(#G_Estimate, hint) : EndIf
EndProcedure

Procedure StepPlan(direction.i)
  Protected flips.q = ParseIntQFromGadget(#G_Flips, 0), amount.q, leftOver.q
  If simulationIsRunning : ProcedureReturn : EndIf
  If SelectedPlan() = #PlanDuration
    amount = ParseIntQFromGadget(#G_Duration, 1)
    SetGadgetText(#G_Duration, Str(ClampQ(MinIntValue(amount, 3162240000) + direction, 1, 3162240000)))
  ElseIf SelectedPlan() = #PlanTotal And flips >= 1 And flips <= #MAX_FLIPS
    amount = WholeSamples(GetGadgetText(#G_FlipGoal), flips, @leftOver)
    If amount < 1 : amount = 1 : EndIf
    If direction > 0
      If amount > #MAX_COUNT / 10 : ProcedureReturn : EndIf
      amount * 10
    Else
      amount = MaxIntValue(1, amount / 10)
    EndIf
    autoGoal = #False
    SetGadgetText(#G_FlipGoal, FlipText(amount, flips))
  EndIf
EndProcedure

Procedure.i ClockPlan(mode.i)
  ProcedureReturn Bool(mode = #PlanDuration Or mode = #PlanUntil Or mode = #PlanTest)
EndProcedure

; Until the first manual edit the default total follows the worker policy
; exactly as before. A typed target remains fixed when changing samplers.
Procedure.q FixedSamples(threads.q, inst.q, runs.q, flips.q, *unused.Quad)
  Protected count.q, current.s = GetGadgetText(#G_FlipGoal)
  If autoGoal And current <> lastAutoGoal And current <> "" : autoGoal = #False : EndIf
  If advancedPlan Or autoGoal
    count = BlockSamples(threads, inst, runs)
    If count < 1 : ProcedureReturn -1 : EndIf
    If autoGoal
      lastAutoGoal = FlipText(count, flips)
      If current <> lastAutoGoal : SetGadgetText(#G_FlipGoal, lastAutoGoal) : EndIf
    EndIf
    ProcedureReturn count
  EndIf
  ProcedureReturn WholeSamples(current, flips, *unused)
EndProcedure

; K uniform draws bound the unrounded z score by sqrt(3K). Translate that
; bound through count rounding, clipping and the whole-head display.
Procedure.i CltHeadLimit(n.q, k.q)
  If n < 1 Or n > #MAX_FLIPS Or k < 1 Or k > 1000000 : ProcedureReturn -1 : EndIf
  Protected upper.q = Int((n + Sqr(3.0 * k * n) + 1.0) * 0.5)
  ProcedureReturn MinIntValue(n, upper) - ((n + 1) >> 1)
EndProcedure

Procedure.s CltLimitText(n.q, k.q, threshold.q)
  Protected limit.q = CltHeadLimit(n, k)
  If limit < 0 : ProcedureReturn "Check flips and CLT draws" : EndIf
  Protected label.s = "CLT limit " + CountText(limit) + " heads"
  If threshold > limit
    label + "  |  " + CountText(threshold) + " unreachable"
  Else
    label + "  |  Rare results may be missed"
  EndIf
  ProcedureReturn label
EndProcedure

; First point on the actual 52-bit grid strictly inside a BTPE tail.
; Search after multiplication to account for rounding at the boundary.
Procedure.q FirstTailPoint(boundary.d, scale.d)
  Protected lo.q, hi.q = #LSR_MASK_12, mid.q
  While lo < hi
    mid = (lo + hi) >> 1
    If ((mid + 0.5) * #OPEN_SCALE) * scale > boundary
      hi = mid
    Else
      lo = mid + 1
    EndIf
  Wend
  ProcedureReturn lo
EndProcedure

; Conservative upper bound in displayed heads. Stop at the largest
; selectable threshold. No change to the generated samples or thresholds.
; Compare relative binomial mass with the smallest possible acceptance
; ordinate at each distance. Past the centre the mass falls more steeply
; than either tail envelope. Allow for roundoff in the log-factorial test.
Procedure.i ExactHeadBound(n.q, method.i)
  Protected last.i = MinIntValue(n >> 1, 65535)
  If n <= 20 : ProcedureReturn last : EndIf
  If method = #METHOD_ASM : method = 0 : EndIf
  If method = 0 And n <= #SMALL_BINOMIAL : method = 1 : EndIf
  Protected lower.i = n >> 1, upper.i = n - lower, d.i
  Protected e.BtpeEnvelope, firstLeft.q, firstRight.q
  Protected.d lmin, rmin, leftV, rightV, a, b, alpha, scale, us, dist, t, ratio = 1.0
  If method = 0
    BuildEnvelope(n, @e)
    firstLeft = FirstTailPoint(e\p2, e\p4)
    firstRight = FirstTailPoint(e\p3, e\p4)
    lmin = (((firstLeft + 0.5) * #OPEN_SCALE) * e\p4 - e\p2) * e\xll
    rmin = (((firstRight + 0.5) * #OPEN_SCALE) * e\p4 - e\p3) * e\xlr
  Else
    ; For BTRD the outer branch scales the second draw by v_r. BTRS
    ; uses an unscaled draw. Bound both with the far edge of the bin.
    b = 1.15 + 2.53 * Sqr(0.25 * n)
    a = -0.0873 + 0.0248 * b + 0.005
    alpha = (2.83 + 5.1 / b) * Sqr(0.25 * n)
    scale = #OPEN_MIN * alpha
    If method = 1 : scale * (0.92 - 4.2 / b) : EndIf
  EndIf
  For d = 1 To last
    ratio = ratio * (lower - d + 1) / (upper + d)
    If ratio > 1.0e-12 : Continue : EndIf
    If method = 0
      ; Left uses floor(xl + log(v)/xll), right floor(xr - log(v)/xlr).
      leftV = Exp((lower - d - e\xl) * e\xll)
      rightV = Exp((e\xr - upper - d - 1) * e\xlr)
      If leftV < #OPEN_MIN : leftV = #OPEN_MIN : EndIf
      If rightV < #OPEN_MIN : rightV = #OPEN_MIN : EndIf
      If ratio * 1.000001 < lmin * leftV And ratio * 1.000001 < rmin * rightV : ProcedureReturn d - 1 : EndIf
    Else
      ; Invert distance = (0.5 - us) * (2*a/us + b) stably.
      dist = d + 0.5 + Bool(n & 1) * 0.5
      t = dist + 2 * a - 0.5 * b
      us = 2 * a / (Sqr(t * t + 4 * a * b) + t)
      If ratio * 1.000001 < scale / (a / (us * us) + b) : ProcedureReturn d - 1 : EndIf
    EndIf
  Next
  ProcedureReturn last
EndProcedure

Procedure.i SamplerHeadBound(n.q, sampler.i, method.i, k.i)
  Static cachedN.q, cachedMethod.i, cachedBound.i
  If n < 1 Or n > #MAX_FLIPS : ProcedureReturn -1 : EndIf
  ; Counting bits has no rejection envelope. Only the physical maximum
  ; is asserted. A finite pseudorandom stream cannot certify every outcome.
  If sampler <> #MODE_BINOMIAL : ProcedureReturn n >> 1 : EndIf
  If method = 2 : ProcedureReturn CltHeadLimit(n, k) : EndIf
  If n <> cachedN Or method <> cachedMethod
    cachedN = n : cachedMethod = method
    cachedBound = ExactHeadBound(n, method)
  EndIf
  ProcedureReturn cachedBound
EndProcedure

Procedure.s RangeText(limit.i, threshold.i)
  If limit < 0 : ProcedureReturn "Check sample size" : EndIf
  If threshold > limit : ProcedureReturn CountText(threshold) + " unreachable  |  limit " + CountText(limit) : EndIf
  If limit >= 65535 : ProcedureReturn "Upper bound at least 65,535 heads" : EndIf
  ProcedureReturn "Upper bound  " + CountText(limit) + " heads"
EndProcedure

Procedure UpdateSamplerLimit()
  If SelectedSampler() <> #MODE_BINOMIAL : ProcedureReturn : EndIf
  Protected n.q = ParseIntQFromGadget(#G_Flips, -1), method.i = GetGadgetState(#G_BinomMethod)
  Protected k.q = ParseIntQFromGadget(#G_BinomK, -1), threshold.q = ParseIntQFromGadget(#G_PlotThreshold, -1), label.s
  If method = 2
    label = CltLimitText(n, k, threshold)
  Else
    label = RangeText(SamplerHeadBound(n, #MODE_BINOMIAL, method, k), threshold)
  EndIf
  If GetGadgetText(#G_CltLimit) <> label : SetGadgetText(#G_CltLimit, label) : EndIf
EndProcedure

Procedure UpdateDerivedInfo()
  If updatingPlan Or simulationIsRunning : ProcedureReturn : EndIf
  UpdateSamplerLimit()
  Protected threads.q, flips.q, inst.q, runs.q, totalSamples.q, bytes.q, unused.q
  Protected mode.i = SelectedPlan(), timed.i = ClockPlan(mode), saving.i = GetGadgetState(#G_SaveToFile)
  Protected seconds.q, speed.d, prefix.s, hint.s, error.s, gross.s, label.s, outputSummary.s = "Off"
  Protected sampleLabel.s = "Samples", flipLabel.s = "Flips"
  inst  = ParseIntQFromGadget(#G_Instances, -1)
  runs  = ParseIntQFromGadget(#G_Runs, -1)
  flips = ParseIntQFromGadget(#G_Flips, -1)
  Protected custom.q = ParseIntQFromGadget(#G_CustomThreads, -1)
  SyncOutputFormat()
  Protected planPath.s = SelectedOutputPath()
  Protected width.i = OutputWidthBytes(planPath)
  threads = ResolveThreadCount(GetGadgetState(#G_ThreadPolicy), custom, SelectedSampler())
  updatingPlan = #True
  If flips < 1 Or flips > #MAX_FLIPS
    error = "Check flips per sample"
  ElseIf GetGadgetState(#G_ThreadPolicy) = 2 And custom <> threads
    error = "Check worker count"
  Else
    If timed
      seconds = PlanSeconds(mode)
    Else
      totalSamples = FixedSamples(threads, inst, runs, flips, @unused)
    EndIf
    speed = MeasuredSpeed(threads, flips, saving, seconds, totalSamples)
    If saving And speed <= 0
      speed = MeasuredSpeed(threads, flips, 0, seconds, totalSamples)
      If speed > 0 : prefix = "No disk: " : EndIf
    EndIf
    If timed
      sampleLabel = "Est. samples" : flipLabel = "Est. flips"
      If seconds <= 0
        error = "Check the duration"
        If mode = #PlanUntil : error = "Choose a future time" : EndIf
      ElseIf speed > 0
        totalSamples = ForecastSamples(speed, seconds)
        If totalSamples < 0
          error = "Over sample limit"
        Else
          hint = prefix + "~ " + FormatNamedNumber(1.0 * totalSamples * flips) + " flips"
        EndIf
      EndIf
    Else
      ; The fixed sample count was used to estimate the running time above.
      If totalSamples < 0 Or totalSamples >= #MAX_COUNT
        error = "Check the total amount"
      ElseIf totalSamples = 0
        error = "Enter at least one sample"
      ElseIf unused
        hint = "Rounded down to full samples"
      ElseIf speed > 0
        hint = prefix + TimeHint(totalSamples / speed)
      EndIf
    EndIf
  EndIf
  If error <> ""
    SetPlanHint(error)
    DrawDerivedCanvas(error)
    DrawOutputInfo("")
    updatingPlan = #False
    ProcedureReturn
  EndIf

  If hint = "" : hint = "Speed not measured yet" : EndIf
  If SelectedSampler() <> #MODE_BINOMIAL And ParseIntQFromGadget(#G_PlotThreshold, -1) > (flips >> 1)
    hint = "Threshold unreachable for this sample size"
  EndIf
  SetPlanHint(hint)
  width = PreferredWidth(width, flips, totalSamples)
  If timed And speed <= 0
    DrawDerivedCanvas("Time" + #TAB$ + FormatDuration(seconds) + #LF$ + "Est. flips" + #TAB$ + "Test speed first" + #LF$ + "Stop" + #TAB$ + "Automatic")
    outputSummary = "Unknown"
  Else
    gross = FlipText(totalSamples, flips)
    label = FormatNamedNumber(1.0 * totalSamples * flips)
    ; Compare estimates before enabling disk access. Safety checks always
    ; use the upper bound, independent of the displayed estimate.
    bytes = MaxFileBytes(totalSamples, width, flips)
    outputSummary = DisplayFileSize(TypicalFileBytes(totalSamples, width, flips))
    If timed Or width < 0 : outputSummary = "~ " + outputSummary : EndIf
    If timed
      DrawDerivedCanvas(sampleLabel + #TAB$ + CountText(totalSamples) + #LF$ + flipLabel + #TAB$ + label + #LF$ + "Time" + #TAB$ + FormatDuration(seconds))
    Else
      If Len(gross) > 25 : gross = label : EndIf
      DrawDerivedCanvas(sampleLabel + #TAB$ + CountText(totalSamples) + #LF$ + flipLabel + #TAB$ + gross + #LF$ + "Run size" + #TAB$ + label)
    EndIf
  EndIf
  Protected fileFormat.s = FormatSummary(width, flips), formatLabel.s = "Format", sizeLabel.s = "If saved"
  Protected explanation.s = FormatDetails(width, flips)
  uiSaveSamples = totalSamples
  GadgetToolTip(#G_OutputFormat, explanation)
  If saving
    Protected preview.SaveVolume, diskNote.s
    If OutputFormatIndex(planPath) < 0
      diskNote = "Choose .cfcomp, .cf16, .cfdata or .data."
      fileFormat = "Check extension"
    Else
      diskNote = InspectSaveVolume(planPath, @preview)
    EndIf
    If diskNote = ""
      formatLabel = preview\fs
      diskNote = SaveLimitDetails(@preview, width, flips, totalSamples)
      sizeLabel = "Size / limit"
      If bytes < 0 Or bytes > preview\budget Or OutputCapacity(preview\budget, width, flips) = 0
        sizeLabel = "Too large"
        outputSummary = DisplayFileSize(bytes)
      EndIf
      outputSummary + " / " + DisplayFileSize(preview\budget)
    Else
      sizeLabel = "Check folder"
      outputSummary = "Unavailable"
    EndIf
    GadgetToolTip(#G_OutputInfo, explanation + #LF$ + diskNote)
  Else
    GadgetToolTip(#G_OutputInfo, explanation + #LF$ + "Saving is off. Click for details. A ~ marks an estimate.")
  EndIf
  DrawOutputInfo(formatLabel + #TAB$ + fileFormat + #LF$ + sizeLabel + #TAB$ + outputSummary)
  updatingPlan = #False
EndProcedure

Procedure DisableSettings(disable.i)
  Protected state.i = Bool(disable)
  Protected control.i
  For control = #G_PlanToggle To #G_TestSpeed
    DisableGadget(control, state)
  Next
  DisableGadget(#G_Instances, state)
  DisableGadget(#G_Runs, state)
  DisableGadget(#G_Flips, state)
  DisableGadget(#G_BufferMiB, state)
  DisableGadget(#G_LocalBatch, state)
  DisableGadget(#G_SamplerMode, state)
  DisableGadget(#G_BinomMethod, state)
  DisableGadget(#G_BinomK, state)
  DisableGadget(#G_ForceKernel, state)
  DisableGadget(#G_SaveToFile, state)
  DisableGadget(#G_OutputFormat, state)
  DisableGadget(#G_OutputPath, state)
  DisableGadget(#G_BrowsePath, state)
  DisableGadget(#G_ThreadPolicy, state)
  DisableGadget(#G_CustomThreads, state)
EndProcedure

Procedure ApplySamplerUIRules()
  Protected binomial.i = Bool(GetGadgetState(#G_SamplerMode) = #MODE_BINOMIAL)
  DisableGadget(#G_BinomMethod, #False)
  DisableGadget(#G_BinomK, Bool(Not binomial Or GetGadgetState(#G_BinomMethod) <> 2))
  DisableGadget(#G_ForceKernel, binomial)
  HideGadget(#G_LblKernelHeader, binomial)
  HideGadget(#G_ForceKernel, binomial)
  HideGadget(#G_CltLimit, Bool(Not binomial))
EndProcedure

; Only rebuild the list when changing family. Remember each family's method.
Procedure PopulateMethods(family.i)
  gLastSamplerMode = family
  ClearGadgetItems(#G_BinomMethod)
  If family = #MODE_BINOMIAL
    AddGadgetItem(#G_BinomMethod, -1, "BTPE exact")
    AddGadgetItem(#G_BinomMethod, -1, "BTRD exact")
    AddGadgetItem(#G_BinomMethod, -1, "CLT approximation")
    AddGadgetItem(#G_BinomMethod, -1, "CPython exact (BG + BTRS)")
    AddGadgetItem(#G_BinomMethod, -1, "BTPE x64 assembly")
    SetGadgetState(#G_BinomMethod, gLastBinomialMethod)
    GadgetToolTip(#G_BinomMethod, "BTPE and BTPE x64 assembly use the same samples for a fixed seed and worker count. CLT is approximate.")
  Else
    AddGadgetItem(#G_BinomMethod, -1, "xoshiro256++")
    AddGadgetItem(#G_BinomMethod, -1, "Buffered RandomData")
    SetGadgetState(#G_BinomMethod, gLastBitMethod)
    GadgetToolTip(#G_BinomMethod, "xoshiro256++ generates bits directly. Buffered RandomData counts bits from a random byte buffer.")
  EndIf
EndProcedure

Procedure SyncConfigurationSelectionCache()
  gLastBinomialMethod = 0
  gLastBitMethod = 0
  PopulateMethods(GetGadgetState(#G_SamplerMode))
EndProcedure

Declare ApplyThreadUIRules()
Procedure HandleConfigurationComboChange(gadget.i, eventType.i)
  If simulationIsRunning Or gHandlingConfigComboEvent Or eventType <> #PB_EventType_Change : ProcedureReturn : EndIf
  Protected family.i = GetGadgetState(#G_SamplerMode), method.i = GetGadgetState(#G_BinomMethod)
  If family < 0 : ProcedureReturn : EndIf
  Select gadget
    Case #G_SamplerMode
      If family = gLastSamplerMode : ProcedureReturn : EndIf
    Case #G_BinomMethod
      If method < 0 Or family <> gLastSamplerMode : ProcedureReturn : EndIf
      If family = #MODE_BINOMIAL
        If method = gLastBinomialMethod : ProcedureReturn : EndIf
        gLastBinomialMethod = method
      Else
        If method = gLastBitMethod : ProcedureReturn : EndIf
        gLastBitMethod = method
      EndIf
    Default
      ProcedureReturn
  EndSelect

  gHandlingConfigComboEvent = #True
  BeginUiRedrawBatch()
  If gadget = #G_SamplerMode
    If family = #MODE_BINOMIAL
      bitGraphChoice = GetGadgetState(#G_LiveGraph)
      SetGadgetState(#G_LiveGraph, binomialGraphChoice)
    Else
      binomialGraphChoice = GetGadgetState(#G_LiveGraph)
      SetGadgetState(#G_LiveGraph, bitGraphChoice)
    EndIf
    PopulateMethods(family)
    ApplyPlotUIRules()
  EndIf
  configuredSamplerMode = SelectedSampler()
  configuredBinomialMethod = gLastBinomialMethod
  ApplySamplerUIRules()
  ApplyThreadUIRules()
  UpdateDerivedInfo()
  EndUiRedrawBatch()
  gHandlingConfigComboEvent = #False
EndProcedure

Procedure ApplyThreadUIRules()
  If simulationIsRunning : ProcedureReturn : EndIf
  Protected policy.i = GetGadgetState(#G_ThreadPolicy)
  Protected sampler.i = SelectedSampler()
  Protected custom.q = ParseIntQFromGadget(#G_CustomThreads, GetCpuCountCached())
  Protected threads.q = ResolveThreadCount(policy, custom, sampler)

  ; Keep global in sync for pool sizing calls outside StartSimulation().
  workerThreadCount = threads
  DisableGadget(#G_ThreadPolicy, #False)

  If policy = 2
    DisableGadget(#G_CustomThreads, #False)
  Else
    SetGadgetText(#G_CustomThreads, Str(threads))
    DisableGadget(#G_CustomThreads, #True)
  EndIf
EndProcedure

Procedure ApplySaveUIRules()
  ; Enable/disable output file selection based on the Save checkbox.
  Protected save.i = GetGadgetState(#G_SaveToFile)
  DisableGadget(#G_BufferMiB, Bool(Not save))

  If save
    DisableGadget(#G_OutputPath, #False)
    DisableGadget(#G_BrowsePath, #False)
    GadgetToolTip(#G_OutputPath, "Output file path (used only when saving is enabled).")
    GadgetToolTip(#G_BrowsePath, "Browse for output file path.")
  Else
    DisableGadget(#G_OutputPath, #True)
    DisableGadget(#G_BrowsePath, #True)
    GadgetToolTip(#G_OutputPath, "Disabled: enable 'Save sample data' to select a file path.")
    GadgetToolTip(#G_BrowsePath, "Disabled: enable 'Save sample data' to browse for a file.")
  EndIf
EndProcedure

; =============================================================================
; Plot UI rules (industry-standard behavior)
; =============================================================================
Procedure ApplyPlotUIRules()
  ; Graph selection is locked during a run so the log label matches measured work.
  liveGraphEnabled = GetGadgetState(#G_LiveGraph)
  DisableGadget(#G_LiveGraph, simulationIsRunning)

  ; Threshold affects plot + ">= threshold" counts. Lock while running to keep stats consistent.
  Protected threshold.q = ParseIntQFromGadget(#G_PlotThreshold, -1)
  If threshold >= 0 And threshold <= 65535 : configuredPlotThreshold = threshold : EndIf
  lastPlotThresholdText = GetGadgetText(#G_PlotThreshold)
  UpdateSamplerLimit()
  DisableGadget(#G_PlotThreshold, simulationIsRunning)

  ; The "Load data..." button is only meaningful when the simulator is NOT running.
  DisableGadget(#G_LoadData, simulationIsRunning)

  ; The chart identifies the source even when the last plot is frozen.
  UpdateDistributionPlot()
EndProcedure

; =============================================================================

Procedure ApplyConfigurationUIRules()
  If simulationIsRunning : ProcedureReturn : EndIf
  ApplySamplerUIRules()
  ApplyThreadUIRules()
  ApplySaveUIRules()
EndProcedure

Procedure ApplyRunControlUI(isRunning.i)
  BeginUiRedrawBatch()
  DisableSettings(isRunning)
  DisableGadget(#G_Start, Bool(isRunning))
  DisableGadget(#G_Stop, Bool(Not isRunning))
  DisableGadget(#G_AnalyseLog, isRunning)
  DisableGadget(#G_LoadLog, isRunning)
  DisableGadget(#G_ClearLog, isRunning)
  ApplyConfigurationUIRules()
  ApplyPlotUIRules()
  EndUiRedrawBatch()
EndProcedure

Global lastPlotStatusText.s

Procedure.s DeviationText(value.d)
  ; Floor the nonnegative distance, never the midpoint. For odd n, both
  ; nearest outcomes are half a head away and both display as zero.
  ProcedureReturn FormatNumber(Int(value), 0, ".", ",")
EndProcedure

Procedure SetPlotStatusLine(prefix.s, progress.i, etaSeconds.d, throughputFlipsPerMs.d, liveThroughputFlipsPerMs.d, maxDeviation.d, maxPct.d, zSigma.d, forceUpdate.i = #False)
  Protected pct.i = progress
  Protected text.s

  If IsGadget(#G_PlotInfo) = 0 : ProcedureReturn : EndIf

  If pct < 0 : pct = 0 : EndIf
  If pct > 100 : pct = 100 : EndIf

  Protected divider.s = "   |   "
  text = prefix
  If prefix <> "Ready" : text + "  " + Str(pct) + "%" : EndIf
  ; Put both unabridged rates before optional fields. The chart can be
  ; resized without turning two different measurements into the same "3B".
  If throughputFlipsPerMs >= 0.0 : text + divider + "Avg  " + FormatCfMs(throughputFlipsPerMs) : EndIf
  If liveThroughputFlipsPerMs >= 0.0 : text + divider + "Live  " + FormatCfMs(liveThroughputFlipsPerMs) : EndIf
  If etaSeconds >= 0.0 : text + divider + "ETA  " + FormatDuration(etaSeconds) : EndIf
  If maxDeviation >= 0
    text + divider + "Max  " + DeviationText(maxDeviation) + " heads  (" + WholePercent(maxPct) + ", " + FormatSD(zSigma) + sigmaUnit + ")"
  EndIf

  ; Match the progress bar cadence. Both controls use the same snapshot.
  If forceUpdate = #False And text = lastPlotStatusText : ProcedureReturn : EndIf

  DrawPlotStatusCanvas(text, forceUpdate)
  lastPlotStatusText = text
EndProcedure

; =============================================================================
; Load exact, compact or legacy samples while the simulator is stopped
; - Validates the header and all samples before replacing the displayed data.
; - Computes mean, std-dev (Welford), max, and count >= threshold
; - Stores the stats into the same globals used by the live plot
; =============================================================================
; Decode one bounded block. Return its byte length or zero on invalid data.
; The reader consumes at most 32 bits per code, even with a corrupt prefix.
Procedure.i DecodeRiceBlock(*src, available.i, count.i, bits.i, *dest)
  If available < 2 : ProcedureReturn 0 : EndIf
  Protected tag.i = PeekA(*src), raw.i = Bool(tag >= 128), k.i = tag & 127
  Protected i.i, pos.i = 1, used.i, word.q, q.i, v.q, mask.q
  If k > bits Or (raw And k = 0) Or (Not raw And k >= bits) : ProcedureReturn 0 : EndIf
  mask = (1 << k) - 1
  For i = 0 To count - 1
    While used < 32 And pos < available
      word | (PeekA(*src + pos) << used)
      used + 8 : pos + 1
    Wend
    q = 0
    If Not raw
      While (word & 1) = 0
        If used <= k Or q >= 31 - k : ProcedureReturn 0 : EndIf
        q + 1 : word >> 1 : used - 1
      Wend
      word >> 1 : used - 1
    EndIf
    If used < k : ProcedureReturn 0 : EndIf
    v = (q << k) | (word & mask)
    If v >= (1 << bits) : ProcedureReturn 0 : EndIf
    PokeL(*dest + i * 4, v)
    word >> k : used - k
  Next
  ; Any complete prefetched bytes belong to the next block.
  If word & ((1 << (used % 8)) - 1) : ProcedureReturn 0 : EndIf
  pos - used / 8
  If pos > 1 + (count * bits + 7) / 8 : ProcedureReturn 0 : EndIf
  ProcedureReturn pos
EndProcedure

Procedure.s ReadDeviationFile(filePath.s)
  Protected file.i, remaining.q, count.q, width.i = OutputWidthBytes(filePath)
  Protected n.q, v.i, sample.d, mean.d, m2.d, delta.d, largest.d
  Protected bytes.i, offset.i, *buf, issue.s
  Protected expectedCount.q, bits.i, mask.q, pending.i, word.q, magic.q = #DATA_MAGIC
  Protected Dim bins.q(65535)
  If @bins() = 0 : ProcedureReturn "Could not allocate histogram." : EndIf

  file = ReadFile(#PB_Any, filePath)
  If file = 0 : ProcedureReturn "Could not open the data file." : EndIf
  remaining = Lof(file)
  Protected actualMagic.q, take.i, readSize.i, decoded.i, blockSize.i, blockPos.i
  Protected Dim blockValues.l(#RICE_BLOCK - 1)
  If width <> 2
    If remaining >= HeaderBytes(width) : actualMagic = ReadQuad(file) : EndIf
    ; Older .cfcomp files and small new runs may have a CFPACK1 header.
    If width = #Adaptive And actualMagic = #PACK_MAGIC : width = 0 : EndIf
    Select width
      Case 0            : magic = #PACK_MAGIC
      Case #Adaptive    : magic = #RICE_MAGIC
      Case #DirectWords : magic = #WORD_MAGIC
    EndSelect
    If actualMagic <> magic
      issue = "Invalid Coinflip header or wrong filename extension."
    Else
      n = ReadQuad(file)
      If n < 1 Or n > #MAX_FLIPS
        issue = "Invalid sample size in header."
      ElseIf width <= 0
        expectedCount = ReadQuad(file)
        bits = SampleBits(0, n)
        mask = (1 << bits) - 1
        If expectedCount < 1 Or remaining > MaxFileBytes(expectedCount, width, n)
          issue = "Invalid sample count or file length."
        ElseIf width = 0 And remaining <> SavedBytes(expectedCount, bits, #PACK_HEADER)
          issue = "Invalid compact sample count or file length."
        ElseIf width = #DirectWords And (remaining % 2 Or expectedCount > (remaining - #PACK_HEADER) / 2)
          issue = "Incomplete 16-bit file."
        EndIf
      EndIf
    EndIf
    remaining - HeaderBytes(width)
  EndIf
  If issue = "" And width > 0
    If remaining < width Or remaining % width <> 0 : issue = "Empty file or incomplete sample." : EndIf
  EndIf
  *buf = AllocateMemory(1048576)
  If *buf = 0 : issue = "Could not allocate the read buffer." : EndIf
  While issue = "" And remaining > 0
    ; Retain the unfinished record when a block or extended word straddles
    ; the 1 MiB input buffer. The inner loop always consumes complete blocks.
    bytes - offset
    If bytes > 0 : MoveMemory(*buf + offset, *buf, bytes) : EndIf
    readSize = MinIntValue(remaining, 1048576 - bytes)
    If readSize < 1 Or ReadData(file, *buf + bytes, readSize) <> readSize
      issue = "The file could not be read completely."
      Break
    EndIf
    remaining - readSize : bytes + readSize : offset = 0
    While offset < bytes Or blockPos < blockSize Or (width = 0 And count < expectedCount And pending >= bits)
      If width < 0
        If count >= expectedCount : issue = "Unexpected trailing data." : Break : EndIf
        If width = #Adaptive
          If blockPos = blockSize
            take = MinIntValue(#RICE_BLOCK, expectedCount - count)
            If remaining And bytes - offset < 1 + (take * bits + 7) / 8 : Break : EndIf
            decoded = DecodeRiceBlock(*buf + offset, bytes - offset, take, bits, @blockValues())
            If decoded = 0 : issue = "Invalid adaptive block or padding." : Break : EndIf
            offset + decoded : blockSize = take : blockPos = 0
          EndIf
          v = blockValues(blockPos) : blockPos + 1
        Else
          If remaining And bytes - offset < 6 : Break : EndIf
          If bytes - offset < 2 : issue = "Missing 16-bit value." : Break : EndIf
          v = PeekU(*buf + offset) : offset + 2
          If v = #WORD_ESCAPE
            If bytes - offset < 4 : issue = "Missing extended value." : Break : EndIf
            v = PeekL(*buf + offset) : offset + 4
            If v < #WORD_ESCAPE : issue = "Invalid extended value." : Break : EndIf
          EndIf
        EndIf
        If v < 0 Or v > (n >> 1) : issue = "Deviation exceeds sample size." : Break : EndIf
        sample = v + Bool(n & 1) * 0.5
      ElseIf width = 0
        ; Accumulate only enough bytes for the next value. Keep residual
        ; bits across read buffers. The parity comes from the flip count.
        If count >= expectedCount : issue = "Unexpected compact data." : Break : EndIf
        While pending < bits And offset < bytes
          word | (PeekA(*buf + offset) << pending)
          pending + 8 : offset + 1
        Wend
        If pending < bits : Break : EndIf
        v = ((word & mask) << 1) | (n & 1)
        If v > n : issue = "Invalid compact deviation." : Break : EndIf
        word >> bits : pending - bits
        sample = v * 0.5
      ElseIf width = 4
        v = PeekL(*buf + offset)
        If v < 0 Or v > n Or (v & 1) <> (n & 1)
          issue = "Invalid deviation in the data file."
          Break
        EndIf
        sample = v * 0.5
      Else
        sample = PeekU(*buf + offset)
      EndIf
      bins(MinIntValue(Int(sample), 65535)) + 1
      count + 1
      delta = sample - mean
      mean + delta / count
      m2 + delta * (sample - mean)
      If sample > largest : largest = sample : EndIf
      If width > 0 : offset + width : EndIf
    Wend
  Wend
  If width <= 0 And issue = "" And (count <> expectedCount Or word <> 0)
    issue = "Invalid compact data or padding."
  EndIf
  If *buf : FreeMemory(*buf) : EndIf
  CloseFile(file)
  If issue <> "" : ProcedureReturn issue : EndIf

  ; Publish only after the entire file was validated, while idle.
  CopyMemory(@bins(), @plotFrequency(), 65536 * SizeOf(Quad))
  plotHalfStep = Bool(n & 1) * 0.5
  deviationStatsCount = count
  deviationStatsMean = mean
  deviationStatsM2 = m2
  deviationStatsMaxValue = largest
  loadedDataFilePath = filePath
  loadedDataIsActive = 1
  ProcedureReturn ""
EndProcedure

Procedure LoadDeviationDataFile(filePath.s)
  If simulationIsRunning Or filePath = "" : ProcedureReturn : EndIf
  Protected issue.s = ReadDeviationFile(filePath)
  If issue <> ""
    MessageRequester("Load data", issue, #PB_MessageRequester_Error)
    ProcedureReturn
  EndIf
  LogLine("Loaded data file for plot: " + GetFilePart(filePath) + " (" + CountText(deviationStatsCount) + " points)")
  UpdateDistributionPlot()
EndProcedure

; =============================================================================
Procedure LoadEmbeddedDeviationData()
  Protected i.i
  Protected v.i
  Protected count.q
  Protected mean.d, m2.d
  Protected delta.d
  Protected maxValue.i
  Protected *p

  If simulationIsRunning
    ProcedureReturn
  EndIf

  ; Reset stats and mark plot source.
  ResetDeviationStats()
  loadedDataIsActive = 1
  loadedDataFilePath = "(embedded)"

  *p = ?EmbeddedDeviationData
  For i = 0 To #EMBEDDED_PLOT_WORDS - 1
    v = PeekW(*p) & $FFFF
    *p + 2

    count + 1
    delta = v - mean
    mean + delta / count
    m2 + delta * (v - mean)

    plotFrequency(v) + 1
    If v > maxValue
      maxValue = v
    EndIf
  Next

  deviationStatsCount = count
  deviationStatsMean = mean
  deviationStatsM2 = m2
  deviationStatsMaxValue = maxValue

  UpdateDistributionPlot()
EndProcedure

Procedure CopyLogToClipboard()
  Protected OUT.s = GetGadgetText(#G_Log)
  If OUT <> ""
    SetClipboardText(OUT)
    LogLine("Log copied to clipboard.")
  EndIf
EndProcedure

; Copy selected editor text, or the whole editor when no selection exists.
; Native edit-control messages keep clipboard behavior correct for RichEdit.
Procedure CopyEditorSelectionOrAll(editorGadget.i)
  If IsGadget(editorGadget) = 0
    ProcedureReturn
  EndIf

  ; Ensure the RichEdit has focus; WM_COPY can fail if another control owns focus.
  SetActiveGadget(editorGadget)
  Protected selA.l, selB.l
  Protected oldA.l, oldB.l

  SendMessage_(GadgetID(editorGadget), #MSG_EM_GETSEL, @selA, @selB)
  If selB > selA
    ; Copy selected text.
    SendMessage_(GadgetID(editorGadget), #MSG_WM_COPY, 0, 0)
  Else
    ; No selection -> copy all (temporarily select everything).
    oldA = selA : oldB = selB
    SendMessage_(GadgetID(editorGadget), #EM_SETSEL, 0, -1)
    SendMessage_(GadgetID(editorGadget), #MSG_WM_COPY, 0, 0)
    SendMessage_(GadgetID(editorGadget), #EM_SETSEL, oldA, oldB)
  EndIf
EndProcedure

Procedure CopyLogSelectionOrAll()
  CopyEditorSelectionOrAll(#G_Log)
EndProcedure

Procedure ClearLogUI()
  SetGadgetText(#G_Log, "")
EndProcedure

Procedure.i AppendLogExportsEnabled()
  If IsGadget(#G_AppendFiles)
    gAppendLogExports = Bool(GetGadgetState(#G_AppendFiles))
  EndIf

  ProcedureReturn Bool(gAppendLogExports)
EndProcedure

Procedure SetAppendLogExports(enabled.i, sourceGadget.i = -1)
  gAppendLogExports = Bool(enabled)
  If sourceGadget <> #G_AppendFiles And IsGadget(#G_AppendFiles)
    SetGadgetState(#G_AppendFiles, gAppendLogExports)
  EndIf
  SaveViewPreference()
EndProcedure

Procedure.i AppendAnalysisExportsEnabled()
  ProcedureReturn Bool(gAppendAnalysisExports)
EndProcedure

Procedure SetAppendAnalysisExports(enabled.i)
  gAppendAnalysisExports = Bool(enabled)
  SaveViewPreference()
EndProcedure

Procedure.s DefaultTextExportPath(name.s)
  Protected dir.s = GetUserDirectory(#PB_Directory_Documents)
  If dir = ""
    dir = GetCurrentDirectory()
  EndIf

  ProcedureReturn dir + name + "_" + #ProgramVersion$ + ".txt"
EndProcedure

Procedure.s TextExportHeader(action.s)
  Protected stamp.s = FormatDate("%yyyy-%mm-%dd %hh:%ii:%ss", Date())
  Protected line.s = "============================================================"

  ProcedureReturn line + #CRLF$ +
                  action + " " + stamp + "  |  Version " + #AppVersion$ + #CRLF$ +
                  line + #CRLF$ + #CRLF$
EndProcedure

Procedure.s TextExportAppendSeparator()
  ProcedureReturn #CRLF$ + #CRLF$ + TextExportHeader("Appended")
EndProcedure

Procedure.i WriteTextExportFile(filePath.s, text.s, appendMode.i)
  Protected file.i
  Protected existingSize.q

  If filePath = "" Or text = ""
    ProcedureReturn #False
  EndIf

  If appendMode And FileSize(filePath) >= 0
    file = OpenFile(#PB_Any, filePath)
    If file
      existingSize = Lof(file)
      FileSeek(file, existingSize)
      If existingSize > 0
        WriteString(file, TextExportAppendSeparator(), #PB_UTF8)
      EndIf
    EndIf
  Else
    file = CreateFile(#PB_Any, filePath)
  EndIf

  If file = 0
    ProcedureReturn #False
  EndIf

  If appendMode = 0 Or existingSize = 0
    WriteString(file, TextExportHeader("Saved"), #PB_UTF8)
  EndIf
  WriteString(file, text, #PB_UTF8)
  If Right(text, 2) <> #CRLF$ And Right(text, 1) <> #LF$
    WriteString(file, #CRLF$, #PB_UTF8)
  EndIf
  CloseFile(file)
  ProcedureReturn #True
EndProcedure

Procedure.s ReadTextExportFile(filePath.s)
  Protected file.i
  Protected text.s
  Protected line.s
  Protected firstLine.i = #True

  file = ReadFile(#PB_Any, filePath)
  If file = 0
    ProcedureReturn ""
  EndIf

  While Eof(file) = 0
    line = ReadString(file, #PB_UTF8)
    If firstLine = #False
      text + #CRLF$
    EndIf
    text + line
    firstLine = #False
  Wend

  CloseFile(file)
  ProcedureReturn text
EndProcedure

Procedure SaveLogToFile()
  Protected logText.s = GetGadgetText(#G_Log)
  Protected appendMode.i = AppendLogExportsEnabled()
  Protected filePath.s

  If logText = ""
    MessageRequester("Save log", "The log is empty.", #PB_MessageRequester_Info)
    ProcedureReturn
  EndIf

  filePath = SaveFileRequester("Save log", DefaultTextExportPath("Coinflip_Log"), "Text (*.txt)|*.txt|Log (*.log)|*.log|All (*.*)|*.*", 0)
  If filePath = ""
    ProcedureReturn
  EndIf

  If WriteTextExportFile(filePath, logText, appendMode)
    If appendMode
      LogLine("Log appended to " + GetFilePart(filePath) + ".")
    Else
      LogLine("Log saved to " + GetFilePart(filePath) + ".")
    EndIf
  Else
    MessageRequester("Save log", "Could not write the log file.", #PB_MessageRequester_Error)
  EndIf
EndProcedure

Procedure LoadLogFromFile()
  Protected filePath.s
  Protected text.s

  filePath = OpenFileRequester("Load log", DefaultTextExportPath("Coinflip_Log"), "Text (*.txt)|*.txt|Log (*.log)|*.log|All (*.*)|*.*", 0)
  If filePath = ""
    ProcedureReturn
  EndIf

  text = ReadTextExportFile(filePath)
  If text = "" And FileSize(filePath) > 0
    MessageRequester("Load log", "Could not read the selected log file.", #PB_MessageRequester_Error)
    ProcedureReturn
  EndIf

  SetGadgetText(#G_Log, text)
  LogLine("Log loaded from " + GetFilePart(filePath) + ".")
EndProcedure

Procedure SaveAnalysisToFile(body.s)
  Protected appendMode.i = AppendAnalysisExportsEnabled()
  Protected filePath.s

  If body = ""
    MessageRequester("Save analysis", "The analysis is empty.", #PB_MessageRequester_Info)
    ProcedureReturn
  EndIf

  filePath = SaveFileRequester("Save analysis", DefaultTextExportPath("Coinflip_Analysis"), "Text (*.txt)|*.txt|All (*.*)|*.*", 0)
  If filePath = ""
    ProcedureReturn
  EndIf

  If WriteTextExportFile(filePath, body, appendMode)
    If appendMode
      MessageRequester("Save analysis", "Analysis appended to " + GetFilePart(filePath) + ".", #PB_MessageRequester_Info)
    Else
      MessageRequester("Save analysis", "Analysis saved to " + GetFilePart(filePath) + ".", #PB_MessageRequester_Info)
    EndIf
  Else
    MessageRequester("Save analysis", "Could not write the analysis file.", #PB_MessageRequester_Error)
  EndIf
EndProcedure

; Fair-coin reference for the finished run. This runs after the worker timer
; stops, whether the graph was enabled or disabled. See the manual for the
; model, the distinction between heads and same-side outcomes, and sources.
Structure FairResult
  mean.d
  sd.d
  expectedMax.d
  low.i
  high.i
  peakOne.d
  peakRun.d
  atMostPeak.d
  thresholdOne.d
  thresholdRun.d
EndStructure

; With one-sample chance p, the chance of one or more hits in m samples is
; 1 - (1-p)^m. For very rare events, even 1-p can round to exactly 1.
; Use short series for -log(1-p) and 1-exp(-x) close to zero.
Procedure.d AnyHit(p.d, m.q)
  Protected x.d
  If m < 1 Or p = 0 : ProcedureReturn 0.0 : EndIf
  If p < 0 : ProcedureReturn -1.0 : EndIf
  If p >= 1 : ProcedureReturn 1.0 : EndIf
  If m = 1 : ProcedureReturn p : EndIf
  If p < 0.0001
    x = m * p * (1.0 + p * (0.5 + p * (1.0 / 3.0 + 0.25 * p)))
  Else
    x = -Log(1.0 - p) * m
  EndIf
  If x < 0.0001 : ProcedureReturn x * (1.0 - x * (0.5 - x * (1.0 / 6.0 - x / 24.0))) : EndIf
  If x > 40.0 : ProcedureReturn 1.0 : EndIf
  ProcedureReturn 1.0 - Exp(-x)
EndProcedure

; D = |heads - n/2|. Index i is floor(D). For an odd number of flips the
; actual distance is i + 1/2. Integer thresholds use the same index for
; either parity. -1 denotes a possible tail below our reporting precision.
Procedure.d TailAt(Array tails.d(1), index.i, last.i, limit.i)
  If index <= 0 : ProcedureReturn 1.0 : EndIf
  If index > limit : ProcedureReturn 0.0 : EndIf
  If index > last : ProcedureReturn -1.0 : EndIf
  ProcedureReturn tails(index)
EndProcedure

Procedure.i FairCoinReference(n.q, samples.q, peak.i, threshold.i, *result.FairResult)
  Protected limit.i, middle.i, last.i, i.i, capacity.i
  Protected half.d, weight.d = 1.0, mass.d, moment.d, distance.d, chance.d
  If n < 1 Or n > #MAX_FLIPS Or samples < 1 Or *result = 0 : ProcedureReturn #False : EndIf
  limit = n >> 1
  middle = n - limit
  If n & 1 : half = 0.5 : EndIf
  ; Even for the largest supported n this scratch array is under 7 MiB.
  ; Walk outwards from the mode using P(k+1)/P(k) = (n-k)/(k+1).
  ; Both tails have equal weight. Only an even central count is unpaired.
  capacity = MinIntValue(limit, Int(18.0 * Sqr(n)) + 2)
  Dim tails.d(capacity + 1)
  tails(0) = 1.0
  For i = 1 To capacity
    weight = weight * (limit - i + 1) / (middle + i)
    If i = 1 And half = 0.0 : weight * 2.0 : EndIf
    tails(i) = weight
    last = i
    If weight < 1.0e-280 : Break : EndIf
  Next
  ; Add the smallest terms first. Never recover a tiny tail by subtracting
  ; two probabilities near 1. The omitted mass is below 1e-268.
  For i = last To 0 Step -1
    distance = i + half
    moment + distance * tails(i)
    mass + tails(i)
    tails(i) = mass
  Next
  For i = 0 To last
    tails(i) / mass
  Next
  *result\mean = moment / mass
  ; D^2 is also the squared distance of heads from its mean.
  *result\sd = Sqr(Abs(0.25 * n - *result\mean * *result\mean))
  *result\peakOne = TailAt(tails(), peak, last, limit)
  *result\peakRun = AnyHit(*result\peakOne, samples)
  *result\atMostPeak = 1.0 - AnyHit(TailAt(tails(), peak + 1, last, limit), samples)
  If *result\atMostPeak > 1.0 : *result\atMostPeak = 1.0 : EndIf
  *result\thresholdOne = TailAt(tails(), threshold, last, limit)
  *result\thresholdRun = AnyHit(*result\thresholdOne, samples)
  ; Summing P(max >= i + half) gives the expected maximum. Quantiles use
  ; P(max <= i + half) = 1 - P(max >= i + 1 + half), including ties.
  *result\expectedMax = half
  *result\low = 0 : *result\high = 0
  For i = 1 To last
    chance = AnyHit(tails(i), samples)
    *result\expectedMax + chance
    If chance > 0.95 : *result\low = i : EndIf
    If chance > 0.05 : *result\high = i : EndIf
    If chance < 1.0e-22 : Break : EndIf
  Next
  ProcedureReturn #True
EndProcedure

; Give long odds three significant digits without suggesting spurious
; precision or converting an out-of-range reciprocal to a signed integer.
Procedure.s ChanceText(p.d)
  Protected odds.d, power.i, result.s, digits.s, groupPos.i
  If p < 0 : ProcedureReturn "below 1 in 10^70" : EndIf
  If p = 0 : ProcedureReturn "impossible" : EndIf
  If p >= 0.995 : ProcedureReturn "over 99%" : EndIf
  If p >= 0.01 : ProcedureReturn FormatNumber(100.0 * p, 0, ".", ",") + "%" : EndIf
  odds = 1.0 / p
  While odds >= 999.5
    odds / 10.0 : power + 1
  Wend
  result = Str(Int(odds + 0.5))
  If power <= 18
    ; Say "832 billion" when that keeps all three digits. Otherwise group
    ; the full rounded number as text, even if it exceeds a signed quad.
    digits = result + RSet("", power, "0")
    Protected zeros.i = ((Len(digits) - 1) / 3) * 3
    If zeros > 0 And Right(digits, zeros) = RSet("", zeros, "0")
      result = FormatNamedNumber(ValD(digits))
    Else
      groupPos = Len(digits) - 3
      While groupPos > 0
        digits = Left(digits, groupPos) + "," + Mid(digits, groupPos + 1)
        groupPos - 3
      Wend
      result = digits
    EndIf
  Else
    result + " x 10^" + Str(power)
  EndIf
  ProcedureReturn "about 1 in " + result
EndProcedure

Procedure.s MeanWaitText(p.d, rate.d)
  Protected seconds.d, unit.s = " seconds"
  If p < 0.0 : ProcedureReturn "beyond the range shown" : EndIf
  If p = 0.0 : ProcedureReturn "never" : EndIf
  If rate <= 0.0 : ProcedureReturn "unknown" : EndIf
  seconds = (1.0 / p) / rate
  If seconds < 1.0 : ProcedureReturn "under one second" : EndIf
  If seconds >= 31557600.0
    seconds / 31557600.0 : unit = " years"
  ElseIf seconds >= 86400.0
    seconds / 86400.0 : unit = " days"
  ElseIf seconds >= 3600.0
    seconds / 3600.0 : unit = " hours"
  ElseIf seconds >= 60.0
    seconds / 60.0 : unit = " minutes"
  EndIf
  If seconds >= 1.0e15 : ProcedureReturn "over 1,000 trillion years" : EndIf
  If seconds < 1.5 : unit = Left(unit, Len(unit) - 1) : EndIf
  ProcedureReturn "about " + CountText(Int(seconds + 0.5)) + unit
EndProcedure

Procedure LogFairComparison(n.q, samples.q, maximum.d, threshold.i, elapsed.d, stopped.i)
  Protected ref.FairResult, percentile.s, peak.i = Int(maximum)
  If Not FairCoinReference(n, samples, peak, threshold, @ref) : ProcedureReturn : EndIf
  If stopped
    LogLine("Stopped early | comparing fixed runs of the completed size.")
  EndIf
  If configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod = 2
    LogLine("CLT is an approximation. The chances below assume exact fair flips.")
  EndIf
  LogLine("Fair coin | " + CountText(samples) + " samples | mean distance " + CountText(Int(ref\mean + 0.5)) + " heads | SD " + FormatSD(ref\sd))
  LogLine("Expected maximum " + CountText(Int(ref\expectedMax + 0.5)) + " heads | middle 90% of runs " + CountText(ref\low) + " to " + CountText(ref\high))
  LogLine("Chance of " + CountText(peak) + " or more | one sample " + ChanceText(ref\peakOne) + " | whole run " + ChanceText(ref\peakRun))
  If ref\atMostPeak < 0.005
    percentile = "under 1%"
  ElseIf ref\atMostPeak >= 0.995
    percentile = "over 99%"
  Else
    percentile = FormatNumber(100.0 * ref\atMostPeak, 0, ".", ",") + "%"
  EndIf
  LogLine("Maximum percentile | " + percentile + " of runs would finish at or below this maximum.")
  LogLine("Threshold " + CountText(threshold) + " or more | one sample " + ChanceText(ref\thresholdOne) + " | whole run " + ChanceText(ref\thresholdRun))
  Protected bound.i = SamplerHeadBound(n, configuredSamplerMode, configuredBinomialMethod, configuredBinomialCltK)
  If threshold > bound
    LogLine("Fair-coin average wait | model only, threshold unreachable by this sampler")
  Else
    LogLine("Fair-coin average wait at this sample rate | " + MeanWaitText(ref\thresholdOne, samples * 1000.0 / elapsed))
  EndIf
EndProcedure

; These constants depend only on the two-sided model and its fixed 5% and
; 95% endpoints. Compute them once, before the first plan or log analysis.
Global maxLogFourPi.d = Log(4.0 * #PI_D)
Global maxLogTail05.d = Log(-Log(0.05))
Global maxLogTail95.d = Log(-Log(0.95))

; Share the same estimate between the live plan and the log reader. Only the
; sample count changes the logarithms for a valid plan. Reuse log(2 * samples).
Procedure EstimateMaximum(samples.q, flips.q, *center.Double, *low.Double, *high.Double)
  Protected logTrials.d, scale.d, location.d, root.d

  *center\d = 0.0
  *low\d = 0.0
  *high\d = 0.0
  If samples <= 1 Or flips <= #SMALL_BINOMIAL : ProcedureReturn : EndIf

  logTrials = Log(2.0 * samples)
  root = Sqr(2.0 * logTrials)
  location = root - (Log(logTrials) + maxLogFourPi) / (2.0 * root)
  scale = 1.0 / root
  *center\d = location + 0.5772156649015329 * scale  ; Euler's constant
  *low\d = location - maxLogTail05 * scale
  *high\d = location - maxLogTail95 * scale
EndProcedure

; With an odd number of flips every distance is an integer plus one half.
; Restore that known half-step when reading logs with whole-head counts.
Procedure.d SigmaFromWholeHeads(result.s, flips.q)
  Protected heads.q, suffix.i
  suffix = FindString(result, " heads |")
  If flips <= 0 Or suffix <= 5 Or Left(result, 4) <> "max " : ProcedureReturn -1.0 : EndIf
  heads = ParseIntQFromString(Mid(result, 5, suffix - 5), -1)
  If heads < 0 Or heads > flips / 2 : ProcedureReturn -1.0 : EndIf
  Protected parity.i = flips & 1
  ProcedureReturn (heads + 0.5 * parity) / Sqr(flips * 0.25)
EndProcedure

; One entry per recorded configuration. For fixed runs match samples, for
; duration runs match the clock setting. A stop date has no logged duration.
Procedure.s AnalysisKey(*r.LogAnalysisRun)
  Protected plan.s = *r\plan
  If *r\duration <> "" : plan = *r\duration : EndIf
  ProcedureReturn *r\version + #TAB$ + *r\system + #TAB$ + *r\cpu + #TAB$ + *r\mode + #TAB$ +
                  plan + #TAB$ + *r\work + #TAB$ + *r\output
EndProcedure

Procedure.s AnalysisDifference(onSpeed.d, offSpeed.d)
  If offSpeed <= 0 : ProcedureReturn "n/a" : EndIf
  Protected delta.d = 100.0 * (onSpeed / offSpeed - 1.0)
  If delta < 0 : ProcedureReturn WholePercent(-delta) + " lower" : EndIf
  If delta > 0 : ProcedureReturn WholePercent(delta) + " higher" : EndIf
  ProcedureReturn "equal"
EndProcedure

Procedure.s BuildLogAnalysisSummary(logText.s)
  Protected r.LogAnalysisRun, last.LogAnalysisRun, *g.LogAnalysisGroup
  Protected NewMap groups.i(), NewList entries.LogAnalysisGroup()
  Protected lines.i = CountString(logText, #LF$) + 1, i.i, start.i = 1, finish.i
  Protected payload.s, status.s, key.s, name.s, heading.s, report.s, details.s, graph.s
  Protected active.i, runs.i, skipped.i, binomial.i, pairs.i, count.i, elapsedAt.i
  Protected z.d, latestZ.d, onSpeed.d, offSpeed.d, testK.q, cutoff.q, eligible.i
  Protected hasClt.i

  ; A final empty line flushes the last run through the same checks as the rest.
  For i = 1 To lines + 1
    finish = FindString(logText, #LF$, start)
    If Not finish : finish = Len(logText) + 1 : EndIf
    payload = ExtractLogPayload(Mid(logText, start, finish - start))
    start = finish + 1
    If i > lines Or Left(payload, 9) = "---- Run "
      If active
        z = ParseResultSigmaFromText(r\result)
        If r\wholeHeads And r\flips > 0 : z = SigmaFromWholeHeads(r\result, r\flips) : EndIf
        If r\complete And r\mode <> "" And z >= 0 And r\speed >= 0
          runs + 1
          If Left(r\mode, 8) = "BINOMIAL" : binomial + 1 : EndIf
          key = AnalysisKey(@r)
          name = AnalysisMethod(r\mode)
          If FindString(name, "CLT") : hasClt = #True : EndIf
          If Not FindMapElement(groups(), key)
            AddElement(entries())
            groups(key) = @entries()
            entries()\label = name
            entries()\worstSpeed = r\speed
            heading = r\plan
            If r\duration <> "" : heading = r\duration : EndIf
            If heading <> "" : entries()\label + #LF$ + "  " + heading : EndIf
            If r\output <> "" And r\output <> "off" : entries()\label + " | file on" : EndIf
          EndIf
          *g = groups()
          *g\count + 1
          *g\sumSpeed + r\speed
          If r\speed > *g\bestSpeed : *g\bestSpeed = r\speed : EndIf
          If r\speed < *g\worstSpeed : *g\worstSpeed = r\speed : EndIf

          ; Missing settings and date-based runs cannot establish a match.
          eligible = Bool(r\samples > 0 And r\flips > 0 And FindString(r\plan, "threads ") And
                          r\cpu <> "" And r\output <> "" And Left(r\duration, 7) <> "Stop at")
          If eligible And r\graphState = "on"
            *g\graphOnCount + 1 : *g\graphOnSpeedSum + r\speed
          ElseIf eligible And r\graphState = "off"
            *g\graphOffCount + 1 : *g\graphOffSpeedSum + r\speed
          EndIf
          CopyStructure(@r, @last, LogAnalysisRun)
          latestZ = z
          ; Keep recent runs in log order, independent of which ran fastest.
          If count = 12
            details = Mid(details, FindString(details, #LF$) + 1)
          Else
            count + 1
          EndIf
          graph = r\graphState
          If graph = "" : graph = "?" : EndIf
          details + Str(runs) + "  " + name + " | graph " + graph + " | " +
                     FormatCfMs(r\speed) + " | " + FormatSD(z) + sigmaUnit + #LF$
        Else
          skipped + 1
        EndIf
      EndIf
      ClearStructure(@r, LogAnalysisRun)
      r\version = payload
      r\speed = -1
      active = #True
    ElseIf active
      If LogPayloadHasLabel(payload, "Plan:") Or LogPayloadHasLabel(payload, "Completed:")
        r\plan = Trim(Mid(payload, FindString(payload, ":") + 1))
        r\samples = ParseIntQFromString(StringField(r\plan, 1, " "), 0)
        r\flips = ParseIntQFromString(StringField(Trim(StringField(r\plan, 2, "|")), 1, " "), 0)
      ElseIf LogPayloadHasLabel(payload, "CPU:")
        r\cpu = LogPayloadValue(payload, "CPU:")
      ElseIf LogPayloadHasLabel(payload, "System:")
        r\system = payload
      ElseIf LogPayloadHasLabel(payload, "Duration:") Or LogPayloadHasLabel(payload, "Stop at:")
        r\duration = payload
      ElseIf LogPayloadHasLabel(payload, "Settings:") And r\duration <> ""
        r\duration + " | " + LogPayloadValue(payload, "Settings:")
      ElseIf LogPayloadHasLabel(payload, "Work:")
        r\work = payload
      ElseIf LogPayloadHasLabel(payload, "Output:") And r\output = ""
        r\output = LogPayloadValue(payload, "Output:")
      ElseIf LogPayloadHasLabel(payload, "Mode:")
        r\mode = LogPayloadValue(payload, "Mode:")
      ElseIf LogPayloadHasLabel(payload, "Graph:")
        Select LCase(LogPayloadValue(payload, "Graph:"))
          Case "yes", "selected", "on" : r\graphState = "on"
          Case "no", "not selected", "off" : r\graphState = "off"
        EndSelect
      ElseIf LogPayloadHasLabel(payload, "Stats:")
        r\wholeHeads = Bool(FindString(payload, "1 sigma = "))
        If FindString(payload, " | ") : r\comparison = Trim(Mid(payload, FindString(payload, " | ") + 3)) : EndIf
        If Not r\wholeHeads : r\comparison = LogPayloadValue(payload, "Stats:") : EndIf
      ElseIf LogPayloadHasLabel(payload, "Finished:")
        status = LCase(Trim(StringField(LogPayloadValue(payload, "Finished:"), 1, "|")))
        r\complete = Bool(status = "complete")
        elapsedAt = FindString(payload, "elapsed ")
        If elapsedAt : r\elapsed = Mid(payload, elapsedAt + 8) : EndIf
      ElseIf LogPayloadHasLabel(payload, "Result:")
        r\result = LogPayloadValue(payload, "Result:")
      ElseIf LogPayloadHasLabel(payload, "Speed:")
        r\speed = ParseSpeedCfMsFromLine(payload)
      ElseIf LogPayloadHasLabel(payload, "Rate:")
        r\rate = LogPayloadValue(payload, "Rate:")
      ElseIf LogPayloadHasLabel(payload, "Expected maximum ")
        r\comparison = payload
      ElseIf LogPayloadHasLabel(payload, "Chance of ")
        r\chance = payload
      ElseIf LogPayloadHasLabel(payload, "Threshold ")
        r\threshold = payload
      ElseIf LogPayloadHasLabel(payload, "Sampler range:")
        r\reach = LogPayloadValue(payload, "Sampler range:")
      ElseIf LogPayloadHasLabel(payload, "Fair-coin average wait")
        r\waitModel = payload
      ElseIf LogPayloadHasLabel(payload, "Absolute deviation:")
        r\observed = LogPayloadValue(payload, "Absolute deviation:")
      EndIf
    EndIf
  Next

  If Not runs
    ProcedureReturn "No complete runs found in the log." + #LF$ + "Excluded " + Str(skipped) +
                    " stopped, failed, incomplete or test runs."
  EndIf
  report = "CURRENT LOG  |  " + Str(runs) + " complete"
  If skipped : report + "  |  " + Str(skipped) + " excluded (test, stopped, failed or incomplete)" : EndIf
  report + #LF$ + #LF$ + "LATEST COMPLETE RUN" + #LF$ + AnalysisMethod(last\mode)
  If last\graphState <> "" : report + "  |  Graph " + last\graphState : EndIf
  report + #LF$
  If last\plan <> "" : report + last\plan + #LF$ : EndIf
  report + FormatCfMs(last\speed)
  If Left(last\mode, 8) = "BINOMIAL" : report + " equivalent" : EndIf
  If last\rate <> "" : report + " | " + last\rate : EndIf
  If last\elapsed <> "" : report + " | " + last\elapsed : EndIf
  report + #LF$ + "Largest distance from halfway  " + Trim(ReplaceString(StringField(last\result, 1, "|"), "max ", "")) +
            "  (" + FormatSD(latestZ) + sigmaUnit + ")" + #LF$
  If last\observed <> "" : report + "Distances  " + last\observed + #LF$ : EndIf
  If last\reach <> "" : report + last\reach + #LF$ : EndIf
  If FindString(last\mode, "CLT K=")
    testK = Val(Mid(last\mode, FindString(last\mode, "CLT K=") + 6))
    cutoff = ParseIntQFromString(StringField(last\threshold, 2, " "), -1)
    If CltHeadLimit(last\flips, testK) >= 0 : report + CltLimitText(last\flips, testK, cutoff) + #LF$ : EndIf
    report + "The probabilities below assume fair flips. CLT can miss rare events." + #LF$
  EndIf
  If last\comparison <> "" Or last\chance <> "" Or last\threshold <> ""
    report + #LF$ + "FAIR COIN  |  Same number of independent samples" + #LF$
    If last\comparison <> "" : report + last\comparison + #LF$ : EndIf
    If last\chance <> "" : report + last\chance + #LF$ : EndIf
    If last\threshold <> "" : report + last\threshold + #LF$ : EndIf
    If last\waitModel <> "" : report + last\waitModel + #LF$ : EndIf
    report + "A maximum alone cannot establish fairness or rank method accuracy." + #LF$
  EndIf

  report + #LF$ + "SPEED BY SAMPLER AND METHOD  |  cf/ms" + #LF$
  If binomial : report + "Binomial rates count equivalent flips." + #LF$ : EndIf
  If hasClt : report + "CLT is approximate. Each K is listed separately." + #LF$ : EndIf
  ForEach entries()
    *g = @entries()
    report + *g\label + #LF$ + "  "
    If *g\count = 1
      report + "1 run  |  " + FormatCfMs(*g\sumSpeed)
    Else
      report + Str(*g\count) + " runs  |  mean " + FormatCfMs(*g\sumSpeed / *g\count) +
                "  |  range " + FormatNumber(*g\worstSpeed, 0, ".", ",") + " to " + FormatNumber(*g\bestSpeed, 0, ".", ",")
    EndIf
    report + #LF$
    If *g\graphOnCount And *g\graphOffCount
      pairs + 1
      onSpeed = *g\graphOnSpeedSum / *g\graphOnCount
      offSpeed = *g\graphOffSpeedSum / *g\graphOffCount
      report + "  Graph on (" + Str(*g\graphOnCount) + ") " + FormatCfMs(onSpeed) +
               "  |  off (" + Str(*g\graphOffCount) + ") " + FormatCfMs(offSpeed) +
               "  |  on " + AnalysisDifference(onSpeed, offSpeed) + #LF$
    EndIf
  Next
  If pairs
    report + "Graph differences compare observed means. Repeat runs to check variation."
  Else
    report + "For a graph comparison, repeat the same work or duration with graph on and off."
  EndIf
  If runs > 1
    report + #LF$ + #LF$ + "LAST " + Str(count) + " COMPLETE RUNS  |  Speed and maximum distance" + #LF$ + RTrim(details, #LF$)
  EndIf
  ProcedureReturn report
EndProcedure

Procedure ShowLogAnalysis()
  Protected logText.s = GetGadgetText(#G_Log)
  Protected summary.s = BuildLogAnalysisSummary(logText)
  ShowTextDialog("Log analysis", summary, #ANALYSISDLG_W, #ANALYSISDLG_H)
EndProcedure

; =============================================================================
; Small helpers (GUI layout)
; =============================================================================
; =============================================================================
; Text dialog layout helper (documents/About/analysis)
; =============================================================================
Procedure ApplyTextDialogLayout(win.i, editorGadget.i, closeButton.i, copyButton.i = -1, saveButton.i = -1, appendButton.i = -1)
  Protected winW.i = WindowWidth(win)
  Protected winH.i = WindowHeight(win)

  Protected clientX.i = #TEXTDLG_MARGIN
  Protected clientY.i = #TEXTDLG_MARGIN
  Protected clientW.i = winW - (#TEXTDLG_MARGIN * 2)

  ; Button anchored bottom-right
  Protected btnW.i = #TEXTDLG_BTN_W
  Protected btnH.i = #TEXTDLG_BTN_H
  Protected btnX.i = winW - #TEXTDLG_MARGIN - btnW
  Protected btnY.i = winH - #TEXTDLG_MARGIN - btnH
  Protected copyW.i = #TEXTDLG_COPY_W
  Protected copyX.i
  Protected saveW.i = #TEXTDLG_SAVE_W
  Protected saveX.i
  Protected appendW.i = #TEXTDLG_APPEND_W
  Protected appendX.i

  ; Editor takes the remaining space above the button row
  Protected editorX.i = clientX
  Protected editorY.i = clientY
  Protected editorW.i = clientW
  Protected editorH.i = btnY - #TEXTDLG_MARGIN - editorY

  ResizeGadget(editorGadget, editorX, editorY, editorW, editorH)
  If copyButton >= 0 And IsGadget(copyButton)
    copyX = btnX - #TEXTDLG_MARGIN - copyW
    ResizeGadget(copyButton, copyX, btnY, copyW, btnH)
    If saveButton >= 0 And IsGadget(saveButton)
      saveX = copyX - #TEXTDLG_MARGIN - saveW
      ResizeGadget(saveButton, saveX, btnY, saveW, btnH)
      If appendButton >= 0 And IsGadget(appendButton)
        appendX = saveX - #TEXTDLG_MARGIN - appendW
        ResizeGadget(appendButton, appendX, btnY, appendW, btnH)
      EndIf
    EndIf
  ElseIf saveButton >= 0 And IsGadget(saveButton)
    saveX = btnX - #TEXTDLG_MARGIN - saveW
    ResizeGadget(saveButton, saveX, btnY, saveW, btnH)
    If appendButton >= 0 And IsGadget(appendButton)
      appendX = saveX - #TEXTDLG_MARGIN - appendW
      ResizeGadget(appendButton, appendX, btnY, appendW, btnH)
    EndIf
  EndIf
  ResizeGadget(closeButton, btnX, btnY, btnW, btnH)
EndProcedure

; Both reports are modeless. The main event loop keeps processing timers,
; Stop, worker completion, resizing and quit while a report is open.
Structure TextViewer
  win.i
  editor.i
  close.i
  copy.i
  save.i
  append.i
  font.i
  body.s
EndStructure
Global viewer.TextViewer

Procedure CloseTextViewer()
  If Not viewer\win : ProcedureReturn : EndIf
  If gAnalysisOldProc
    SetWindowLongPtr_(GadgetID(viewer\editor), #GWL_WNDPROC, gAnalysisOldProc)
    gAnalysisOldProc = 0
  EndIf
  gAnalysisWindow = 0
  CloseWindow(viewer\win)
  If viewer\font : FreeFont(viewer\font) : EndIf
  ClearStructure(@viewer, TextViewer)
EndProcedure

Procedure LayoutTextViewer()
  ApplyTextDialogLayout(viewer\win, viewer\editor, viewer\close, viewer\copy, viewer\save, viewer\append)
EndProcedure

Procedure ShowTextDialog(title.s, body.s, requestedW.i = #TEXTDLG_W, requestedH.i = #TEXTDLG_H)
  Protected win.i, ed.i, analysis.i = Bool(title = "Log analysis")
  If viewer\win And GetWindowTitle(viewer\win) <> title : CloseTextViewer() : EndIf
  If Not viewer\win
    win = OpenWindow(#PB_Any, 0, 0, requestedW, requestedH, title,
                     #PB_Window_SystemMenu | #PB_Window_WindowCentered | #PB_Window_SizeGadget |
                     #PB_Window_Tool | #PB_Window_Invisible, WindowID(#WinMain))
    If Not win : ProcedureReturn : EndIf
    viewer\win = win
    EnableStableChildRedrawHwnd(WindowID(win))
    SetWindowLongPtr_(WindowID(win), #GWL_EXSTYLE, GetWindowLongPtr_(WindowID(win), #GWL_EXSTYLE) | #WS_EX_COMPOSITED)
    WindowBounds(win, 400, 200, #PB_Ignore, #PB_Ignore)
    ed = EditorGadget(#PB_Any, 0, 0, 1, 1, #PB_Editor_ReadOnly | #PB_Editor_WordWrap)
    viewer\editor = ed
    viewer\close = ButtonGadget(#PB_Any, 0, 0, 1, 1, "Close")
    viewer\copy = -1 : viewer\save = -1 : viewer\append = -1
    viewer\font = LoadFont(#PB_Any, "Segoe UI", 10)
    If viewer\font : SetGadgetFont(ed, FontID(viewer\font)) : EndIf
    SendMessage_(GadgetID(ed), #EM_SETMARGINS, #EC_LEFTMARGIN | #EC_RIGHTMARGIN, 8 | (8 << 16))
    If analysis
      viewer\append = CheckBoxGadget(#PB_Any, 0, 0, 1, 1, "Append")
      SetGadgetState(viewer\append, gAppendAnalysisExports)
      GadgetToolTip(viewer\append, "Add this report to the end of the file.")
      viewer\save = ButtonGadget(#PB_Any, 0, 0, 1, 1, "Save")
      viewer\copy = ButtonGadget(#PB_Any, 0, 0, 1, 1, "Copy")
      gAnalysisWindow = win
      gAnalysisOldProc = SetWindowLongPtr_(GadgetID(ed), #GWL_WNDPROC, @AnalysisWndProc())
    EndIf
    LayoutTextViewer()
  EndIf

  ; Replace the report in one edit. Copy and Save use this same snapshot.
  viewer\body = body
  ed = GadgetID(viewer\editor)
  SendMessage_(ed, #MSG_WM_SETREDRAW, 0, 0)
  SetGadgetText(viewer\editor, ReplaceString(ReplaceString(body, #CR$, ""), #LF$, #CRLF$))
  SendMessage_(ed, #EM_SETSEL, 0, 0)
  SendMessage_(ed, #EM_SCROLLCARET, 0, 0)
  SendMessage_(ed, #MSG_WM_SETREDRAW, 1, 0)
  InvalidateRect_(ed, 0, #False)
  HideWindow(viewer\win, #False)
  SetActiveWindow(viewer\win)
EndProcedure

Procedure.i HandleViewerEvent(event.i)
  If Not viewer\win Or EventWindow() <> viewer\win : ProcedureReturn #False : EndIf
  Select event
    Case #PB_Event_CloseWindow
      CloseTextViewer()
    Case #PB_Event_SizeWindow
      LayoutTextViewer()
    Case #PB_Event_Menu
      If EventMenu() = #Menu_AnalysisCopy And gAnalysisWindow : CopyEditorSelectionOrAll(viewer\editor) : EndIf
    Case #PB_Event_Gadget
      Select EventGadget()
        Case viewer\close
          CloseTextViewer()
        Case viewer\append
          SetAppendAnalysisExports(GetGadgetState(viewer\append))
        Case viewer\save
          SaveAnalysisToFile(viewer\body)
        Case viewer\copy
          SetClipboardText(viewer\body)
      EndSelect
  EndSelect
  ProcedureReturn #True
EndProcedure

; =============================================================
; Returns the default output file path used when "Save sample data"
; is enabled and the Output Path field is empty.
;
Procedure.s InstalledTextFilePath(fileName.s)
  Protected path.s = GetPathPart(ProgramFilename()) + fileName

  If FileSize(path) >= 0
    ProcedureReturn path
  EndIf

  path = GetCurrentDirectory() + fileName
  If FileSize(path) >= 0
    ProcedureReturn path
  EndIf

  ProcedureReturn ""
EndProcedure

Procedure OpenInstalledTextFile(fileName.s, title.s)
  Protected path.s = InstalledTextFilePath(fileName)

  If path = ""
    MessageRequester(title, fileName + " was not found beside the application.", #PB_MessageRequester_Warning)
    ProcedureReturn
  EndIf

  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    If ShellExecute_(WindowID(#WinMain), "open", path, "", GetPathPart(path), #SW_SHOWNORMAL) <= 32
      MessageRequester(title, "Windows could not open this file." + #LF$ + path, #PB_MessageRequester_Error)
    EndIf
  CompilerElse
    RunProgram(path)
  CompilerEndIf
EndProcedure

Procedure OpenUserManual()
  OpenInstalledTextFile("USER_MANUAL.txt", "User Manual")
EndProcedure

Procedure OpenReadme()
  OpenInstalledTextFile("README.txt", "README")
EndProcedure

Procedure OpenLicense()
  OpenInstalledTextFile("LICENSE.txt", "License")
EndProcedure

Procedure OpenThirdPartyNotices()
  OpenInstalledTextFile("THIRD_PARTY_NOTICES.txt", "Third-Party Notices")
EndProcedure

Procedure ShowAbout()
  Protected aboutText.s

  aboutText = "Coinflip " + #ProgramVersion$ + "  |  John Torset  |  Windows x64" + #LF$ + #LF$ +
              "I started Coinflip after reading the study of 350,757 flips. How often" + #LF$ +
              "would a fair coin land that far from halfway in one sample?" + #LF$ + #LF$ +
              "The study counted 175,421 heads and 178,079 landings on the starting" + #LF$ +
              "side. The counts overlap. Coinflip measures the distance of the heads" + #LF$ +
              "count from halfway, assuming independent fair flips." + #LF$ + #LF$ +
              "Binomial draws a heads count. Bit-Exact counts generated bits." + #LF$ +
              "Use an exact method for rare events. CLT is approximate." + #LF$ + #LF$ +
              "Statistics, .cfcomp, .cf16 and .cfdata keep half steps." + #LF$ +
              "See Help for the manual, original paper and source notes."

  ShowTextDialog("About", aboutText)
EndProcedure

Procedure UpdateViewMenuChecks()
  If IsMenu(0) = 0 : ProcedureReturn : EndIf

  SetMenuItemState(0, #Menu_ViewScale50,  Bool(gViewScalePct = 50))
  SetMenuItemState(0, #Menu_ViewScale75,  Bool(gViewScalePct = 75))
  SetMenuItemState(0, #Menu_ViewScale100, Bool(gViewScalePct = 100))
  SetMenuItemState(0, #Menu_ViewScale125, Bool(gViewScalePct = 125))
  SetMenuItemState(0, #Menu_ViewScale150, Bool(gViewScalePct = 150))
  SetMenuItemState(#MENU_VIEW, #Menu_ViewFit, fitWindow)
EndProcedure

Procedure ApplyViewScale(percent.i)
  gViewScalePct = NormalizeViewScale(percent)
  UpdateViewMenuChecks()

  If IsWindow(#WinMain)
    ApplyLayout()
    UpdateMainWindowTitle()

  EndIf

  SaveViewPreference()
EndProcedure

; Native buttons keep keyboard focus and accessible names. Painting the two
; strips locally allows text and click targets to use the same virtual DPI.
Procedure PaintBarButton(hwnd.i, dc.i, id.i)
  Protected box.RECT, brush.i, pen.i, oldPen.i, oldFont.i, oldBrush.i
  Protected bg.l = uiPaper, fg.l = uiInk, label.s = Space(32)
  Protected x.i, y.i, d.i, lineW.i, hot.i = Bool(chromeHot = id)
  GetClientRect_(hwnd, @box)
  If id >= #G_Minimize
    bg = uiInk : fg = uiPaper
    If hot
      bg = uiHover
      If id = #G_CloseMain : bg = RGB(189,44,53) : EndIf
    EndIf
  ElseIf hot
    bg = uiWash : fg = uiAccent
  EndIf
  brush = CreateSolidBrush_(bg)
  FillRect_(dc, @box, brush)
  DeleteObject_(brush)
  If id < #G_Minimize
    oldFont = SelectObject_(dc, FontID(gFontUi))
    SetTextColor_(dc, fg)
    SetBkMode_(dc, #TRANSPARENT)
    GetWindowText_(hwnd, @label, 33)
    DrawText_(dc, label, -1, @box, #DT_CENTER | #DT_VCENTER | #DT_SINGLELINE)
    SelectObject_(dc, oldFont)
  Else
    x = box\right / 2 : y = box\bottom / 2
    d = MaxIntValue(3, box\bottom / 7)
    lineW = MaxIntValue(1, box\bottom / 23)
    pen = CreatePen_(#PS_SOLID, lineW, fg)
    oldPen = SelectObject_(dc, pen)
    oldBrush = SelectObject_(dc, GetStockObject_(#NULL_BRUSH))
    Select id
      Case #G_Minimize
        MoveToEx_(dc, x - d, y, 0) : LineTo_(dc, x + d, y)
      Case #G_Maximize
        If IsZoomed_(WindowID(#WinMain))
          Rectangle_(dc, x - d / 2, y - d, x + d, y + d / 2)
          SetRect_(@box, x - d, y - d / 2, x + d / 2, y + d)
          brush = CreateSolidBrush_(bg)
          FillRect_(dc, @box, brush)
          DeleteObject_(brush)
          Rectangle_(dc, x - d, y - d / 2, x + d / 2, y + d)
          GetClientRect_(hwnd, @box)
        Else
          Rectangle_(dc, x - d, y - d, x + d, y + d)
        EndIf
      Case #G_CloseMain
        MoveToEx_(dc, x - d, y - d, 0) : LineTo_(dc, x + d, y + d)
        MoveToEx_(dc, x - d, y + d, 0) : LineTo_(dc, x + d, y - d)
    EndSelect
    SelectObject_(dc, oldBrush) : SelectObject_(dc, oldPen)
    DeleteObject_(pen)
  EndIf
  If GetFocus_() = hwnd
    InflateRect_(@box, -3, -3)
    DrawFocusRect_(dc, @box)
  EndIf
EndProcedure

Procedure.i BarWindowProc(hwnd.i, msg.i, wp.i, lp.i)
  Protected old.i = GetProp_(hwnd, #BAR_PROC), id.i = GetProp_(hwnd, #BAR_ID)
  Protected paint.PAINTSTRUCT, dc.i, track.CoinMouse, result.i
  If Not old : ProcedureReturn DefWindowProc_(hwnd, msg, wp, lp) : EndIf
  If msg = #WM_NCDESTROY
    RemoveProp_(hwnd, #BAR_PROC) : RemoveProp_(hwnd, #BAR_ID)
  ElseIf msg = #WM_NCHITTEST And (id = #G_TitleBar Or id = #G_Maximize)
    ; Keep the real button for keyboard focus and accessibility. Route the
    ; pointer to the frame so Windows can offer its native snap menu.
    ProcedureReturn #HTTRANSPARENT
  ElseIf msg = #WM_NCHITTEST And (id = #G_Minimize Or id = #G_CloseMain)
    ; The top edge continues across both buttons.
    If TopResizeHit(WindowID(#WinMain), lp) : ProcedureReturn #HTTRANSPARENT : EndIf
  ElseIf id = #G_TitleBar
    ProcedureReturn CallWindowProc_(old, hwnd, msg, wp, lp)
  Else
    Select msg
      Case #WM_MOUSEMOVE
        If chromeHot <> id
          chromeHot = id
          track\size = SizeOf(CoinMouse) : track\flags = 2 : track\hwnd = hwnd
          TrackMouseEvent_(@track)
          InvalidateRect_(hwnd, 0, #False)
        EndIf
      Case #WM_MOUSELEAVE
        If chromeHot = id : chromeHot = -1 : EndIf
        InvalidateRect_(hwnd, 0, #False)
      Case #WM_ERASEBKGND
        ProcedureReturn 1
      Case #WM_PAINT
        dc = BeginPaint_(hwnd, @paint)
        Protected scratch.ControlBuffer
        If gRedrawBatchDepth = 0 And BeginControlBuffer(hwnd, dc, @scratch)
          PaintBarButton(hwnd, scratch\dc, id)
          EndControlBuffer(dc, @scratch)
        EndIf
        EndPaint_(hwnd, @paint)
        ProcedureReturn 0
      Case #WM_PRINTCLIENT
        If wp : PaintBarButton(hwnd, wp, id) : EndIf
        ProcedureReturn 0
      Case #WM_SETFOCUS, #WM_KILLFOCUS, #BM_SETSTATE, #WM_LBUTTONUP, #WM_KEYUP
        result = CallWindowProc_(old, hwnd, msg, wp, lp)
        InvalidateRect_(hwnd, 0, #False)
        ProcedureReturn result
    EndSelect
  EndIf
  ProcedureReturn CallWindowProc_(old, hwnd, msg, wp, lp)
EndProcedure

Procedure UpdateThemeChecks()
  Protected item.i
  If IsMenu(#MENU_THEME)
    For item = #Menu_ThemeTeal To #Menu_ThemePeach
      SetMenuItemState(#MENU_THEME, item, Bool(item = #Menu_ThemeTeal + gTheme))
    Next
  EndIf
EndProcedure

Procedure ApplyTheme(choice.i)
  If choice = gTheme : ProcedureReturn : EndIf
  SetPalette(choice)
  UpdateThemeChecks()
  ; Paint all cached canvases and child controls together. Leave the current
  ; run, the graph data, scroll position and the user's zoom untouched.
  BeginUiRedrawBatch()
  SetWindowColor(#WinMain, uiBackdrop)
  ApplyLayout()

  EndUiRedrawBatch()
  SaveViewPreference()
EndProcedure

Procedure BuildMenuBar()
  If CreatePopupMenu(#MENU_RUN)
    MenuItem(#Menu_RunStart, "Start")
    MenuItem(#Menu_RunStop, "Stop")
    MenuItem(#Menu_RunReset, "Reset")
    MenuBar()
    MenuItem(#Menu_RunSeed, "Simulation seed...")
  EndIf
  If CreatePopupMenu(#MENU_VIEW)
    MenuItem(#Menu_ViewFit, "Fit to window")
    MenuBar()
    MenuItem(#Menu_ViewScale50, "50%")
    MenuItem(#Menu_ViewScale75, "75%")
    MenuItem(#Menu_ViewScale100, "100%")
    MenuItem(#Menu_ViewScale125, "125%")
    MenuItem(#Menu_ViewScale150, "150%")
    UpdateViewMenuChecks()
  EndIf
  If CreatePopupMenu(#MENU_THEME)
    MenuItem(#Menu_ThemeTeal, "Teal (default)")
    MenuItem(#Menu_ThemeSky, "Sky blue")
    MenuItem(#Menu_ThemeSage, "Sage")
    MenuItem(#Menu_ThemeLavender, "Lavender")
    MenuItem(#Menu_ThemeRose, "Rose")
    MenuItem(#Menu_ThemePeach, "Peach")
    UpdateThemeChecks()
  EndIf
  If CreatePopupMenu(#MENU_HELP)
    MenuItem(#Menu_HelpManual, "User manual...")
    MenuItem(#Menu_HelpPaper, "350,757 flips study (PDF)...")
    MenuItem(#Menu_HelpReadme, "README...")
    MenuBar()
    MenuItem(#Menu_HelpLicense, "License...")
    MenuItem(#Menu_HelpThirdParty, "Third-party notices...")
    MenuItem(#Menu_HelpAbout, "About...")
  EndIf

  CanvasGadget(#G_TitleBar, 0, 0, 1, 1)
  ButtonGadget(#G_MenuRun, 0, 0, 1, 1, "Run")
  ButtonGadget(#G_MenuView, 0, 0, 1, 1, "View")
  ButtonGadget(#G_MenuTheme, 0, 0, 1, 1, "Theme")
  ButtonGadget(#G_MenuHelp, 0, 0, 1, 1, "Help")
  ButtonGadget(#G_Minimize, 0, 0, 1, 1, "Minimize")
  ButtonGadget(#G_Maximize, 0, 0, 1, 1, "Maximize or restore")
  ButtonGadget(#G_CloseMain, 0, 0, 1, 1, "Close")
  Protected id.i, hwnd.i, old.i
  For id = #G_TitleBar To #G_CloseMain
    hwnd = GadgetID(id)
    EnableStableChildRedrawHwnd(hwnd)
    old = GetWindowLongPtr_(hwnd, #GWL_WNDPROC)
    If old And SetProp_(hwnd, #BAR_PROC, old) And SetProp_(hwnd, #BAR_ID, id)
      SetWindowLongPtr_(hwnd, #GWL_WNDPROC, @BarWindowProc())
    EndIf
    If id = #G_Minimize Or id = #G_CloseMain : GadgetToolTip(id, GetGadgetText(id)) : EndIf
  Next
  SetWindowPos_(GadgetID(#G_TitleBar), #HWND_BOTTOM, 0, 0, 0, 0, #SWP_NOMOVE | #SWP_NOSIZE | #SWP_NOACTIVATE)
  AddKeyboardShortcut(#WinMain, #PB_Shortcut_Alt | #PB_Shortcut_R, #Menu_OpenRun)
  AddKeyboardShortcut(#WinMain, #PB_Shortcut_Alt | #PB_Shortcut_V, #Menu_OpenView)
  AddKeyboardShortcut(#WinMain, #PB_Shortcut_Alt | #PB_Shortcut_T, #Menu_OpenTheme)
  AddKeyboardShortcut(#WinMain, #PB_Shortcut_Alt | #PB_Shortcut_H, #Menu_OpenHelp)
  AddKeyboardShortcut(#WinMain, #PB_Shortcut_F10, #Menu_OpenRun)
  chromeReady = #True
EndProcedure

Procedure ShowMenuBelow(button.i, menu.i)
  Protected rect.RECT
  GetWindowRect_(GadgetID(button), @rect)
  ; Track the native popup in screen pixels, including on negative monitors.
  Protected action.i = TrackPopupMenu_(MenuID(menu), #TPM_RETURNCMD | #TPM_LEFTALIGN, rect\left, rect\bottom, 0, WindowID(#WinMain), 0)
  If action : PostEvent(#PB_Event_Menu, #WinMain, action, 0, 0) : EndIf
EndProcedure

Procedure LayoutTitleBar(width.i)
  Protected top.i = UiScaleInt(#TITLE_BAR_H), strip.i = UiScaleInt(#MENU_STRIP_H)
  Protected button.i = MinIntValue(UiScaleInt(44), width / 5), menuW.i = MaxIntValue(1, MinIntValue(UiScaleInt(66), (width - UiScaleInt(4)) / 4))
  Protected id.i, w.i, h.i, cy.i, icon.i, side.i, offset.i, label.s, hint.s
  ResizeGadget(#G_TitleBar, 0, 0, width, top + strip)
  For id = #G_MenuRun To #G_MenuHelp
    ResizeGadget(id, UiScaleInt(4) + (id - #G_MenuRun) * menuW, top, menuW, strip - 1)
  Next
  For id = #G_Minimize To #G_CloseMain
    ResizeGadget(id, width - (#G_CloseMain - id + 1) * button, 0, button, top)
    InvalidateRect_(GadgetID(id), 0, #False)
  Next
  titlePixels = PBToPhys_Y(top)
  If Not CanvasSize(#G_TitleBar, @w, @h) : ProcedureReturn : EndIf
  Protected frame.i = CreateImage(#PB_Any, w, h, 32)
  If Not frame : ProcedureReturn : EndIf
  If StartDrawing(ImageOutput(frame))
    cy = titlePixels
    Box(0, 0, w, cy, uiInk)
    Box(0, cy, w, h - cy, uiPaper)
    Line(0, h - 1, w, 1, uiRule)
    side = cy * 3 / 5 : offset = (cy - side) / 2
    icon = SendMessage_(WindowID(#WinMain), #WM_GETICON, #ICON_BIG, 0)
    If Not icon : icon = GetClassLongPtr_(WindowID(#WinMain), #GCL_HICON) : EndIf
    If icon
      DrawImage(icon, offset, offset, side, side)
    EndIf
    DrawingMode(#PB_2DDrawing_Transparent)
    If gFontHeading : DrawingFont(FontID(gFontHeading)) : EndIf
    label = gBaseTitle
    If TextWidth(label) + cy > w - 3 * PBToPhys_X(button) : label = "Coinflip  " + #ProgramVersion$ : EndIf
    If TextWidth(label) + cy > w - 3 * PBToPhys_X(button) : label = "Coinflip" : EndIf
    If TextWidth(label) + cy > w - 3 * PBToPhys_X(button) : label = "" : EndIf
    DrawText(cy, (cy - TextHeight(label)) / 2, label, uiPaper)
    If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf
    hint = "View " + Str(gViewScalePct) + "%"
    If fitWindow : hint = "Fit to window   /   " + hint : EndIf
    If w - TextWidth(hint) - cy / 2 > PBToPhys_X(UiScaleInt(4) + 4 * menuW)
      DrawText(w - TextWidth(hint) - cy / 2, cy + (h - cy - TextHeight(hint)) / 2, hint, uiMuted)
    EndIf
    StopDrawing()
    PresentBufferedCanvasImage(#G_TitleBar, frame)
  Else
    FreeImage(frame)
  EndIf
EndProcedure

; Right-click context menus.
Procedure BuildPopupMenus()
  ; Popup menu id 1 is reserved for the log right-click menu.
  If CreatePopupMenu(1)
    MenuItem(#Menu_LogCopy, "Copy")
  EndIf
  ; Popup menu id 2 is reserved for the analysis dialog text.
  If CreatePopupMenu(2)
    MenuItem(#Menu_AnalysisCopy, "Copy")
  EndIf
EndProcedure

; A fixed seed is optional. Keep the current value if the dialog is cancelled.
Procedure ChooseRunSeed()
  Protected current.s = "auto", answer.s, value.q
  If simulationIsRunning : ProcedureReturn : EndIf
  If selectedRunSeed >= 0 : current = Str(selectedRunSeed) : EndIf
  answer = InputRequester("Simulation seed",
                          "Enter a nonnegative integer or type auto for a new seed each run." + #LF$ +
                          "Buffered Bit-Exact always uses PureBasic's own random source.",
                          current)
  answer = Trim(answer)
  If answer = "" : ProcedureReturn : EndIf
  If LCase(answer) = "auto"
    selectedRunSeed = -1
    LogLine("Seed setting: automatic")
    ProcedureReturn
  EndIf
  value = ParseIntQFromString(answer, -1)
  If value < 0
    MessageRequester("Simulation seed", "Enter a whole number from 0 to 9223372036854775807.")
    ProcedureReturn
  EndIf
  selectedRunSeed = value
  LogLine("Seed setting: " + Str(selectedRunSeed))
EndProcedure

Procedure ResetToDefaults()
  selectedRunSeed = -1
  ; Restore default settings from constants and clear progress fields.
  BeginUiRedrawBatch()
  advancedPlan = #False
  autoGoal = #True : lastAutoGoal = ""
  SetGadgetState(#G_PlanMode, #PlanTotal)
  SetGadgetText(#G_Duration, "1")
  SetGadgetState(#G_Unit, 1)
  SetGadgetState(#G_StopDay, Date() + 3600)
  SetGadgetState(#G_StopTime, Date() + 3600)
  SetGadgetText(#G_FlipGoal, "")
  RefreshPlanControls()
  SetGadgetText(#G_Instances, Str(#INSTANCES_TO_SIMULATE))
  SetGadgetText(#G_Runs, Str(#SIMULATION_RUNS))
  SetGadgetText(#G_Flips, Str(#FLIPS_NEEDED))
  SetGadgetText(#G_BufferMiB, Str(#BUFFER_SIZE / (1024*1024)))
  SetGadgetText(#G_LocalBatch, Str(#LOCAL_BATCH_SAMPLES))

  SetGadgetState(#G_SamplerMode, #SAMPLER_MODE)

  SyncConfigurationSelectionCache()
  SetGadgetText(#G_BinomK, Str(#BINOMIAL_CLT_K))
  SetGadgetState(#G_ForceKernel, #FORCE_KERNEL)

  bitGraphChoice = #DEFAULT_LIVE_GRAPH
  binomialGraphChoice = #DEFAULT_LIVE_GRAPH
  SetGadgetState(#G_LiveGraph, #DEFAULT_LIVE_GRAPH)
  SetGadgetState(#G_SaveToFile, #SAVE_TO_FILE)
  SetGadgetState(#G_OutputFormat, #OutputCompact)
  SetGadgetText(#G_OutputPath, GetDefaultOutputFilePath())

  SetGadgetState(#G_ThreadPolicy, #THREAD_POLICY_AUTO)

  configuredPlotThreshold = #PLOT_THRESHOLD
  SetGadgetText(#G_PlotThreshold, Str(configuredPlotThreshold))
  lastPlotThresholdText = GetGadgetText(#G_PlotThreshold)

  loadedDataIsActive = 0
  loadedDataFilePath = ""

  ApplyConfigurationUIRules()
  ApplyPlotUIRules()
  ApplyLayout()
  UpdateDerivedInfo()

  progressPercent = 0
  nextThroughputLogMillis = 0
  flipsPerMillisecond = 0.0
  estimatedSecondsRemaining = 0.0
  maxDeviationAbsoluteOverall = 0
  maxDeviationPercentOverall = 0.0
  stopRequested = 0
  resetAfterStop = 0

  DrawProgressCanvas(0, #True)
  SetPlotStatusLine("Ready", 0, -1.0, -1.0, -1.0, -1, 0.0, 0.0, #True)

  ; Show a meaningful plot immediately (no disk I/O)
  LoadEmbeddedDeviationData()
  EndUiRedrawBatch()

  LogLine("Back to defaults.")
EndProcedure

Procedure RequestReset()
  If simulationIsRunning
    resetAfterStop = 1
    StopSimulation()
    LogLine("Reset queued (will apply after stop).")
  Else
    loadedDataIsActive = 0
    loadedDataFilePath = ""
    ResetToDefaults()
  EndIf
EndProcedure

; =============================================================================
; Live bell-curve plot support (based on DesktopCoinFlip.py)
; =============================================================================

Procedure ResetDeviationStats()
  ; Clear live stats shown in the distribution plot.
  deviationStatsCount = 0
  deviationStatsMean  = 0.0
  deviationStatsM2    = 0.0
  deviationStatsCountAtOrAboveThreshold = 0
  deviationStatsMaxValue = 0
  FillMemory(@plotFrequency(), 65536 * SizeOf(Quad))
  plotHalfStep = 0.0
EndProcedure

Procedure MergeDeviationStats(batchCount.q, batchMean.d, batchM2.d, batchMaxValue.d)
  ; Merge one worker thread's batch stats into the global stats.
  ; Uses a parallel Welford merge (stable for very large sample counts).
  Protected total.q, delta.d

  If batchCount <= 0
    ProcedureReturn
  EndIf

  ; Track max value seen so far (highest deviation)
  If batchMaxValue > deviationStatsMaxValue
    deviationStatsMaxValue = batchMaxValue
  EndIf


  If deviationStatsCount = 0
    deviationStatsCount = batchCount
    deviationStatsMean  = batchMean
    deviationStatsM2    = batchM2
    ProcedureReturn
  EndIf

  total = deviationStatsCount + batchCount
  delta = batchMean - deviationStatsMean

  deviationStatsMean = deviationStatsMean + delta * (batchCount / total)
  deviationStatsM2 + batchM2 + delta * delta * (deviationStatsCount * (batchCount * 1.0 / total))
  deviationStatsCount = total
EndProcedure

; =============================================================================
; Plot geometry uses the drawing surface and actual font metrics. Keep the
; fitted normal reference separate from the observed counts and extremes.
; =============================================================================
Procedure PlotMarker(x.i, y1.i, y2.i, colour.l, lineW.i)
  Protected y.i
  y = y1
  While y <= y2
    Box(x, y, lineW, MinIntValue(4 * lineW, y2 - y + 1), colour)
    y + 6 * lineW
  Wend
EndProcedure

Procedure DrawStatistic(x.i, y.i, width.i, label.s, value.s, colour.l)
  If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf
  Protected labelW.i = TextWidth(label)
  If gFontHeading : DrawingFont(FontID(gFontHeading)) : EndIf
  If labelW + TextWidth(value) + TextWidth("  ") > width
    If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf
  EndIf
  DrawText(x + width - TextWidth(value), y, value, colour)
  Protected room.i = width - TextWidth(value) - TextWidth("  ")
  If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf
  If labelW > room
    While Len(label) And TextWidth(label + "...") > room
      label = Left(label, Len(label) - 1)
    Wend
    label + "..."
  EndIf
  DrawText(x, y, label, uiMuted)
EndProcedure
; Hand and coin are vector artwork, rendered directly in the chosen palette.
; Palm side of a right hand at the instant the thumb releases the coin.
Procedure DrawThrowingHand()
  Protected ink.i = uiInk | $FF000000, edge.i = uiAccent | $FF000000
  Protected skin.i = RGB(255,217,183) | $FF000000, shade.i = RGB(232,163,124) | $FF000000
  Protected reflected.i = RGBA(255,237,211,255), fold.i = RGBA(188,110,78,255)
  ; Undo the horizontal reflection of the flight coordinates for the palm.
  ; The original sleeve and cuff are drawn in the flight coordinates below.
  SaveVectorState()
  TranslateCoordinates(144, 64)
  ScaleCoordinates(-1, 1)

  ; Wrist, heel of the hand and the long outside curve of the raised thumb.
  MovePathCursor(94, 79)
  AddPathCurve(85, 72, 78, 74, 70, 76)
  AddPathCurve(49, 81, 22, 76, 15, 63)
  AddPathCurve(9, 54, 13, 32, 20, 22)
  AddPathCurve(27, 18, 37, 33, 49, 34)
  AddPathCurve(49, 26, 43, 23, 43, 16)
  AddPathCurve(43, 10, 46, 3, 50, 2)
  AddPathCurve(55, 0, 56, 5, 56, 10)
  AddPathCurve(56, 16, 60, 18, 63, 22)
  AddPathCurve(69, 31, 74, 34, 79, 41)
  AddPathCurve(86, 50, 104, 51, 112, 51)
  AddPathCurve(114, 55, 118, 55, 125, 61)
  ClosePath()
  VectorSourceColor(skin) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(2)

  ; The fingers cast a warm shadow across the hollow of the palm.
  MovePathCursor(18, 27)
  AddPathCurve(31, 22, 38, 33, 49, 34)
  AddPathCurve(60, 38, 56, 54, 69, 62)
  AddPathCurve(57, 58, 54, 60, 48, 67)
  AddPathCurve(32, 70, 23, 68, 16, 62)
  ClosePath() : VectorSourceColor(shade) : FillPath()
  MovePathCursor(19, 32) : AddPathCurve(35, 30, 51, 40, 49, 48)
  AddPathCurve(47, 56, 43, 57, 48, 62)
  AddPathCurve(35, 68, 24, 65, 19, 61)
  ClosePath() : VectorSourceColor(fold) : FillPath()
  MovePathCursor(25, 69)
  AddPathCurve(42, 74, 52, 72, 66, 70)
  AddPathCurve(81, 67, 83, 67, 92, 72)
  AddPathLine(90, 75)
  AddPathCurve(79, 68, 70, 78, 51, 76.5)
  AddPathCurve(39, 76, 30, 73, 25, 69)
  ClosePath() : VectorSourceColor(shade) : FillPath()

  ; The extended thumb bends slightly at the tip. Keep daylight between
  ; the thumb and index finger so the gesture reads at small window sizes.
  MovePathCursor(46, 18)
  AddPathCurve(45, 12, 46, 5, 50, 4)
  AddPathCurve(48, 10, 50, 15, 51, 20)
  AddPathCurve(54, 26, 58, 31, 57, 37)
  AddPathCurve(55, 33, 53, 33, 50, 33)
  AddPathCurve(50, 27, 47, 24, 46, 18)
  ClosePath() : VectorSourceColor(shade) : FillPath()
  MovePathCursor(52, 4)
  AddPathCurve(55, 5, 53, 11, 56, 16)
  AddPathCurve(52, 14, 51, 10, 52, 4)
  ClosePath() : VectorSourceColor(reflected) : FillPath()
  MovePathCursor(51, 18) : AddPathCurve(53, 19, 55, 19, 56.5, 18)
  MovePathCursor(49, 33) : AddPathCurve(54, 34, 57, 40, 58, 46)
  AddPathCurve(59, 53, 64, 59, 70, 61)
  VectorSourceColor(fold) : StrokePath(1.5)
  MovePathCursor(64, 30) : AddPathCurve(69, 37, 74, 43, 80, 47)
  VectorSourceColor(reflected) : StrokePath(2.4)
  MovePathCursor(81, 63) : AddPathCurve(83, 60, 86, 58, 88, 57)
  MovePathCursor(85, 65) : AddPathLine(90, 61)
  MovePathCursor(46, 68) : AddPathCurve(49, 67, 51, 65, 52, 62)
  VectorSourceColor(shade) : StrokePath(1.5)

  ; The index finger is still extended, with the tip turned towards us.
  MovePathCursor(41, 32)
  AddPathCurve(35, 27, 31, 22, 24, 17)
  AddPathCurve(17, 12, 8, 16, 9, 22)
  AddPathCurve(10, 30, 19, 30, 23, 33)
  AddPathLine(35, 41)
  AddPathCurve(42, 42, 44, 36, 41, 32)
  ClosePath() : VectorSourceColor(skin) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.9)
  MovePathCursor(11, 24)
  AddPathCurve(19, 29, 23, 27, 27, 30)
  AddPathLine(40, 37) : AddPathLine(36, 40)
  AddPathCurve(28, 34, 14, 31, 11, 24)
  ClosePath() : VectorSourceColor(shade) : FillPath()
  MovePathCursor(11, 21)
  AddPathCurve(12, 17, 17, 17, 21, 19)
  AddPathCurve(21, 22, 19, 25, 16, 26)
  AddPathCurve(14, 26, 11, 23, 11, 21)
  ClosePath() : VectorSourceColor(reflected) : FillPath()
  MovePathCursor(23, 19) : AddPathCurve(26, 22, 24, 26, 20, 28)
  VectorSourceColor(fold) : StrokePath(1.3)
  MovePathCursor(28, 24) : AddPathCurve(30, 25, 33, 29, 35, 30)
  VectorSourceColor(reflected) : StrokePath(1.9)

  ; Middle and ring fingers overlap. Their fingertips curl into the palm.
  MovePathCursor(12, 39)
  AddPathCurve(9, 32, 14, 27, 21, 29)
  AddPathCurve(31, 31, 40, 37, 46, 43)
  AddPathCurve(51, 48, 47, 54, 41, 51)
  AddPathCurve(35, 48, 29, 44, 22, 44)
  AddPathCurve(16, 44, 14, 43, 12, 39)
  ClosePath() : VectorSourceColor(skin) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.9)
  MovePathCursor(13, 36)
  AddPathCurve(20, 38, 32, 41, 38, 46)
  AddPathCurve(41, 49, 45, 51, 47, 48)
  AddPathCurve(46, 55, 35, 46, 27, 44)
  AddPathLine(17, 42) : ClosePath() : VectorSourceColor(shade) : FillPath()
  MovePathCursor(41, 41) : AddPathCurve(44, 42, 48, 46, 46, 48)
  AddPathCurve(44, 50, 40, 47, 38, 45)
  AddPathCurve(38, 43, 39, 42, 41, 41)
  ClosePath() : VectorSourceColor(reflected) : FillPath()
  MovePathCursor(29, 35) : AddPathCurve(28, 36, 27, 37, 27, 39)
  VectorSourceColor(shade) : StrokePath(1.5)

  MovePathCursor(8, 49)
  AddPathCurve(6, 42, 10, 38, 17, 39)
  AddPathCurve(25, 40, 35, 44, 41, 49)
  AddPathCurve(47, 54, 43, 60, 38, 59)
  AddPathCurve(32, 58, 27, 54, 19, 55)
  AddPathCurve(13, 56, 9, 54, 8, 49)
  ClosePath() : VectorSourceColor(skin) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.9)
  MovePathCursor(9, 47)
  AddPathCurve(15, 53, 26, 49, 33, 54)
  AddPathCurve(37, 57, 41, 58, 43, 55)
  AddPathCurve(41, 62, 30, 54, 21, 54)
  AddPathCurve(14, 54, 10, 52, 9, 47)
  ClosePath() : VectorSourceColor(shade) : FillPath()
  MovePathCursor(36, 49) : AddPathCurve(39, 49, 43, 52, 42, 55)
  AddPathCurve(41, 57, 37, 56, 33, 53)
  AddPathCurve(33, 51, 34, 50, 36, 49)
  ClosePath() : VectorSourceColor(reflected) : FillPath()
  MovePathCursor(25, 45) : AddPathLine(23, 49)
  VectorSourceColor(shade) : StrokePath(1.5)

  ; The shorter little finger rests across the heel of the hand.
  MovePathCursor(14, 62)
  AddPathCurve(12, 56, 15, 52, 22, 53)
  AddPathCurve(29, 53, 35, 57, 39, 58)
  AddPathCurve(45, 61, 43, 67, 37, 67)
  AddPathCurve(32, 67, 29, 65, 24, 65)
  AddPathCurve(20, 65, 17, 66, 14, 62)
  ClosePath() : VectorSourceColor(skin) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.9)
  MovePathCursor(15, 60) : AddPathCurve(20, 61, 26, 59, 32, 63)
  AddPathCurve(35, 65, 39, 66, 41, 63)
  AddPathCurve(40, 69, 29, 63, 23, 64)
  AddPathCurve(19, 64, 17, 63, 15, 60)
  ClosePath() : VectorSourceColor(shade) : FillPath()
  MovePathCursor(34, 59) : AddPathCurve(38, 59, 42, 61, 41, 64)
  AddPathCurve(39, 66, 35, 64, 32, 63)
  AddPathCurve(31, 61, 32, 59, 34, 59)
  ClosePath() : VectorSourceColor(reflected) : FillPath()
  RestoreVectorState()
  ; Light inner cuff with a coloured sleeve and button.
  MovePathCursor(19, 121) : AddPathLine(29, 113) : AddPathLine(57, 139)
  AddPathLine(49, 147) : ClosePath()
  VectorSourceColor(uiPaper | $FF000000) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.8)
  MovePathCursor(4, 134) : AddPathLine(22, 119)
  AddPathCurve(24, 117, 26, 117, 28, 119) : AddPathLine(49, 141)
  AddPathCurve(51, 143, 51, 145, 48, 148)
  AddPathLine(42, 154) : AddPathLine(4, 154) : ClosePath()
  VectorSourceColor(edge) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.8)
  MovePathCursor(8, 136) : AddPathLine(24, 123) : AddPathLine(32, 131)
  AddPathLine(13, 151) : AddPathLine(8, 151) : ClosePath()
  VectorSourceColor(uiBand | $44000000) : FillPath()
  AddPathCircle(40, 143, 2.6) : VectorSourceColor(uiBand | $FF000000) : FillPath()
EndProcedure

Procedure DrawSpinningCoin(x.d, y.d, phase.d, tilt.d)
  Protected ink.i = uiInk | $FF000000, gold.i = RGBA(255,207,87,255)
  Protected face.d = Cos(phase), radius.d = 13.5, height.d = 13.5 * Abs(face)
  Protected depth.d = 4.0 * Abs(Sin(phase)), i.i
  SaveVectorState()
  TranslateCoordinates(x, y)
  RotateCoordinates(0, 0, tilt)
  If height < 1.4 : height = 1.4 : EndIf
  ; The edge becomes visible as the face turns away.
  MovePathCursor(-radius, 0)
  AddPathCurve(-radius, -height * 1.35, radius, -height * 1.35, radius, 0)
  AddPathLine(radius, depth)
  AddPathCurve(radius, depth + height * 1.35, -radius, depth + height * 1.35, -radius, depth)
  ClosePath() : VectorSourceColor(RGBA(215,138,33,255)) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.7)
  If depth > 2.7
    For i = -2 To 2
      MovePathCursor(i * 4, height) : AddPathLine(i * 4, height + depth - 1)
    Next
    VectorSourceColor(RGBA(128,76,18,160)) : StrokePath(0.9)
  EndIf
  AddPathEllipse(0, 0, radius, height) : VectorSourceColor(gold) : FillPath(#PB_Path_Preserve)
  VectorSourceColor(ink) : StrokePath(1.6)
  If height > 3
    ScaleCoordinates(1, height / radius)
    AddPathCircle(0, 0, 10.2) : VectorSourceColor(RGBA(195,120,25,255)) : StrokePath(1.3)
    MovePathCursor(-10, -4) : AddPathCurve(-9, -8, -4, -11, 0, -11)
    VectorSourceColor(RGBA(255,251,216,255)) : StrokePath(2.0)
    If face > 0
      MovePathCursor(0, -7) : AddPathLine(2, -2) : AddPathLine(6.5, 0)
      AddPathLine(2, 2) : AddPathLine(0, 7) : AddPathLine(-2, 2)
      AddPathLine(-6.5, 0) : AddPathLine(-2, -2) : ClosePath()
      VectorSourceColor(RGBA(163,93,11,255)) : FillPath()
    Else
      AddPathCircle(0, 0, 5) : VectorSourceColor(RGBA(179,105,11,255)) : StrokePath(2)
      AddPathCircle(0, 0, 1.8) : FillPath()
    EndIf
  EndIf
  RestoreVectorState()
EndProcedure

; Equal time steps under gravity give equal horizontal spacing and a
; parabolic change in height. The coin turns a fifth of a turn per step.
Procedure DrawCoinToss(image.i, x.i, y.i, w.i, h.i, em.i)
  If h < 2 * em Or w < 5 * em : ProcedureReturn : EndIf
  Protected scale.d = w / 364.0
  If h / 160.0 < scale : scale = h / 160.0 : EndIf
  Protected i.i, t.d, cx.d, cy.d, accent.i = uiAccent | $FF000000
  If Not StartVectorDrawing(ImageVectorOutput(image)) : ProcedureReturn : EndIf
  ; Anchor the illustration to the bottom margin as the window grows.
  TranslateCoordinates(x + (w - 364 * scale) / 2.0, y + h - 160 * scale)
  ; The origin is at the upper right. Distance increases towards the left.
  TranslateCoordinates(364 * scale, 0)
  ScaleCoordinates(-scale, scale)
  VectorSourceColor(uiRule | $FF000000)
  AddPathEllipse(330, 138, 31, 4.5) : FillPath()
  MovePathCursor(152, 138) : AddPathLine(358, 138)
  VectorSourceColor(uiAccent | $55000000) : StrokePath(1.4)
  DrawThrowingHand()
  ; Small strokes at release and impact give the direction of motion.
  MovePathCursor(80, 66) : AddPathLine(71, 61)
  MovePathCursor(96, 56) : AddPathLine(93, 45)
  MovePathCursor(87, 60) : AddPathLine(79, 50)
  MovePathCursor(306, 133) : AddPathLine(297, 130)
  MovePathCursor(310, 127) : AddPathLine(303, 120)
  MovePathCursor(349, 127) : AddPathLine(356, 120)
  MovePathCursor(352, 132) : AddPathLine(361, 129)
  VectorSourceColor(accent) : StrokePath(2)
  ; Space the dots along the arc and leave a clear rim around each coin.
  Protected j.i, gap.d, dots.i, first.d, span.d, last.d
  For i = 0 To 5
    first = i / 6.0 : last = (i + 1) / 6.0
    gap = Sqr(Pow(215.0 / 6, 2) + Pow((262 * (last + first) - 182) / 6, 2))
    dots = 1 + Int((gap - 33) / 6)
    span = 1.0 - 32 / gap
    For j = 1 To dots
      t = first + (0.5 + span * (j / (dots + 1.0) - 0.5)) / 6.0
      AddPathCircle(115 + 215 * t, 51 + 80 * t - 262 * t * (1 - t), 1.4)
    Next
  Next
  VectorSourceColor(uiAccent | $B0000000) : FillPath()
  For i = 0 To 6
    t = i / 6.0
    cx = 115 + 215 * t : cy = 51 + 80 * t - 262 * t * (1 - t)
    DrawSpinningCoin(cx, cy, #PI * (0.1 + 2.4 * t), -36 + 36 * t)
  Next
  StopVectorDrawing()
EndProcedure

; Keep the last nonempty display values separate from the current run. Redraw
; them at the current DPI and theme, always fading the original colours once.
Structure DistributionFrame
  sampleCount.q
  mean.d
  stdDev.d
  maxValue.d
  threshold.i
  halfStep.d
  countAboveThreshold.q
  marks.i
  ticks.u[65536]
EndStructure

Procedure DrawDistributionPlot(*plot.DistributionFrame, ghost.i)
  If IsGadget(#G_PlotCanvas) = 0 : ProcedureReturn : EndIf
  If GadgetType(#G_PlotCanvas) <> #PB_GadgetType_Canvas : ProcedureReturn : EndIf

  Protected mean.d = *plot\mean
  Protected w.i
  Protected h.i
  If Not CanvasSize(#G_PlotCanvas, @w, @h) : ProcedureReturn : EndIf

  Protected bufferImage.i = CreateImage(#PB_Any, w, h, 32)
  If bufferImage = 0 : ProcedureReturn : EndIf

  If StartDrawing(ImageOutput(bufferImage))
    If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf
    Protected em.i = MaxIntValue(10, TextHeight("Ag"))
    Protected pad.i = em
    Protected lineW.i = MaxIntValue(2, em / 9)
    Protected paneW.i = MaxIntValue(w / 4, TextWidth("At threshold    9,223,372,036,854,775,807") + 2 * pad)
    paneW = MinIntValue(paneW, w * 2 / 5)
    Protected paneX.i = w - paneW
    Protected sx.i = paneX + pad
    Protected sw.i = paneW - 2 * pad
    Protected x0.i = pad + em / 2, x1.i = paneX - pad * 2
    Protected y0.i = 4 * em, y1.i = h - em * 2
    Protected graphW.i = x1 - x0, graphH.i = y1 - y0
    Protected source.s = "Simulation"
    Protected i.i, x.i, y.i, lastY.i
    Protected threshold.s = FormatNumber(*plot\threshold, 0, ".", ",")
    Protected maxText.s = DeviationText(*plot\maxValue)
    Protected frequency.s = "No hits"
    Protected peakZ.s = "n/a", limitZ.s = "n/a"

    Box(0, 0, w, h, RGB(255,255,255))
    If graphW < 1 Or graphH < 1 Or sw < 1
      StopDrawing()
      FreeImage(bufferImage)
      ProcedureReturn
    EndIf
    RoundBox(paneX, 0, paneW, h, em / 2, em / 2, uiSummary)
    DrawingMode(#PB_2DDrawing_Transparent)
    Protected statsTitle.s = "Sample statistics"
    If ghost
      source = "Previous graph"
      statsTitle = "Previous statistics"
    ElseIf loadedDataIsActive
      If loadedDataFilePath = "(embedded)"
        source = "Example data"
      Else
        source = GetFilePart(loadedDataFilePath)
      EndIf
    ElseIf simulationIsRunning And runLiveGraphEnabled
      source = "Live samples"
    Else
      source = "Final results"
    EndIf
    If liveGraphEnabled = 0 : source = "Live off   /   " + source : EndIf
    If gFontHeading : DrawingFont(FontID(gFontHeading)) : EndIf
    Protected title.s = "Absolute deviation in heads"
    Protected spare.i = paneX - 2 * pad - TextWidth(title + "    ")
    DrawText(pad, em / 2, title, uiInk)
    Protected legendX.i = pad + TextWidth(title) + em
    Protected sourceLeft.i = paneX - pad - TextWidth(source)
    If TextWidth(source) > spare
      While Len(source) And TextWidth(source + "...") > spare
        source = Left(source, Len(source) - 1)
      Wend
      source + "..."
    EndIf
    If TextWidth(source) <= spare : DrawText(paneX - pad - TextWidth(source), em / 2, source, uiAccent) : EndIf
    DrawText(sx, em / 2, statsTitle, uiInk)
    If gFontUi : DrawingFont(FontID(gFontUi)) : EndIf

    ; These two z values describe the absolute deviations in this plot.
    ; The main run log uses the fair-coin sigma of the number of heads.
    If *plot\stdDev > 0
      peakZ = FormatSD((*plot\maxValue - mean) / *plot\stdDev) + " SD"
      limitZ = FormatSD((*plot\threshold - mean) / *plot\stdDev) + " SD"
    EndIf
    If *plot\countAboveThreshold : frequency = "1 in " + FormatNumber(*plot\sampleCount / *plot\countAboveThreshold, 0, ".", ",") : EndIf
    ; Eight evenly spaced rows leave a strip for the toss, even at fixed zoom.
    Protected row.i = MaxIntValue(em, MinIntValue(em * 8 / 5, (2 * h - 14 * em) / 15))
    y = 2 * em + (row - em) / 2
    Line(sx, em * 7 / 4, sw, 1, uiRule)
    DrawStatistic(sx, y, sw, "Samples", CountText(*plot\sampleCount), uiInk) : y + row
    DrawStatistic(sx, y, sw, "Mean", FormatNumber(mean, 0, ".", ","), uiInk) : y + row
    DrawStatistic(sx, y, sw, "Std. deviation", FormatSD(*plot\stdDev), uiInk) : y + row
    DrawStatistic(sx, y, sw, "Maximum", maxText, uiPeak) : y + row
    DrawStatistic(sx, y, sw, "Max from mean", peakZ, uiPeak) : y + row
    DrawStatistic(sx, y, sw, "Threshold from mean", limitZ, uiLimit) : y + row
    DrawStatistic(sx, y, sw, "At or above " + threshold, CountText(*plot\countAboveThreshold), uiLimit) : y + row
    DrawStatistic(sx, y, sw, "Frequency", frequency, uiInk)
    Protected illustrationY.i = y + em + em / 2

    If *plot\sampleCount > 0
      ; Choose a whole-number tick interval from the sequence 1, 2, 5, 10...
      Protected extent.d = *plot\maxValue
      If extent < *plot\threshold : extent = *plot\threshold : EndIf
      If extent < 1 : extent = 1 : EndIf
      Protected ticks.i = MaxIntValue(2, MinIntValue(12, graphW / (TextWidth(FormatNumber(extent, 0, ".", ",")) + 3 * em)))
      Protected stepSize.q = 1
      While stepSize * 10 * ticks <= extent : stepSize * 10 : Wend
      If stepSize * ticks < extent
        If stepSize * 2 * ticks >= extent
          stepSize * 2
        ElseIf stepSize * 5 * ticks >= extent
          stepSize * 5
        Else
          stepSize * 10
        EndIf
      EndIf
      Protected xMax.d = extent * 1.06
      Protected scaleX.d = graphW / xMax
      Protected v.d, z.d, tick.q, label.s
      Protected centerX.i = x0 + Int(mean * scaleX)
      Protected peakX.i = x0 + Int(*plot\maxValue * scaleX)
      Protected limitX.i = x0 + Int(*plot\threshold * scaleX)
      Protected peakLabel.s = "Max  " + maxText
      Protected limitLabel.s = "Threshold  " + threshold
      Protected peakLeft.i = MaxIntValue(pad, MinIntValue(peakX - TextWidth(peakLabel) / 2, paneX - pad - TextWidth(peakLabel)))
      Protected limitLeft.i = MaxIntValue(pad, MinIntValue(limitX - TextWidth(limitLabel) / 2, paneX - pad - TextWidth(limitLabel)))
      Protected limitY.i = em * 2
      If limitLeft < peakLeft + TextWidth(peakLabel) + em And peakLeft < limitLeft + TextWidth(limitLabel) + em
        limitY + em
      EndIf
      DrawText(peakLeft, 2 * em, peakLabel, uiPeak)
      DrawText(limitLeft, limitY, limitLabel, uiLimit)
      For i = 0 To 4
        Line(x0, y0 + graphH * i / 4, graphW, 1, uiRule)
      Next
      tick = 0
      While tick <= Int(xMax)
        x = x0 + Int(tick * scaleX)
        label = FormatNumber(tick, 0, ".", ",")
        Line(x, y0, 1, graphH, uiGrid)
        DrawText(MinIntValue(x - TextWidth(label) / 2, paneX - pad - TextWidth(label)), y1 + em / 3, label, uiMuted)
        tick + stepSize
      Wend

      If *plot\stdDev > 0
        ; A fitted reference, scaled to unit peak. Shading highlights the
        ; interval within one observed standard deviation of the mean.
        Protected shade.l
        For x = x0 To x1
          v = (x - x0) / scaleX
          z = (v - mean) / *plot\stdDev
          y = y1 - Int((graphH - lineW) * Exp(-0.5 * z * z))
          shade = uiWash
          If Abs(z) <= 1.0 : shade = uiBand : EndIf
          If y < y1 : Line(x, y, 1, y1 - y, shade) : EndIf
          If x > x0 And (y < y1 Or lastY < y1)
            For i = 0 To lineW - 1
              LineXY(x - 1, lastY + i, x, y + i, uiAccent)
            Next
          EndIf
          lastY = y
        Next
        Line(centerX, y0, 1, graphH, uiAccent)
        Circle(centerX, y0 + lineW, lineW * 2, uiAccent)
        label = "Normal fit   /   Shading within 1 SD"
      Else
        label = "Constant deviation"
      EndIf
      If legendX + TextWidth(label) + em < sourceLeft
        DrawText(legendX, em / 2, label, uiMuted)
      EndIf
      Line(x0, y1, graphW, 1, uiMuted)
      PlotMarker(peakX, y0, y1, uiPeak, lineW)
      PlotMarker(limitX, y0, y1, uiLimit, lineW)
      ; Show each occupied tail bin once, preserving the odd-flip offset.
      For i = 0 To *plot\marks - 1
        x = x0 + Int((*plot\ticks[i] + *plot\halfStep) * scaleX)
        Box(x, y1 - em / 2, lineW, em / 2, uiLimit)
      Next
    EndIf
    ; Keep the headings and illustration crisp. Fade only the old data,
    ; then draw the status on the same offscreen image before presenting it.
    If ghost Or Not liveGraphEnabled
      DrawingMode(#PB_2DDrawing_AlphaBlend)
      If ghost
        Box(0, 2 * em, w, h - 2 * em, RGBA(255, 255, 255, 135))
      Else
        ; Live is unchecked. Fade the graph only so the final figures
        ; stay readable. Toggling the box restores the full colour.
        Box(0, 2 * em, paneX, h - 2 * em, RGBA(255, 255, 255, 112))
      EndIf
      DrawingMode(#PB_2DDrawing_Transparent)
    EndIf
    If ghost Or *plot\sampleCount = 0
      Protected notice.s = "No samples collected"
      If simulationIsRunning And runLiveGraphEnabled : notice = "Waiting for samples..." : EndIf
      If simulationIsRunning And Not runLiveGraphEnabled : notice = "Graph updates at finish" : EndIf
      Protected badgeW.i = TextWidth(notice) + 2 * em
      x = (paneX - badgeW) / 2
      y = y0 + (graphH - 2 * em) / 2
      RoundBox(x, y, badgeW, 2 * em, em, em, uiRule)
      RoundBox(x + 1, y + 1, badgeW - 2, 2 * em - 2, em, em, uiSummary)
      DrawText(x + em, y + em / 2, notice, uiInk)
    EndIf
    StopDrawing()
    DrawCoinToss(bufferImage, sx, illustrationY, sw, h - illustrationY - em / 2, em)
    PresentBufferedCanvasImage(#G_PlotCanvas, bufferImage)
    If Not ghost And *plot\sampleCount > 0 : gAwaitingFirstPlot = #False : EndIf
  Else
    FreeImage(bufferImage)
  EndIf
EndProcedure

Procedure UpdateDistributionPlot()
  Static plot.DistributionFrame
  Protected count.q, i.i
  ; The last completed graph stays visible if a worker is merging a batch.
  ; Idle and final draws still take a complete snapshot.
  If ioMutex
    If simulationIsRunning
      If Not TryLockMutex(ioMutex)
        gNeedPlotRedraw = #True
        ProcedureReturn
      EndIf
    Else
      LockMutex(ioMutex)
    EndIf
  EndIf

  count = deviationStatsCount
  ; Never expose a partly merged end-of-run histogram during a resize.
  If simulationIsRunning And Not runLiveGraphEnabled : count = 0 : EndIf
  If count > 0
    plot\sampleCount = count
    plot\mean = deviationStatsMean
    plot\maxValue = deviationStatsMaxValue
    plot\threshold = configuredPlotThreshold
    plot\halfStep = plotHalfStep
    plot\stdDev = 0.0
    If deviationStatsM2 > 0.0 : plot\stdDev = Sqr(deviationStatsM2 / count) : EndIf

    ; Snapshot the threshold, markers and odd-flip offset together.
    plot\countAboveThreshold = 0
    plot\marks = 0
    For i = plot\threshold To MinIntValue(Int(plot\maxValue), 65535)
      If plotFrequency(i)
        plot\countAboveThreshold + plotFrequency(i)
        If i < 65535 Or plot\maxValue <= 65535.5
          plot\ticks[plot\marks] = i
          plot\marks + 1
        EndIf
      EndIf
    Next
    deviationStatsCountAtOrAboveThreshold = plot\countAboveThreshold
  Else
    ; An empty run never inherits the displayed graph's threshold count.
    deviationStatsCountAtOrAboveThreshold = 0
  EndIf
  If ioMutex : UnlockMutex(ioMutex) : EndIf
  DrawDistributionPlot(@plot, Bool(count = 0 And plot\sampleCount > 0))
EndProcedure

; Paint the frame once at layout time. The graph and its timer update separate
; canvases, so a live run never needs to repaint the background or shadows.
Procedure PlacePanel(gadget.i, x.i, y.i, width.i, height.i)
  Protected halo.i = UiScaleInt(#PANEL_HALO)
  Protected w.i, h.i, edge.i, r.i, spread.i, lift.i
  ResizeGadget(gadget, x - halo, y - halo, width + 2 * halo, height + 2 * halo)
  If Not CanvasSize(gadget, @w, @h) : ProcedureReturn : EndIf
  Protected frame.i = CreateImage(#PB_Any, w, h, 32)
  If Not frame : ProcedureReturn : EndIf
  If StartDrawing(ImageOutput(frame))
    ; Canvas pixels can differ from gadget coordinates on high-DPI displays.
    edge = MaxIntValue(1, Round(halo * OutputWidth() / (width + 2.0 * halo), #PB_Round_Nearest))
    r = 2 * edge
    w = OutputWidth() - 2 * edge
    h = OutputHeight() - 2 * edge
    spread = MaxIntValue(1, edge * 2 / 3)
    lift = edge - spread
    Box(0, 0, OutputWidth(), OutputHeight(), uiBackdrop)
    RoundBox(edge - spread, edge - spread + lift, w + 2 * spread, h + 2 * spread, r + spread, r + spread, uiShadowLight)
    spread / 2
    RoundBox(edge - spread, edge - spread + lift, w + 2 * spread, h + 2 * spread, r + spread, r + spread, uiShadowMid)
    RoundBox(edge, edge + lift, w, h, r, r, uiShadowDark)
    RoundBox(edge, edge, w, h, r, r, uiRule)
    RoundBox(edge + 1, edge + 1, w - 2, h - 2, r - 1, r - 1, uiPaper)
    StopDrawing()
    PresentBufferedCanvasImage(gadget, frame)
  Else
    FreeImage(frame)
  EndIf
EndProcedure

; Reuse the same alignment for every numeric field and labelled selector.
Procedure PlaceField(label.i, field.i, x.i, y.i, width.i, fieldWidth.i)
  Protected inset.i = UiScaleYInt(3)
  Protected rowH.i = UiScaleYInt(#ROW_H)
  ResizeGadget(label, x, y + inset, width - fieldWidth - UiScaleXInt(#GAP_X), rowH - inset)
  ResizeGadget(field, x + width - fieldWidth, y, fieldWidth, rowH)
EndProcedure

Procedure ApplyLayout()
  ; Recompute all gadget rectangles based on current window size.
  Protected viewportW.i = WindowWidth(#WinMain, #PB_Window_InnerCoordinate)
  Protected viewportH.i = WindowHeight(#WinMain, #PB_Window_InnerCoordinate)
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    ; PB's inner height includes the menu band here; Win32's client rect matches
    ; the actual coordinate space available to child gadgets.
    Protected winClient.WORKAREA_RECT
    If GetClientRect_(WindowID(#WinMain), @winClient)
      viewportW = PhysToPB_X(winClient\right - winClient\left)
      viewportH = PhysToPB_Y(winClient\bottom - winClient\top)
    EndIf
  CompilerEndIf
  If viewportW < 1 : viewportW = 1 : EndIf
  If viewportH < 1 : viewportH = 1 : EndIf

  If IsIconic_(WindowID(#WinMain)) Or Not chromeReady : ProcedureReturn : EndIf
  BeginUiRedrawBatch()
  virtualScale = ChooseScale(viewportW, viewportH, monitorDpi, DesktopScaledX(96), gViewScalePct, fitWindow)
  EnsureUiFontsForScale()
  Protected barH.i = UiScaleInt(#TITLE_BAR_H) + UiScaleInt(#MENU_STRIP_H)
  LayoutTitleBar(viewportW)
  viewportH = MaxIntValue(1, viewportH - barH)

  Protected layoutViewportW.i = viewportW
  Protected layoutViewportH.i = viewportH
  ; Leave a one-unit guard against DPI rounding on the native ScrollArea frame.
  If layoutViewportW > 1 : layoutViewportW - 1 : EndIf
  If layoutViewportH > 1 : layoutViewportH - 1 : EndIf

  Protected oldScrollX.i = GetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_X)
  Protected oldScrollY.i = GetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_Y)

  Protected edgePadW.i = UiScaleXInt(#SCROLLAREA_EDGE_PAD)
  Protected edgePadH.i = UiScaleYInt(#SCROLLAREA_EDGE_PAD)
  Protected marginX.i = UiScaleXInt(#MARGIN)
  Protected marginY.i = UiScaleYInt(#MARGIN)
  Protected gapX.i = UiScaleXInt(#GAP_X)
  Protected gapY.i = UiScaleYInt(#GAP_Y)
  Protected titleH.i = UiScaleYInt(#TITLE_H)
  Protected rowH.i = UiScaleYInt(#ROW_H)
  Protected btnH.i = UiScaleYInt(#BTN_H)
  Protected smallBtnH.i = UiScaleYInt(#SMALLBTN_H)
  Protected inputW.i = UiScaleXInt(#INPUT_W)
  Protected browseW.i = UiScaleXInt(#BROWSE_W)
  Protected logBtnW.i = UiScaleXInt(#LOG_BTN_W)
  Protected appendLogW.i = UiScaleXInt(76)
  Protected plotBarH.i = UiScaleYInt(#PLOT_BAR_H)
  Protected col1BaseW.i = UiScaleXInt(#COL1_W)
  Protected col2BaseW.i = UiScaleXInt(#COL2_W)
  Protected progH.i = UiScaleYInt(#PROG_H)
  Protected plotCheckW.i = UiScaleXInt(#PLOT_CHECK_W)
  Protected plotLoadW.i = UiScaleXInt(#PLOT_LOAD_W)
  Protected plotThrLabelW.i = UiScaleXInt(#PLOT_THR_LABEL_W)
  Protected plotThrInputW.i = UiScaleXInt(#PLOT_THR_INPUT_W)
  Protected plotStatusMinW.i = UiScaleXInt(#PLOT_STATUS_MIN_W)
  Protected minLabelW.i = UiScaleXInt(#MIN_LABEL_W)
  Protected logMinH.i = UiScaleYInt(#LOG_MIN_H)

  ; Keep layout math in PureBasic units. The scroll area loses a few usable pixels
  ; to its border, and scrollbars lose space only when they are actually needed.
  Protected viewportClientW.i = layoutViewportW - edgePadW
  Protected viewportClientH.i = layoutViewportH - edgePadH
  If viewportClientW < 1 : viewportClientW = 1 : EndIf
  If viewportClientH < 1 : viewportClientH = 1 : EndIf

  Protected minContentW.i = GetScaledMinimumContentWidth()

  Protected clientX.i = marginX
  Protected clientY.i = marginY

  ; The upper panels fit their controls. Any extra height goes to the plot.
  Protected minTopH.i = GetScaledMinimumTopHeight()
  Protected minContentH.i = GetScaledMinimumContentHeight()

  Protected scrollBarW.i = 16
  Protected scrollBarH.i = 16
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    scrollBarW = PhysToPB_X(GetSystemMetrics_(#SM_CXVSCROLL))
    scrollBarH = PhysToPB_Y(GetSystemMetrics_(#SM_CYHSCROLL))
  CompilerEndIf
  If scrollBarW < 1 : scrollBarW = 16 : EndIf
  If scrollBarH < 1 : scrollBarH = 16 : EndIf

  Protected needHScroll.i = 0
  Protected needVScroll.i = 0
  If minContentW > viewportClientW : needHScroll = 1 : EndIf
  If minContentH > viewportClientH : needVScroll = 1 : EndIf
  If needVScroll And minContentW > viewportClientW - scrollBarW : needHScroll = 1 : EndIf
  If needHScroll And minContentH > viewportClientH - scrollBarH : needVScroll = 1 : EndIf

  Protected visibleContentW.i = viewportClientW
  Protected visibleContentH.i = viewportClientH
  If needVScroll : visibleContentW - scrollBarW : EndIf
  If needHScroll : visibleContentH - scrollBarH : EndIf
  If visibleContentW < 1 : visibleContentW = 1 : EndIf
  If visibleContentH < 1 : visibleContentH = 1 : EndIf

  Protected contentW.i = visibleContentW
  If contentW < minContentW : contentW = minContentW : EndIf
  Protected contentH.i = visibleContentH
  If contentH < minContentH : contentH = minContentH : EndIf

  Protected maxScrollX.i = contentW - visibleContentW
  Protected maxScrollY.i = contentH - visibleContentH
  If maxScrollX < 0 : maxScrollX = 0 : EndIf
  If maxScrollY < 0 : maxScrollY = 0 : EndIf
  If oldScrollX > maxScrollX : oldScrollX = maxScrollX : EndIf
  If oldScrollY > maxScrollY : oldScrollY = maxScrollY : EndIf
  If oldScrollX < 0 : oldScrollX = 0 : EndIf
  If oldScrollY < 0 : oldScrollY = 0 : EndIf



  ResizeGadget(#G_MainScroll, 0, barH, layoutViewportW, layoutViewportH)

  Protected clientW.i = contentW - (marginX * 2)
  Protected clientH.i = contentH - (marginY * 2)
  If clientW < 1 : clientW = 1 : EndIf
  ; Give wide screens proportionally larger input panels. Keep at least half
  ; of the usable width for the log once the window exceeds the reference grid.
  Protected extraWidth.i = MaxIntValue(0, clientW - UiScaleInt(1260))
  col1BaseW + extraWidth / 5
  col2BaseW + extraWidth / 5
  If clientH < 1 : clientH = 1 : EndIf
  clientX = marginX
  clientY = marginY

  ; The ScrollAreaGadget owns both native scrollbars. Keep the full inner size
  ; here so the horizontal and vertical bars match in look and behavior.
  SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerWidth, contentW)
  SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerHeight, contentH)
  SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_X, oldScrollX)
  SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_Y, oldScrollY)

  Protected pad.i = UiScaleInt(#PANEL_PAD)
  Protected gutter.i = UiScaleInt(#PANEL_GAP)
  Protected rowStep.i = rowH + gapY
  Protected fieldInset.i = UiScaleYInt(3)
  Protected topY.i = clientY
  Protected topH.i = minTopH
  Protected firstH.i = SettingsPanelHeight()
  Protected secondY.i = topY + firstH + gutter
  Protected secondH.i = topH - firstH - gutter
  Protected middleX.i = clientX + col1BaseW + gutter
  Protected runX.i = middleX + col2BaseW + gutter
  Protected runW.i = clientX + clientW - runX
  Protected plotY.i = topY + topH + gutter

  PlacePanel(#G_PanelWork, clientX, topY, col1BaseW, firstH)
  PlacePanel(#G_PanelSampler, middleX, topY, col2BaseW, firstH)
  PlacePanel(#G_PanelWorkers, clientX, secondY, col1BaseW, secondH)
  PlacePanel(#G_PanelFile, middleX, secondY, col2BaseW, secondH)
  PlacePanel(#G_PanelRun, runX, topY, runW, topH)
  PlacePanel(#G_PanelPlot, clientX, plotY, clientW, clientY + clientH - plotY)

  Protected col1X.i = clientX + pad, col1W.i = col1BaseW - 2 * pad
  Protected col2X.i = middleX + pad, col2W.i = col2BaseW - 2 * pad
  Protected col3X.i = runX + pad, col3W.i = runW - 2 * pad
  Protected colY.i = topY + pad
  Protected firstRow.i = colY + titleH + gapY
  Protected secondRow.i = secondY + pad + titleH + gapY
  Protected summaryBottom.i = topY + topH - pad
  Protected selectorW.i = col2W - UiScaleXInt(68)
  Protected summaryY.i

  ; Workload and sampler share a four-row grid.
  Protected toggleW.i = UiScaleInt(85), unitW.i = UiScaleInt(112)
  Protected goalY.i = firstRow + 2 * rowStep, estimateY.i = goalY + rowStep
  Protected stepW.i = UiScaleInt(44), sideGap.i = UiScaleInt(5), centreW.i
  ResizeGadget(#G_LblSettings, col1X, colY, col1W - toggleW - sideGap, titleH)
  ResizeGadget(#G_PlanToggle, col1X + col1W - toggleW, colY - UiScaleInt(3), toggleW, rowH)
  PlaceField(#G_LblFlips, #G_Flips, col1X, firstRow, col1W, inputW)
  PlaceField(#G_LblInstances, #G_Instances, col1X, firstRow + rowStep, col1W, inputW)
  PlaceField(#G_LblRuns, #G_Runs, col1X, goalY, col1W, inputW)
  PlaceField(#G_LblLocalBatch, #G_LocalBatch, col1X, estimateY, col1W, inputW)
  PlaceField(#G_PlanLabel, #G_PlanMode, col1X, firstRow + rowStep, col1W, col1W - UiScaleInt(84))
  centreW = col1W - 2 * (stepW + sideGap)
  ResizeGadget(#G_FlipGoal, col1X + stepW + sideGap, goalY, centreW, rowH)
  If SelectedPlan() = #PlanDuration
    stepW = UiScaleInt(28)
    centreW = col1W - unitW - 2 * stepW - 3 * sideGap
  EndIf
  ResizeGadget(#G_PlanLess, col1X, goalY, stepW, rowH)
  ResizeGadget(#G_PlanMore, col1X + stepW + 2 * sideGap + centreW, goalY, stepW, rowH)
  ResizeGadget(#G_Duration, col1X + stepW + sideGap, goalY, centreW, rowH)
  ResizeGadget(#G_Unit, col1X + col1W - unitW, goalY, unitW, rowH)
  ResizeGadget(#G_StopDay, col1X, goalY, col1W - unitW - sideGap, rowH)
  ResizeGadget(#G_StopTime, col1X + col1W - unitW, goalY, unitW, rowH)
  ResizeGadget(#G_Estimate, col1X, estimateY, col1W - toggleW - sideGap, rowH)
  ResizeGadget(#G_TestSpeed, col1X + col1W - toggleW, estimateY, toggleW, rowH)

  ResizeGadget(#G_LblSamplerHeader, col2X, colY, col2W, titleH)
  ResizeGadget(#G_SamplerMode, col2X, firstRow, col2W, rowH)
  PlaceField(#G_LblBinomHeader, #G_BinomMethod, col2X, firstRow + rowStep, col2W, selectorW)
  PlaceField(#G_LblBinomK, #G_BinomK, col2X, firstRow + 2 * rowStep, col2W, inputW)
  PlaceField(#G_LblKernelHeader, #G_ForceKernel, col2X, firstRow + 3 * rowStep, col2W, selectorW)
  ResizeGadget(#G_CltLimit, col2X, firstRow + 3 * rowStep, col2W, rowH)

  ; Keep each computed summary next to the controls that determine it.
  ResizeGadget(#G_LblThreadHeader, col1X, secondY + pad, col1W, titleH)
  ResizeGadget(#G_ThreadPolicy, col1X, secondRow, col1W, rowH)
  PlaceField(#G_LblCustomThreads, #G_CustomThreads, col1X, secondRow + rowStep, col1W, inputW)
  summaryY = secondRow + 2 * rowStep
  ResizeGadget(#G_Derived, col1X, summaryY, col1W, summaryBottom - summaryY)

  ResizeGadget(#G_LblOutputHeader, col2X, secondY + pad, col2W, titleH)
  ; Align the format with the buffer field and keep the full check label.
  ResizeGadget(#G_SaveToFile, col2X, secondRow, col2W - inputW - gapX, rowH)
  ResizeGadget(#G_OutputFormat, col2X + col2W - inputW, secondRow, inputW, rowH)
  ResizeGadget(#G_OutputPath, col2X, secondRow + rowStep, col2W - browseW - gapX, rowH)
  ResizeGadget(#G_BrowsePath, col2X + col2W - browseW, secondRow + rowStep, browseW, rowH)
  PlaceField(#G_LblBufferMiB, #G_BufferMiB, col2X, secondRow + 2 * rowStep, col2W, inputW)
  summaryY = secondRow + 3 * rowStep
  ResizeGadget(#G_OutputInfo, col2X, summaryY, col2W, summaryBottom - summaryY)

  ; Run controls and log span both rows.

  Protected y3.i = colY

  Protected btnGap.i = UiScaleXInt(6)
  Protected btnW.i = UiScaleXInt(70)
  Protected usedW.i = (btnW * 3) + (btnGap * 3) ; includes gap between Reset and progress
  Protected progW.i = col3W - usedW

  If progW < UiScaleXInt(80)
    btnW = (col3W - (btnGap * 3) - UiScaleXInt(80)) / 3
    If btnW < UiScaleXInt(60) : btnW = UiScaleXInt(60) : EndIf
    usedW = (btnW * 3) + (btnGap * 3)
    progW = col3W - usedW
    If progW < UiScaleXInt(60) : progW = UiScaleXInt(60) : EndIf
  EndIf

  ResizeGadget(#G_Start, col3X, y3, btnW, btnH)
  ResizeGadget(#G_Stop,  col3X + btnW + btnGap, y3, btnW, btnH)
  ResizeGadget(#G_Reset, col3X + (btnW + btnGap) * 2, y3, btnW, btnH)

  Protected progX.i = col3X + (btnW + btnGap) * 3
  Protected progY.i = y3 + (btnH - progH) / 2
  ResizeGadget(#G_Progress, progX, progY, progW, progH)
  y3 + btnH + gapY

  ; Reserve the entire action row before placing its heading.
  Protected toolGap.i = UiScaleXInt(5)
  Protected headingW.i = UiScaleXInt(65)
  logBtnW = MinIntValue(logBtnW, (col3W - headingW - appendLogW - toolGap * 6) / 5)
  Protected logActionsW.i = (5 * logBtnW) + appendLogW + (5 * toolGap)
  Protected logActionX.i = col3X + col3W - logActionsW
  Protected headerLabelW.i = col3W - logActionsW - toolGap
  If headerLabelW < minLabelW : headerLabelW = minLabelW : EndIf

  ResizeGadget(#G_LblLogHeader, col3X, y3 + fieldInset, headerLabelW, titleH)
  ResizeGadget(#G_LoadLog,     logActionX, y3, logBtnW, smallBtnH) : logActionX + logBtnW + toolGap
  ResizeGadget(#G_SaveLog,     logActionX, y3, logBtnW, smallBtnH) : logActionX + logBtnW + toolGap
  ResizeGadget(#G_AppendFiles, logActionX, y3, appendLogW, smallBtnH) : logActionX + appendLogW + toolGap
  ResizeGadget(#G_AnalyseLog,  logActionX, y3, logBtnW, smallBtnH) : logActionX + logBtnW + toolGap
  ResizeGadget(#G_ClearLog,    logActionX, y3, logBtnW, smallBtnH) : logActionX + logBtnW + toolGap
  ResizeGadget(#G_CopyLog,     logActionX, y3, logBtnW, smallBtnH)

  Protected logY.i = y3 + smallBtnH + gapY
  Protected logH.i = (topY + topH) - pad - logY
  If logH < logMinH : logH = logMinH : EndIf
  ResizeGadget(#G_Log, col3X, logY, col3W, logH)

  ; ------------------------------------------------------------
  ; Bottom: plot bar + plot canvas
  ; ------------------------------------------------------------
  Protected plotBarX.i = clientX + pad
  Protected plotBarY.i = plotY + pad
  Protected plotW.i = clientW - 2 * pad

  If plotBarH > 0
    Protected statusY.i = plotBarY + (plotBarH - rowH) / 2
    Protected checkW.i = plotCheckW
    Protected loadW.i = plotLoadW
    Protected thrLabelW.i = plotThrLabelW
    Protected thrInputW.i = plotThrInputW
    Protected fixedW.i = checkW + gapX + loadW + gapX + thrLabelW + gapX + thrInputW + gapX
    Protected plotInfoW.i = plotW - fixedW

    ; Narrow-window fallback: shrink control widths before status text collapses.
    If plotInfoW < plotStatusMinW
      checkW = UiScaleXInt(150) : loadW = UiScaleXInt(96) : thrLabelW = UiScaleXInt(64) : thrInputW = UiScaleXInt(80)
      fixedW = checkW + gapX + loadW + gapX + thrLabelW + gapX + thrInputW + gapX
      plotInfoW = plotW - fixedW
    EndIf
    If plotInfoW < 10 : plotInfoW = 10 : EndIf

    Protected loadX.i = plotBarX + checkW + gapX
    Protected thrLabelX.i = loadX + loadW + gapX
    Protected thrValueX.i = thrLabelX + thrLabelW + gapX
    Protected plotInfoX.i = thrValueX + thrInputW + gapX

    ResizeGadget(#G_LiveGraph,        plotBarX, statusY, checkW, rowH)
    ResizeGadget(#G_LoadData,         loadX, statusY, loadW, rowH)
    ResizeGadget(#G_LblPlotThreshold, thrLabelX, statusY + fieldInset, thrLabelW, rowH - fieldInset)
    ResizeGadget(#G_PlotThreshold,    thrValueX, statusY, thrInputW, rowH)
    ResizeGadget(#G_PlotInfo,         plotInfoX, statusY, plotInfoW, rowH)


  Else
    ResizeGadget(#G_LiveGraph,        0, 0, 1, 1)
    ResizeGadget(#G_LoadData,         0, 0, 1, 1)
    ResizeGadget(#G_LblPlotThreshold, 0, 0, 1, 1)
    ResizeGadget(#G_PlotThreshold,    0, 0, 1, 1)
    ResizeGadget(#G_PlotInfo,         0, 0, 1, 1)
  EndIf

  Protected plotCanvasY.i = plotBarY + plotBarH + gapY
  Protected plotCanvasH2.i = (clientY + clientH) - pad - plotCanvasY
  If plotCanvasH2 < 0 : plotCanvasH2 = 0 : EndIf
  ResizeGadget(#G_PlotCanvas, plotBarX, plotCanvasY, plotW, plotCanvasH2)

  ; Prepare every surface before allowing Windows to paint the new layout.
  DrawProgressCanvas(uiLastProgressPercent, #True)
  DrawPlotStatusCanvas(lastPlotStatusText, #True)
  DrawDerivedCanvas(uiDerivedCanvas\text, #True)
  DrawOutputInfo(uiOutputCanvas\text, #True)
  If gInSizeMove = 0 Or Not canvasFrame(#G_PlotCanvas)
    gNeedPlotRedraw = 0
    UpdateDistributionPlot()
  EndIf
  EndUiRedrawBatch()
EndProcedure

Procedure ResizeUI()
  ; Compatibility wrapper for existing call sites.
  ApplyLayout()
EndProcedure

Procedure HandleFatal()
  If fatalErrorFlag = 0 Or fatalReported : ProcedureReturn : EndIf
  fatalReported = 1
  Protected msg.s = fatalErrorMessage
  If msg = "" : msg = "Unknown fatal error." : EndIf
  LogLine("FATAL: " + msg)
  MessageRequester("Fatal error", msg, #PB_MessageRequester_Error)
  stopRequested = 1
EndProcedure

; =============================================================================
; Worker pool helpers
; =============================================================================

; Create (or rebuild) the worker pool if needed.
; Returns: 1 = OK, 0 = failed
Procedure.i EnsureWorkerPool(requestedCount.i)
  Protected i.i
  Protected createdCount.i
  Protected nowMs.q, nextUiMs.q

  If requestedCount < 1 : requestedCount = 1 : EndIf
  If requestedCount > #POOL_MAX_THREADS : requestedCount = #POOL_MAX_THREADS : EndIf

  ; Pool already matches the requested size
  If workerPoolCreated And workerPoolThreadCount = requestedCount And poolRunSemaphore And poolGoSemaphore And poolReadyAllSem And poolReadyMutex And poolTicketMutex
    ProcedureReturn 1
  EndIf

  ; Shut down existing pool (if any)
  If workerPoolCreated And poolRunSemaphore

    poolQuitFlag = 1

    ; Wake workers waiting for a run ticket
    For i = 0 To workerPoolThreadCount - 1
      SignalSemaphore(poolRunSemaphore)
    Next

    ; Also wake any workers that might be waiting at the GO barrier
    If poolGoSemaphore
      For i = 0 To workerPoolThreadCount - 1
        SignalSemaphore(poolGoSemaphore)
      Next
    EndIf

    ; Join
    For i = 0 To workerPoolThreadCount - 1
      If workerPoolThreadID(i)
        WaitThread(workerPoolThreadID(i))
        workerPoolThreadID(i) = 0
      EndIf
    Next

    ; Drain barrier semaphores (avoid leftover signals if pool is rebuilt)
    If poolGoSemaphore
      While TrySemaphore(poolGoSemaphore) : Wend
    EndIf
    If poolReadyAllSem
      While TrySemaphore(poolReadyAllSem) : Wend
    EndIf

    poolQuitFlag = 0
    workerPoolCreated = 0
    workerPoolThreadCount = 0
  EndIf

  ; Create semaphore/mutex objects if needed (once)
  If poolRunSemaphore = 0
    poolRunSemaphore = CreateSemaphore(0)
    If poolRunSemaphore = 0
      MessageRequester("Error", "CreateSemaphore() failed (worker pool).", #PB_MessageRequester_Error)
      ProcedureReturn 0
    EndIf
  EndIf

  If poolGoSemaphore = 0
    poolGoSemaphore = CreateSemaphore(0)
    If poolGoSemaphore = 0
      MessageRequester("Error", "CreateSemaphore() failed (pool GO).", #PB_MessageRequester_Error)
      ProcedureReturn 0
    EndIf
  EndIf

  If poolReadyAllSem = 0
    poolReadyAllSem = CreateSemaphore(0)
    If poolReadyAllSem = 0
      MessageRequester("Error", "CreateSemaphore() failed (pool READY).", #PB_MessageRequester_Error)
      ProcedureReturn 0
    EndIf
  EndIf

  If poolReadyMutex = 0
    poolReadyMutex = CreateMutex()
    If poolReadyMutex = 0
      MessageRequester("Error", "CreateMutex() failed (pool READY).", #PB_MessageRequester_Error)
      ProcedureReturn 0
    EndIf
  EndIf

  If poolTicketMutex = 0
    poolTicketMutex = CreateMutex()
    If poolTicketMutex = 0
      MessageRequester("Error", "CreateMutex() failed (worker pool).", #PB_MessageRequester_Error)
      ProcedureReturn 0
    EndIf
  EndIf

  workerPoolThreadCount = requestedCount
  createdCount = 0

  ; Throttled UI updates while building the pool (thread creation can be slow at large counts)
  nowMs = ElapsedMilliseconds()
  nextUiMs = nowMs + 1000

  If IsGadget(#G_PlotInfo)
    DrawPlotStatusCanvas("Creating worker pool... 0 / " + Str(workerPoolThreadCount), #True)
    UpdateWindow_(GadgetID(#G_PlotInfo))
  EndIf

  For i = 0 To workerPoolThreadCount - 1
    workerPoolThreadID(i) = CreateThread(@CoinFlipWorkerLoop(), i)
    If workerPoolThreadID(i) = 0
      MessageRequester("Error", "CreateThread() failed while building the worker pool at thread " + Str(i) + ".", #PB_MessageRequester_Error)
      poolQuitFlag = 1
      ; Wake and join any threads already created.
      For createdCount = 0 To i - 1
        SignalSemaphore(poolRunSemaphore)
      Next
      If poolGoSemaphore
        For createdCount = 0 To i - 1
          SignalSemaphore(poolGoSemaphore)
        Next
      EndIf
      For createdCount = 0 To i - 1
        If workerPoolThreadID(createdCount)
          WaitThread(workerPoolThreadID(createdCount))
          workerPoolThreadID(createdCount) = 0
        EndIf
      Next
      poolQuitFlag = 0
      workerPoolCreated = 0
      workerPoolThreadCount = 0
      ProcedureReturn 0
    EndIf

    If IsGadget(#G_PlotInfo) And ElapsedMilliseconds() >= nextUiMs
      DrawPlotStatusCanvas("Creating worker pool... " + Str(i + 1) + " / " + Str(workerPoolThreadCount), #True)
      nextUiMs = ElapsedMilliseconds() + 1000
      UpdateWindow_(GadgetID(#G_PlotInfo))
    EndIf
  Next

  workerPoolCreated = 1

  If IsGadget(#G_PlotInfo)
    DrawPlotStatusCanvas("Ready", #True)
    UpdateWindow_(GadgetID(#G_PlotInfo))
  EndIf

  ProcedureReturn 1
EndProcedure

; Shut down the worker pool cleanly (used on program exit).
Procedure ShutdownWorkerPool()
  Protected i.i

  If workerPoolCreated And poolRunSemaphore
    poolQuitFlag = 1
    For i = 0 To workerPoolThreadCount - 1
      SignalSemaphore(poolRunSemaphore)
    Next

    ; Also wake any workers that might be waiting at the GO barrier
    If poolGoSemaphore
      For i = 0 To workerPoolThreadCount - 1
        SignalSemaphore(poolGoSemaphore)
      Next
    EndIf
    For i = 0 To workerPoolThreadCount - 1
      If workerPoolThreadID(i)
        WaitThread(workerPoolThreadID(i))
        workerPoolThreadID(i) = 0
      EndIf
    Next

    poolQuitFlag = 0
    workerPoolCreated = 0
    workerPoolThreadCount = 0
  EndIf
EndProcedure

Procedure.i OpenRunOutput(path.s, replace.i, requested.q = 0)
  ; Preflight again after any dialogs. Never count space from an existing
  ; destination since the temporary file and old file must coexist.
  Protected tmp.s = Space(1024), dir.s, ok.i, magic.q = #DATA_MAGIC
  outputFailed = #False : outputIssue = InspectSaveVolume(path, @saveDisk)
  If outputIssue <> "" : ProcedureReturn #False : EndIf
  outputSampleBytes = PreferredWidth(OutputWidthBytes(path), configuredFlipsPerSample, requested)
  outputHeaderBytes = HeaderBytes(outputSampleBytes)
  outputBits = SampleBits(outputSampleBytes, configuredFlipsPerSample)
  Protected maxSamples.q = OutputCapacity(saveDisk\budget, outputSampleBytes, configuredFlipsPerSample)
  If maxSamples < 1 Or requested > maxSamples
    outputIssue = "Insufficient space or file limit exceeded. The destination now allows " + CountText(maxSamples) + " samples."
    ProcedureReturn #False
  EndIf
  If requested > 0 Or ClockPlan(runPlan) : runLimit = MinIntValue(runLimit, maxSamples) : EndIf
  riceCount = 0 : encodedSamples = 0 : encodedBytes = 0
  outputWritten = 0 : outputBytesUsed = 0 : packedPending = 0 : packedWord = 0
  outputReplaceAllowed = replace
  outputTempPath = ""
  dir = GetPathPart(FullOutputPath(path))
  *outputBuffer = AllocateMemory(configuredOutputBufferSizeBytes, #PB_Memory_NoClear)
  If *outputBuffer = 0 : ProcedureReturn #False : EndIf
  If GetTempFileName_(dir, "CFL", 0, @tmp)
    outputTempPath = PeekS(@tmp)
    outputFile = CreateFile(#PB_Any, outputTempPath, #PB_File_NoBuffering)
    If outputFile
      If LCase(GetPathPart(PhysicalSavePath(FileID(outputFile)))) = LCase(saveDisk\folder)
        If outputHeaderBytes = 0 : ProcedureReturn #True : EndIf
        Select outputSampleBytes
          Case 0            : magic = #PACK_MAGIC
          Case #Adaptive    : magic = #RICE_MAGIC
          Case #DirectWords : magic = #WORD_MAGIC
        EndSelect
        If CheckWriteSpace(outputHeaderBytes)
          ok = Bool(WriteQuad(outputFile, magic) And WriteQuad(outputFile, configuredFlipsPerSample))
          If ok And outputSampleBytes <= 0 : ok = WriteQuad(outputFile, 0) : EndIf
          If ok
            outputWritten = outputHeaderBytes
            ProcedureReturn #True
          EndIf
        EndIf
      EndIf
      CloseFile(outputFile)
      outputFile = 0
    EndIf
    DeleteFile(outputTempPath)
  EndIf
  FreeMemory(*outputBuffer)
  *outputBuffer = 0
  ProcedureReturn #False
EndProcedure

Procedure.i CommitRunOutput(samples.q)
  ; No worker can append after this point. The last compact byte is padded
  ; with zero bits. Record the actual count, including a user's early Stop.
  Protected expected.q = SavedBytes(samples, outputBits, outputHeaderBytes)
  Protected flags.i = $8, tail.i = (packedPending + 7) / 8
  If outputSampleBytes < 0 And Not outputFailed And Not fatalErrorFlag
    If riceCount : AppendRiceBlock(@riceRemainder(), riceCount) : riceCount = 0 : EndIf
    expected = encodedBytes + outputHeaderBytes
    If samples <> encodedSamples Or expected > MaxFileBytes(samples, outputSampleBytes, configuredFlipsPerSample)
      outputFailed = #True
    EndIf
  EndIf
  If samples <= 0 Or expected < 0 Or expected > saveDisk\budget Or fatalErrorFlag
    outputFailed = #True
  EndIf
  If tail And Not outputFailed
    If outputBytesUsed + tail > configuredOutputBufferSizeBytes : FlushBuffer() : EndIf
    CopyMemory(@packedWord, *outputBuffer + outputBytesUsed, tail)
    outputBytesUsed + tail
  EndIf
  FlushBuffer()
  If outputWritten <> expected : outputFailed = #True : EndIf
  If Not outputFailed And outputSampleBytes <= 0
    FileSeek(outputFile, 16)
    If Loc(outputFile) <> 16 Or Not WriteQuad(outputFile, samples) : outputFailed = #True : EndIf
  EndIf
  If Not outputFailed And Not FlushFileBuffers_(FileID(outputFile)) : outputFailed = #True : EndIf
  If Not CloseFile(outputFile) : outputFailed = #True : EndIf
  outputFile = 0
  FreeMemory(*outputBuffer)
  *outputBuffer = 0
  If outputReplaceAllowed : flags | $1 : EndIf
  If outputFailed Or FileSize(outputTempPath) <> expected
    DeleteFile(outputTempPath)
    ProcedureReturn #False
  EndIf
  If Not MoveFileEx_(outputTempPath, outputFilePath, flags)
    LogLine("Could not publish data. Recover the completed file from " + outputTempPath)
    ProcedureReturn #False
  EndIf
  ProcedureReturn #True
EndProcedure

Procedure.s ValidateSettings()
  Protected bufferMiB.q = ParseIntQFromGadget(#G_BufferMiB, -1)
  Protected threshold.q = ParseIntQFromGadget(#G_PlotThreshold, -1)
  Protected custom.q = ParseIntQFromGadget(#G_CustomThreads, -1)
  Protected required.q, memory.MEMORYSTATUSEX
  configuredInstancesPerWorkBlock = ParseIntQFromGadget(#G_Instances, -1)
  configuredWorkBlocksPerThread = ParseIntQFromGadget(#G_Runs, -1)
  configuredFlipsPerSample = ParseIntQFromGadget(#G_Flips, -1)
  configuredLocalBatchSamples = ParseIntQFromGadget(#G_LocalBatch, -1)
  configuredBinomialCltK = ParseIntQFromGadget(#G_BinomK, -1)
  configuredSamplerMode = SelectedSampler()
  configuredBinomialMethod = GetGadgetState(#G_BinomMethod)
  configuredKernelPolicy = GetGadgetState(#G_ForceKernel)
  isFileOutputEnabled = GetGadgetState(#G_SaveToFile)
  runPlan = SelectedPlan()
  If measureRequested
    runPlan = #PlanTest
    isFileOutputEnabled = 0
  EndIf
  configuredThreadPolicy = GetGadgetState(#G_ThreadPolicy)
  workerThreadCount = ResolveThreadCount(configuredThreadPolicy, custom, configuredSamplerMode)
  If configuredThreadPolicy = 2 And workerThreadCount <> custom
    ProcedureReturn "Enter 1 to " + Str(#POOL_MAX_THREADS) + " threads."
  EndIf
  If configuredLocalBatchSamples < 1 Or configuredLocalBatchSamples > 65535
    ProcedureReturn "Enter 1 to 65,535 local samples."
  EndIf
  If threshold < 0 Or threshold > 65535 : ProcedureReturn "Enter a threshold from 0 to 65,535." : EndIf
  If configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod = 2 And (configuredBinomialCltK < 1 Or configuredBinomialCltK > 1000000)
    ProcedureReturn "Enter a CLT K from 1 to 1,000,000."
  EndIf
  ; A large K can otherwise delay the first live reading by a minute.
  ; Keep the entered batch size as a ceiling. Never split a sample.
  If configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod = 2
    configuredLocalBatchSamples = MinIntValue(configuredLocalBatchSamples, 1000000 / configuredBinomialCltK)
  EndIf
  SyncOutputFormat()
  outputFilePath = SelectedOutputPath()
  configuredOutputBufferSizeBytes = 0
  If isFileOutputEnabled
    If bufferMiB < 1 Or bufferMiB > 2048 : ProcedureReturn "Enter an output buffer from 1 to 2,048 MiB." : EndIf
    If OutputFormatIndex(outputFilePath) < 0
      ProcedureReturn "Choose .cfcomp, .cf16, .cfdata or .data."
    EndIf
    SetGadgetText(#G_OutputPath, outputFilePath)
    configuredOutputBufferSizeBytes = bufferMiB * 1048576
  EndIf
  If configuredFlipsPerSample < 1 Or configuredFlipsPerSample > #MAX_FLIPS
    ProcedureReturn "Enter 1 to 2,147,483,647 flips per sample."
  EndIf
  If configuredInstancesPerWorkBlock < 1 Or configuredInstancesPerWorkBlock >= #MAX_COUNT
    ProcedureReturn "Check the samples per block in Basic."
  EndIf
  Protected unused.q, width.i = OutputWidthBytes(outputFilePath), space.q, storageIssue.s
  runSpeedKey = SpeedKey(workerThreadCount, configuredFlipsPerSample, isFileOutputEnabled)
  runDuration = 0 : runUntilUTC = 0 : runForecast = 0
  If ClockPlan(runPlan)
    runDuration = PlanSeconds(runPlan)
    If runPlan = #PlanUntil
      runUntilUTC = StopDateUTC()
      If runDuration < 1 : ProcedureReturn "Choose a valid future date and local time." : EndIf
    EndIf
    If runDuration < 1 : ProcedureReturn "Enter a positive whole duration up to 100 years." : EndIf
    runForecast = ForecastSamples(MeasuredSpeed(workerThreadCount, configuredFlipsPerSample, isFileOutputEnabled, runDuration), runDuration)
    If runForecast = 0 And isFileOutputEnabled
      ; Use the no-output measurement as a conservative size estimate.
      runForecast = ForecastSamples(MeasuredSpeed(workerThreadCount, configuredFlipsPerSample, 0, runDuration), runDuration)
    EndIf
    If runForecast < 0 : ProcedureReturn "The estimated sample count is too large. Shorten the run." : EndIf
    totalSamplesPlanned = runForecast
    runLimit = #MAX_COUNT - 1
  Else
    totalSamplesPlanned = FixedSamples(workerThreadCount, configuredInstancesPerWorkBlock, configuredWorkBlocksPerThread, configuredFlipsPerSample, @unused)
    If totalSamplesPlanned < 1 Or totalSamplesPlanned >= #MAX_COUNT
      ProcedureReturn "Use whole numbers and allow at least one complete sample. The sample count must fit in 64 bits."
    EndIf
    runLimit = totalSamplesPlanned
  EndIf
  ; The rate below is used for ETA and the expected finish count only.
  ; The real average, live rate, timer and sample counts remain independent.
  If ClockPlan(runPlan)
    runPrediction = runForecast * 1.0 / runDuration
  Else
    runPrediction = MeasuredSpeed(workerThreadCount, configuredFlipsPerSample, isFileOutputEnabled, 0, totalSamplesPlanned)
  EndIf
  ; Fixed workloads must fit in full. A timed workload also gets a hard
  ; limit shared by the workers, even when its estimate is unavailable.
  If isFileOutputEnabled
    storageIssue = InspectSaveVolume(outputFilePath, @saveDisk)
    If storageIssue <> "" : ProcedureReturn storageIssue : EndIf
    outputFilePath = FullOutputPath(outputFilePath)
    width = PreferredWidth(width, configuredFlipsPerSample, totalSamplesPlanned)
    space = OutputCapacity(saveDisk\budget, width, configuredFlipsPerSample)
    If space < 1 Or totalSamplesPlanned > space
      ProcedureReturn "The planned file exceeds the save limit." + #LF$ + SaveLimitDetails(@saveDisk, width, configuredFlipsPerSample, totalSamplesPlanned) + #LF$ +
                      "Reduce the run, choose another drive or turn off sample saving."
    EndIf
    runLimit = MinIntValue(runLimit, space)
  EndIf
  required = configuredOutputBufferSizeBytes
  If isFileOutputEnabled
    required + workerThreadCount * configuredLocalBatchSamples * SizeOf(Long)
  EndIf
  If GetGadgetState(#G_LiveGraph)
    required + workerThreadCount * (configuredLocalBatchSamples * SizeOf(Unicode) + #PRIVATE_BINS * SizeOf(Long))
  Else
    required + workerThreadCount * FinalBinCount(configuredFlipsPerSample) * SizeOf(Quad)
  EndIf
  If configuredSamplerMode = #MODE_BUFFERED
    required + workerThreadCount * ((configuredFlipsPerSample + 63) / 64) * SizeOf(Quad)
  ElseIf configuredSamplerMode = #MODE_BINOMIAL And
         (((configuredBinomialMethod = 0 Or configuredBinomialMethod = #METHOD_ASM) And configuredFlipsPerSample > #SMALL_BINOMIAL) Or
          (configuredBinomialMethod = 3 And configuredFlipsPerSample >= 20))
    If btpeLogFactN <> configuredFlipsPerSample : required + (configuredFlipsPerSample + 1) * 8 : EndIf
  EndIf
  memory\dwLength = SizeOf(MEMORYSTATUSEX)
  If GlobalMemoryStatusEx_(@memory) And required > memory\ullAvailPhys / 2
    ProcedureReturn "The requested buffers exceed half of currently free memory. Reduce the workload or thread count."
  EndIf
  ProcedureReturn ""
EndProcedure

Procedure.d SecondsLeft(elapsedMs.d)
  Protected seconds.d = runDuration - elapsedMs / 1000.0
  If runPlan = #PlanUntil : seconds = runUntilUTC - DateUTC() : EndIf
  If seconds < 0 : seconds = 0 : EndIf
  ProcedureReturn seconds
EndProcedure

; The GUI can be busy drawing, resizing or showing a menu. Keep the clock
; independent and use the same clean sample boundary as the Stop button.
Procedure WatchClock(dummy.i)
  Protected ticks.q
  While Not cancelClock And Not stopRequested
    QueryPerformanceCounter_(@ticks)
    If SecondsLeft(WorkerElapsedMs(ticks)) <= 0
      If Not stopRequested
        timerFinished = #True
        stopRequested = 1
      EndIf
      Break
    EndIf
    Delay(10)
  Wend
EndProcedure

Procedure StartSimulation()
  Protected baseRandomSeed.q
  Protected i.i
  Protected issue.s, allowReplace.i, ready.i = #True
  Protected plannedFlips.d
  Protected kernelName.s

  If simulationIsRunning
    ProcedureReturn
  EndIf

  stopRequested = 0 : timerFinished = 0 : cancelClock = 0
  fatalReported = 0
  fatalErrorFlag = 0
  outputFailed = 0
  runEndTicks = 0
  QueryPerformanceFrequency_(@runTickFrequency)
  fatalErrorMessage = ""
  workerThreadsFinished = 0

  resetAfterStop = 0
  issue = ValidateSettings()
  If issue <> ""
    MessageRequester("Check settings", issue, #PB_MessageRequester_Warning)
    ProcedureReturn
  EndIf
  If isFileOutputEnabled
    Protected saveWidth.i = OutputWidthBytes(outputFilePath)
    saveWidth = PreferredWidth(saveWidth, configuredFlipsPerSample, totalSamplesPlanned)
    Protected plannedBytes.q = MaxFileBytes(totalSamplesPlanned, saveWidth, configuredFlipsPerSample)
    Protected warning.s
    If ClockPlan(runPlan) And runForecast = 0
      warning = "File size unknown. A timed run may use the entire save allowance."
    ElseIf plannedBytes >= 1073741824 Or plannedBytes > saveDisk\budget / 4
      warning = "File size for the planned sample count is at most " + CountText(plannedBytes) + " bytes."
      If saveWidth < 0
        warning + #LF$ + "Typical size is " + DisplayFileSize(TypicalFileBytes(totalSamplesPlanned, saveWidth, configuredFlipsPerSample)) + "."
      EndIf
      If ClockPlan(runPlan) : warning + #LF$ + "A timed run may produce more samples." : EndIf
    EndIf
    If warning <> ""
      warning + #LF$ + SaveLimitDetails(@saveDisk, saveWidth, configuredFlipsPerSample) + #LF$ + "Start saving?"
      If MessageRequester("Check disk space", warning, #PB_MessageRequester_YesNo | #PB_MessageRequester_Warning | #MB_DEFBUTTON2) <> #PB_MessageRequester_Yes
        ProcedureReturn
      EndIf
    EndIf
  EndIf
  If isFileOutputEnabled And FileSize(outputFilePath) >= 0
    If MessageRequester("Replace saved data?", "Replace this file when the run finishes?" + #LF$ + outputFilePath,
                        #PB_MessageRequester_YesNo | #PB_MessageRequester_Warning) <> #PB_MessageRequester_Yes
      ProcedureReturn
    EndIf
    allowReplace = #True
  EndIf

  ; Ensure worker pool matches the requested thread count before starting
  If EnsureWorkerPool(workerThreadCount) = 0
    FatalError("Failed to create worker pool (" + Str(workerThreadCount) + " threads).")
    ProcedureReturn
  EndIf

  workerThreadsTotal = workerThreadCount
  ; Pre-compute sigma and a rough 'expected max' for this many samples
  sigmaHeads = Sqr(configuredFlipsPerSample * 0.25)
  expectedMaxSigmaMean = 0 : expectedMaxSigmaP05 = 0 : expectedMaxSigmaP95 = 0
  If totalSamplesPlanned > 0
    EstimateMaximum(totalSamplesPlanned, configuredFlipsPerSample, @expectedMaxSigmaMean,
                    @expectedMaxSigmaP05, @expectedMaxSigmaP95)
  EndIf
  expectedMaxDeviationMeanHeads = expectedMaxSigmaMean * sigmaHeads
  expectedMaxDeviationP05Heads   = expectedMaxSigmaP05 * sigmaHeads
  expectedMaxDeviationP95Heads   = expectedMaxSigmaP95 * sigmaHeads

  ; CLT method has bounded tails: Z is bounded by +/-sqrt(3*K)
  If configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod = 2
    sigmaTailCap = Sqr(3.0 * configuredBinomialCltK)
  Else
    sigmaTailCap = 0.0
  EndIf


  ; Reset shared progress
  completedWorkBlockCount = 0
  totalSamplesWritten = 0
  maxDeviationAbsoluteOverall = 0
  maxDeviationPercentOverall = 0.0
  flipsPerMillisecond = 0.0
  liveFlipsPerMillisecond = -1.0
  estimatedSecondsRemaining = -1.0
  nextThroughputLogMillis = 0
  ResetLiveRates()
  progressPercent = 0

  ; Plot / distribution stats:
  ; - Live graph enabled: start fresh for the current run (clear old plot + loaded-file flag).
  ; - Live graph disabled: retain the faded frame until the final tally.
  liveGraphEnabled = GetGadgetState(#G_LiveGraph)
  runLiveGraphEnabled = liveGraphEnabled

  ; Mutex
  If ioMutex = 0
    ioMutex = CreateMutex()
  EndIf
  If fileMutex = 0 : fileMutex = CreateMutex() : EndIf
  If ioMutex = 0 Or fileMutex = 0
    MessageRequester("Error", "Cannot initialize worker locks.", #PB_MessageRequester_Error)
    ProcedureReturn
  EndIf

  ; Kernel detection
  SetKernelModeFromForce()
  If kernelSelectionWarning <> ""
    LogLine(kernelSelectionWarning)
  EndIf

  ; Resolve the seed before any worker can read its state. Stream assignment
  ; depends on the logical worker index and never on thread scheduling order.
  If configuredSamplerMode <> #MODE_BUFFERED And selectedRunSeed >= 0
    baseRandomSeed = selectedRunSeed
  ElseIf OpenCryptRandom()
    baseRandomSeed = (CryptRandom($7FFFFFFF) << 32) + CryptRandom($7FFFFFFF)
    CloseCryptRandom()
  Else
    QueryPerformanceCounter_(@baseRandomSeed)
    baseRandomSeed = Mix64(baseRandomSeed ! Date()) & #MAX_COUNT
  EndIf

  If configuredSamplerMode = #MODE_BIT
    SeedBitStreams(baseRandomSeed, workerThreadCount)
  ElseIf configuredSamplerMode = #MODE_BUFFERED
    RandomSeed(baseRandomSeed & $7FFFFFFF)
  EndIf

  For i = 0 To workerThreadCount - 1
    perThreadRngState(i) = InitThreadRngState(baseRandomSeed, i)
    BinomialPartner(i) = Mix64(perThreadRngState(i) ! $A0761D6478BD642F)
  Next

  ; Pre-init exact binomial engines (one-time tables for this n)
  If configuredSamplerMode = #MODE_BINOMIAL
    Select configuredBinomialMethod
      Case 0, #METHOD_ASM
        ready = InitBinomialHalf_BTPE(configuredFlipsPerSample)
      Case 1
        InitBinomialHalf_BTRD(configuredFlipsPerSample)
      Case 3
        ready = InitBinomialHalf_CPython(configuredFlipsPerSample)
    EndSelect
  EndIf

  If Not ready
    MessageRequester("Error", "Unable to allocate the factorial table.", #PB_MessageRequester_Error)
    ProcedureReturn
  EndIf
  If isFileOutputEnabled And Not OpenRunOutput(outputFilePath, allowReplace, totalSamplesPlanned)
    If outputIssue = "" : outputIssue = "Cannot create temporary output. Check the destination and buffer size." : EndIf
    MessageRequester("Check output", outputIssue, #PB_MessageRequester_Warning)
    ProcedureReturn
  EndIf
  gAwaitingFirstPlot = runLiveGraphEnabled
  loadedDataIsActive = 0
  loadedDataFilePath = ""
  ResetDeviationStats()
  plotHalfStep = Bool(configuredFlipsPerSample & 1) * 0.5

  ; Start
  simulationIsRunning = 1
  ; Boost only the event loop during a run. Leave process priority unchanged.
  previousUiPriority = GetThreadPriority_(GetCurrentThread_())
  If previousUiPriority >= #THREAD_PRIORITY_LOWEST And previousUiPriority < #THREAD_PRIORITY_ABOVE_NORMAL
    uiPriorityRaised = SetThreadPriority_(GetCurrentThread_(), #THREAD_PRIORITY_ABOVE_NORMAL)
  EndIf
  ApplyRunControlUI(#True)
  SetPlotStatusLine("Running", 0, -1.0, -1.0, -1.0, 0, 0.0, 0.0, #True)
  DrawProgressCanvas(0, #True)
  LogLine("---- Run " + #ProgramVersion$ + " ----")
  LogLine("System: " + ShortLogText(GetWindowsVersionString(), 80))
  LogLine("CPU: " + ShortLogText(GetCpuBrandString(), 80))
  plannedFlips = 1.0 * totalSamplesPlanned * configuredFlipsPerSample
  If ClockPlan(runPlan)
    Select runPlan
      Case #PlanTest
        LogLine("Speed test: 2 seconds without file output")
        SetPlanHint("Testing speed...")
      Case #PlanUntil
        LogLine("Stop at: " + FormatDate("%yyyy-%mm-%dd %hh:%ii:%ss", ConvertDate(runUntilUTC, #PB_Date_LocalTime)) + " local time")
      Case #PlanDuration
        LogLine("Duration: " + FormatDuration(runDuration))
    EndSelect
    If runForecast > 0 And runPlan <> #PlanTest
      LogLine("Estimate: " + CountText(runForecast) + " samples | " + FormatNamedCoinFlips(plannedFlips))
    EndIf
    If isFileOutputEnabled : LogLine("Disk limit: " + CountText(runLimit) + " samples") : EndIf
    LogLine("Settings: " + CountText(configuredFlipsPerSample) + " cf/sample | threads " + Str(workerThreadCount))
  Else
    LogLine("Plan: " + CountText(totalSamplesPlanned) + " samples | " +
            FormatNumber(configuredFlipsPerSample, 0, ".", ",") + " cf/sample | threads " + Str(workerThreadCount))
    LogLine("Plan cf: " + FlipText(totalSamplesPlanned, configuredFlipsPerSample) + " | " + FormatNamedCoinFlips(plannedFlips))
  EndIf
  Protected blockText.s
  If runPlan = #PlanBlocks Or (runPlan = #PlanTotal And autoGoal)
    blockText = CountText(configuredWorkBlocksPerThread) + " blocks/worker | "
  EndIf
  LogLine("Work: " + blockText + CountText(configuredInstancesPerWorkBlock) + " samples/block | batch " + CountText(configuredLocalBatchSamples))

  If isFileOutputEnabled
    LogLine("Output: " + GetFilePart(outputFilePath) + " | " + FormatSummary(outputSampleBytes, configuredFlipsPerSample))
    LogLine("Storage: " + saveDisk\fs + " | limit " + CountText(saveDisk\budget) + " bytes | reserve " + DisplayFileSize(saveDisk\reserve))
    If outputSampleBytes = 2
      LogLine(".data | two bytes per sample | unsigned little-endian | no header | range 0 to 65,535")
    EndIf
  Else
    LogLine("Output: off")
  EndIf
  If runLiveGraphEnabled
    LogLine("Graph: selected")
  Else
    LogLine("Graph: not selected")
  EndIf

  If sigmaHeads > 0.0 And Not ClockPlan(runPlan)
    If expectedMaxSigmaMean > 0.0
      LogLine("Stats: 1 sigma = " + FormatSD(sigmaHeads) + " heads | est. max " +
              FormatNumber(expectedMaxDeviationMeanHeads, 0, ".", ",") + " | est. 90% range " +
              DeviationText(expectedMaxDeviationP05Heads) + " to " + DeviationText(expectedMaxDeviationP95Heads) + " heads")
    Else
      LogLine("Stats: 1 sigma = " + FormatSD(sigmaHeads) + " heads")
    EndIf
  EndIf

  If configuredSamplerMode <> #MODE_BUFFERED
    LogLine("Seed: " + Str(baseRandomSeed))
  Else
    LogLine("Seed: RandomData has no replay seed")
  EndIf
  If configuredSamplerMode <> #MODE_BINOMIAL
    ; BIT-EXACT: generate random bits and count heads (real flip simulation)
    Select activeKernelSupportLevel
      Case 4 : kernelName = "AVX-512 VPOPCNTQ"
      Case 3 : kernelName = "AVX2 popcount"
      Case 2 : kernelName = "AVX popcount"
      Case 1 : kernelName = "POPCNT"
      Default: kernelName = "SWAR"
    EndSelect
    If configuredSamplerMode = #MODE_BIT
      LogLine("Mode: BIT-EXACT | " + kernelName + " xoshiro256++" + kernelSelectionSuffix)
    Else
      LogLine("Mode: BIT-EXACT | " + kernelName + " RandomData" + kernelSelectionSuffix)
    EndIf
  Else
    ; BINOMIAL: sample number of heads directly (no bitstreams)
    Select configuredBinomialMethod
      Case 0
        LogLine("Mode: BINOMIAL | BTPE exact")
      Case #METHOD_ASM
        LogLine("Mode: BINOMIAL | BTPE x64 assembly")
      Case 1
        LogLine("Mode: BINOMIAL | BTRD exact")
      Case 2
        If sigmaTailCap > 0.0
          LogLine("Mode: BINOMIAL | CLT K=" + Str(configuredBinomialCltK) + " | tail cap +/-" + FormatSD(sigmaTailCap) + sigmaUnit)
        Else
          LogLine("Mode: BINOMIAL | CLT K=" + Str(configuredBinomialCltK))
        EndIf
      Case 3
        LogLine("Mode: BINOMIAL | CPython exact")
      Default
        LogLine("Mode: BINOMIAL | BTPE exact")
    EndSelect
  EndIf

  Protected runBound.i = SamplerHeadBound(configuredFlipsPerSample, configuredSamplerMode, configuredBinomialMethod, configuredBinomialCltK)
  If configuredPlotThreshold > runBound
    LogLine("Sampler range: " + RangeText(runBound, configuredPlotThreshold))
  ElseIf configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod <> 2
    LogLine("Sampler range: " + RangeText(runBound, configuredPlotThreshold) + " | 52-bit random inputs")
  EndIf

  ; ---------------------------------------------------------------------------
  ; Accurate start timing (barrier):
  ; 1) Wake exactly poolActiveThreadCount workers on poolRunSemaphore
  ; 2) Each worker arms at the start line and increments poolReadyCount
  ; 3) When all are armed, main thread captures runStartTicks
  ; 4) Main thread signals poolGoSemaphore to release the hot loops
  ; ---------------------------------------------------------------------------

  poolActiveThreadCount = workerThreadCount

  ; Drain barrier semaphores (safety: avoid leftover signals).
  If poolGoSemaphore
    While TrySemaphore(poolGoSemaphore) : Wend
  EndIf
  If poolReadyAllSem
    While TrySemaphore(poolReadyAllSem) : Wend
  EndIf

  ; Reset ticket + barrier counters
  LockMutex(poolTicketMutex)
  poolRunTicket = 0
  UnlockMutex(poolTicketMutex)

  LockMutex(poolReadyMutex)
  poolReadyCount = 0
  UnlockMutex(poolReadyMutex)

  If IsGadget(#G_PlotInfo)
    SetPlotStatusLine("Starting workers", 0, -1.0, -1.0, -1.0, -1, 0.0, 0.0, #True)
    UpdateWindow_(GadgetID(#G_PlotInfo))
  EndIf

  ; Wake exactly the number of workers that will participate in this run
  For i = 0 To workerThreadCount - 1
    SignalSemaphore(poolRunSemaphore)
  Next

  ; Wait until all participating workers are armed at the start line
  WaitSemaphore(poolReadyAllSem)

  ; Timestamp as close as possible to actual compute start
  QueryPerformanceCounter_(@runStartTicks)
  If ClockPlan(runPlan)
    If runPlan = #PlanUntil : runDuration = MaxIntValue(1, runUntilUTC - DateUTC()) : EndIf
    If SecondsLeft(0) <= 0
      FatalError("Stop time passed before the workers could start.")
    Else
      stopClockThread = CreateThread(@WatchClock(), 0)
      If stopClockThread
        ; Let a brief clock check run even when all cores are busy.
        ThreadPriority(stopClockThread, 17)
      Else
        FatalError("Unable to start the timer.")
      EndIf
    EndIf
  EndIf
  nextThroughputLogMillis = #LOG_THROUGHPUT_INTERVAL_MS

  ; Release all armed workers simultaneously
  For i = 0 To workerThreadCount - 1
    SignalSemaphore(poolGoSemaphore)
  Next

  If IsGadget(#G_PlotInfo)
    SetPlotStatusLine("Running", 0, -1.0, -1.0, -1.0, -1, 0.0, 0.0, #True)
  EndIf
EndProcedure

; Histogram frequencies are sufficient for the final statistics. The
; saturated display bin has already contributed exact values above.
Procedure FinishHistogram()
  Protected i.i, distance.d
  For i = 0 To 65534
    If plotFrequency(i)
      distance = i + plotHalfStep
      MergeDeviationStats(plotFrequency(i), distance, 0.0, distance)
    EndIf
  Next
EndProcedure

Procedure FinalizeSimulation()
  Protected fileSize.q
  Protected elapsed.d, finish.s = "Finished", finalProgress.i, duration.s
  Protected totalSamples.q
  Protected zFinal.d
  Protected totalFlips.d, timed.i = ClockPlan(runPlan)
  Protected avgFlipsPerMs.d

  If simulationIsRunning = 0
    ProcedureReturn
  EndIf

  If stopClockThread
    cancelClock = 1
    WaitThread(stopClockThread)
    stopClockThread = 0
  EndIf
  If uiPriorityRaised
    SetThreadPriority_(GetCurrentThread_(), previousUiPriority)
    uiPriorityRaised = #False
  EndIf
  LockMutex(ioMutex)
  totalSamples = totalSamplesWritten
  Protected plannedSamples.q = totalSamplesPlanned
  elapsed = WorkerElapsedMs(runEndTicks)
  UnlockMutex(ioMutex)
  If elapsed <= 0 : elapsed = 0.001 : EndIf
  duration = FormatNumber(elapsed, 0, ".", ",") + " ms"
  If elapsed < 0.5
    duration = "<1 ms"
  ElseIf elapsed >= 1000
    duration = FormatDuration(elapsed / 1000.0) + " (" + duration + ")"
  EndIf
  If Not timed And Not stopRequested And totalSamples <> plannedSamples
    FatalError("Actual sample count differs from the run plan.")
  EndIf
  If isFileOutputEnabled And outputFile
    If CommitRunOutput(totalSamples)
      fileSize = outputWritten
    ElseIf totalSamples > 0 And fatalErrorFlag = 0
      If outputIssue = "" : outputIssue = "Could not save complete output." : EndIf
      FatalError(outputIssue + " The destination was left unchanged.")
    EndIf
  EndIf
  If fatalErrorFlag : HandleFatal() : EndIf
  If timed
    If timerFinished
      finalProgress = 100
    Else
      finalProgress = MaxIntValue(0, MinIntValue(99, Int(100.0 * (1.0 - SecondsLeft(elapsed) / runDuration))))
    EndIf
    LogLine("Completed: " + CountText(totalSamples) + " samples | " + CountText(configuredFlipsPerSample) + " cf/sample | threads " + Str(workerThreadCount))
    LogLine("Stats: 1 sigma = " + FormatSD(sigmaHeads) + " heads")
    If totalSamples = runLimit And Not timerFinished : LogLine("Stopped at the sample or disk space limit.") : EndIf
  Else
    finalProgress = Int(100.0 * totalSamples / plannedSamples)
  EndIf
  totalFlips = 1.0 * totalSamples * configuredFlipsPerSample
  avgFlipsPerMs = RateCfMs(totalSamples, configuredFlipsPerSample, elapsed)
  If sigmaHeads > 0.0
    zFinal = maxDeviationAbsoluteOverall / sigmaHeads
  Else
    zFinal = 0.0
  EndIf

  If fatalErrorFlag
    finish = "Failed"
    LogLine("Finished: failed | elapsed " + duration)
  ElseIf (timed And Not timerFinished) Or (Not timed And totalSamples < plannedSamples)
    finish = "Stopped"
    LogLine("Finished: stopped early | elapsed " + duration)
  ElseIf runPlan = #PlanTest
    finish = "Speed test"
    LogLine("Finished: speed test | elapsed " + duration)
  Else
    LogLine("Finished: complete | elapsed " + duration)
  EndIf
  If timed Or totalSamples <> plannedSamples
    If Not timed : LogLine("Done: " + CountText(totalSamples) + " / " + CountText(plannedSamples) + " samples") : EndIf
    LogLine("Done cf: " + FlipText(totalSamples, configuredFlipsPerSample) + " | " + FormatNamedCoinFlips(totalFlips))
  EndIf

  Protected maxLine.s = "Result: max " + DeviationText(maxDeviationAbsoluteOverall) + " heads | " + WholePercent(maxDeviationPercentOverall)
  If maxDeviationPercentOverall > 0 And maxDeviationPercentOverall < 1
    maxLine + " (" + FormatNumber(maxDeviationPercentOverall * 10000.0, 0, ".", ",") + " ppm)"
  EndIf
  If sigmaHeads > 0.0
    maxLine + " | " + FormatSD(zFinal) + sigmaUnit
  EndIf
  LogLine(maxLine)
  ; Samples/s is directly comparable between bit generators and samplers.
  ; In Binomial mode cf/ms describes an equivalent workload.
  Protected speedText.s = "Speed: " + FormatCfMs(avgFlipsPerMs)
  If configuredSamplerMode = #MODE_BINOMIAL : speedText + " equivalent" : EndIf
  LogLine(speedText + " | " + FormatNamedCoinFlipRate(avgFlipsPerMs))
  LogLine("Rate: " + FormatNumber(totalSamples * 1000.0 / elapsed, 0, ".", ",") + " samples/s")

  If sigmaHeads > 0.0
    If configuredSamplerMode = #MODE_BINOMIAL And configuredBinomialMethod = 2 And sigmaTailCap > 0.0
      LogLine(CltLimitText(configuredFlipsPerSample, configuredBinomialCltK, configuredPlotThreshold))
    EndIf
  EndIf

  If isFileOutputEnabled And fileSize > 0
    LogLine("Output: " + GetFilePart(outputFilePath) + " | " + DisplayFileSize(fileSize) + " | " + CountText(fileSize) + " bytes")
    If outputSampleBytes = 2 : LogLine(RawDataResult(configuredFlipsPerSample, maxDeviationAbsoluteOverall)) : EndIf
  EndIf

  RecordRunSpeed(runSpeedKey, totalSamples, elapsed, Bool(runPlan = #PlanTest),
                 Bool(timerFinished Or (Not timed And totalSamples = plannedSamples)), Bool(fatalErrorFlag Or outputFailed))
  If Not fatalErrorFlag And Not outputFailed And totalSamples > 0
    If runPlan = #PlanTest And timerFinished
      LogLine("Estimated sustained rate: " + CountText(Int(PredictedRate(runSpeedKey, 60.0) + 0.5)) + " samples/s")
    ElseIf elapsed >= #MIN_LEARNING_SECONDS * 1000 And runPlan <> #PlanTest
      LogLine("Updated sustained rate: " + CountText(Int(PredictedRate(runSpeedKey, 60.0) + 0.5)) + " samples/s")
    EndIf
  EndIf
  If Not runLiveGraphEnabled And Not fatalErrorFlag
    FinishHistogram()
  EndIf
  simulationIsRunning = 0
  gAwaitingFirstPlot = #False
  If isFileOutputEnabled And fileSize > 0
    ; Do not reuse the previous output as an implicit overwrite target.
    SetGadgetText(#G_OutputPath, GetDefaultOutputFilePath())
    ; Refresh once the controls are enabled again.
  EndIf
  nextThroughputLogMillis = 0

  progressPercent = finalProgress
  uiLastProgressPercent = finalProgress
  DrawProgressCanvas(finalProgress, #True)
  SetPlotStatusLine(finish, finalProgress, -1.0, avgFlipsPerMs, -1.0, maxDeviationAbsoluteOverall, maxDeviationPercentOverall, zFinal, #True)

  ; Final redraw of the distribution plot.
  ; The caption distinguishes a retained plot from the completed run.
  UpdateDistributionPlot()
  ; Both display modes now publish complete results on the final draw.
  If totalSamples > 0 And deviationStatsCount = totalSamples And Not fatalErrorFlag
    Protected spread.d
    If deviationStatsM2 > 0.0 : spread = Sqr(deviationStatsM2 / totalSamples) : EndIf
    LogLine("Absolute deviation: mean " + FormatNumber(deviationStatsMean, 0, ".", ",") +
            " heads | SD " + FormatSD(spread) + " | at or above " +
            FormatNumber(configuredPlotThreshold, 0, ".", ",") + " heads: " +
            CountText(deviationStatsCountAtOrAboveThreshold) + " samples")
  EndIf

  If totalSamples > 0 And Not fatalErrorFlag And runPlan <> #PlanTest
    LogFairComparison(configuredFlipsPerSample, totalSamples, maxDeviationAbsoluteOverall,
                      configuredPlotThreshold, elapsed, Bool(Not timerFinished And (timed Or totalSamples < plannedSamples)))
  EndIf

  ApplyRunControlUI(#False)
  UpdateDerivedInfo()

  ; If user requested reset while stopping, apply it now (after threads have joined)
  If resetAfterStop
    resetAfterStop = 0
    ResetToDefaults()
  EndIf

  ; If the user clicked the window close button while running and confirmed quit,
  ; close the window now that the run has been safely finalized.
  If quitAfterStop
    quitAfterStop = 0
    ; Some PureBasic versions require PostEvent() to be called with the full 5-parameter signature.
    ; Keep it explicit for maximum compatibility.
    PostEvent(#PB_Event_CloseWindow, #WinMain, 0, 0, 0)
  EndIf
EndProcedure

Procedure StopSimulation()
  If simulationIsRunning
    If stopRequested : ProcedureReturn : EndIf
    stopRequested = 1
    lastPlotStatusText = "Stopping after the current sample..."
    DrawPlotStatusCanvas(lastPlotStatusText, #True)
    LogLine("Stop requested. Finishing current samples.")
  EndIf
EndProcedure

Procedure CommitNumericInput(gadget.i)
  If simulationIsRunning
    ProcedureReturn
  EndIf

  Select gadget
    Case #G_CustomThreads
      If GetGadgetState(#G_ThreadPolicy) = 2
        ApplyThreadUIRules()
        UpdateDerivedInfo()
        UpdateDistributionPlot()
        UpdateWindow_(GadgetID(#G_PlotCanvas))
        If EnsureWorkerPool(workerThreadCount) = 0
          MessageRequester("Error", "Failed to create worker pool (" + Str(workerThreadCount) + " threads).", #PB_MessageRequester_Error)
        EndIf
      EndIf

    Case #G_PlotThreshold
      ApplyPlotUIRules()

    Case #G_Instances, #G_Runs, #G_Flips, #G_BufferMiB, #G_LocalBatch, #G_BinomK
      UpdateDerivedInfo()
  EndSelect
EndProcedure

Procedure BuildGUI()
  ; Also initialise the default palette when tests skip the preferences file.
  SetPalette(gTheme)
  ; Create the main window and all gadgets.
  ;
  ; Layout Guide:
  ;   Edit the constants in the "Layout Guide (GUI)" section near the top.

  gBaseTitle = "Coinflip    /    Coin toss simulator     " + #ProgramVersion$
  Protected winW_PB.i = UiScaleXInt(#WIN_W)
  Protected winH_PB.i = UiScaleYInt(#WIN_H)
  Protected winFlags.i = #PB_Window_SystemMenu | #PB_Window_MinimizeGadget | #PB_Window_SizeGadget | #PB_Window_MaximizeGadget | #PB_Window_Invisible
  If OpenWindow(#WinMain, 0, 0, winW_PB, winH_PB, gBaseTitle, winFlags) = 0
    MessageRequester("Coinflip", "Could not create the main window.", #PB_MessageRequester_Error)
    End
  EndIf
  EnableStableChildRedrawHwnd(WindowID(#WinMain))
  SetWindowCallback(@MainWinCB(), #WinMain)
  SetWindowPos_(WindowID(#WinMain), 0, 0, 0, 0, 0, #SWP_FRAMECHANGED | #SWP_NOSIZE | #SWP_NOMOVE | #SWP_NOZORDER | #SWP_NOACTIVATE)

  ApplyMainWindowScaleBounds()
  ; Set the restored rectangle while hidden, then maximize while hidden before
  ; the first layout. Windows then chooses the correct monitor/work-area
  ; placement without showing a normal-size startup frame.
  SetMainWindowStartupFrame(winW_PB, winH_PB)
  UpdateMainWindowTitle()
  BuildMenuBar()
  BuildPopupMenus()
  EnsureUiFontsForScale()

  ; Create gadgets (positions will be set by ApplyLayout()).
  Protected initialInnerW_PB.i = GetScaledMinimumContentWidth()
  Protected initialInnerH_PB.i = winH_PB
  ScrollAreaGadget(#G_MainScroll, 0, 0, 1, 1, initialInnerW_PB, initialInnerH_PB, 16)
  EnableStableChildRedrawHwnd(GadgetID(#G_MainScroll))
  SetWindowColor(#WinMain, uiBackdrop)
  Protected panel.i
  For panel = #G_PanelWork To #G_PanelPlot
    CanvasGadget(panel, 0, 0, 1, 1)
    EnableStableChildRedrawHwnd(GadgetID(panel))
  Next

  ButtonGadget(#G_Start, 0, 0, 1, 1, "Start")
  ButtonGadget(#G_Stop,  0, 0, 1, 1, "Stop")
  ButtonGadget(#G_Reset, 0, 0, 1, 1, "Reset")
  DisableGadget(#G_Stop, #True)

  CheckBoxGadget(#G_LiveGraph, 0, 0, 1, 1, "Live graph")
  StyleCheckBox(#G_LiveGraph)
  SetGadgetState(#G_LiveGraph, #DEFAULT_LIVE_GRAPH)
  ButtonGadget(#G_LoadData, 0, 0, 1, 1, "Load data...")
  TextGadget(#G_LblPlotThreshold, 0, 0, 1, 1, "Threshold")
  StringGadget(#G_PlotThreshold, 0, 0, 1, 1, Str(configuredPlotThreshold))
  CanvasGadget(#G_PlotInfo, 0, 0, 1, 1)

  ; Column 1 gadgets
  TextGadget(#G_LblSettings, 0, 0, 1, 1, "Simulation settings")
  StringGadget(#G_Instances, 0, 0, 1, 1, Str(#INSTANCES_TO_SIMULATE))
  TextGadget(#G_LblInstances, 0, 0, 1, 1, "Samples per block")

  StringGadget(#G_Runs, 0, 0, 1, 1, Str(#SIMULATION_RUNS))
  TextGadget(#G_LblRuns, 0, 0, 1, 1, "Blocks per worker")

  StringGadget(#G_Flips, 0, 0, 1, 1, Str(#FLIPS_NEEDED))
  TextGadget(#G_LblFlips, 0, 0, 1, 1, "Flips per sample")

  StringGadget(#G_BufferMiB, 0, 0, 1, 1, "100")
  TextGadget(#G_LblBufferMiB, 0, 0, 1, 1, "Output buffer (MiB)")

  StringGadget(#G_LocalBatch, 0, 0, 1, 1, Str(#LOCAL_BATCH_SAMPLES))
  TextGadget(#G_LblLocalBatch, 0, 0, 1, 1, "Batch size")
  ; The planner and Basic share four rows. The button names the view
  ; that will open when clicked.
  ButtonGadget(#G_PlanToggle, 0, 0, 1, 1, "Basic")
  TextGadget(#G_PlanLabel, 0, 0, 1, 1, "Run by")
  ComboBoxGadget(#G_PlanMode, 0, 0, 1, 1)
  AddGadgetItem(#G_PlanMode, -1, "Total coin flips")
  AddGadgetItem(#G_PlanMode, -1, "Duration")
  AddGadgetItem(#G_PlanMode, -1, "Stop at date and time")
  SetGadgetState(#G_PlanMode, #PlanTotal)
  ButtonGadget(#G_PlanLess, 0, 0, 1, 1, "")
  StringGadget(#G_FlipGoal, 0, 0, 1, 1, "", #ES_CENTER)
  StringGadget(#G_Duration, 0, 0, 1, 1, "1", #ES_CENTER)
  ButtonGadget(#G_PlanMore, 0, 0, 1, 1, "")
  ComboBoxGadget(#G_Unit, 0, 0, 1, 1)
  AddGadgetItem(#G_Unit, -1, "Seconds")
  AddGadgetItem(#G_Unit, -1, "Minutes")
  AddGadgetItem(#G_Unit, -1, "Hours")
  AddGadgetItem(#G_Unit, -1, "Days")
  AddGadgetItem(#G_Unit, -1, "Months")
  AddGadgetItem(#G_Unit, -1, "Years")
  SetGadgetState(#G_Unit, 1)
  Protected nextHour.q = Date() + 3600
  DateGadget(#G_StopDay, 0, 0, 1, 1, "%yyyy-%mm-%dd", nextHour)
  DateGadget(#G_StopTime, 0, 0, 1, 1, "%hh:%ii:%ss", nextHour, #PB_Date_UpDown)
  TextGadget(#G_Estimate, 0, 0, 1, 1, "", #PB_Text_Center)
  SetWindowLongPtr_(GadgetID(#G_Estimate), #GWL_STYLE, GetWindowLongPtr_(GadgetID(#G_Estimate), #GWL_STYLE) | #SS_CENTERIMAGE)
  ButtonGadget(#G_TestSpeed, 0, 0, 1, 1, "Test speed")
  RefreshPlanControls()
  GadgetToolTip(#G_PlanToggle, "Basic shows blocks and batch size. Advanced shows totals and time settings.")
  GadgetToolTip(#G_FlipGoal, "Total coin flips. Only complete samples count. The actual total is shown below.")
  GadgetToolTip(#G_TestSpeed, "Run a two-second sample on this PC. Updates the log and live graph without writing a file.")
  GadgetToolTip(#G_Estimate, "Estimates learn from matching runs of 30 seconds or more on this PC. Speed tests leave out disk writes.")
  GadgetToolTip(#G_StopTime, "Stop at this local time on the selected date. Use the 24-hour clock.")
  GadgetToolTip(#G_StopDay, "Local finish date. Press Start to run until this date and time.")

  TextGadget(#G_LblSamplerHeader, 0, 0, 1, 1, "Sampler")
  ComboBoxGadget(#G_SamplerMode, 0, 0, 1, 1)
  ClearGadgetItems(#G_SamplerMode)
  AddGadgetItem(#G_SamplerMode, -1, "Bit-Exact")
  AddGadgetItem(#G_SamplerMode, -1, "Binomial")
  SetGadgetState(#G_SamplerMode, #SAMPLER_MODE)

  TextGadget(#G_LblBinomHeader, 0, 0, 1, 1, "Method")
  ComboBoxGadget(#G_BinomMethod, 0, 0, 1, 1)

  SyncConfigurationSelectionCache()

  StringGadget(#G_BinomK, 0, 0, 1, 1, Str(#BINOMIAL_CLT_K))
  TextGadget(#G_LblBinomK, 0, 0, 1, 1, "CLT draws (K)")

  ; Column 2 gadgets
  TextGadget(#G_LblKernelHeader, 0, 0, 1, 1, "Kernel")
  ComboBoxGadget(#G_ForceKernel, 0, 0, 1, 1)
  ClearGadgetItems(#G_ForceKernel)
  AddGadgetItem(#G_ForceKernel, -1, "SWAR (portable)")
  AddGadgetItem(#G_ForceKernel, -1, "POPCNT")
  AddGadgetItem(#G_ForceKernel, -1, "AVX (128-bit PSHUFB)")
  AddGadgetItem(#G_ForceKernel, -1, "AVX2 (256-bit PSHUFB)")
  AddGadgetItem(#G_ForceKernel, -1, "AVX-512 VPOPCNTQ")
  AddGadgetItem(#G_ForceKernel, -1, "Auto-detect")
  SetGadgetState(#G_ForceKernel, #FORCE_KERNEL)
  TextGadget(#G_CltLimit, 0, 0, 1, 1, "", #PB_Text_Center | #SS_CENTERIMAGE)
  GadgetToolTip(#G_CltLimit, "Upper bound in displayed heads for the chosen method and sample size. A value within the bound may still be very rare. CLT is approximate.")

  TextGadget(#G_LblOutputHeader, 0, 0, 1, 1, "File output")
  CheckBoxGadget(#G_SaveToFile, 0, 0, 1, 1, "Save sample data")
  StyleCheckBox(#G_SaveToFile)
  ComboBoxGadget(#G_OutputFormat, 0, 0, 1, 1)
  AddGadgetItem(#G_OutputFormat, -1, OutputExtension(#OutputCompact))
  AddGadgetItem(#G_OutputFormat, -1, OutputExtension(#OutputWords))
  AddGadgetItem(#G_OutputFormat, -1, OutputExtension(#OutputExact))
  AddGadgetItem(#G_OutputFormat, -1, OutputExtension(#OutputLegacy))
  SetGadgetState(#G_OutputFormat, #OutputCompact)

  StringGadget(#G_OutputPath, 0, 0, 1, 1, GetDefaultOutputFilePath())
  ButtonGadget(#G_BrowsePath, 0, 0, 1, 1, "...")

  TextGadget(#G_LblThreadHeader, 0, 0, 1, 1, "Worker policy")
  ComboBoxGadget(#G_ThreadPolicy, 0, 0, 1, 1)
  ClearGadgetItems(#G_ThreadPolicy)
  AddGadgetItem(#G_ThreadPolicy, -1, "Logical CPUs squared")
  AddGadgetItem(#G_ThreadPolicy, -1, "Logical CPUs")
  AddGadgetItem(#G_ThreadPolicy, -1, "Custom")
  AddGadgetItem(#G_ThreadPolicy, #THREAD_POLICY_1024, "1,024 workers")
  AddGadgetItem(#G_ThreadPolicy, #THREAD_POLICY_AUTO, "Automatic by sampler")
  SetGadgetState(#G_ThreadPolicy, #THREAD_POLICY_AUTO)

  StringGadget(#G_CustomThreads, 0, 0, 1, 1, "")
  TextGadget(#G_LblCustomThreads, 0, 0, 1, 1, "Workers")
  DisableGadget(#G_CustomThreads, #True)

  CanvasGadget(#G_Derived, 0, 0, 1, 1)

  CanvasGadget(#G_OutputInfo, 0, 0, 1, 1)

  CanvasGadget(#G_Progress, 0, 0, 1, 1)

  ; Log panel
  TextGadget(#G_LblLogHeader, 0, 0, 1, 1, "Run log")
  ButtonGadget(#G_LoadLog, 0, 0, 1, 1, "Load")
  ButtonGadget(#G_SaveLog, 0, 0, 1, 1, "Save")
  CheckBoxGadget(#G_AppendFiles, 0, 0, 1, 1, "Append")
  StyleCheckBox(#G_AppendFiles)
  SetGadgetState(#G_AppendFiles, gAppendLogExports)
  ButtonGadget(#G_AnalyseLog, 0, 0, 1, 1, "Analyse")
  ButtonGadget(#G_ClearLog, 0, 0, 1, 1, "Clear")
  ButtonGadget(#G_CopyLog,  0, 0, 1, 1, "Copy")
  EditorGadget(#G_Log, 0, 0, 1, 1, #PB_Editor_ReadOnly)

  ; Subclass the RichEdit behind EditorGadget so right-click reliably shows a context menu.
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    ; Soft wrap long log lines on narrow monitors. Saved lines remain intact.
    SendMessage_(GadgetID(#G_Log), #MSG_EM_SETTARGETDEVICE, 0, 0)
    gLogOldProc = SetWindowLongPtr_(GadgetID(#G_Log), #GWL_WNDPROC, @LogWndProc())
  CompilerEndIf

  ; Plot
  CanvasGadget(#G_PlotCanvas, 0, 0, 1, 1)

  ; Keep native editing, keyboard navigation and focus indicators. Change
  ; only the alignment of the numeric Windows edit controls.
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    Protected edit.i, editHwnd.i
    For edit = #G_MainScroll To #G_LblLogHeader
      Select edit
        Case #G_Instances, #G_Runs, #G_Flips, #G_BufferMiB, #G_LocalBatch, #G_BinomK, #G_CustomThreads, #G_PlotThreshold
          editHwnd = GadgetID(edit)
          SetWindowLongPtr_(editHwnd, #GWL_STYLE, GetWindowLongPtr_(editHwnd, #GWL_STYLE) | #ES_RIGHT)
      EndSelect
    Next
  CompilerEndIf
  SubclassCommitEditGadgets()

  EnsureUiFontsForScale()

  CloseGadgetList()
  InstallCanvasFrames()

  ; Timers / UI rules
  AddWindowTimer(#WinMain, #TIMER_UI, #TIMER_UI_MS)
  AddWindowTimer(#WinMain, #TIMER_PLOT, #TIMER_PLOT_MS)

  ApplyConfigurationUIRules()

  ; Reveal only after Windows has applied the maximized client size. The first
  ; hidden maximize can leave PB's client-size values at the restored size, so
  ; maximize again after reveal while redraw is suspended, then layout once from
  ; the real maximized client rectangle.
  BeginUiRedrawBatch()
  SetWindowState(#WinMain, #PB_Window_Maximize)
  HideWindow(#WinMain, #False)
  SetWindowState(#WinMain, #PB_Window_Maximize)
  ApplyLayout()
  UpdateDerivedInfo()
  SetPlotStatusLine("Ready", 0, -1.0, -1.0, -1.0, -1, 0.0, 0.0, #True)
  ApplyPlotUIRules()
  LoadEmbeddedDeviationData()
  EndUiRedrawBatch()

  ; Tooltips
  GadgetToolTip(#G_Instances, "Samples in each block. Press Enter or leave the field to update totals.")
  GadgetToolTip(#G_Runs, "Blocks assigned to each worker. Press Enter or leave the field to update totals.")
  GadgetToolTip(#G_Flips, "Flips per sample (n). Press Enter or leave the field to update totals.")
  GadgetToolTip(#G_BufferMiB, "Output writer buffer size in MiB. Press Enter or leave the field to commit.")
  GadgetToolTip(#G_LocalBatch, "Samples a worker processes before progress updates. Press Enter or leave the field to commit.")
  GadgetToolTip(#G_SamplerMode, "Binomial samples the heads count. Bit-Exact generates and counts individual bits.")
  GadgetToolTip(#G_BinomK, "Uniform draws per sample. More draws take longer. Use an exact method for rare results.")
  GadgetToolTip(#G_ForceKernel, "BIT-EXACT kernel policy (ignored when BINOMIAL).")
  GadgetToolTip(#G_SaveToFile, "Write sample distances to a file. Check the size and save limit below.")
  GadgetToolTip(#G_OutputFormat, "Choose a format. Click the panel below for details.")
  GadgetToolTip(#G_OutputPath, "Output file path (used when Save sample data is enabled).")
  GadgetToolTip(#G_BrowsePath, "Choose output file location.")
  GadgetToolTip(#G_ThreadPolicy, "Automatic uses logical CPUs for xoshiro256++, 10 times that count for RandomData and its square for binomial (up to 4,096). Manual choices stay selected.")
  GadgetToolTip(#G_CustomThreads, "Custom thread count. Press Enter or leave the field to rebuild the worker pool.")
  GadgetToolTip(#G_Derived, "Counts include complete samples only. Timed estimates use the speed measured on this PC.")
  GadgetToolTip(#G_OutputInfo, "Enable sample saving to check the estimated size and the destination limit.")
  GadgetToolTip(#G_Start, "Start the simulation.")
  GadgetToolTip(#G_Stop, "Request a graceful stop.")
  GadgetToolTip(#G_Reset, "Reset to defaults. If running, it will stop first, then reset.")
  GadgetToolTip(#G_Progress, "Overall progress (percent complete).")
  GadgetToolTip(#G_LoadLog, "Load a saved log text file into the log window.")
  GadgetToolTip(#G_SaveLog, "Save the current log to a text file.")
  GadgetToolTip(#G_AppendFiles, "When selected, log saves append to existing text files instead of replacing them.")
  GadgetToolTip(#G_AnalyseLog, "Compare speeds by method and check the latest complete run against fair flips.")
  GadgetToolTip(#G_ClearLog, "Clear the log window.")
  GadgetToolTip(#G_CopyLog, "Copy log to the clipboard.")
  GadgetToolTip(#G_Log, "Run log and progress messages.")
  GadgetToolTip(#G_LiveGraph, "Show live results. When off, the graph stays faded and updates once at the end.")
  GadgetToolTip(#G_LoadData, "Load .cfcomp, .cf16, .cfpack, .cfdata or raw .data without changing the output path.")
  GadgetToolTip(#G_PlotThreshold, "Distance from halfway, in either direction. See Help > User manual for the study's two counts.")
  GadgetToolTip(#G_PlotInfo, "Average covers the run so far. Live smooths recent updates. Binomial rates count equivalent flips.")

EndProcedure

InitDpiScale()
LoadViewPreference()
InitSpeedHistory()
BuildGUI()


While WindowEvent() : Wend

; Create the worker pool at startup sized to the current thread policy
If EnsureWorkerPool(workerThreadCount) = 0
  MessageRequester("Error", "Failed to create worker pool (" + Str(workerThreadCount) + " threads).", #PB_MessageRequester_Error)
  End
EndIf

; 'Protected' is only valid inside procedures. Use Define in main scope.
Define ev.i

Repeat
  ev = WaitWindowEvent()
  If HandleViewerEvent(ev) : Continue : EndIf
  Select ev

    Case #PB_Event_CloseWindow
      If simulationIsRunning
        If MessageRequester("Quit", "Simulation is running. Stop and exit?", #PB_MessageRequester_YesNo | #PB_MessageRequester_Warning) = #PB_MessageRequester_Yes
          quitAfterStop = 1
          StopSimulation()
          Continue
        Else
          Continue
        EndIf
      Else
        Break
      EndIf

    Case #EventRefreshDpi
      ApplyMainWindowScaleBounds()
      ApplyLayout()


    Case #PB_Event_SizeWindow
      ApplyLayout()
      UpdateMainWindowTitle()


    Case #PB_Event_Timer
  ; Fast UI timer: updates the numbers (progress, ETA, throughput).
  If EventTimer() = #TIMER_UI And simulationIsRunning
    Define snapshotTicks.q
    Define currentProgress.i = uiLastProgressPercent
    Define currentEta.d = estimatedSecondsRemaining
    Define currentThroughput.d = flipsPerMillisecond
    Define currentLiveThroughput.d = liveFlipsPerMillisecond
    Define currentMaxDeviation.d, currentMaxPct.d
    Define currentSamples.q
    Define currentFinished.i
    Define plannedSamples.q
    Define remainingSamples.q
    Define elapsedMs.d
    Define zNow.d
    Define haveFreshStats.i = 0

    ; Keep UI responsive under heavy worker contention: skip this tick if mutex is busy.
    If TryLockMutex(ioMutex)
      currentSamples = totalSamplesWritten
      currentMaxDeviation = maxDeviationAbsoluteOverall
      currentMaxPct = maxDeviationPercentOverall
      currentFinished = workerThreadsFinished
      If currentFinished >= workerThreadsTotal
        snapshotTicks = runEndTicks
      Else
        QueryPerformanceCounter_(@snapshotTicks)
      EndIf
      UnlockMutex(ioMutex)

      plannedSamples = totalSamplesPlanned
      If plannedSamples < 1 : plannedSamples = 1 : EndIf

      elapsedMs = WorkerElapsedMs(snapshotTicks)

      ReadLiveRates(currentSamples, configuredFlipsPerSample, elapsedMs, @currentThroughput, @currentLiveThroughput)
      currentEta = -1.0
      Define projectedRate.d = currentThroughput * 1000.0 / configuredFlipsPerSample
      If runPrediction > 0 And elapsedMs < #MIN_LEARNING_SECONDS * 1000
        ; Gradually replace the prior estimate with observations from this run.
        projectedRate = runPrediction + (projectedRate - runPrediction) * elapsedMs / (#MIN_LEARNING_SECONDS * 1000.0)
      EndIf
      If ClockPlan(runPlan)
        currentEta = SecondsLeft(elapsedMs)
        currentProgress = MaxIntValue(0, MinIntValue(99, Int(100.0 * (1.0 - currentEta / runDuration))))
        If runPlan <> #PlanTest And currentThroughput > 0 And lastPlanRefresh <> DateUTC()
          lastPlanRefresh = DateUTC()
          SetPlanHint("~ " + FormatNamedNumber((currentSamples + projectedRate * currentEta) * configuredFlipsPerSample) + " flips")
        EndIf
      Else
        currentProgress = MinIntValue(100, Int((100.0 * currentSamples) / plannedSamples))
        If projectedRate > 0.0
          remainingSamples = MaxIntValue(0, plannedSamples - currentSamples)
          currentEta = remainingSamples / projectedRate
        EndIf
      EndIf

      progressPercent = currentProgress
      flipsPerMillisecond = currentThroughput
      liveFlipsPerMillisecond = currentLiveThroughput
      estimatedSecondsRemaining = currentEta
      uiLastProgressPercent = currentProgress
      haveFreshStats = 1
    EndIf

    If gInSizeMove
      DrawProgressCanvas(uiLastProgressPercent)
    Else
      If haveFreshStats
        DrawProgressCanvas(uiLastProgressPercent)

        ; Take the first available batch on the fast UI tick. If the merge
        ; lock is busy, retry next tick. FinalizeSimulation handles short runs.
        If gAwaitingFirstPlot And currentSamples > 0 And currentFinished < workerThreadsTotal
          UpdateDistributionPlot()
        EndIf

        If sigmaHeads > 0.0
          zNow = currentMaxDeviation / sigmaHeads
        Else
          zNow = 0.0
        EndIf

        If Not stopRequested
          SetPlotStatusLine("Running", currentProgress, currentEta, currentThroughput, currentLiveThroughput, currentMaxDeviation, currentMaxPct, zNow)
        EndIf
      Else
        ; Mutex busy: keep last known UI values (no stalls).
        DrawProgressCanvas(uiLastProgressPercent)
      EndIf
    EndIf

    If haveFreshStats
      MaybeLogPeriodicThroughput(elapsedMs, currentProgress, currentEta, currentThroughput, currentLiveThroughput, currentSamples, currentMaxDeviation)
    EndIf

    If fatalErrorFlag
      HandleFatal()
    EndIf

    If haveFreshStats And currentFinished >= workerThreadsTotal
      FinalizeSimulation()
    EndIf
  EndIf

  ; While stopped, refresh threshold-driven plot state as user types (no Enter required).
  If EventTimer() = #TIMER_UI And simulationIsRunning = 0
    If SelectedPlan() = #PlanUntil And lastPlanRefresh <> DateUTC()
      lastPlanRefresh = DateUTC()
      UpdateDerivedInfo()
    EndIf
    Define thresholdText.s = GetGadgetText(#G_PlotThreshold)
    If thresholdText <> lastPlotThresholdText
      lastPlotThresholdText = thresholdText

      Define pendingThreshold.q = ParseIntQFromString(thresholdText, -1)
      If pendingThreshold >= 0 And pendingThreshold <= 65535
        If pendingThreshold <> configuredPlotThreshold
          configuredPlotThreshold = pendingThreshold
          UpdateSamplerLimit()
          UpdateDistributionPlot()
        EndIf
      EndIf
    EndIf
  EndIf

  ; Regular curve updates after the first live frame.
  If EventTimer() = #TIMER_PLOT
    If gInSizeMove = 0
      If gNeedPlotRedraw
        gNeedPlotRedraw = 0
        UpdateDistributionPlot()
      ElseIf simulationIsRunning And liveGraphEnabled
        UpdateDistributionPlot()
      EndIf
    EndIf
  EndIf
    Case #PB_Event_Menu
      Select EventMenu()
        Case #Menu_OpenRun
          ShowMenuBelow(#G_MenuRun, #MENU_RUN)
        Case #Menu_OpenView
          ShowMenuBelow(#G_MenuView, #MENU_VIEW)
        Case #Menu_OpenTheme
          ShowMenuBelow(#G_MenuTheme, #MENU_THEME)
        Case #Menu_ThemeTeal To #Menu_ThemePeach
          ApplyTheme(EventMenu() - #Menu_ThemeTeal)
        Case #Menu_OpenHelp
          ShowMenuBelow(#G_MenuHelp, #MENU_HELP)
        Case #Menu_ViewFit
          fitWindow = Bool(Not fitWindow)
          ApplyViewScale(gViewScalePct)
        Case #Menu_HelpPaper
          OpenInstalledTextFile("Bartos-2025-350757-flips.pdf", "The 350,757 flips study")
        Case #Menu_RunStart
          StartSimulation()
        Case #Menu_RunStop
          StopSimulation()
        Case #Menu_RunReset
          RequestReset()
        Case #Menu_RunSeed
          ChooseRunSeed()
        Case #Menu_ViewScale50
          ApplyViewScale(50)
        Case #Menu_ViewScale75
          ApplyViewScale(75)
        Case #Menu_ViewScale100
          ApplyViewScale(100)
        Case #Menu_ViewScale125
          ApplyViewScale(125)
        Case #Menu_ViewScale150
          ApplyViewScale(150)
        Case #Menu_HelpManual
          OpenUserManual()
        Case #Menu_HelpReadme
          OpenReadme()
        Case #Menu_HelpLicense
          OpenLicense()
        Case #Menu_HelpThirdParty
          OpenThirdPartyNotices()
        Case #Menu_HelpAbout
          ShowAbout()
        Case #Menu_LogCopy
          CopyLogSelectionOrAll()
      EndSelect

    Case #PB_Event_Gadget
      Select EventGadget()
        Case #G_MenuRun
          ShowMenuBelow(#G_MenuRun, #MENU_RUN)
        Case #G_MenuView
          ShowMenuBelow(#G_MenuView, #MENU_VIEW)
        Case #G_MenuTheme
          ShowMenuBelow(#G_MenuTheme, #MENU_THEME)
        Case #G_MenuHelp
          ShowMenuBelow(#G_MenuHelp, #MENU_HELP)
        Case #G_Minimize
          SetWindowState(#WinMain, #PB_Window_Minimize)
        Case #G_Maximize
          If IsZoomed_(WindowID(#WinMain))
            SetWindowState(#WinMain, #PB_Window_Normal)
          Else
            SetWindowState(#WinMain, #PB_Window_Maximize)
          EndIf
        Case #G_CloseMain
          PostEvent(#PB_Event_CloseWindow, #WinMain, 0, 0, 0)
        Case #G_PlanToggle
          If Not simulationIsRunning
            BeginUiRedrawBatch()
            advancedPlan = Bool(Not advancedPlan)
            RefreshPlanControls()
            UpdateDerivedInfo()
            EndUiRedrawBatch()
          EndIf
        Case #G_PlanMode
          If Not simulationIsRunning And EventType() = #PB_EventType_Change
            BeginUiRedrawBatch()
            RefreshPlanControls()
            ApplyLayout()
            UpdateDerivedInfo()
            EndUiRedrawBatch()
          EndIf
        Case #G_Duration, #G_Unit, #G_StopDay, #G_StopTime, #G_ForceKernel
          If EventType() = #PB_EventType_Change : UpdateDerivedInfo() : EndIf
        Case #G_FlipGoal
          If EventType() = #PB_EventType_Change And Not updatingPlan And Not simulationIsRunning
            If GetGadgetText(#G_FlipGoal) <> lastAutoGoal : autoGoal = #False : EndIf
            UpdateDerivedInfo()
          EndIf
        Case #G_PlanLess, #G_PlanMore
          StepPlan(2 * Bool(EventGadget() = #G_PlanMore) - 1)
          UpdateDerivedInfo()
        Case #G_TestSpeed
          If Not simulationIsRunning
            measureRequested = #True
            StartSimulation()
            measureRequested = #False
          EndIf
        Case #G_Start
          StartSimulation()

        Case #G_Stop
          StopSimulation()

        Case #G_Reset
          RequestReset()

        Case #G_AnalyseLog
          ShowLogAnalysis()

        Case #G_LoadLog
          LoadLogFromFile()

        Case #G_SaveLog
          SaveLogToFile()

        Case #G_AppendFiles
          SetAppendLogExports(GetGadgetState(#G_AppendFiles), #G_AppendFiles)

        Case #G_ClearLog
          ClearLogUI()

        Case #G_CopyLog
          CopyLogToClipboard()

        Case #G_Log
          ; Right-click opens a small context menu (Copy).
          If EventType() = #PB_EventType_RightClick
            DisplayPopupMenu(1, WindowID(#WinMain))
          EndIf
        Case #G_OutputFormat
          If EventType() = #PB_EventType_Change And Not simulationIsRunning
            ApplyOutputFormat()
            UpdateDerivedInfo()
          EndIf

        Case #G_BrowsePath
          Define pick.s = SelectedOutputPath()
          Define fn.s = SaveFileRequester("Select output file", pick, "Automatic lossless (*.cfcomp)|*.cfcomp|16-bit lossless (*.cf16)|*.cf16|32-bit exact (*.cfdata)|*.cfdata|Raw 16-bit (*.data)|*.data", GetGadgetState(#G_OutputFormat))
          If fn <> ""
            SetGadgetText(#G_OutputPath, OutputDialogPath(fn, pick, SelectedFilePattern()))
            UpdateDerivedInfo()
          EndIf

        Case #G_SamplerMode
          HandleConfigurationComboChange(#G_SamplerMode, EventType())

        Case #G_BinomMethod
          HandleConfigurationComboChange(#G_BinomMethod, EventType())

        Case #G_ThreadPolicy
          If simulationIsRunning : Continue : EndIf
          ApplyThreadUIRules()
          UpdateDerivedInfo()
          If simulationIsRunning = 0
            ; Render plot first, then adjust the worker pool to the chosen policy.
            UpdateDistributionPlot()
            UpdateWindow_(GadgetID(#G_PlotCanvas))
            If EnsureWorkerPool(workerThreadCount) = 0
              MessageRequester("Error", "Failed to create worker pool (" + Str(workerThreadCount) + " threads).", #PB_MessageRequester_Error)
            EndIf
          EndIf

        Case #G_CustomThreads
          If IsCommitEditEvent(EventType(), EventData())
            CommitNumericInput(#G_CustomThreads)
          EndIf

        Case #G_PlotThreshold
          If IsCommitEditEvent(EventType(), EventData())
            CommitNumericInput(#G_PlotThreshold)
          EndIf

        Case #G_Instances, #G_Runs, #G_Flips, #G_BufferMiB, #G_LocalBatch, #G_BinomK
          If Not simulationIsRunning And EventType() = #PB_EventType_Change
            If advancedPlan And (EventGadget() = #G_Instances Or EventGadget() = #G_Runs)
              autoGoal = #True
              lastAutoGoal = GetGadgetText(#G_FlipGoal)
            EndIf
            UpdateDerivedInfo()
          EndIf
          If IsCommitEditEvent(EventType(), EventData())
            CommitNumericInput(EventGadget())
          EndIf

        Case #G_OutputInfo
          If EventType() = #PB_EventType_LeftClick And Not simulationIsRunning
            Define chosenPath.s = SelectedOutputPath(), detailDisk.SaveVolume, detailText.s
            Define detailFlips.q = ParseIntQFromGadget(#G_Flips, 1)
            Define detailWidth.i = PreferredWidth(OutputWidthBytes(chosenPath), detailFlips, uiSaveSamples)
            detailText = FormatDetails(detailWidth, detailFlips)
            If GetGadgetState(#G_SaveToFile)
              Define diskError.s = InspectSaveVolume(chosenPath, @detailDisk)
              If diskError = "" : diskError = SaveLimitDetails(@detailDisk, detailWidth, detailFlips, uiSaveSamples) : EndIf
              detailText + #LF$ + #LF$ + diskError
            EndIf
            MessageRequester("File format and limits", detailText, #PB_MessageRequester_Info)
            UpdateDerivedInfo()
          EndIf
        Case #G_OutputPath
          If EventType() = #PB_EventType_Change : UpdateDerivedInfo() : EndIf

        Case #G_SaveToFile
          ApplySaveUIRules()
          UpdateDerivedInfo()

        Case #G_LiveGraph
          ; Toggle live plot updates:
          ; - ON  : collect stats and redraw every #PLOT_UPDATE_INTERVAL_MS
          ; - OFF : fade during work and publish the final sample statistics once
          ApplyPlotUIRules()
          UpdateDerivedInfo()

        Case #G_LoadData
          If simulationIsRunning = 0
            Define fnLoad.s = OpenFileRequester("Load data file", GetGadgetText(#G_OutputPath), "Coinflip data|*.cfcomp;*.cf16;*.cfpack;*.cfdata;*.data", 0)
            If fnLoad <> "" : LoadDeviationDataFile(fnLoad) : EndIf
          EndIf

        Default
          UpdateDerivedInfo()
      EndSelect

    Case #EventThreadFinished
      If simulationIsRunning
        LockMutex(ioMutex)
        currentFinished = workerThreadsFinished
        UnlockMutex(ioMutex)
        If currentFinished >= workerThreadsTotal : FinalizeSimulation() : EndIf
      EndIf

    Case #EventFatal
      HandleFatal()

    Case #EventEditCommit
      CommitNumericInput(EventData())

  EndSelect

ForEver

ShutdownWorkerPool()
CloseTextViewer()
End
; IDE Options = PureBasic 6.50 (Windows - x64)
; CursorPosition = 0
; FirstLine = 0
; Optimizer
; EnableAsm
; EnableThread
; DPIAware
; EnableXP
; UseIcon = Noto_Emoji_Coin.ico
; DisableDebugger
; EnablePurifier
