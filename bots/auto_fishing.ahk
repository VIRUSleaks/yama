#Requires AutoHotkey v2.0
#SingleInstance Force

; ---- started from YAMA: run in the background - no tooltip, no tray icon ----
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
BotKeys("fishing", [["run", "F1", HkRun], ["test", "F3", HkTest], ["quit", "F4", (*) => ExitApp()]])
; ============================================================
;  Auto Fishing - Del Perro Pier
;  Works on any resolution (1080p, 1440p, 4K, ultrawide, windowed)
;
;  F1 = Start / Stop
;  F3 = Test mode (shows what the script sees: GREEN / RED / NONE)
;  F4 = Exit script
;  Up arrow = faster clicks     Down arrow = slower clicks   (speed 1 - 10, saved)
;
;  GREEN mouse icon = click
;  RED mouse icon   = stop clicking
;  no icon          = fish finished -> press E again
; ============================================================

CoordMode "Pixel", "Screen"
CoordMode "Mouse", "Screen"
CoordMode "ToolTip", "Screen"
SendMode "Input"            ; fastest way to send clicks and keys
SetMouseDelay -1
SetKeyDelay 30, 30

; ---------- Settings (change if needed) ----------
SEARCH_FROM  := 0.50       ; search the bottom part of the screen, starting at 50% height
HOLD_MODE    := false      ; false = spam clicks while green, true = hold the mouse button while green
BITE_TIMEOUT := 30000      ; ms to wait for a bite before pressing E again
END_DELAY    := 450        ; ms with no icon and no bar = minigame finished
RECAST_DELAY := 120        ; ms to wait after a catch before pressing E again
MAX_REEL     := 180000     ; safety: if one fish takes longer than 3 min, give up and press E again
BREAK_MIN    := 180000     ; take a break every 3 min ...
BREAK_MAX    := 240000     ; ... to 4 min (random each time)
BREAK_TIME   := 4000       ; break length (ms) - camera moves during it

; click speed: ms between clicks for speed 1 ... 10   (old script = 200 ms = speed 1)
SPEED_GAPS   := [200, 150, 120, 95, 75, 60, 48, 38, 30, 22]
; -------------------------------------------------

SETTINGS := A_ScriptDir "\fishing_settings.ini"
speed := 6
try speed := Integer(IniRead(SETTINGS, "fishing", "speed", "6"))
speed := Max(1, Min(SPEED_GAPS.Length, speed))
; from YAMA: the speed comes from the slider in the menu
if (YAMA_MODE && A_Args.Length >= 2 && IsInteger(A_Args[2]))
    speed := Max(1, Min(SPEED_GAPS.Length, Integer(A_Args[2])))

running    := false
loopActive := false
holding    := false
testing    := false
lastX      := 0            ; where the icon was last seen (found automatically)
lastY      := 0
nextBreak  := 0            ; when the next break + camera move happens
inBreak    := false
breakCount := 0            ; how many breaks were taken
catchCount := 0
lastMsg    := "Ready - press F1 to start"
FishStatus := ""           ; last status line (shown in YAMA)
GA         := {t: -99999, x1: 0, y1: 0, x2: 0, y2: 0, scales: [1]}   ; game window, read once a second
TIP        := {text: "", t: 0}                                     ; last tooltip drawn

Status(lastMsg)

HkRun(*) {
    global running
    running := !running
    if running {
        if !loopActive              ; never start a second loop on top of the old one
            SetTimer(MainLoop, -1)
    } else
        Status("Stopping...")
}

HkTest(*) {
    global testing
    testing := !testing
    if testing
        SetTimer(TestTick, 100)
    else {
        SetTimer(TestTick, 0)
        Status("Test mode off")
    }
}


; the arrows only change the speed when the bot runs on its own (in YAMA the slider does it)
#HotIf !YAMA_MODE
Up::ChangeSpeed(1)
Down::ChangeSpeed(-1)
#HotIf

ChangeSpeed(d) {
    global speed
    speed := Max(1, Min(SPEED_GAPS.Length, speed + d))
    if !YAMA_MODE
        try IniWrite(speed, SETTINGS, "fishing", "speed")
    Status(lastMsg, true)
}

ClickGap() => SPEED_GAPS[speed]

; ---------------- Main loop ----------------
MainLoop() {
    global running, loopActive
    loopActive := true
    try RunLoop()
    finally {
        StopReel()
        loopActive := false
    }
    if running                  ; F1 was pressed again while the old loop was ending
        SetTimer(MainLoop, -1)
}

RunLoop() {
    global running, nextBreak, breakCount, catchCount
    breakCount := 0
    nextBreak := A_TickCount + Random(BREAK_MIN, BREAK_MAX)
    while running {
        ; If the reel box is already on screen (you stopped mid-fight), skip E and reel
        if (IconState(false) = "none") && !BarVisible() {
            ; Break time? (only happens here = never during a fight, always after a catch)
            if (A_TickCount >= nextBreak) {
                TakeBreak()
                breakCount++
                if !running
                    break
                nextBreak := A_TickCount + Random(BREAK_MIN, BREAK_MAX)
            }

            ; 1) Press E to start fishing
            Status("Pressing E...")
            Send "{e down}"
            Sleep 60
            Send "{e up}"

            ; 2) Wait for the bite (reel box appears)
            start := A_TickCount, bit := false
            lastFull := 0
            while running && (A_TickCount - start < BITE_TIMEOUT) {
                ; where the icon was last time: checked every few ms (fast)
                ; the whole bottom of the screen: only 4 times a second (slow)
                full := !lastX || (A_TickCount - lastFull > 250)
                if full
                    lastFull := A_TickCount
                if IconState(full) != "none" {
                    bit := true
                    break
                }
                left := Ceil((BITE_TIMEOUT - (A_TickCount - start)) / 1000)
                Status("Waiting for a bite... (press E again in " left "s)")
                Sleep 5
            }
            if !running
                break
            if !bit
                continue        ; nothing bit -> press E again
        }

        ; 3) Reel: click when GREEN, stop when RED
        lastSeen := A_TickCount, reelStart := A_TickCount, barCheck := 0, barOn := false
        while running && (A_TickCount - reelStart < MAX_REEL) {
            ; near the icon only (fast); the whole screen only if it has been gone a while
            s := IconState(A_TickCount - lastSeen > 400)
            if (s = "green") {
                lastSeen := A_TickCount
                Status("GREEN - clicking")
                Reel()
            } else if (s = "red") {
                lastSeen := A_TickCount
                Status("RED - stopped")
                StopReel()
                Sleep 2
            } else {
                StopReel()
                if (A_TickCount - barCheck > 150) {          ; the bar check is slow, so not every loop
                    barOn := BarVisible(), barCheck := A_TickCount
                }
                if barOn {
                    lastSeen := A_TickCount     ; bar still on screen -> fight NOT finished
                    Status("Fishing bar visible - waiting...")
                } else if (A_TickCount - lastSeen > END_DELAY)
                    break       ; icon AND bar gone -> fish caught / finished
                Sleep 2
            }
        }
        StopReel()
        if !running
            break
        catchCount++

        ; 4) Finished -> back to the E screen, press E again
        t := A_TickCount
        while running && (A_TickCount - t < RECAST_DELAY) {
            Status("Caught! Pressing E in " Ceil((RECAST_DELAY - (A_TickCount - t)) / 1000) "s...")
            Sleep 100
        }
    }
    Status("Stopped - press F1 to start")
    nextBreak := 0
}

; ---------------- Screen size ----------------
; The game window: GTA V / FiveM is found by its window class, so it still works
; when another window is in front. Falls back to the active window, then all screens.
; read once a second, not on every check (that was slowing the reel loop down)
GameArea(&x1, &y1, &x2, &y2) {
    if (A_TickCount - GA.t > 1000) {
        ReadGameArea(&a, &b, &c, &d)
        GA.x1 := a, GA.y1 := b, GA.x2 := c, GA.y2 := d, GA.t := A_TickCount
        GA.scales := MakeScales(c - a + 1, d - b + 1)
    }
    x1 := GA.x1, y1 := GA.y1, x2 := GA.x2, y2 := GA.y2
}

ReadGameArea(&x1, &y1, &x2, &y2) {
    for win in ["ahk_class grcWindow", "A"] {
        try {
            WinGetClientPos(&wx, &wy, &ww, &wh, win)
            if (ww >= 400 && wh >= 300) {
                x1 := wx, y1 := wy, x2 := wx + ww - 1, y2 := wy + wh - 1
                return
            }
        }
    }
    x1 := SysGet(76), y1 := SysGet(77)
    x2 := x1 + SysGet(78) - 1, y2 := y1 + SysGet(79) - 1
}

; How big the game's UI is compared to 1080p.
; Wide and ultrawide screens (16:9, 21:9, 32:9) grow with the height: 1440p = 1.33, 4K = 2.0.
; Narrower screens (16:10, 4:3) grow with the width instead, so both are tried.
UIScales() {
    GameArea(&x1, &y1, &x2, &y2)
    return GA.scales
}

MakeScales(w, h) {
    kh := h / 1080, kw := w / 1920
    if (Abs(kh - kw) < 0.02)
        return [kh]
    return (w / h >= 16 / 9) ? [kh, kw] : [kw, kh]
}

UIScale() => UIScales()[1]

; ---------------- Fishing bar detection ----------------
; Checks 16 points along the bar to the left of the icon. Most must be bar colour
; (grey track or green fill), so the game world can't fake it.
BarVisible() {
    if !lastX
        return false
    for k in UIScales() {
        hits := 0
        y := Round(lastY + 33 * k)
        loop 16 {
            x := Round(lastX - 372 * k + (A_Index - 1) * 20 * k)
            c := GetColor(x, y)
            if ColorNear(c, 0x222222, 6) || ColorNear(c, 0x4ADE80, 24)
                hits++
        }
        if (hits >= 13)
            return true
    }
    return false
}

; ---------------- Break + camera move ----------------
TakeBreak() {
    global inBreak
    inBreak := true
    start := A_TickCount
    BreakStatus(start)
    Sleep Random(300, 800)
    k := UIScale()
    ; turn the camera to one side...
    dx := Round(Random(250, 600) * k) * (Random(0, 1) ? 1 : -1)
    dy := Round(Random(-60, 60) * k)
    MoveCamera(dx, dy, start)
    Sleep Random(500, 1200)
    ; ...and back again
    MoveCamera(-dx, -dy, start)
    ; wait out the rest of the break
    while running && (A_TickCount - start < BREAK_TIME) {
        BreakStatus(start)
        Sleep 100
    }
    inBreak := false
}

MoveCamera(dx, dy, start) {
    steps := 25
    loop steps {
        if !running
            return
        ; relative mouse move (works in games where MouseMove doesn't turn the camera)
        DllCall("mouse_event", "UInt", 0x0001, "Int", Round(dx / steps), "Int", Round(dy / steps), "UInt", 0, "UPtr", 0)
        BreakStatus(start)
        Sleep Random(12, 25)
    }
}

BreakStatus(start) {
    left := Max(0, Ceil((BREAK_TIME - (A_TickCount - start)) / 1000))
    Status("BREAK - moving camera... resuming in " left "s")
}

; ---------------- Icon detection (automatic, any resolution) ----------------
; Looks for the exact colour of the circle behind the mouse icon:
;   dark green circle = GREEN (click)    dark red circle = RED (stop)
; A stray pixel (clothes etc.) is ignored - it must be a solid patch of that colour.
GREEN_BG := 0x12301C
RED_BG   := 0x261416

IconState(full := true) {
    ; Fast check around where the icon was last seen
    if lastX {
        k := UIScale()
        s := StateIn(Round(lastX - 90 * k), Round(lastY - 40 * k), Round(lastX + 90 * k), Round(lastY + 90 * k))
        if (s != "none" || !full)
            return s
    }
    ; Otherwise search the bottom part of the game window. The game UI sits in the middle,
    ; so on wide screens the far left and right edges are skipped (much faster on ultrawide).
    GameArea(&gx1, &gy1, &gx2, &gy2)
    k := UIScale(), cx := (gx1 + gx2) // 2, half := Round(1150 * k)
    return StateIn(Max(gx1, cx - half), gy1 + Round((gy2 - gy1) * SEARCH_FROM), Min(gx2, cx + half), gy2, 12)
}

StateIn(x1, y1, x2, y2, tries := 60) {
    global lastX, lastY
    if FindDisk(x1, y1, x2, y2, GREEN_BG, &fx, &fy, tries) {
        lastX := fx, lastY := fy
        return "green"
    }
    if FindDisk(x1, y1, x2, y2, RED_BG, &fx, &fy, tries) {
        lastX := fx, lastY := fy
        return "red"
    }
    return "none"
}

; The solid-patch check grows with the screen, so a small 720p circle and a big 4K circle
; are both recognised.
FindDisk(x1, y1, x2, y2, col, &ox, &oy, tries := 60) {
    k := Max(0.6, UIScale())
    dys := [Round(2 * k), Round(4 * k), Round(6 * k), Round(8 * k)]
    dxs := [-Round(3 * k), 0, Round(3 * k)]
    sy := y1
    loop tries {
        if (sy > y2) || !PixelSearch(&fx, &fy, x1, sy, x2, y2, col, 3)
            return false
        ok := 0
        for dy in dys
            for dx in dxs
                if ColorNear(GetColor(fx + dx, fy + dy), col, 4)
                    ok++
        if (ok >= 10) {
            ox := fx, oy := fy
            return true
        }
        sy := fy + 1            ; stray pixel -> keep searching below it
    }
    return false
}

GetColor(x, y) {
    try return PixelGetColor(x, y)
    return 0
}

ColorNear(c, ref, tol) {
    return Abs(((c >> 16) & 255) - ((ref >> 16) & 255)) <= tol
        && Abs(((c >> 8) & 255) - ((ref >> 8) & 255)) <= tol
        && Abs((c & 255) - (ref & 255)) <= tol
}

; ---------------- Clicking ----------------
; The wait between clicks is split into small steps, so it stops as soon as the icon turns RED.
Reel() {
    global holding
    if HOLD_MODE {
        if !holding {
            Click "Down"
            holding := true
        }
        Sleep 10
        return
    }
    Click
    t := A_TickCount, gap := ClickGap()
    while running && (A_TickCount - t < gap) {
        if (A_TickCount - t > 8 && IconState(false) = "red")
            return
        Sleep 1
    }
}

StopReel() {
    global holding
    if holding {
        Click "Up"
        holding := false
    }
}

TestTick() {
    s := IconState()
    GameArea(&x1, &y1, &x2, &y2)
    Status("TEST: icon = " StrUpper(s) "   |   bar = " (BarVisible() ? "YES" : "no")
        "   |   game " (x2 - x1 + 1) "x" (y2 - y1 + 1) "  scale " Round(UIScale(), 2)
        (s != "none" ? "   |   at " lastX ", " lastY : ""))
}

Status(msg, now := false) {
    global lastMsg, FishStatus
    lastMsg := msg
    FishStatus := msg
    if YAMA_MODE
        return
    msg .= "`n⚡ Click speed " speed "/" SPEED_GAPS.Length "  (" ClickGap() " ms)   ↑ faster · ↓ slower"
    if running && nextBreak && !inBreak {
        if (A_TickCount >= nextBreak)
            msg .= "`n⏸ Break + camera move after this fish"
        else {
            sec := Ceil((nextBreak - A_TickCount) / 1000)
            msg .= "`n⏸ Next break + camera move in " Floor(sec / 60) ":" Format("{:02d}", Mod(sec, 60))
        }
        msg .= "   (breaks taken: " breakCount ")"
    }
    if running
        msg .= "`n🐟 Fish caught: " catchCount
    msg := "🎣 " msg
    if (msg == TIP.text)
        return
    TIP.text := msg
    ; redrawing the tooltip is slow, so it is never done more than ~8 times a second
    if (now || A_TickCount - TIP.t > 120)
        DrawTip()
    else
        SetTimer(DrawTip, -120)
}

DrawTip() {
    TIP.t := A_TickCount
    ToolTip(TIP.text, 10, 10)
}

; ---- Yama live stats: written once a second when started from YAMA ----
YamaStats() {
    try {
        f := FileOpen(A_Temp "\yama_stats_fishing.txt", "w", "UTF-8")
        f.Write("active=" (running ? 1 : 0) "`ncatches=" catchCount "`nbreaks=" breakCount "`nstate=" FishStatus "`nspeed=" speed "`n")
        f.Close()
    }
}

; ---------- Yama launcher: "start" [speed] ----------
if YAMA_MODE {
    SetTimer(YamaStats, 1000)
    running := true
    SetTimer(MainLoop, -1)
}
