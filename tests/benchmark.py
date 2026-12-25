"""Run the actual Coinflip workers and UI event loop with a hidden window.
Use the same compiler, seed and processor on both sides of a comparison.
"""
import argparse
import csv
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CURRENT = ROOT / "Coinflip_V1.25.pb"
METHODS = ["BTPE", "BTRD", "CLT", "CPython", "Bit", "BTPE-ASM"]


def replace_once(source, before, after):
    if source.count(before) != 1:
        raise ValueError("Source changed near " + before)
    return source.replace(before, after)


def hidden(source):
    return "\n".join(line for line in source.splitlines() if not any(
        text in line for text in ("SetWindowState(#WinMain, #PB_Window_Maximize)",
                                  "HideWindow(#WinMain, #False)",
                                  "SendMessage_(WindowID(#WinMain), #MSG_WM_SETREDRAW")))


def build(source, folder, name):
    compiler = shutil.which("pbcompiler.exe")
    if not compiler:
        raise RuntimeError("Add the x64 PureBasic Compilers folder to PATH.")
    src, exe = folder / (name + ".pb"), folder / (name + ".exe")
    src.write_text(source, encoding="utf-8-sig")
    p = subprocess.run([compiler, str(src), "/THREAD", "/OPTIMIZER", "/DPIAWARE",
                        "/CONSOLE", "/OUTPUT", str(exe)], cwd=folder,
                       capture_output=True, timeout=60)
    if p.returncode:
        raise RuntimeError((p.stdout + p.stderr).decode(errors="replace"))
    return exe


def execute(exe, *args, timeout=180):
    p = subprocess.run([str(exe), *map(str, args)], cwd=exe.parent,
                       capture_output=True, timeout=timeout, creationflags=subprocess.CREATE_NO_WINDOW)
    if p.returncode:
        raise RuntimeError(f"Exit {p.returncode} {p.stdout!r} {p.stderr!r}")
    return p.stdout.decode(errors="replace").strip()


def benchmark_source(path):
    src = hidden(path.read_text(encoding="utf-8-sig"))
    src = replace_once(src, "Global workerThreadsFinished.i",
                       "Global tBegin.q, tEnd.q, freq.q\nGlobal workerThreadsFinished.i")
    src = replace_once(src, "  workerThreadsFinished + 1",
        "  workerThreadsFinished + 1\n  If workerThreadsFinished = workerThreadsTotal : QueryPerformanceCounter_(@tEnd) : EndIf")
    # Current versions use the performance counter for all worker timings.
    # Keep the old injection point for the historical millisecond-only builds.
    start = "  QueryPerformanceCounter_(@runStartTicks)"
    if start not in src:
        start = "  simulationStartMillis = ElapsedMilliseconds()"
    src = replace_once(src, start, "  QueryPerformanceCounter_(@tBegin)\n" + start)
    if "Global selectedRunSeed.q" in src:
        src = replace_once(src, "Global selectedRunSeed.q = -1",
                           "Global selectedRunSeed.q = Val(ProgramParameter(1))")
    else:
        src = replace_once(src, "    perThreadRngState(i) = InitThreadRngState(baseRandomSeed, i)",
                           "    perThreadRngState(i) = InitThreadRngState(Val(ProgramParameter(1)), i)")
    src = src[:src.index("\nInitDpiScale()\n")] + """
OpenConsole()
QueryPerformanceFrequency_(@freq)
InitDpiScale()
BuildGUI()
Define methodId.i = Val(ProgramParameter(0))
If methodId = 4
  SetGadgetState(#G_SamplerMode, 0)
Else
  If methodId = 5 : methodId = 4 : EndIf  ; Keep the original Bit benchmark ID.
  SetGadgetState(#G_BinomMethod, methodId)
EndIf
If Val(ProgramParameter(2)) > 0
  SetGadgetText(#G_Runs, ProgramParameter(2))
EndIf
; This accuracy benchmark needs the histogram for every sampler.
SetGadgetState(#G_LiveGraph, 1)
StartSimulation()
If simulationIsRunning = 0 : End 2 : EndIf
""" + src[src.index("\nDefine ev.i\n"):]
    tails = """
Define binTest.i, t3.q, t4.q
For binTest = 0 To 65535
  If binTest + plotHalfStep >= 3.0 * sigmaHeads : t3 + plotFrequency(binTest) : EndIf
  If binTest + plotHalfStep >= 4.0 * sigmaHeads : t4 + plotFrequency(binTest) : EndIf
Next
""" if "Global Dim plotFrequency" in src else "Define t3.q = -1, t4.q = -1"
    return replace_once(src, "\nForEver\n\nShutdownWorkerPool()", """
  If simulationIsRunning = 0 : Break : EndIf
ForEver
Define benchMS.d = (tEnd - tBegin) * 1000.0 / freq
If totalSamplesWritten <> totalSamplesPlanned Or deviationStatsCount <> totalSamplesWritten Or benchMS <= 0 : End 3 : EndIf
""" + tails + """
PrintN(Str(workerThreadsTotal)+" "+Str(configuredFlipsPerSample)+" "+Str(configuredInstancesPerWorkBlock)+" "+Str(configuredWorkBlocksPerThread)+" "+Str(totalSamplesWritten)+" "+StrD(benchMS,4)+" "+StrD(deviationStatsMean,10)+" "+StrD(deviationStatsM2 / deviationStatsCount + deviationStatsMean * deviationStatsMean,8)+" "+StrD(maxDeviationAbsoluteOverall,3)+" "+Str(t3)+" "+Str(t4))
ShutdownWorkerPool()""")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", type=Path, default=CURRENT)
    ap.add_argument("--baseline", type=Path)
    ap.add_argument("--methods", nargs="+", choices=METHODS, default=METHODS[:4])
    ap.add_argument("--repeats", type=int, default=3)
    ap.add_argument("--blocks", type=int, default=0, help="0 keeps the standard 20")
    ap.add_argument("--offset", type=int, default=0, help="continue with fresh seeds after this many runs")
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()
    if args.repeats < 1 or args.blocks < 0 or args.offset < 0:
        ap.error("repeats must be positive. blocks and offset must be nonnegative.")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    sources = [args.source] if not args.baseline else [args.baseline, args.source]
    seeded = {p.stem for p in sources if "Global selectedRunSeed.q" in p.read_text(encoding="utf-8-sig")}
    with tempfile.TemporaryDirectory() as d, args.output.open("x", newline="") as out:
        executables = [(s.stem, build(benchmark_source(s), Path(d), s.stem)) for s in sources]
        writer = csv.writer(out)
        writer.writerow("version method seed threads flips instances blocks samples ms mean second_moment max tail3 tail4 cf_per_ms".split())
        for repeat in range(args.offset, args.offset + args.repeats):
            for index, method in enumerate(args.methods):
                seed = 123456789 + repeat
                for version, exe in executables[::1 if (repeat + index) % 2 == 0 else -1]:
                    result = execute(exe, METHODS.index(method), seed, args.blocks, timeout=2400)
                    threads, n, instances, blocks, samples, ms, mean, moment, peak, tail3, tail4 = result.split()
                    speed = round(int(samples)*int(n)/float(ms))
                    row = [version, method, seed if method != "Bit" or version in seeded else "random", *result.split(), speed]
                    print(*row, flush=True)
                    writer.writerow(row)
                    out.flush()


if __name__ == "__main__":
    main()
