#Requires AutoHotkey v2.0+
#SingleInstance Force

; === Guard: catch parse-time errors (BEFORE any class/func/global) ===
_CatchBootError(Thrown, Mode) {
    msg := Thrown && HasProp(Thrown, "Message") ? Thrown.Message : "Unknown"
    fPath := Thrown && HasProp(Thrown, "File") ? Thrown.File : A_ScriptFullPath
    line := Thrown && HasProp(Thrown, "Line") ? Thrown.Line : "?"
    try FileAppend("[" A_Now "] " fPath ":" line " - " msg "`n", A_ScriptDir "\crash.log")
    return 1
}
OnError(_CatchBootError)

; ==============================================================================
; @name: iPad Scroll Widget
; @version: 1.7.14
; @description: Slim vertical touch widget for OpenCode, Grok Build, and Antigravity (also great over RustDesk/iPad): PgUp, Up, Down, PgDn, Top, End, Menu, Copy, Paste, Cfg.
; @description: Menu toggles a wide labeled quick-launch rail, bottom-aligned:
; @description: AHK dash, files, fleet, web, Claude, Antigravity, export current
; @description: chat to MD, OC webapp (starts stack if down), OC stack start,
; @description: DevCraft (forward if open, else start and maximize).
; @description: Rail edited in a built-in config window (Config button),
; @description: persisted to scroll_widget.ini. Split transparency,
; @description: On OpenCode, Cursor, and Antigravity the arrows, Top, and End
; @description: scroll with a real mouse wheel. A terminal still uses key mode.
; @category: utilities
; @author: Sandra
; @hotkeys: ^!s toggle  ^!w pick target  ^!m snap  ^!k wheel/key  ^!a autohide  ^!q quick rail  ^!e export chat MD  ^!o rail config
; @tag: scroll, ipad, rustdesk, opencode, cursor, antigravity, terminal, widget, games, touch, a11y
; ==============================================================================

; Why this exists: the OpenCode TUI scrollbar is a few px wide - near-invisible
; and unhittable over RustDesk + iPad touch. This gives 7 fat touch targets
; that post wheel deltas instead of dragging the thin bar.

; Config (touch-sized for RustDesk/iPad - 44px was too small to hit reliably)
; v1.2.1: narrowed to 48px, muted palette for lower contrast over dark TUIs.
; v1.3.0: split transparency - TRANSKEY frame keyed out, buttons at WIDGET_ALPHA.
; v1.4.0: Menu toggles a 6-slot quick-launch rail docked left of the widget.
global WIDGET_W := 48
global WIDGET_H := 336
global BTN_W := 36
global BTN_H := 26
global GAP := 3
global PAD := 6
global WIDGET_ALPHA := 240
global TRANSKEY := "FF00FF"
; Text faces, not Button: a Button ignores Background, so the strip stayed
; the system dark color. These are the colors that actually paint.
global BTN_BG := "C9D0E0"
global BTN_BG_ALT := "D5DDB8"
global QUICK_W := 112
global QUICK_H := 220
global QUICK_N := 10
global QUICK_GAP := 4
global RAIL_PAD := 2
global RAIL_BTN_H := 20
global RAIL_GAP := 1
global RAIL_SCALE := 0
global RAIL_LIFT := 80
; Top/End keystrokes - overridable via scroll_widget.ini [widget] top_keys/end_keys.
; Default is a PgUp/PgDn burst: binding-independent, works in any scrollable TUI
; including ones that never see Ctrl+Home (terminal sequence never arrives).
; If your app binds jump-to-top (e.g. "gg", "{Home}"), set it in the INI.
global TOP_KEYS := "{PgUp 30}"
global END_KEYS := "{PgDn 30}"

; Paths - derived, never hardcoded. Override dashboard via env AHK_DASHBOARD_URL.
global DEPOT := A_ScriptDir
global DASHBOARD_URL := EnvGet("AHK_DASHBOARD_URL")
if (DASHBOARD_URL = "") {
    DASHBOARD_URL := "http://127.0.0.1:10764/dashboard"
}

; State
global targetHwnd := 0
global targetName := ""
global MyGui := 0
global TargetLbl := 0
global widgetVisible := true
global ScrollMode := "wheel"
global AutoHide := true
global autoHidden := false
global MyQuick := 0
global quickVisible := false
global QUICK := []
global MyCfg := 0
global CFG_EDITS := []
global SETTINGS_FILE := A_ScriptDir "\scroll_widget.ini"
global fleetStarting := false
global fleetWait := 0
global ocStarting := false
global ocWait := 0
global ocFollow := ""
global exportRaiseWait := 0
global dcStarting := false
global dcWait := 0
global dcRaiseHwnd := 0
global dcRaiseMax := false
global wheelQueue := []

; ==============================================================================
; Startup
; ==============================================================================
SetWorkingDir(A_ScriptDir)

LoadSettings()
Dbg("startup: scroll-widget v1.7.14")
targetHwnd := ForegroundHost()
if (!targetHwnd)
    targetHwnd := DetectTerminal()
if (targetHwnd) {
    targetName := WinGetProcessName("ahk_id " targetHwnd)
    Dbg("startup: target hwnd=" targetHwnd " exe=" targetName " title=" WinGetTitle("ahk_id " targetHwnd))
    Dbg("startup: wheel hwnd=" WheelTarget(targetHwnd))
    OutputDebug("[scroll-widget] target: " WinGetTitle("ahk_id " targetHwnd))
} else {
    Dbg("startup: no target found")
}

BuildWidget()
Hotkey("^!s", ToggleWidget)
Hotkey("^!w", PickTarget)
Hotkey("^!m", SnapToTarget)
Hotkey("^!k", ToggleScrollMode)
Hotkey("^!a", ToggleAutoHide)
Hotkey("^!q", ToggleQuick)
Hotkey("^!e", (*) => ExportCurrentChat())
; Ctrl+Alt+O opens the rail config, except while OpenCode is in front.
; A bare Hotkey() call registers the chord with the OS, which swallows it
; before the sidebar hook (same chord, OpenCode only) can see it.
#HotIf !WinActive("ahk_exe opencode-desktop.exe") && !WinActive("ahk_exe OpenCode.exe")
Hotkey("^!o", (*) => OpenConfigWindow())
#HotIf
SetTimer(AutoHideTick, 500)
OnExit(SaveOnExit)

; ==============================================================================
; Functions
; ==============================================================================

FindVisibleWindow(exeList) {
    ; Electron/CEF apps spawn headless helpers (gpu, renderer, crashpad) under
    ; the same exe name. WinExist grabs the first match - often a windowless
    ; helper you can neither focus nor send to. Scan all top-level windows and
    ; take the first with a real title; fall back to any existing hwnd.
    for _, exe in exeList {
        hwnds := WinGetList("ahk_exe " exe)
        fallback := 0
        for _, hwnd in hwnds {
            try {
                t := WinGetTitle("ahk_id " hwnd)
            } catch {
                continue
            }
            if (t != "") {
                return hwnd
            }
            if (!fallback) {
                fallback := hwnd
            }
        }
        if (fallback) {
            return fallback
        }
    }
    return 0
}

IsScrollHost(exe) {
    ; OpenCode 2.6 renamed the desktop host from OpenCode.exe to
    ; opencode-desktop.exe (class RuneWindow, title "OpenCode").
    ; The old name stays so an older install still matches.
    for _, name in ["opencode-desktop.exe", "OpenCode.exe", "Cursor.exe", "Antigravity.exe"] {
        if (exe = name)
            return true
    }
    return false
}

; Foreground window when it is one of the editors. Own widget windows are
; ignored so a tap does not retarget the strip onto itself.
ForegroundHost() {
    global MyGui, MyQuick, MyCfg
    hwnd := WinExist("A")
    if (!hwnd)
        return 0
    if (MyGui && hwnd = MyGui.Hwnd)
        return 0
    if (MyQuick && hwnd = MyQuick.Hwnd)
        return 0
    if (MyCfg && hwnd = MyCfg.Hwnd)
        return 0
    try exe := WinGetProcessName("ahk_id " hwnd)
    catch
        return 0
    if (IsScrollHost(exe))
        return hwnd
    ; The December 2026 release retitles the Cursor window to "Grok Build".
    ; The process name is still Cursor.exe; a title match covers a renamed exe.
    try title := WinGetTitle("ahk_id " hwnd)
    catch
        return 0
    if (InStr(title, "Grok Build"))
        return hwnd
    return 0
}

FollowHost() {
    global targetHwnd, targetName
    host := ForegroundHost()
    if (!host || host = targetHwnd)
        return
    targetHwnd := host
    try targetName := WinGetProcessName("ahk_id " host)
    UpdateTargetLabel()
}

; Chromium editors scroll the render child, not the top-level frame.
; OpenCode's window has no Chrome_RenderWidgetHostHWND, so it stays on the
; top-level hwnd that already accepts the wheel posts.
WheelTarget(top) {
    best := 0
    bestArea := 0
    try ctrls := WinGetControlsHwnd("ahk_id " top)
    catch
        return top
    for _, ch in ctrls {
        try cls := WinGetClass("ahk_id " ch)
        catch
            continue
        if (cls != "Chrome_RenderWidgetHostHWND")
            continue
        try WinGetPos(&x, &y, &w, &h, "ahk_id " ch)
        catch
            continue
        if (w < 40 || h < 40)
            continue
        area := w * h
        if (area > bestArea) {
            bestArea := area
            best := ch
        }
    }
    return best ? best : top
}

DetectTerminal() {
    ; Fallback when no editor is in front. OpenCode, then Grok Build (Cursor.exe), then Antigravity.
    hwnd := FindVisibleWindow(["opencode-desktop.exe", "OpenCode.exe", "Cursor.exe", "Antigravity.exe"])
    if (hwnd)
        return hwnd
    hwnd := FindTitledWindow("Grok Build")
    if (hwnd)
        return hwnd
    return FindVisibleWindow(["terminal.exe", "pwsh.exe", "cmd.exe", "conhost.exe", "WindowsTerminal.exe"])
}

FindTitledWindow(fragment) {
    for hwnd in WinGetList() {
        try title := WinGetTitle("ahk_id " hwnd)
        catch
            continue
        if (InStr(title, fragment))
            return hwnd
    }
    return 0
}

HostLabel(exe) {
    ; Cursor.exe is the Grok Build release. The strip is one word wide.
    if (exe = "Cursor.exe")
        return "Grok"
    if (exe = "Antigravity.exe")
        return "AGY"
    if (exe = "OpenCode.exe" || exe = "opencode-desktop.exe")
        return "OpenCode"
    if (SubStr(exe, -3) = ".exe")
        exe := SubStr(exe, 1, StrLen(exe) - 4)
    return SubStr(exe, 1, 9)
}

Dbg(msg) {
    try FileAppend("[" A_Now "] " msg "`n", A_ScriptDir "\scroll_widget.log")
}

DefaultQuickSlot(i) {
    ; Ten quick-launch slots: "Label|target". Plain targets are Run()ed
    ; as-is (URLs, shell:AppsFolder IDs, exe paths, folders); "action:..."
    ; targets run built-in flows (export chat MD, OC webapp/stack).
    ; Edit in scroll_widget.ini [quick] q1..q10 - no recompile.
    ; %LOCALAPPDATA% / %USERPROFILE% expand at launch time.
    global DASHBOARD_URL
    switch i {
        case 1: return "AHK dash|" DASHBOARD_URL
        case 2: return "Files|explorer.exe"
        case 3: return "Fleet|action:fleet"
        case 4: return "Web|https://sandraschi.com"
        case 5: return "Claude|shell:AppsFolder\Claude_pzs8sxrjxfjjc!Claude"
        case 6: return "Antigravity|%LOCALAPPDATA%\Programs\Antigravity\Antigravity.exe"
        case 7: return "Export chat MD|action:export-md"
        case 8: return "OC webapp|action:oc-web"
        case 9: return "OC start|action:oc-start"
        case 10: return "Dev|action:dc-ui"
        default: return ""
    }
}

ExpandTarget(t) {
    t := StrReplace(t, "%LOCALAPPDATA%", EnvGet("LOCALAPPDATA"))
    t := StrReplace(t, "%USERPROFILE%", EnvGet("USERPROFILE"))
    return t
}

LoadSettings() {
    ; Dumb persistence: INI wins, defaults fill gaps. No migrations, no
    ; version stamps - the rail's Config button is the editing story.
    global ScrollMode, AutoHide, WIDGET_ALPHA, TOP_KEYS, END_KEYS, QUICK, quickVisible, SETTINGS_FILE, QUICK_N
    QUICK := []
    try {
        m := IniRead(SETTINGS_FILE, "widget", "mode", "wheel")
        if (m = "keys" || m = "wheel") {
            ScrollMode := m
        }
        AutoHide := IniRead(SETTINGS_FILE, "widget", "autohide", 1) != 0
        quickVisible := IniRead(SETTINGS_FILE, "widget", "quick_visible", 0) != 0
        WIDGET_ALPHA := Integer(IniRead(SETTINGS_FILE, "widget", "alpha", WIDGET_ALPHA))
        if (WIDGET_ALPHA < 40 || WIDGET_ALPHA > 255) {
            WIDGET_ALPHA := 100
        }
        TOP_KEYS := IniRead(SETTINGS_FILE, "widget", "top_keys", TOP_KEYS)
        END_KEYS := IniRead(SETTINGS_FILE, "widget", "end_keys", END_KEYS)
        Loop QUICK_N {
            raw := IniRead(SETTINGS_FILE, "quick", "q" A_Index, DefaultQuickSlot(A_Index))
            if (raw != "" && InStr(raw, "|")) {
                parts := StrSplit(raw, "|", , 2)
                QUICK.Push(Map("label", parts[1], "target", parts[2]))
            }
        }
    } catch {
        ; Defaults stand on first run / corrupt INI.
    }
}

SaveSettings() {
    global ScrollMode, AutoHide, WIDGET_ALPHA, TOP_KEYS, END_KEYS, QUICK, quickVisible, MyGui, SETTINGS_FILE, QUICK_N
    try {
        if (MyGui) {
            try {
                MyGui.GetPos(&sx, &sy)
                IniWrite(sx, SETTINGS_FILE, "widget", "x")
                IniWrite(sy, SETTINGS_FILE, "widget", "y")
            } catch {
                ; Headless / never shown - skip position.
            }
        }
        IniWrite(ScrollMode, SETTINGS_FILE, "widget", "mode")
        IniWrite(AutoHide ? 1 : 0, SETTINGS_FILE, "widget", "autohide")
        IniWrite(quickVisible ? 1 : 0, SETTINGS_FILE, "widget", "quick_visible")
        IniWrite(WIDGET_ALPHA, SETTINGS_FILE, "widget", "alpha")
        IniWrite(TOP_KEYS, SETTINGS_FILE, "widget", "top_keys")
        IniWrite(END_KEYS, SETTINGS_FILE, "widget", "end_keys")
        Loop QUICK_N {
            if (A_Index <= QUICK.Length) {
                q := QUICK[A_Index]
                IniWrite(q["label"] "|" q["target"], SETTINGS_FILE, "quick", "q" A_Index)
            } else {
                IniWrite("", SETTINGS_FILE, "quick", "q" A_Index)
            }
        }
    } catch as e {
        OutputDebug("[scroll-widget] save failed: " e.Message)
    }
}

SaveOnExit(*) {
    SaveSettings()
}

BuildWidget() {
    global MyGui, TargetLbl, SETTINGS_FILE, TRANSKEY
    MyGui := Gui("+AlwaysOnTop +ToolWindow -Caption +Border", "Scroll")
    MyGui.BackColor := TRANSKEY
    MyGui.SetFont("s8 cF4F6FB", "Segoe UI")

    x := A_ScreenWidth - WIDGET_W - 20
    y := (A_ScreenHeight - WIDGET_H) // 2
    try {
        x := IniRead(SETTINGS_FILE, "widget", "x", x)
        y := IniRead(SETTINGS_FILE, "widget", "y", y)
    } catch {
    }
    ; A saved spot from a monitor that is no longer attached leaves the
    ; strip past the right edge. Put it back before the first Show.
    if (!PointOnMonitor(x, y)) {
        MonitorGet(MonitorGetPrimary(), &pL, &pT, &pR, &pB)
        x := pR - WIDGET_W - 20
        if (y < pT || y + WIDGET_H > pB)
            y := pT + (pB - pT - WIDGET_H) // 2
    }

    ; Drag handle - borderless GUI cannot be moved otherwise.
    ; Click-drag this label to reposition; double-click snaps to target.
    drag := MyGui.Add("Text", "x" PAD " y" PAD " w" BTN_W " h16 Center Background1e1e2e cGray", "= drag =")
    drag.OnEvent("Click", (*) => SnapToTarget())

    r0 := PAD + 18
    r1 := r0 + BTN_H + GAP
    r2 := r1 + BTN_H + GAP
    r3 := r2 + BTN_H + GAP
    r4 := r3 + BTN_H + GAP
    r5 := r4 + BTN_H + GAP
    r6 := r5 + BTN_H + GAP

    MyGui.SetFont("s8 c1A1E2E", "Segoe UI")
    face := " Center Border Background" BTN_BG
    alt := " Center Border Background" BTN_BG_ALT
    b1 := MyGui.Add("Text", "x" PAD " y" r0 " w" BTN_W " h" BTN_H face, Chr(0x25B2))
    b2 := MyGui.Add("Text", "x" PAD " y" r1 " w" BTN_W " h" BTN_H face, Chr(0x25B3))
    b3 := MyGui.Add("Text", "x" PAD " y" r2 " w" BTN_W " h" BTN_H face, Chr(0x25BD))
    b4 := MyGui.Add("Text", "x" PAD " y" r3 " w" BTN_W " h" BTN_H face, Chr(0x25BC))
    b5 := MyGui.Add("Text", "x" PAD " y" r4 " w" BTN_W " h" BTN_H face, "Top")
    b6 := MyGui.Add("Text", "x" PAD " y" r5 " w" BTN_W " h" BTN_H face, "End")
    b7 := MyGui.Add("Text", "x" PAD " y" r6 " w" BTN_W " h" BTN_H alt, "Menu")

    r7 := r6 + BTN_H + GAP
    r8 := r7 + BTN_H + GAP

    b8 := MyGui.Add("Text", "x" PAD " y" r7 " w" BTN_W " h" BTN_H face, "Copy")
    b9 := MyGui.Add("Text", "x" PAD " y" r8 " w" BTN_W " h" BTN_H face, "Paste")

    r9 := r8 + BTN_H + GAP

    b10 := MyGui.Add("Text", "x" PAD " y" r9 " w" BTN_W " h" BTN_H alt, "Cfg")

    b1.ToolTip := "Page Up"
    b2.ToolTip := "Line Up"
    b3.ToolTip := "Line Down"
    b4.ToolTip := "Page Down"
    b5.ToolTip := "Top - activates target then sends (" TOP_KEYS ")"
    b6.ToolTip := "End - activates target then sends (" END_KEYS ")"
    b7.ToolTip := "Quick-launch rail (click again to hide, ^!q)"
    b8.ToolTip := "Copy - sends Ctrl+C to the target"
    b9.ToolTip := "Paste - sends Ctrl+V to the target"
    b10.ToolTip := "Open rail config (same as ^!o)"

    b1.OnEvent("Click", (*) => ScrollWheel("PgUp"))
    b2.OnEvent("Click", (*) => ScrollWheel("Up"))
    b3.OnEvent("Click", (*) => ScrollWheel("Down"))
    b4.OnEvent("Click", (*) => ScrollWheel("PgDn"))
    b5.OnEvent("Click", (*) => TopJump())
    b6.OnEvent("Click", (*) => EndJump())
    b7.OnEvent("Click", (*) => ToggleQuick())
    b8.OnEvent("Click", (*) => SendKey("^c"))
    b9.OnEvent("Click", (*) => SendKey("^v"))
    b10.OnEvent("Click", (*) => OpenConfigWindow())

    ; Click target label toggles wheel/key mode - fat enough for touch.
    TargetLbl := MyGui.Add("Text", "x" PAD " y" r9 + BTN_H + GAP " w" BTN_W " h16 Center cGray", "")
    TargetLbl.ToolTip := "Click toggles wheel/key mode (^!k)"
    TargetLbl.OnEvent("Click", (*) => ToggleScrollMode())
    UpdateTargetLabel()

    MyGui.Show(Format("x{1} y{2} w{3} h{4} NoActivate", x, y, WIDGET_W, WIDGET_H))
    EnsureWidgetOnScreen()
    ApplyAlpha()
    RefreshVisibility()
    if (quickVisible) {
        BuildQuick()
        PositionQuick()
        try MyQuick.Show("NoActivate")
        ApplyAlpha(MyQuick)
    }
}

ApplyAlpha(targetGui := 0) {
    ; Split transparency: TRANSKEY gaps fully see-through, buttons at WIDGET_ALPHA.
    global MyGui, WIDGET_ALPHA
    g := targetGui ? targetGui : MyGui
    if (!g) {
        return
    }
    try {
        g.Opt("+E0x80000")
        ; COLORREF for FF00FF is 0x00FF00FF (R=FF G=00 B=FF).
        DllCall("SetLayeredWindowAttributes", "Ptr", g.Hwnd, "UInt", 0x00FF00FF, "UChar", WIDGET_ALPHA, "UInt", 0x3)
    } catch {
        ; Transparency unsupported - widget stays opaque.
    }
}

RailLabelPx(text) {
    probe := Gui()
    probe.SetFont("s8", "Segoe UI")
    sample := probe.Add("Text", , text)
    x := 0
    y := 0
    w := 0
    sample.GetPos(&x, &y, &w)
    probe.Destroy()
    return w
}

BuildQuick() {
    ; Rail width follows the longest label. Button controls ignore that and
    ; stay wide, so these are text faces sized from the character count.
    global MyQuick, QUICK, QUICK_H, QUICK_W, BTN_BG, TRANSKEY, RAIL_PAD, RAIL_BTN_H, RAIL_GAP
    if (MyQuick) {
        return
    }
    rows := 0
    maxChars := 0
    widest := ""
    Loop QUICK.Length {
        if (QUICK[A_Index]["target"] = "") {
            continue
        }
        rows++
        n := StrLen(QUICK[A_Index]["label"])
        if (n > maxChars) {
            maxChars := n
            widest := QUICK[A_Index]["label"]
        }
    }
    if (rows = 0) {
        return
    }
    ; Width is the rendered width of the longest label, plus a hair so the
    ; border does not clip the last character.
    textPx := RailLabelPx(widest)
    if (textPx < 8) {
        textPx := maxChars * 6
    }
    bw := textPx + 4
    QUICK_W := bw + 2 * RAIL_PAD
    QUICK_H := 2 * RAIL_PAD + rows * RAIL_BTN_H + (rows - 1) * RAIL_GAP
    Dbg("BuildQuick: maxChars=" maxChars " label=" widest " textPx=" textPx " buttonW=" bw)
    MyQuick := Gui("+AlwaysOnTop +ToolWindow -Caption +Border", "Quick")
    MyQuick.BackColor := TRANSKEY
    MyQuick.SetFont("s8 c1A1E2E", "Segoe UI")
    r := 0
    Loop QUICK.Length {
        q := QUICK[A_Index]
        if (q["target"] = "") {
            continue
        }
        y := RAIL_PAD + r * (RAIL_BTN_H + RAIL_GAP)
        r++
        btn := MyQuick.Add("Text", Format("x{1} y{2} w{3} h{4} Center Border Background{5} c1A1E2E", RAIL_PAD, y, bw, RAIL_BTN_H, BTN_BG), q["label"])
        btn.ToolTip := q["label"] " -> " q["target"]
        btn.OnEvent("Click", QuickLaunch.Bind(q["label"], q["target"]))
    }
    ; AutoSize uses the real client area, so the border cannot cover the last row.
    MyQuick.Show("AutoSize Hide NoActivate")
    qw := 0
    qh := 0
    MyQuick.GetPos(,, &qw, &qh)
    if (qw > 0)
        QUICK_W := qw
    if (qh > 0)
        QUICK_H := qh
    Dbg("BuildQuick: rows=" rows " outer=" QUICK_W "x" QUICK_H " scale=" RailScale())
}

; Gui layout is in script pixels. SetWindowPos takes raw pixels. Comparing
; GetPos with WinGetPos used to reveal that, but both now report the same
; units, so the scale stuck at 1 and the rail window was too short for the
; last rows (10 buttons, about 7 visible at 150%).
RailScale() {
    global RAIL_SCALE, MyGui
    if (RAIL_SCALE > 0)
        return RAIL_SCALE
    hwnd := MyGui ? MyGui.Hwnd : 0
    dpi := 0
    if (hwnd) {
        try dpi := DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
    }
    if (dpi >= 96) {
        RAIL_SCALE := dpi / 96.0
        return RAIL_SCALE
    }
    return 1
}

PointOnMonitor(px, py) {
    Loop MonitorGetCount() {
        MonitorGet(A_Index, &ml, &mt, &mr, &mb)
        if (px >= ml && px < mr && py >= mt && py < mb)
            return A_Index
    }
    return 0
}

EnsureWidgetOnScreen() {
    global MyGui, widgetVisible
    if (!MyGui)
        return
    try {
        mx := 0
        my := 0
        mw := 0
        mh := 0
        MyGui.GetPos(&mx, &my, &mw, &mh)
        mon := PointOnMonitor(mx + mw // 2, my + mh // 2)
        if (!mon)
            mon := MonitorGetPrimary()
        MonitorGet(mon, &ml, &mt, &mr, &mb)
        nx := mx
        ny := my
        if (nx + mw > mr)
            nx := mr - mw - 8
        if (nx < ml)
            nx := ml + 8
        if (ny + mh > mb)
            ny := mb - mh - 8
        if (ny < mt)
            ny := mt + 8
        if (nx = mx && ny = my)
            return
        MyGui.Move(nx, ny)
        Dbg("EnsureWidgetOnScreen: " mx "," my " -> " nx "," ny " size=" mw "x" mh)
        if (widgetVisible)
            SaveSettings()
    } catch as e {
        Dbg("EnsureWidgetOnScreen FAILED: " e.Message)
    }
}

PositionQuick() {
    global MyGui, MyQuick, QUICK_W, QUICK_H, QUICK_GAP, RAIL_LIFT
    if (!MyGui || !MyQuick) {
        return
    }
    try {
        if !DllCall("IsWindowVisible", "Ptr", MyGui.Hwnd)
            return
        EnsureWidgetOnScreen()
        mx := 0
        my := 0
        mw := 0
        mh := 0
        MyGui.GetPos(&mx, &my, &mw, &mh)
        scale := RailScale()
        physW := Round(QUICK_W * scale)
        physH := Round(QUICK_H * scale)
        physMainH := Round(mh * scale)
        ; Docked left of the real window, in raw pixels. Lifted off the
        ; bottom edge so the last rows clear the taskbar.
        qx := mx - physW - QUICK_GAP
        qy := my + physMainH - physH - RAIL_LIFT
        mon := PointOnMonitor(mx + mw // 2, my + mh // 2)
        if (mon) {
            MonitorGet(mon, &monLeft, &monTop, &monRight, &monBottom)
            if (qx < monLeft)
                qx := monLeft
            if (qy < monTop)
                qy := monTop
            if (qy + physH > monBottom)
                qy := monBottom - physH - 8
            if (qx + physW > mx)
                qx := mx - physW - QUICK_GAP
        }
        DllCall("SetLastError", "UInt", 0)
        ok := DllCall("SetWindowPos", "Ptr", MyQuick.Hwnd, "Ptr", 0
            , "Int", qx, "Int", qy, "Int", physW, "Int", physH
            , "UInt", 0x0014, "Int")  ; SWP_NOACTIVATE|SWP_NOZORDER
        err := DllCall("GetLastError", "UInt")
        ax := "?"
        ay := "?"
        aw := "?"
        ah := "?"
        try {
            WinGetPos(&ax, &ay, &aw, &ah, "ahk_id " MyQuick.Hwnd)
        } catch {
        }
        Dbg("PositionQuick: main=" mx "," my " want=" qx "," qy " actual=" ax "," ay " " aw "x" ah " ok=" ok " err=" err)
    } catch as e {
        Dbg("PositionQuick FAILED: " e.Message)
    }
}

ToggleQuick(*) {
    global MyQuick, quickVisible
    quickVisible := !quickVisible
    if (quickVisible) {
        BuildQuick()
        PositionQuick()
        try MyQuick.Show("NoActivate")
        ApplyAlpha(MyQuick)
        try {
            MyQuick.GetPos(&qx2, &qy2, &qw2, &qh2)
            Dbg("ToggleQuick: shown hwnd=" MyQuick.Hwnd " pos=" qx2 "," qy2 " size=" qw2 "x" qh2 " exists=" WinExist("ahk_id " MyQuick.Hwnd))
        } catch as e2 {
            Dbg("ToggleQuick: verify FAILED " e2.Message)
        }
    } else if (MyQuick) {
        try MyQuick.Hide()
    }
    SaveSettings()
    Dbg("ToggleQuick: visible=" quickVisible)
}

QuickLaunch(label, target, *) {
    if (SubStr(target, 1, 7) = "action:") {
        QuickAction(SubStr(target, 8), label)
        return
    }
    t := ExpandTarget(target)
    Dbg("QuickLaunch: " label " -> " t)
    try {
        Run(t)
    } catch as e {
        ShowToast("Launch failed (" label "): " e.Message)
    }
}

QuickAction(name, label) {
    Dbg("QuickAction: " name)
    switch name {
        case "export-md": ExportCurrentChat()
        case "oc-web": OpenOCWebapp()
        case "oc-start": StartOCStack()
        case "config": OpenConfigWindow()
        case "dc-ui": OpenDevCraft()
        case "fleet": OpenFleetApp()
        default: ShowToast("Unknown action (" label "): " name)
    }
}

FindDevCraft() {
    ; devcraft.exe also owns a visible winit helper with an empty title.
    ; The cockpit is the window titled DevCraft.
    try hwnd := WinExist("DevCraft ahk_exe devcraft.exe")
    catch
        return 0
    return hwnd ? hwnd : 0
}

RaiseDevCraft(hwnd, maximize := false) {
    try {
        if (WinGetMinMax("ahk_id " hwnd) = -1)
            WinRestore("ahk_id " hwnd)
        WinActivate("ahk_id " hwnd)
        if (maximize)
            WinMaximize("ahk_id " hwnd)
        return true
    } catch as e {
        Dbg("RaiseDevCraft: " e.Message)
        return false
    }
}

QueueRaiseDevCraft(hwnd, maximize) {
    ; The rail click takes focus back when the handler returns, so the
    ; activate has to happen after that.
    global dcRaiseHwnd, dcRaiseMax
    dcRaiseHwnd := hwnd
    dcRaiseMax := maximize
    SetTimer(DoRaiseDevCraft, -60)
}

DoRaiseDevCraft() {
    global dcRaiseHwnd, dcRaiseMax
    hwnd := dcRaiseHwnd
    dcRaiseHwnd := 0
    if (hwnd)
        RaiseDevCraft(hwnd, dcRaiseMax)
}

OpenDevCraft() {
    global dcStarting, dcWait
    hwnd := FindDevCraft()
    if (hwnd) {
        QueueRaiseDevCraft(hwnd, false)
        ShowToast("DevCraft")
        Dbg("OpenDevCraft: foreground " hwnd)
        return
    }
    if (dcStarting) {
        ShowToast("DevCraft is still starting")
        return
    }
    SplitPath(A_ScriptDir, , &toolsDir)
    SplitPath(toolsDir, , &fleetRoot)
    script := fleetRoot "\devcraft\start.ps1"
    if !FileExist(script) {
        ShowToast("DevCraft launcher not found")
        Dbg("OpenDevCraft: missing " script)
        return
    }
    try {
        dcStarting := true
        dcWait := 0
        Run(A_ComSpec ' /c start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File "' script '"')
        ShowToast("Opening DevCraft")
        Dbg("OpenDevCraft: starting " script)
        SetTimer(OpenDevCraftWhenUp, 500)
    } catch as e {
        dcStarting := false
        ShowToast("DevCraft failed: " e.Message)
        Dbg("OpenDevCraft: " e.Message)
    }
}

OpenDevCraftWhenUp() {
    global dcStarting, dcWait
    dcWait++
    hwnd := FindDevCraft()
    if (hwnd) {
        SetTimer(OpenDevCraftWhenUp, 0)
        dcStarting := false
        QueueRaiseDevCraft(hwnd, true)
        ShowToast("DevCraft")
        Dbg("OpenDevCraft: started " hwnd)
        return
    }
    if (dcWait >= 180) {
        SetTimer(OpenDevCraftWhenUp, 0)
        dcStarting := false
        ShowToast("DevCraft did not open")
        Dbg("OpenDevCraft: timed out")
    }
}

OpenConfigWindow() {
    ; Rail slot editor: one row per slot (label + target). Save rebuilds
    ; the rail live, Reset loads stock defaults into the edits (Save still
    ; required). This window IS the config story - the INI is just
    ; persistence, never hand-edited.
    global MyCfg, CFG_EDITS, QUICK, QUICK_N
    if (MyCfg) {
        try MyCfg.Show()
        return
    }
    MyCfg := Gui(, "Quick Rail Config")
    MyCfg.SetFont("s9", "Segoe UI")
    ; +0x2000 (SS_EDITCONTROL) keeps the line breaks. The height has to fit
    ; every line; a Text control clips whatever does not fit, it does not grow.
    help := "Each row is one button on the rail. Label is what the button says.`n"
    help .= "Leave Target empty and that row is left off the rail.`n`n"
    help .= "Target is started as you typed it. A web address, a program path, and a`n"
    help .= "folder all work. A Microsoft Store app needs its shell:AppsFolder id.`n"
    help .= "%LOCALAPPDATA% and %USERPROFILE% are filled in when the button is pressed.`n`n"
    help .= "A target starting with action: runs a built-in step instead of a file:`n"
    help .= "  action:export-md    save the open chat as Markdown, open it in Notepad++, and bring it forward. Starts the API when it is down`n"
    help .= "  action:oc-web       open the OpenCode web app. Starts the stack when the API is down`n"
    help .= "  action:oc-start     start the API on port 10951 and the web app on port 10950`n"
    help .= "  action:dc-ui        open DevCraft, or bring it forward if it is open`n"
    help .= "  action:fleet        open the fleet launcher, starting it if it is down`n"
    help .= "  action:config       open this window`n`n"
    help .= "Save writes the buttons and rebuilds the rail immediately.`n"
    help .= "Reset defaults fills these boxes. Press Save to keep that fill."
    MyCfg.Add("Text", "x12 y10 w556 h294 +0x2000", help)
    CFG_EDITS := []
    row0 := 316
    MyCfg.Add("Text", Format("x40 y{1} w150", row0), "Label")
    MyCfg.Add("Text", Format("x196 y{1} w360", row0), "Target")
    Loop QUICK_N {
        i := A_Index
        lab := ""
        tgt := ""
        if (i <= QUICK.Length) {
            lab := QUICK[i]["label"]
            tgt := QUICK[i]["target"]
        }
        yy := row0 + 18 + (i - 1) * 28
        MyCfg.Add("Text", Format("x12 y{1} w24", yy + 3), "q" i)
        eLab := MyCfg.Add("Edit", Format("x40 y{1} w150 h23", yy), lab)
        eTgt := MyCfg.Add("Edit", Format("x196 y{1} w360 h23", yy), tgt)
        CFG_EDITS.Push(Map("label", eLab, "target", eTgt))
    }
    by := row0 + 18 + QUICK_N * 28 + 6
    bSave := MyCfg.Add("Button", Format("x40 y{1} w120 h28 Default", by), "Save")
    bSave.OnEvent("Click", (*) => SaveConfigWindow())
    bReset := MyCfg.Add("Button", Format("x170 y{1} w120 h28", by), "Reset defaults")
    bReset.OnEvent("Click", (*) => ResetConfigWindow())
    bCancel := MyCfg.Add("Button", Format("x300 y{1} w120 h28", by), "Cancel")
    bCancel.OnEvent("Click", (*) => CloseConfigWindow())
    MyCfg.OnEvent("Close", (*) => CloseConfigWindow())
    MyCfg.OnEvent("Escape", (*) => CloseConfigWindow())
    MyCfg.Show(Format("w{1} h{2}", 580, by + 40))
    Dbg("Config: opened with " QUICK.Length " slots")
}

CloseConfigWindow() {
    global MyCfg
    if (MyCfg) {
        try MyCfg.Destroy()
    }
    MyCfg := 0
    Dbg("Config: closed")
}

ResetConfigWindow() {
    ; Refill the edits with stock defaults; Save still required to apply.
    global CFG_EDITS, QUICK_N
    Loop QUICK_N {
        raw := DefaultQuickSlot(A_Index)
        if (raw != "" && InStr(raw, "|")) {
            parts := StrSplit(raw, "|", , 2)
            CFG_EDITS[A_Index]["label"].Value := parts[1]
            CFG_EDITS[A_Index]["target"].Value := parts[2]
        } else {
            CFG_EDITS[A_Index]["label"].Value := ""
            CFG_EDITS[A_Index]["target"].Value := ""
        }
    }
    ShowToast("Defaults loaded - Save to apply")
}

SaveConfigWindow() {
    ; Harvest edits -> QUICK -> INI -> destroy + rebuild rail live.
    global CFG_EDITS, QUICK, MyQuick, quickVisible
    QUICK := []
    Loop CFG_EDITS.Length {
        lab := Trim(CFG_EDITS[A_Index]["label"].Value)
        tgt := Trim(CFG_EDITS[A_Index]["target"].Value)
        if (tgt != "") {
            if (lab = "") {
                lab := tgt
            }
            QUICK.Push(Map("label", lab, "target", tgt))
        }
    }
    SaveSettings()
    CloseConfigWindow()
    if (MyQuick) {
        try MyQuick.Destroy()
    }
    MyQuick := 0
    if (quickVisible) {
        BuildQuick()
        PositionQuick()
        if (MyQuick) {
            try MyQuick.Show("NoActivate")
            ApplyAlpha(MyQuick)
        }
    }
    Dbg("Config: saved " QUICK.Length " slots, rail rebuilt")
    ShowToast("Rail rebuilt: " QUICK.Length " buttons")
}

HttpGet(url, timeoutMs := 5000) {
    ; Synchronous GET via WinHTTP. Returns body on HTTP 200, "" otherwise.
    ; Short timeouts: depot calls can block 20s+ on a cold 11 GB opencode.db,
    ; so callers that need patience pass their own timeoutMs.
    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(timeoutMs, timeoutMs, timeoutMs, timeoutMs)
        req.Open("GET", url, false)
        req.Send()
        if (req.Status = 200) {
            return req.ResponseText
        }
        Dbg("HttpGet: " url " -> HTTP " req.Status)
    } catch as e {
        Dbg("HttpGet FAILED " url " : " e.Message)
    }
    return ""
}

ExportCurrentChat(started := false) {
    ; Exports the most recently updated session as markdown via the
    ; opencode-cli-mcp API (:10951). The page is :10950. File lands in
    ; ~/Downloads as opencode-<slug>-<id8>.md - the toast shows the path.
    base := "http://127.0.0.1:10951"
    if (!started && HttpGet(base "/api/v1/health", 2000) = "") {
        ShowToast("API down - starting OC stack, then exporting")
        StartOCStack("export")
        return
    }
    ShowToast("Export: contacting API...")
    list := HttpGet(base "/api/depot/sessions?sort=updated&limit=1", 15000)
    if (list = "") {
        ShowToast("Export failed (no session list)")
        return
    }
    if (!RegExMatch(list, '"id"\s*:\s*"(ses_[^"]+)"', &m)) {
        ShowToast("No sessions found")
        Dbg("ExportCurrentChat: no ses_ id in list (" StrLen(list) " chars)")
        return
    }
    sid := m[1]
    ShowToast("Exporting " SubStr(sid, 1, 12) "...")
    resp := HttpGet(base "/api/depot/sessions/" sid "/export?format=md", 60000)
    if (resp = "") {
        ShowToast("Export failed (backend error)")
        return
    }
    if (RegExMatch(resp, '"path"\s*:\s*"((?:[^"\\]|\\.)*)"', &p)) {
        path := StrReplace(StrReplace(p[1], "\\", "\"), "\/", "/")
        ShowToast("Saved: " path)
        OpenExportInEditor(path)
    } else {
        ShowToast("Exported " SubStr(sid, 1, 12) " (path unknown)")
    }
    Dbg("ExportCurrentChat: done " sid)
}

ExportEditor() {
    editor := EnvGet("AHK_EDITOR")
    if (editor != "" && FileExist(editor))
        return editor
    fallback := "C:\Program Files\Notepad++\notepad++.exe"
    return FileExist(fallback) ? fallback : ""
}

OpenExportInEditor(path) {
    global exportRaiseWait
    if (!FileExist(path)) {
        ShowToast("Saved, file not found")
        Dbg("OpenExportInEditor: missing " path)
        return
    }
    editor := ExportEditor()
    if (editor = "") {
        ShowToast("Saved. Notepad++ was not found")
        Dbg("OpenExportInEditor: no editor")
        return
    }
    try {
        Run(Format('"{1}" "{2}"', editor, path))
    } catch as e {
        ShowToast("Saved. Editor failed: " e.Message)
        Dbg("OpenExportInEditor: " e.Message)
        return
    }
    exportRaiseWait := 0
    SetTimer(RaiseExportEditor, 200)
    Dbg("OpenExportInEditor: " path)
}

RaiseExportEditor() {
    global exportRaiseWait
    exportRaiseWait++
    try {
        if (WinExist("ahk_exe notepad++.exe")) {
            SetTimer(RaiseExportEditor, 0)
            WinActivate("ahk_exe notepad++.exe")
            Dbg("RaiseExportEditor: foreground")
            return
        }
    }
    if (exportRaiseWait >= 20) {
        SetTimer(RaiseExportEditor, 0)
        ShowToast("Saved. Notepad++ did not come forward")
        Dbg("RaiseExportEditor: timed out")
    }
}

OpenFleetApp() {
    ; The page is the Vite dev server on :11237. Nothing listens there
    ; until this starts it. start.ps1 goes through uv, and uv cannot open
    ; its cache lock on this machine, so the venv python is used directly.
    global fleetStarting, fleetWait
    url := "http://127.0.0.1:11237/"
    if (HttpGet(url, 1500) != "") {
        Run(url)
        return
    }
    if (fleetStarting) {
        ShowToast("Fleet launcher is still starting")
        return
    }
    fleetStarting := true
    fleetWait := 0
    root := "D:\Dev\repos\fleet-launcher-mcp"
    py := root "\.venv\Scripts\python.exe"
    try {
        if (FileExist(py)) {
            Run(Format('"{1}" -m uvicorn fleet_launcher_mcp.server:app --host 127.0.0.1 --port 11238 --log-level info', py), root)
            Run(A_ComSpec ' /c npm run dev -- --port 11237 --host 127.0.0.1', root "\web_sota")
        } else {
            Run('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' root '\start.ps1" -NoBrowser', root)
        }
        ShowToast("Fleet launcher starting")
    } catch as e {
        fleetStarting := false
        ShowToast("Fleet start failed: " e.Message)
        Dbg("OpenFleetApp: " e.Message)
        return
    }
    SetTimer(OpenFleetWhenUp, 3000)
    Dbg("OpenFleetApp: start")
}

OpenFleetWhenUp() {
    global fleetStarting, fleetWait
    fleetWait++
    if (HttpGet("http://127.0.0.1:11237/", 800) != "") {
        SetTimer(OpenFleetWhenUp, 0)
        fleetStarting := false
        Run("http://127.0.0.1:11237/")
        ShowToast("Fleet launcher is up")
        return
    }
    if (fleetWait >= 20) {
        SetTimer(OpenFleetWhenUp, 0)
        fleetStarting := false
        ShowToast("Fleet launcher did not answer on port 11237")
    }
}

OpenOCWebapp() {
    ; Opens the page on :10950 when the API answers. Otherwise start.ps1
    ; brings up the API and the page, and opens the browser when ready.
    base := "http://127.0.0.1:10951"
    if (HttpGet(base "/api/v1/health", 2000) != "") {
        Run("http://127.0.0.1:10950")
    } else {
        ShowToast("API down - starting OC stack...")
        StartOCStack()
    }
}

StartOCStack(follow := "") {
    ; start.ps1 starts the API on :10951 and the web app on :10950.
    ; OpenCode serve on :4097 is started later by the API, on the first tool call.
    ; follow "export" waits for the API and then exports, without opening a browser.
    global ocStarting, ocWait, ocFollow
    if (follow != "")
        ocFollow := follow
    if (ocStarting) {
        ShowToast("OC stack is still starting")
        return
    }
    ocStarting := true
    ocWait := 0
    extra := (follow = "export") ? " -NoBrowser" : ""
    try {
        Run('powershell.exe -NoExit -File "D:\Dev\repos\opencode-cli-mcp\start.ps1"' extra, "D:\Dev\repos\opencode-cli-mcp")
        if (follow = "export")
            ShowToast("OC stack starting, then the chat exports")
        else
            ShowToast("OC stack starting - webapp in ~30s")
    } catch as e {
        ocStarting := false
        ShowToast("Start failed: " e.Message)
        Dbg("StartOCStack: " e.Message)
        return
    }
    SetTimer(OpenOCWhenUp, 3000)
    Dbg("StartOCStack follow=" follow)
}

OpenOCWhenUp() {
    global ocStarting, ocWait, ocFollow
    ocWait++
    if (HttpGet("http://127.0.0.1:10951/api/v1/health", 2000) != "") {
        SetTimer(OpenOCWhenUp, 0)
        ocStarting := false
        follow := ocFollow
        ocFollow := ""
        if (follow = "export")
            ExportCurrentChat(true)
        else
            ShowToast("OC stack is up")
        Dbg("OpenOCWhenUp: up follow=" follow)
        return
    }
    if (ocWait >= 40) {
        SetTimer(OpenOCWhenUp, 0)
        ocStarting := false
        ocFollow := ""
        ShowToast("OC stack did not answer on port 10951")
        Dbg("OpenOCWhenUp: timed out")
    }
}

ModeSuffix() {
    global ScrollMode
    return (ScrollMode = "keys") ? " [K]" : " [W]"
}

UpdateTargetLabel() {
    global TargetLbl, targetName, targetHwnd
    if (!TargetLbl) {
        return
    }
    try {
        if (targetHwnd && WinExist("ahk_id " targetHwnd)) {
            targetName := WinGetProcessName("ahk_id " targetHwnd)
            TargetLbl.Value := HostLabel(targetName) ModeSuffix()
        } else {
            TargetLbl.Value := "(none)" ModeSuffix()
        }
    } catch {
        TargetLbl.Value := "(none)" ModeSuffix()
    }
}

ToggleScrollMode(*) {
    global ScrollMode
    ScrollMode := (ScrollMode = "keys") ? "wheel" : "keys"
    SaveSettings()
    UpdateTargetLabel()
    ShowToast("Scroll mode: " ScrollMode)
}

ToggleAutoHide(*) {
    global AutoHide
    AutoHide := !AutoHide
    SaveSettings()
    RefreshVisibility()
    ShowToast(AutoHide ? "Autohide on" : "Autohide off")
}

IsTargetActive() {
    global targetHwnd, MyGui, MyQuick, MyCfg
    hwnd := WinExist("A")
    if (hwnd) {
        if ((MyGui && hwnd = MyGui.Hwnd) || (MyQuick && hwnd = MyQuick.Hwnd) || (MyCfg && hwnd = MyCfg.Hwnd))
            return true
        try exe := WinGetProcessName("ahk_id " hwnd)
        catch
            exe := ""
        if (IsScrollHost(exe))
            return true
    }
    if (targetHwnd && WinExist("ahk_id " targetHwnd))
        return WinActive("ahk_id " targetHwnd) != 0
    return false
}

RefreshVisibility() {
    global MyGui, MyQuick, widgetVisible, quickVisible, AutoHide, autoHidden
    if (!MyGui) {
        return
    }
    want := widgetVisible
    if (want && AutoHide) {
        want := IsTargetActive()
    }
    if (want) {
        if (autoHidden || !WinExist(MyGui.Hwnd)) {
            try MyGui.Show("NoActivate")
        }
        autoHidden := false
        ApplyAlpha()
        if (quickVisible && MyQuick) {
            PositionQuick()
            try MyQuick.Show("NoActivate")
            ApplyAlpha(MyQuick)
        }
    } else {
        if (widgetVisible) {
            ; User wants it visible but autohide says hide - soft hide.
            try MyGui.Hide()
            autoHidden := true
        }
        if (MyQuick) {
            ; Rail follows the main widget; intent lives in quickVisible.
            try MyQuick.Hide()
        }
    }
}

AutoHideTick() {
    FollowHost()
    RefreshVisibility()
    ; Re-dock every tick: RustDesk viewport/display changes can move the main
    ; widget (snap, resolution switch) while the rail keeps stale coords.
    ; Cheap Move on an already-correct position is a no-op visually.
    global MyQuick, quickVisible
    if (quickVisible && MyQuick) {
        PositionQuick()
    }
}

; --- Scroll: wheel posts WM_MOUSEWHEEL, keys Send PgUp/PgDn ---
; Wheel is hover-based: works wherever the cursor sits, regardless of which
; control has keyboard focus. Keys need the right control focused (in OpenCode
; the input box eats PgUp). Top/End follow the same rule via WheelBurst.
; OpenCode and Cursor keep the keyboard in the prompt or the session list.
; Up is a no-op there (or it recalls a prompt). The transcript only moves
; for a wheel post. Arrow keys stay for a real terminal, where the wheel
; never reaches the TUI.
UsesWheel() {
    global ScrollMode
    if (ScrollMode != "keys")
        return true
    hwnd := EnsureTarget()
    if (!hwnd)
        return true
    try exe := WinGetProcessName("ahk_id " hwnd)
    catch
        return true
    return IsScrollHost(exe)
}

EnsureTarget() {
    global targetHwnd
    if (!targetHwnd || !WinExist("ahk_id " targetHwnd)) {
        targetHwnd := DetectTerminal()
        UpdateTargetLabel()
    }
    return targetHwnd
}

; Rune and Chromium ignore a posted WM_MOUSEWHEEL. A real wheel event,
; with the cursor over the editor, is what actually moves the transcript.
; The cursor is put back where the finger left it.
WheelPoint(&cx, &cy) {
    global targetHwnd
    cx := 0
    cy := 0
    if (!EnsureTarget()) {
        ShowToast("No scroll target - press ^!w over the editor")
        return false
    }
    try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " targetHwnd)
    catch {
        ShowToast("Target lost - pick again with ^!w")
        targetHwnd := 0
        UpdateTargetLabel()
        return false
    }
    if (ww < 200 || wh < 200 || wx < -500 || wy < -500)
        return false
    cx := wx + ww // 2
    cy := wy + wh // 2
    try WinActivate("ahk_id " targetHwnd)
    if !WinWaitActive("ahk_id " targetHwnd, , 1)
        return false
    Sleep(80)
    return true
}

EmitWheel(delta) {
    DllCall("mouse_event", "UInt", 0x800, "UInt", 0, "UInt", 0, "Int", delta, "UPtr", 0)
}

RememberCursor(&ox, &oy) {
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "ptr", pt)
    ox := NumGet(pt, 0, "int")
    oy := NumGet(pt, 4, "int")
}

PostWheel(delta) {
    global wheelQueue
    wheelQueue.Push(delta)
    ; Run after the button click returns. A wheel injected inside the click
    ; is still in the queue when the cursor is put back, so it lands on the
    ; strip and the transcript does not move.
    SetTimer(RunWheelQueue, -40)
    return true
}

RunWheelQueue() {
    global wheelQueue, targetHwnd
    batch := wheelQueue
    wheelQueue := []
    if (batch.Length = 0)
        return
    if (!WheelPoint(&cx, &cy))
        return
    RememberCursor(&ox, &oy)
    try {
        DllCall("SetCursorPos", "int", cx, "int", cy)
        Sleep(60)
        for delta in batch {
            EmitWheel(delta)
            Sleep(30)
        }
        Sleep(150)
    } finally {
        DllCall("SetCursorPos", "int", ox, "int", oy)
    }
    Dbg("RunWheelQueue: n=" batch.Length " at " cx "," cy " hwnd=" targetHwnd)
}

ScrollWheel(keyName) {
    if (!UsesWheel()) {
        switch keyName {
            case "PgUp": SendKey("{PgUp}")
            case "PgDn": SendKey("{PgDn}")
            case "Up": SendKey("{Up}")
            case "Down": SendKey("{Down}")
            default: return
        }
        return
    }
    switch keyName {
        case "PgUp":
            delta := 360
            steps := 3
        case "Up":
            delta := 360
            steps := 1
        case "Down":
            delta := -360
            steps := 1
        case "PgDn":
            delta := -360
            steps := 3
        default: return
    }
    Loop steps
        PostWheel(delta)
}

WheelBurst(delta, count := 8) {
    Loop count
        PostWheel(delta)
}

; --- Send keyboard combo: activate target first, then Send ---
; Clicking a widget button focuses the widget, so a focusless ControlSend
; to a TUI top-level window silently drops. Explicit tap = explicit intent,
; so activating the target here is correct (unlike background automation).
SendKey(keys) {
    global targetHwnd
    if (!targetHwnd || !WinExist("ahk_id " targetHwnd)) {
        targetHwnd := DetectTerminal()
        UpdateTargetLabel()
    }
    if (!targetHwnd) {
        Dbg("SendKey: no target, keys=" keys)
        ShowToast("No target - press ^!w over the editor first")
        return
    }
    try {
        alive := WinExist("ahk_id " targetHwnd) != 0
        Dbg("SendKey: keys=" keys " hwnd=" targetHwnd " alive=" alive)
        WinActivate("ahk_id " targetHwnd)
        if (!WinWaitActive("ahk_id " targetHwnd, , 1)) {
            Dbg("SendKey: focus FAILED hwnd=" targetHwnd)
            ShowToast("Target won't focus - press ^!w over the editor")
            return
        }
        Sleep(50)
        Send(keys)
        Dbg("SendKey: sent OK keys=" keys " hwnd=" targetHwnd)
        OutputDebug("[scroll-widget] sent: " keys)
    } catch as e {
        Dbg("SendKey: EXCEPTION " e.Message)
        ShowToast("Send failed: " e.Message)
    }
}

; --- Top/End jumps: follow ScrollMode so they use the working channel ---
; Wheel mode: burst of wheel posts (hover-based, input focus irrelevant).
; Keys mode (terminal targets): key burst via SendKey (focus handled there).
TopJump() {
    global TOP_KEYS
    ShowToast("Top")
    if (!UsesWheel())
        SendKey(TOP_KEYS)
    else
        WheelBurst(360)
}

EndJump() {
    global END_KEYS
    ShowToast("End")
    if (!UsesWheel())
        SendKey(END_KEYS)
    else
        WheelBurst(-360)
}

; --- Pick target window under cursor (A) ---
PickTarget(*) {
    global targetHwnd, targetName
    hwnd := WinExist("A")
    if (!hwnd) {
        return
    }
    targetHwnd := hwnd
    try {
        title := WinGetTitle("ahk_id " hwnd)
        targetName := WinGetProcessName("ahk_id " hwnd)
        Dbg("PickTarget: hwnd=" hwnd " exe=" targetName " title=" SubStr(title, 1, 60))
        ShowToast("Scroll target: " SubStr(title, 1, 40))
    } catch {
        Dbg("PickTarget: hwnd=" hwnd " (title unreadable)")
        ShowToast("Scroll target set")
    }
    UpdateTargetLabel()
    RefreshVisibility()
}

; --- Snap widget to right edge of current target ---
SnapToTarget(*) {
    global targetHwnd, MyGui, widgetVisible
    if (!targetHwnd || !WinExist("ahk_id " targetHwnd)) {
        targetHwnd := DetectTerminal()
        UpdateTargetLabel()
    }
    if (!targetHwnd) {
        ShowToast("No target to snap to")
        return
    }
    try {
        WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " targetHwnd)
        bx := wx + ww - WIDGET_W - 8
        by := wy + (wh - WIDGET_H) // 2
        ; Keep on-screen on small / scaled displays, clear tab strip.
        if (by < wy + 8) {
            by := wy + 8
        }
        if (bx < 0) {
            bx := 0
        }
        if (by + WIDGET_H > A_ScreenHeight) {
            by := A_ScreenHeight - WIDGET_H - 8
        }
        MyGui.Move(bx, by)
        if (!widgetVisible) {
            widgetVisible := true
        }
        RefreshVisibility()
        SaveSettings()
    } catch as e {
        ShowToast("Snap failed: " e.Message)
    }
}

; --- Toggle widget visibility (user intent; autohide may soft-hide) ---
ToggleWidget(*) {
    global widgetVisible, MyGui
    widgetVisible := !widgetVisible
    RefreshVisibility()
    SaveSettings()
}

; --- Toast notification ---
ShowToast(msg) {
    ToolTip(msg)
    SetTimer(() => ToolTip(), -2000)
}

; --- Error logging (overrides boot guard after parse completes) ---
LogError(exception, mode) {
    msg := exception && HasProp(exception, "Message") ? exception.Message : "Unknown"
    fPath := exception && HasProp(exception, "File") ? exception.File : A_ScriptFullPath
    line := exception && HasProp(exception, "Line") ? exception.Line : "?"
    try FileAppend("[" A_Now "] " fPath ":" line " - " msg "`n", A_ScriptDir "\scroll_widget.log")
    return 1
}
OnError(LogError)
