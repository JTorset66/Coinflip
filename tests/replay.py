"""Check ordered, signed sample results by logical worker for all seven methods.

The production code does not store traces. This test inserts a capture before
the distance is made absolute, with one disjoint slice per logical worker.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
from benchmark import build, execute, replace_once
from planner import driver as planner


def driver():
    code = planner().split('If ProgramParameter(0) = "measure"')[0]
    entry = 'Procedure CoinFlipSimulation64_RunOnce(threadIndex.q)'
    code = replace_once(code, entry, r'''
Global Dim replayTrace.l(8 * 512 - 1)
''' + entry + '\n  Protected traceCount.i')
    point = '      magnitude2 = Abs(2 * diffI - parity)'
    code = replace_once(code, point, r'''
      If threadIndex>=8 Or traceCount>=512 : End 20 : EndIf
      replayTrace(threadIndex*512+traceCount) = diffI
      traceCount + 1
''' + point)
    return code + r'''
SetGadgetState(#G_ThreadPolicy,2)
SetGadgetText(#G_CustomThreads,"8")
ApplyThreadUIRules()
SetGadgetText(#G_Flips,"350757")
SetGadgetText(#G_FlipGoal,FlipText(4096,350757))
SetGadgetText(#G_Instances,"128")
SetGadgetText(#G_LocalBatch,"64")
autoGoal=0
Define method.i, trial.i, file.i
For method=0 To 6
  SetGadgetState(#G_SamplerMode,Bool(method<5))
  HandleConfigurationComboChange(#G_SamplerMode,#PB_EventType_Change)
  If method<5
    SetGadgetState(#G_BinomMethod,method)
  Else
    SetGadgetState(#G_BinomMethod,method-5)
  EndIf
  HandleConfigurationComboChange(#G_BinomMethod,#PB_EventType_Change)
  For trial=0 To 3
    selectedRunSeed=0
    If trial=1 : selectedRunSeed=(1<<40) : EndIf
    If trial=2 : selectedRunSeed=#MAX_COUNT : EndIf
    SetGadgetState(#G_LiveGraph,trial & 1) : ApplyPlotUIRules()
    SetGadgetState(#G_ForceKernel,5 * Bool(trial<>0))
    UpdateDerivedInfo()
    FillMemory(@replayTrace(),8*512*4,$7F)
    RunToEnd()
    Verify(Bool(workerThreadsTotal=8 And totalSamplesWritten=4096),"worker workload")
    If method<5
      Verify(Bool(configuredSamplerMode=#MODE_BINOMIAL And configuredBinomialMethod=method),"binomial method")
    Else
      Verify(Bool(configuredSamplerMode=2*(method-5)),"bit method")
    EndIf
    file=CreateFile(#PB_Any,Str(method)+"-"+Str(trial)+".bin")
    WriteData(file,@replayTrace(),8*512*4)
    CloseFile(file)
  Next
Next
ShutdownWorkerPool()
CloseWindow(#WinMain)
'''


if __name__ == "__main__":
    names = ["BTPE", "BTRD", "CLT", "CPython", "BTPE assembly", "xoshiro256++", "RandomData"]
    with TemporaryDirectory() as temp:
        folder = Path(temp)
        app = build(driver(), folder, "seed_replay")
        prior = {}
        for attempt in range(2):
            execute(app)
            for i, name in enumerate(names):
                runs = [(folder / f"{i}-{trial}.bin").read_bytes() for trial in range(4)]
                for run in runs:
                    assert len(run) == 8*512*4 and b"\x7f"*4 not in run, name
                    assert len({run[j:j+2048] for j in range(0, len(run), 2048)}) == 8, name
                assert runs[0] == runs[3] and len(set(runs)) == 3, name
                assert prior.setdefault(i, runs) == runs, name
                if attempt:
                    print(name, "passed 8 workers, 512 ordered values each, three seeds and two launches")
