"""Check the native Snap target and display-only theme changes in a hidden copy."""
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import CURRENT, build, execute, hidden, replace_once


def driver(simulated=False):
    source = hidden(CURRENT.read_text(encoding="utf-8-sig")).split("\nInitDpiScale()\n")[0]
    # The driver runs under a temporary directory. Never edit the user's settings.
    source = replace_once(source, "Procedure.s ViewPreferencesPath()", """
Procedure.s ViewPreferencesPath()
  ProcedureReturn GetCurrentDirectory() + "test-view.ini" """.rstrip())
    if simulated:
        # Replace only OS reads. Use the real window callback and posted event.
        source = replace_once(source, "Procedure.i WindowsAppDark()", """
Global testDark.i, testContrast.i, testAccent.l = RGB(0,106,184)
Procedure.i WindowsAppDark()
  ProcedureReturn testDark""")
        source = replace_once(source, "Procedure.i WindowsContrastMode()", """
Procedure.i WindowsContrastMode()
  ProcedureReturn testContrast""")
        source = replace_once(source, "Procedure.l WindowsAccent()", """
Procedure.l WindowsAccent()
  ProcedureReturn testAccent""")
        source = source.replace("  HideWindow(panelTool\\win, #False)", "  ; Hidden during tests")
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
#WS_HSCROLL = $00100000
Define scroll.i = GadgetID(#G_MainScroll)
Define before.POINT, after.POINT
SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerWidth, 100)
ClientToScreen_(scroll, @before)
SetGadgetAttribute(#G_MainScroll, #PB_ScrollArea_InnerWidth, 2 * GadgetWidth(#G_MainScroll))
ClientToScreen_(scroll, @after)
If (GetWindowLongPtr_(scroll, #GWL_STYLE) & #WS_HSCROLL) = 0 Or before\y <> after\y : End 16 : EndIf
ApplyLayout()
SetGadgetText(#G_Log, "Keep this log")
If #THEME_WINDOWS <> 6 Or #THEME_WINDOWS_LIGHT <> 7 Or #THEME_WINDOWS_DARK <> 8 : End 37 : EndIf
If strongColours Or GetMenuItemText(#MENU_THEME, #Menu_ThemeAmber) <> "Amber" : End 38 : EndIf
Define mildAccent.l, mildWash.l, mildBackdrop.l, mildBand.l, winMode.i
For theme = #THEME_LAST To 0 Step -1
  ApplyTheme(theme)
  If gTheme <> theme : End 2 : EndIf
  For item = #Menu_ThemeTeal To #Menu_ThemeAmber
    If Bool(GetMenuItemState(#MENU_THEME, item) <> 0) <> Bool(item = #Menu_ThemeTeal + theme) : End 3 : EndIf
  Next
  If GetGadgetColor(#G_LblSettings, #PB_Gadget_FrontColor) <> uiAccent : End 4 : EndIf
  If GetGadgetText(#G_Log) <> "Keep this log" Or GetGadgetText(#G_Flips) <> savedFlips : End 5 : EndIf
  If workerThreadCount <> savedWorkers Or deviationStatsCount <> savedSamples Or deviationStatsMaxValue <> savedPeak : End 6 : EndIf
  PrintN("Theme " + Str(theme) + " " + Str(uiAccent) + " " + Str(uiBackdrop) + " " + Str(uiBand))
  winMode = IsWindowsTheme(theme)
  ; Both strength entries are disabled for all three Windows modes.
  For item = GetMenuItemCount_(MenuID(#MENU_THEME))-2 To GetMenuItemCount_(MenuID(#MENU_THEME))-1
    If Bool(GetMenuState_(MenuID(#MENU_THEME),item,#MF_BYPOSITION) & (#MF_GRAYED | #MF_DISABLED)) <> winMode : End 57 : EndIf
  Next
  If GetMenuItemState(#MENU_THEME, #Menu_ColourMild) <> Bool(Not winMode) : End 39 : EndIf
  If GetMenuItemState(#MENU_THEME, #Menu_ColourStrong) : End 40 : EndIf
  mildAccent = uiAccent : mildWash = uiWash : mildBackdrop = uiBackdrop : mildBand = uiBand
  ApplyTheme(theme, #False, #True)
  If winMode
    If strongColours Or uiAccent <> mildAccent Or uiWash <> mildWash : End 41 : EndIf
  Else
    If Not strongColours Or uiAccent = mildAccent Or uiWash = mildWash Or uiBackdrop = mildBackdrop Or uiBand = mildBand : End 42 : EndIf
    If GetMenuItemState(#MENU_THEME, #Menu_ColourMild) Or Not GetMenuItemState(#MENU_THEME, #Menu_ColourStrong) : End 43 : EndIf
    If ContrastRatio(uiAccent,uiWash) < 4.5 Or ContrastRatio(uiAccent,uiPaper) < 4.5 Or ContrastRatio(uiMuted,uiSummary) < 4.5 : End 44 : EndIf
    If ContrastRatio(uiTitle,uiTitleInk) < 4.5 Or ContrastRatio(uiHover,uiTitleInk) < 4.5 : End 45 : EndIf
    If ContrastRatio(uiAccent,uiBand) < 3 Or ContrastRatio(uiLimit,uiSummary) < 4.5 : End 58 : EndIf
    strongColours = #False
    LoadViewPreference()
    If Not strongColours Or gTheme <> theme : End 46 : EndIf
    ApplyTheme(theme, #False, #False)
    If uiAccent <> mildAccent Or uiWash <> mildWash Or uiBackdrop <> mildBackdrop Or uiBand <> mildBand : End 47 : EndIf
  EndIf
  SetPalette(-1)
  LoadViewPreference()
  If gTheme <> theme Or gViewScalePct <> savedScale Or fitWindow <> savedFit : End 7 : EndIf
Next
ApplyTheme(#THEME_AMBER, #False, #True)
Define strongAmber.l = uiAccent
For theme = #THEME_WINDOWS To #THEME_WINDOWS_DARK
  ApplyTheme(theme)
  If GetMenuItemState(#MENU_THEME,#Menu_ColourStrong) Or GetMenuItemState(#MENU_THEME,#Menu_ColourMild) : End 48 : EndIf
  ApplyTheme(theme, #False, #False)
  If Not strongColours : End 49 : EndIf
Next
LoadViewPreference()
ApplyTheme(#THEME_AMBER)
If Not strongColours Or strongAmber <> uiAccent : End 50 : EndIf
ApplyTheme(0, #False, #False)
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

; The file-format selector shares a row with the checkbox and lines up
; with the buffer field. Neither control may intrude on the path below.
Define panelFormat.i, panelLine.i, summaryLine.s, previewImg.i, available.i, pad.i
For zoom = 50 To 150 Step 25
  gViewScalePct = zoom
  fitWindow = 0
  ApplyLayout()
  If GadgetY(#G_SaveToFile) <> GadgetY(#G_OutputFormat) : End 26 : EndIf
  If GadgetX(#G_SaveToFile) + GadgetWidth(#G_SaveToFile) >= GadgetX(#G_OutputFormat) : End 27 : EndIf
  If GadgetY(#G_OutputFormat) + GadgetHeight(#G_OutputFormat) > GadgetY(#G_OutputPath) : End 28 : EndIf
  If Abs(GadgetX(#G_OutputFormat) - GadgetX(#G_BufferMiB)) > 1 : End 29 : EndIf
  If GadgetX(#G_OutputFormat) + GadgetWidth(#G_OutputFormat) > GadgetX(#G_PanelFile) + GadgetWidth(#G_PanelFile) : End 30 : EndIf
  SetGadgetText(#G_FlipGoal,"16,836,336,000,000")
  autoGoal = 0
  UpdateDerivedInfo()
  If StringField(uiDerivedCanvas\text,3,#LF$) <> "Run size" + #TAB$ + "16.8 trillion cf" : End 51 : EndIf
  If GetGadgetText(#G_FlipGoal) <> "16,836,336,000,000" : End 52 : EndIf
  SetPlotStatusLine("Finished",100,-1,134818271024,-1,1690.5,1690.5*100.0/350757,5.71,#True)
  If Not FindString(lastPlotStatusText, "1,690 heads  (0.482%, 5.71" + sigmaUnit + ")") : End 53 : EndIf
  previewImg = CreateImage(#PB_Any,100,100,32)
  If Not StartDrawing(ImageOutput(previewImg)) : End 54 : EndIf
  DrawingFont(FontID(gFontUi))
  available = uiDerivedCanvas\w - 2*TextHeight("Ag") - TextWidth("Run size")
  summaryLine = FitPlotStatus(lastPlotStatusText,TextWidth("Avg 134,818,271,024 cf/ms | Max 1,690 heads (0.482%, 5.71"+sigmaUnit+")"))
  If Not FindString(summaryLine,"0.482%") Or Not FindString(summaryLine,"134,818,271,024 cf/ms") : End 55 : EndIf
  DrawingFont(FontID(gFontHeading))
  If TextWidth("16.8 trillion cf") > available : End 56 : EndIf
  StopDrawing()
  FreeImage(previewImg)
  For panelFormat = #OutputCompact To #OutputLegacy
    SetGadgetState(#G_OutputFormat, panelFormat)
    ApplyOutputFormat()
    UpdateDerivedInfo()
    If Not FindString(uiOutputCanvas\text,"If saved") Or GetGadgetState(#G_SaveToFile) : End 31 : EndIf
    previewImg = CreateImage(#PB_Any,100,100,32)
    If Not StartDrawing(ImageOutput(previewImg)) : End 32 : EndIf
    For panelLine=1 To 2
      summaryLine = StringField(uiOutputCanvas\text,panelLine,#LF$)
      DrawingFont(FontID(gFontUi))
      pad = TextHeight("Ag") * 2 / 3
      available = uiOutputCanvas\w - 3*pad - TextWidth(StringField(summaryLine,1,#TAB$))
      DrawingFont(FontID(gFontHeading))
      If TextWidth(StringField(summaryLine,2,#TAB$)) > available : End 33 : EndIf
    Next
    StopDrawing()
    FreeImage(previewImg)
  Next
Next
PrintN("Output format layout passed")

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


def follow_system():
    return driver(True).split("For theme = #THEME_LAST")[0] + r'''
Procedure ConsumeThemeChange(message.i)
  Protected untilTick.q = ElapsedMilliseconds() + 1500
  SendMessage_(WindowID(#WinMain), message, 0, 0)
  If Not themeRefreshPending : End 20 : EndIf
  Repeat
    If WaitWindowEvent(10) = #EventRefreshTheme
      RefreshWindowsTheme()
      ProcedureReturn
    EndIf
  Until ElapsedMilliseconds() > untilTick
  End 21
EndProcedure

ApplyTheme(#THEME_WINDOWS)
If uiDark Or uiContrast : End 22 : EndIf
OpenCoinTool(#ToolSeed)
ChooseSeedMode(2)
SetGadgetText(panelTool\entry,"123456789")
testDark = 1
ConsumeThemeChange(#WM_SETTINGCHANGE)
If Not uiDark Or uiPaper <> RGB(39,39,39) Or uiTitleInk <> uiInk : End 23 : EndIf
If GetGadgetColor(#G_Log, #PB_Gadget_BackColor) <> uiPaper : End 24 : EndIf
If GetGadgetText(panelTool\entry) <> "123456789" Or selectedRunSeed <> -1 : End 25 : EndIf
CloseCoinTool()
Define oldAccent.l = uiAccent
testAccent = RGB(230,65,128)
ConsumeThemeChange($0320)
If oldAccent = uiAccent Or GetGadgetColor(#G_LblSettings,#PB_Gadget_FrontColor) <> uiAccent : End 26 : EndIf
Define pass.i
For pass = 0 To 5
  testDark = pass % 2
  testAccent = RGB(pass*51, pass*51, pass*51)
  ConsumeThemeChange($031A)
  If uiDark <> testDark Or ContrastRatio(uiAccent,uiWash) < 4.5 Or ContrastRatio(uiAccent,uiPaper) < 4.5 : End 27 : EndIf
Next
testContrast = 1
ConsumeThemeChange(#WM_SYSCOLORCHANGE)
If uiPaper <> GetSysColor_(#COLOR_WINDOW) Or uiInk <> GetSysColor_(#COLOR_WINDOWTEXT) : End 28 : EndIf
testDark = 0 : testContrast = 0
ConsumeThemeChange(#WM_SETTINGCHANGE)
If uiDark Or uiPaper <> RGB(255,255,255) Or GetGadgetText(#G_Log) <> "Keep this log" : End 29 : EndIf
If GetGadgetText(#G_Flips) <> savedFlips Or deviationStatsCount <> savedSamples Or workerThreadCount <> savedWorkers : End 30 : EndIf
SetPalette(0)
LoadViewPreference()
If gTheme <> #THEME_WINDOWS : End 31 : EndIf
; Both pinned brightness levels follow accent changes. They must ignore
; the system brightness switch, including after a settings reload.
For theme = #THEME_WINDOWS_LIGHT To #THEME_WINDOWS_DARK
  testDark = Bool(theme = #THEME_WINDOWS_LIGHT)
  ApplyTheme(theme)
  oldAccent = uiAccent
  testAccent = RGB(110,20+theme*10,22)
  ConsumeThemeChange(#WM_SETTINGCHANGE)
  If uiDark = testDark Or uiAccent = oldAccent : End 34 : EndIf
  SetPalette(0)
  LoadViewPreference()
  If gTheme <> theme Or uiDark = testDark : End 35 : EndIf
  testDark = 1 - testDark
  ConsumeThemeChange($031A)
  If uiDark <> testDark : End 36 : EndIf
Next
SendMessage_(WindowID(#WinMain), #WM_SETTINGCHANGE, 0, 0)
ApplyTheme(#THEME_AMBER, #False, #True)
oldAccent = uiAccent
RefreshWindowsTheme()
If gTheme <> #THEME_AMBER Or uiDark Or uiAccent <> oldAccent : End 32 : EndIf
SendMessage_(WindowID(#WinMain), #WM_SETTINGCHANGE, 0, 0)
If themeRefreshPending : End 33 : EndIf
CloseWindow(#WinMain)
PrintN("Follow Windows passed")
'''


def main():
    with TemporaryDirectory() as work:
        result = execute(build(driver(), Path(work), "window"))
        rows = result.splitlines()
        palettes = {int(row.split()[1]): row.split()[2:] for row in rows if row.startswith("Theme ")}
        fixed = [palettes[i] for i in (0, 1, 2, 3, 4, 5, 9)]
        assert len(palettes) == 10 and all(len(set(column)) == 7 for column in zip(*fixed)), rows
        assert rows[-1] == "Snap 30", rows
        print("Seven mild and strong colours, three Windows modes, saved choices, five scales and 30 Snap hit tests passed.")
        assert execute(build(follow_system(), Path(work), "follow")) == "Follow Windows passed"
        print("Live Windows light/dark, accent, contrast, seed draft and manual override passed.")


if __name__ == "__main__":
    main()
