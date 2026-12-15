#Requires AutoHotkey v2.0
#SingleInstance Force

; ---- started from YAMA: run in the background - no window, no HUD, no tray icon ----
YAMA_MODE := (A_Args.Length >= 1 && A_Args[1] = "start")
if YAMA_MODE
    A_IconHidden := true

; ---- hotkeys: changeable in YAMA (it hands them over in a small file when it starts the bot) ----
BotKeys(id, list, opts := "On") {
    keys := Map()
    for d in list
        keys[d[1]] := d[2]
    if YAMA_MODE {
        try {
            for line in StrSplit(FileRead(A_Temp "\yama_keys_" id ".txt", "UTF-8"), "`n", "`r") {
                k := InStr(line, "=")
                if (k > 1 && keys.Has(SubStr(line, 1, k - 1)) && SubStr(line, k + 1) != "")
                    keys[SubStr(line, 1, k - 1)] := SubStr(line, k + 1)
            }
        }
    }
    for d in list {
        pre := (d.Length >= 4) ? d[4] : ""
        try {
            Hotkey(pre keys[d[1]], d[3], opts)
        } catch {
            try Hotkey(pre d[2], d[3], opts)        ; a key that does not work: back to the default
        }
    }
}
BotKeys("afk", [["start", "Up", (*) => StartAFK(), "~"], ["stop", "Down", (*) => StopAFK(), "~"], ["faster", "PgUp", (*) => ChangeInterval(1), "~"]
    , ["slower", "PgDn", (*) => ChangeInterval(-1), "~"], ["menu", "F6", (*) => ToggleMenu()], ["quit", "F10", (*) => ExitApp()]])
Persistent

; =====================================================
;   ANTI-AFK  -  moves the camera every X seconds
;   ↑ Up arrow    = START
;   ↓ Down arrow  = STOP
;   PgUp / PgDn   = change interval (10-60 s)
;   F6            = show / hide menu
;   F10           = exit script
; =====================================================

; ----- Settings you can tweak -----
MOVE_PIXELS := 200      ; how far the camera turns (bigger = more turn)
MOVE_STEPS  := 20       ; smoothness of the turn
DEFAULT_IDX := 3        ; default interval: 1=10s 2=20s 3=30s 4=40s 5=50s 6=60s

; ----- State -----
Intervals     := [10, 20, 30, 40, 50, 60]
IntervalIdx   := DEFAULT_IDX
Running       := false
NextMoveTick  := 0
StartTick     := 0
MoveCount     := 0
UseRightClick := true
MenuVisible   := true

; ----- Menu (top left) -----
myGui := Gui("+AlwaysOnTop -Caption +ToolWindow", "Anti-AFK")
myGui.BackColor := "1E1E1E"
myGui.MarginX := 12
myGui.MarginY := 10
myGui.SetFont("s10 cWhite", "Segoe UI")

titleTxt := myGui.Add("Text", "xm ym w230", "ANTI-AFK  •  Camera")
titleTxt.SetFont("s12 bold c00D4FF")

statusTxt := myGui.Add("Text", "xm y+8 w230", "Status: STOPPED")
statusTxt.SetFont("bold cFF5555")

myGui.Add("Text", "xm y+10", "Interval:")
intervalDDL := myGui.Add("DropDownList", "x+8 yp-3 w80 Choose" IntervalIdx
    , ["10 sec", "20 sec", "30 sec", "40 sec", "50 sec", "60 sec"])
intervalDDL.SetFont("cBlack")
intervalDDL.OnEvent("Change", OnIntervalChange)

nextTxt  := myGui.Add("Text", "xm y+10 w230", "Next move: --")
lastTxt  := myGui.Add("Text", "xm y+4 w230",  "Last move: --")
countTxt := myGui.Add("Text", "xm y+4 w230",  "Moves done: 0")
timeTxt  := myGui.Add("Text", "xm y+4 w230",  "Running time: 00:00:00")

rcChk := myGui.Add("CheckBox", "xm y+10 w14 h16 Checked")
rcChk.OnEvent("Click", OnRightClickToggle)
myGui.Add("Text", "x+4 yp w210", "Hold right-click while moving")

myGui.Add("Text", "xm y+10 w230 h1 0x10")  ; separator line
keysTxt := myGui.Add("Text", "xm y+6 w230"
    , "↑ Start     ↓ Stop`nPgUp / PgDn  Change interval`nF6 Hide menu     F10 Exit")
keysTxt.SetFont("s9 cAAAAAA")

myGui.Show("x10 y10 AutoSize NoActivate")
WinSetTransparent(235, myGui)   ; before hiding: a hidden window can not be changed
if YAMA_MODE {
    myGui.Hide()                  ; F6 still shows it
    MenuVisible := false
}

; Drag the menu with the left mouse button
OnMessage(0x201, WM_LBUTTONDOWN)

; Refresh the info 5 times per second
SetTimer(Tick, 200)

; ---- Yama live stats: written once a second when started from YAMA ----
YamaStats() {
    try {
        f := FileOpen(A_Temp "\yama_stats_afk.txt", "w", "UTF-8")
        f.Write("active=" (Running ? 1 : 0) "`nmoves=" MoveCount "`n")
        f.Close()
    }
}
if (A_Args.Length >= 1 && A_Args[1] = "start")
    SetTimer(YamaStats, 1000)

; ----- Yama launcher: "start [intervalIndex 1-6] [rightClick 0/1]" -----
if (A_Args.Length >= 1 && A_Args[1] = "start") {
    if (A_Args.Length >= 2 && IsInteger(A_Args[2]) && A_Args[2] >= 1 && A_Args[2] <= 6) {
        IntervalIdx := Integer(A_Args[2])
        intervalDDL.Choose(IntervalIdx)
    }
    if (A_Args.Length >= 3) {
        UseRightClick := (A_Args[3] = "1")
        rcChk.Value := UseRightClick ? 1 : 0
    }
    StartAFK()
}

; ----- Hotkeys (~ = the key still works in the game) -----

; =====================================================
;   Functions
; =====================================================
StartAFK() {
    global Running, NextMoveTick, StartTick, MoveCount
    if Running
        return
    Running := true
    StartTick := A_TickCount
    MoveCount := 0
    NextMoveTick := A_TickCount + Intervals[IntervalIdx] * 1000
    statusTxt.Text := "Status: RUNNING"
    statusTxt.SetFont("c00FF66")
    countTxt.Text := "Moves done: 0"
    if !YAMA_MODE                 ; from YAMA, only YAMA plays a sound
        SoundBeep(900, 120)
}

StopAFK() {
    global Running
    if !Running
        return
    Running := false
    statusTxt.Text := "Status: STOPPED"
    statusTxt.SetFont("cFF5555")
    nextTxt.Text := "Next move: --"
    if !YAMA_MODE
        SoundBeep(500, 120)
}

ChangeInterval(dir) {
    global IntervalIdx
    IntervalIdx += dir
    if (IntervalIdx > Intervals.Length)
        IntervalIdx := 1
    if (IntervalIdx < 1)
        IntervalIdx := Intervals.Length
    intervalDDL.Choose(IntervalIdx)
    ApplyInterval()
}

OnIntervalChange(ctrl, *) {
    global IntervalIdx
    IntervalIdx := ctrl.Value
    ApplyInterval()
}

ApplyInterval() {
    global NextMoveTick
    if Running
        NextMoveTick := A_TickCount + Intervals[IntervalIdx] * 1000
}

OnRightClickToggle(ctrl, *) {
    global UseRightClick
    UseRightClick := ctrl.Value
}

Tick() {
    global NextMoveTick
    if !Running
        return
    if (A_TickCount >= NextMoveTick) {
        MoveCamera()
        NextMoveTick := A_TickCount + Intervals[IntervalIdx] * 1000
    }
    remaining := Max(0, Ceil((NextMoveTick - A_TickCount) / 1000))
    nextTxt.Text := "Next move in: " remaining " sec"
    timeTxt.Text := "Running time: " FormatDuration(A_TickCount - StartTick)
}

MoveCamera() {
    global MoveCount
    stepPx := Max(1, Round(MOVE_PIXELS / MOVE_STEPS))

    if UseRightClick {
        DllCall("mouse_event", "UInt", 0x0008, "Int", 0, "Int", 0, "UInt", 0, "UPtr", 0) ; right down
        Sleep(40)
    }

    ; turn right...
    Loop MOVE_STEPS {
        DllCall("mouse_event", "UInt", 0x0001, "Int", stepPx, "Int", 0, "UInt", 0, "UPtr", 0)
        Sleep(10)
    }
    Sleep(200)
    ; ...then back left to where it was
    Loop MOVE_STEPS {
        DllCall("mouse_event", "UInt", 0x0001, "Int", -stepPx, "Int", 0, "UInt", 0, "UPtr", 0)
        Sleep(10)
    }

    if UseRightClick {
        Sleep(40)
        DllCall("mouse_event", "UInt", 0x0010, "Int", 0, "Int", 0, "UInt", 0, "UPtr", 0) ; right up
    }

    MoveCount += 1
    countTxt.Text := "Moves done: " MoveCount
    lastTxt.Text := "Last move: " FormatTime(, "HH:mm:ss")
}

ToggleMenu() {
    global MenuVisible
    MenuVisible := !MenuVisible
    if MenuVisible
        myGui.Show("NoActivate")
    else
        myGui.Hide()
}

FormatDuration(ms) {
    s := ms // 1000
    return Format("{:02d}:{:02d}:{:02d}", s // 3600, Mod(s // 60, 60), Mod(s, 60))
}

WM_LBUTTONDOWN(wParam, lParam, msg, hwnd) {
    if (hwnd = myGui.Hwnd)
        PostMessage(0xA1, 2, , , "ahk_id " myGui.Hwnd)
}
