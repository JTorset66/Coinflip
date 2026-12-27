"""Check the displayed cf/ms against the actual worker sample and clock snapshots."""
import re
import tempfile
from pathlib import Path

from benchmark import build, execute, replace_once
from cpu_paths import driver


def instrument():
    # Capture the exact text passed to the header canvas. Shorten only the
    # periodic log interval so this test can run on a desktop in seconds.
    code = replace_once(driver(), "#LOG_THROUGHPUT_INTERVAL_MS = 30000",
                        "#LOG_THROUGHPUT_INTERVAL_MS = 1000")
    code = replace_once(code, "selectedRunSeed = 81239456", """
selectedRunSeed = 81239456
SetGadgetText(#G_Runs, ProgramParameter(3))
SetGadgetText(#G_PlotThreshold, "300")""")
    code = replace_once(code, "    DrawText(padX, (h - TextHeight(visible)) / 2, visible, uiAccent)", """
    If FindString(visible, "cf/ms") : PrintN("HEADER " + visible) : EndIf
    DrawText(padX, (h - TextHeight(visible)) / 2, visible, uiAccent)""")
    probe = "      ReadLiveRates(currentSamples, configuredFlipsPerSample, elapsedMs, @currentThroughput, @currentLiveThroughput)"
    code = replace_once(code, probe, probe + """
      PrintN("TICK " + Str(currentSamples) + " " + Str(snapshotTicks - runStartTicks) + " " + Str(runTickFrequency))""")
    return replace_once(code, "If timerMS <= 0 : End 6 : EndIf", """
If timerMS <= 0 : End 6 : EndIf
PrintN("END " + Str(totalSamplesWritten) + " " + Str(runEndTicks - runStartTicks) + " " + Str(runTickFrequency))
Define auditFile.i = CreateFile(#PB_Any, "audit.txt")
WriteString(auditFile, GetGadgetText(#G_Log), #PB_UTF8)
CloseFile(auditFile)""")


def check_rate(shown, expected):
    assert abs(int(shown.replace(",", "")) - expected) <= 0.501, (shown, expected)


def audit(trace, log, graph):
    previous_n, previous_ms, live = 0, 0, None
    live_headers, periodic = 0, []
    next_log = 1000
    final = None
    for line in trace.splitlines():
        if line.startswith(("TICK ", "END ")):
            n, ticks, frequency = map(int, line.split()[1:])
            ms = ticks * 1000 / frequency
            average = n * 350757 / ms
            if line.startswith("END "):
                final = average
                continue
            if ms >= 500 and n and ms > previous_ms:
                recent = (n - previous_n) * 350757 / (ms - previous_ms)
                live = recent if live is None else 0.8 * live + 0.2 * recent
                previous_n, previous_ms = n, ms
            if ms >= next_log:
                periodic.append((average, live, n))
                next_log = (int(ms / 1000) + 1) * 1000
        elif line.startswith("HEADER "):
            rates = re.findall(r"([\d,]+) cf/ms", line)
            if "Finished" in line:
                last_rate, = rates
            else:
                avg_rate, live_rate = rates
                check_rate(avg_rate, average)
                check_rate(live_rate, live)
                live_headers += 1
    assert final and live_headers and periodic, trace
    check_rate(last_rate, final)
    check_rate(re.search(r"Speed: ([\d,]+) cf/ms", log)[1], final)
    check_rate(re.search(r"Rate: ([\d,]+) samples/s", log)[1], n * 1000 / ms)
    logged = re.findall(r"avg ([\d,]+) cf/ms \| live ([\d,]+) cf/ms", log)
    assert len(logged) == len(periodic), log
    details = re.findall(r"So far \| ([\d,]+) samples \| max ([\d,]+) heads \| (\d+\.\d{2}) sigma", log)
    assert len(details) == len(periodic), log
    for (a, b), (avg, recent, count), (reported, peak, sigma) in zip(logged, periodic, details):
        assert int(reported.replace(",", "")) == count
        assert abs((int(peak.replace(",", "")) + 0.5) / (350757**0.5 / 2) - float(sigma)) <= 0.00501
        check_rate(a, avg)
        check_rate(b, recent)
    assert log.count("Absolute deviation: mean ") == 1
    assert "σ" not in log and "1 sigma = 296.12 heads" in log
    result = re.search(r"Result: max ([\d,]+) heads \| (\d+\.\d{3})%.*? \| (\d+\.\d{2}) sigma", log)
    assert result, log
    peak = int(result[1].replace(",", "")) + 0.5
    assert result[2] == f"{100 * peak / 350757:.3f}"
    assert result[3] == f"{peak / (350757**0.5 / 2):.2f}"
    assert "Maximum percentile" in log and "Threshold 300 or more" in log
    assert re.search(r"SD \d+\.\d{2} \| at or above 300 heads: [\d,]+ samples", log)
    print(f"{live_headers} live headers and {len(logged)} progress entries matched, final {last_rate} cf/ms")


def main():
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        app = build(instrument(), folder, "rates")
        for mode, graph, blocks in [(1, 1, 100), (1, 0, 100), (0, 1, 100), (2, 1, 2)]:
            print(["Bit-Exact", "BTPE", "Buffered"][mode], "graph", graph, flush=True)
            trace = execute(app, mode, 5, graph, blocks, timeout=180)
            audit(trace, (folder / "audit.txt").read_text(encoding="utf-8"), graph)


if __name__ == "__main__":
    main()
