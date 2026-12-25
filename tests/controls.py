"""Exercise Coinflip's real seed dialog, speed table and fair-coin log."""
from pathlib import Path
from tempfile import TemporaryDirectory
from benchmark import build, execute, replace_once
from planner import driver as planner


def driver():
    code = planner().split('If ProgramParameter(0) = "measure"')[0]
    code = code.replace('  HideWindow(panelTool\\win, #False)', '  ; Hidden for tests')
    # Inspect the rendered second line for every measurement, including
    # filtered pages and weighted rates. The column header supplies cf/ms.
    code = replace_once(code, "Global panelTool.CoinTool", "Global panelTool.CoinTool\nGlobal compactLabels.i")
    code = replace_once(code, '  DrawText(leftX, top + (height - TextHeight(label)) / 2, label, colour)', r'''
  If panelTool\kind = #ToolSpeeds And x = 565 And h = 22
    If label <> FormatNamedNumber(speedRows()\flipsPerMs)
      PrintN("Wrong compact cf/ms label " + label)
      End 92
    EndIf
    compactLabels + 1
  EndIf
  If TextWidth(label) > width Or TextHeight(label) > height Or leftX < 0 Or top < 0 Or leftX+TextWidth(label)>OutputWidth() Or top+height>OutputHeight()
    PrintN("Label too large " + label + " "+Str(TextWidth(label))+" / "+Str(width))
    End 91
  EndIf
  DrawText(leftX, top + (height - TextHeight(label)) / 2, label, colour)''')
    return code + r'''
Procedure CheckControl(id.i)
  Protected w.i = GadgetWidth(id), h.i = GadgetHeight(id)
  Verify(Bool(GadgetX(id)>=0 And GadgetY(id)>=0 And GadgetX(id)+w<=GadgetWidth(panelTool\canvas) And GadgetY(id)+h<=GadgetHeight(panelTool\canvas)), "control bounds")
  Verify(Bool(CaptionWidth(panelTool\body,GetGadgetText(id)) + 6 <= w), "caption "+GetGadgetText(id))
EndProcedure

Procedure ClickTool(id.i, action.i = #PB_EventType_LeftClick)
  Protected ev.i, found.i
  PostEvent(#PB_Event_Gadget,panelTool\win,id,action)
  Repeat
    ev=WindowEvent()
    If Not ev : Break : EndIf
    If ev=#PB_Event_Gadget And EventGadget()=id : found=1 : EndIf
    HandleCoinTool(ev)
  Until Not panelTool\win
  Verify(found,"event delivered")
EndProcedure

Define zoom.i, n.i, j.i, k.i, value.s, draft.s, text.s, report.s
Verify(Bool(GetGadgetState(#G_BinomMethod)=#METHOD_ASM And selectedRunSeed=-1),"startup")
configuredSamplerMode=#MODE_BINOMIAL : configuredBinomialMethod=#METHOD_ASM
LogFairComparison(350757,115200000000,2091.5,2658,306217.2322,0)
text=GetGadgetText(#G_Log)
PrintN(text)
Verify(Bool(FindString(text,"1 in 3.566 quintillion") And FindString(text,"1 in 30.96 million") And FindString(text,"300 years") And FindString(text,"208 years") And FindString(text,"63.2%")), "long run")
Verify(Bool(MedianHitSamples(1)=1 And MedianHitSamples(0.5)=1 And MedianHitSamples(0.25)=3 And MedianHitSamples(0)=0),"median samples")
Verify(Bool(ThresholdChance(0.0)="impossible" And ThresholdChance(1.0)="100%"),"endpoints")
SetGadgetText(#G_Log,"")
OpenCoinTool(#ToolSpeeds)
Verify(Bool(ListSize(speedRows())=0),"no made-up speeds")
CloseCoinTool()
LoadSpeedHistory(GetCurrentDirectory()+"rates.tsv","test")
RecordRunSpeed("576|350757|1|1|B4p52|10000|10000",750000000,2000,1,1,0)
RecordRunSpeed("576|350757|1|1|B0p52|10000|10000",500000000,2000,1,1,0)
RecordRunSpeed("24|350757|0|1|K5|10000|10000",9000000,1000,0,1,0)
RecordRunSpeed("240|350757|2|1|K4|10000|10000",30000000,30000,0,1,0)
RecordRunSpeed("576|350757|1|1|B2|28000|10000|10000",95000,1000,0,1,0)
RecordRunSpeed("576|350757|1|1|B1p52|10000|10000",140000000,1000,0,1,0)
RecordRunSpeed("576|350757|1|1|B3p52|10000|10000",165000000,1000,0,1,0)
RecordRunSpeed("4096|2147483647|1|0|B0|10000|10000|W123|4|1",12345678,30000,0,1,0)
RecordRunSpeed("576|350757|1|1|B4p52|10000|10000",5000,10,0,1,0)
RecordRunSpeed("576|350757|1|1|B4p52|10000|10000",900000000,1000,0,1,1)
LoadSpeedHistory(GetCurrentDirectory()+"rates.tsv","test")
Verify(Bool(GetGadgetText(#G_BinomK)="32"), "CLT startup K")
For zoom=50 To 150 Step 25
  gViewScalePct=zoom : fitWindow=0 : ApplyLayout()
  For j=0 To 1
    advancedPlan=j : RefreshPlanControls()
    Verify(Bool(Bool(GetWindowLongPtr_(GadgetID(#G_Seed), #GWL_STYLE) & #WS_VISIBLE)=1-j),"seed only in Advanced")
    Verify(Bool(GadgetWidth(#G_LblSettings)>=CaptionWidth(gFontHeading,GetGadgetText(#G_LblSettings))),"settings width")
    Verify(Bool(FindString(GetGadgetText(#G_LblSettings),StringField("Advanced|Basic",j+1,"|"))),"heading")
    Verify(Bool(GadgetWidth(#G_Compare)>=CaptionWidth(gFontUi,"Compare speeds")+4),"compare width")
  Next
  advancedPlan=0 : RefreshPlanControls()
  DisableSettings(1)
  Verify(Bool(Not IsWindowEnabled_(GadgetID(#G_Seed))),"lock seed during run")
  DisableSettings(0)
  Verify(Bool(IsWindowEnabled_(GadgetID(#G_Seed))),"unlock seed after run")
  SetPalette((zoom-50)/25)
  OpenCoinTool(#ToolSeed)
  Verify(Bool(panelTool\win And panelTool\mode=0),"open seed")
  For j=0 To 2 : CheckControl(panelTool\modes[j]) : Next
  CheckControl(panelTool\accept) : CheckControl(panelTool\cancel)
  ClickTool(panelTool\modes[1])
  value=GetGadgetText(panelTool\entry)
  Verify(Bool(ParseIntQFromString(value,-1)>=0 And selectedRunSeed=-1),"new visible draft")
  CheckControl(panelTool\entry)
  ClickTool(panelTool\modes[2])
  SetGadgetText(panelTool\entry,"9223372036854775808")
  RefreshTool()
  Verify(Bool(Not IsWindowEnabled_(GadgetID(panelTool\accept))),"reject overflow")
  SetGadgetText(panelTool\entry,"9223372036854775807")
  RefreshTool() : CheckControl(panelTool\entry)
  ClickTool(panelTool\accept)
  Verify(Bool(selectedRunSeed=#MAX_COUNT And Not panelTool\win),"manual apply")
  OpenCoinTool(#ToolSeed)
  ClickTool(panelTool\modes[0]) : ClickTool(panelTool\cancel)
  Verify(Bool(selectedRunSeed=#MAX_COUNT),"cancel")
  OpenCoinTool(#ToolSeed)
  ClickTool(panelTool\modes[1]) : value=GetGadgetText(panelTool\entry)
  ClickTool(panelTool\accept)
  Verify(Bool(selectedRunSeed=Val(value) And value<>""),"random apply")
  OpenCoinTool(#ToolSeed)
  ClickTool(panelTool\modes[0]) : ClickTool(panelTool\accept)
  Verify(Bool(selectedRunSeed=-1),"auto")
  compactLabels=0
  OpenCoinTool(#ToolSpeeds)
  Verify(Bool(ListSize(speedRows())=9 And panelTool\pages=2),"saved measurements")
  Verify(Bool(compactLabels>=#PageRows And FormatNamedNumber(3029267811)="3.03 billion"),"compact cf/ms without unit")
  CheckControl(panelTool\previous) : CheckControl(panelTool\following) : CheckControl(panelTool\cancel) : CheckControl(panelTool\choice)
  CheckControl(panelTool\sortBy) : CheckControl(panelTool\direction)
  CheckControl(panelTool\erase) : CheckControl(panelTool\undo) : CheckControl(panelTool\redo)
  Verify(Bool(panelTool\removeIcon And IsImage(panelTool\removeIcon)), "remove image exists")
  Define iconCenter.i=ImageWidth(panelTool\removeIcon)/2, redInk.l
  Verify(Bool(StartDrawing(ImageOutput(panelTool\removeIcon))),"read remove icon")
  redInk=Point(iconCenter,iconCenter)
  StopDrawing()
  Verify(Bool(Red(redInk)>160 And Green(redInk)<90 And Blue(redInk)<90),"red X")
  For j=0 To #PageRows-1
    CheckControl(panelTool\remove[j])
    Verify(Bool(GadgetType(panelTool\remove[j])=#PB_GadgetType_ButtonImage),"image button")
    Verify(Bool(ImageWidth(panelTool\removeIcon)<PBToPhys_X(GadgetWidth(panelTool\remove[j]))),"icon fits button")
  Next
  ClickTool(panelTool\erase)
  Verify(Bool(panelTool\confirming And ListSize(speedRows())=9),"clear needs confirmation")
  CheckControl(panelTool\accept) : CheckControl(panelTool\erase)
  ClickTool(panelTool\erase)
  Verify(Bool(Not panelTool\confirming And ListSize(speedRows())=9),"clear cancelled")
  ClickTool(panelTool\following)
  Verify(Bool(panelTool\page=1),"page two")
  ClickTool(panelTool\previous)
  For j=1 To 3
    SetGadgetState(panelTool\choice,j)
    ClickTool(panelTool\choice,#PB_EventType_Change)
    Verify(Bool(ListSize(speedRows())=Val(StringField("2|5|2",j,"|"))),"filter")
    If j=1
      FirstElement(speedRows()) : Verify(Bool(speedRows()\method="BTPE x64 assembly"),"rank")
      Define top.d=speedRows()\flipsPerMs
      NextElement(speedRows()) : Verify(Bool(RelativeRate(speedRows()\flipsPerMs,top)="66.7%"),"relative rate")
    EndIf
  Next
  ClickTool(panelTool\cancel)
Next
PrintN("Log probabilities, five scales, seed actions, compact cf/ms, filters and pages passed")

; Use a different sample size to separate cf/ms from samples/s. Give two
; records identical labels but distinct source keys and known timestamps.
Define sharedKey.s="576|350757|1|1|B4p52|10000|10000"
recentRates("T"+sharedKey)\stamp=1600000000
recentRates("R"+sharedKey)\stamp=1800000000
OpenCoinTool(#ToolSpeeds)
Define sort.i, direction.i, last.d, nextValue.d, label.s, prior.s, count.i, high.d
Verify(Bool(Not IsWindowEnabled_(GadgetID(panelTool\undo)) And Not IsWindowEnabled_(GadgetID(panelTool\redo))),"empty undo history")
high=panelTool\fastest
For sort=0 To #SortFile
  SetGadgetState(panelTool\sortBy,sort) : ClickTool(panelTool\sortBy,#PB_EventType_Change)
  For direction=0 To 1
    SetGadgetState(panelTool\direction,direction) : ClickTool(panelTool\direction,#PB_EventType_Change)
    Verify(Bool(panelTool\fastest=high And panelTool\page=0),"reference unchanged")
    count=0
    ForEach speedRows()
      label=""
      Select sort
        Case #SortCfMs : nextValue=speedRows()\flipsPerMs
        Case #SortSamples : nextValue=speedRows()\rate
        Case #SortMeasured : nextValue=speedRows()\stamp
        Case #SortMethod : label=LCase(speedRows()\method)
        Case #SortSource : label=speedRows()\source
        Case #SortDuration
          If speedRows()\source="Sustained"
            Verify(Bool(count>=7),"weighted rates last")
            count+1 : Continue
          EndIf
          nextValue=speedRows()\millis
        Case #SortFlips : nextValue=speedRows()\flips
        Case #SortWorkers : nextValue=speedRows()\workers
        Case #SortGraph : nextValue=speedRows()\graph
        Case #SortFile : nextValue=speedRows()\disk
      EndSelect
      If count
        If label<>""
          Verify(Bool((direction And prior<=label) Or (Not direction And prior>=label)),"text order "+Str(sort))
        Else
          Verify(Bool((direction And last<=nextValue) Or (Not direction And last>=nextValue)),"numeric order "+Str(sort))
        EndIf
      EndIf
      prior=label : last=nextValue : count+1
    Next
    Verify(Bool(count=9),"all rows sorted")
  Next
Next
SetGadgetState(panelTool\sortBy,#SortCfMs) : ClickTool(panelTool\sortBy,#PB_EventType_Change)
ClickTool(panelTool\following)
For j=2 To 0 Step -1
  SelectElement(speedRows(),#PageRows+j)
  Define removedId.s=speedRows()\id
  ClickTool(panelTool\remove[j])
  ForEach speedRows() : Verify(Bool(speedRows()\id<>removedId),"correct row removed") : Next
  Verify(Bool(ListSize(speedRows())=6+j),"page two X")
Next
Verify(Bool(panelTool\page=0 And panelTool\fastest<high),"last page clamped and fastest reset")
For j=1 To 3 : ClickTool(panelTool\undo) : Next
Verify(Bool(ListSize(speedRows())=9 And panelTool\fastest=high),"undo three rows")
ClickTool(panelTool\redo) : ClickTool(panelTool\undo)
SetGadgetState(panelTool\choice,1) : ClickTool(panelTool\choice,#PB_EventType_Change)
ClickTool(panelTool\remove[1])
Verify(Bool(ListSize(speedRows())=1 And Not FindMapElement(recentRates(),"T"+sharedKey) And FindMapElement(recentRates(),"R"+sharedKey)),"remove test only")
Verify(Bool(Not IsWindowEnabled_(GadgetID(panelTool\redo))),"new action discards redo")
ClickTool(panelTool\erase) : ClickTool(panelTool\accept)
Verify(Bool(panelTool\total=0 And ListSize(speedRows())=0 And MapSize(sustained())=2),"clear every filter without losing forecasts")
Verify(Bool(Not IsWindowEnabled_(GadgetID(panelTool\erase)) And Not IsWindowEnabled_(GadgetID(panelTool\remove[0]))),"empty controls")
ClickTool(panelTool\undo)
Verify(Bool(panelTool\total=8 And ListSize(speedRows())=1),"undo grouped clear")
ClickTool(panelTool\redo)
ClickTool(panelTool\cancel)
LoadSpeedHistory(GetCurrentDirectory()+"rates.tsv","test")
OpenCoinTool(#ToolSpeeds)
Verify(Bool(panelTool\total=0 And ListSize(speedEdits())=0 And MapSize(sustained())=2),"clear persisted")
Define longKey.s="240|350757|2|1|K4|10000|10000"
Verify(Bool(PredictedRate(longKey,60)=1000000),"forecast preserved")
CloseCoinTool()
RecordRunSpeed(longKey,30000000,30000,0,1,0)
RecordRunSpeed(sharedKey,2000000,2000,1,1,0)
LoadSpeedHistory(GetCurrentDirectory()+"rates.tsv","test")
OpenCoinTool(#ToolSpeeds)
Verify(Bool(panelTool\total=2 And ListSize(speedRows())=2),"new measurements return")
speedHistoryPath=GetCurrentDirectory()+"missing\unwritable.tsv"
ClickTool(panelTool\remove[0])
Verify(Bool(panelTool\saveFailed And panelTool\total=2 And panelTool\applied=0),"failed write rolled back")
speedHistoryPath=GetCurrentDirectory()+"rates.tsv"
SetGadgetState(panelTool\choice,3) : ClickTool(panelTool\choice,#PB_EventType_Change)
ClickTool(panelTool\remove[0])
CloseCoinTool()
LoadSpeedHistory(GetCurrentDirectory()+"rates.tsv","test")
OpenCoinTool(#ToolSpeeds)
Verify(Bool(panelTool\total=1 And ListSize(speedRows())=1 And PredictedRate(longKey,60)=1000000),"single removal persisted")
CloseCoinTool()
PrintN("Ten sort keys, both orders, paging, X, clear, undo, redo, rollback and restart passed")
LoadSpeedHistory("", "test")
SetGadgetText(#G_Log,"")
SetGadgetState(#G_ThreadPolicy,2) : SetGadgetText(#G_CustomThreads,"8") : ApplyThreadUIRules()
SetGadgetText(#G_FlipGoal,FlipText(180013,350757)) : autoGoal=0
selectedRunSeed=23456
UpdateDerivedInfo()
RunToEnd()
report=BuildLogAnalysisSummary(GetGadgetText(#G_Log))
Verify(Bool(FindString(report,"Time for a 50% chance") And FindString(report,"Probability within")),"analysis")
SetGadgetState(#G_SamplerMode,0) : HandleConfigurationComboChange(#G_SamplerMode,#PB_EventType_Change)
SetGadgetState(#G_BinomMethod,1) : HandleConfigurationComboChange(#G_BinomMethod,#PB_EventType_Change)
For j=1 To 3
  n=Val(StringField("1023|1024|350757",j,"|"))
  SetGadgetText(#G_Flips,Str(n))
  SetGadgetText(#G_FlipGoal,FlipText(20013,n)) : autoGoal=0
  For k=0 To 6
    SetGadgetState(#G_ForceKernel,MinIntValue(k,5))
    SetGadgetState(#G_LiveGraph,k & 1) : ApplyPlotUIRules()
    selectedRunSeed=37
    If k=6 : selectedRunSeed + (1<<40) : EndIf
    UpdateDerivedInfo() : RunToEnd()
    Verify(Bool(configuredSamplerMode=#MODE_BUFFERED And totalSamplesWritten=20013 And FindString(GetGadgetText(#G_Log),"Seed: "+Str(selectedRunSeed))),"buffered seed logged")
    Define f.i=CreateFile(#PB_Any,Str(n)+"-"+Str(k)+".bin")
    WriteData(f,@plotFrequency(),65536*8) : CloseFile(f)
  Next
Next
ShutdownWorkerPool()
CloseWindow(#WinMain)
PrintN("Buffered runs complete")
'''


if __name__ == '__main__':
    with TemporaryDirectory() as temp:
        folder = Path(temp)
        app = build(driver(), folder, "controls")
        prior = {}
        for attempt in range(2):
            report = execute(app)
            if not attempt:
                print(report.split("Plan 0")[0])
            for n in (1023, 1024, 350757):
                values = [(folder / f"{n}-{k}.bin").read_bytes() for k in range(7)]
                # A difference can be a short write or a histogram mismatch.
                # Report the sample count for each path and its first changed bin.
                counts = [memoryview(v).cast("Q") for v in values]
                assert all(len(v) == 65536 and sum(v) == 20013 for v in counts), (
                    n, attempt, [(len(v), sum(v)) for v in counts])
                for k, bins in enumerate(counts[1:6], 1):
                    if values[0] != values[k]:
                        diff = [(i, a, b) for i, (a, b) in enumerate(zip(counts[0], bins)) if a != b]
                        raise AssertionError((n, attempt, k, len(diff), diff[:5]))
                assert values[6] != values[0], n
                assert prior.setdefault(n,values) == values, n
        print("Buffered RandomData replay across kernels, graph settings and launches passed")
