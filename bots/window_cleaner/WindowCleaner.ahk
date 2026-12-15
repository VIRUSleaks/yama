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
BotKeys("cleaner", [["start", "F1", (*) => StartAuto()], ["stop", "F2", (*) => StopAll()], ["speed", "F3", HkSpeed], ["wipe", "F4", HkWipe], ["quit", "Esc", (*) => ExitApp()]])
SetWorkingDir A_ScriptDir
; ============================================================
;  Window Cleaner helper (AutoHotkey v2) - v7  (auto detect, all dirt colours)
;
;  F1  = START auto mode:
;          sees "Clean this pane" + ORANGE circle -> presses E
;          wipes fast until the pane is done, then waits for the next one
;          RED circle -> does NOT press E
;  F2  = STOP (releases the mouse right away)
;  F3  = change speed (1 safe / 2 fast / 3 turbo / 4 insane)
;  F4  = wipe once now (if you pressed E yourself)
;  Esc = exit
;
;  Keep the "img" folder next to this script.
;  Game must run in BORDERLESS / WINDOWED mode at 1920x1080
;  (fullscreen hides the screen from the script).
; ============================================================

; ---------- SETTINGS ----------
InteractKey := "e"
Speed       := 3        ; start speed (1-4)
StartWait   := 1500     ; ms to wait for the dirt screen after pressing E
AfterDone   := 1000     ; ms pause after a pane is done
MaxWipe     := 12000    ; ms safety limit for one pane
ScanEvery   := 100      ; ms between looks for the "Clean this pane" prompt
PromptVar   := 60       ; image match tolerance (raise if it never sees the prompt)
ToastVar    := 70
OrangeVar   := 40
RedVar      := 30
ProgressVar := 60
DirtBR      := 45       ; dirt colour rule: blue must be this much higher than red
DirtBG      := 20       ; ...and this much higher than green (lower both if a dirt colour is missed)
; ------------------------------

;               RowStep StepPx StepDelay
Presets    := [[ 90,    40,    5],    ; 1 safe
               [120,    60,    5],    ; 2 fast
               [150,    90,    4],    ; 3 turbo
               [170,   120,    3]]    ; 4 insane
SpeedNames := ["safe", "fast", "turbo", "insane"]

IMG := A_ScriptDir "\img\"
for f in ["clean_text.png", "pane_cleaned.png", "orange.png", "red.png", "progress.png"]
    if !FileExist(IMG f) {
        MsgBox "Missing image: img\" f "`n`nKeep the img folder next to this script.", "Window Cleaner"
        ExitApp
    }

CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"
SendMode "Event"
SetKeyDelay 20, 40
SetMouseDelay -1
DllCall("Winmm\timeBeginPeriod", "UInt", 1)   ; precise Sleep
OnExit Cleanup

global W := A_ScreenWidth, H := A_ScreenHeight
global L := 0, R := W - 1, T := 0, B := H - 1
global Active := false, Busy := false, StopNow := false
global Done := false, GoneCount := 0, LastCheck := 0
global Panes := 0, State := "Off  (F1 = start)"
global RowStep := 0, StepPx := 0, StepDelay := 0
ApplySpeed()

; points used to recognise the dirt screen (blue AND grey-blue dirt both tint the screen blue)
global BluePts := [[40, H - 60], [W - 60, H - 60], [W // 2, H - 15], [40, H // 2]
                 , [W - 40, H // 2], [W // 2, 60], [W // 4, H - 40], [W * 3 // 4, H - 40]]

; ---------- status box (top-left) ----------
global SG := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20")
SG.BackColor := "101418"
SG.MarginX := 10, SG.MarginY := 6
SG.SetFont("s10 bold cWhite", "Segoe UI")
global SLine1 := SG.AddText("w340", "")
SG.SetFont("s10 norm c7CFC9A")
global SLine2 := SG.AddText("w340 y+2", "")
SG.SetFont("s8 norm c9A9A9A")
SG.AddText("w340 y+4", "F1 start   F2 stop   F3 speed   F4 wipe now   Esc exit")
if !YAMA_MODE {                       ; from YAMA the box stays hidden
    SG.Show("x10 y40 NoActivate AutoSize")
    WinSetTransparent 215, "ahk_id " SG.Hwnd
}
UpdateStatus()

if (W != 1920 || H != 1080)
    SetStatus("Warning: made for 1920x1080 (yours " W "x" H ")")

; ---- Yama live stats: written once a second when started from YAMA ----
YamaStats() {
    try {
        f := FileOpen(A_Temp "\yama_stats_cleaner.txt", "w", "UTF-8")
        f.Write("active=" (Active ? 1 : 0) "`npanes=" Panes "`nstate=" State "`n")
        f.Close()
    }
}
if (A_Args.Length >= 1 && A_Args[1] = "start")
    SetTimer(YamaStats, 1000)

; ---------- Yama launcher: "start [speed 1-4]" ----------
StartAuto() {
    global Active, StopNow
    if Active
        return
    Active := true, StopNow := false
    SetStatus("Looking for a pane...")
    SetTimer Watch, ScanEvery
}

if (A_Args.Length >= 1 && A_Args[1] = "start") {
    if (A_Args.Length >= 2 && IsInteger(A_Args[2]) && A_Args[2] >= 1 && A_Args[2] <= 4) {
        Speed := Integer(A_Args[2])
        ApplySpeed()
        UpdateStatus()
    }
    StartAuto()
}

; ---------- hotkeys ----------
HkSpeed(*) {
    global Speed
    Speed := Mod(Speed, Presets.Length) + 1
    ApplySpeed()
    UpdateStatus()
}

HkWipe(*) {
    global StopNow
    if Busy
        return
    StopNow := false
    if !OverlayUp() {
        SetStatus("Dirt screen not open")
        return
    }
    CleanPane(false)
}


; ---------- main loop ----------
Watch() {
    if Busy || !Active
        return
    if OverlayUp() {                 ; dirt screen already open (you pressed E)
        CleanPane(false)
        return
    }
    if FindPrompt(&px, &py) {
        if NearImage(px, py, "orange.png", OrangeVar) {
            SetStatus("Orange circle - pressing E")
            CleanPane(true)
        } else if NearImage(px, py, "red.png", RedVar)
            SetStatus("Red circle - can't clean this one")
        else
            SetStatus("Prompt seen, no orange circle")
    } else
        SetStatus("Looking for a pane...")
}

CleanPane(pressE) {
    global Busy, Done, GoneCount, LastCheck, Panes
    Busy := true

    if pressE {
        Send "{" InteractKey "}"
        t0 := A_TickCount
        while !OverlayUp() {          ; never hold the mouse unless the dirt screen is open
            if StopNow || (A_TickCount - t0 > StartWait) {
                SetStatus(StopNow ? "Stopped" : "Pressed E - nothing opened")
                Sleep 400
                Busy := false
                return
            }
            Sleep 40
        }
    }

    SetStatus("Cleaning...")
    Done := false, GoneCount := 0, LastCheck := 0
    MouseMove L, T, 0
    Click "Down"
    start := A_TickCount, pass := 0
    while !Done && !StopNow && (A_TickCount - start < MaxWipe) {
        pass++
        Wipe(Mod(pass, 2) = 0)        ; every 2nd pass is shifted half a row, bottom -> top
    }
    Click "Up"

    if Done {
        Panes++
        SetStatus(ToastSeen() ? "Pane cleaned!" : "Pane done")
        UpdateStatus()
        Sleep AfterDone
    } else if !StopNow
        SetStatus("Time limit reached")

    Busy := false
    if Active && !StopNow
        SetStatus("Looking for a pane...")
}

StopAll() {
    global Active, StopNow
    Active := false, StopNow := true
    SetTimer Watch, 0
    Click "Up"
    SetStatus("Stopped  (F1 = start)")
}

; ---------- wiping ----------
Wipe(shifted) {
    if !shifted {
        y := T, dir := 1
        Loop {
            Line(dir = 1 ? L : R, y, dir = 1 ? R : L, y)
            if Done || StopNow || y >= B
                return
            ny := Min(y + RowStep, B)
            Line(dir = 1 ? R : L, y, dir = 1 ? R : L, ny)
            y := ny, dir := -dir
        }
    } else {
        y := B, dir := 1
        MouseMove L, B, 0
        Loop {
            Line(dir = 1 ? L : R, y, dir = 1 ? R : L, y)
            if Done || StopNow || y <= T
                return
            ny := Max(y - RowStep, T)
            if (y = B)
                ny := Max(B - RowStep // 2, T)
            Line(dir = 1 ? R : L, y, dir = 1 ? R : L, ny)
            y := ny, dir := -dir
        }
    }
}

Line(x1, y1, x2, y2) {
    dist := Sqrt((x2 - x1) ** 2 + (y2 - y1) ** 2)
    n := Max(1, Ceil(dist / StepPx))
    Loop n {
        if Done || StopNow
            return
        f := A_Index / n
        MouseMove Round(x1 + (x2 - x1) * f), Round(y1 + (y2 - y1) * f), 0
        Sleep StepDelay
        CheckDone()
    }
}

; pane is done when the dirt tint AND the "Progress" text are both gone (checked every 100 ms)
CheckDone() {
    global Done, GoneCount, LastCheck
    if (A_TickCount - LastCheck < 100)
        return
    LastCheck := A_TickCount
    if (BlueCount() <= 2 && !ProgressSeen()) {
        GoneCount++
        if GoneCount >= 2
            Done := true
    } else
        GoneCount := 0
}

; ---------- detection ----------
BlueCount() {
    n := 0
    for p in BluePts {
        c := Integer(PixelGetColor(p[1], p[2]))
        r := (c >> 16) & 0xFF, g := (c >> 8) & 0xFF, b := c & 0xFF
        if (b >= 100 && b - r >= DirtBR && b - g >= DirtBG)
            n++
    }
    return n
}

OverlayUp() => (BlueCount() >= 5) || ProgressSeen()

; the "Progress: xx%" text in the middle-bottom - shows with every dirt colour
ProgressSeen() {
    try return ImageSearch(&x, &y, Round(W / 2) - 100, Round(H * 0.875), Round(W / 2) + 50, Round(H * 0.925)
        , "*" ProgressVar " *TransFF00FF " IMG "progress.png")
    return false
}

FindPrompt(&x, &y) {
    try return ImageSearch(&x, &y, Round(W * 0.15), Round(H * 0.15), Round(W * 0.85), Round(H * 0.85)
        , "*" PromptVar " *TransFF00FF " IMG "clean_text.png")
    return false
}

NearImage(px, py, file, var) {
    x1 := Max(0, px - 330), y1 := Max(0, py - 80)
    x2 := Min(R, px + 300), y2 := Min(B, py + 260)
    try return ImageSearch(&ox, &oy, x1, y1, x2, y2, "*" var " " IMG file)
    return false
}

ToastSeen() {
    try return ImageSearch(&x, &y, Round(W * 0.30), Round(H * 0.83), Round(W * 0.71), B
        , "*" ToastVar " *TransFF00FF " IMG "pane_cleaned.png")
    return false
}

; ---------- helpers ----------
ApplySpeed() {
    global RowStep, StepPx, StepDelay
    p := Presets[Speed]
    RowStep := p[1], StepPx := p[2], StepDelay := p[3]
}

SetStatus(s) {
    global State
    if (s = State)
        return
    State := s
    UpdateStatus()
}

UpdateStatus() {
    SLine1.Value := "WINDOW CLEANER   " (Active ? "● AUTO ON" : "○ OFF")
                  . "   |   Speed " Speed " (" SpeedNames[Speed] ")"
    SLine2.Value := State "   |   Panes: " Panes
}

Cleanup(*) {
    Click "Up"
    DllCall("Winmm\timeEndPeriod", "UInt", 1)
}
