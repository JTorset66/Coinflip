
"""Exercise the real worker pool and compare full histograms across CPU paths."""
import argparse
import csv
import struct
import tempfile
from pathlib import Path

from benchmark import CURRENT, build, execute, hidden, replace_once
from streams import KERNELS


def driver(source=CURRENT):
    code = hidden(source.read_text(encoding='utf-8-sig'))
    code = code[:code.index('\nInitDpiScale()\n')] + """
OpenConsole()
InitDpiScale()
BuildGUI()
Define testMode.i = Val(ProgramParameter(0))
Define testKernel.i = Val(ProgramParameter(1))
Define testGraph.i = Val(ProgramParameter(2))
Define expectedWorkers.q = GetCpuCountCached()
If testMode = #MODE_BINOMIAL
  expectedWorkers = ClampQ(expectedWorkers * expectedWorkers, 1, #POOL_MAX_THREADS)
ElseIf testMode = #MODE_BUFFERED
  expectedWorkers = ClampQ(expectedWorkers * 10, 1, #POOL_MAX_THREADS)
EndIf
CompilerIf Defined(SelectedSampler, #PB_Procedure)
SetGadgetState(#G_SamplerMode, Bool(testMode = #MODE_BINOMIAL))
HandleConfigurationComboChange(#G_SamplerMode, #PB_EventType_Change)
If testMode <> #MODE_BINOMIAL
  SetGadgetState(#G_BinomMethod, Bool(testMode = #MODE_BUFFERED))
  HandleConfigurationComboChange(#G_BinomMethod, #PB_EventType_Change)
EndIf
CompilerElse
  SetGadgetState(#G_SamplerMode, testMode)
  HandleConfigurationComboChange(#G_SamplerMode, #PB_EventType_Change)
CompilerEndIf
If workerThreadCount <> expectedWorkers : End 2 : EndIf
SetGadgetState(#G_ForceKernel, testKernel)
SetGadgetState(#G_LiveGraph, testGraph)
selectedRunSeed = 81239456
ApplyPlotUIRules()
StartSimulation()
If simulationIsRunning = 0 : End 3 : EndIf
""" + code[code.index('\nDefine ev.i\n'):]
    return replace_once(code, '\nForEver\n\nShutdownWorkerPool()', """
  If simulationIsRunning = 0 : Break : EndIf
ForEver
If fatalErrorFlag Or totalSamplesWritten <> totalSamplesPlanned Or workerThreadsTotal <> expectedWorkers : End 4 : EndIf
If runLiveGraphEnabled <> testGraph Or configuredSamplerMode <> testMode Or isFileOutputEnabled : End 5 : EndIf
Define timerMS.d = (runEndTicks - runStartTicks) * 1000.0 / runTickFrequency
If timerMS <= 0 : End 6 : EndIf
If testGraph
  If deviationStatsCount <> totalSamplesWritten : End 7 : EndIf
  Define histFile.i = CreateFile(#PB_Any, "bins")
  WriteData(histFile, @plotFrequency(), 65536 * SizeOf(Quad))
  CloseFile(histFile)
EndIf
PrintN(Str(workerThreadsTotal)+" "+Str(totalSamplesWritten)+" "+Str(configuredFlipsPerSample)+" "+Str(activeKernelSupportLevel)+" "+StrD(timerMS,4)+" "+StrD(maxDeviationAbsoluteOverall,1)+" "+StrD(deviationStatsMean,10))
ShutdownWorkerPool()""")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--repeats', type=int, default=1)
    ap.add_argument('--buffered', action='store_true', help='also measure the V1.14 buffered path')
    args = ap.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as d, args.output.open('x', newline='') as out:
        folder = Path(d)
        exe = build(driver(), folder, 'cpu_paths')
        log = csv.writer(out)
        log.writerow('sampler kernel graph workers samples flips ms cf_per_ms peak mean'.split())
        histograms, peaks = {}, {}
        modes = [(0, k) for k in [4, 3, 2, 1, 0, 5]] + [(1, 5)]
        if args.buffered:
            modes.append((2, 5))
        for trial in range(args.repeats):
            for mode, kernel in modes[::1 if trial % 2 == 0 else -1]:
                for graph in ((trial + kernel) % 2, (trial + kernel + 1) % 2):
                    line = execute(exe, mode, kernel, graph, timeout=600)
                    workers, samples, n, active, ms, peak, mean = line.split()
                    if kernel < 5 and int(active) != kernel:
                        print('Unavailable', KERNELS[kernel])
                        break
                    assert int(n) == 350757 and int(samples) == int(workers) * 10000 * 20
                    if mode != 2:
                        assert peaks.setdefault(mode, peak) == peak
                    if graph:
                        data = (folder / 'bins').read_bytes()
                        counts = struct.unpack('<65536Q', data)
                        assert sum(counts) == int(samples)
                        assert max(i for i, v in enumerate(counts) if v) + 0.5 == float(peak)
                        assert abs(sum(i*v for i, v in enumerate(counts))/int(samples)+0.5-float(mean)) < 1e-6
                        if mode != 2:
                            assert histograms.setdefault(mode, data) == data
                    name = ['Bit', 'BTPE', 'Buffered'][mode]
                    path = 'BTPE' if mode == 1 else ('Auto-' if kernel == 5 else '') + KERNELS[int(active)]
                    row = [name, path, graph, workers, samples, n, ms, round(int(samples)*int(n)/float(ms)), peak, mean if graph else '']
                    log.writerow(row)
                    out.flush()
                    print(*row, flush=True)


if __name__ == '__main__':
    main()
