#Requires AutoHotkey v2.0
#SingleInstance Force
;==============================================================================
;  Publish a new YAMA version
;
;  1. Change what you want in the YAMA folder (or drop in the new files I send you).
;  2. Double-click this file. Type the new version number and what changed.
;  3. It writes version.ini (with the list of every file) in the YAMA folder.
;  4. Upload the whole YAMA folder to your GitHub repository (replace the old files).
;  Everyone's YAMA sees the new version and offers "Update now".
;==============================================================================

root := RegExReplace(A_ScriptDir, "\\tools$")
vfile := root "\version.ini"

oldVer := FileExist(vfile) ? IniRead(vfile, "yama", "version", "") : ""
if (oldVer = "") {
    try {
        src := FileRead(root "\Yama.ahk", "UTF-8")
        if RegExMatch(src, 'YAMA_VERSION := "([^"]+)"', &m)
            oldVer := m[1]
    }
}
orn := FileExist(vfile) ? IniRead(vfile, "yama", "ornament", "") : ""
pay := FileExist(vfile) ? IniRead(vfile, "prices", "weed_pay", "1293") : "1293"
bud := FileExist(vfile) ? IniRead(vfile, "prices", "weed_bud", "5") : "5"
opay := FileExist(vfile) ? IniRead(vfile, "prices", "orange_pay", "1425") : "1425"

r := InputBox("Current version: " oldVer "`n`nNew version number (for example 2.2):", "YAMA - new version", "w360 h170", NextVer(oldVer))
if (r.Result != "OK" || Trim(r.Value) = "")
    ExitApp
ver := Trim(r.Value)

r := InputBox("What changed? Separate lines with |`nExample: Faster leaf collecting | New Ornament link", "YAMA - what changed", "w460 h170")
if (r.Result != "OK")
    ExitApp
notes := StrSplit(r.Value, "|")

r := InputBox("Ornament Finder link (leave it as it is if it did not change):", "YAMA - ornament link", "w560 h150", orn)
if (r.Result = "OK")
    orn := Trim(r.Value)

; YAMA_VERSION inside Yama.ahk must match, or YAMA keeps offering the update
try {
    src := FileRead(root "\Yama.ahk", "UTF-8")
    src2 := RegExReplace(src, 'YAMA_VERSION := "[^"]*"', 'YAMA_VERSION := "' ver '"', , 1)
    if (src2 != src) {
        f := FileOpen(root "\Yama.ahk", "w", "UTF-8")
        f.Write(src2)
        f.Close()
    }
}

files := []
loop files root "\*", "FR" {
    rel := SubStr(A_LoopFileFullPath, StrLen(root) + 2)
    low := StrLower(rel)
    if (InStr(low, "tools\") = 1 || low = "version.ini" || low = "readme.txt")
        continue
    if RegExMatch(low, "\.(ini|csv|log|tmp|bak)$")
        continue
    files.Push(StrReplace(rel, "\", "/"))
}

out := "[yama]`r`nversion=" ver "`r`nornament=" orn "`r`n`r`n[prices]`r`nweed_pay=" pay "`r`nweed_bud=" bud "`r`norange_pay=" opay "`r`n`r`n[notes]`r`n"
for i, n in notes
    if (Trim(n) != "")
        out .= i "=" Trim(n) "`r`n"
; keep the announcement that is already in version.ini
newsTxt := ""
try newsTxt := IniRead(vfile, "news")
out .= "`r`n[news]`r`n; an announcement shown at the top of YAMA. Give each new one a new id.`r`n; id=1`r`n; type=info        (info or warning)`r`n; text=Your message here`r`n; button=Open map    (optional)`r`n; link=map           (map, or a web link starting with https://)`r`n"
if (Trim(newsTxt) != "")
    out .= Trim(newsTxt, "`r`n") "`r`n"
out .= "`r`n[files]`r`n"
for i, f in files
    out .= i "=" f "`r`n"
f := FileOpen(vfile, "w", "UTF-16")
f.Write(out)
f.Close()

MsgBox("version.ini is ready: version " ver ", " files.Length " files.`n`nNow upload the whole YAMA folder to GitHub (replace the old files).", "YAMA")

NextVer(v) {
    p := StrSplit(v, ".")
    if (p.Length = 0 || !IsInteger(p[p.Length]))
        return v
    p[p.Length] := Integer(p[p.Length]) + 1
    s := ""
    for x in p
        s .= (s = "" ? "" : ".") x
    return s
}
