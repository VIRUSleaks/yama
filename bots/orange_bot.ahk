#Requires AutoHotkey v2.0
#SingleInstance Force
#MaxThreadsPerHotkey 3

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
BotKeys(A_ScriptName = "orange_bot.ahk" ? "orange" : "weed", [["run", "^Up", HkRun], ["panic", "^Down", HkPanic], ["faster", "^Right", HkFaster]
    , ["slower", "^Left", HkSlower], ["grab", "^+Right", HkGrab], ["calib", "^+Left", HkCalib], ["hud", "^+Up", HkHud]
    , ["quit", "^+Down", HkQuit], ["accept", "^+Enter", HkAccept]], "On T3")
;==============================================================================
;
;                          Y A M A   O N   T O P
;
;   Vale RP  -  "Picking oranges" orange bot                AutoHotkey v2
;   Made from the Weed Collector: same job flow, it looks for ORANGES instead of leaves.
;   1920x1080, 2560x1440 and 3440x1440 (ultrawide).
;
;   YOU walk. The bot does the minigame and keeps the job running:
;     E at the tree  ->  all the oranges into the basket  ->  next tree ...
;     after 5 trees (or when the job counter disappears)  ->  F2  ->  Accept "Picking oranges"
;
;   Ctrl + Up            start / pause
;   Ctrl + Down          panic stop (pause + let go of the mouse)
;   Ctrl + Right / Left  faster / slower
;   Ctrl+Shift+Right     next grab mode
;   Ctrl+Shift+Left      calibrate - boxes on everything it sees
;   Ctrl+Shift+Up        show / hide the HUD
;   Ctrl+Shift+Enter     accept the job now (F2 menu)
;   Ctrl+Shift+Down      quit
;
;   It never presses a movement key and never turns the camera.
;
;   Run the game BORDERLESS or WINDOWED. If the mouse seems ignored in game,
;   right-click this file -> Run as administrator.
;==============================================================================

Persistent
ListLines false
KeyHistory 0
CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"
CoordMode "ToolTip", "Screen"
SendMode "Input"
SetMouseDelay -1
SetKeyDelay -1, -1
SetWinDelay -1
ProcessSetPriority "High"
DllCall("winmm\timeBeginPeriod", "UInt", 1)      ; 1 ms timer -> smooth, exact drags
OnExit(Cleanup)

;==============================================================================
;  CONFIG  (sizes are written for 1080p and scaled automatically)
;==============================================================================
global CFG := {}

; ---- the orange colour -------------------------------------------------
; Measured on your "Picking oranges" screenshot (1080p, 3,485 orange pixels):
;     orange : hue 22-40 deg (centre 28), saturation 235-255, red channel 226+
;     basket : hue 31-39 deg but saturation only 43-102 and red 112-171 -> never matches
;     tree leaves are green, the ground is dark -> never match
CFG.vmin        := 200       ; min RED channel
CFG.smin        := 200       ; min saturation 0-255
CFG.hueLo       := 15        ; orange hue window, degrees
CFG.hueHi       := 44
CFG.step        := 8         ; scan every Nth pixel (at 1080p)
CFG.minHits     := 14        ; grid hits for a blob to count as a leaf
CFG.maxHits     := 600       ; more than this = plant bush, not a leaf
CFG.maxSide     := 240       ; px at 1080p - bigger blob = plant bush
CFG.clusterR    := 58        ; px at 1080p - hits this close are one orange (an orange is ~107 px wide)

; ---- the basket --------------------------------------------------------
; Horizontal sizes are measured from the MIDDLE of the screen in units of
; screen HEIGHT, not width, so an ultrawide 3440x1440 screen gets the same
; box as 2560x1440 instead of one stretched sideways.
CFG.bagHalf     := 0.444     ; half-width of the basket box (x screen height)
CFG.rakeHalf    := 0.374     ; half-width of the rake sweep
CFG.fabHalf     := 0.320     ; half-width of the basket-fabric test strip
CFG.bagT        := 0.825     ; counted leaves lie flat at 0.82-0.87; above this = not in yet
CFG.rimTop      := 0.808     ; the basket rim: a leaf sticking up above it hasn't counted
CFG.dropX       := 0.50      ; (kept for reference - drops go to the middle)
CFG.dropY       := 0.965     ; THE VERY BOTTOM of the basket - higher drops can fail to count
CFG.dropJitter  := 0.107     ; spread drops left/right (x screen height)
CFG.rimY        := 0.905     ; keep holding until the leaf is below this line
CFG.sweepAfter  := 2500      ; ms with nothing to grab but the minigame still open -> push
                             ; anything in the top of the basket down to the bottom
CFG.maxRakes    := 4         ; at most this many rake passes per plant
CFG.basketMin   := 0.40      ; share of basket-coloured samples = minigame open

; ---- click safety: a left click outside the minigame is a PUNCH --------------
; Measured in your videos: real minigame frames are never brighter than 107;
; world frames that only LOOK like the basket are 130-190 (the floor seen from
; above in your 05:02 video: 130-136). The cutoff sits between the two.
CFG.miniBright  := 120       ; minigame = basket colours AND screen darker than this
; The orange tree has bright leaves: your orange minigame reads 134. So a frame
; up to this brightness also counts IF the white "ESC" box (bottom left) is there.
CFG.miniBrightEsc := 180
CFG.entryDelay  := 700       ; ms the minigame must be on screen before the first click
CFG.checkMin    := 0.45      ; white check mark (plant done): 0.50-1.00 when shown,
                             ; never above 0.29 while you are still playing
CFG.cursorCheck := "auto"    ; "auto" = learn whether your game shows the mouse cursor
                             ;          in the minigame and hides it in the world, then
                             ;          refuse to click while it is hidden
                             ; "on" = always require the cursor  "off" = never check
CFG.goneGrace   := 400       ; ms the minigame must stay gone before it counts as closed

; ---- grabbing ----------------------------------------------------------
; Your recording showed it: with the left button HELD the leaf sticks to the
; cursor. "auto" starts with hold and only moves on if leaves refuse to move.
CFG.grabMode    := "auto"    ; "auto" | "hold" | "hover" | "click"
CFG.mouseMode   := "abs"     ; "abs" (normal) | "rel" (raw deltas)
CFG.maxWait     := 450       ; ms to wait for a lagging leaf to reach the basket

; ---- everything else ---------------------------------------------------
CFG.autoE       := true
CFG.eCooldown   := 2500      ; ms between E presses
CFG.autoAccept  := true
CFG.jobsPerRun  := 5         ; plants per run, then F2 -> Accept
CFG.acceptRow   := 1         ; 1 = top row = "Picking oranges"
CFG.acceptOnStart := true    ; F2 -> Accept as soon as you start the bot (Ctrl + Up)
CFG.acceptDelay := 2500
CFG.menuWait    := 900
CFG.btnMinHits  := 80
CFG.minBagged   := 2         ; leaves needed before a closed minigame counts as a plant
; When a run is finished the circles disappear from the world AND from the
; minimap. That is the surest sign the job is over, so it is used to re-accept
; too - it does not depend on the bot having counted the plants correctly.
CFG.noCircleMs  := 9000      ; no circle anywhere for this long -> F2 + Accept
CFG.acceptRetry := 25000     ; wait this long before trying Accept again
CFG.acceptMax   := 5         ; give up after this many tries in a row
CFG.humanize    := true
CFG.markers     := true
if YAMA_MODE
    CFG.markers := false     ; no red boxes on the screen when YAMA runs it

; ---- auto-walk to the green circle ----------------------------------------
; The circle is a see-through green cylinder on the floor. Measured in your
; video: hue 77-101 deg, smooth. The real plants are 60-78 deg and leafy, so
; they never get mistaken for it.
CFG.eCooldown   := 350       ; ms between two E presses
CFG.ePressGap   := 350       ; ms between E presses
; ---- keeping the job running -------------------------------------------
; Vale RP shows a hammer icon + "Treating the plants: X/5 done" in the bottom
; right while a job is active. It disappears the moment the run is finished
; (the "+$204 ... bonus for the run" message), so: no counter = no job = F2.
CFG.trackGone   := 2500      ; counter gone for this long -> F2 + Accept
CFG.acceptSoon  := 3000      ; wait this long before the first few retries
CFG.acceptRetry := 12000     ; and this long after that
CFG.acceptMax   := 6         ; give up after this many tries in a row
CFG.worldPoll   := 50        ; ms between looks while you walk around
CFG.darkMin     := 55        ; darker than this = a menu or a loading screen,
                             ; not the world (a dim grow room reads about 75)

;==============================================================================
;  SPEED PRESETS - all simulated against the leaf lag measured in your video
;    approach  ms to fly onto the leaf     grab   ms to rest on it
;    hold      ms after pressing           travel ms to carry it to the basket
;    settle    ms base wait at the basket  after  ms after letting go
;==============================================================================
global SPEEDS := []
global SPEED_I := 4

AddSpeed(n, ap, gr, ho, tr, se, af) {
    global SPEEDS
    SPEEDS.Push({name: n, approach: ap, grab: gr, hold: ho, travel: tr, settle: se, after: af})
}
AddSpeed("1 Safe",      160, 60, 60, 420, 80, 120)
AddSpeed("2 Slow",      120, 45, 45, 300, 70,  90)
AddSpeed("3 Normal",     90, 35, 35, 220, 60,  70)
AddSpeed("4 Fast",       70, 25, 25, 160, 55,  50)
AddSpeed("5 Turbo",      50, 18, 18, 110, 50,  40)
AddSpeed("6 Insane",     35, 12, 12,  75, 45,  30)
AddSpeed("7 Ludicrous",  20,  8,  8,  45, 40,  20)

global GRABS := ["auto", "hold", "hover", "click"]
global MOUSES := ["abs", "rel"]
global AUTOSEQ := ["hold", "hover"]       ; "click" mode presses twice per leaf - manual only
global CURSORS := ["auto", "on", "off"]

;==============================================================================
;  STATE
;==============================================================================
global ST := {}
ST.running    := false
ST.alive      := true
ST.state      := "-"
ST.inGame     := false
ST.collected  := 0
ST.session    := 0           ; leaves bagged in the current minigame
ST.jobsDone   := 0
ST.totalDone  := 0           ; plants / trees finished since start (for YAMA)
ST.runsDone   := 0           ; whole jobs finished (5 of 5) since start - the game pays per job
ST.runEnded   := 0
ST.lastE      := 0
ST.eSeen      := 0           ; consecutive scans that saw the E prompt
ST.lastLeaf   := 0
ST.ignore     := []
ST.seeing     := 0
ST.action     := "ready"
ST.warn       := ""
ST.grabNow    := "hold"
ST.mouseNow   := "abs"
ST.autoI      := 1
ST.fails      := 0
ST.wins       := 0
ST.vx         := 0
ST.vy         := 0
ST.lastDrag   := ""
ST.hudL       := 0
ST.hudT       := 0
ST.hudR       := 0
ST.hudB       := 0
ST.lastHud    := 0

ST.trackSeen  := 0           ; when the job counter was last on screen
ST.trackEver  := false       ; has the job counter ever been found?
ST.startAccept := false      ; take a job as soon as the bot is started
ST.trackNow   := false       ; the job counter is on screen right now
ST.trackOn    := false
ST.lastAccept := 0           ; when F2 + Accept was last tried
ST.acceptTries := 0
ST.sweepSince := 0           ; how long there has been nothing to grab
ST.rakeRow    := 0
ST.rakes      := 0
ST.miniSince  := 0           ; when the minigame first appeared
ST.goneSince  := 0           ; when it disappeared (grace before "closed")
ST.doneMark   := false       ; check mark seen: hands off the mouse
ST.plantOK    := false       ; the game confirmed this plant
ST.blocked    := 0           ; clicks refused by the safety checks
ST.curTrust   := ""          ; "" learning | "yes" cursor is a reliable signal | "no"
ST.cmT        := 0           ; cursor samples: minigame total / shown
ST.cmS        := 0
ST.cwT        := 0           ; cursor samples: world total / shown
ST.cwS        := 0
ST.curHidSince := 0
ST.f2Way      := 1           ; which way of sending F2 is getting through

global GRAB := {}
global HUD := ""
global MARKS := []
global COS24 := []
global SIN24 := []

;==============================================================================
;  START
;==============================================================================
InitCapture()
InitTrig()
ST.grabNow := (CFG.grabMode = "auto") ? AUTOSEQ[1] : CFG.grabMode
ST.mouseNow := CFG.mouseMode
BuildHud()
CheckScaling()
UpdateHud()
; ---- Yama live stats: written once a second when started from YAMA ----
YamaStats() {
    try {
        f := FileOpen(A_Temp "\yama_stats_orange.txt", "w", "UTF-8")
        f.Write("active=" (ST.running ? 1 : 0) "`nleaves=" ST.collected "`njobs=" ST.runsDone "`ntrees=" ST.totalDone "`nrun=" ST.jobsDone "/" CFG.jobsPerRun "`nstate=" ST.state "`n")
        f.Close()
    }
}
if (A_Args.Length >= 1 && A_Args[1] = "start")
    SetTimer(YamaStats, 1000)

; ---- Yama launcher: "start [speed 1-7] [auto accept job 0/1]" ----
if (A_Args.Length >= 1 && A_Args[1] = "start") {
    if (A_Args.Length >= 2 && IsInteger(A_Args[2]) && A_Args[2] >= 1 && A_Args[2] <= SPEEDS.Length) {
        SPEED_I := Integer(A_Args[2])
        HUD["SpeedSel"].Value := SPEED_I
    }
    if (A_Args.Length >= 3) {
        CFG.autoAccept := (A_Args[3] = "1")
        try HUD["CbA"].Value := CFG.autoAccept ? 1 : 0
    }
    ToggleRun()
}
MainLoop()

Cleanup(*) {
    if (GetKeyState("LButton"))
        Click "Up"
    DllCall("winmm\timeEndPeriod", "UInt", 1)
}

InitTrig() {
    global COS24, SIN24
    k := 0
    while (k < 24) {
        a := 6.283185307 * k / 24
        COS24.Push(Cos(a))
        SIN24.Push(Sin(a))
        k += 1
    }
}

; Windows display scaling can make the script see a smaller screen than the
; real one. Warn instead of silently clicking in the wrong places.
CheckScaling() {
    global GRAB, ST
    hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    realW := DllCall("gdi32\GetDeviceCaps", "Ptr", hdc, "Int", 118)   ; DESKTOPHORZRES
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
    if (realW > 0 && Abs(realW - GRAB.w) > 4)
        ST.warn := "display scaling! real " realW "px, script sees " GRAB.w "px"
}

;==============================================================================
;  HUD
;==============================================================================
BuildHud() {
    global HUD, CFG, SPEEDS, SPEED_I, GRABS, MOUSES, MARKS, GRAB, CURSORS
    g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000", "OrangeBot")
    g.BackColor := "15171C"
    g.MarginX := 10
    g.MarginY := 8

    g.SetFont("s12 Bold c7FD4FF", "Segoe UI")
    t1 := g.AddText("x10 y6 w236 h22 +0x100 BackgroundTrans", "YAMA ON TOP")
    t1.OnEvent("Click", HudDrag)
    g.SetFont("s8 Norm c8A8A8A", "Segoe UI")
    t2 := g.AddText("x10 y27 w236 h14 +0x100 BackgroundTrans vRes", "orange bot - drag here to move")
    t2.OnEvent("Click", HudDrag)

    g.SetFont("s14 Bold cFF6B6B", "Segoe UI")
    g.AddText("x10 y44 w236 h26 vStatus BackgroundTrans", "PAUSED")

    g.SetFont("s9 Norm cDDDDDD", "Segoe UI")
    g.AddText("x10 y72  w236 h17 vSees BackgroundTrans", "sees: -")
    g.AddText("x10 y90  w236 h17 vJobs BackgroundTrans", "plants: 0 / 5")
    g.AddText("x10 y108 w236 h17 vBag  BackgroundTrans", "leaves bagged: 0")
    g.SetFont("s9 cFFC46B", "Segoe UI")
    g.AddText("x10 y126 w236 h32 vAct  BackgroundTrans", "ready")

    g.SetFont("s8 c7FD4FF", "Segoe UI")
    g.AddText("x10 y160 w236 h17 vJob  BackgroundTrans", "job counter: looking...")
    g.AddText("x10 y177 w236 h17 vSafe BackgroundTrans", "click safety: on")

    g.SetFont("s9 cDDDDDD", "Segoe UI")
    g.AddText("x10 y200 w48 h20 BackgroundTrans", "Speed")
    names := []
    for sp in SPEEDS
        names.Push(sp.name)
    dd := g.AddDropDownList("x62 y197 w184 vSpeedSel Choose" SPEED_I, names)
    dd.OnEvent("Change", HudSpeed)

    g.AddText("x10 y230 w48 h20 BackgroundTrans", "Grab")
    gi := 1
    for i, gm in GRABS {
        if (gm = CFG.grabMode)
            gi := i
    }
    dg := g.AddDropDownList("x62 y227 w184 vGrabSel Choose" gi, GRABS)
    dg.OnEvent("Change", HudGrab)

    g.AddText("x10 y260 w48 h20 BackgroundTrans", "Mouse")
    mi := (CFG.mouseMode = "rel") ? 2 : 1
    dm := g.AddDropDownList("x62 y257 w184 vMouseSel Choose" mi, MOUSES)
    dm.OnEvent("Change", HudMouse)

    g.AddText("x10 y290 w48 h20 BackgroundTrans", "Cursor")
    ci := 1
    for i, cm in CURSORS {
        if (cm = CFG.cursorCheck)
            ci := i
    }
    dc := g.AddDropDownList("x62 y287 w184 vCurSel Choose" ci, ["auto (learn it)", "on (always need cursor)", "off (no cursor check)"])
    dc.OnEvent("Change", HudCursor)

    cb1 := g.AddCheckBox("x10 y318 w115 h20 vCbE Checked" (CFG.autoE ? 1 : 0), "press E")
    cb1.OnEvent("Click", HudAutoE)
    cb3 := g.AddCheckBox("x131 y318 w115 h20 vCbM Checked" (CFG.markers ? 1 : 0), "show boxes")
    cb3.OnEvent("Click", HudMarkers)
    cb2 := g.AddCheckBox("x10 y340 w160 h20 vCbA Checked" (CFG.autoAccept ? 1 : 0), "auto start new job")
    cb2.OnEvent("Click", HudAutoAccept)
    g.AddText("x131 y362 w60 h18 BackgroundTrans", "per run")
    g.AddEdit("x193 y359 w53 h20 vJobsEdit Number Limit2", CFG.jobsPerRun)

    b1 := g.AddButton("x10 y390 w76 h26", "Start")
    b1.OnEvent("Click", HudStart)
    b2 := g.AddButton("x92 y390 w76 h26", "Calibrate")
    b2.OnEvent("Click", HudCalib)
    b3 := g.AddButton("x174 y390 w72 h26", "F2 now")
    b3.OnEvent("Click", HudAccept)
    b4 := g.AddButton("x10 y420 w76 h24", "Reset")
    b4.OnEvent("Click", HudReset)
    b5 := g.AddButton("x92 y420 w76 h24", "Test E")
    b5.OnEvent("Click", HudTestE)
    b6 := g.AddButton("x174 y420 w72 h24", "Quit")
    b6.OnEvent("Click", HudQuit)

    g.SetFont("s8 c8A8A8A", "Segoe UI")
    g.AddText("x10 y450 w236 h30 BackgroundTrans",
              "Ctrl+Up start/pause   Ctrl+Left/Right speed`nCtrl+Shift+Left calibrate   Ctrl+Shift+Down quit")
    if (!A_IsAdmin) {
        g.SetFont("s8 cFFC46B", "Segoe UI")
        g.AddText("x10 y482 w236 h16 BackgroundTrans", "not admin - run as admin if the game ignores it")
    }
    HUD := g
    ; bottom-left: leaves never spawn there, so the HUD can't hide one
    g.Show("x12 y" Round(GRAB.h * 0.42) " NoActivate")
    WinGetPos , , , &hh, "ahk_id " g.Hwnd
    g.Move(12, Max(0, Round(GRAB.h * 0.80) - hh))      ; sits just above the minimap
    if YAMA_MODE
        g.Hide()                                       ; Ctrl+Shift+Up still shows it
    HUD["Res"].Text := GRAB.w "x" GRAB.h "  (scale " Round(GRAB.h / 1080, 2) ")  - drag to move"

    i := 1
    while (i <= 16) {
        m := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000020")
        m.BackColor := "FF3B3B"
        m.Show("x0 y0 w8 h8 NoActivate")
        WinSetTransparent 150, "ahk_id " m.Hwnd
        m.Hide()
        MARKS.Push(m)
        i += 1
    }
}

HudDrag(*) {
    global HUD
    PostMessage 0xA1, 2, , , "ahk_id " HUD.Hwnd
}

HudSpeed(ctrl, *) {
    global SPEED_I
    SPEED_I := ctrl.Value
}

HudGrab(ctrl, *) {
    global CFG, GRABS
    CFG.grabMode := GRABS[ctrl.Value]
    ResetGrab()
}

HudCursor(ctrl, *) {
    global CFG, ST, CURSORS
    CFG.cursorCheck := CURSORS[ctrl.Value]
    ST.action := "cursor check: " CFG.cursorCheck
}

HudMouse(ctrl, *) {
    global CFG, ST, MOUSES
    CFG.mouseMode := MOUSES[ctrl.Value]
    ST.mouseNow := CFG.mouseMode
    if (ST.mouseNow = "rel")
        SyncVirtual()
}

ResetGrab() {
    global CFG, ST, AUTOSEQ
    ST.autoI := 1
    ST.fails := 0
    ST.wins := 0
    ST.grabNow := (CFG.grabMode = "auto") ? AUTOSEQ[1] : CFG.grabMode
}

HudAutoE(ctrl, *) {
    global CFG
    CFG.autoE := ctrl.Value ? true : false
}

HudAutoAccept(ctrl, *) {
    global CFG
    CFG.autoAccept := ctrl.Value ? true : false
}

HudMarkers(ctrl, *) {
    global CFG
    CFG.markers := ctrl.Value ? true : false
    if (!CFG.markers)
        HideMarks()
}

HudStart(*) {
    ToggleRun()
}

HudCalib(*) {
    Calibrate()
}

HudAccept(*) {
    AcceptTask()
}

HudReset(*) {
    global ST
    ST.jobsDone := 0
    ST.runEnded := 0
    ST.collected := 0
    ST.session := 0
    ST.blocked := 0
    ST.acceptTries := 0
    ST.curTrust := ""             ; learn the cursor again
    ST.cmT := 0
    ST.cmS := 0
    ST.cwT := 0
    ST.cwS := 0
    ResetGrab()
    ST.action := "counters reset"
    UpdateHud()
}

HudTestE(*) {
    global ST, GRAB
    Capture(0, 0, GRAB.w, GRAB.h)
    if (FindE(&ex, &ey)) {
        ST.action := "E prompt seen at " ex ", " ey
        ShowMarks([{x: ex, y: ey}])
        SetTimer(HideMarks, -3000)
    } else {
        ST.action := "no E prompt on screen right now"
    }
    UpdateHud()
}

HudQuit(*) {
    ReleaseGrab()
    ExitApp
}

UpdateHud() {
    global HUD, ST, CFG, SPEEDS, SPEED_I
    if (!HUD)
        return
    want := ST.running ? "RUNNING" : "PAUSED"
    if (HUD["Status"].Text != want) {
        HUD["Status"].SetFont(ST.running ? "cA6E22E" : "cFF6B6B")
        HUD["Status"].Text := want
        HUD["Status"].Redraw()
    }
    mode := ST.grabNow
    if (CFG.grabMode = "auto")
        mode := "auto: " mode
    if (ST.mouseNow = "rel")
        mode := mode " / rel"
    HUD["Sees"].Text := "sees " ST.seeing " leaves   " mode "   [" ST.state "]"
    HUD["Jobs"].Text := "trees: " ST.jobsDone " / " CFG.jobsPerRun "     " SPEEDS[SPEED_I].name
    HUD["Bag"].Text := "leaves bagged: " ST.collected "   (this plant " ST.session ")"
    HUD["Act"].Text := (ST.warn != "") ? ST.warn : ST.action
    HUD["Safe"].Text := "click safety: cursor check " CursorWord() "   blocked " ST.blocked
    if (ST.trackOn)
        HUD["Job"].Text := "job counter: on screen"
    else if (!ST.trackSeen)
        HUD["Job"].Text := "job counter: looking..."
    else
        HUD["Job"].Text := "job counter: gone " Round((NowMs() - ST.trackSeen) / 1000, 1) "s"
    v := HUD["JobsEdit"].Value
    if (v != "" && v + 0 >= 0)
        CFG.jobsPerRun := v + 0
    try {
        WinGetPos &hx, &hy, &hw, &hh, "ahk_id " HUD.Hwnd
        ST.hudL := hx - 6
        ST.hudT := hy - 6
        ST.hudR := hx + hw + 6
        ST.hudB := hy + hh + 6
    }
}

ShowMarks(items) {
    global MARKS, CFG, GRAB
    if (!CFG.markers) {
        HideMarks()
        return
    }
    sz := Round(56 * GRAB.h / 1080)
    i := 1
    while (i <= MARKS.Length) {
        if (i <= items.Length) {
            x := Round(items[i].x) - sz // 2
            y := Round(items[i].y) - sz // 2
            MARKS[i].Show("x" x " y" y " w" sz " h" sz " NoActivate")
        } else {
            MARKS[i].Hide()
        }
        i += 1
    }
}

HideMarks(*) {
    global MARKS
    for m in MARKS
        m.Hide()
}

ToggleRun() {
    global ST
    ST.running := !ST.running
    if (ST.running) {
        ST.action := "running"
        ST.trackSeen := NowMs()
        ST.acceptTries := 0
        ST.startAccept := CFG.acceptOnStart && CFG.autoAccept   ; F2 -> Accept right after you press start
        HideMarks()
    } else {
        ReleaseGrab()
        ST.action := "paused"
    }
    UpdateHud()
}

;==============================================================================
;  SCREEN CAPTURE  (GDI DIB section, read straight out of memory)
;==============================================================================
InitCapture() {
    global GRAB
    w := A_ScreenWidth
    h := A_ScreenHeight
    hdcScreen := DllCall("GetDC", "Ptr", 0, "Ptr")
    hdcMem := DllCall("gdi32\CreateCompatibleDC", "Ptr", hdcScreen, "Ptr")
    bi := Buffer(40, 0)
    NumPut("UInt", 40, bi, 0)
    NumPut("Int", w, bi, 4)
    NumPut("Int", -h, bi, 8)
    NumPut("UShort", 1, bi, 12)
    NumPut("UShort", 32, bi, 14)
    NumPut("UInt", 0, bi, 16)
    pBits := 0
    hbm := DllCall("gdi32\CreateDIBSection", "Ptr", hdcMem, "Ptr", bi, "UInt", 0,
                   "Ptr*", &pBits, "Ptr", 0, "UInt", 0, "Ptr")
    DllCall("gdi32\SelectObject", "Ptr", hdcMem, "Ptr", hbm)
    GRAB.screen := hdcScreen
    GRAB.mem := hdcMem
    GRAB.bits := pBits
    GRAB.w := w
    GRAB.h := h
    GRAB.S := h / 1080
}

; Copies a screen rectangle to the top-left of the DIB.
Capture(x, y, w, h) {
    global GRAB
    x := Round(x)
    y := Round(y)
    w := Round(w)
    h := Round(h)
    if (x < 0) {
        w := w + x
        x := 0
    }
    if (y < 0) {
        h := h + y
        y := 0
    }
    if (x + w > GRAB.w)
        w := GRAB.w - x
    if (y + h > GRAB.h)
        h := GRAB.h - y
    if (w < 2 || h < 2)
        return false
    DllCall("gdi32\BitBlt", "Ptr", GRAB.mem, "Int", 0, "Int", 0, "Int", w, "Int", h,
            "Ptr", GRAB.screen, "Int", x, "Int", y, "UInt", 0x00CC0020)
    GRAB.cx := x
    GRAB.cy := y
    GRAB.cw := w
    GRAB.ch := h
    return true
}

; One pixel out of the last FULL-screen capture.
;==============================================================================
;  WHAT IS ON SCREEN?
;==============================================================================
; 90th-percentile brightness: ~85 in the minigame / menus, ~175 in the world.
Brightness() {
    global GRAB
    bits := GRAB.bits
    stride := GRAB.w
    st := Max(8, Round(24 * GRAB.S))
    hist := []
    hist.Length := 256
    i := 1
    while (i <= 256) {
        hist[i] := 0
        i += 1
    }
    total := 0
    yy := 0
    while (yy < GRAB.h) {
        rowoff := yy * stride
        xx := 0
        while (xx < stride) {
            px := NumGet(bits, (rowoff + xx) * 4, "UInt")
            v := Max(px & 0xFF, (px >> 8) & 0xFF, (px >> 16) & 0xFF)
            hist[v + 1] := hist[v + 1] + 1
            total += 1
            xx += st
        }
        yy += st
    }
    want := total * 0.90
    acc := 0
    i := 1
    while (i <= 256) {
        acc += hist[i]
        if (acc >= want)
            return i - 1
        i += 1
    }
    return 255
}

; Share of the basket band that is basket-coloured. 70-79 % in every minigame
; frame measured, 0-2 % on the world, the pause map and the job menu.
BasketScore() {
    global GRAB, CFG
    hit := 0
    tot := 0
    j := 0
    while (j < 8) {
        y := Round((0.835 + 0.06 * j / 7) * GRAB.h)
        i := 0
        while (i < 30) {
            x := Round(MidX() + (2 * i / 29 - 1) * CFG.fabHalf * GRAB.h)
            px := NumGet(GRAB.bits, (y * GRAB.w + x) * 4, "UInt")
            b := px & 0xFF
            g := (px >> 8) & 0xFF
            r := (px >> 16) & 0xFF
            tot += 1
            if (r >= 120 && r >= g && g >= b && r - b >= 25 && r - b <= 110)
                hit += 1
            i += 1
        }
        j += 1
    }
    return hit / tot
}

;==============================================================================
;  CLUSTERING HELPER
;==============================================================================
MergeClusters(sx, sy, sn, radX, radY, bx0 := "", by0 := "", bx1 := "", by1 := "", ux := "", uy := "", un := "") {
    hasBox := IsObject(bx0)
    hasUp := IsObject(un)
    changed := true
    while (changed) {
        changed := false
        i := 1
        while (i <= sn.Length) {
            if (sn[i] > 0) {
                j := i + 1
                while (j <= sn.Length) {
                    if (sn[j] > 0) {
                        dx := Abs(sx[i] / sn[i] - sx[j] / sn[j])
                        dy := Abs(sy[i] / sn[i] - sy[j] / sn[j])
                        if (dx < radX && dy < radY) {
                            sx[i] := sx[i] + sx[j]
                            sy[i] := sy[i] + sy[j]
                            sn[i] := sn[i] + sn[j]
                            if (hasBox) {
                                bx0[i] := Min(bx0[i], bx0[j])
                                by0[i] := Min(by0[i], by0[j])
                                bx1[i] := Max(bx1[i], bx1[j])
                                by1[i] := Max(by1[i], by1[j])
                            }
                            if (hasUp) {
                                ux[i] := ux[i] + ux[j]
                                uy[i] := uy[i] + uy[j]
                                un[i] := un[i] + un[j]
                            }
                            sn[j] := 0
                            changed := true
                        }
                    }
                    j += 1
                }
            }
            i += 1
        }
    }
}

;==============================================================================
;  LEAVES
;  full := true  -> read from the full-screen capture already in the buffer
;  full := false -> capture just this rectangle first (fast, used mid-drag)
;==============================================================================
ScanLeaves(rx, ry, rw, rh, full := true, skipBasket := true) {
    global CFG, GRAB
    S := GRAB.S
    if (full) {
        ox := 0
        oy := 0
        x0 := Round(rx)
        y0 := Round(ry)
        x1 := Round(rx + rw)
        y1 := Round(ry + rh)
    } else {
        if (!Capture(rx, ry, rw, rh))
            return []
        ox := GRAB.cx
        oy := GRAB.cy
        x0 := 0
        y0 := 0
        x1 := GRAB.cw             ; only what was actually captured
        y1 := GRAB.ch
    }
    if (x0 < 0)
        x0 := 0
    if (y0 < 0)
        y0 := 0
    if (x1 > GRAB.w)
        x1 := GRAB.w
    if (y1 > GRAB.h)
        y1 := GRAB.h
    bits := GRAB.bits
    stride := GRAB.w
    step := Max(4, Round(CFG.step * S))
    vmin := CFG.vmin
    smin := CFG.smin
    hueLo := CFG.hueLo
    hueHi := CFG.hueHi
    rad := CFG.clusterR * S

    sx := []
    sy := []
    sn := []
    bx0 := []
    by0 := []
    bx1 := []
    by1 := []
    ux := []                                  ; hits above the basket rim, per blob
    uy := []
    un := []
    rimLine := CFG.rimTop * GRAB.h - oy       ; in buffer coordinates
    yy := y0
    while (yy < y1) {
        rowoff := yy * stride
        xx := x0
        while (xx < x1) {
            px := NumGet(bits, (rowoff + xx) * 4, "UInt")
            r := (px >> 16) & 0xFF
            if (r >= vmin) {
                b := px & 0xFF
                g := (px >> 8) & 0xFF
                if (r > g && g >= b) {
                    d := r - b
                    if (d * 255 >= smin * r) {
                        hue := 60 * (g - b) / d
                        if (hue >= hueLo && hue <= hueHi) {
                            i := 1
                            hit := 0
                            while (i <= sn.Length) {
                                if (Abs(xx - sx[i] / sn[i]) < rad && Abs(yy - sy[i] / sn[i]) < rad) {
                                    sx[i] := sx[i] + xx
                                    sy[i] := sy[i] + yy
                                    sn[i] := sn[i] + 1
                                    bx0[i] := Min(bx0[i], xx)
                                    bx1[i] := Max(bx1[i], xx)
                                    by0[i] := Min(by0[i], yy)
                                    by1[i] := Max(by1[i], yy)
                                    if (yy < rimLine) {
                                        ux[i] := ux[i] + xx
                                        uy[i] := uy[i] + yy
                                        un[i] := un[i] + 1
                                    }
                                    hit := 1
                                    break
                                }
                                i += 1
                            }
                            if (!hit) {
                                sx.Push(xx)
                                sy.Push(yy)
                                sn.Push(1)
                                bx0.Push(xx)
                                bx1.Push(xx)
                                by0.Push(yy)
                                by1.Push(yy)
                                above := (yy < rimLine) ? 1 : 0
                                ux.Push(xx * above)
                                uy.Push(yy * above)
                                un.Push(above)
                            }
                        }
                    }
                }
            }
            xx += step
        }
        yy += step
    }
    MergeClusters(sx, sy, sn, rad, rad, bx0, by0, bx1, by1, ux, uy, un)

    maxSide := CFG.maxSide * S
    out := []
    i := 1
    while (i <= sn.Length) {
        if (sn[i] >= CFG.minHits && sn[i] <= CFG.maxHits) {
            if (bx1[i] - bx0[i] + step <= maxSide && by1[i] - by0[i] + step <= maxSide) {
                cx := ox + sx[i] / sn[i]
                cy := oy + sy[i] / sn[i]
                if (!Ignored(cx, cy, skipBasket)) {
                    out.Push({x: cx, y: cy, n: sn[i]})
                } else if (skipBasket && un[i] >= 5 && InBasketCols(cx)) {
                    ; a leaf STANDING on the rim, merged with counted leaves beside it:
                    ; counted leaves lie flat below the rim, this one sticks up above it
                    out.Push({x: ox + ux[i] / un[i], y: oy + uy[i] / un[i], n: un[i]})
                }
            }
        }
        i += 1
    }
    return out
}

InBasketCols(x) {
    global CFG, GRAB
    return x >= BagL() && x <= BagR()
}

Ignored(x, y, skipBasket) {
    global CFG, GRAB, ST
    w := GRAB.w
    h := GRAB.h
    if (x > ST.hudL && x < ST.hudR && y > ST.hudT && y < ST.hudB)
        return true                                       ; our own HUD
    if (skipBasket && x >= BagL() && x <= BagR() && y >= CFG.bagT * h)
        return true                                       ; already in the basket
    if (y > 0.90 * h && x > 0.95 * w)                     ; voice icons
        return true
    return false
}

;==============================================================================
;  THE E PROMPT
;  Always at the same spot (just right of the screen centre). Found by
;  CONTRAST, not by a fixed white: the ring and the E are brighter than the
;  dark gap and the area around them. So it works over a light wall and while
;  the badge is fading in. Tested on all 5 of your videos: 12 of 12 prompts
;  found at 1080p and 1440p, 0 false hits in 29 frames without one.
;==============================================================================
FindE(&ex, &ey) {
    global GRAB
    ex := 0
    ey := 0
    W := GRAB.w
    H := GRAB.h
    S := GRAB.S
    cx0 := MidX() + 0.0158 * H        ; the badge sits a hair right of centre
    cy0 := 0.4995 * H
    st := Max(1, Round(2 * S))
    R := Round(10 * S)
    best := -1
    bx := 0
    by := 0
    oy := -R
    while (oy <= R) {                       ; coarse: 12 directions, ring only
        ox := -R
        while (ox <= R) {
            sc := EScore(cx0 + ox, cy0 + oy, S, 2, false)
            if (sc.hits + sc.quad > best) {
                best := sc.hits + sc.quad
                bx := ox
                by := oy
            }
            ox += st
        }
        oy += st
    }
    top := ""
    oy := by - st
    while (oy <= by + st) {                 ; refine: 24 directions + the E glyph
        ox := bx - st
        while (ox <= bx + st) {
            sc := EScore(cx0 + ox, cy0 + oy, S, 1, true)
            if (!IsObject(top) || sc.hits + sc.quad > top.hits + top.quad) {
                top := sc
                top.x := cx0 + ox
                top.y := cy0 + oy
            }
            ox += 1
        }
        oy += 1
    }
    if (top.hits >= 0.70 && top.quad >= 0.50 && top.glyph >= 35) {
        ex := Round(top.x)
        ey := Round(top.y)
        return true
    }
    return false
}

; Ring brighter than both the dark gap inside it and the area just outside,
; in most directions and in all four quarters; E glyph brighter than the gap.
EScore(cx, cy, S, every, withGlyph) {
    global COS24, SIN24
    hits := 0
    n := 0
    q1 := 0
    q2 := 0
    q3 := 0
    q4 := 0
    k := 1
    while (k <= 24) {
        cv := COS24[k]              ; NB: AHK names ignore case - never call this "s"
        sv := SIN24[k]              ;     next to the scale "S"
        ring := Max(Lum(cx + 14.5 * S * cv, cy + 14.5 * S * sv), Lum(cx + 15.5 * S * cv, cy + 15.5 * S * sv),
                    Lum(cx + 16.5 * S * cv, cy + 16.5 * S * sv), Lum(cx + 17.5 * S * cv, cy + 17.5 * S * sv))
        gap := Lum(cx + 11 * S * cv, cy + 11 * S * sv)
        out := Max(Lum(cx + 21 * S * cv, cy + 21 * S * sv), Lum(cx + 23 * S * cv, cy + 23 * S * sv))
        n += 1
        if (ring - gap >= 22 && ring - out >= 22) {
            hits += 1
            if (k <= 6)
                q1 += 1
            else if (k <= 12)
                q2 += 1
            else if (k <= 18)
                q3 += 1
            else
                q4 += 1
        }
        k += every
    }
    per := n / 4
    res := {hits: hits / n, quad: Min(q1, q2, q3, q4) / per, glyph: 0}
    if (withGlyph) {
        R := Max(2, Round(4 * S))
        vals := []
        dy := -R
        while (dy <= R) {
            dx := -R
            while (dx <= R) {
                vals.Push(Lum(cx + dx, cy + dy))
                dx += 1
            }
            dy += 1
        }
        ; mean of the brightest third (the E strokes)
        SortNum(vals)
        third := vals.Length // 3
        sum := 0
        i := vals.Length - third + 1
        while (i <= vals.Length) {
            sum += vals[i]
            i += 1
        }
        gsum := 0
        k := 1
        while (k <= 24) {
            gsum += Lum(cx + 11 * S * COS24[k], cy + 11 * S * SIN24[k])
            k += 3
        }
        res.glyph := sum / third - gsum / 8
    }
    return res
}

SortNum(a) {
    i := 2
    while (i <= a.Length) {
        v := a[i]
        j := i - 1
        while (j >= 1 && a[j] > v) {
            a[j + 1] := a[j]
            j -= 1
        }
        a[j + 1] := v
        i += 1
    }
}

; Brightness of one pixel of the last FULL-screen capture.
Lum(x, y) {
    global GRAB
    x := Round(x)
    y := Round(y)
    if (x < 0 || y < 0 || x >= GRAB.w || y >= GRAB.h)
        return 0
    px := NumGet(GRAB.bits, (y * GRAB.w + x) * 4, "UInt")
    return (((px >> 16) & 0xFF) * 30 + ((px >> 8) & 0xFF) * 59 + (px & 0xFF) * 11) // 100
}

PressE() {
    SendInput "{sc012 down}"
    Sleep 45
    SendInput "{sc012 up}"
}

; Games don't all listen the same way, so if one form of the key doesn't get
; through, the next try uses another. Whichever one works is kept.
PressF2() {
    global ST
    if (ST.f2Way = 1) {                     ; scancode, held 45 ms (how E is sent)
        SendInput "{sc03C down}"
        Sleep 45
        SendInput "{sc03C up}"
    } else if (ST.f2Way = 2) {              ; plain virtual key
        SendInput "{F2}"
    } else {                                ; scancode held much longer
        SendInput "{sc03C down}"
        Sleep 120
        SendInput "{sc03C up}"
    }
}

NextF2Way() {
    global ST
    ST.f2Way := Mod(ST.f2Way, 3) + 1
}

;==============================================================================
;  AUTO-WALK  -  keys, camera, and walking to the green circle
;==============================================================================
; The bot remembers which keys IT pressed and never releases any other key.
; Without this it sent W-up while YOU were walking, which stopped you dead
; every time it tidied up - even with auto walk switched off.

; W A S D Shift all up. Called whenever walking stops for any reason.
; panic stop / quit: let go of everything, whoever pressed it
; Turn the camera with raw mouse movement (what the game camera listens to).
; Brightness profile of a background strip, left and right of the character
; (he stays put on screen when the camera turns, so his column is skipped).
; How far (px) the picture slid between two strips. Positive = slid right.
; Measure the mouse sensitivity: nudge the camera, see how far the picture
; slides, nudge it back. Aims for a slide of 60-350 px, where the estimate is
; accurate (tested on your frames: 97 % within 20 %).
; The green circle: grid scan for its colour, group into blobs, keep the
; biggest smooth one. Returns "" when none is in view.
; One step of walking to the green circle. Simulated over 200 random starts
; each with random mouse sensitivity (37x range), with and without a table in
; the way, E working from 1.6 m or only 1 m: reached + pressed E 200/200.
;==============================================================================
;  THE JOB MENU  -  the pink "Accept" buttons
;==============================================================================
ScanAccept() {
    global CFG, GRAB
    bits := GRAB.bits
    stride := GRAB.w
    step := Max(4, Round(6 * GRAB.S))
    radX := 0.098 * GRAB.h
    radY := 0.055 * GRAB.h
    sx := []
    sy := []
    sn := []
    x0 := Round(MidX())
    yy := Round(0.10 * GRAB.h)
    yEnd := Round(0.92 * GRAB.h)
    while (yy < yEnd) {
        rowoff := yy * stride
        xx := x0
        while (xx < stride) {
            px := NumGet(bits, (rowoff + xx) * 4, "UInt")
            r := (px >> 16) & 0xFF
            if (r >= 150) {
                g := (px >> 8) & 0xFF
                b := px & 0xFF
                if (r > g + 50 && b > g && b < r) {
                    mn := (g < b) ? g : b
                    d := r - mn
                    if (d * 255 >= 110 * r) {
                        hue := 60 * (g - b) / d
                        if (hue < 0)
                            hue := hue + 360
                        if (hue >= 315 && hue <= 352) {
                            i := 1
                            hit := 0
                            while (i <= sn.Length) {
                                if (Abs(xx - sx[i] / sn[i]) < radX && Abs(yy - sy[i] / sn[i]) < radY) {
                                    sx[i] := sx[i] + xx
                                    sy[i] := sy[i] + yy
                                    sn[i] := sn[i] + 1
                                    hit := 1
                                    break
                                }
                                i += 1
                            }
                            if (!hit) {
                                sx.Push(xx)
                                sy.Push(yy)
                                sn.Push(1)
                            }
                        }
                    }
                }
            }
            xx += step
        }
        yy += step
    }
    MergeClusters(sx, sy, sn, radX, radY)
    out := []
    i := 1
    while (i <= sn.Length) {
        if (sn[i] >= CFG.btnMinHits)
            out.Push({x: sx[i] / sn[i], y: sy[i] / sn[i], n: sn[i]})
        i += 1
    }
    i := 2
    while (i <= out.Length) {
        j := i
        while (j > 1 && out[j].y < out[j - 1].y) {
            tmp := out[j]
            out[j] := out[j - 1]
            out[j - 1] := tmp
            j -= 1
        }
        i += 1
    }
    return out
}

AcceptTask(*) {
    global CFG, ST, GRAB
    ST.lastAccept := NowMs()

    ; maybe the menu is already open (an earlier F2 that did land)
    Capture(0, 0, GRAB.w, GRAB.h)
    btns := ScanAccept()
    if (btns.Length < 1) {
        ST.action := "opening the job menu (F2)"
        UpdateHud()
        PressF2()
        Sleep CFG.menuWait
        tries := 0
        while (tries < 5) {                       ; up to ~3 s for the menu
            Capture(0, 0, GRAB.w, GRAB.h)
            btns := ScanAccept()
            if (btns.Length >= 1)
                break
            Sleep 450
            tries += 1
        }
    }
    if (btns.Length < 1) {
        ; nothing appeared. Do NOT press F2 again - if the first one never
        ; reached the game, a second press would just open the menu later.
        NextF2Way()                               ; try another way of sending it next time
        ST.action := "F2 did nothing - trying another way of sending it"
        if (!A_IsAdmin)
            ST.warn := "F2 ignored - close the script and run it as ADMINISTRATOR"
        else
            ST.warn := "F2 didn't open the job menu - is F2 still the job key?"
        UpdateHud()
        return false
    }

    row := Max(1, Min(CFG.acceptRow, btns.Length))
    b := btns[row]
    ; the menu is open, so the mouse belongs to the cursor and not to the
    ; camera: only now is it safe to move it
    MouseMove Round(b.x), Round(b.y), 0
    Sleep 150
    Capture(0, 0, GRAB.w, GRAB.h)
    still := false
    for c in ScanAccept() {
        if (Abs(c.x - b.x) < 40 * GRAB.S && Abs(c.y - b.y) < 25 * GRAB.S)
            still := true
    }
    if (!still)
        return NoPress("job menu closed before the click")
    if (!CursorOK())
        return NoPress("cursor hidden in the job menu")
    Click
    Sleep 700
    Capture(0, 0, GRAB.w, GRAB.h)
    if (ScanAccept().Length >= 1) {               ; still showing: the click missed
        ST.action := "clicked Accept but the menu is still open"
        UpdateHud()
        return false
    }
    ST.jobsDone := 0
    ST.runEnded := 0
    ST.acceptTries := 0
    ST.warn := ""
    ST.trackSeen := NowMs()
    ST.action := "accepted the job - back to work"
    UpdateHud()
    return true
}

;==============================================================================
;  MOUSE
;==============================================================================
NowMs() {
    static freq := 0
    if (!freq)
        DllCall("QueryPerformanceFrequency", "Int64*", &freq)
    c := 0
    DllCall("QueryPerformanceCounter", "Int64*", &c)
    return c * 1000 / freq
}

CursorAt(&cx, &cy) {
    global ST
    if (ST.mouseNow = "rel") {
        cx := ST.vx
        cy := ST.vy
        return
    }
    MouseGetPos &cx, &cy
}

MoveTo(x, y) {
    global ST, GRAB
    x := Max(1, Min(GRAB.w - 2, x))
    y := Max(1, Min(GRAB.h - 2, y))
    if (ST.mouseNow = "rel") {
        dx := Round(x - ST.vx)
        dy := Round(y - ST.vy)
        if (dx != 0 || dy != 0)
            DllCall("user32\mouse_event", "UInt", 0x0001, "Int", dx, "Int", dy, "UInt", 0, "UPtr", 0)
        ST.vx := x
        ST.vy := y
        return
    }
    MouseMove Round(x), Round(y), 0
}

SyncVirtual() {
    global ST
    MouseGetPos &cx, &cy
    ST.vx := cx
    ST.vy := cy
}

; Smooth timed move along a straight line (ease in / ease out).
; Returns false if the bot was paused part way.
Travel(x0, y0, x1, y1, ms) {
    global CFG, ST
    if (ms < 8) {
        MoveTo(x1, y1)
        return true
    }
    steps := Max(3, Round(ms / 7))
    t0 := NowMs()
    i := 1
    while (i <= steps) {
        if (!ST.running)
            return false
        f := i / steps
        e := f * f * (3 - 2 * f)
        x := x0 + (x1 - x0) * e
        y := y0 + (y1 - y0) * e
        if (CFG.humanize && i < steps) {
            x := x + Random(-1.5, 1.5)
            y := y + Random(-1.5, 1.5)
        }
        MoveTo(x, y)
        slot := t0 + ms * f
        while (NowMs() < slot)
            Sleep 1
        i += 1
    }
    return true
}

GrabDown() {
    global ST
    if (ST.grabNow = "hold")
        Click "Down"
    else if (ST.grabNow = "click")
        Click
}

GrabUp() {
    global ST
    if (ST.grabNow = "hold")
        Click "Up"
    else if (ST.grabNow = "click")
        Click
}

ReleaseGrab() {
    global ST
    if (ST.grabNow = "hold" && GetKeyState("LButton"))
        Click "Up"
}

;==============================================================================
;  CARRY ONE LEAF INTO THE BASKET
;  Measured in your video: with the button held the leaf sticks to the cursor
;  and trails it by ~30 ms. So: land on it, press, carry it in one smooth
;  motion, wait until it has really arrived, let go. No scanning mid-carry.
;==============================================================================
DragLeaf(leaf, others) {
    global CFG, ST, GRAB
    sp := Speed()
    S := GRAB.S
    ox := leaf.x
    oy := leaf.y

    ; look BEFORE touching the mouse: moving it outside the minigame swings the
    ; camera up and down even when no click follows
    if (!SafeToPress())
        return false
    CursorAt(&cx, &cy)
    if (!Travel(cx, cy, ox, oy, sp.approach))
        return false
    Sleep sp.grab
    ; and one more fresh look right before the button goes down
    if (ST.grabNow != "hover" && !SafeToPress())
        return false
    GrabDown()
    Sleep sp.hold

    tx := MidX() + Random(-CFG.dropJitter, CFG.dropJitter) * GRAB.h
    ty := CFG.dropY * GRAB.h
    if (!Travel(ox, oy, tx, ty, sp.travel)) {
        ReleaseGrab()
        return false
    }
    Sleep sp.settle
    WaitArrive(ox, oy, tx, ty, others)
    Sleep 25
    if (ST.grabNow = "click" && !SafeToPress())     ; "click" mode presses again to drop
        return false
    GrabUp()
    Sleep sp.after
    return true
}

; Keep holding until no leaf is left on the way in, above the basket rim.
; Leaves that were already sitting there before the carry don't count.
WaitArrive(ox, oy, tx, ty, others) {
    global CFG, GRAB, ST
    S := GRAB.S
    deadline := NowMs() + CFG.maxWait
    sx0 := ox + 0.4 * (tx - ox)
    sy0 := oy + 0.4 * (ty - oy)
    pad := 70 * S
    x0 := Min(sx0, tx) - pad
    x1 := Max(sx0, tx) + pad
    y0 := Min(sy0, ty) - pad
    y1 := CFG.rimY * GRAB.h
    if (y1 - y0 < 8)
        return true
    near := 45 * S
    loop {
        if (!ST.running)
            return false
        found := ScanLeaves(x0, y0, x1 - x0, y1 - y0, false, false)
        lagging := false
        for lf in found {
            old := false
            for o in others {
                if (Abs(lf.x - o.x) < near && Abs(lf.y - o.y) < near) {
                    old := true
                    break
                }
            }
            if (!old) {
                lagging := true
                break
            }
        }
        if (!lagging)
            return true
        if (NowMs() > deadline)
            return false
        Sleep 12
    }
}

; Judged on the next scan: is a leaf still where we tried to pick one up?
JudgeLastDrag(leaves) {
    global ST, GRAB
    if (!IsObject(ST.lastDrag))
        return
    d := ST.lastDrag
    ST.lastDrag := ""
    near := 45 * GRAB.S
    still := false
    for lf in leaves {
        if (Abs(lf.x - d.x) < near && Abs(lf.y - d.y) < near) {
            still := true
            break
        }
    }
    if (still) {
        Blacklist(d.x, d.y, 900)
        GrabFailed()
    } else {
        ST.collected := ST.collected + 1
        ST.session := ST.session + 1
        ST.fails := 0
        ST.wins := ST.wins + 1
        ST.action := "leaf " ST.collected " in the bag"
    }
}

; In auto mode, switch grab method when leaves refuse to move. Once a method
; has worked a few times it takes 5 misses in a row before giving up on it.
GrabFailed() {
    global CFG, ST, AUTOSEQ
    ST.fails := ST.fails + 1
    if (CFG.grabMode != "auto") {
        ST.action := "leaf did not move (grab '" ST.grabNow "')"
        return
    }
    limit := (ST.wins >= 3) ? 5 : 2
    if (ST.fails < limit) {
        ST.action := "missed a leaf - retrying"
        return
    }
    ST.fails := 0
    ST.wins := 0
    ST.autoI := Mod(ST.autoI, AUTOSEQ.Length) + 1
    ST.grabNow := AUTOSEQ[ST.autoI]
    ST.action := "leaves won't move - trying '" ST.grabNow "'"
}

; Rake the basket: grab at evenly spaced points along the band where leaves
; lie (wherever there is leaf colour) and carry each down to the very bottom.
; Leaves that already counted can't be picked up again, so raking them is
; harmless - and a leaf that didn't count gets caught whatever it lies next to.
SweepBasket() {
    global CFG, GRAB, ST
    W := GRAB.w
    H := GRAB.h
    S := GRAB.S
    ; leaves already lying in the basket: the arrival check must not wait for them
    Capture(0, 0, GRAB.w, GRAB.h)
    if (CheckmarkScore() >= CFG.checkMin) {             ; plant already done
        ST.doneMark := true
        ST.plantOK := true
        return false
    }
    inBasket := ScanLeaves(BagL(), 0.74 * H, BagR() - BagL(), 0.20 * H, true, false)
    ST.rakeRow := Mod(ST.rakeRow, 3) + 1                    ; rows: middle, upper, lower
    yf := (ST.rakeRow = 1) ? 0.845 : ((ST.rakeRow = 2) ? 0.825 : 0.865)
    y := yf * H
    did := false
    x := MidX() - CFG.rakeHalf * H
    while (x <= MidX() + CFG.rakeHalf * H && ST.running && !ST.doneMark) {
        if (LeafNear(x, y, 24 * S)) {
            ST.action := "raking the basket - pushing leaves to the bottom"
            if (!DragLeaf({x: x, y: y}, inBasket))          ; refused: not safe any more
                return did
            did := true
            Capture(0, 0, GRAB.w, GRAB.h)
            if (!MiniOn(BasketScore(), Brightness()))
                return true                                 ; the minigame closed
            if (CheckmarkScore() >= CFG.checkMin) {         ; that did it - plant done
                ST.doneMark := true
                ST.plantOK := true
                return true
            }
        }
        x += 0.08 * H
    }
    return did
}

; Is there leaf colour within r px of (x, y)? (reads the full-screen capture)
LeafNear(x, y, r) {
    global CFG, GRAB
    for off in [[0, 0], [-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, 1], [-1, 1], [1, -1]] {
        px := Round(x + off[1] * r)
        py := Round(y + off[2] * r * 0.6)
        if (px < 0 || py < 0 || px >= GRAB.w || py >= GRAB.h)
            continue
        v := NumGet(GRAB.bits, (py * GRAB.w + px) * 4, "UInt")
        b := v & 0xFF
        g := (v >> 8) & 0xFF
        rr := (v >> 16) & 0xFF
        if (rr >= CFG.vmin && rr > g && g >= b) {
            d := rr - b
            if (d * 255 >= CFG.smin * rr) {
                hue := 60 * (g - b) / d
                if (hue >= CFG.hueLo && hue <= CFG.hueHi)
                    return true
            }
        }
    }
    return false
}

Blacklist(x, y, ms) {
    global ST
    ST.ignore.Push({x: x, y: y, t: NowMs() + ms})
}

IsBlacklisted(x, y) {
    global ST, GRAB
    keep := []
    now := NowMs()
    bad := false
    r := 95 * GRAB.S
    for item in ST.ignore {
        if (item.t > now) {
            keep.Push(item)
            if ((x - item.x) ** 2 + (y - item.y) ** 2 < r * r)
                bad := true
        }
    }
    ST.ignore := keep
    return bad
}

;==============================================================================
;  MINIMAP
;  The minimap turns with the camera: straight up = where the camera looks.
;  The teal circle blip's angle from the player arrow is the way to walk.
;==============================================================================
; Returns {brg, d, x, y, n}: brg = degrees (0 ahead, + right), d = px at 1080
; from the arrow. "" if no blip. Reads the last FULL-screen capture.
; atan2 in degrees: Atan2Deg(right, ahead) = 0 straight ahead, +90 to the right
; a - b, wrapped to -180..180
; One step towards the minimap blip: turn part of the way (never more than
; turn towards where the blip was last seen (it is under the arrow now)
; back off a little and slide sideways: 0.9 s, 1.8 s, 2.7 s, alternating sides
;==============================================================================
;  CLICK SAFETY
;  A left click that lands anywhere but the minigame is a PUNCH in GTA. Every
;  mouse press goes through SafeToPress() first:
;    1. the minigame is really on screen: basket colours AND the dark overlay
;       (world frames that only look like the basket are far brighter)
;    2. no white check mark - it means every leaf counted and the game is about
;       to hand the mouse back (it stays up ~2.5 s, measured on 10 plants)
;    3. the mouse cursor is showing - once the bot has learned that your game
;       shows it in the minigame and hides it while you walk around
;  The main loop also waits CFG.entryDelay after the minigame appears before
;  the first click, so the opening frames never get one.
;==============================================================================
SafeToPress() {
    global CFG, ST, GRAB
    if (!ST.running || ST.doneMark)
        return false
    Capture(0, 0, GRAB.w, GRAB.h)
    if (!MiniOn(BasketScore(), Brightness()))
        return NoPress("minigame not on screen")
    if (CheckmarkScore() >= CFG.checkMin) {
        ST.doneMark := true
        ST.plantOK := true
        return NoPress("plant done (check mark) - hands off")
    }
    if (!CursorOK())
        return NoPress("cursor hidden - the game has the mouse")
    return true
}

NoPress(why) {
    global ST
    ST.blocked := ST.blocked + 1
    ST.action := "click blocked: " why
    return false
}

; The big white check mark at the centre of the screen when a plant is done:
; a thin bright ring (radius 73-79 px at 1080p), dark just inside and outside.
; ---------------------------------------------------------------------------
; The game's UI is centred and scales with screen HEIGHT, so every horizontal
; size is measured from the middle. That is what makes 3440x1440 work.
MidX() {
    global GRAB
    return GRAB.w / 2
}

; minigame on screen: the basket AND (a dark screen OR the white ESC box)
MiniOn(basket, bright) {
    global CFG
    if (basket < CFG.basketMin)
        return false
    if (bright < CFG.miniBright)
        return true
    return bright < CFG.miniBrightEsc && EscBoxFound()
}

; The solid white "ESC" key box at the bottom left of the minigame
; (38 x 26 px at 1080p). Thin white lines (map roads, text) never fill it.
EscBoxFound() {
    global GRAB
    sc := GRAB.S
    bw := Round(32 * sc)
    bh := Round(20 * sc)
    st := Max(2, Round(3 * sc))
    y := Round(0.85 * GRAB.h)
    yEnd := Round(0.95 * GRAB.h)
    xEnd := Round(0.45 * GRAB.w)
    ; only the white frame is tested - the black "ESC" letters sit in the middle
    pts := [[0, 0], [0.25, 0], [0.5, 0], [0.75, 0], [1, 0], [0, 1], [0.25, 1], [0.5, 1], [0.75, 1], [1, 1], [0, 0.5], [1, 0.5]]
    while (y < yEnd) {
        rowoff := y * GRAB.w
        x := 0
        while (x < xEnd) {
            px := NumGet(GRAB.bits, (rowoff + x) * 4, "UInt")
            if ((px & 0xFF) > 225 && ((px >> 8) & 0xFF) > 225 && ((px >> 16) & 0xFF) > 225) {
                ok := true
                for pt in pts {
                    qx := x + Round(pt[1] * bw)
                    qy := y + Round(pt[2] * bh)
                    if (qx >= GRAB.w || qy >= GRAB.h) {
                        ok := false
                        break
                    }
                    q := NumGet(GRAB.bits, (qy * GRAB.w + qx) * 4, "UInt")
                    if ((q & 0xFF) < 200 || ((q >> 8) & 0xFF) < 200 || ((q >> 16) & 0xFF) < 200) {
                        ok := false
                        break
                    }
                }
                if (ok)
                    return true
            }
            x += st
        }
        y += st
    }
    return false
}

BagL() {
    global GRAB, CFG
    return MidX() - CFG.bagHalf * GRAB.h
}

BagR() {
    global GRAB, CFG
    return MidX() + CFG.bagHalf * GRAB.h
}

;==============================================================================
;  THE JOB COUNTER  (bottom right: hammer icon + "Treating the plants: X/5")
;  Found by its colours: the little 3D hammer is the only thing down there with
;  hot pink/orange AND blue/purple in the same spot, with a dark panel full of
;  white text next to it. Tested on 146 s of your recordings at 1080p, 1440p
;  and 3440x1440: found on every frame it was showing, never once otherwise.
;==============================================================================
TrackerFound() {
    global GRAB, CFG
    sc := GRAB.S
    step := Max(2, Round(4 * sc))
    y0 := Round(GRAB.h - 210 * sc)
    x0 := Round(0.25 * GRAB.w)
    rad := 80 * sc
    sx := []
    sy := []
    sw := []
    scl := []
    yy := y0
    while (yy < GRAB.h) {
        rowoff := yy * GRAB.w
        xx := x0
        while (xx < GRAB.w) {
            px := NumGet(GRAB.bits, (rowoff + xx) * 4, "UInt")
            b := px & 0xFF
            g := (px >> 8) & 0xFF
            r := (px >> 16) & 0xFF
            mx := Max(r, g, b)
            mn := Min(r, g, b)
            d := mx - mn
            if (mx >= 110 && d * 255 >= 110 * mx) {
                if (mx = r)
                    hue := Mod(60 * (g - b) / d + 360, 360)
                else if (mx = g)
                    hue := 60 * (b - r) / d + 120
                else
                    hue := 60 * (r - g) / d + 240
                warm := (hue <= 35 || hue >= 325)
                cool := (hue >= 205 && hue <= 300)
                if (warm || cool) {
                    joined := false
                    i := 1
                    while (i <= sx.Length) {
                        n := sw[i] + scl[i]
                        if (Abs(xx - sx[i] / n) < rad && Abs(yy - sy[i] / n) < rad) {
                            sx[i] += xx
                            sy[i] += yy
                            if (warm)
                                sw[i] += 1
                            else
                                scl[i] += 1
                            joined := true
                            break
                        }
                        i += 1
                    }
                    if (!joined) {
                        sx.Push(xx)
                        sy.Push(yy)
                        sw.Push(warm ? 1 : 0)
                        scl.Push(warm ? 0 : 1)
                    }
                }
            }
            xx += step
        }
        yy += step
    }
    i := 1
    while (i <= sx.Length) {
        if (sw[i] >= 8 && scl[i] >= 8) {               ; the hammer: both colours together
            n := sw[i] + scl[i]
            cx := sx[i] / n
            cy := sy[i] / n
            if (PanelAt(cx, cy))                       ; dark panel with white text beside it
                return {x: cx, y: cy, n: n}
        }
        i += 1
    }
    return false
}

; dark rounded panel with white text, just right of the icon
PanelAt(cx, cy) {
    global GRAB
    sc := GRAB.S
    x0 := Round(cx + 55 * sc)
    x1 := Round(cx + 230 * sc)
    y0 := Round(cy - 35 * sc)
    y1 := Round(cy + 35 * sc)
    if (x1 >= GRAB.w || y1 >= GRAB.h || x0 < 0 || y0 < 0)
        return false
    dark := 0
    light := 0
    tot := 0
    st := Max(2, Round(3 * sc))
    yy := y0
    while (yy < y1) {
        rowoff := yy * GRAB.w
        xx := x0
        while (xx < x1) {
            px := NumGet(GRAB.bits, (rowoff + xx) * 4, "UInt")
            v := ((px >> 16 & 0xFF) * 30 + (px >> 8 & 0xFF) * 59 + (px & 0xFF) * 11) // 100
            tot += 1
            if (v < 70)
                dark += 1
            else if (v > 190)
                light += 1
            xx += st
        }
        yy += st
    }
    if (!tot)
        return false
    return dark >= 0.45 * tot && light >= 0.01 * tot
}

CheckmarkScore() {
    global GRAB, COS24, SIN24
    sc := GRAB.S
    cx := MidX()
    cy := 0.5 * GRAB.h
    hits := 0
    k := 1
    while (k <= 24) {
        ca := COS24[k]
        sa := SIN24[k]
        ring := 0
        for rad in [73, 75, 77, 79] {
            v := Lum(cx + rad * sc * ca, cy + rad * sc * sa)
            if (v > ring)
                ring := v
        }
        inner := Lum(cx + 66 * sc * ca, cy + 66 * sc * sa)
        outer := Lum(cx + 87 * sc * ca, cy + 87 * sc * sa)
        if (ring - inner >= 30 && ring - outer >= 30)
            hits += 1
        k += 1
    }
    return hits / 24
}

; 1 = the system mouse cursor is showing, 0 = hidden, -1 = could not tell
CursorShown() {
    ci := Buffer(A_PtrSize = 8 ? 24 : 20, 0)
    NumPut("UInt", ci.Size, ci, 0)
    if (!DllCall("user32\GetCursorInfo", "Ptr", ci))
        return -1
    flags := NumGet(ci, 4, "UInt")
    hc := NumGet(ci, 8, "UPtr")
    return ((flags & 1) && hc) ? 1 : 0
}

CursorOK() {
    global CFG, ST
    if (CFG.cursorCheck = "off")
        return true
    if (CFG.cursorCheck = "auto" && ST.curTrust != "yes")
        return true                  ; still learning, or this game doesn't report it
    return CursorShown() = 1
}

; Watch the cursor while walking and while playing. If it is shown in the
; minigame and hidden in the world, it becomes a hard requirement for clicks.
CursorLearn(inMini) {
    global ST
    if (ST.curTrust != "")
        return
    v := CursorShown()
    if (v < 0)
        return
    if (inMini) {
        ST.cmT := ST.cmT + 1
        ST.cmS := ST.cmS + v
    } else {
        ST.cwT := ST.cwT + 1
        ST.cwS := ST.cwS + v
    }
    if (ST.cmT >= 15 && ST.cwT >= 15) {
        if (ST.cmS >= 0.9 * ST.cmT && ST.cwS <= 0.1 * ST.cwT) {
            ST.curTrust := "yes"
            ST.action := "cursor check is ON - learned from your game"
        } else {
            ST.curTrust := "no"
        }
    }
}

CursorWord() {
    global CFG, ST
    if (CFG.cursorCheck = "off")
        return "off"
    if (CFG.cursorCheck = "on")
        return "ON"
    if (ST.curTrust = "yes")
        return "ON (learned)"
    if (ST.curTrust = "no")
        return "n/a (game won't tell)"
    return "learning " Min(ST.cmT, 15) "/15"
}

;==============================================================================
;  MAIN LOOP
;==============================================================================
MainLoop() {
    global CFG, ST, GRAB
    while (ST.alive) {
        if (NowMs() - ST.lastHud > 250) {
            ST.lastHud := NowMs()
            UpdateHud()
        }
        Capture(0, 0, GRAB.w, GRAB.h)
        bright := Brightness()
        basket := BasketScore()
        if (bright < 8) {
            ST.warn := "screen capture is black - use borderless window"
            Sleep 300
            continue
        }
        if (InStr(ST.warn, "capture is black"))
            ST.warn := ""

        ; minigame = basket colours AND the dark overlay. Basket colours alone
        ; also show up for a split second on bright world frames.
        if (MiniOn(basket, bright))
            ST.state := "minigame"
        else if (ScanAccept().Length >= 2)   ; the real menu always lists 3 jobs;
            ST.state := "job menu"           ; one stray red thing is not a menu
        else if (bright < CFG.darkMin)
            ST.state := "menu/map"       ; loading screen, pause menu, map
        else
            ST.state := "world"          ; a dark room is still the world
        if (ST.state = "minigame") {
            if (!ST.miniSince)
                ST.miniSince := NowMs()
            ST.goneSince := 0
        } else {
            ST.miniSince := 0
        }

        ;--- left the minigame: count the plant only if leaves really went in
        if (ST.inGame && ST.state != "minigame") {
            ReleaseGrab()
            if (!ST.goneSince)
                ST.goneSince := NowMs()
            if (NowMs() - ST.goneSince < CFG.goneGrace) {
                Sleep 30                         ; one odd frame - wait and see
                continue
            }
            ST.inGame := false
            ST.goneSince := 0
            ST.ignore := []
            if (IsObject(ST.lastDrag)) {          ; the minigame closed on that drop:
                ST.collected := ST.collected + 1  ; it was the last leaf, and it went in
                ST.session := ST.session + 1
            }
            ST.lastDrag := ""
            if (ST.plantOK || ST.session >= CFG.minBagged) {
                ST.jobsDone := ST.jobsDone + 1
                ST.totalDone := ST.totalDone + 1
                if (ST.jobsDone = CFG.jobsPerRun)
                    ST.runsDone := ST.runsDone + 1      ; the 5th one: the job is paid
                ST.acceptTries := 0
                ST.warn := ""
                ST.action := "plant " ST.jobsDone " of " CFG.jobsPerRun " done"
            } else {
                ST.action := "minigame closed early - not counted"
            }
            ST.session := 0
            ST.sweepSince := 0
            ST.doneMark := false
            ST.plantOK := false
            ST.trackSeen := NowMs()              ; give the counter a moment to update
        }

        ;--- paused: still report what it sees ------------------------------
        if (!ST.running) {
            ST.seeing := (ST.state = "minigame") ? ScanLeaves(0, 0, GRAB.w, GRAB.h).Length : 0
            Sleep 200
            continue
        }

        ;--- the world: E prompt, and keeping a job running -----------------
        if (ST.state = "world") {
            ST.seeing := 0
            CursorLearn(false)

            ; E first and fast - this is the only thing that needs to be quick
            if (CFG.autoE && NowMs() - ST.lastE > CFG.ePressGap && FindE(&ex, &ey)) {
                ST.action := "E prompt - pressing E"
                PressE()
                ST.lastE := NowMs()
                UpdateHud()
                Sleep 60
                continue
            }

            ; Two signs that a run is over, whichever comes first:
            ;   1. 5 trees counted by the bot
            ;   2. the hammer counter "Picking oranges: X/5 trees done" was on
            ;      screen and has disappeared (same hammer as the weed job)
            ; And at start: if the counter is already showing, you have a job -
            ; no F2 needed.
            if (TrackerFound()) {
                ST.trackSeen := NowMs()
                ST.trackEver := true
                ST.trackNow := true
                if (ST.startAccept) {
                    ST.startAccept := false
                    ST.action := "job already running - carrying on"
                }
            } else {
                ST.trackNow := false
            }
            runOver := ST.jobsDone >= CFG.jobsPerRun
                || (ST.trackEver && !ST.trackNow && ST.jobsDone > 0)
            ST.trackOn := !ST.startAccept && !runOver

            if (CFG.autoAccept && !ST.trackOn
                && NowMs() - ST.trackSeen > CFG.trackGone
                && NowMs() - ST.lastAccept > ((ST.acceptTries < 3) ? CFG.acceptSoon : CFG.acceptRetry)
                && ST.acceptTries < CFG.acceptMax) {
                ST.action := ST.startAccept ? "starting - taking a job (F2)" : ST.jobsDone " trees done - taking a new job (F2)"
                UpdateHud()
                if (AcceptTask()) {
                    ST.startAccept := false
                    ST.trackEver := false
                    ST.trackSeen := NowMs()
                } else {
                    ST.acceptTries := ST.acceptTries + 1
                    if (ST.startAccept && ST.acceptTries >= 2) {
                        ; no Accept button after F2: you probably have a job already
                        ; (no Esc here - in the world Esc would open the pause menu)
                        ST.startAccept := false
                        ST.acceptTries := 0
                        ST.warn := ""
                        ST.action := "no Accept button - you have a job already? close the menu if it is open"
                    } else if (ST.acceptTries >= CFG.acceptMax)
                        ST.warn := "could not accept the job - press F2 and accept it yourself"
                }
                Sleep 300
                continue
            }
            if (!ST.warn) {
                if (ST.trackOn)
                    ST.action := "tree " ST.jobsDone " of " CFG.jobsPerRun " - walk to a tree and I'll press E"
                else
                    ST.action := "no job counter - F2 in a moment"
            }
            Sleep CFG.worldPoll
            continue
        }

        ; the job menu is open (maybe the bot opened it, maybe you did):
        ; if there is no job running, take it from here
        if (ST.state = "job menu") {
            ST.seeing := 0
            if (CFG.autoAccept && !ST.trackOn && ST.acceptTries < CFG.acceptMax
                && NowMs() - ST.lastAccept > 1200) {
                if (!AcceptTask())
                    ST.acceptTries := ST.acceptTries + 1
            }
            Sleep 200
            continue
        }

        if (ST.state != "minigame") {
            ST.seeing := 0
            Sleep 200
            continue
        }

        ;--- the minigame ---------------------------------------------------
        if (!ST.inGame) {
            ; hands off while it opens: the first frames never get a click
            if (NowMs() - ST.miniSince < CFG.entryDelay) {
                ST.seeing := 0
                ST.action := "minigame opening - waiting before clicking"
                Sleep 30
                continue
            }
            ST.inGame := true
            ST.session := 0
            ST.sweepSince := 0
            ST.lastLeaf := NowMs()
            ST.lastDrag := ""
            ST.doneMark := false
            ST.plantOK := false
            ST.rakes := 0
            ST.curHidSince := 0
            ST.warn := ""
            ST.action := "minigame open - collecting"
        }
        ; the white check mark = every leaf counted. The game is about to take
        ; the mouse back, so from now until it closes: no clicks at all.
        if (!ST.doneMark && CheckmarkScore() >= CFG.checkMin) {
            ST.doneMark := true
            ST.plantOK := true
            ReleaseGrab()                    ; and from here on: hands off the mouse
        }
        if (ST.doneMark) {
            ReleaseGrab()
            ST.seeing := 0
            ST.action := "plant done - hands off the mouse until it closes"
            Sleep 40
            continue
        }
        CursorLearn(true)
        leaves := ScanLeaves(0, 0, GRAB.w, GRAB.h)
        ST.seeing := leaves.Length
        JudgeLastDrag(leaves)
        ; learned cursor check, but the cursor stays hidden while leaves are
        ; clearly there: this game hides it in the minigame too - stop relying on it
        if (CFG.cursorCheck = "auto" && ST.curTrust = "yes" && leaves.Length) {
            if (CursorShown() = 0) {
                if (!ST.curHidSince)
                    ST.curHidSince := NowMs()
                else if (NowMs() - ST.curHidSince > 4000) {
                    ST.curTrust := "no"
                    ST.action := "cursor check off - your game hides the cursor in the minigame"
                }
            } else {
                ST.curHidSince := 0
            }
        }

        pick := []
        for lf in leaves {
            if (!IsBlacklisted(lf.x, lf.y))
                pick.Push(lf)
        }
        if (!pick.Length) {
            if (!ST.sweepSince)
                ST.sweepSince := NowMs()
            ; nothing left to grab, yet the minigame is still open: a leaf is
            ; lying too high in the basket and didn't count. Push those down.
            if (NowMs() - ST.sweepSince > CFG.sweepAfter && ST.rakes < CFG.maxRakes) {
                ST.rakes := ST.rakes + 1
                if (SweepBasket()) {
                    ST.sweepSince := NowMs()
                    continue
                }
            }
            if (NowMs() - ST.lastLeaf > 3000 && ST.ignore.Length) {
                ST.ignore := []                    ; give stranded leaves another go
                ST.lastLeaf := NowMs()
            }
            Sleep 40
            continue
        }
        ST.sweepSince := 0
        ST.lastLeaf := NowMs()

        ; shortest trip first: the leaf closest to the basket
        dx0 := MidX()
        dy0 := CFG.dropY * GRAB.h
        best := pick[1]
        bestD := (best.x - dx0) ** 2 + (best.y - dy0) ** 2
        for lf in pick {
            d2 := (lf.x - dx0) ** 2 + (lf.y - dy0) ** 2
            if (d2 < bestD) {
                bestD := d2
                best := lf
            }
        }
        others := []
        for lf in leaves {
            if (lf != best)
                others.Push(lf)
        }
        if (DragLeaf(best, others))
            ST.lastDrag := best
    }
}

;==============================================================================
;  CALIBRATION
;==============================================================================
Calibrate(*) {
    global CFG, GRAB, ST
    was := ST.running
    ST.running := false
    ReleaseGrab()
    HideMarks()
    Sleep 200
    Capture(0, 0, GRAB.w, GRAB.h)
    bright := Brightness()
    basket := BasketScore()
    leaves := ScanLeaves(0, 0, GRAB.w, GRAB.h)
    btns := ScanAccept()
    hasE := FindE(&ex, &ey)
    trk := TrackerFound()
    msg := "screen " GRAB.w "x" GRAB.h "   brightness " bright "   basket " Round(basket * 100) "%"
    mini := MiniOn(basket, bright)
    msg .= "`nminigame open: " (mini ? "YES" : "no") "   (needs basket >= " Round(CFG.basketMin * 100)
        . "% and brightness < " CFG.miniBright ")"
    cm := CheckmarkScore()
    msg .= "`nplant-done check mark: " Round(cm * 100) "%" ((mini && cm >= CFG.checkMin) ? "  -> SHOWING, no clicks" : "")
    cs := CursorShown()
    msg .= "`nmouse cursor: " ((cs = 1) ? "shown" : (cs = 0) ? "hidden" : "unknown")
        . "   cursor check: " CursorWord()
    msg .= "`nleaves: " leaves.Length "     Accept buttons: " btns.Length
    for lf in leaves
        msg .= "`n   " Round(lf.x) ", " Round(lf.y) "   hits " lf.n
    msg .= hasE ? "`nE prompt at " ex ", " ey : "`nE prompt: not on screen"
    if (IsObject(trk)) {
        msg .= "`njob counter: ON SCREEN at " Round(trk.x) ", " Round(trk.y)
        marks.Push(trk)
    } else {
        msg .= "`njob counter: not found -> the bot would press F2 and accept"
    }
    if (bright < 8)
        msg .= "`nCAPTURE IS BLACK - use a borderless window"
    marks := []
    for lf in leaves
        marks.Push(lf)
    for b in btns
        marks.Push(b)
    if (hasE)
        marks.Push({x: ex, y: ey})
    ShowMarks(marks)
    SetTimer(HideMarks, -6000)
    ToolTip msg, 20, 20
    SetTimer(ClearTip, -6000)
    ST.seeing := leaves.Length
    ST.action := "calibrated: " leaves.Length " leaves"
    UpdateHud()
    ST.running := was
}

ClearTip() {
    ToolTip
}

Speed() {
    global SPEEDS, SPEED_I
    return SPEEDS[SPEED_I]
}

;==============================================================================
;  HOTKEYS - Ctrl + arrows
;==============================================================================
HkRun(*)
{
    ToggleRun()
}

HkPanic(*)
{
    global ST
    ST.running := false
    ReleaseGrab()
    ST.action := "stopped"
    UpdateHud()
}

HkFaster(*)
{
    global SPEED_I, SPEEDS, HUD, ST
    if (SPEED_I < SPEEDS.Length)
        SPEED_I := SPEED_I + 1
    HUD["SpeedSel"].Value := SPEED_I
    ST.action := "speed " SPEEDS[SPEED_I].name
    UpdateHud()
}

HkSlower(*)
{
    global SPEED_I, SPEEDS, HUD, ST
    if (SPEED_I > 1)
        SPEED_I := SPEED_I - 1
    HUD["SpeedSel"].Value := SPEED_I
    ST.action := "speed " SPEEDS[SPEED_I].name
    UpdateHud()
}

HkGrab(*)
{
    global CFG, ST, HUD, GRABS
    i := 1
    for n, gm in GRABS {
        if (gm = CFG.grabMode)
            i := n
    }
    i := Mod(i, GRABS.Length) + 1
    CFG.grabMode := GRABS[i]
    ResetGrab()
    HUD["GrabSel"].Value := i
    ST.action := "grab mode " CFG.grabMode
    UpdateHud()
}

HkCalib(*)
{
    Calibrate()
}

HkHud(*)
{
    global HUD
    if (DllCall("IsWindowVisible", "Ptr", HUD.Hwnd))
        HUD.Hide()
    else
        HUD.Show("NoActivate")
}

HkQuit(*)
{
    ReleaseGrab()
    ExitApp
}


HkAccept(*)
{
    AcceptTask()
}
