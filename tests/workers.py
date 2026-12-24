"""Paired BTPE measurements in fresh processes. Uses the shipping worker code."""
import argparse
import csv
import hashlib
from pathlib import Path
import tempfile
from time import monotonic

from benchmark import ROOT, build, execute, hidden, replace_once

VERSIONS = {"V1.13": ROOT / "Coinflip_V1.13.pb", "V1.14": ROOT / "Coinflip_V1.14.pb"}
VARIANTS = [(version, flag) for version in VERSIONS for flag in (1, 0)]
WORKERS = [1024, 2048, 4096]


def instrument(srcfile, use_preset):
    src = hidden(srcfile.read_text(encoding="utf-8-sig"))
    src = replace_once(src, "    perThreadRngState(i) = InitThreadRngState(baseRandomSeed, i)",
                       "    perThreadRngState(i) = InitThreadRngState(Val(ProgramParameter(0)), i)")
    src = src[:src.index("\nInitDpiScale()\n")] + """
OpenConsole()
InitDpiScale()
BuildGUI()
Define benchLive.i = Val(ProgramParameter(1))
Define benchRefresh.i
Define benchTarget.i = Val(ProgramParameter(2))
If benchTarget = 1024 And @new_policy@
  SetGadgetState(#G_ThreadPolicy, 3)
Else
  SetGadgetState(#G_ThreadPolicy, 2)
  SetGadgetText(#G_CustomThreads, Str(benchTarget))
EndIf
ApplyThreadUIRules()
If workerThreadCount <> benchTarget : End 13 : EndIf
If benchTarget = 1024 And @new_policy@
  If GetGadgetState(#G_ThreadPolicy) <> 3 Or IsWindowEnabled_(GadgetID(#G_CustomThreads)) : End 14 : EndIf
EndIf
SetGadgetText(#G_Instances, ProgramParameter(3))
SetGadgetText(#G_Runs, ProgramParameter(4))
UpdateDerivedInfo()
SetGadgetState(#G_LiveGraph, benchLive)
ApplyPlotUIRules()
Define benchBefore.q = deviationStatsCount, benchStart.q, benchDone.q
QueryPerformanceCounter_(@benchStart)
StartSimulation()
If simulationIsRunning = 0 : End 2 : EndIf
If runLiveGraphEnabled <> benchLive Or isFileOutputEnabled : End 3 : EndIf
If configuredSamplerMode <> 1 Or configuredBinomialMethod <> 0 : End 5 : EndIf
""" + src[src.index("\nDefine ev.i\n"):]
    src = replace_once(src, "      ElseIf simulationIsRunning And liveGraphEnabled\n        UpdateDistributionPlot()",
                       "      ElseIf simulationIsRunning And liveGraphEnabled\n        benchRefresh + 1\n        UpdateDistributionPlot()")
    src = replace_once(src, "\nForEver\n\nShutdownWorkerPool()", """
  If simulationIsRunning = 0 : Break : EndIf
ForEver
QueryPerformanceCounter_(@benchDone)
If workerPoolThreadCount <> benchTarget Or workerThreadsFinished <> benchTarget : End 12 : EndIf
Define prepMS.d = (runStartTicks - benchStart) * 1000.0 / runTickFrequency
Define coldMS.d = (benchDone - benchStart) * 1000.0 / runTickFrequency
Define benchMS.d = (runEndTicks - runStartTicks) * 1000.0 / runTickFrequency
If fatalErrorFlag Or totalSamplesWritten <> totalSamplesPlanned Or benchMS <= 0 : End 6 : EndIf
If progressPercent <> 100 Or stopRequested : End 7 : EndIf
If benchLive
  If deviationStatsCount <> totalSamplesWritten Or deviationStatsMaxValue <> maxDeviationAbsoluteOverall : End 8 : EndIf
Else
  If deviationStatsCount <> benchBefore Or benchRefresh <> 0 : End 9 : EndIf
EndIf
PrintN(Str(workerThreadsTotal)+" "+Str(configuredFlipsPerSample)+" "+Str(configuredInstancesPerWorkBlock)+" "+Str(configuredWorkBlocksPerThread)+" "+Str(totalSamplesWritten)+" "+StrD(benchMS,4)+" "+StrD(maxDeviationAbsoluteOverall,1)+" "+Str(benchRefresh)+" "+Str(configuredLocalBatchSamples)+" "+Str(configuredPlotThreshold)+" "+Str(configuredBinomialCltK)+" "+StrD(prepMS,4)+" "+StrD(coldMS,4)+" "+StrD(deviationStatsMean,10))
ShutdownWorkerPool()""")

    # Export the logical state after timing so the experiment can check each worker.
    src = replace_once(src, "PrintN(Str(workerThreadsTotal)", """
Define benchF.i = CreateFile(#PB_Any, "state.bin"), benchI.i
If benchF = 0 : End 10 : EndIf
For benchI = 0 To workerThreadsTotal - 1
  WriteQuad(benchF, perThreadRngState(benchI))
  WriteQuad(benchF, rngSpare(benchI))
  WriteByte(benchF, rngHasSpare(benchI))
Next
If Not CloseFile(benchF) : End 11 : EndIf
PrintN(Str(workerThreadsTotal)""")

    # Error reporting in the hidden test process must not block on a dialog.
    src=replace_once(src, '      MessageRequester("Error", "CreateThread() failed while building the worker pool at thread " + Str(i) + ".", #PB_MessageRequester_Error)',
                           '      PrintN("Cannot create worker "+Str(i)+" last error "+Str(GetLastError_()))')
    return src.replace("@new_policy@", "1" if use_preset else "0")


def compare(apps, folder, writer, stream, workload, trial, threads):
    seed = 271828210 + trial
    instances, blocks = ((9375, 115200000 // (9375 * threads))
                         if workload == "equal" else (10000, 20))
    reference = first_mean = None
    # Balance order across four trials, keeping the seed fixed within one set.
    for order, pos in enumerate([0, 1, 3, 2], start=1):
        version, flag = VARIANTS[(pos + trial + WORKERS.index(threads)) % 4]
        started = monotonic()
        row = execute(apps[version], seed, flag, threads, instances, blocks, timeout=180).split()
        elapsed = (monotonic() - started) * 1000
        assert len(row) == 14 and row[8:11] == ["512", "2658", "24"], row
        assert list(map(int, row[:5])) == [threads, 350757, instances, blocks, threads*instances*blocks]
        assert 0 < float(row[5]) <= float(row[12]) and float(row[11]) >= 0
        if flag:
            if first_mean is not None:
                assert abs(first_mean - float(row[13])) < 1e-6
            first_mean = float(row[13])
        else:
            row[13] = ""
        state = (folder / "state.bin").read_bytes()
        assert len(state) == threads * 17
        if reference is None:
            reference = state, row[6]
        assert reference == (state, row[6]), (threads, version, flag, trial)
        speed = round(int(row[4]) / float(row[5]) / 1000, 4)
        graph = "on" if flag else "off"
        writer.writerow([workload, version, graph, trial+1, order, seed, *row, speed,
                         round(elapsed, 2), hashlib.sha256(state).hexdigest()])
        stream.flush()
        print(workload, trial+1, threads, version, graph, row[5], "ms", speed, "M/s", flush=True)
    print("Peak and final states match for", threads, "workers.", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--workload", choices=("both", "equal", "standard"), default="both")
    args = ap.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as d, args.output.open("x", newline="") as stream:
        folder = Path(d)
        apps = {v: build(instrument(p, v == "V1.14"), folder, p.stem) for v, p in VERSIONS.items()}
        writer = csv.writer(stream)
        writer.writerow(("workload build graph round order seed workers flips instances blocks samples "
                         "run_ms peak refreshes batch threshold clt_k prep_ms start_to_finish_ms "
                         "graph_mean M_samples_sec process_ms state_sha256").split())
        orders = [WORKERS, WORKERS[::-1], [2048, 4096, 1024], [1024, 4096, 2048]]
        for workload, count in [("equal", 4), ("standard", 3)]:
            if args.workload in ("both", workload):
                for trial, order in enumerate(orders[:count]):
                    for threads in order:
                        compare(apps, folder, writer, stream, workload, trial, threads)


if __name__ == "__main__":
    main()
