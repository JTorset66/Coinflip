"""Check Coinflip's actual reporting code against independent fair-coin calculations."""
from decimal import Decimal, localcontext
from math import comb, isclose, sqrt
from pathlib import Path
import tempfile

from benchmark import CURRENT, build, execute, hidden, replace_once


def driver():
    src = hidden(CURRENT.read_text(encoding='utf-8-sig')).split('\nInitDpiScale()\n')[0]
    src = replace_once(src, 'Procedure ApplyLayout()', '''
Global testW.i, testH.i
Procedure ApplyLayout()''')
    src = replace_once(src, '  If viewportW < 1 : viewportW = 1 : EndIf', '''
  If testW
    viewportW = PhysToPB_X(testW)
    viewportH = PhysToPB_Y(testH)
  EndIf
  If viewportW < 1 : viewportW = 1 : EndIf''')
    return src + r'''
OpenConsole()
Define ref.FairResult, n.q, k.q, cutoff.q, r.i, zoom.i
If ProgramParameter(0) = "layout"
  InitDpiScale()
  BuildGUI()
  testW = Val(ProgramParameter(1)) : testH = Val(ProgramParameter(2))
  monitorDpi = Val(ProgramParameter(3))
  For zoom = 50 To 150 Step 25
    gViewScalePct = zoom
    ApplyLayout()
    If GadgetY(#G_MainScroll) <> GadgetHeight(#G_TitleBar) : End 11 : EndIf
    If GadgetX(#G_Maximize) + GadgetWidth(#G_Maximize) > GadgetX(#G_CloseMain) : End 12 : EndIf
    If GadgetX(#G_PanelSampler) + GadgetWidth(#G_PanelSampler) > GadgetX(#G_PanelRun) : End 13 : EndIf
    If GadgetY(#G_PanelRun) + GadgetHeight(#G_PanelRun) > GadgetY(#G_PanelPlot) : End 14 : EndIf
    If GadgetY(#G_PlotCanvas) + GadgetHeight(#G_PlotCanvas) > GadgetY(#G_PanelPlot) + GadgetHeight(#G_PanelPlot) : End 15 : EndIf
    If GadgetWidth(#G_Log) < UiScaleInt(#RIGHT_MIN_W) : End 16 : EndIf
    If GadgetHeight(#G_PlotCanvas) < UiScaleInt(#PLOT_MIN_HEIGHT) : End 17 : EndIf
    If GadgetWidth(#G_CltLimit) < CaptionWidth(gFontUi, CltLimitText(350757, 32, 2658)) : End 30 : EndIf
    Define choice.i, control.i
    For choice = #PlanTotal To #PlanUntil
      SetGadgetState(#G_PlanMode, choice)
      RefreshPlanControls()
      ApplyLayout()
      For control = #G_PlanToggle To #G_TestSpeed
        If (GetWindowLongPtr_(GadgetID(control), #GWL_STYLE) & #WS_VISIBLE) = 0 : Continue : EndIf
        If GadgetWidth(control) < 1 Or GadgetHeight(control) < 1 : End 18 : EndIf
        If GadgetX(control) < GadgetX(#G_PanelWork) Or GadgetY(control) < GadgetY(#G_PanelWork) : End 19 : EndIf
        If GadgetX(control) + GadgetWidth(control) > GadgetX(#G_PanelWork) + GadgetWidth(#G_PanelWork) : End 20 : EndIf
        If GadgetY(control) + GadgetHeight(control) > GadgetY(#G_PanelWork) + GadgetHeight(#G_PanelWork) : End 21 : EndIf
      Next
      If GadgetX(#G_PlanMode) + GadgetWidth(#G_PlanMode) >= GadgetX(#G_Seed) : End 26 : EndIf
      If GadgetWidth(#G_Seed) < CaptionWidth(gFontUi,GetGadgetText(#G_Seed))+5 : End 27 : EndIf
      If GadgetWidth(#G_PlanMode) < CaptionWidth(gFontUi,"Stop at date and time")+20 : End 28 : EndIf
      If GadgetWidth(#G_PlanLabel) < CaptionWidth(gFontUi,"Run by") : End 29 : EndIf
      If GadgetX(#G_Estimate) + GadgetWidth(#G_Estimate) >= GadgetX(#G_TestSpeed) : End 22 : EndIf
      If GadgetX(#G_LblSettings) + GadgetWidth(#G_LblSettings) >= GadgetX(#G_PlanToggle) : End 23 : EndIf
      If choice = #PlanDuration And GadgetX(#G_PlanMore) + GadgetWidth(#G_PlanMore) >= GadgetX(#G_Unit) : End 24 : EndIf
      If choice = #PlanUntil And GadgetX(#G_StopDay) + GadgetWidth(#G_StopDay) >= GadgetX(#G_StopTime) : End 25 : EndIf
    Next
    PrintN(Str(zoom)+" "+StrD(virtualScale,4)+" "+Str(titlePixels)+" "+Str(PBToPhys_X(GetScaledMinimumContentWidth()))+" "+Str(PBToPhys_Y(GetScaledMinimumContentHeight()+GadgetHeight(#G_TitleBar))))
  Next
  CloseWindow(#WinMain)
  End
EndIf
If ProgramParameter(0) = "stopped"
  InitDpiScale()
  BuildGUI()
  LogFairComparison(350757,169653829471,2104.5,2658,739639.5505,1)
  PrintN(GetGadgetText(#G_Log))
  CloseWindow(#WinMain)
  End
EndIf
n = Val(ProgramParameter(0)) : k = Val(ProgramParameter(1)) : cutoff = Val(ProgramParameter(2))
If FairCoinReference(n,k,cutoff,cutoff,@ref) = 0 : End 1 : EndIf
PrintN(StrD(ref\mean,12)+" "+StrD(ref\sd,12)+" "+StrD(ref\expectedMax,12)+" "+Str(ref\low)+" "+Str(ref\high))
PrintN(StrD(ref\peakOne,25)+" "+StrD(ref\peakRun,20)+" "+StrD(ref\atMostPeak,15))
If n = 512 And cutoff = 256
  If Abs(ref\peakOne / Pow(0.5,511) - 1.0) > 1.0e-10 : End 18 : EndIf
EndIf
PrintN(ChanceText(ref\thresholdOne))
PrintN(MeanWaitText(ref\thresholdOne,229373658.0))
'''


def reference(n, samples, cutoff):
    # For small n enumerate *all* head counts. For the paper's n start at
    # the requested tail using exact integer combinations, with no fitted curve.
    with localcontext() as ctx:
        ctx.prec = 215
        if n > 1000:
            h = (n + 1) // 2 + cutoff
            term = comb(n, h)
            top = term
            while term * 10**55 > top and h < n:
                term = term * (n-h) // (h+1)
                top += term
                h += 1
            p = Decimal(2*top) / Decimal(1 << n)
            return float(p), float(1-(1-p)**samples)
        masses = [0]*(n//2+1)
        for heads in range(n+1):
            masses[abs(2*heads-n)//2] += comb(n, heads)
        total = 2**n
        cdf = [(Decimal(sum(masses[:i+1]))/total)**samples for i in range(len(masses))]
        mean = sum((i+n%2/2)*v for i, v in enumerate(masses))/total
        q = lambda a: next(i for i,c in enumerate(cdf) if c >= Decimal(a)/100)
        p = Decimal(sum(masses[cutoff:]))/total
        return (mean, sqrt(abs(n/4-mean**2)), n%2/2+float(sum(1-x for x in cdf)),
                q(5), q(95), float(p), float(1-(1-p)**samples), float(cdf[min(cutoff,n//2)]))


def main():
    with tempfile.TemporaryDirectory() as tmp:
        exe = build(driver(), Path(tmp), 'reference')
        for n in (1,2,3,8,17,60,101,512):
            for samples, cutoff in [(1,0),(5,1),(100,n//2),(12000000,n//2+1)]:
                lines = execute(exe,n,samples,cutoff).splitlines()
                actual = list(map(float,(lines[0]+' '+lines[1]).split()))
                expected = reference(n,samples,cutoff)
                assert len(actual)==8 and all(isclose(x,y,abs_tol=2e-10) for x,y in zip(actual,expected)), (n,samples,cutoff,actual,expected)
        print('32 small, even, odd, certain and impossible cases passed.',flush=True)
        for cutoff in (42,2104,2658,2700):
            n, samples = 350757,169653829471
            lines = execute(exe,n,samples,cutoff).splitlines()
            mean,sd,expected,low,high = map(float,lines[0].split())
            assert abs(mean-236.27270251)<1e-8 and abs(sd-178.50619050)<1e-8
            assert abs(expected-2061.50601723)<1e-7 and (low,high)==(1991,2159)
            p,hit,at_most = map(float,lines[1].split())
            p_ref,hit_ref = reference(n,samples,cutoff)
            assert isclose(p,p_ref,rel_tol=2e-6) and isclose(hit,hit_ref,rel_tol=1e-10), (lines,p_ref,hit_ref)
            if cutoff==2658:
                assert '493 years' in lines[-1],lines
            print(cutoff,lines,flush=True)
        print(execute(exe,2147483647,100000,65535),flush=True)
        stopped = execute(exe,'stopped')
        print(stopped, flush=True)
        for token in ('169,653,829,471 samples','1,991 to 2,159','2,104 or more','18%','82%','493 years'):
            assert token in stopped,token
        for w,h,dpi in [(1280,720,96),(1920,1000,120),(2560,1520,144),(3840,2060,192),
                        (7680,2060,96),(7680,2060,144),(7680,2060,192),(7680,2160,144)]:
            rows = [list(map(float,r.split())) for r in execute(exe,'layout',w,h,dpi).splitlines()]
            assert len(rows)==5 and rows[0][2]<rows[-1][2],rows
            assert all(row[3]<=w and row[4]<=h for row in rows),(w,h,dpi,rows)
            print(w,h,dpi,'DPI, five view sizes passed',flush=True)


if __name__ == '__main__':
    main()
