"""Check the local forecast model with deterministic rates and a temporary history."""
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import CURRENT, build, execute, hidden


def driver():
    code = hidden(CURRENT.read_text(encoding="utf-8-sig")).split("\nInitDpiScale()\n")[0]
    return code + r'''
Procedure VerifyRate(actual.d, expected.d, label.s)
  If Abs(actual - expected) > 0.001
    PrintN(label + " received " + StrD(actual,6) + " expected " + StrD(expected,6))
    End 1
  EndIf
EndProcedure
OpenConsole()
InitDpiScale()
BuildGUI()
Define machine.s = "AMD Ryzen AI 9 HX 370 w/ Radeon 890M|24"
Define path.s = GetCurrentDirectory() + "speed.tsv"
LoadSpeedHistory(path, machine)
SetGadgetState(#G_SamplerMode, #MODE_BINOMIAL)
SetGadgetState(#G_BinomMethod, 0)
SetGadgetState(#G_LiveGraph, 1)
Define btpe.s = SpeedKey(576,350757,0)
RecordRunSpeed(btpe,2000000,2000,1,1,0)
VerifyRate(PredictedRate(btpe,2),1000000,"unchanged short rate")
VerifyRate(PredictedRate(btpe,4),963951,"BTPE four seconds")
VerifyRate(PredictedRate(btpe,60),954787,"BTPE minute")
VerifyRate(MeasuredSpeed(576,350757,0,0,95478700),954787,"fixed target")
VerifyRate(InitialSpeedFactor(btpe,60,"Other CPU"),1,"other hardware")
VerifyRate(MeasuredSpeed(24,350757,0),0,"worker change")
VerifyRate(MeasuredSpeed(576,350756,0),0,"sample size change")
SetGadgetState(#G_LiveGraph, 0)
VerifyRate(MeasuredSpeed(576,350757,0),0,"graph change")
SetGadgetState(#G_LiveGraph, 1)
SetGadgetState(#G_BinomMethod, 3)
VerifyRate(MeasuredSpeed(576,350757,0),0,"method change")
SetGadgetState(#G_BinomMethod, 0)
SetGadgetText(#G_OutputPath, GetCurrentDirectory() + "private-folder\run.cfdata")
Define saving.s = SpeedKey(576,350757,1)
If FindString(saving,"private-folder") : End 2 : EndIf
VerifyRate(PredictedRate(saving,60),0,"file output")
SetGadgetText(#G_LocalBatch, "1000")
VerifyRate(MeasuredSpeed(576,350757,0),0,"batch size change")
SetGadgetText(#G_LocalBatch, "10000")
SetGadgetState(#G_SamplerMode, #MODE_BIT)
Define bit.s = SpeedKey(24,350757,0)
RecordRunSpeed(bit,2000000,2000,1,1,0)
VerifyRate(PredictedRate(bit,4),984692,"Bit four seconds")
SetGadgetState(#G_ForceKernel,0)
VerifyRate(MeasuredSpeed(24,350757,0),0,"kernel change")

; Short tests and failed runs must leave the sustained history untouched.
RecordRunSpeed(btpe,200,60000,0,1,1)
RecordRunSpeed(btpe,100,800,1,0,0)
RecordRunSpeed(btpe,400,9000,0,0,0)
VerifyRate(PredictedRate(btpe,60),954787,"failed or cut short")
If FileSize(path) <= 0 Or MapSize(sustained()) Or MapSize(recentRates()) <> 2 : End 3 : EndIf
; Simulate a minute passing without changing the computer clock.
lastTest(btpe)\finished - 60
RecordRunSpeed(btpe,54000000,60000,0,1,0)
VerifyRate(PredictedRate(btpe,60),900000,"use actual rate once")
RecordRunSpeed(btpe,30000000,30000,0,0,0)
VerifyRate(PredictedRate(btpe,60),84000000.0/90.0,"weighted, including manual stop")
RecordRunSpeed(btpe,1000000,2000,1,1,0)
RecordRunSpeed(btpe,450000000,300000,0,0,1)
VerifyRate(PredictedRate(btpe,60),450000,"apply the learned ratio to a fresh test")
VerifyRate(sustained(btpe)\samplesPerSecond,84000000.0/90.0,"protect history")
lastTest(btpe)\finished - 60
RecordRunSpeed(btpe,24000000,60000,0,1,0)
VerifyRate(sustained(btpe)\factor,0.85,"second paired correction")
RecordRunSpeed(saving,12000000,60000,0,1,0)
RecordRunSpeed(bit,3000000,30000,0,1,0)
ClearMap(sessionSpeed()) : ClearMap(sessionSeconds())
LoadSpeedHistory(path, machine)
If MapSize(recentRates())<>2 Or MapSize(sessionSpeed()) : End 4 : EndIf
VerifyRate(recentRates("T"+btpe)\speed,500000,"restored comparison test")
VerifyRate(PredictedRate(btpe,3600),108000000.0/150.0,"restored same machine")
VerifyRate(PredictedRate(bit,3600),100000,"restored other sampler")
VerifyRate(PredictedRate(saving,3600),200000,"restored file output")
RecordRunSpeed(btpe,2000000,2000,1,1,0)
VerifyRate(PredictedRate(btpe,60),850000,"restored paired correction")
LoadSpeedHistory(path, "Other CPU")
If MapSize(recentRates()) : End 5 : EndIf
VerifyRate(PredictedRate(btpe,3600),0,"different computer")
LoadSpeedHistory(path, machine)
RecordRunSpeed(bit,60000000,600000,0,1,0)
VerifyRate(sustained(bit)\seconds,330,"one run weight cap")
RecordRunSpeed(bit,30000000,300000,0,1,0)
VerifyRate(sustained(bit)\seconds,600,"history weight cap")
PrintN("Initial factors, matching, duration weights, failures, local persistence and isolation passed.")
CloseWindow(#WinMain)
'''


if __name__ == "__main__":
    with TemporaryDirectory() as work:
        print(execute(build(driver(), Path(work), "history")))
        assert "private-folder" not in (Path(work) / "speed.tsv").read_text(encoding="utf-8")
