; Help window for the chess board.
; Titles are Gabriola. The writing is Segoe Script. Both are installed on this machine.

class ChessHelp {
    static gui := ""
    static owner := 0
    static pages := ""
    static nav := []
    static titleCtrl := ""
    static bodyCtrl := ""
    static mark := ""
    static armed := false

    static Show(owner) {
        ChessHelp.owner := owner
        if (!ChessHelp.gui) {
            ChessHelp.Build()
        }
        if (!ChessHelp.armed) {
            OnMessage(0x201, ChessHelpClick)
            ChessHelp.armed := true
        }
        ChessHelp.Select("what")
        ChessHelp.gui.Show("x80 y40 w900 h740")
    }

    static Dismiss(*) {
        if (ChessHelp.gui) {
            ChessHelp.gui.Hide()
        }
        if (ChessHelp.owner) {
            try WinActivate("ahk_id " ChessHelp.owner)
        }
    }

    static Build() {
        g := Gui("+Owner" ChessHelp.owner " +Resize +AlwaysOnTop", "Chess help")
        g.BackColor := "F6F1E7"
        g.MarginX := 16
        g.MarginY := 14
        g.SetFont("s15 c3A2A1C", "Segoe Script")

        g.Add("Text", "x0 y0 w250 h800 BackgroundEFE4D2", "")
        title := g.Add("Text", "x270 y12 w580 h58", "A note on the opponent")
        title.SetFont("s28 c3A2A1C", "Gabriola")
        ChessHelp.titleCtrl := g.Add("Text", "x270 y70 w580 h46", "")
        ChessHelp.titleCtrl.SetFont("s22 c6B3A2A", "Gabriola")
        g.Add("Text", "x270 y118 w120 h3 Background8C4A32", "")

        ChessHelp.bodyCtrl := g.Add("Edit", "x270 y132 w580 h500 ReadOnly -E0x200 -Tabstop +VScroll BackgroundF6F1E7 c3A2A1C", "")
        ChessHelp.bodyCtrl.SetFont("s14 c3A2A1C", "Segoe Script")

        ChessHelp.mark := g.Add("Text", "x14 y120 w4 h24 Background8C4A32", "")
        ChessHelp.pages := ChessHelp.PageText()
        ChessHelp.nav := []
        ChessHelp.AddNav(g)

        closeBtn := g.Add("Button", "x28 y640 w120 h32", "Close")
        closeBtn.SetFont("s11", "Segoe UI")
        closeBtn.OnEvent("Click", (*) => ChessHelp.Dismiss())
        g.OnEvent("Close", ChessHelp.Dismiss)
        g.OnEvent("Escape", ChessHelp.Dismiss)
        g.OnEvent("Size", (gui, minMax, w, h) => ChessHelp.OnResize(w, h))
        ChessHelp.gui := g
    }

    static AddNav(g) {
        rows := [
            {id: "engine", label: "The engine", font: "Gabriola", size: "s16", indent: 18},
            {id: "what", label: "What it is", font: "Segoe Script", size: "s13", indent: 36},
            {id: "board", label: "On this board", font: "Segoe Script", size: "s13", indent: 36},
            {id: "strength", label: "Strength", font: "Gabriola", size: "s16", indent: 18},
            {id: "list", label: "The list", font: "Segoe Script", size: "s13", indent: 36},
            {id: "cap", label: "The cap", font: "Segoe Script", size: "s13", indent: 36},
            {id: "full", label: "Full", font: "Segoe Script", size: "s13", indent: 36},
            {id: "line", label: "Genealogy", font: "Gabriola", size: "s16", indent: 18},
            {id: "glaurung", label: "Glaurung", font: "Segoe Script", size: "s13", indent: 36},
            {id: "fork", label: "The fork", font: "Segoe Script", size: "s13", indent: 36},
            {id: "fishtest", label: "Fishtest", font: "Segoe Script", size: "s13", indent: 36},
            {id: "nnue", label: "The neural net", font: "Segoe Script", size: "s13", indent: 36},
            {id: "copy", label: "This copy", font: "Segoe Script", size: "s13", indent: 36}
        ]
        y := 78
        for row in rows {
            h := (row.font = "Gabriola") ? 36 : 32
            if (row.font = "Gabriola" && A_Index > 1) {
                y += 8
            }
            ctrl := g.Add("Text", Format("x{1} y{2} w200 h{3} +0x100 BackgroundEFE4D2", row.indent, y, h), row.label)
            ctrl.SetFont(row.size " c3A2A1C", row.font)
            ChessHelp.nav.Push({id: row.id, hwnd: ctrl.Hwnd, ctrl: ctrl, font: row.font, size: row.size, y: y, h: h})
            y += h
        }
    }

    static Select(id) {
        page := ChessHelp.pages[id]
        if (!page) {
            return
        }
        ChessHelp.titleCtrl.Value := page.title
        ChessHelp.bodyCtrl.Value := page.body
        ; Value selects the whole note, which paints it as a blue block.
        try SendMessage(0xB1, 0, 0, ChessHelp.bodyCtrl)
        DllCall("HideCaret", "ptr", ChessHelp.bodyCtrl.Hwnd)
        for item in ChessHelp.nav {
            color := (item.id = id) ? "c8C3A22" : "c3A2A1C"
            item.ctrl.SetFont(item.size " " color, item.font)
            if (item.id = id) {
                ChessHelp.mark.Move(10, item.y + 4, 4, item.h - 6)
            }
        }
    }

    static Hit(hwnd) {
        for item in ChessHelp.nav {
            if (item.hwnd = hwnd) {
                ChessHelp.Select(item.id)
                return true
            }
        }
        return false
    }

    static OnResize(w, h) {
        if (w < 400 || h < 300 || !ChessHelp.bodyCtrl) {
            return
        }
        ChessHelp.bodyCtrl.Move(270, 132, w - 290, h - 156)
    }

    static PageText() {
        return Map(
            "engine", {title: "The engine", body:
                "Stockfish is the opponent on this board.`n`n"
                . "The two notes under this heading say what the program is, and what this board lets it do."},
            "what", {title: "What it is", body:
                "Stockfish is a free chess engine. It does not draw a board and it does not tap the clock for you. You give it a position. It searches. It answers with one move.`n`n"
                . "This board talks to it in UCI, a plain-text protocol chess engines have used for years. The file beside the script reports itself as Stockfish 17.1.`n`n"
                . "It is licensed under the GPL. The official site is stockfishchess.org."},
            "board", {title: "On this board", body:
                "You play White. After you move, the board sends the whole game and asks for Black's reply.`n`n"
                . "You cannot castle, and you cannot capture en passant. Stockfish can castle. A pawn that reaches the last rank becomes a queen.`n`n"
                . "Check, checkmate, and stalemate are noticed. Ctrl+Win+C opens the board. N starts a new game. Escape hides it. F1 opens this note."},
            "strength", {title: "Strength", body:
                "The list under the board is the whole strength control.`n`n"
                . "The notes under this heading say what the numbers mean, what the cap does, and what Full really is."},
            "list", {title: "The list", body:
                "Each row is a Skill Level from 0 to 20, with an Elo beside it.`n`n"
                . "0 to 4 is Beginner, starting at Elo 1320.`n"
                . "5 to 8 is Casual.`n"
                . "9 to 12 is Club. A new game starts at 10, Elo 2255.`n"
                . "13 to 16 is Strong.`n"
                . "17 to 19 is Master.`n"
                . "20 is Full, Elo 3190.`n`n"
                . "Those Elo numbers are Stockfish's own scale for this version. The engine itself accepts 1320 through 3190. They are not a FIDE rating of a person."},
            "cap", {title: "The cap", body:
                "Below Full, the board turns on UCI_LimitStrength and sets UCI_Elo to the number in the list. It also sets Skill Level to the same step.`n`n"
                . "Stockfish still searches. It then keeps its play near that Elo. It does not pick a legal move out of a hat.`n`n"
                . "Change the list whenever you like. The next Black move uses the new setting.`n`n"
                . "Think time is short on purpose, so the window does not freeze. It is one fifth of a second, plus a little more for each step. Club thinks for about six tenths of a second."},
            "full", {title: "Full", body:
                "Full turns the cap off and sets Skill Level to 20. That is this copy of Stockfish with its weakening switched off.`n`n"
                . "It still thinks for only one second. It is not a long analysis, and it will not sit there until the position is solved. It is the real engine, on a short clock."},
            "line", {title: "Genealogy", body:
                "Stockfish is one line of programs, not a single afternoon's work.`n`n"
                . "The notes under this heading walk that line: Glaurung, the fork, Fishtest, the neural net, and the copy on this machine."},
            "glaurung", {title: "Glaurung", body:
                "The line starts with Glaurung, an open-source engine written by Tord Romstad and first released in 2004. The name is the dragon's, from Tolkien.`n`n"
                . "The last Glaurung was version 2.2, in December 2008. By then the ideas had already gone into the fork."},
            "fork", {title: "The fork", body:
                "On 8 November 2008 Marco Costalba announced a fork of Glaurung 2.1. He named it Stockfish because it was produced in Norway and cooked in Italy. Romstad is Norwegian. Costalba is Italian.`n`n"
                . "Stockfish 1.0 followed that November. Romstad and Joona Kiiski joined the project. Early in 2009, Kiiski's Smaug, itself taken from Glaurung 2.2, was folded in. Glaurung then faded, and this became the line that was kept."},
            "fishtest", {title: "Fishtest", body:
                "Since early 2013 the playing strength has been grown by Fishtest, a volunteer testing net written by Gary Linscott.`n`n"
                . "A change is kept only when thousands of games show that it wins more than it loses. That is why the engine climbed so quickly, and why the authors' line grew from three people into a community. Around 2011 the original maintainers had already begun to step back. In June 2014 Costalba asked the community to carry the project, and a volunteer group still does."},
            "nnue", {title: "The neural net", body:
                "For years Stockfish judged a position with a hand-written evaluation, tuned by those test games.`n`n"
                . "In 2020 a compact neural net called NNUE was merged in. The idea came from shogi, and the nodchip project brought it to Stockfish. The net can be updated quickly after a move, so it runs on a CPU. It is not a separate program that thinks with a graphics card.`n`n"
                . "Stockfish 12, released on 2 September 2020, made that net the usual judge of a position. Later releases dropped the old hand-written evaluation and kept the net. Leela Chess Zero is a different program, not a child of this line."},
            "copy", {title: "This copy", body:
                "The file stockfish.exe next to this script reports Stockfish 17.1.`n`n"
                . "That is the current end of the line you just read: Glaurung in 2004, the fork in November 2008, Fishtest from 2013, the neural net from 2020, and this binary.`n`n"
                . "This note is only a guide. The strength list is what the engine actually receives."}
        )
    }
}

ChessHelpClick(wParam, lParam, msg, hwnd) {
    if (ChessHelp.Hit(hwnd)) {
        return 0
    }
}
