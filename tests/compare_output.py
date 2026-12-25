"""Check deterministic .cfdata output across worker policies and both BTPE paths."""
from collections import Counter
from pathlib import Path
import struct
import tempfile

from benchmark import CURRENT, METHODS, build, execute, hidden, replace_once


def fixture(path, policy):
    source = hidden(path.read_text(encoding="utf-8-sig")).split("\nInitDpiScale()\n")[0]
    source = replace_once(source, "    perThreadRngState(i) = InitThreadRngState(baseRandomSeed, i)",
                          "    perThreadRngState(i) = InitThreadRngState(987654321, i)")
    return source + """
OpenConsole()
InitDpiScale()
BuildGUI()
advancedPlan = 1
RefreshPlanControls()
SetGadgetState(#G_OutputFormat, #OutputExact)
SetGadgetState(#G_ThreadPolicy, @policy@)
If @policy@ = 2 : SetGadgetText(#G_CustomThreads, "1024") : EndIf
ApplyThreadUIRules()
If workerThreadCount <> 1024 : End 1 : EndIf
SetGadgetText(#G_Runs, "2")
SetGadgetText(#G_Instances, "513")
SetGadgetState(#G_SaveToFile, 1)
SetGadgetText(#G_BufferMiB, "1")
; Match V1.13 explicitly. The current CLT default is checked separately.
SetGadgetText(#G_BinomK, "24")
Define checkMethod.i, checkGraph.i, checkPath.s, initialWorker.i
For checkMethod = 0 To 4
  SetGadgetState(#G_BinomMethod, checkMethod)
  For checkGraph = 0 To 1
    SetGadgetState(#G_LiveGraph, checkGraph)
    ApplyPlotUIRules()
    checkPath = GetCurrentDirectory() + Str(checkMethod) + "-" + Str(checkGraph) + ".cfdata"
    SetGadgetText(#G_OutputPath, checkPath)
    StartSimulation()
    If simulationIsRunning = 0 Or workerPoolThreadCount <> 1024 : End 2 : EndIf
    If configuredBinomialMethod <> checkMethod Or runLiveGraphEnabled <> checkGraph : End 3 : EndIf
    If initialWorker = 0 : initialWorker = workerPoolThreadID(0) : EndIf
    If workerPoolThreadID(0) <> initialWorker : End 4 : EndIf
    While workerThreadsFinished < workerThreadsTotal : Delay(1) : Wend
    FinalizeSimulation()
    If fatalErrorFlag Or totalSamplesWritten <> 1024 * 2 * 513 : End 5 : EndIf
    If deviationStatsCount <> totalSamplesWritten : End 6 : EndIf
    If FileSize(checkPath) <> 16 + 4 * totalSamplesWritten : End 7 : EndIf
  Next
Next
ShutdownWorkerPool()
CloseWindow(#WinMain)
PrintN("PASS")
End
""".replace("@policy@", str(policy))


def read_counts(path):
    data = path.read_bytes()
    assert struct.unpack_from("<8sQ", data) == (b"CFDATA1\0", 350757)
    # Worker batches can reach the file in a different order. Compare every
    # deviation's multiplicity, independent of thread scheduling.
    counts = Counter(memoryview(data)[16:].cast("I"))
    assert sum(counts.values()) == 1024 * 2 * 513
    assert all(0 < x <= 350757 and x % 2 for x in counts)
    return counts


def main():
    with tempfile.TemporaryDirectory() as d:
        root = Path(d)
        for policy in (2, 3):
            folder = root / str(policy)
            folder.mkdir()
            app = build(fixture(CURRENT, policy), folder, CURRENT.stem)
            result = execute(app)
            assert result == "PASS", result
        for i, name in enumerate(METHODS[:4] + ["BTPE-ASM"]):
            expected = read_counts(root / "2" / f"{i}-0.cfdata")
            if i == 4:
                assert expected == read_counts(root / "2" / "0-0.cfdata")
            for policy, graph in ((2, 1), (3, 0), (3, 1)):
                actual = read_counts(root / str(policy) / f"{i}-{graph}.cfdata")
                assert expected == actual, (name, policy, graph)
            print(name, sum(expected.values()), "deviations matched in all four files.")


if __name__ == "__main__":
    main()
