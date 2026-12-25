"""Compare the two BTPE paths and graph modes on identical seeded runs."""
import argparse
import statistics
from pathlib import Path
from tempfile import TemporaryDirectory
from benchmark import CURRENT, build, execute, hidden, replace_once

def driver(path):
    src = hidden(path.read_text(encoding='utf-8-sig'))
    return src.split('\nInitDpiScale()\n')[0] + r'''
OpenConsole()
InitDpiScale()
BuildGUI()
Define live.i=Val(ProgramParameter(0)), methodId.i=Val(ProgramParameter(1))
SetGadgetState(#G_BinomMethod,methodId)
HandleConfigurationComboChange(#G_BinomMethod,#PB_EventType_Change)
SetGadgetState(#G_ThreadPolicy,2)
SetGadgetText(#G_CustomThreads,"576")
SetGadgetState(#G_LiveGraph,live)
ApplyPlotUIRules()
selectedRunSeed=Val(ProgramParameter(2))
SetGadgetText(#G_Flips,ProgramParameter(3))
SetGadgetText(#G_FlipGoal,FlipText(Val(ProgramParameter(4)),Val(ProgramParameter(3))))
autoGoal=#False
UpdateDerivedInfo()
StartSimulation()
If Not simulationIsRunning Or configuredBinomialMethod<>methodId Or runLiveGraphEnabled<>live : End 1 : EndIf
''' + replace_once(src[src.index('\nDefine ev.i\n'):], '\nForEver\n\nShutdownWorkerPool()', r'''
  If Not simulationIsRunning : Break : EndIf
ForEver
If fatalErrorFlag Or totalSamplesWritten<>Val(ProgramParameter(4)) Or workerThreadsTotal<>576 : End 2 : EndIf
Define f.i = CreateFile(#PB_Any,"histogram.bin")
If Not f : End 3 : EndIf
WriteData(f,@plotFrequency(),65536*8)
CloseFile(f)
PrintN(StrD(WorkerElapsedMs(runEndTicks),4)+" "+StrD(maxDeviationAbsoluteOverall,1)+" "+Str(deviationStatsCount)+" "+StrD(deviationStatsMean,9)+" "+StrD(deviationStatsM2/totalSamplesWritten,7))
ShutdownWorkerPool()''')

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--runs',type=int,default=3)
    parser.add_argument('--size',type=int,default=350757)
    parser.add_argument('--samples',type=int,default=115200000)
    parser.add_argument('--without-stats',type=Path)
    args=parser.parse_args()
    if min(args.runs, args.size, args.samples) < 1:
        parser.error('Use positive run, sample and flip counts.')
    cases=[('PureBasic',0,1),('Assembly',4,1),('PureBasic',0,0),('Assembly',4,0)]
    if args.without_stats:
        cases += [('NoStatsPB',0,0),('NoStatsASM',4,0)]
    times={key:[] for key in cases}
    with TemporaryDirectory() as td:
        folder=Path(td)
        app=build(driver(CURRENT),folder,'trial')
        if args.without_stats:
            no_stats=build(driver(args.without_stats),folder,'baseline')
        for trial in range(args.runs):
            order=cases[trial%len(cases):]+cases[:trial%len(cases)]
            peaks, histograms = set(), set()
            for name,method,live in (order[::-1] if trial%2 else order):
                baseline=name.startswith('NoStats')
                exe=no_stats if baseline else app
                values=execute(exe,live,method,11394611+trial,args.size,args.samples).split()
                ms,peak,count,mean,var=map(float,values)
                print(trial+1,name,live,ms,peak,int(count),mean,var,flush=True)
                times[name,method,live].append(ms)
                peaks.add(peak)
                if not baseline:
                    assert count==args.samples
                    histograms.add((folder/'histogram.bin').read_bytes())
            assert len(peaks)==len(histograms)==1, 'Seeded samples disagree'
    for k,series in times.items():
        print(k,'median',statistics.median(series),'ms')
    print('PASS')

if __name__=='__main__':
    main()
