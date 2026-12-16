#Requires AutoHotkey v2.0
#SingleInstance Force

running := true
nextDolmenAt := 0

; F6 pauses/resumes the loop. Esc exits the script.
F6:: {
    global running
    running := !running
}

Esc::ExitApp

SendDolmen()
ScheduleNextDolmen()

Loop {
    if !running {
        Sleep 250
        continue
    }

    if (A_TickCount >= nextDolmenAt) {
        SendDolmen()
        ScheduleNextDolmen()
    }

    Send "a"
    Sleep Random(10000, 15000)
    CheckDolmen()

    Send "d"
    Sleep Random(10000, 5000)
    CheckDolmen()

    Send "f"
    Sleep Random(1000, 2000)
    CheckDolmen()

    Send "e"
    Sleep Random(100, 200)
}

SendDolmen() {
    Send "{Enter}"
    Sleep Random(100, 200)
    SendText "+dolmen"
    Sleep Random(100, 200)
    Send "{Enter}"
}

ScheduleNextDolmen() {
    global nextDolmenAt
    nextDolmenAt := A_TickCount + Random(15 * 60 * 1000, 20 * 60 * 1000)
}

CheckDolmen() {
    global running, nextDolmenAt

    if !running {
        return
    }

    if (A_TickCount >= nextDolmenAt) {
        SendDolmen()
        ScheduleNextDolmen()
    }

    Sleep Random(100, 200)
}
