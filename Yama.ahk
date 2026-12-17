#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
#Include *i lib\WebView2\WebView2.ahk       ; Edge view for the Ornament map (optional: YAMA works without it)
#Warn VarUnset, Off                          ; no warning box if that library is missing
SetWorkingDir A_ScriptDir
CoordMode "Mouse", "Screen"

;==============================================================================
;   Y A M A  3.3  -  one menu for all your bots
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

YAMA_VERSION := "3.3"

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
        , wdSig: "", wdT: 0, ypause: false, lastCnt: 0, lastSel: 0, lastTg: 0, restarting: false
        , sel: Integer(IniRead(INI, "prefs", id "_sel", 0)), tgOn: Integer(IniRead(INI, "prefs", id "_tg", -1))}
}
NewBot("weed",    "bots\weed_bot.ahk",                     true,  true)     ; toggle = auto accept job
NewBot("orange",  "bots\orange_bot.ahk",                   true,  true)
NewBot("cleaner", "bots\window_cleaner\WindowCleaner.ahk", true,  false)
NewBot("fishing", "bots\auto_fishing.ahk",                 true,  false)    ; slider = click speed
; Auto Fishing has two versions: Saleh (bots\auto_fishing.ahk) and Normal (bots\auto_fishing_normal.ahk)
FISH_VARIANT := (IniRead(INI, "prefs", "fishing_variant", "saleh") = "normal") ? "normal" : "saleh"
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
UPD := {state: "none", ver: "", notes: [], files: [], pct: 0, msg: "", base: ""}

; ---- 3.0: language, sounds, safety, Discord alerts, stop timer, statistics ----
LANG := (IniRead(INI, "options", "lang", "en") = "ar") ? "ar" : "en"
optSound := IniRead(INI, "options", "sound", "1") = "1"
optAutoPause := IniRead(INI, "options", "autopause", "1") = "1"
WATCH_MIN := 5                       ; watchdog: minutes with no progress before a restart (0 = off)
try WATCH_MIN := Integer(IniRead(INI, "options", "watchmin", "5"))
if !(WATCH_MIN = 0 || WATCH_MIN = 3 || WATCH_MIN = 5 || WATCH_MIN = 10)
    WATCH_MIN := 5
DC := {url: IniRead(INI, "discord", "url", "")
    , stop: IniRead(INI, "discord", "stop", "1") = "1"
    , hourly: IniRead(INI, "discord", "hourly", "0") = "1"
    , timer: IniRead(INI, "discord", "timer", "1") = "1"
    , msg: "", msgT: 0, reqs: [], lastHour: 0}
TMR := {mode: IniRead(INI, "timer", "mode", "off"), mins: 120, jobs: 30, at: IniRead(INI, "timer", "at", "04:00")
    , armed: false, t0: 0, endTs: "", count: 0, left: "", msg: ""}
try TMR.mins := Integer(IniRead(INI, "timer", "mins", "120"))
try TMR.jobs := Integer(IniRead(INI, "timer", "jobs", "30"))
if !(TMR.mode = "off" || TMR.mode = "time" || TMR.mode = "jobs" || TMR.mode = "clock")
    TMR.mode := "off"
APAUSE := {on: false, since: 0, back: 0}     ; YAMA paused the bots because the game is not in front
RESTARTING := 0                              ; bots the watchdog is restarting right now
NEWS := "null"                               ; "what's new" window after an update
NEWS_ID := 0
STATS := "null"                              ; Statistics page
STATS_RANGE := ""

; ---- 3.3: announcement from version.ini, start schedule ----
ANN := {id: IniRead(INI, "remote_news", "id", ""), type: IniRead(INI, "remote_news", "type", "info")
    , text: IniRead(INI, "remote_news", "text", ""), button: IniRead(INI, "remote_news", "button", "")
    , link: IniRead(INI, "remote_news", "link", "")}
ANN_ON := false                              ; the bar is on screen (the window is 40 px taller)
ANN_H := 40
SCHED_BOTS := ["fishing", "afk", "cleaner"]  ; bots that need nobody at the keyboard
SLIDER_DEF := Map("weed", 1, "orange", 1, "cleaner", 3, "fishing", 6, "afk", 1)
TOGGLE_DEF := Map("weed", 1, "orange", 1, "afk", 1)
SCHED := LoadSched()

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
; ---- each bot's own hotkeys (change them on the bot's page; the bot gets them when it starts) ----
COLLECTOR_KEYS := [["run", "^Up"], ["panic", "^Down"], ["faster", "^Right"], ["slower", "^Left"], ["grab", "^+Right"]
    , ["calib", "^+Left"], ["hud", "^+Up"], ["quit", "^+Down"], ["accept", "^+Enter"]]
BOT_KEYS := Map("weed", COLLECTOR_KEYS, "orange", COLLECTOR_KEYS
    , "cleaner", [["start", "F1"], ["stop", "F2"], ["speed", "F3"], ["wipe", "F4"], ["quit", "Esc"]]
    , "fishing", [["run", "F1"], ["test", "F3"], ["quit", "F4"]]
    , "afk", [["start", "Up"], ["stop", "Down"], ["faster", "PgUp"], ["slower", "PgDn"], ["menu", "F6"], ["quit", "F10"]])
CAPTURE := ""
HKMSG := ""
HKMSG_KEY := ""

PENDING_LOG := ""

; status overlay (top left)
BOT_NAMES := Map("weed", "Weed Collector", "orange", "Orange Collector", "cleaner", "Window Cleaner", "fishing", "Auto Fishing", "afk", "Anti-AFK")
OV := ""
OV_HEAD := ""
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
SetTimer(AutoCheck, 600000)                  ; then every 10 minutes (updates and announcements)
SetTimer(SafetyTick, 300)                    ; auto pause, watchdog, stop timer, hourly report
SetTimer(DiscordReap, 1000)                  ; finishes Discord messages in the background
ShowLocalNews()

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
    global LANG, optSound, optAutoPause, WATCH_MIN, STATS_RANGE, NEWS, FISH_VARIANT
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
    if (c = "fvar" && p.Length >= 2 && (p[2] = "saleh" || p[2] = "normal")) {
        if (!IsRunning(BOTS["fishing"]) && FISH_VARIANT != p[2]) {     ; change it only while the bot is stopped
            FISH_VARIANT := p[2]
            IniWrite(FISH_VARIANT, INI, "prefs", "fishing_variant")
            LogPush("fishing", "Version: " (FISH_VARIANT = "normal" ? "Normal" : "Saleh"))
        }
        PushState()
        return
    }
    if (c = "anndismiss") {
        IniWrite(ANN.id, INI, "options", "annseen")
        PushState()
        return
    }
    if (c = "annopen") {
        if (ANN.link = "map") {
            if optMapIn
                SetTimer(ShowMap, -10)
            else
                OpenOutside(OrnUrl())
        } else if RegExMatch(ANN.link, "i)^https?://\S+$")
            OpenOutside(ANN.link)
        return
    }
    if (c = "sched" && p.Length >= 2) {
        SchedCmd(p)
        PushState()
        return
    }
    if (c = "pricereset") {                 ; back to the prices from the update file
        try IniDelete(INI, "earn")
        LoadPrices()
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
        if WIZ_DONE
            IniWrite(YAMA_VERSION, INI, "options", "seenver")   ; a new member does not need "what's new"
        PushState()
        return
    }
    if (c = "newok") {
        NEWS := "null"
        IniWrite(YAMA_VERSION, INI, "options", "seenver")
        try IniDelete(INI, "whatsnew")
        try IniDelete(INI, "whatsnew_notes")
        PushState()
        return
    }
    if (c = "lang" && p.Length >= 2) {
        LANG := (p[2] = "ar") ? "ar" : "en"
        IniWrite(LANG, INI, "options", "lang")
        PushState()
        return
    }
    if (c = "stats") {
        STATS_RANGE := (p.Length >= 2 && (p[2] = "30" || p[2] = "all")) ? p[2] : "7"
        BuildStats()
        PushState()
        return
    }
    if (c = "statsreset") {
        try FileMove(HISTORY, HISTORY ".bak", 1)          ; kept as a backup, just in case
        BuildStats()
        PushState()
        return
    }
    if (c = "dc") {
        url := Trim(SubStr(line, 4))                       ; everything after "dc|"
        if (url = "") {
            DC.url := ""
            try IniDelete(INI, "discord", "url")
            DcMsg("")
        } else if DcValid(url) {
            DC.url := url
            IniWrite(url, INI, "discord", "url")
            DcMsg("saved")
        } else
            DcMsg("bad")
        PushState()
        return
    }
    if (c = "dcopt" && p.Length >= 2 && (p[2] = "stop" || p[2] = "hourly" || p[2] = "timer")) {
        k := p[2]
        DC.%k% := !DC.%k%
        IniWrite(DC.%k% ? 1 : 0, INI, "discord", k)
        PushState()
        return
    }
    if (c = "dctest") {
        if (DC.url = "")
            DcMsg("nourl")
        else {
            DcMsg("sending")
            DcSend("YAMA is connected", "Alerts from YAMA will show up in this channel.", AccentInt(), [], true)
        }
        PushState()
        return
    }
    if (c = "watch" && p.Length >= 2 && IsInteger(p[2])) {
        v := Integer(p[2])
        if (v = 0 || v = 3 || v = 5 || v = 10) {
            WATCH_MIN := v
            IniWrite(v, INI, "options", "watchmin")
            for id in BOT_ORDER
                BOTS[id].wdT := A_TickCount
        }
        PushState()
        return
    }
    if (c = "timer" && p.Length >= 2) {
        SetStopTimer(p[2], p.Length >= 3 ? Trim(p[3]) : "")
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
        } else if (p[2] = "autopause") {
            optAutoPause := !optAutoPause
            IniWrite(optAutoPause ? 1 : 0, INI, "options", "autopause")
        } else if (p[2] = "sound") {
            optSound := !optSound
            IniWrite(optSound ? 1 : 0, INI, "options", "sound")
            if optSound
                YamaSound("start")
        } else {
            optMulti := !optMulti
            IniWrite(optMulti ? 1 : 0, INI, "options", "multi")
        }
    } else if (c = "rebind" && p.Length >= 2 && (HK.Has(p[2]) || IsBotKey(p[2]))) {
        Rebind(p[2])
    } else if (c = "bkeyreset" && p.Length >= 2 && BOT_KEYS.Has(p[2])) {
        for d in BOT_KEYS[p[2]]
            try IniDelete(INI, "botkeys", p[2] "." d[1])
        if IsRunning(BOTS[p[2]])
            LogPush(p[2], "Default keys come back the next time you start the bot")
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
        AnnLayout()                       ; grow or shrink the window for the announcement bar
        bj := ""
        for id in BOT_ORDER {
            b := BOTS[id]
            if (b.pid && !ProcessExist(b.pid)) {
                b.pid := 0
                b.ypause := false
                LogPush(id, "The bot closed")
                MakeSummary(b, b.rt)
                YamaSound("alert")
                if DC.stop
                    DcSend(BOT_NAMES[id] " closed", "The bot stopped by itself after " FmtT(b.rt) ".", 0xFF6B6B, BotFields(b))
            }
            on := 0
            rt := 0
            stj := ""
            b.on := 0
            if b.pid {
                st := ReadStats(id)
                b.st := st
                on := (b.ypause || (st.Has("active") && st["active"] = "0")) ? 2 : 1
                rt := (A_TickCount - b.start) // 1000
                b.on := on
                b.rt := rt
                MakeLogs(b, st)
                for k, v in st
                    if (k != "active")
                        stj .= (stj = "" ? "" : ",") Q(k) ":" Q(v)
            }
            bj .= (bj = "" ? "" : ",") Q(id) ':{"on":' on ',"rt":' rt ',"yp":' (b.ypause ? 1 : 0) ',"st":{' stj '}}'
        }
        pj := ""
        for id in BOT_ORDER {
            b := BOTS[id]
            pj .= (pj = "" ? "" : ",") Q(id) ':{"sel":' b.sel ',"tg":' b.tgOn '}'
        }
        hj := ""
        for k in HK_ORDER
            hj .= (hj = "" ? "" : ",") Q(k) ":" Q(HkName(HK[k]))
        kj := ""
        for id in BOT_ORDER {
            one := ""
            for d in BOT_KEYS[id]
                one .= (one = "" ? "" : ",") Q(d[1]) ":" Q(HkName(BotKey(id, d[1])))
            kj .= (kj = "" ? "" : ",") Q(id) ":{" one "}"
        }
        uj := (USER_NAME = "") ? "null" : '{"name":' Q(USER_NAME) ',"id":' Q(USER_ID) ',"avatar":' Q(USER_AVATAR) '}'
        js := '{"screen":' Q(A_ScreenWidth "x" A_ScreenHeight)
            . ',"user":' uj
            . ',"dir":' Q(A_ScriptDir "\bots")
            . ',"bots":{' bj '}'
            . ',"prefs":{' pj '}'
            . ',"hk":{' hj '}'
            . ',"bkeys":{' kj '}'
            . ',"fishvar":' Q(FISH_VARIANT)
            . ',"ann":' AnnJson()
            . ',"sched":' SchedJson()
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
            . ',"upd":' UpdJson()
            . ',"lang":' Q(LANG)
            . ',"auto":' AutoJson()
            . ',"timer":' TimerJson()
            . ',"stats":' STATS
            . ',"news":' NEWS '}'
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
    if (prev.Has("active") && cur.Has("active") && prev["active"] != cur["active"]) {
        LogPush(id, cur["active"] = "1" ? "Resumed" : "Paused")
        YamaSound(cur["active"] = "1" ? "start" : "stop")      ; the bot's own key: YAMA makes the only sound
    }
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

StartBot(b, sel, tgOn, restart := false) {
    if IsRunning(b)
        return
    firstBot := true
    for id in BOT_ORDER
        if (BOTS[id] != b && IsRunning(BOTS[id]))
            firstBot := false
    path := A_ScriptDir "\" ((b.id = "fishing" && FISH_VARIANT = "normal") ? "bots\auto_fishing_normal.ahk" : b.script)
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
    WriteBotKeys(b.id)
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
    b.st := Map()
    b.wdSig := ""
    b.wdT := A_TickCount
    b.lastCnt := 0
    b.ypause := false
    b.lastSel := sel
    b.lastTg := tgOn
    if (firstBot && !RESTARTING)
        DC.lastHour := A_TickCount
    TimerArm()
    if restart {
        LogPush(b.id, "Bot started again")
        return
    }
    LogPush(b.id, (b.id = "fishing") ? "Bot started  ·  " (FISH_VARIANT = "normal" ? "Normal" : "Saleh") : "Bot started")
    YamaSound("start")
    if optHide
        G.Hide()
}

StopBot(b, quiet := false, saveOnly := false) {
    if !b.pid
        return
    if b.ypause {                       ; a paused bot must run again to close properly
        SuspendProc(b.pid, false)
        b.ypause := false
    }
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
    if saveOnly
        MakeSummary(b, rt, false)
    else if !quiet {
        MakeSummary(b, rt)
        YamaSound("stop")
    }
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
    if (newH != "" && IsBotKey(key)) {
        pr := StrSplit(key, ".")
        for d in BOT_KEYS[pr[1]]
            if (d[1] != pr[2] && BotKey(pr[1], d[1]) = newH)
                problem := "Already used"
        for k in HK_ORDER
            if (HK[k] = newH)
                problem := "Used by YAMA"
        if (problem = "") {
            ok := true
            try Hotkey(newH, (*) => 0, "Off")       ; is it a key AutoHotkey can use?
            catch
                ok := false
            if ok {
                IniWrite(newH, INI, "botkeys", key)
                if IsRunning(BOTS[pr[1]])
                    LogPush(pr[1], "New key: " HkName(newH) "  ·  it works the next time you start the bot")
            } else
                problem := "Can't use that key"
        }
    } else if (newH != "") {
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
    global OV, OV_HEAD
    OV := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +E0x08000000 -DPIScale", "YAMA status")
    OV.BackColor := "121112"
    OV.MarginX := 0
    OV.MarginY := 0
    OV.SetFont("s8 c6E6E70", "Segoe UI")
    OV_HEAD := OV.Add("Text", "x14 y8 w272 h14 BackgroundTrans", "Y A M A")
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
        return T("Plant") " " (st.Has("run") ? st["run"] : "-") "  ·  " T("Jobs") " " FmtN(g("jobs")) "  ·  $" FmtN(Num(st, "jobs") * PRICE_PAY)
    if (id = "orange")
        return T("Tree") " " (st.Has("run") ? st["run"] : "-") "  ·  " T("Jobs") " " FmtN(g("jobs")) "  ·  $" FmtN(Num(st, "jobs") * PRICE_OPAY)
    if (id = "cleaner")
        return T("Panes cleaned") " " FmtN(g("panes"))
    if (id = "fishing")
        return T("Fish") " " FmtN(g("catches")) "   ·   " T("Breaks") " " FmtN(g("breaks"))
    if (id = "afk")
        return T("Camera moves") " " FmtN(g("moves"))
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
    hd := "Y A M A"
    if APAUSE.on
        hd .= "    ·    " T("paused")
    else if (TMR.left != "")
        hd .= "    ·    " T("stops in") " " TMR.left
    if (OV_HEAD.Text != hd)
        OV_HEAD.Text := hd
    for i, r in OV_ROWS {
        if (i <= list.Length) {
            b := list[i]
            paused := (b.on = 2)
            nm := BOT_NAMES[b.id]
            if (r.name.Text != nm)
                r.name.Text := nm
            stt := T(paused ? "Paused" : "Running") "  " FmtT(b.rt)
            col := paused ? "FFB74D" : ACC_B
            if (r.state.Text != stt || !r.HasOwnProp("col") || r.col != col) {
                r.state.SetFont("c" col)
                r.state.Text := stt
                r.col := col
            }
            inf := b.ypause ? T("Game not in front, waiting for you") : BotInfo(b.id, b.st)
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
MakeSummary(b, rt, show := true) {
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

    try FileAppend(FormatTime(, "yyyy-MM-dd") "," b.id "," rt "," MainCount(b) "," Num(st, "leaves") "," earned "`n", HISTORY, "UTF-8")
    if (STATS_RANGE != "")
        BuildStats()
    if !show
        return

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
    base := FreshBase()                      ; the newest upload, never an old copy
    try {
        Download(base "version.ini?t=" A_Now A_TickCount, tmp)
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
    ReadNews(tmp)

    if (ver = YAMA_VERSION && NEWS = "null" && WIZ_DONE && IniRead(INI, "options", "seenver", "") != YAMA_VERSION)
        SetNews(SectionValues(tmp, "notes"))
    if VerNewer(ver, YAMA_VERSION) {
        UPD.state := "available"
        UPD.base := base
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
            Download(((UPD.base != "") ? UPD.base : UPDATE_BASE) StrReplace(f, " ", "%20") "?t=" A_TickCount, dst)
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
    ; remember the notes, so the new version can show "what's new" right away
    try IniDelete(INI, "whatsnew_notes")
    try {
        IniWrite(UPD.ver, INI, "whatsnew", "ver")
        for i, n in UPD.notes
            IniWrite(n, INI, "whatsnew_notes", i)
    }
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


;==============================================================================
;   3.0 - sounds, language words, auto pause, watchdog, stop timer,
;         Discord alerts, statistics and "what's new"
;==============================================================================

; ------------------------------- sounds --------------------------------------
; Short Windows sounds (no files needed). Off in Automation -> Safety.
YamaSound(kind) {
    if !optSound
        return
    static files := Map("start", "Speech On.wav", "stop", "Speech Off.wav", "alert", "Windows Exclamation.wav")
    f := A_WinDir "\Media\" (files.Has(kind) ? files[kind] : files["alert"])
    try {
        if FileExist(f)
            SoundPlay(f)            ; plays in the background, YAMA does not wait
        else
            SoundPlay("*48")
    }
}

; ------------------------------- words on the screen box ---------------------
T(s) {
    static AR := Map("Running", "يعمل", "Paused", "متوقف مؤقتًا", "paused", "متوقف مؤقتًا"
        , "Plant", "النبتة", "Tree", "الشجرة", "Jobs", "الوظائف", "Panes cleaned", "النوافذ المنظفة"
        , "Fish", "السمك", "Breaks", "الاستراحات", "Camera moves", "حركات الكاميرا", "stops in", "يتوقف بعد"
        , "Game not in front, waiting for you", "اللعبة ليست في المقدمة، بانتظارك", "left", "متبقية")
    return (LANG = "ar" && AR.Has(s)) ? AR[s] : s
}

; the number a bot "makes": jobs for the collectors, fish, panes, camera moves
MainCount(b) {
    st := b.st
    if (b.id = "fishing")
        return Num(st, "catches")
    if (b.id = "cleaner")
        return Num(st, "panes")
    if (b.id = "afk")
        return Num(st, "moves")
    return Num(st, "jobs")
}

; ------------------------------- the safety loop (every 0.3 s) ---------------
SafetyTick() {
    running := []
    for id in BOT_ORDER {
        b := BOTS[id]
        if (b.pid && ProcessExist(b.pid))
            running.Push(b)
    }

    ; ---- auto pause: the game (GTA V / FiveM window) is not in front ----
    gw := WinExist("ahk_class grcWindow")
    front := gw && WinActive("ahk_id " gw)
    want := optAutoPause && running.Length && gw && !front
    if want {
        APAUSE.back := 0
        if !APAUSE.since
            APAUSE.since := A_TickCount
        if (A_TickCount - APAUSE.since > 1200) {
            list := []
            for b in running
                if !b.ypause
                    list.Push(b)
            if list.Length
                PauseBots(list)
        }
    } else {
        APAUSE.since := 0
        if APAUSE.on {
            if (!optAutoPause || !running.Length)
                ResumeBots()
            else {
                if !APAUSE.back
                    APAUSE.back := A_TickCount
                if (A_TickCount - APAUSE.back > 400)
                    ResumeBots()
            }
        }
    }

    ; ---- watchdog: no progress for WATCH_MIN minutes -> restart that bot ----
    if (WATCH_MIN > 0) {
        for b in running {
            if (b.id = "afk" || b.restarting)
                continue
            st := b.st
            sig := Num(st, "leaves") "/" Num(st, "trees") "/" Num(st, "jobs") "/" Num(st, "catches") "/" Num(st, "panes") "/" Num(st, "breaks")
            if (sig != b.wdSig || b.on != 1 || b.ypause) {
                b.wdSig := sig
                b.wdT := A_TickCount
                continue
            }
            if (A_TickCount - b.wdT > WATCH_MIN * 60000)
                WatchRestart(b)
        }
    }

    TimerTick(running)
    SchedTick()

    ; ---- Discord: report every hour while bots run ----
    if (DC.hourly && DC.url != "" && running.Length && DC.lastHour && A_TickCount - DC.lastHour >= 3600000) {
        DC.lastHour := A_TickCount
        f := []
        for b in running
            f.Push([BOT_NAMES[b.id], BotLine(b)])
        DcSend("Hourly report", running.Length (running.Length = 1 ? " bot is" : " bots are") " running.", AccentInt(), f)
    }
}

; ---- pausing a bot = freezing its process; nothing it does can reach the screen ----
SuspendProc(pid, suspend) {
    h := DllCall("OpenProcess", "UInt", 0x0800, "Int", 0, "UInt", pid, "Ptr")    ; PROCESS_SUSPEND_RESUME
    if !h
        return false
    r := DllCall("ntdll\" (suspend ? "NtSuspendProcess" : "NtResumeProcess"), "Ptr", h, "Int")
    DllCall("CloseHandle", "Ptr", h)
    return r >= 0
}

; never leave a mouse button or a game key held down while the bots are frozen
ReleaseInput() {
    DllCall("mouse_event", "UInt", 0x0004, "Int", 0, "Int", 0, "UInt", 0, "UPtr", 0)
    DllCall("mouse_event", "UInt", 0x0010, "Int", 0, "Int", 0, "UInt", 0, "UPtr", 0)
    for k in ["w", "a", "s", "d", "e", "LShift"]
        if GetKeyState(k)
            try Send("{" k " up}")
}

PauseBots(list) {
    ReleaseInput()
    for b in list {
        if SuspendProc(b.pid, true) {
            b.ypause := true
            LogPush(b.id, "Paused  ·  the game is not in front")
        }
    }
    APAUSE.on := true
    ReleaseInput()
    PushState()
}

ResumeBots() {
    for id in BOT_ORDER {
        b := BOTS[id]
        if b.ypause {
            if b.pid
                SuspendProc(b.pid, false)
            b.ypause := false
            b.wdT := A_TickCount
            LogPush(id, "Resumed  ·  back in the game")
        }
    }
    APAUSE.on := false
    APAUSE.back := 0
    APAUSE.since := 0
    PushState()
}

WatchRestart(b) {
    global RESTARTING
    sel := b.lastSel, tg := b.lastTg
    LogPush(b.id, "No progress for " WATCH_MIN " min  ·  restarting the bot")
    YamaSound("alert")
    if DC.stop
        DcSend(BOT_NAMES[b.id] " was stuck", "No progress for " WATCH_MIN " minutes, so YAMA restarted it.", 0xFFB74D, BotFields(b))
    b.restarting := true
    RESTARTING += 1
    StopBot(b, true, true)
    SetTimer(() => WatchStartAgain(b, sel, tg), -1500)
}

WatchStartAgain(b, sel, tg) {
    global RESTARTING
    StartBot(b, sel, tg, true)
    b.restarting := false
    RESTARTING := Max(0, RESTARTING - 1)
    PushState()
}

; ------------------------------- stop timer ----------------------------------
; Off, after some time, after some jobs (fish / panes for those bots) or at a clock time.
SetStopTimer(mode, val) {
    if !(mode = "off" || mode = "time" || mode = "jobs" || mode = "clock")
        return
    if (mode = "time" && IsInteger(val) && Integer(val) >= 1 && Integer(val) <= 1440)
        TMR.mins := Integer(val)
    if (mode = "jobs" && IsInteger(val) && Integer(val) >= 1 && Integer(val) <= 100000)
        TMR.jobs := Integer(val)
    if (mode = "clock" && RegExMatch(val, "^([01]?\d|2[0-3]):([0-5]\d)$", &m))
        TMR.at := Format("{:02}:{:02}", Integer(m[1]), Integer(m[2]))
    TMR.mode := mode
    IniWrite(mode, INI, "timer", "mode")
    IniWrite(TMR.mins, INI, "timer", "mins")
    IniWrite(TMR.jobs, INI, "timer", "jobs")
    IniWrite(TMR.at, INI, "timer", "at")
    TMR.armed := false
    TMR.left := ""
    TMR.msg := ""
    for id in BOT_ORDER
        if IsRunning(BOTS[id])
            return TimerArm()
}

TimerArm() {
    if (TMR.mode = "off" || TMR.armed)
        return
    TMR.armed := true
    TMR.t0 := A_TickCount
    TMR.count := 0
    TMR.msg := ""
    for id in BOT_ORDER
        BOTS[id].lastCnt := MainCount(BOTS[id])
    if (TMR.mode = "clock") {
        hm := StrSplit(TMR.at, ":")
        ts := FormatTime(, "yyyyMMdd") Format("{:02}{:02}00", Integer(hm[1]), Integer(hm[2]))
        if (DateDiff(ts, A_Now, "Seconds") <= 0)
            ts := DateAdd(ts, 1, "Days")
        TMR.endTs := ts
    }
}

TimerTick(running) {
    if !TMR.armed {
        TMR.left := ""
        return
    }
    if (!running.Length && !RESTARTING) {
        TMR.armed := false
        TMR.left := ""
        return
    }
    for b in running {
        c := MainCount(b)
        if (c > b.lastCnt)
            TMR.count += c - b.lastCnt
        b.lastCnt := c
    }
    done := false
    if (TMR.mode = "time") {
        left := TMR.mins * 60 - (A_TickCount - TMR.t0) // 1000
        done := left <= 0
        TMR.left := FmtT(Max(0, left))
    } else if (TMR.mode = "jobs") {
        left := TMR.jobs - TMR.count
        done := left <= 0
        TMR.left := Max(0, left) " " T("left")
    } else if (TMR.mode = "clock") {
        left := DateDiff(TMR.endTs, A_Now, "Seconds")
        done := left <= 0
        TMR.left := FmtT(Max(0, left))
    }
    if done
        TimerFire(running)
}

TimerFire(running) {
    TMR.armed := false
    TMR.left := ""
    TMR.msg := "Stopped at " FormatTime(, "HH:mm")
    f := []
    for b in running {
        LogPush(b.id, "Stop timer finished")
        f.Push([BOT_NAMES[b.id], BotLine(b)])
    }
    YamaSound("alert")
    if DC.timer
        DcSend("Stop timer finished", "YAMA stopped every bot at " FormatTime(, "HH:mm") ".", AccentInt(), f)
    StopAll()
}

TimerJson() {
    return '{"mode":' Q(TMR.mode) ',"mins":' TMR.mins ',"jobs":' TMR.jobs ',"at":' Q(TMR.at)
        . ',"armed":' (TMR.armed ? 1 : 0) ',"left":' Q(TMR.left) ',"msg":' Q(TMR.msg) '}'
}

AutoJson() {
    watching := 0
    for id in BOT_ORDER
        if (id != "afk" && BOTS[id].pid)
            watching++
    return '{"dc":{"url":' Q(DC.url) ',"stop":' (DC.stop ? 1 : 0) ',"hourly":' (DC.hourly ? 1 : 0) ',"timer":' (DC.timer ? 1 : 0) ',"msg":' Q(DC.msg) '}'
        . ',"watch":' WATCH_MIN ',"watching":' watching ',"apause":' (optAutoPause ? 1 : 0) ',"sound":' (optSound ? 1 : 0)
        . ',"paused":' (APAUSE.on ? 1 : 0) ',"game":' (WinExist("ahk_class grcWindow") ? 1 : 0) '}'
}

; ------------------------------- Discord alerts ------------------------------
; Each member pastes a webhook link from their own Discord server (Server settings ->
; Integrations -> Webhooks). YAMA posts a small card there. Nothing goes anywhere else.
DcValid(u) {
    return RegExMatch(u, "i)^https://(?:(?:ptb|canary)\.)?discord(?:app)?\.com/api/webhooks/\d+/[\w-]+/?$")
}

AccentInt() {
    v := 0x965D6E
    try v := Integer("0x" ACC_A)
    return v
}

BotLine(b) {
    st := b.st, rt := FmtT((A_TickCount - b.start) // 1000)
    if (b.id = "weed" || b.id = "orange")
        return Num(st, "jobs") " jobs  ·  $" FmtN(Num(st, "jobs") * PayOf(b.id)) "  ·  " rt
    if (b.id = "fishing")
        return Num(st, "catches") " fish  ·  " rt
    if (b.id = "cleaner")
        return Num(st, "panes") " panes  ·  " rt
    return Num(st, "moves") " camera moves  ·  " rt
}

BotFields(b) {
    return [["Bot", BOT_NAMES[b.id]], ["This session", BotLine(b)]]
}

DcMsg(m) {
    DC.msg := m
    DC.msgT := A_TickCount
}

DcSend(title, desc, color, fields := "", test := false) {
    if (DC.url = "")
        return false
    fj := ""
    if IsObject(fields)
        for it in fields
            fj .= (fj = "" ? "" : ",") '{"name":' Q(it[1]) ',"value":' Q(it[2]) ',"inline":true}'
    ts := FormatTime(A_NowUTC, "yyyy-MM-dd") "T" FormatTime(A_NowUTC, "HH:mm:ss") ".000Z"
    who := (USER_NAME != "") ? USER_NAME " (ID " USER_ID ")" : "YAMA"
    body := '{"username":"YAMA","embeds":[{"title":' Q(title) ',"description":' Q(desc) ',"color":' color
        . ',"fields":[' fj '],"footer":{"text":' Q(who "  ·  YAMA v" YAMA_VERSION) '},"timestamp":' Q(ts) '}]}'
    try {
        r := ComObject("WinHttp.WinHttpRequest.5.1")
        r.Open("POST", DC.url, true)                 ; true = in the background, YAMA does not wait
        r.SetRequestHeader("Content-Type", "application/json; charset=utf-8")
        r.Send(body)
        DC.reqs.Push({r: r, t: A_TickCount, test: test})
        return true
    } catch {
        if test
            DcMsg("fail")
        return false
    }
}

; checks the messages sent in the background; the test message reports if Discord took it
DiscordReap() {
    changed := false
    keep := []
    for e in DC.reqs {
        done := false, ok := false
        try {
            if e.r.WaitForResponse(0) {
                done := true
                ok := (e.r.Status >= 200 && e.r.Status < 300)
            }
        } catch
            done := true
        if (!done && A_TickCount - e.t > 15000)
            done := true
        if done {
            if e.test {
                DcMsg(ok ? "ok" : "fail")
                changed := true
            }
        } else
            keep.Push(e)
    }
    DC.reqs := keep
    if (DC.msg != "" && DC.msg != "sending" && A_TickCount - DC.msgT > 6000) {
        DC.msg := ""
        changed := true
    }
    if changed
        PushState()
}

; ------------------------------- statistics ----------------------------------
; Built from yama_history.csv: date, bot, seconds, count, leaves, $ earned
BuildStats() {
    global STATS
    r := (STATS_RANGE = "") ? "7" : STATS_RANGE
    days := (r = "30") ? 30 : ((r = "all") ? 0 : 7)
    cutoff := days ? FormatTime(DateAdd(A_Now, -(days - 1), "Days"), "yyyy-MM-dd") : ""
    total := 0, rtAll := 0, rtPay := 0, sessions := 0
    perDay := Map()
    bots := Map()
    try {
        loop read HISTORY {
            f := StrSplit(A_LoopReadLine, ",")
            if (f.Length < 6 || !IsInteger(f[3]))
                continue
            d := f[1]
            if (cutoff != "" && StrCompare(d, cutoff) < 0)
                continue
            id := f[2]
            if !BOT_NAMES.Has(id)
                continue
            rt := Integer(f[3])
            cnt := IsInteger(f[4]) ? Integer(f[4]) : 0
            earned := IsInteger(f[6]) ? Integer(f[6]) : 0
            sessions++
            total += earned
            rtAll += rt
            if (PayOf(id) > 0)
                rtPay += rt
            perDay[d] := (perDay.Has(d) ? perDay[d] : 0) + earned
            if !bots.Has(id)
                bots[id] := {e: 0, c: 0, rt: 0, n: 0}
            bo := bots[id]
            bo.e += earned
            bo.c += cnt
            bo.rt += rt
            bo.n += 1
        }
    }
    best := 0, bestD := ""
    for d, v in perDay
        if (v > best) {
            best := v
            bestD := d
        }
    nb := days ? days : 30
    bars := ""
    loop nb {
        i := nb - A_Index
        dt := DateAdd(A_Now, -i, "Days")
        k := FormatTime(dt, "yyyy-MM-dd")
        lbl := (i = 0) ? "Today" : (nb <= 7 ? FormatTime(dt, "ddd") : FormatTime(dt, "d/M"))
        bars .= (bars = "" ? "" : ",") "[" Q(lbl) "," (perDay.Has(k) ? perDay[k] : 0) "]"
    }
    bj := ""
    for id in BOT_ORDER {
        if !bots.Has(id)
            continue
        bo := bots[id]
        bj .= (bj = "" ? "" : ",") '{"id":' Q(id) ',"name":' Q(BOT_NAMES[id]) ',"e":' bo.e ',"c":' bo.c ',"rt":' bo.rt ',"n":' bo.n '}'
    }
    ph := (rtPay >= 60) ? Round(total * 3600 / rtPay) : 0
    bestLbl := ""
    if (bestD != "")
        try bestLbl := FormatTime(StrReplace(bestD, "-") "000000", "ddd d MMM")
    STATS := '{"range":' Q(r) ',"total":' total ',"ph":' ph ',"rt":' rtAll ',"best":' best ',"bestDay":' Q(bestLbl)
        . ',"sessions":' sessions ',"bars":[' bars '],"bots":[' bj ']}'
}

; ------------------------------- what's new ----------------------------------
SetNews(notes) {
    global NEWS, NEWS_ID
    nj := ""
    for n in notes
        nj .= (nj = "" ? "" : ",") Q(n)
    NEWS_ID += 1
    NEWS := '{"id":' NEWS_ID ',"ver":' Q(YAMA_VERSION) ',"notes":[' nj ']}'
}

; right after an update: the notes were saved before YAMA restarted
ShowLocalNews() {
    seen := IniRead(INI, "options", "seenver", "")
    if (seen = YAMA_VERSION)
        return
    if !WIZ_DONE {                         ; a brand new member gets the setup guide instead
        IniWrite(YAMA_VERSION, INI, "options", "seenver")
        return
    }
    if (IniRead(INI, "whatsnew", "ver", "") = YAMA_VERSION)
        SetNews(SectionValues(INI, "whatsnew_notes"))
    ; otherwise the notes come from the update check a few seconds after start
}

; ------------------------------- each bot's hotkeys --------------------------
IsBotKey(k) {
    p := StrSplit(k, ".")
    if (p.Length != 2 || !BOT_KEYS.Has(p[1]))
        return false
    for d in BOT_KEYS[p[1]]
        if (d[1] = p[2])
            return true
    return false
}

BotKey(id, act) {
    def := ""
    for d in BOT_KEYS[id]
        if (d[1] = act)
            def := d[2]
    v := IniRead(INI, "botkeys", id "." act, def)
    return (v = "") ? def : v
}

; the bot reads this file when it starts (only when YAMA starts it)
WriteBotKeys(id) {
    try {
        f := FileOpen(A_Temp "\yama_keys_" id ".txt", "w", "UTF-8")
        for d in BOT_KEYS[id]
            f.Write(d[1] "=" BotKey(id, d[1]) "`n")
        f.Close()
    }
}


;==============================================================================
;   3.3 - instant updates, announcements, start schedule
;==============================================================================

; ------------------------------- instant updates -----------------------------
; raw.githubusercontent.com keeps an old copy of a file for up to 5 minutes after you upload.
; Asking GitHub for the id of the newest upload first, and reading the files by that id,
; always gives the new files. If GitHub does not answer, the normal address is used.
FreshBase() {
    if !RegExMatch(UPDATE_BASE, "i)^https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/$", &m)
        return UPDATE_BASE
    try {
        r := ComObject("WinHttp.WinHttpRequest.5.1")
        r.Open("GET", "https://api.github.com/repos/" m[1] "/" m[2] "/commits/" m[3], false)
        r.SetTimeouts(4000, 4000, 4000, 6000)
        r.SetRequestHeader("Accept", "application/vnd.github.sha")
        r.SetRequestHeader("User-Agent", "YAMA")
        r.Send()
        if (r.Status = 200) {
            sha := Trim(r.ResponseText, " `t`r`n")
            if RegExMatch(sha, "^[0-9a-f]{40}$")
                return "https://raw.githubusercontent.com/" m[1] "/" m[2] "/" sha "/"
        }
    }
    return UPDATE_BASE
}

; ------------------------------- announcement --------------------------------
; [news] in version.ini: id, type (info / warning), text, button, link (map or a web link)
ReadNews(file) {
    id := Trim(IniRead(file, "news", "id", ""))
    text := Trim(IniRead(file, "news", "text", ""))
    if (text = "")
        id := ""
    ANN.id := id
    ANN.text := text
    ANN.type := (Trim(IniRead(file, "news", "type", "info")) = "warning") ? "warning" : "info"
    ANN.button := Trim(IniRead(file, "news", "button", ""))
    ANN.link := Trim(IniRead(file, "news", "link", ""))
    try IniDelete(INI, "remote_news")       ; a copy, so it shows at start even without internet
    if (id != "") {
        for k in ["id", "type", "text", "button", "link"]
            IniWrite(ANN.%k%, INI, "remote_news", k)
    }
    PushState()
}

AnnVisible() {
    return (ANN.id != "" && ANN.text != "" && USER_NAME != "" && IniRead(INI, "options", "annseen", "") != ANN.id)
}

AnnJson() {
    if !AnnVisible()
        return "null"
    return '{"id":' Q(ANN.id) ',"type":' Q(ANN.type) ',"text":' Q(ANN.text) ',"button":' Q(ANN.button) ',"link":' Q(ANN.link) '}'
}

; the bar sits above the whole menu, so the window grows by 40 px while it is shown
AnnLayout() {
    global ANN_ON, GH
    on := AnnVisible()
    if (on = ANN_ON)
        return
    ANN_ON := on
    GH := 600 + (on ? ANN_H : 0)
    try AX.Move(0, 0, GW, GH)
    try G.Move(, , GW, GH)
    if MAPV.on
        try DllCall("SetWindowPos", "Ptr", MAPV.gui.Hwnd, "Ptr", 0, "Int", 0, "Int", 44, "Int", GW, "Int", GH - 44, "UInt", 0x0050)
}

; ------------------------------- start schedule ------------------------------
; Up to 5 start times: on|HH:MM|bot|days (days: 1 = Sunday ... 7 = Saturday)
LoadSched() {
    list := []
    loop 5 {
        v := IniRead(INI, "schedule", A_Index, "")
        p := StrSplit(v, "|")
        if (p.Length < 4)
            continue
        ok := false
        for id in SCHED_BOTS
            if (id = p[3])
                ok := true
        if (!ok || !RegExMatch(p[2], "^([01]\d|2[0-3]):[0-5]\d$"))
            continue
        list.Push({on: p[1] = "1", t: p[2], bot: p[3], days: RegExReplace(p[4], "[^1-7]"), fired: ""})
    }
    return list
}

SaveSched() {
    try IniDelete(INI, "schedule")
    for i, it in SCHED
        IniWrite((it.on ? 1 : 0) "|" it.t "|" it.bot "|" it.days, INI, "schedule", i)
}

SchedCmd(p) {
    a := p[2]
    if (a = "add") {
        if (SCHED.Length < 5)
            SCHED.Push({on: true, t: "02:00", bot: "fishing", days: "1234567", fired: ""})
        return SaveSched()
    }
    if (p.Length < 3 || !IsInteger(p[3]) || Integer(p[3]) < 1 || Integer(p[3]) > SCHED.Length)
        return
    i := Integer(p[3]), it := SCHED[i]
    if (a = "del")
        SCHED.RemoveAt(i)
    else if (a = "on")
        it.on := !it.on
    else if (a = "time" && p.Length >= 4 && RegExMatch(p[4], "^([01]?\d|2[0-3]):([0-5]\d)$", &m)) {
        it.t := Format("{:02}:{:02}", Integer(m[1]), Integer(m[2]))
        it.fired := ""
    } else if (a = "bot") {
        k := 1
        for j, id in SCHED_BOTS
            if (id = it.bot)
                k := j
        it.bot := SCHED_BOTS[Mod(k, SCHED_BOTS.Length) + 1]
    } else if (a = "day" && p.Length >= 4 && RegExMatch(p[4], "^[1-7]$")) {
        it.days := InStr(it.days, p[4]) ? StrReplace(it.days, p[4]) : it.days p[4]
        d := ""
        loop 7                                   ; keep them in order
            if InStr(it.days, A_Index)
                d .= A_Index
        it.days := d
    }
    SaveSched()
}

; called by the safety loop: start a bot when its minute comes
SchedTick() {
    if (USER_NAME = "" || !SCHED.Length)
        return
    now := FormatTime(, "HH:mm"), key := FormatTime(, "yyyyMMdd") now
    for it in SCHED {
        if (!it.on || it.t != now || !InStr(it.days, A_WDay) || it.fired = key)
            continue
        it.fired := key
        b := BOTS[it.bot]
        if IsRunning(b) {
            LogPush(b.id, "The schedule wanted to start it, it was already running")
            continue
        }
        sel := b.sel ? b.sel : SLIDER_DEF[b.id]
        tg := (b.tgOn >= 0) ? b.tgOn : (TOGGLE_DEF.Has(b.id) ? TOGGLE_DEF[b.id] : 0)
        StartBot(b, sel, tg)
        LogPush(b.id, "Started by the schedule (" it.t ")")
        if DC.timer
            DcSend(BOT_NAMES[b.id] " started", "The schedule started it at " it.t ".", AccentInt())
    }
}

SchedNext() {
    static days := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    best := "", bestTs := ""
    for it in SCHED {
        if (!it.on || it.days = "")
            continue
        loop 8 {
            dt := DateAdd(A_Now, A_Index - 1, "Days")
            wd := Integer(FormatTime(dt, "WDay"))
            if !InStr(it.days, wd)
                continue
            ts := FormatTime(dt, "yyyyMMdd") StrReplace(it.t, ":") "00"
            if (DateDiff(ts, A_Now, "Seconds") <= 0)
                continue
            if (bestTs = "" || DateDiff(ts, bestTs, "Seconds") < 0) {
                bestTs := ts
                when := (A_Index = 1) ? "today" : (A_Index = 2 ? "tomorrow" : "on " days[wd])
                best := BOT_NAMES[it.bot] " " when " at " it.t
            }
            break
        }
    }
    return best
}

SchedJson() {
    ij := ""
    for it in SCHED
        ij .= (ij = "" ? "" : ",") '{"on":' (it.on ? 1 : 0) ',"t":' Q(it.t) ',"bot":' Q(it.bot) ',"days":' Q(it.days) '}'
    return '{"items":[' ij '],"next":' Q(SchedNext()) '}'
}

