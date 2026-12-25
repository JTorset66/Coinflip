"""Drive the Win32 controls in a hidden Coinflip window. Never move the user's mouse."""
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import build, execute, replace_once
from window import driver as window_driver


def driver():
    source = window_driver(True).split("Define box.RECT")[0]
    # Make the tests independent of the Windows lines-per-notch preference.
    source = replace_once(source, "Procedure RouteMainWheel(", """
Global wheelLines.l = 3
Procedure RouteMainWheel(""")
    source = replace_once(source, "  For target = 1 To Abs(notches)",
                          "  steps = wheelLines\n  For target = 1 To Abs(notches)")
    return source + r'''
Macro CheckWheel(test)
  If Not (test)
    PrintN("FAILED at " + Str(#PB_Compiler_Line))
    End 1
  EndIf
EndMacro

Procedure.i PointerAt(gadget.i)
  Protected box.RECT
  GetWindowRect_(GadgetID(gadget), @box)
  ProcedureReturn ((box\left + 6) & $FFFF) | (((box\top + 6) & $FFFF) << 16)
EndProcedure

Procedure Spin(hwnd.i, delta.i, location.i, flags.i = 0)
  SendMessage_(hwnd, #WM_MOUSEWHEEL, ((delta & $FFFF) << 16) | flags, location)
EndProcedure

Procedure CheckChoice(id.i, tool.i)
  Protected h.i = GadgetID(id), original.i = GetGadgetState(id), cb.COMBOBOXINFO
  Protected pt.i = PointerAt(id), k.i
  cb\cbSize = SizeOf(COMBOBOXINFO)
  CheckWheel(GetComboBoxInfo_(h, @cb) And cb\hwndList)
  CheckWheel(GetProp_(h, #CF_WHEEL_COMBO) = h And GetProp_(cb\hwndList, #CF_WHEEL_COMBO) = h)
  CheckWheel(Bool(GetProp_(h, #CF_WHEEL_TOOL)) = tool)
  Spin(h, -120, pt)
  Spin(h, 120, pt)
  Spin(cb\hwndList, -120, pt)
  SendMessage_(h, #WM_KEYDOWN, #VK_DOWN, 0)
  SendMessage_(h, #WM_KEYDOWN, #VK_END, 0)
  SendMessage_(h, #WM_CHAR, 'A', 0)
  CheckWheel(GetGadgetState(id) = original)
  ; The app still needs to restore saved choices and change defaults.
  If CountGadgetItems(id) > 1
    k = (original + 1) % CountGadgetItems(id)
    SetGadgetState(id, k)
    CheckWheel(GetGadgetState(id) = k)
    SetGadgetState(id, original)
  EndIf
EndProcedure

Define area.i = GadgetID(#G_MainScroll), logH.i = GadgetID(#G_Log)
Define listText.s, section.i, i.i, loc.i, startY.i, pos.i, combo.i, cb.COMBOBOXINFO
Define origH.i = GetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerHeight)
Define origW.i = GetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerWidth)
Define firstChoice.i, row.RECT, cell.i, dateValue.q
For i = 1 To 250 : listText + "Log entry " + Str(i) + #CRLF$ : Next
SetGadgetText(#G_Log, listText)
SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerHeight, origH + 1500)
CheckWheel(HasScrollRange(area, #SB_VERT))
For section = 0 To 1
  testDark = section
  ApplyTheme(#THEME_WINDOWS, #True)
  SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerHeight, origH + 1500)
  SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_Y, 0)
  For i = #G_Instances To #G_LblLogHeader
    If IsGadget(i) And GadgetType(i) = #PB_GadgetType_ComboBox
      CheckChoice(i, #False)
    EndIf
  Next
Next
PrintN("Main selectors, keyboard guard and light/dark controls passed")

SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_Y, 0)
combo = GadgetID(#G_SamplerMode)
loc = PointerAt(#G_SamplerMode)
Spin(combo, -60, loc)
CheckWheel(GetScrollPos_(area,#SB_VERT) = 0)
Spin(combo, -60, loc)
startY = GetScrollPos_(area,#SB_VERT)
CheckWheel(startY > 0)
Spin(logH,120,loc)
CheckWheel(GetScrollPos_(area,#SB_VERT) = 0)
Spin(WindowID(#WinMain),-120,loc)
CheckWheel(GetScrollPos_(area,#SB_VERT) = startY)
PrintN("Partial notches, focus independent routing and main frame passed")

; A wheel over the log must work even when a combo or edit owns focus.
SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_Y, 0)
SendMessage_(logH,#WM_VSCROLL,#SB_TOP,0)
loc = PointerAt(#G_Log)
CheckWheel(WheelInside(area,loc))
Spin(combo,-120,loc)
CheckWheel(GetScrollPos_(logH,#SB_VERT)>0 And GetScrollPos_(area,#SB_VERT)=0)
Spin(GadgetID(#G_Flips),120,loc)
CheckWheel(GetScrollPos_(logH,#SB_VERT)=0)
; RichEdit can recalculate its line count at the first jump to the bottom.
For i = 1 To 3 : SendMessage_(logH,#WM_VSCROLL,#SB_BOTTOM,0) : Next
pos = GetScrollPos_(logH,#SB_VERT)
Spin(logH,-120,PointerAt(#G_Log))
CheckWheel(GetScrollPos_(area,#SB_VERT)=startY And GetScrollPos_(logH,#SB_VERT)=pos)
SendMessage_(logH,#WM_VSCROLL,#SB_TOP,0)
Spin(logH,120,PointerAt(#G_Log))
CheckWheel(GetScrollPos_(area,#SB_VERT)=0)
For i = 1 To 3 : SendMessage_(logH,#WM_VSCROLL,#SB_BOTTOM,0) : Next
SendMessage_(logH,#WM_VSCROLL,#SB_LINEUP,0)
Spin(logH,-120,PointerAt(#G_Log))
CheckWheel(GetScrollPos_(area,#SB_VERT)>0 And GetScrollPos_(area,#SB_VERT)<startY)
PrintN("Log first, both edges and remaining lines in one notch passed")

SetGadgetText(#G_Log,"Short log")
SendMessage_(logH,#WM_VSCROLL,#SB_TOP,0)
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_Y,0)
Spin(logH,-120,PointerAt(#G_Log))
CheckWheel(GetScrollPos_(area,#SB_VERT)=startY)
wheelLines = 0
Spin(area,-120,PointerAt(#G_PlanMode))
CheckWheel(GetScrollPos_(area,#SB_VERT)=startY)
wheelLines = -1
Spin(area,-120,PointerAt(#G_PlanMode))
CheckWheel(GetScrollPos_(area,#SB_VERT)>2*startY)
wheelLines = 3
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_InnerHeight,100)
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_InnerWidth,origW+1500)
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_X,0)
Spin(combo,-120,PointerAt(#G_SamplerMode))
CheckWheel(GetScrollPos_(area,#SB_HORZ)>0)
SendMessage_(combo,#CF_HWHEEL,(-120 & $FFFF) << 16,PointerAt(#G_SamplerMode))
CheckWheel(GetScrollPos_(area,#SB_HORZ)=0)
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_InnerWidth,100)
Spin(combo,-120,PointerAt(#G_SamplerMode))
CheckWheel(GetScrollPos_(area,#SB_VERT)=0 And GetScrollPos_(area,#SB_HORZ)=0)
PrintN("Short log, zero/page setting, horizontal-only and no overflow passed")
OpenCoinTool(#ToolSpeeds)
CheckChoice(panelTool\choice,#True)
CheckChoice(panelTool\sortBy,#True)
CheckChoice(panelTool\direction,#True)
CloseCoinTool()
PrintN("Compare speeds selectors passed")

; Exercise an open native list. Hovering over another item before the
; wheel event must not commit it. A genuine down/up pair must still work.
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_InnerWidth,origW)
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_InnerHeight,origH+1500)
SetGadgetAttribute(#G_MainScroll,#PB_ScrollArea_Y,0)
firstChoice = GetGadgetState(#G_SamplerMode)
cb\cbSize = SizeOf(COMBOBOXINFO)
CheckWheel(GetComboBoxInfo_(combo,@cb))
For i=1 To 2
  SendMessage_(combo,#CB_SHOWDROPDOWN,1,0)
  CheckWheel(SendMessage_(combo,#CB_GETDROPPEDSTATE,0,0))
  SendMessage_(cb\hwndList,#LB_GETITEMRECT,1-firstChoice,@row)
  cell = ((row\top+3) << 16) | (row\left+5)
  SendMessage_(cb\hwndList,#WM_MOUSEMOVE,0,cell)
  If i = 1
    Spin(cb\hwndList,-120,PointerAt(#G_SamplerMode))
    CheckWheel(GetGadgetState(#G_SamplerMode)=firstChoice And GetScrollPos_(area,#SB_VERT)>0)
  Else
    SendMessage_(cb\hwndList,#WM_LBUTTONDOWN,#MK_LBUTTON,cell)
    SendMessage_(cb\hwndList,#WM_LBUTTONUP,0,cell)
    CheckWheel(GetGadgetState(#G_SamplerMode)=1-firstChoice)
  EndIf
  CheckWheel(Not SendMessage_(combo,#CB_GETDROPPEDSTATE,0,0))
Next
PrintN("Open dropdown hover, wheel cancellation and clicked row passed")
dateValue = GetGadgetState(#G_StopTime)
pos = GetScrollPos_(area,#SB_VERT)
Spin(GadgetID(#G_StopTime),-120,PointerAt(#G_StopTime))
CheckWheel(GetGadgetState(#G_StopTime)=dateValue And GetScrollPos_(area,#SB_VERT)>pos)
CloseWindow(#WinMain)
'''


def main():
    with TemporaryDirectory() as work:
        source = driver()
        try:
            print(execute(build(source, Path(work), "wheel")))
        except RuntimeError as error:
            import re
            index = re.search(r"FAILED at (\d+)", str(error))
            if index:
                print(source.splitlines()[int(index.group(1))-1])
            raise


if __name__ == "__main__":
    main()
