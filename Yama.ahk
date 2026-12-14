#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
#Include *i lib\WebView2\WebView2.ahk       ; Edge view for the Ornament map (optional: YAMA works without it)
#Warn VarUnset, Off                          ; no warning box if that library is missing
SetWorkingDir A_ScriptDir
CoordMode "Mouse", "Screen"

;==============================================================================
;   Y A M A  2.7  -  one menu for all your bots
;
;   Default hotkeys (change them in Settings - they are saved in yama_settings.ini):
;   Insert             show / hide this menu
;   Ctrl+Shift+End     stop every bot
;   Ctrl+Shift+Delete  stop every bot and quit Yama
;
;   Keep the "bots" and "ui" folders next to this file.
;==============================================================================

; the bots need admin rights to move the mouse inside the game
if !A_IsAdmin {
    try Run('*RunAs "' A_AhkPath '" "' A_ScriptFullPath '"')
    ExitApp
}

YAMA_VERSION := "2.9"

; ---- remote updates --------------------------------------------------------
; The folder online that holds version.ini and every YAMA file (GitHub "raw" link).
; Replace USERNAME with your GitHub name (and yama with the repository name if different).
UPDATE_BASE := "https://raw.githubusercontent.com/VIRUSleaks/yama/main/"

INI     := A_ScriptDir "\yama_settings.ini"
HISTORY := A_ScriptDir "\yama_history.csv"
UI_FILE := A_ScriptDir "\ui\yama.html"
ORN_DEFAULT := "https://debate-issue-strength-manufacture.trycloudflare.com/map/"
ORN_URL := IniRead(INI, "remote", "ornament", ORN_DEFAULT)            ; from the update file
ORN_CUSTOM := IniRead(INI, "options", "ornament_custom", "")           ; the member's own link (wins)
GW := 900
GH := 600

; ------------------------------- the bots ------------------------------------
BOTS := Map()
NewBot(id, script, hasSlider, hasToggle) {
    BOTS[id] := {id: id, script: script, sl: hasSlider, tg: hasToggle
        , pid: 0, start: 0, prev: Map(), on: 0, rt: 0, st: Map()
        , sel: Integer(IniRead(INI, "prefs", id "_sel", 0)), tgOn: Integer(IniRead(INI, "prefs", id "_tg", -1))}
}
NewBot("weed",    "bots\weed_bot.ahk",                     true,  true)     ; toggle = auto accept job
NewBot("orange",  "bots\orange_bot.ahk",                   true,  true)
NewBot("cleaner", "bots\window_cleaner\WindowCleaner.ahk", true,  false)
NewBot("fishing", "bots\auto_fishing.ahk",                 true,  false)    ; slider = click speed
NewBot("afk",     "bots\anti_afk.ahk",                     true,  true)
BOT_ORDER := ["weed", "orange", "cleaner", "fishing", "afk"]

optHide  := IniRead(INI, "options", "hide", "1") = "1"
optMulti := IniRead(INI, "options", "multi", "0") = "1"
optOverlay := IniRead(INI, "options", "overlay", "1") = "1"
optMapIn := IniRead(INI, "options", "mapin", "1") = "1"     ; open the Ornament map inside YAMA

; the map view inside YAMA (Edge WebView2), made the first time it is opened
MAPV := {gui: "", ctl: "", wv: "", nwr: "", zch: "", on: false, url: "", err: ""}
MAP_ZOOMS := [50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200]
MAP_ZOOM := 100     ; map page zoom in %
try MAP_ZOOM := Integer(IniRead(INI, "options", "mapzoom", "100"))
if (MAP_ZOOM < 25 || MAP_ZOOM > 500)
    MAP_ZOOM := 100

; ---- accent color ----
ACC_A := IniRead(INI, "options", "accent", "965D6E")
ACC_B := IniRead(INI, "options", "accent2", "C98EA0")

; ---- earnings (Weed Collector, per finished job) ----
PRICE_PAY := 1293     ; Weed Collector, $ per job (5 plants)
PRICE_BUD := 5        ; Weed Collector, marijuana bud per job
PRICE_OPAY := 1425    ; Orange Collector, $ per job
PRICE_DEF := Map("weed_pay", 1293, "weed_bud", 5, "orange_pay", 1425)
LoadPrices()

; ---- first-run wizard, session summary, updates ----
WIZ_DONE := IniRead(INI, "user", "wizard", "0") = "1"
SUMMARY := "null"
SUM_ID := 0
UPD := {state: "none", ver: "", notes: [], files: [], pct: 0, msg: ""}

; ---- login (only for looks: no checking) ----
USER_NAME := IniRead(INI, "user", "name", "")
USER_ID   := IniRead(INI, "user", "id", "")
USER_AVATAR := IniRead(INI, "user", "avatar", "")

; ---- YAMA hotkeys ----
HK_ORDER := ["menu", "stop", "quit"]
HK_DEF := Map("menu", "Insert", "stop", "^+End", "quit", "^+Delete")
HK_FN  := Map("menu", (*) => ToggleMenu(), "stop", (*) => StopAll(), "quit", (*) => ExitApp())
HK := Map()
for k in HK_ORDER
    HK[k] := IniRead(INI, "hotkeys", k, HK_DEF[k])
CAPTURE := ""
HKMSG := ""
HKMSG_KEY := ""

PENDING_LOG := ""

; status overlay (top left)
BOT_NAMES := Map("weed", "Weed Collector", "orange", "Orange Collector", "cleaner", "Window Cleaner", "fishing", "Auto Fishing", "afk", "Anti-AFK")
OV := ""
OV_ROWS := []

; ------------------------------- window --------------------------------------
if !FileExist(UI_FILE) {
    MsgBox("Missing file:`n" UI_FILE "`n`nKeep the ui folder next to Yama.ahk.", "YAMA")
    ExitApp
}

G := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale", "YAMA")
G.BackColor := "121112"
G.MarginX := 0
G.MarginY := 0
AX := G.Add("ActiveX", "x0 y0 w" GW " h" GH " +0x04000000", "Shell.Explorer")   ; WS_CLIPSIBLINGS: never paints over the map view
WB := AX.Value
WB.Silent := true
G.Show("w" GW " h" GH " Center")
try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", G.Hwnd, "Int", 33, "Int*", 2, "Int", 4)   ; round corners on Windows 11

WB.Navigate("file:///" StrReplace(StrReplace(UI_FILE, "\", "/"), " ", "%20"))
t0 := A_TickCount
while (WB.ReadyState != 4 || WB.Busy) {
    if (A_TickCount - t0 > 10000)
        break
    Sleep 20
}
ok := false
try ok := IsObject(WB.document.getElementById("cmd"))
if !ok {
    MsgBox("The menu page could not be loaded.`n`n" UI_FILE, "YAMA")
    ExitApp
}

OnMessage(0x100, PageKeys)     ; WM_KEYDOWN
OnMessage(0x101, PageKeys)     ; WM_KEYUP
BuildOverlay()
OnExit(CleanExit)
RegisterHotkeys()
PushState()
SetTimer(PollCmd, 30)
SetTimer(PushState, 500)
SetTimer(() => CheckUpdate(false), -4000)   ; once, a few seconds after start
SetTimer(AutoCheck, 1800000)                 ; then every 30 minutes

; ------------------------------- page <-> script -----------------------------
Doc() {
    return WB.document
}

; commands the page sends: one per line in the hidden "cmd" box
PollCmd() {
    static busy := false
    if busy
        return
    busy := true
    try {
        el := Doc().getElementById("cmd")
        v := el.value
        if (v != "") {
            el.value := ""
            for line in StrSplit(v, "`n")
                if (line != "")
                    HandleCmd(line)
        }
    }
    busy := false
}

HandleCmd(line) {
    global optHide, optMulti, optOverlay, optMapIn, USER_NAME, USER_ID, USER_AVATAR, SUMMARY, WIZ_DONE, ORN_CUSTOM
    p := StrSplit(line, "|")
    c := p[1]
    if (c = "login" && p.Length >= 4) {
        USER_NAME := Trim(p[2])
        USER_ID := RegExReplace(p[3], "\D")
        if (p[4] = "1") {
            IniWrite(USER_NAME, INI, "user", "name")
            IniWrite(USER_ID, INI, "user", "id")
        } else
            ForgetUser()
        PushState()
        return
    }
    if (c = "logout") {
        USER_NAME := ""
        USER_ID := ""
        USER_AVATAR := ""
        ForgetUser()
        PushState()
        return
    }
    if (USER_NAME = "" && c != "drag" && c != "hide" && c != "exit")
        return                               ; nothing else until you log in
    if (c = "avatar") {
        url := Trim(SubStr(line, 8))                    ; everything after "avatar|"
        if (url = "") {
            USER_AVATAR := ""
            try IniDelete(INI, "user", "avatar")
        } else if (StrLen(url) <= 300 && RegExMatch(url, "i)^https://[^\s`"'<>|]+\.(png|jpe?g|gif)(\?[^\s`"'<>|]*)?$")) {
            USER_AVATAR := url
            IniWrite(url, INI, "user", "avatar")
        }
        PushState()
        return
    }
    if (c = "orn") {
        url := Trim(SubStr(line, 5))                     ; everything after "orn|"
        if (url = "") {
            ORN_CUSTOM := ""
            try IniDelete(INI, "options", "ornament_custom")
        } else if (StrLen(url) <= 500 && RegExMatch(url, "i)^https?://[^\s`"'<>|]+$")) {
            ORN_CUSTOM := url
            IniWrite(url, INI, "options", "ornament_custom")
        }
        PushState()
        return
    }
    if (c = "accent" && p.Length >= 3) {
        SetAccent(p[2], p[3])
        PushState()
        return
    }
    if (c = "price" && p.Length >= 3) {
        SetPrices(p[2], p[3], p.Length >= 4 ? p[4] : "")
        PushState()
        return
    }
    if (c = "check") {
        SetTimer(() => CheckUpdate(true), -10)
        return
    }
    if (c = "update") {
        SetTimer(DoUpdate, -10)
        return
    }
    if (c = "sumok") {
        SUMMARY := "null"
        PushState()
        return
    }
    if (c = "wizdone" || c = "wizagain") {
        WIZ_DONE := (c = "wizdone")
        IniWrite(WIZ_DONE ? 1 : 0, INI, "user", "wizard")
        PushState()
        return
    }
    if (c = "drag") {
        if GetKeyState("LButton", "P")
            PostMessage(0xA1, 2, 0, , "ahk_id " G.Hwnd)
    } else if (c = "hide") {
        G.Hide()
    } else if (c = "start" && p.Length >= 4 && BOTS.Has(p[2])) {
        StartBot(BOTS[p[2]], Integer(p[3]), Integer(p[4]))
    } else if (c = "stop" && p.Length >= 2 && BOTS.Has(p[2])) {
        StopBot(BOTS[p[2]])
    } else if (c = "pref" && p.Length >= 4 && BOTS.Has(p[2])) {
        b := BOTS[p[2]]
        b.sel := Integer(p[3])
        b.tgOn := Integer(p[4])
        IniWrite(b.sel, INI, "prefs", b.id "_sel")
        IniWrite(b.tgOn, INI, "prefs", b.id "_tg")
    } else if (c = "stopall") {
        StopAll()
    } else if (c = "opt" && p.Length >= 2) {
        if (p[2] = "hide") {
            optHide := !optHide
            IniWrite(optHide ? 1 : 0, INI, "options", "hide")
        } else if (p[2] = "overlay") {
            optOverlay := !optOverlay
            IniWrite(optOverlay ? 1 : 0, INI, "options", "overlay")
        } else if (p[2] = "mapin") {
            optMapIn := !optMapIn
            IniWrite(optMapIn ? 1 : 0, INI, "options", "mapin")
        } else {
            optMulti := !optMulti
            IniWrite(optMulti ? 1 : 0, INI, "options", "multi")
        }
    } else if (c = "rebind" && p.Length >= 2 && HK.Has(p[2])) {
        Rebind(p[2])
    } else if (c = "resethk") {
        ResetHotkeys()
    } else if (c = "folder") {
        Run('explorer "' A_ScriptDir '\bots"')
    } else if (c = "open") {
        if optMapIn {
            SetTimer(ShowMap, -10)
            return
        }
        OpenOutside(OrnUrl())
    } else if (c = "mapclose") {
        HideMap()
    } else if (c = "mapback") {
        try {
            if MAPV.wv.CanGoBack
                MAPV.wv.GoBack()
        }
    } else if (c = "mapreload") {
        try MAPV.wv.Reload()
    } else if (c = "mapzoomin") {
        MapZoomStep(1)
    } else if (c = "mapzoomout") {
        MapZoomStep(-1)
    } else if (c = "mapzoomreset") {
        MapSetZoom(100)
    } else if (c = "mapext") {
        u := OrnUrl()
        try u := MAPV.wv.Source
        HideMap()
        OpenOutside(u)
    } else if (c = "copy") {
        A_Clipboard := OrnUrl()
    } else if (c = "exit") {
        ExitApp
    }
    PushState()
}

Q(s) {
    s := StrReplace(s, "\", "\\")
    s := StrReplace(s, '"', '\"')
    s := StrReplace(s, "`r", "")
    s := StrReplace(s, "`n", "\n")
    s := StrReplace(s, "`t", " ")
    return '"' s '"'
}

LogPush(id, msg) {
    global PENDING_LOG
    msg := StrReplace(StrReplace(msg, "`n", " "), "`r", "")
    PENDING_LOG .= (PENDING_LOG = "" ? "" : "`n") id "|" msg
}

; sends everything the page shows, twice a second
PushState() {
    global PENDING_LOG
    static busy := false
    if busy
        return
    busy := true
    try {
        bj := ""
        for id in BOT_ORDER {
            b := BOTS[id]
            if (b.pid && !ProcessExist(b.pid)) {
                b.pid := 0
                LogPush(id, "The bot closed")
                MakeSummary(b, b.rt)
            }
            on := 0
            rt := 0
            stj := ""
            b.on := 0
            if b.pid {
                st := ReadStats(id)
                b.st := st
                on := (st.Has("active") && st["active"] = "0") ? 2 : 1
                rt := (A_TickCount - b.start) // 1000
                b.on := on
                b.rt := rt
                MakeLogs(b, st)
                for k, v in st
                    if (k != "active")
                        stj .= (stj = "" ? "" : ",") Q(k) ":" Q(v)
            }
            bj .= (bj = "" ? "" : ",") Q(id) ':{"on":' on ',"rt":' rt ',"st":{' stj '}}'
        }
        pj := ""
        for id in BOT_ORDER {
            b := BOTS[id]
            pj .= (pj = "" ? "" : ",") Q(id) ':{"sel":' b.sel ',"tg":' b.tgOn '}'
        }
        hj := ""
        for k in HK_ORDER
            hj .= (hj = "" ? "" : ",") Q(k) ":" Q(HkName(HK[k]))
        uj := (USER_NAME = "") ? "null" : '{"name":' Q(USER_NAME) ',"id":' Q(USER_ID) ',"avatar":' Q(USER_AVATAR) '}'
        js := '{"screen":' Q(A_ScreenWidth "x" A_ScreenHeight)
            . ',"user":' uj
            . ',"dir":' Q(A_ScriptDir "\bots")
            . ',"bots":{' bj '}'
            . ',"prefs":{' pj '}'
            . ',"hk":{' hj '}'
            . ',"capture":' Q(CAPTURE)
            . ',"hkmsg":' Q(HKMSG) ',"hkmsgKey":' Q(HKMSG_KEY)
            . ',"opts":{"hide":' (optHide ? 1 : 0) ',"multi":' (optMulti ? 1 : 0) ',"overlay":' (optOverlay ? 1 : 0) '}'
            . ',"ver":' Q(YAMA_VERSION)
            . ',"map":{"on":' (MAPV.on ? 1 : 0) ',"inside":' (optMapIn ? 1 : 0) ',"err":' Q(MAPV.err) ',"url":' Q(MAPV.url) ',"zoom":' MAP_ZOOM '}'
            . ',"orn":{"url":' Q(OrnUrl()) ',"custom":' Q(ORN_CUSTOM) ',"base":' Q(ORN_URL) '}'
            . ',"accent":{"a":' Q(ACC_A) ',"b":' Q(ACC_B) '}'
            . ',"price":{"pay":' PRICE_PAY ',"bud":' PRICE_BUD ',"opay":' PRICE_OPAY '}'
            . ',"wizard":' (WIZ_DONE ? 0 : 1)
            . ',"summary":' SUMMARY
            . ',"upd":' UpdJson() '}'
        UpdateOverlay()
        d := Doc()
        d.getElementById("in").value := js
        if (PENDING_LOG != "") {
            l := d.getElementById("inlog")
            l.value := (l.value = "" ? "" : l.value "`n") PENDING_LOG
            PENDING_LOG := ""
        }
    }
    busy := false
}

; ------------------------------- live stats ----------------------------------
ReadStats(id) {
    m := Map()
    try {
        txt := FileRead(A_Temp "\yama_stats_" id ".txt", "UTF-8")
        for line in StrSplit(txt, "`n", "`r") {
            k := InStr(line, "=")
            if (k > 1)
                m[SubStr(line, 1, k - 1)] := SubStr(line, k + 1)
        }
    }
    return m
}

Num(m, k) {
    return (m.Has(k) && IsInteger(m[k])) ? Integer(m[k]) : 0
}

; turn changes in the stats into activity log lines
MakeLogs(b, cur) {
    if (cur.Count = 0)
        return
    prev := b.prev
    b.prev := cur
    if (prev.Count = 0)
        return
    id := b.id
    if (prev.Has("active") && cur.Has("active") && prev["active"] != cur["active"])
        LogPush(id, cur["active"] = "1" ? "Resumed" : "Paused")
    if (id = "weed" || id = "orange") {
        if (Num(cur, "trees") > Num(prev, "trees"))
            LogPush(id, (id = "weed" ? "Plant done  ·  " : "Tree done  ·  ") (cur.Has("run") ? cur["run"] : "") "  ·  " Num(cur, "leaves") (id = "weed" ? " leaves" : " oranges"))
        if (Num(cur, "jobs") > Num(prev, "jobs"))
            LogPush(id, "Job finished  ·  +$" FmtN(PayOf(id)) "  ·  " Num(cur, "jobs") (Num(cur, "jobs") = 1 ? " job" : " jobs") " done")
        s := cur.Has("state") ? cur["state"] : ""
        if (s != "" && s != "-" && (!prev.Has("state") || prev["state"] != s))
            LogPush(id, "Now: " s)
    } else if (id = "cleaner") {
        if (Num(cur, "panes") > Num(prev, "panes"))
            LogPush(id, "Pane cleaned  ·  " Num(cur, "panes") " total")
        s := cur.Has("state") ? cur["state"] : ""
        if (s != "" && (!prev.Has("state") || prev["state"] != s))
            LogPush(id, s)
    } else if (id = "fishing") {
        if (Num(cur, "catches") > Num(prev, "catches"))
            LogPush(id, "Fish caught  ·  " Num(cur, "catches") " total")
        if (Num(cur, "breaks") > Num(prev, "breaks"))
            LogPush(id, "Short break with a camera move")
    } else if (id = "afk") {
        if (Num(cur, "moves") > Num(prev, "moves"))
            LogPush(id, "Camera moved  ·  " Num(cur, "moves") " total")
    }
}

; ------------------------------- running the bots ----------------------------
IsRunning(b) {
    return b.pid && ProcessExist(b.pid)
}

StartBot(b, sel, tgOn) {
    if IsRunning(b)
        return
    path := A_ScriptDir "\" b.script
    if !FileExist(path) {
        LogPush(b.id, "Missing file: " b.script)
        return
    }
    if !optMulti {
        for id in BOT_ORDER {
            o := BOTS[id]
            if (o != b && IsRunning(o))
                StopBot(o)
        }
    }
    a := "start"
    if b.sl
        a .= " " sel
    if b.tg
        a .= " " tgOn
    try FileDelete(A_Temp "\yama_stats_" b.id ".txt")
    SplitPath(path, , &dir)
    pid := 0
    try {
        Run('"' A_AhkPath '" "' path '" ' a, dir, , &pid)
    } catch as e {
        LogPush(b.id, "Could not start: " e.Message)
        return
    }
    b.pid := pid
    b.start := A_TickCount
    b.prev := Map()
    LogPush(b.id, "Bot started")
    if optHide
        G.Hide()
}

StopBot(b, quiet := false) {
    if !b.pid
        return
    st := ReadStats(b.id)
    if (st.Count > 0)
        b.st := st
    rt := (A_TickCount - b.start) // 1000
    pid := b.pid
    b.pid := 0
    if ProcessExist(pid) {
        DetectHiddenWindows true
        ; ask the bot to exit properly (so it lets go of the mouse), then force it if it ignores us
        try PostMessage(0x0111, 65405, 0, , "ahk_pid " pid " ahk_class AutoHotkey")
        t := A_TickCount
        while (ProcessExist(pid) && A_TickCount - t < 1500)
            Sleep 50
        if ProcessExist(pid)
            try ProcessClose(pid)
    }
    ; never leave a mouse button held down
    DllCall("mouse_event", "UInt", 0x0004, "Int", 0, "Int", 0, "UInt", 0, "UPtr", 0)
    DllCall("mouse_event", "UInt", 0x0010, "Int", 0, "Int", 0, "UInt", 0, "UPtr", 0)
    LogPush(b.id, "Stopped")
    if !quiet
        MakeSummary(b, rt)
}

StopAll() {
    for id in BOT_ORDER
        if BOTS[id].pid
            StopBot(BOTS[id])
    PushState()
}

CleanExit(*) {
    for id in BOT_ORDER
        if BOTS[id].pid
            StopBot(BOTS[id], true)
}

ToggleMenu() {
    if DllCall("IsWindowVisible", "Ptr", G.Hwnd)
        G.Hide()
    else {
        G.Show()
        PushState()
    }
}

; ------------------------------- changeable hotkeys --------------------------
; "^+End" -> "Ctrl + Shift + End"
HkName(h) {
    n := ""
    loop {
        c := SubStr(h, 1, 1)
        if (StrLen(h) <= 1)
            break
        if (c = "^")
            n .= "Ctrl + "
        else if (c = "!")
            n .= "Alt + "
        else if (c = "+")
            n .= "Shift + "
        else if (c = "#")
            n .= "Win + "
        else
            break
        h := SubStr(h, 2)
    }
    return n StrUpper(SubStr(h, 1, 1)) SubStr(h, 2)
}

RegisterHotkeys() {
    for k in HK_ORDER {
        try {
            Hotkey(HK[k], HK_FN[k], "On")
        } catch {
            HK[k] := HK_DEF[k]
            try Hotkey(HK[k], HK_FN[k], "On")
        }
    }
}

AllHotkeysOff() {
    for k in HK_ORDER
        try Hotkey(HK[k], "Off")
}

ShowHkMsg(key, msg) {
    global HKMSG, HKMSG_KEY
    HKMSG := msg
    HKMSG_KEY := key
    SetTimer(ClearHkMsg, -1300)
}

ClearHkMsg() {
    global HKMSG, HKMSG_KEY
    HKMSG := ""
    HKMSG_KEY := ""
    PushState()
}

; the page asked to change a hotkey: wait for the new key (with Ctrl / Alt / Shift / Win if wanted). Esc cancels.
Rebind(key) {
    global CAPTURE
    if (CAPTURE != "")
        return
    CAPTURE := key
    PushState()
    AllHotkeysOff()                       ; so the old key does not fire while you choose
    ih := InputHook("L0 T8")
    ih.KeyOpt("{All}", "E")
    ih.KeyOpt("{LCtrl}{RCtrl}{LShift}{RShift}{LAlt}{RAlt}{LWin}{RWin}", "-E")   ; wait for the real key
    ih.Start()
    ih.Wait()

    newH := ""
    if (ih.EndReason = "EndKey" && ih.EndKey != "Escape") {
        m := ih.EndMods
        p := ""
        if InStr(m, "^")
            p .= "^"
        if InStr(m, "!")
            p .= "!"
        if InStr(m, "+")
            p .= "+"
        if InStr(m, "#")
            p .= "#"
        newH := p ih.EndKey
    }

    problem := ""
    if (newH != "") {
        for k in HK_ORDER
            if (k != key && HK[k] = newH)
                problem := "Already used"
        if (problem = "") {
            ok := true
            try Hotkey(newH, HK_FN[key], "Off")   ; is it a key AutoHotkey can use?
            catch
                ok := false
            if ok {
                HK[key] := newH
                IniWrite(newH, INI, "hotkeys", key)
            } else
                problem := "Can't use that key"
        }
    }
    RegisterHotkeys()
    CAPTURE := ""
    if (problem != "")
        ShowHkMsg(key, problem)
    PushState()
}

ResetHotkeys() {
    if (CAPTURE != "")
        return
    AllHotkeysOff()
    for k in HK_ORDER
        HK[k] := HK_DEF[k]
    try IniDelete(INI, "hotkeys")
    RegisterHotkeys()
    PushState()
}

; ------------------------------- status overlay (top left) -------------------
; A small box that shows the bots that are running. It lets clicks pass through
; and never takes focus. Turn it off in Settings. No green in it, so the weed
; bot can never mistake it for a leaf.
BuildOverlay() {
    global OV
    OV := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +E0x08000000 -DPIScale", "YAMA status")
    OV.BackColor := "121112"
    OV.MarginX := 0
    OV.MarginY := 0
    OV.SetFont("s8 c6E6E70", "Segoe UI")
    OV.Add("Text", "x14 y8 w200 h14 BackgroundTrans", "Y A M A")
    loop 5 {
        y := 26 + (A_Index - 1) * 42
        r := {}
        OV.SetFont("s10 bold cFFFFFF", "Segoe UI")
        r.name := OV.Add("Text", "x14 y" y " w170 h18 BackgroundTrans")
        OV.SetFont("s9 norm c" ACC_B, "Segoe UI")
        r.state := OV.Add("Text", "x180 y" y + 1 " w106 h16 Right BackgroundTrans")
        OV.SetFont("s9 norm cA9A9AB", "Segoe UI")
        r.info := OV.Add("Text", "x14 y" y + 19 " w272 h16 BackgroundTrans")
        OV_ROWS.Push(r)
    }
}

FmtN(v) {
    n := IsInteger(v) ? Integer(v) : 0
    s := String(Abs(n))
    out := ""
    while (StrLen(s) > 3) {
        out := "," SubStr(s, -3) out
        s := SubStr(s, 1, StrLen(s) - 3)
    }
    return (n < 0 ? "-" : "") s out
}

FmtT(sec) {
    return Format("{:02}:{:02}:{:02}", sec // 3600, Mod(sec // 60, 60), Mod(sec, 60))
}

BotInfo(id, st) {
    g(k) => st.Has(k) ? st[k] : 0
    if (id = "weed")
        return "Plant " (st.Has("run") ? st["run"] : "-") "  ·  Jobs " FmtN(g("jobs")) "  ·  $" FmtN(Num(st, "jobs") * PRICE_PAY)
    if (id = "orange")
        return "Tree " (st.Has("run") ? st["run"] : "-") "  ·  Jobs " FmtN(g("jobs")) "  ·  $" FmtN(Num(st, "jobs") * PRICE_OPAY)
    if (id = "cleaner")
        return "Panes cleaned " FmtN(g("panes"))
    if (id = "fishing")
        return "Fish " FmtN(g("catches")) "   ·   Breaks " FmtN(g("breaks"))
    if (id = "afk")
        return "Camera moves " FmtN(g("moves"))
    return ""
}

ShowRow(r, vis) {
    r.name.Visible := vis
    r.state.Visible := vis
    r.info.Visible := vis
}

UpdateOverlay() {
    static lastH := -1
    if !IsObject(OV)
        return
    list := []
    if optOverlay {
        for id in BOT_ORDER {
            b := BOTS[id]
            if (b.pid && b.on)
                list.Push(b)
        }
    }
    if (list.Length = 0) {
        if (lastH != 0) {
            OV.Hide()
            lastH := 0
        }
        return
    }
    for i, r in OV_ROWS {
        if (i <= list.Length) {
            b := list[i]
            paused := (b.on = 2)
            nm := BOT_NAMES[b.id]
            if (r.name.Text != nm)
                r.name.Text := nm
            stt := (paused ? "Paused" : "Running") "  " FmtT(b.rt)
            col := paused ? "FFB74D" : ACC_B
            if (r.state.Text != stt || !r.HasOwnProp("col") || r.col != col) {
                r.state.SetFont("c" col)
                r.state.Text := stt
                r.col := col
            }
            inf := BotInfo(b.id, b.st)
            if (r.info.Text != inf)
                r.info.Text := inf
            ShowRow(r, true)
        } else
            ShowRow(r, false)
    }
    h := 26 + list.Length * 42 + 2
    if (h != lastH) {
        OV.Show("x10 y10 w300 h" h " NoActivate")
        WinSetTransparent(225, OV)
        WinSetRegion("0-0 w300 h" h " R14-14", OV)
        lastH := h
    }
}

; ------------------------------- keys inside the page ------------------------
; The web control inside an AutoHotkey window does not get Tab, Enter, Backspace,
; Delete or the arrow keys by itself. Hand them to it so the login boxes work.
PageKeys(wParam, lParam, nMsg, hWnd) {
    static keys := Map(8, 1, 9, 1, 13, 1, 35, 1, 36, 1, 37, 1, 38, 1, 39, 1, 40, 1, 46, 1)
    static ctrlKeys := Map(65, 1, 67, 1, 86, 1, 88, 1, 89, 1, 90, 1)      ; Ctrl + A, C, V, X, Y, Z
    if !(keys.Has(wParam) || (ctrlKeys.Has(wParam) && GetKeyState("Ctrl")))
        return
    try {
        if (WinGetClass("ahk_id " hWnd) != "Internet Explorer_Server")
            return
        pipa := ComObjQuery(WB, "{00000117-0000-0000-C000-000000000046}")   ; IOleInPlaceActiveObject
        msg := Buffer(A_PtrSize = 8 ? 48 : 28, 0)
        NumPut("Ptr", hWnd, msg, 0)
        NumPut("UInt", nMsg, msg, A_PtrSize)
        NumPut("UPtr", wParam, msg, A_PtrSize * 2)
        NumPut("Ptr", lParam, msg, A_PtrSize * 3)
        r := ComCall(5, pipa, "Ptr", msg, "Int")                              ; TranslateAccelerator
        if (r = 0)
            return 0
    }
}

; ------------------------------- accent color --------------------------------
SetAccent(a, b) {
    global ACC_A, ACC_B
    if !(RegExMatch(a, "^[0-9A-Fa-f]{6}$") && RegExMatch(b, "^[0-9A-Fa-f]{6}$"))
        return
    ACC_A := a
    ACC_B := b
    IniWrite(a, INI, "options", "accent")
    IniWrite(b, INI, "options", "accent2")
}

; ------------------------------- earnings ------------------------------------
; Your own numbers (Settings) win. Without them, the numbers from the update file, then the defaults.
PriceOf(key) {
    r := IniRead(INI, "remote", key, PRICE_DEF[key])
    v := IniRead(INI, "earn", key, r)
    return IsInteger(v) ? Integer(v) : PRICE_DEF[key]
}

LoadPrices() {
    global PRICE_PAY, PRICE_BUD, PRICE_OPAY
    PRICE_PAY := PriceOf("weed_pay")
    PRICE_BUD := PriceOf("weed_bud")
    PRICE_OPAY := PriceOf("orange_pay")
}

SetPrice(key, v) {
    if !IsInteger(v)
        return
    r := IniRead(INI, "remote", key, PRICE_DEF[key])
    if (Integer(v) = Integer(r)) {
        try IniDelete(INI, "earn", key)
    } else {
        IniWrite(Integer(v), INI, "earn", key)
    }
}

SetPrices(p, b, o := "") {
    SetPrice("weed_pay", p)
    SetPrice("weed_bud", b)
    if (o != "")
        SetPrice("orange_pay", o)
    LoadPrices()
}

; $ per finished job for a bot (0 = this bot earns nothing we know of)
PayOf(id) {
    return (id = "weed") ? PRICE_PAY : ((id = "orange") ? PRICE_OPAY : 0)
}

; ------------------------------- session summary -----------------------------
; Shown in the menu when a bot stops, and saved in yama_history.csv
MakeSummary(b, rt) {
    global SUMMARY, SUM_ID
    if (rt < 20)
        return
    st := b.st
    items := []
    earned := 0
    jobs := Num(st, "jobs")
    earned := jobs * PayOf(b.id)
    if (b.id = "weed") {
        items.Push(["Jobs done", FmtN(jobs)], ["Plants", FmtN(Num(st, "trees"))], ["Leaves", FmtN(Num(st, "leaves"))], ["Marijuana bud", FmtN(jobs * PRICE_BUD)])
    } else if (b.id = "orange") {
        items.Push(["Jobs done", FmtN(jobs)], ["Trees", FmtN(Num(st, "trees"))], ["Oranges", FmtN(Num(st, "leaves"))])
    } else if (b.id = "cleaner")
        items.Push(["Panes cleaned", FmtN(Num(st, "panes"))])
    else if (b.id = "fishing")
        items.Push(["Fish caught", FmtN(Num(st, "catches"))], ["Breaks", FmtN(Num(st, "breaks"))])
    else if (b.id = "afk")
        items.Push(["Camera moves", FmtN(Num(st, "moves"))])

    try FileAppend(FormatTime(, "yyyy-MM-dd") "," b.id "," rt "," jobs "," Num(st, "leaves") "," earned "`n", HISTORY, "UTF-8")

    ij := ""
    for it in items
        ij .= (ij = "" ? "" : ",") "[" Q(it[1]) "," Q(it[2]) "]"
    bars := ""
    if (PayOf(b.id) > 0) {
        totals := Map()
        try {
            loop read HISTORY {
                f := StrSplit(A_LoopReadLine, ",")
                if (f.Length >= 6 && f[2] = b.id && IsInteger(f[6]))
                    totals[f[1]] := (totals.Has(f[1]) ? totals[f[1]] : 0) + Integer(f[6])
            }
        }
        loop 7 {
            i := 7 - A_Index
            d := DateAdd(A_Now, -i, "Days")
            k := FormatTime(d, "yyyy-MM-dd")
            lbl := (i = 0) ? "Today" : FormatTime(d, "ddd")
            bars .= (bars = "" ? "" : ",") "[" Q(lbl) "," (totals.Has(k) ? totals[k] : 0) "]"
        }
    }
    SUM_ID += 1
    SUMMARY := '{"id":' SUM_ID ',"bot":' Q(b.id) ',"name":' Q(BOT_NAMES[b.id]) ',"time":' Q(FmtT(rt))
        . ',"items":[' ij '],"earned":' earned ',"bars":[' bars ']}'
}

; ------------------------------- remote updates ------------------------------
UpdatesReady() {
    return (UPDATE_BASE != "" && !InStr(UPDATE_BASE, "USERNAME"))
}

UpdJson() {
    nj := ""
    for n in UPD.notes
        nj .= (nj = "" ? "" : ",") Q(n)
    return '{"state":' Q(UPD.state) ',"ver":' Q(UPD.ver) ',"pct":' UPD.pct ',"msg":' Q(UPD.msg) ',"notes":[' nj ']}'
}

VerNewer(a, b) {
    pa := StrSplit(a, ".")
    pb := StrSplit(b, ".")
    loop Max(pa.Length, pb.Length) {
        x := (A_Index <= pa.Length && IsInteger(pa[A_Index])) ? Integer(pa[A_Index]) : 0
        y := (A_Index <= pb.Length && IsInteger(pb[A_Index])) ? Integer(pb[A_Index]) : 0
        if (x != y)
            return x > y
    }
    return false
}

SectionValues(file, sec) {
    out := []
    try txt := IniRead(file, sec)
    catch
        return out
    for line in StrSplit(txt, "`n", "`r") {
        k := InStr(line, "=")
        v := k ? Trim(SubStr(line, k + 1)) : ""
        if (v != "")
            out.Push(v)
    }
    return out
}

AutoCheck() {
    CheckUpdate(false)
}

ResetUpdMsg() {
    if (UPD.state = "uptodate" || UPD.state = "checkfail" || UPD.state = "off") {
        UPD.state := "none"
        PushState()
    }
}

; Reads version.ini online. It also brings a new Ornament Finder link and job prices.
CheckUpdate(manual) {
    global ORN_URL
    if (UPD.state = "downloading" || UPD.state = "installing")
        return
    if !UpdatesReady() {
        if manual {
            UPD.state := "off"
            PushState()
            SetTimer(ResetUpdMsg, -3000)
        }
        return
    }
    if manual {
        UPD.state := "checking"
        PushState()
    }
    tmp := A_Temp "\yama_version.ini"
    try FileDelete(tmp)
    try {
        Download(UPDATE_BASE "version.ini?t=" A_Now A_TickCount, tmp)
    } catch {
        if manual {
            UPD.state := "checkfail"
            PushState()
            SetTimer(ResetUpdMsg, -3000)
        }
        return
    }
    ver := IniRead(tmp, "yama", "version", "")
    if (ver = "") {
        if manual {
            UPD.state := "checkfail"
            PushState()
            SetTimer(ResetUpdMsg, -3000)
        }
        return
    }
    orn := IniRead(tmp, "yama", "ornament", "")
    if (orn != "" && orn != ORN_URL) {
        ORN_URL := orn
        IniWrite(orn, INI, "remote", "ornament")
    }
    for key in ["weed_pay", "weed_bud", "orange_pay"] {
        rv := IniRead(tmp, "prices", key, "")
        if IsInteger(rv)
            IniWrite(rv, INI, "remote", key)
    }
    LoadPrices()

    if VerNewer(ver, YAMA_VERSION) {
        UPD.state := "available"
        UPD.ver := ver
        UPD.notes := SectionValues(tmp, "notes")
        UPD.files := SectionValues(tmp, "files")
        UPD.pct := 0
        UPD.msg := ""
    } else if manual {
        UPD.state := "uptodate"
        SetTimer(ResetUpdMsg, -3000)
    }
    PushState()
}

UpdFail(msg) {
    UPD.state := "failed"
    UPD.msg := msg
    PushState()
}

; Downloads every file first, then replaces them and starts YAMA again.
; Your settings, login, history and the bots' own settings are never touched.
DoUpdate() {
    if (UPD.state != "available" && UPD.state != "failed")
        return
    files := UPD.files
    if (files.Length = 0)
        return UpdFail("The update has no file list.")
    tmpDir := A_Temp "\yama_update"
    try DirDelete(tmpDir, true)
    UPD.state := "downloading"
    n := files.Length
    for i, f in files {
        f := Trim(StrReplace(f, "\", "/"), "/ ")
        if (f = "" || InStr(f, "..") || InStr(f, ":"))
            return UpdFail("Bad file name in the update: " f)
        loc := StrReplace(f, "/", "\")
        dst := tmpDir "\" loc
        SplitPath(dst, , &dir)
        DirCreate(dir)
        UPD.pct := Round((i - 1) * 100 / n)
        UPD.msg := "Downloading " i " of " n
        PushState()
        Sleep 15
        try {
            Download(UPDATE_BASE StrReplace(f, " ", "%20") "?t=" A_TickCount, dst)
        } catch {
            return UpdFail("Could not download " f ". Try again later.")
        }
        if (!FileExist(dst) || FileGetSize(dst) = 0)
            return UpdFail("Could not download " f ". Try again later.")
    }
    UPD.state := "installing"
    UPD.pct := 100
    UPD.msg := "Installing"
    PushState()
    Sleep 200
    for id in BOT_ORDER
        if BOTS[id].pid
            StopBot(BOTS[id], true)
    for f in files {
        loc := StrReplace(Trim(StrReplace(f, "\", "/"), "/ "), "/", "\")
        dst := A_ScriptDir "\" loc
        SplitPath(dst, , &dir)
        try {
            DirCreate(dir)
            FileCopy(tmpDir "\" loc, dst, 1)
        } catch {
            return UpdFail("Could not replace " loc ". Close other programs and try again.")
        }
    }
    try DirDelete(tmpDir, true)
    Run('"' A_AhkPath '" "' A_ScriptFullPath '"', A_ScriptDir)
    ExitApp
}

; forget the saved name and ID (keeps "setup guide done")
ForgetUser() {
    try IniDelete(INI, "user", "name")
    try IniDelete(INI, "user", "id")
    try IniDelete(INI, "user", "avatar")
}

; the Ornament Finder link: your own one if you set it, otherwise the one from the update file
OrnUrl() {
    return (ORN_CUSTOM != "") ? ORN_CUSTOM : ORN_URL
}

; ------------------------------- Ornament map inside YAMA --------------------
OpenOutside(url) {
    try Run(url)
    catch
        MsgBox("Could not open the browser.`n`n" url, "YAMA")
    if optHide
        G.Hide()
}

; Shows the map over the whole YAMA window, under a 44 px bar drawn by the menu page.
; Uses Microsoft Edge WebView2. If that is missing, the map opens in your browser.
ShowMap() {
    global MAPV
    url := OrnUrl()
    MAPV.on := true
    MAPV.err := ""
    PushState()
    try {
        if !MAPV.ctl {
            MAPV.gui := Gui("-Caption +Parent" G.Hwnd " -DPIScale")
            MAPV.gui.BackColor := "121112"
            MAPV.gui.Show("x0 y44 w" GW " h" (GH - 44) " NoActivate")
            dir := EnvGet("LOCALAPPDATA") "\YAMA\WebView2"
            DirCreate(dir)
            MAPV.ctl := WebView2.CreateControllerAsync(MAPV.gui.Hwnd, 0, dir).await2(20000)
            MAPV.wv := MAPV.ctl.CoreWebView2
            MAPV.nwr := MAPV.wv.NewWindowRequested(MapNewWindow)    ; links that open a new tab stay here
            try MAPV.ctl.ZoomFactor := MAP_ZOOM / 100
            try MAPV.zch := MAPV.ctl.ZoomFactorChanged(MapZoomChanged)   ; Ctrl+wheel inside the map
            MAPV.url := ""
        } else {
            MAPV.gui.Show("NoActivate")
        }
        ; keep the map above the menu page (HWND_TOP, no resize of what we set)
        DllCall("SetWindowPos", "Ptr", MAPV.gui.Hwnd, "Ptr", 0, "Int", 0, "Int", 44, "Int", GW, "Int", GH - 44, "UInt", 0x0050)
        if (MAPV.url != url) {
            MAPV.wv.Navigate(url)
            MAPV.url := url
        }
    } catch as e {
        MAPV.on := false
        MAPV.err := "The map could not open inside YAMA (Microsoft Edge WebView2 is missing or blocked), so it opened in your browser."
        try MAPV.gui.Hide()
        MAPV.ctl := ""
        MAPV.wv := ""
        PushState()
        OpenOutside(url)
        return
    }
    PushState()
}

HideMap() {
    global MAPV
    MAPV.on := false
    try MAPV.gui.Hide()
    PushState()
}

; ---- map zoom ----
MapZoomStep(dir) {
    global MAP_ZOOMS, MAP_ZOOM
    cur := MAP_ZOOM
    if (dir > 0) {
        for z in MAP_ZOOMS
            if (z > cur + 0.5)
                return MapSetZoom(z)
        return MapSetZoom(MAP_ZOOMS[MAP_ZOOMS.Length])
    }
    i := MAP_ZOOMS.Length
    while (i >= 1) {
        if (MAP_ZOOMS[i] < cur - 0.5)
            return MapSetZoom(MAP_ZOOMS[i])
        i--
    }
    return MapSetZoom(MAP_ZOOMS[1])
}

MapSetZoom(z) {
    global MAP_ZOOM, MAPV
    MAP_ZOOM := Round(z)
    try IniWrite(MAP_ZOOM, INI, "options", "mapzoom")
    try MAPV.ctl.ZoomFactor := MAP_ZOOM / 100
    PushState()
}

MapZoomChanged(sender, args) {
    global MAP_ZOOM
    z := MAP_ZOOM
    try z := Round(sender.ZoomFactor * 100)
    if (z = MAP_ZOOM)
        return
    MAP_ZOOM := z
    SetTimer(MapZoomSave, -300)
}

MapZoomSave() {
    try IniWrite(MAP_ZOOM, INI, "options", "mapzoom")
    PushState()
}

MapNewWindow(wv2, arg) {
    deferral := arg.GetDeferral()
    arg.NewWindow := wv2
    deferral.Complete()
}
