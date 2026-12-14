#Requires AutoHotkey v2.0
#SingleInstance Force

; ---- started from YAMA: run in the background - no window, no HUD, no tray icon ----
YAMA_MODE := (A_Args.Length >= 1 && A_Args[1] = "start")
if YAMA_MODE
    A_IconHidden := true
; ============================================================
;  Auto Fishing - Del Perro Pier  (fully automatic, no setup)
;  F1 = Start / Stop
;  F3 = Test mode (shows what the script sees: GREEN / RED / NONE)
;  F4 = Exit script
;
;  The script finds the mouse icon on screen by itself:
;    GREEN mouse icon = click
;    RED mouse icon   = stop clicking
;    no icon          = fish finished -> press E again
; ============================================================

CoordMode "Pixel", "Screen"
CoordMode "Mouse", "Screen"
CoordMode "ToolTip", "Screen"
SetMouseDelay 10
SetKeyDelay 30, 30

; ---------- Settings (change if needed) ----------
VARIATION    := 70         ; how close the screen must match the icon picture (0-255). Raise if not detected.
SEARCH_FROM  := 0.50       ; search the bottom part of the screen, starting at 50% height
HOLD_MODE    := false      ; false = spam clicks while green, true = hold the mouse button while green
CLICK_GAP    := 200        ; ms between clicks while green
BITE_TIMEOUT := 30000      ; ms to wait for a bite before pressing E again
END_DELAY    := 800        ; ms with no icon visible = minigame finished
RECAST_DELAY := 300        ; ms to wait after a catch before pressing E again
MAX_REEL     := 180000     ; safety: if one fish takes longer than 3 min, give up and press E again
BREAK_MIN    := 180000     ; take a break every 3 min ...
BREAK_MAX    := 240000     ; ... to 4 min (random each time)
BREAK_TIME   := 4000       ; break length (ms) - camera moves during it
; -------------------------------------------------

running    := false
loopActive := false
holding    := false
testing    := false
lastX      := 0            ; where the icon was last seen (found automatically)
lastY      := 0
nextBreak  := 0            ; when the next break + camera move happens
inBreak    := false
breakCount := 0            ; how many breaks were taken
catchCount := 0            ; fish caught (shown in YAMA)
FishStatus := ""           ; last status line (shown in YAMA)

Status("Ready - press F1 to start")

F1:: {
    global running
    running := !running
    if running {
        if !loopActive              ; never start a second loop on top of the old one
            SetTimer(MainLoop, -1)
    } else
        Status("Stopping...")
}

F3:: {
    global testing
    testing := !testing
    if testing
        SetTimer(TestTick, 100)
    else {
        SetTimer(TestTick, 0)
        Status("Test mode off")
    }
}

F4::ExitApp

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
        if (IconState() = "none") && !BarVisible() {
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
            while running && (A_TickCount - start < BITE_TIMEOUT) {
                if IconState() != "none" {
                    bit := true
                    break
                }
                left := Ceil((BITE_TIMEOUT - (A_TickCount - start)) / 1000)
                Status("Waiting for a bite... (press E again in " left "s)")
                Sleep 50
            }
            if !running
                break
            if !bit
                continue        ; nothing bit -> press E again
        }

        ; 3) Reel: click when GREEN, stop when RED
        lastSeen := A_TickCount, reelStart := A_TickCount
        while running && (A_TickCount - reelStart < MAX_REEL) {
            s := IconState()
            if (s = "green") {
                lastSeen := A_TickCount
                Status("GREEN - clicking")
                Reel()
            } else if (s = "red") {
                lastSeen := A_TickCount
                Status("RED - stopped")
                StopReel()
                Sleep 15
            } else {
                StopReel()
                if BarVisible() {
                    lastSeen := A_TickCount     ; bar still on screen -> fight NOT finished
                    Status("Fishing bar visible - waiting...")
                } else if (A_TickCount - lastSeen > END_DELAY)
                    break       ; icon AND bar gone -> fish caught / finished
                Sleep 15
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

; ---------------- Fishing bar detection ----------------
; Checks 16 points along the bar to the left of the icon. All must be bar colour
; (grey track or green fill), so the game world can't fake it.
BarVisible() {
    if !lastX
        return false
    hits := 0
    y := lastY + 15
    x := lastX - 360
    loop 16 {
        c := PixelGetColor(x, y)
        r := (c >> 16) & 255, g := (c >> 8) & 255, b := c & 255
        if (Abs(r - 34) <= 4 && Abs(g - 34) <= 4 && Abs(b - 34) <= 4)
            || (Abs(r - 74) <= 20 && Abs(g - 222) <= 20 && Abs(b - 128) <= 20)
            hits++
        x += 20
    }
    return hits >= 13
}

; ---------------- Break + camera move ----------------
TakeBreak() {
    global inBreak
    inBreak := true
    start := A_TickCount
    BreakStatus(start)
    Sleep Random(300, 800)
    ; turn the camera to one side...
    dx := Random(250, 600) * (Random(0, 1) ? 1 : -1)
    dy := Random(-60, 60)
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

; ---------------- Icon detection (automatic) ----------------
; The script carries small pictures of the GREEN and RED mouse icons (cut from your screenshots)
; and searches the screen for them, so clothes, wings and notifications can't fool it.
GREEN_PNG := A_Temp "\fish_green_icon.png"
RED_PNG   := A_Temp "\fish_red_icon.png"
WriteB64(GREEN_PNG, "iVBORw0KGgoAAAANSUhEUgAAABgAAAAfCAIAAAByEJoXAAACh0lEQVR4Xs2V309SYRjHn/cA8jsQ5YSAhUwRpTbSurCsltLW2uyqVWvrrrXVZZt/QBc166qL1tZlXXjVVnduYSW1mrNRmhfEL01R0iMoJMRAOG97oQEHztG1ecFzd95938/7fZ8f70E6pxn2I6j9gJBoPJBY6GpSWtV6tvNAr1FtpzGLt31rv+ejzFQon8zwbkG8yW6/ftx02VnegDEgRL5wgY2Me6Ov5upZPDmyjQ6XKFszS4vPPpH9LLvw9GNybhWJqEM3TljvnN4bZLk5oBvoYHOFwKNJ/5g7/nmh6ASYSb/v3kT4iQcAaFe3+UpfDYvjSN1jMFx0AEDgoXtz+mf9sRvvgqHH7wHAfK1PZtRUCzgg2tUNAGsTvsS3FaEixD6ESzbpYSIuBwekPUa6PDYVEKKUIuYJA4DGaeIHiZVNEq0cMKRCG7uDUkEGAOQmbbWs0kdIQtxhjB33R8oKJCKLiEKOBzWLiGri3KYCEiulpT1q+8GqozCZIxHFXSwWkhsVUD6dJR2TYwNj7mqNzKjB+UKWSVXyKhPbRl2CoGIgwDgxyy1ZzSeASC4BVOup8aa/kR2x2QKptFSMqD1sihRNAMBm8/ydXcjsZGOkxmo7vXtnq2xEkFlJ8IMAIOGNAICeO431oR+ykdfqKxHzDy3z5gcBnetqGbQKmTJc6Gnub8csy7j9gqD0Ynz15SwAdN0dos/b61ltl45abp0CgOXnX3LxdLWA58223h4sUVKB9c3pJZILhBSHm3UnO5SWFgCIvv6+/GKm5hj+x79t5Ij5ar9IIalR72z9iYx7mbecS/0bLqFfNiUVt57pVPcapHoVYJxd307O/4p5gkK5EwT9bzTeiPwFsfvRN6Jk1qoAAAAASUVORK5CYII=")
WriteB64(RED_PNG,   "iVBORw0KGgoAAAANSUhEUgAAABgAAAAfCAIAAAByEJoXAAACaklEQVR4Xs2VS2gTURSG/5kxySSTd9Im0YRUSl1JRDcirkQUhGIFQQRXggUX4qa0qAs3KqhbBVEXLrp1Y5GKiCiCogtFEAQXpklNmzQ2k3fTPGauzAzkNXdS1Bb6L2Zx7z/fOXPPOXeYPf5hbIbYzYAo2n6gHUafFjKbT3jc++32mGCTga+VyudKdV7Mi60W9RWGetgXQ8HzAUoRJEIeZFZmV7J6FuWMbu+OapR3xdLd1BIACbj1K/WpXOEY5lIoeC0S3hg0Fd55xOWqE3IlkZxeSLwqFAAQQuZy4uWf8RuLKQATPu+FYKCP1ZPRPkE44/cDmIkn3hSK+rDPRfF6chHAZDAQsVi6DT2gkz4PgKeruY/lslERXuYLr9U0J7yKua0e0CGHA8C8KBpRNL3IK6CDTsVMATk4zmcyEeD7Wm0wSDNEeb7b1ukjE8MQQgjwaGy07eAYBlCej7sWWSiLZnWrrQ7IznEMo2zGBKEvI6NFOqgiSQRoyvL0QrLbEbFYWkRON5rtRZ5j74xESW+0nhFhABnoK5m+ggLHbdyQ/6ztd41sQUZ1pYfAs6zWOwMksEr4uizTO7sqSRm1xjGbbTBor2qIr9fpIADvSyUA4+roDpBm+KCaKbMG4FlOGddxr/eY22UEOu33HXY6JUI0Mx30o1Z7ol6jN0eip3xePevc8NBMeBeAe8vpbLPT6wDtzr4aCWuUb9W1t8ViYr3OMhjl+aNu15jVCmA2+/v+crovDP3yPzvknwwG7LpRWG02H6Yzc2JenywdBMDKssc97gOCELSYZUKWGo0v6u9Ij9BkCPpbbUFn/6f+AFTXzLuvE9VDAAAAAElFTkSuQmCC")

IconState() {
    ; Fast check around where the icon was last seen
    if lastX {
        s := StateIn(lastX - 60, lastY - 60, lastX + 60, lastY + 60)
        if (s != "none")
            return s
    }
    ; Otherwise search the whole bottom part of the screen
    return StateIn(0, Round(A_ScreenHeight * SEARCH_FROM), A_ScreenWidth - 1, A_ScreenHeight - 1)
}

StateIn(x1, y1, x2, y2) {
    global lastX, lastY
    x1 := Max(x1, 0), y1 := Max(y1, 0)
    x2 := Min(x2, A_ScreenWidth - 1), y2 := Min(y2, A_ScreenHeight - 1)
    try {
        if ImageSearch(&fx, &fy, x1, y1, x2, y2, "*" VARIATION " " GREEN_PNG) {
            lastX := fx, lastY := fy
            return "green"
        }
        if ImageSearch(&fx, &fy, x1, y1, x2, y2, "*" VARIATION " " RED_PNG) {
            lastX := fx, lastY := fy
            return "red"
        }
    }
    return "none"
}

WriteB64(path, b64) {
    size := 0
    DllCall("crypt32\CryptStringToBinary", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &size, "Ptr", 0, "Ptr", 0)
    buf := Buffer(size)
    DllCall("crypt32\CryptStringToBinary", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", buf, "UInt*", &size, "Ptr", 0, "Ptr", 0)
    f := FileOpen(path, "w")
    f.RawWrite(buf, size)
    f.Close()
}

; ---------------- Clicking ----------------
Reel() {
    global holding
    if HOLD_MODE {
        if !holding {
            Click "Down"
            holding := true
        }
        Sleep 15
    } else {
        Click
        Sleep CLICK_GAP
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
    Status("TEST: icon is " StrUpper(s) (s != "none" ? "  (found at " lastX ", " lastY ")" : ""))
}

Status(msg) {
    if running && nextBreak && !inBreak {
        if (A_TickCount >= nextBreak)
            msg .= "`n⏸ Break + camera move after this fish"
        else {
            sec := Ceil((nextBreak - A_TickCount) / 1000)
            msg .= "`n⏸ Next break + camera move in " Floor(sec / 60) ":" Format("{:02d}", Mod(sec, 60))
        }
        msg .= "   (breaks taken: " breakCount ")"
    }
    global FishStatus
    FishStatus := StrSplit(msg, "`n")[1]
    if !YAMA_MODE
        ToolTip("🎣 " msg, 10, 10)
}

; ---- Yama live stats: written once a second when started from YAMA ----
YamaStats() {
    try {
        f := FileOpen(A_Temp "\yama_stats_fishing.txt", "w", "UTF-8")
        f.Write("active=" (running ? 1 : 0) "`ncatches=" catchCount "`nbreaks=" breakCount "`nstate=" FishStatus "`n")
        f.Close()
    }
}
if (A_Args.Length >= 1 && A_Args[1] = "start")
    SetTimer(YamaStats, 1000)

; ---------- Yama launcher: "start" ----------
if (A_Args.Length >= 1 && A_Args[1] = "start") {
    running := true
    SetTimer(MainLoop, -1)
}
