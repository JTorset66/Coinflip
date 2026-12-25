"""Check the native Snap target and display-only theme changes in a hidden copy."""
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import CURRENT, build, execute, hidden, replace_once


def driver():
    source = hidden(CURRENT.read_text(encoding="utf-8-sig")).split("\nInitDpiScale()\n")[0]
    # The driver runs under a temporary directory. Never edit the user's settings.
    source = replace_once(source, "Procedure.s ViewPreferencesPath()", """
Procedure.s ViewPreferencesPath()
  ProcedureReturn GetCurrentDirectory() + "test-view.ini" """.rstrip())
    return source + r'''
OpenConsole()
InitDpiScale()
LoadViewPreference()
BuildGUI()
LoadEmbeddedDeviationData()
Define box.RECT, item.i, theme.i, x.i, y.i, point.i
Define savedSamples.q = deviationStatsCount, savedPeak.d = deviationStatsMaxValue
Define savedScale.i = gViewScalePct, savedFit.i = fitWindow
Define savedFlips.s = GetGadgetText(#G_Flips)
Define savedWorkers.i = workerThreadCount
Define zoom.i, dpi.i, fit.i, checks.i
If gTheme <> 0 Or uiAccent <> RGB(0,105,108) : End 1 : EndIf
; A horizontal scrollbar consumes space at the bottom only. The top edge
; must stay in place when a snap zone is narrower than the fixed view.
Define scroll.i = GadgetID(#G_MainScroll)
Define before.POINT, after.POINT
SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerWidth, 100)
ClientToScreen_(scroll, @before)
SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerWidth, 2 * GadgetWidth(#G_MainScroll))
ClientToScreen_(scroll, @after)
If (GetWindowLongPtr_(scroll, #GWL_STYLE) & #WS_HSCROLL) = 0 Or before\y <> after\y : End 16 : EndIf
ApplyLayout()
SetGadgetText(#G_Log, "Keep this log")
For theme = #THEME_LAST To 0 Step -1
  ApplyTheme(theme)
  If gTheme <> theme : End 2 : EndIf
  For item = #Menu_ThemeTeal To #Menu_ThemePeach
    If Bool(GetMenuItemState(#MENU_THEME, item) <> 0) <> Bool(item = #Menu_ThemeTeal + theme) : End 3 : EndIf
  Next
  If GetGadgetColor(#G_LblSettings, #PB_Gadget_FrontColor) <> uiAccent : End 4 : EndIf
  If GetGadgetText(#G_Log) <> "Keep this log" Or GetGadgetText(#G_Flips) <> savedFlips : End 5 : EndIf
  If workerThreadCount <> savedWorkers Or deviationStatsCount <> savedSamples Or deviationStatsMaxValue <> savedPeak : End 6 : EndIf
  PrintN("Theme " + Str(theme) + " " + Str(uiAccent) + " " + Str(uiBackdrop) + " " + Str(uiBand))
  SetPalette(-1)
  LoadViewPreference()
  If gTheme <> theme Or gViewScalePct <> savedScale Or fitWindow <> savedFit : End 7 : EndIf
Next
SetPalette(#THEME_LAST + 1)
If gTheme <> 0 Or uiAccent <> RGB(0,105,108) : End 8 : EndIf

; A restored or snapped window must not reserve a blank strip above
; its title. The resize grip spans the buttons without obscuring them.
Procedure.i FrameHit(hwnd.i, x.i, y.i)
  ProcedureReturn SendMessage_(hwnd, #WM_NCHITTEST, 0, ((y & $FFFF) << 16) | (x & $FFFF))
EndProcedure

Procedure CheckRestoredFrame()
  Protected hwnd.i = WindowID(#WinMain), win.RECT, bar.RECT, btn.RECT
  Protected mid.i, id.i, x.i, y.i, child.i
  GetWindowRect_(hwnd, @win)
  GetWindowRect_(GadgetID(#G_TitleBar), @bar)
  If IsZoomed_(hwnd) Or bar\top <> win\top : End 17 : EndIf
  mid = (win\left + win\right) / 2
  If FrameHit(hwnd, mid, win\top + 1) <> #HTTOP : End 18 : EndIf
  If FrameHit(hwnd, bar\left + 1, win\top + 1) <> #HTTOPLEFT : End 19 : EndIf
  If FrameHit(hwnd, bar\right - 2, win\top + 1) <> #HTTOPRIGHT : End 20 : EndIf
  If FrameHit(hwnd, mid, win\top + titlePixels / 2) <> #HTCAPTION : End 21 : EndIf
  For id = #G_Minimize To #G_CloseMain
    child = GadgetID(id)
    GetWindowRect_(child, @btn)
    x = (btn\left + btn\right) / 2
    y = (btn\top + btn\bottom) / 2
    If FrameHit(child, x, win\top + 1) <> #HTTRANSPARENT : End 22 : EndIf
    If FrameHit(hwnd, x, win\top + 1) <> #HTTOP : End 23 : EndIf
    If id = #G_Maximize
      If FrameHit(hwnd, x, y) <> #HTMAXBUTTON : End 24 : EndIf
    ElseIf FrameHit(child, x, y) <> #HTCLIENT
      End 25
    EndIf
  Next
EndProcedure
CheckRestoredFrame()

; Probe the actual Win32 callback on a scaled button, including both edges.
For dpi = 96 To 192 Step 48
  For zoom = 50 To 150 Step 25
    For fit = 0 To 1
      virtualScale = ChooseScale(820, 640, dpi, DesktopScaledX(96), zoom, fit)
      EnsureUiFontsForScale()
      LayoutTitleBar(820)
      If GadgetX(#G_MenuTheme) < GadgetX(#G_MenuView) + GadgetWidth(#G_MenuView) : End 9 : EndIf
      If GadgetX(#G_MenuTheme) + GadgetWidth(#G_MenuTheme) > GadgetX(#G_MenuHelp) : End 10 : EndIf
      If Not GetWindowRect_(GadgetID(#G_Maximize), @box) : End 11 : EndIf
      If Not IsMaximizePoint(box\left, box\top) Or Not IsMaximizePoint(box\right-1, box\bottom-1) : End 12 : EndIf
      If IsMaximizePoint(box\left-1, box\top) Or IsMaximizePoint(box\right, box\top) Or IsMaximizePoint(box\left, box\bottom) : End 13 : EndIf
      x = (box\left + box\right) / 2
      y = (box\top + box\bottom) / 2
      point = ((y & $FFFF) << 16) | (x & $FFFF)
      If SendMessage_(GadgetID(#G_Maximize), #WM_NCHITTEST, 0, point) <> #HTTRANSPARENT : End 14 : EndIf
      If SendMessage_(WindowID(#WinMain), #WM_NCHITTEST, 0, point) <> #HTMAXBUTTON : End 15 : EndIf
      checks + 1
    Next
  Next
Next
CloseWindow(#WinMain)
PrintN("Snap " + Str(checks))
'''


def main():
    with TemporaryDirectory() as work:
        result = execute(build(driver(), Path(work), "window"))
        rows = result.splitlines()
        palettes = [row.split()[2:] for row in rows if row.startswith("Theme ")]
        assert len(palettes) == 6 and all(len(set(column)) == 6 for column in zip(*palettes)), rows
        assert rows[-1] == "Snap 30", rows
        print("Restored title, resize edges, caption buttons, six palettes, settings and 30 Snap hit tests passed.")


if __name__ == "__main__":
    main()
