"""Independent controlled input and real-stream tests for the binomial engines.

Only the diagnostic build replaces input generation. It supplies coordinates
on the real 52-bit grid and retries at the centre when a proposal is rejected.
"""
import tempfile
from pathlib import Path
from benchmark import CURRENT, build, execute, hidden, replace_once


def controlled(source):
    # Start with normalised raw grid indices in the two worker slots.
    # The common slow path and the conversion to doubles stay unchanged.
    source = replace_once(source, "    DrawOpen(a, b, u)\n    DrawOpen(a, b, v)", """
    u = (a + 0.5) * #OPEN_SCALE
    v = (b + 0.5) * #OPEN_SCALE
    a = 0 : b = 0""")
    source = replace_once(source, "    !shr r10, 12", "    !mov r10, [r8]")
    source = replace_once(source, """    !mov [r8], rax
    !mov [r8+8], rdx
    !shr r11, 12""", """    !mov r11, [r8+8]
    !xor eax, eax
    !mov [r8], rax
    !mov [r8+8], rax""")
    # Supply the transformed-rejection engines with the inverse proposal
    # and the smallest ordinate. A retry would invalidate this test.
    source = replace_once(source, "Macro DrawOpen(first, second, result)", """
Macro Proposal(first, second, result)
  If first < 0 : End 14 : EndIf
  result = (first + 0.5) * #OPEN_SCALE
  first = second
  second = -1
EndMacro
Macro DrawOpen(first, second, result)""")
    source = source.replace('  DrawLocalOpen(', '  Proposal(xst, partner, ')
    return source + r'''
OpenConsole()
Procedure Probe(n.i, target.i, side.i, shouldAccept.i)
  Protected boundary.d, h.i, x.d, v.d, i.q, j.q, pb.i, asmResult.i
  If side < 0
    boundary = btpeParameterP2
    h = (n >> 1) - target
    x = h + 0.001
    v = Exp((x - btpeLeftBoundXl) * btpeRegionLeftXll)
  Else
    boundary = btpeParameterP3
    h = ((n+1) >> 1) + target
    x = h + 0.999
    v = Exp((btpeRightBoundXr - x) * btpeRegionLeftXlr)
  EndIf
  i = FirstTailPoint(boundary,btpeParameterP4)
  j = Int(v / #OPEN_SCALE)
  If (i+0.5)*#OPEN_SCALE*btpeParameterP4 <= boundary Or (i-0.5)*#OPEN_SCALE*btpeParameterP4 > boundary : End 10 : EndIf
  perThreadRngState(0) = i : BinomialPartner(0) = j
  pb = BinomialHeads_BTPE_Exact(n,0)
  perThreadRngState(0) = i : BinomialPartner(0) = j
  asmResult = BinomialHeads_BTPE_ASM(n,0)
  PrintN(Str(n)+" flips, side "+Str(side)+", requested "+Str(target)+", heads "+Str(pb)+" / "+Str(asmResult))
  If pb<>asmResult Or Bool(pb=h)<>shouldAccept : End 11 : EndIf
EndProcedure
Procedure ProbeTransformed(n.i, target.i, side.i)
  Protected odd.i = n & 1, d.d = target + 0.5 * odd, r.d, us.d, p.d, h.i
  h = Int(n * 0.5 + side * d)
  InitBinomialHalf_BTRD(n)
  If Not InitBinomialHalf_CPython(n) : End 15 : EndIf
  r = d + 2 * cpy_a - 0.5 * cpy_b
  us = 2 * cpy_a / (Sqr(r*r + 4*cpy_a*cpy_b) + r)
  p = 0.5 + side * (0.5 - us)
  perThreadRngState(0) = Int(p / #OPEN_SCALE) : BinomialPartner(0) = 0
  If BinomialHeads_CPython_Exact(n,0) <> h : End 16 : EndIf
  p = (0.93 + side * us) * btrd_vr
  perThreadRngState(0) = Int(p / #OPEN_SCALE) : BinomialPartner(0) = 0
  If BinomialHeads_BTRD_Exact(n,0) <> h : End 17 : EndIf
  PrintN("BTRD and CPython accepted "+Str(h)+" heads at "+Str(n)+" flips")
EndProcedure
If Not InitBinomialHalf_BTPE(350757) : End 12 : EndIf
ProbeTransformed(350757,2658,-1)
ProbeTransformed(350757,2658,1)
Probe(350757,2658,-1,1)
Probe(350757,2658,1,1)
Probe(350757,3027,-1,1)
Probe(350757,3028,-1,0)
Probe(350757,3028,1,1)
Probe(350757,3029,1,0)
If Not InitBinomialHalf_BTPE(10000) : End 13 : EndIf
ProbeTransformed(10000,300,-1)
ProbeTransformed(10000,300,1)
Probe(10000,300,-1,1)
Probe(10000,300,1,1)
Probe(10000,507,1,1)
Probe(10000,508,1,0)
PrintN("Controlled tail proposals passed")
'''


def normal(source):
    return source + r'''
OpenConsole()
Define n.i, i.i, j.i, pb.i, fast.i, bound.i, a.q=1234567,b.q=918273645
Define mixWord.q, gridPoint.q, u.d
For i=1 To 8
  DrawOpen(a,b,u)
  PrintN("grid "+Str(gridPoint))
Next
For j=1 To 10
  n=Val(StringField("1|19|21|60|61|62|100|10000|350757|350758",j,"|"))
  If Not InitBinomialHalf_BTPE(n) : End 31 : EndIf
  For i=0 To 1
    perThreadRngState(i)=1234567
    BinomialPartner(i)=918273645
  Next
  bound=SamplerHeadBound(n,#MODE_BINOMIAL,0,0)
  For i=1 To 100000
    pb=BinomialHeads_BTPE_Exact(n,0)
    fast=BinomialHeads_BTPE_ASM(n,1)
    If pb<>fast Or pb<0 Or pb>n Or Int(Abs(pb - n * 0.5)) > bound : End 32 : EndIf
  Next
  If perThreadRngState(0)<>perThreadRngState(1) Or BinomialPartner(0)<>BinomialPartner(1) : End 33 : EndIf
Next
For j=1 To 2
  n=Val(StringField("350757|10000",j,"|"))
  For i=0 To 4
    bound=SamplerHeadBound(n,#MODE_BINOMIAL,i,24)
    PrintN("Upper bound for n="+Str(n)+" method "+Str(i)+" = "+Str(bound))
    If i<>2 And ((j=1 And bound<2658) Or (j=2 And (bound>=1800 Or bound<300))) : End 34 : EndIf
  Next
Next
If SamplerHeadBound(350757,#MODE_BINOMIAL,0,0)<>3028 : End 35 : EndIf
If SamplerHeadBound(10000,#MODE_BINOMIAL,4,0)<>507 : End 36 : EndIf
If SamplerHeadBound(350757,#MODE_BINOMIAL,2,24)>=2658 : End 37 : EndIf
If SamplerHeadBound(350757,#MODE_BIT,0,0)<>175378 Or SamplerHeadBound(10000,#MODE_BUFFERED,1,0)<>5000 : End 38 : EndIf
PrintN("1,000,000 seeded pairs and sampler bounds passed")
'''



def display():
    from planner import driver
    code = driver().split('If ProgramParameter(0) = "measure"')[0]
    return code + r'''
SetGadgetState(#G_ThreadPolicy,2)
SetGadgetText(#G_CustomThreads,"8")
ApplyThreadUIRules()
SetGadgetState(#G_LiveGraph,0)
SetGadgetState(#G_BinomMethod,4)
HandleConfigurationComboChange(#G_BinomMethod,#PB_EventType_Change)
SetGadgetText(#G_Flips,"10000")
SetGadgetText(#G_PlotThreshold,"1800")
SetGadgetText(#G_FlipGoal,FlipText(100003,10000))
autoGoal=#False
ApplyPlotUIRules()
UpdateDerivedInfo()
Verify(Bool(FindString(GetGadgetText(#G_CltLimit),"unreachable")),"limit warning")
RunToEnd()
Verify(Bool(configuredBinomialMethod=4 And Not runLiveGraphEnabled And totalSamplesWritten=100003),"final total")
Verify(Bool(FindString(GetGadgetText(#G_Log),"threshold unreachable")),"unreachable wait")
Verify(Bool(FindString(BuildLogAnalysisSummary(GetGadgetText(#G_Log)), "unreachable")),"analysis range")
SetGadgetText(#G_Flips,"350757")
SetGadgetText(#G_PlotThreshold,"2658")
SetGadgetText(#G_FlipGoal,FlipText(500000000,350757))
ApplyPlotUIRules()
UpdateDerivedInfo()
RunToEnd(50)
Verify(Bool(totalSamplesWritten<500000000 And plotHalfStep=0.5),"early stop")
Define i.i, count.q, last.i
For i=0 To 65535
  count+plotFrequency(i)
  If plotFrequency(i) : last=i : EndIf
Next
Verify(Bool(count=totalSamplesWritten And last+0.5=maxDeviationAbsoluteOverall),"stopped tally")
SetGadgetState(#G_LiveGraph,1)
ApplyPlotUIRules()
Verify(Bool(count=deviationStatsCount And deviationStatsMaxValue=last+0.5),"restore")
ResetDeviationStats()
plotHalfStep=0.5
CountFarDistance(131069)
CountFarDistance(131071)
CountFarDistance(131075)
FinishHistogram()
Verify(Bool(plotFrequency(65535)=2 And deviationStatsCount=3 And deviationStatsMaxValue=65537.5 And Abs(deviationStatsMean-65535.83333333333)<0.000001),"overflow bin")
ShutdownWorkerPool()
CloseWindow(#WinMain)
PrintN("Final graph, stop, warning, analysis and overflow passed")
'''


def main():
    source=hidden(CURRENT.read_text(encoding='utf-8-sig')).split('\nInitDpiScale()\n')[0]
    with tempfile.TemporaryDirectory() as path:
        work=Path(path)
        print(execute(build(controlled(source),work,'proposals')))
        report=execute(build(normal(source),work,'equivalent'))
        print(report)
        mask=(1<<64)-1
        def rot(x,k):
            return ((x<<k)|(x>>(64-k))) & mask
        a,b=1234567,918273645
        for row in report.splitlines()[:8]:
            draw=(rot((a+b)&mask,17)+a)&mask
            b ^= a
            a=(rot(a,49)^b^(b<<21))&mask
            b=rot(b,28)
            assert int(row.split()[1]) == draw>>12, row
        print('Independent xoroshiro128++ sequence passed')
        print(execute(build(display(),work,'display')))


if __name__=='__main__':
    main()
