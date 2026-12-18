; ==============================================================================
; Chess Game with Stockfish Integration
; @name: Chess Game with Stockfish Integration
; @version: 1.2.1
; @description: You play White. Stockfish plays Black. Pick AI strength from the list under the board. Help tells the Stockfish story. Click a piece, then a destination square.
; @description: Check, checkmate and stalemate are detected. The human side still has no castling or en passant. Stockfish may castle. Promotion is auto-queen.
; @category: games
; @author: Sandra
; @hotkeys: ^#c show, n new game, F1 help, Escape hide
; @enabled: true
; @priority: 70
; @tag: chess, stockfish, game, ai, strategy, puzzle, entertainment, board-game
; @cli: none. Strength is the list under the board, not a command-line flag.
; @dependencies: stockfish.exe next to this script (Stockfish 17.1)
; ==============================================================================

#Requires AutoHotkey v2.0+
#SingleInstance Force
#Include %A_ScriptDir%\lib\ScriptletErrorHandler.ahk
#Include %A_ScriptDir%\chess_help.ahk

OnError(LogError)

class ChessApp {
    static gui := ""
    static boardButtons := []
    static statusCtrl := ""
    static selectedSquare := ""
    static boardState := []
    static selRow := 0
    static selCol := 0
    static turn := "white"
    static lastMove := ""
    static pieceMap := Map(
        "r", "♜", "R", "♖",
        "n", "♞", "N", "♘",
        "b", "♝", "B", "♗",
        "q", "♛", "Q", "♕",
        "k", "♚", "K", "♔",
        "p", "♟", "P", "♙"
    )
    static skill := 10
    static thinking := false
    static gameOver := false
    static engineFailed := false
    static strengthPending := true
    static uciMoves := []
    static exec := ""
    static skillList := ""
    static newBtn := ""
    static closeBtn := ""
    static helpBtn := ""
    static strengthLbl := ""

    static Init() {
        ChessApp.BuildInitialBoard()
        ChessApp.CreateGui()
        ChessApp.SetupHotkeys()
        ChessApp.UpdateBoard()
    }


    static BuildInitialBoard() {
        ChessApp.boardState := []
        defaultRows := [
            ["r","n","b","q","k","b","n","r"],
            ["p","p","p","p","p","p","p","p"],
            ["","","","","","","",""],
            ["","","","","","","",""],
            ["","","","","","","",""],
            ["","","","","","","",""],
            ["P","P","P","P","P","P","P","P"],
            ["R","N","B","Q","K","B","N","R"]
        ]
        for row in defaultRows {
            ChessApp.boardState.Push(row.Clone())
        }
        ChessApp.selectedSquare := ""
        ChessApp.selRow := 0
        ChessApp.selCol := 0
        ChessApp.turn := "white"
        ChessApp.lastMove := ""
        ChessApp.uciMoves := []
        ChessApp.gameOver := false
        ChessApp.thinking := false
    }

    static CreateGui() {
        if (ChessApp.gui) {
            ChessApp.gui.Destroy()
        }
        newGui := Gui("+Resize +MinSize560x640", "Chess Board")
        newGui.BackColor := "1b1b1b"
        newGui.SetFont("s10 c4488FF", "Segoe UI")

        newGui.Add("Text", "x20 y10 w520 Center cFFFFFF", "You play White. Stockfish plays Black.")

        ChessApp.boardButtons := []
        squareSize := 56
        baseX := 40
        baseY := 36
        Loop 8 {
            rowIndex := A_Index
            ChessApp.boardButtons.Push([])
            Loop 8 {
                colIndex := A_Index
                posX := baseX + (colIndex - 1) * squareSize
                posY := baseY + (rowIndex - 1) * squareSize
                isLight := Mod(rowIndex + colIndex, 2) = 0
                backOpt := isLight ? "Background0xF0D9B5" : "Background0xB58863"
                btn := newGui.Add("Button", Format("x{} y{} w{} h{} {}", posX, posY, squareSize, squareSize, backOpt), "")
                btn.SetFont("s24", "Segoe UI Symbol")
                btn.OnEvent("Click", ChessApp.OnSquareClick.Bind(ChessApp, rowIndex, colIndex))
                ChessApp.boardButtons[rowIndex].Push(btn)
            }
        }

        ChessApp.statusCtrl := newGui.Add("Text", "x40 y492 w448 h22 cFFFFFF", "White to move.")
        ChessApp.strengthLbl := newGui.Add("Text", "x40 y524 w100 h24 cFFFFFF", "AI strength")
        ChessApp.skillList := newGui.Add("DropDownList", "x144 y520 w340", ChessApp.SkillChoices())
        ChessApp.skillList.Value := ChessApp.skill + 1
        ChessApp.skillList.OnEvent("Change", (ctrl, *) => ChessApp.OnSkill(ctrl))
        ChessApp.helpBtn := newGui.Add("Button", "x242 y556 w76 h28", "Help")
        ChessApp.helpBtn.OnEvent("Click", (*) => ChessApp.OpenHelp())
        ChessApp.newBtn := newGui.Add("Button", "x328 y556 w80 h28", "New Game")
        ChessApp.newBtn.OnEvent("Click", (*) => ChessApp.ResetBoard())
        ChessApp.closeBtn := newGui.Add("Button", "x418 y556 w70 h28", "Close")
        ChessApp.closeBtn.OnEvent("Click", (*) => ChessApp.HideGui())

        newGui.OnEvent("Close", ChessApp.HideGui)
        newGui.OnEvent("Escape", ChessApp.HideGui)
        newGui.OnEvent("Size", (gui, minMax, width, height) => ChessApp.OnResize(gui, minMax, width, height))

        ChessApp.gui := newGui
        newGui.Show("w560 h640")
    }

    static SetupHotkeys() {
        static hotkeysRegistered := false
        if (hotkeysRegistered) {
            return
        }
        ; Global hotkey to launch/show the game (dg: Ctrl+Win+C - ^!c collides with other tools)
        Hotkey("^#c", (*) => ChessApp.ShowGui())

        ; Gameplay keys are window-scoped so n/Escape keep working
        ; in other apps while Chess runs in the background.
        HotIf((*) => WinActive("ahk_id " . ChessApp.gui.Hwnd))
        Hotkey("n", (*) => ChessApp.ResetBoard())
        Hotkey("F1", (*) => ChessApp.OpenHelp())
        Hotkey("Escape", (*) => ChessApp.HideGui())
        HotIf()
        hotkeysRegistered := true
    }

    static IsChessWindowActive() {
        if (!ChessApp.gui || !ChessApp.gui.Hwnd) {
            return false
        }
        return WinActive("ahk_id " . ChessApp.gui.Hwnd)
    }

    static ResetBoardIfActive() {
        if (ChessApp.IsChessWindowActive()) {
            ChessApp.ResetBoard()
        }
    }

    static OpenHelp(*) {
        try {
            ChessHelp.Show(ChessApp.gui.Hwnd)
        } catch as e {
            ChessApp.UpdateStatus("Help failed: " e.Message)
            try FileAppend(e.Message "`n", A_Temp "\chess_help_err.txt")
        }
    }

    static ShowGui(*) {
        if (ChessApp.gui) {
            ChessApp.gui.Show()
            WinActivate(ChessApp.gui.Hwnd)
        } else {
            ChessApp.Init()
        }
    }

    static UpdateBoard() {
        Loop ChessApp.boardState.Length {
            rowIndex := A_Index
            row := ChessApp.boardState[rowIndex]
            Loop row.Length {
                colIndex := A_Index
                piece := row[colIndex]
                button := ChessApp.boardButtons[rowIndex][colIndex]
                button.Text := piece = "" ? "" : (ChessApp.pieceMap.Has(piece) ? ChessApp.pieceMap[piece] : piece)
                ; Selected square gets a larger glyph so the selection is visible.
                if (ChessApp.selRow = rowIndex && ChessApp.selCol = colIndex) {
                    button.SetFont("s30", "Segoe UI Symbol")
                } else {
                    button.SetFont("s24", "Segoe UI Symbol")
                }
            }
        }
        ChessApp.UpdateStatus()
    }

    static UpdateStatus(extra := "") {
        if (!ChessApp.statusCtrl) {
            return
        }
        status := (ChessApp.turn = "white" ? "White" : "Black") . " to move."
        if (ChessApp.lastMove != "") {
            status .= " Last: " . ChessApp.lastMove
        }
        if (ChessApp.selRow) {
            status .= " Selected: " . ChessApp.SquareName(ChessApp.selRow, ChessApp.selCol)
        }
        if (extra != "") {
            status .= " - " . extra
        }
        ChessApp.statusCtrl.Text := status
    }

    static SquareName(r, c) {
        ranks := ["8","7","6","5","4","3","2","1"]
        files := ["a","b","c","d","e","f","g","h"]
        return files[c] . ranks[r]
    }

    static IsOwnPiece(piece) {
        if (piece = "") {
            return false
        }
        if (ChessApp.turn = "white") {
            return piece == StrUpper(piece)
        }
        return piece == StrLower(piece)
    }

    static OnSquareClick(rowIndex, colIndex, ctrl, info) {
        if (ChessApp.gameOver) {
            ChessApp.UpdateStatus("Game over. Press New Game.")
            return
        }
        if (ChessApp.thinking) {
            ChessApp.UpdateStatus("Stockfish is thinking.")
            return
        }
        if (ChessApp.turn = "black" && !ChessApp.engineFailed) {
            ChessApp.UpdateStatus("Stockfish to move.")
            return
        }
        piece := ChessApp.boardState[rowIndex][colIndex]
        ; Nothing selected: pick up one of the side-to-move's pieces.
        if (!ChessApp.selRow) {
            if (piece = "") {
                ChessApp.UpdateStatus("Empty square - select a " . ChessApp.turn . " piece.")
                return
            }
            if (!ChessApp.IsOwnPiece(piece)) {
                ChessApp.UpdateStatus("That's not yours - " . ChessApp.turn . " to move.")
                return
            }
            ChessApp.selRow := rowIndex
            ChessApp.selCol := colIndex
            ChessApp.selectedSquare := ChessApp.SquareName(rowIndex, colIndex)
            ChessApp.UpdateBoard()
            return
        }
        ; Clicked the selected square again: put the piece back down.
        if (rowIndex = ChessApp.selRow && colIndex = ChessApp.selCol) {
            ChessApp.selRow := 0
            ChessApp.selCol := 0
            ChessApp.selectedSquare := ""
            ChessApp.UpdateBoard()
            return
        }
        ; Clicked another own piece: switch selection to it.
        if (piece != "" && ChessApp.IsOwnPiece(piece)) {
            ChessApp.selRow := rowIndex
            ChessApp.selCol := colIndex
            ChessApp.selectedSquare := ChessApp.SquareName(rowIndex, colIndex)
            ChessApp.UpdateBoard()
            return
        }
        ; Otherwise: attempt the move.
        if (!ChessApp.IsLegalMove(ChessApp.selRow, ChessApp.selCol, rowIndex, colIndex)) {
            ChessApp.UpdateStatus("Illegal move for that piece.")
            return
        }
        ChessApp.DoMove(ChessApp.selRow, ChessApp.selCol, rowIndex, colIndex)
    }

    static DoMove(sr, sc, dr, dc) {
        piece := ChessApp.boardState[sr][sc]
        target := ChessApp.boardState[dr][dc]
        move := ChessApp.SquareName(sr, sc) . "-" . ChessApp.SquareName(dr, dc)
        if (target != "") {
            move .= " x" . target
        }
        ChessApp.boardState[dr][dc] := piece
        ChessApp.boardState[sr][sc] := ""
        ; Pawn promotion: auto-queen (no promotion dialog yet).
        if ((piece = "P" && dr = 1) || (piece = "p" && dr = 8)) {
            ChessApp.boardState[dr][dc] := (piece = "P") ? "Q" : "q"
            move .= "=Q"
        }
        uci := ChessApp.SquareName(sr, sc) . ChessApp.SquareName(dr, dc)
        if ((piece = "P" && dr = 1) || (piece = "p" && dr = 8)) {
            uci .= "q"
        }
        ChessApp.uciMoves.Push(uci)
        ChessApp.AppendLog("move " uci)
        ChessApp.lastMove := move
        ChessApp.turn := (ChessApp.turn = "white") ? "black" : "white"
        ChessApp.selRow := 0
        ChessApp.selCol := 0
        ChessApp.selectedSquare := ""
        ChessApp.UpdateBoard()
        ChessApp.AfterMove()
    }

    ; Movement rules only. Check is applied by IsLegalMove.
    ; No castling and no en passant for the human.
    static IsLegalMove(sr, sc, dr, dc) {
        if (!ChessApp.PseudoLegal(sr, sc, dr, dc)) {
            return false
        }
        return !ChessApp.MoveLeavesKingInCheck(sr, sc, dr, dc)
    }

    static PseudoLegal(sr, sc, dr, dc) {
        if (sr = dr && sc = dc) {
            return false
        }
        piece := ChessApp.boardState[sr][sc]
        target := ChessApp.boardState[dr][dc]
        if (piece = "") {
            return false
        }
        white := (piece == StrUpper(piece))
        if (target != "") {
            targetWhite := (target == StrUpper(target))
            if (targetWhite = white) {
                return false
            }
        }
        dRow := dr - sr
        dCol := dc - sc
        aRow := Abs(dRow)
        aCol := Abs(dCol)
        pl := StrLower(piece)
        if (pl = "p") {
            dir := white ? -1 : 1
            startRow := white ? 7 : 2
            if (dCol = 0) {
                if (dRow = dir && target = "") {
                    return true
                }
                if (dRow = 2 * dir && sr = startRow && target = "" && ChessApp.boardState[sr + dir][sc] = "") {
                    return true
                }
                return false
            }
            if (aCol = 1 && dRow = dir && target != "") {
                return true
            }
            return false
        }
        if (pl = "n") {
            return (aRow = 1 && aCol = 2) || (aRow = 2 && aCol = 1)
        }
        if (pl = "b") {
            return aRow = aCol && ChessApp.PathClear(sr, sc, dr, dc)
        }
        if (pl = "r") {
            return (dRow = 0 || dCol = 0) && ChessApp.PathClear(sr, sc, dr, dc)
        }
        if (pl = "q") {
            return (dRow = 0 || dCol = 0 || aRow = aCol) && ChessApp.PathClear(sr, sc, dr, dc)
        }
        if (pl = "k") {
            return aRow <= 1 && aCol <= 1
        }
        return false
    }

    static PathClear(sr, sc, dr, dc) {
        if (dr > sr) {
            stepR := 1
        } else if (dr < sr) {
            stepR := -1
        } else {
            stepR := 0
        }
        if (dc > sc) {
            stepC := 1
        } else if (dc < sc) {
            stepC := -1
        } else {
            stepC := 0
        }
        rr := sr + stepR
        cc := sc + stepC
        while (rr != dr || cc != dc) {
            if (ChessApp.boardState[rr][cc] != "") {
                return false
            }
            rr += stepR
            cc += stepC
        }
        return true
    }

    static ResetBoard() {
        if (ChessApp.thinking) {
            return
        }
        ChessApp.BuildInitialBoard()
        ChessApp.engineFailed := false
        ChessApp.strengthPending := true
        ChessApp.UpdateBoard()
        ChessApp.UpdateStatus("Board reset")
        if (ChessApp.EngineAlive()) {
            ChessApp.SendEngine("ucinewgame")
        }
    }

    static HideGui(*) {
        if (ChessApp.gui) {
            ChessApp.gui.Hide()
            ChessApp.UpdateStatus("GUI hidden – press Ctrl+Win+C to reopen.")
        }
    }

    static OnResize(gui, minMax, newW, newH) {
        if (!ChessApp.boardButtons.Length) {
            return
        }
        usableW := newW - 24
        usableH := newH - 150
        if (usableW < 160 || usableH < 160) {
            return
        }
        squareSize := Min(usableW, usableH) // 8
        baseX := (newW - (squareSize * 8)) // 2
        baseY := 36

        Loop ChessApp.boardButtons.Length {
            rowIndex := A_Index
            row := ChessApp.boardButtons[rowIndex]
            Loop row.Length {
                colIndex := A_Index
                btn := row[colIndex]
                px := baseX + (colIndex - 1) * squareSize
                py := baseY + (rowIndex - 1) * squareSize
                btn.Move(px, py, squareSize, squareSize)
            }
        }
        bottom := baseY + squareSize * 8
        if (ChessApp.statusCtrl) {
            ChessApp.statusCtrl.Move(baseX, bottom + 8, squareSize * 8, 22)
        }
        if (ChessApp.strengthLbl) {
            ChessApp.strengthLbl.Move(baseX, bottom + 34, 100, 24)
        }
        if (ChessApp.skillList) {
            ChessApp.skillList.Move(baseX + 104, bottom + 30, squareSize * 8 - 104, 220)
        }
        if (ChessApp.helpBtn) {
            ChessApp.helpBtn.Move(baseX + squareSize * 8 - 246, bottom + 64, 76, 28)
        }
        if (ChessApp.newBtn) {
            ChessApp.newBtn.Move(baseX + squareSize * 8 - 160, bottom + 64, 80, 28)
        }
        if (ChessApp.closeBtn) {
            ChessApp.closeBtn.Move(baseX + squareSize * 8 - 74, bottom + 64, 70, 28)
        }
    }

    static SkillChoices() {
        choices := []
        Loop 21 {
            choices.Push(ChessApp.SkillText(A_Index - 1))
        }
        return choices
    }

    static SkillText(skill) {
        elo := 1320 + Round(1870 * skill / 20)
        if (skill <= 4) {
            band := "Beginner"
        } else if (skill <= 8) {
            band := "Casual"
        } else if (skill <= 12) {
            band := "Club"
        } else if (skill <= 16) {
            band := "Strong"
        } else if (skill < 20) {
            band := "Master"
        } else {
            band := "Full"
        }
        return skill "   " band "   Elo " elo
    }

    static OnSkill(ctrl) {
        ChessApp.skill := ctrl.Value - 1
        ChessApp.strengthPending := true
    }

    static AfterMove() {
        if (ChessApp.gameOver) {
            return
        }
        sideWhite := (ChessApp.turn = "white")
        inCheck := ChessApp.KingInCheck(sideWhite)
        if (!ChessApp.HasLegalMove()) {
            ChessApp.gameOver := true
            if (inCheck) {
                winner := sideWhite ? "Stockfish wins." : "You win."
                ChessApp.UpdateStatus("Checkmate. " winner)
            } else {
                ChessApp.UpdateStatus("Stalemate.")
            }
            return
        }
        if (inCheck) {
            ChessApp.UpdateStatus("Check.")
        }
        if (ChessApp.turn = "black" && !ChessApp.engineFailed) {
            ChessApp.thinking := true
            ChessApp.UpdateStatus("Stockfish is thinking.")
            SetTimer((*) => ChessApp.EngineReply(), -40)
        }
    }

    static EngineReply() {
        if (ChessApp.turn != "black" || ChessApp.gameOver) {
            ChessApp.thinking := false
            return
        }
        if (!ChessApp.EnsureEngine()) {
            ChessApp.thinking := false
            ChessApp.engineFailed := true
            ChessApp.UpdateStatus("Stockfish did not start. You can move Black.")
            return
        }
        ChessApp.ApplyStrength()
        move := ChessApp.AskBestMove()
        ChessApp.thinking := false
        if (move = "" || move = "(none)") {
            ChessApp.UpdateStatus("Stockfish returned no move.")
            return
        }
        ChessApp.AppendLog("stockfish " move)
        if (!ChessApp.ApplyUci(move)) {
            ChessApp.UpdateStatus("Could not play " move)
            return
        }
        ChessApp.AfterMove()
    }

    static StopEngine() {
        try {
            if (ChessApp.EngineAlive()) {
                ChessApp.SendEngine("quit")
            }
        } catch {
        }
    }

    static EngineAlive() {
        try {
            return ChessApp.exec != "" && ChessApp.exec.Status = 0
        } catch {
            return false
        }
    }

    static EnsureEngine() {
        if (ChessApp.EngineAlive()) {
            return true
        }
        path := A_ScriptDir "\stockfish.exe"
        if (!FileExist(path)) {
            ChessApp.AppendLog("missing " path)
            return false
        }
        try {
            shell := ComObject("WScript.Shell")
            ChessApp.exec := shell.Exec(Format('"{1}"', path))
            ChessApp.SendEngine("uci")
            if (ChessApp.WaitEngine("uciok", 8000) = "") {
                return false
            }
            ChessApp.strengthPending := true
            ChessApp.engineFailed := false
            return true
        } catch as e {
            ChessApp.AppendLog("engine: " e.Message)
            return false
        }
    }

    static ApplyStrength() {
        if (!ChessApp.strengthPending || !ChessApp.EngineAlive()) {
            return
        }
        skill := ChessApp.skill
        if (skill >= 20) {
            ChessApp.SendEngine("setoption name UCI_LimitStrength value false")
            ChessApp.SendEngine("setoption name Skill Level value 20")
        } else {
            elo := 1320 + Round(1870 * skill / 20)
            ChessApp.SendEngine("setoption name UCI_LimitStrength value true")
            ChessApp.SendEngine("setoption name UCI_Elo value " elo)
            ChessApp.SendEngine("setoption name Skill Level value " skill)
        }
        ChessApp.SendEngine("isready")
        ChessApp.WaitEngine("readyok", 5000)
        ChessApp.strengthPending := false
    }

    static AskBestMove() {
        pos := "position startpos"
        if (ChessApp.uciMoves.Length) {
            pos .= " moves"
            for m in ChessApp.uciMoves {
                pos .= " " m
            }
        }
        ChessApp.SendEngine(pos)
        ms := 200 + ChessApp.skill * 40
        ChessApp.SendEngine("go movetime " ms)
        line := ChessApp.WaitEngine("bestmove", 15000)
        if (!RegExMatch(line, "bestmove\s+(\S+)", &found)) {
            return ""
        }
        return found[1]
    }

    static SendEngine(line) {
        ChessApp.exec.StdIn.WriteLine(line)
    }

    static WaitEngine(token, timeout) {
        start := A_TickCount
        while (A_TickCount - start < timeout) {
            if (!ChessApp.EngineAlive()) {
                return ""
            }
            line := ChessApp.exec.StdOut.ReadLine()
            if (InStr(line, token) = 1) {
                return line
            }
        }
        return ""
    }

    static ApplyUci(uci) {
        if (StrLen(uci) < 4) {
            return false
        }
        sc := Ord(SubStr(uci, 1, 1)) - Ord("a") + 1
        sr := 9 - Integer(SubStr(uci, 2, 1))
        dc := Ord(SubStr(uci, 3, 1)) - Ord("a") + 1
        dr := 9 - Integer(SubStr(uci, 4, 1))
        if (sr < 1 || sr > 8 || sc < 1 || sc > 8 || dr < 1 || dr > 8 || dc < 1 || dc > 8) {
            return false
        }
        piece := ChessApp.boardState[sr][sc]
        if (piece = "") {
            return false
        }
        target := ChessApp.boardState[dr][dc]
        if (StrLower(piece) = "p" && sc != dc && target = "") {
            ChessApp.boardState[sr][dc] := ""
        }
        ChessApp.boardState[dr][dc] := piece
        ChessApp.boardState[sr][sc] := ""
        if (StrLower(piece) = "k" && Abs(dc - sc) = 2) {
            if (dc = 7) {
                ChessApp.boardState[sr][6] := ChessApp.boardState[sr][8]
                ChessApp.boardState[sr][8] := ""
            } else if (dc = 3) {
                ChessApp.boardState[sr][4] := ChessApp.boardState[sr][1]
                ChessApp.boardState[sr][1] := ""
            }
        }
        if (StrLen(uci) >= 5) {
            promo := SubStr(uci, 5, 1)
            white := (piece == StrUpper(piece))
            ChessApp.boardState[dr][dc] := white ? StrUpper(promo) : StrLower(promo)
        }
        ChessApp.uciMoves.Push(uci)
        ChessApp.lastMove := uci
        ChessApp.turn := (ChessApp.turn = "white") ? "black" : "white"
        ChessApp.selRow := 0
        ChessApp.selCol := 0
        ChessApp.selectedSquare := ""
        ChessApp.UpdateBoard()
        return true
    }

    static MoveLeavesKingInCheck(sr, sc, dr, dc) {
        piece := ChessApp.boardState[sr][sc]
        target := ChessApp.boardState[dr][dc]
        white := (piece == StrUpper(piece))
        ChessApp.boardState[dr][dc] := piece
        ChessApp.boardState[sr][sc] := ""
        if ((piece = "P" && dr = 1) || (piece = "p" && dr = 8)) {
            ChessApp.boardState[dr][dc] := white ? "Q" : "q"
        }
        inCheck := false
        try {
            inCheck := ChessApp.KingInCheck(white)
        } finally {
            ChessApp.boardState[sr][sc] := piece
            ChessApp.boardState[dr][dc] := target
        }
        return inCheck
    }

    static KingInCheck(white) {
        king := white ? "K" : "k"
        Loop 8 {
            r := A_Index
            Loop 8 {
                c := A_Index
                if (ChessApp.boardState[r][c] == king) {
                    return ChessApp.SquareAttacked(r, c, !white)
                }
            }
        }
        return false
    }

    static SquareAttacked(row, col, byWhite) {
        Loop 8 {
            r := A_Index
            Loop 8 {
                c := A_Index
                piece := ChessApp.boardState[r][c]
                if (piece = "") {
                    continue
                }
                pieceWhite := (piece == StrUpper(piece))
                if (pieceWhite != byWhite) {
                    continue
                }
                if (ChessApp.Attacks(r, c, row, col)) {
                    return true
                }
            }
        }
        return false
    }

    static Attacks(sr, sc, dr, dc) {
        if (sr = dr && sc = dc) {
            return false
        }
        piece := ChessApp.boardState[sr][sc]
        dRow := dr - sr
        dCol := dc - sc
        aRow := Abs(dRow)
        aCol := Abs(dCol)
        pl := StrLower(piece)
        white := (piece == StrUpper(piece))
        if (pl = "p") {
            dir := white ? -1 : 1
            return aCol = 1 && dRow = dir
        }
        if (pl = "n") {
            return (aRow = 1 && aCol = 2) || (aRow = 2 && aCol = 1)
        }
        if (pl = "b") {
            return aRow = aCol && ChessApp.PathClear(sr, sc, dr, dc)
        }
        if (pl = "r") {
            return (dRow = 0 || dCol = 0) && ChessApp.PathClear(sr, sc, dr, dc)
        }
        if (pl = "q") {
            return (dRow = 0 || dCol = 0 || aRow = aCol) && ChessApp.PathClear(sr, sc, dr, dc)
        }
        if (pl = "k") {
            return aRow <= 1 && aCol <= 1
        }
        return false
    }

    static HasLegalMove() {
        Loop 8 {
            r := A_Index
            Loop 8 {
                c := A_Index
                if (!ChessApp.IsOwnPiece(ChessApp.boardState[r][c])) {
                    continue
                }
                Loop 8 {
                    dr := A_Index
                    Loop 8 {
                        dc := A_Index
                        if (ChessApp.IsLegalMove(r, c, dr, dc)) {
                            return true
                        }
                    }
                }
            }
        }
        return false
    }

    static AppendLog(message) {
        timestamp := FormatTime(A_Now, "HH:mm:ss")
        logMsg := "[" . timestamp . "] " . message . "`n"
        try {
            FileAppend(logMsg, A_ScriptDir "\chess_stockfish.log", "UTF-8")
        } catch {
            ; Ignore file logging errors
        }
        OutputDebug(logMsg)
    }
}

ChessApp.Init()

OnExit((*) => ChessApp.StopEngine())
OnExit((*) => ChessApp.AppendLog("Script exiting."))

