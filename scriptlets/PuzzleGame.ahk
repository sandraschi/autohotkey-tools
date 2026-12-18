#Requires AutoHotkey v2.0+
#SingleInstance Force
#Include %A_ScriptDir%\lib\ScriptletErrorHandler.ahk

; @name: Puzzle Game
; @description: Classic 4x4 sliding-tile (15-puzzle) game with move counter, shuffle and reset.
; @category: games
; @hotkeys: ^!p toggle, s shuffle, r reset, Escape hide
; @tag: games, puzzle, sliding-tile

OnError(LogError)

class PuzzleApp {
    static gui := ""
    static titleCtrl := ""
    static statusCtrl := ""
    static movesCtrl := ""
    static shuffleBtn := ""
    static resetBtn := ""
    static well := ""
    static buttons := []
    static clickList := []
    static board := []
    static empty := {row: 4, col: 4}
    static size := 4
    static moves := 0
    static tileFont := 0

    static bg := "12141C"
    static wellBg := "0C0E14"
    static tileBg := "F3EDE4"
    static tileFg := "1C1917"
    static solvedBg := "DDF3E4"
    static solvedFg := "14532D"
    static ink := "F5F2EC"
    static muted := "A8A29E"

    static Init() {
        PuzzleApp.BuildBoard()
        PuzzleApp.Listen()
        PuzzleApp.CreateGui()
        PuzzleApp.SetupHotkeys()
        PuzzleApp.UpdateBoard()
        PuzzleApp.UpdateStatus("Shuffle, then slide the tiles into order.")
    }

    static BuildBoard() {
        PuzzleApp.board := []
        value := 1
        Loop PuzzleApp.size {
            row := []
            Loop PuzzleApp.size {
                row.Push(value)
                value++
            }
            PuzzleApp.board.Push(row)
        }
        PuzzleApp.board[PuzzleApp.size][PuzzleApp.size] := 0
        PuzzleApp.empty := {row: PuzzleApp.size, col: PuzzleApp.size}
        PuzzleApp.moves := 0
    }

    static CreateGui() {
        newGui := Gui("+Resize +MinSize400x480", "Fifteen")
        newGui.BackColor := PuzzleApp.bg
        newGui.MarginX := 0
        newGui.MarginY := 0
        newGui.SetFont("s11 c" PuzzleApp.ink, "Segoe UI")

        PuzzleApp.titleCtrl := newGui.Add("Text", "x24 y18 w200 h32 Background" PuzzleApp.bg, "Fifteen")
        PuzzleApp.titleCtrl.SetFont("s20 c" PuzzleApp.ink, "Segoe UI")

        PuzzleApp.movesCtrl := newGui.Add("Text", "x240 y26 w160 h24 Right Background" PuzzleApp.bg " c" PuzzleApp.muted, "0 moves")
        PuzzleApp.movesCtrl.SetFont("s11 c" PuzzleApp.muted, "Segoe UI")

        PuzzleApp.shuffleBtn := PuzzleApp.MakeChip(newGui, 24, 58, 108, 32, "7C6AF5", "F7F5FF", "Shuffle", "shuffle")
        PuzzleApp.resetBtn := PuzzleApp.MakeChip(newGui, 142, 58, 96, 32, "232733", PuzzleApp.ink, "Reset", "reset")

        PuzzleApp.well := newGui.Add("Text", "x0 y0 w10 h10 Background" PuzzleApp.wellBg, "")

        PuzzleApp.buttons := []
        Loop PuzzleApp.size {
            rowIndex := A_Index
            PuzzleApp.buttons.Push([])
            Loop PuzzleApp.size {
                colIndex := A_Index
                tile := newGui.Add("Text", "x0 y0 w10 h10 Center +0x200 +0x100 Background" PuzzleApp.tileBg " c" PuzzleApp.tileFg, "")
                tile.SetFont("s18 Bold c" PuzzleApp.tileFg, "Segoe UI")
                PuzzleApp.TrackTile(tile, rowIndex, colIndex)
                PuzzleApp.buttons[rowIndex].Push(tile)
            }
        }

        PuzzleApp.statusCtrl := newGui.Add("Text", "x24 y400 w360 h24 Center Background" PuzzleApp.bg " c" PuzzleApp.muted, "")
        PuzzleApp.statusCtrl.SetFont("s11 c" PuzzleApp.muted, "Segoe UI")

        newGui.OnEvent("Close", PuzzleApp.HideGui)
        newGui.OnEvent("Escape", PuzzleApp.HideGui)
        newGui.OnEvent("Size", (gui, minMax, width, height) => PuzzleApp.OnResize(gui, minMax, width, height))

        PuzzleApp.gui := newGui
        newGui.Show("w440 h560")
    }

    static MakeChip(parent, x, y, w, h, bg, fg, label, kind) {
        chip := parent.Add("Text", Format("x{} y{} w{} h{} Center +0x200 +0x100 Background{} c{}", x, y, w, h, bg, fg), label)
        chip.SetFont("s11 c" fg, "Segoe UI")
        PuzzleApp.TrackAction(chip, kind)
        return chip
    }

    ; Text controls on this build do not send the click notification, so the
    ; mouse message is handled directly.
    static Listen() {
        static armed := false
        if (!armed) {
            OnMessage(0x201, OnPuzzleMouse)
            armed := true
        }
    }

    static TrackTile(ctrl, row, col) {
        PuzzleApp.clickList.Push({hwnd: ctrl.Hwnd, kind: "tile", row: row, col: col})
    }

    static TrackAction(ctrl, kind) {
        PuzzleApp.clickList.Push({hwnd: ctrl.Hwnd, kind: kind})
    }

    static OnMouseDown(wParam, lParam, msg, hwnd) {
        for item in PuzzleApp.clickList {
            if (item.hwnd = hwnd) {
                if (item.kind = "tile") {
                    PuzzleApp.OnTile(item.row, item.col)
                } else if (item.kind = "shuffle") {
                    PuzzleApp.Shuffle(80)
                } else if (item.kind = "reset") {
                    PuzzleApp.ResetGame()
                }
                return
            }
        }
    }

    static SetupHotkeys() {
        static registered := false
        if (registered) {
            return
        }
        ; Global hotkey to launch/show the game (dg: Ctrl+Win+U for pUzzle - ^!p collides with macro_recorder)
        Hotkey("^#u", (*) => PuzzleApp.ShowGui())

        ; Gameplay keys are window-scoped so s/r/Escape keep working
        ; in other apps while the puzzle runs in the background.
        HotIf((*) => WinActive("ahk_id " . PuzzleApp.gui.Hwnd))
        Hotkey("s", (*) => PuzzleApp.Shuffle(80))
        Hotkey("r", (*) => PuzzleApp.ResetGame())
        Hotkey("Escape", (*) => PuzzleApp.HideGui())
        HotIf()
        registered := true
    }

    static IsPuzzleWindowActive() {
        if (!PuzzleApp.gui || !PuzzleApp.gui.Hwnd) {
            return false
        }
        return WinActive("ahk_id " . PuzzleApp.gui.Hwnd)
    }

    static ShuffleIfActive(count) {
        if (PuzzleApp.IsPuzzleWindowActive()) {
            PuzzleApp.Shuffle(count)
        }
    }

    static ResetGameIfActive() {
        if (PuzzleApp.IsPuzzleWindowActive()) {
            PuzzleApp.ResetGame()
        }
    }

    static ShowGui() {
        if (!PuzzleApp.gui) {
            PuzzleApp.CreateGui()
        }
        PuzzleApp.gui.Show()
    }

    static HideGui(*) {
        if (PuzzleApp.gui) {
            PuzzleApp.gui.Hide()
        }
    }

    static ResetGame() {
        PuzzleApp.BuildBoard()
        PuzzleApp.UpdateBoard()
        PuzzleApp.UpdateStatus("Back to the solved board.")
    }

    static Shuffle(count) {
        directions := [[-1,0],[1,0],[0,-1],[0,1]]
        Loop count {
            valid := []
            for dir in directions {
                newRow := PuzzleApp.empty.row + dir[1]
                newCol := PuzzleApp.empty.col + dir[2]
                if (newRow >= 1 && newRow <= PuzzleApp.size && newCol >= 1 && newCol <= PuzzleApp.size) {
                    valid.Push(dir)
                }
            }
            if (valid.Length = 0) {
                continue
            }
            idx := Random(1, valid.Length)
            dir := valid[idx]
            PuzzleApp.SwapWithEmpty(PuzzleApp.empty.row + dir[1], PuzzleApp.empty.col + dir[2])
        }
        PuzzleApp.moves := 0
        PuzzleApp.UpdateBoard()
        PuzzleApp.UpdateStatus("Slide a tile into the gap.")
    }

    static SwapWithEmpty(row, col) {
        temp := PuzzleApp.board[row][col]
        PuzzleApp.board[row][col] := 0
        PuzzleApp.board[PuzzleApp.empty.row][PuzzleApp.empty.col] := temp
        PuzzleApp.empty := {row: row, col: col}
    }

    static OnTile(row, col, *) {
        if (Abs(row - PuzzleApp.empty.row) + Abs(col - PuzzleApp.empty.col) != 1) {
            return
        }
        PuzzleApp.SwapWithEmpty(row, col)
        PuzzleApp.moves++
        PuzzleApp.UpdateBoard()
        if (PuzzleApp.IsSolved()) {
            PuzzleApp.UpdateStatus("Solved in " PuzzleApp.moves " moves.")
        }
    }

    static UpdateBoard() {
        solved := PuzzleApp.IsSolved() && PuzzleApp.moves > 0
        bg := solved ? PuzzleApp.solvedBg : PuzzleApp.tileBg
        fg := solved ? PuzzleApp.solvedFg : PuzzleApp.tileFg
        Loop PuzzleApp.size {
            rowIndex := A_Index
            Loop PuzzleApp.size {
                colIndex := A_Index
                value := PuzzleApp.board[rowIndex][colIndex]
                tile := PuzzleApp.buttons[rowIndex][colIndex]
                if (value = 0) {
                    tile.Text := ""
                    tile.Opt("+0x100 Background" PuzzleApp.wellBg)
                } else {
                    tile.Text := value
                    tile.Opt("+0x100 Background" bg " c" fg)
                }
            }
        }
        if (PuzzleApp.movesCtrl) {
            n := PuzzleApp.moves
        PuzzleApp.movesCtrl.Text := (n = 1) ? "1 move" : (n . " moves")
        }
    }

    static IsSolved() {
        expected := 1
        Loop PuzzleApp.size {
            rowIndex := A_Index
            Loop PuzzleApp.size {
                colIndex := A_Index
                value := PuzzleApp.board[rowIndex][colIndex]
                if (rowIndex = PuzzleApp.size && colIndex = PuzzleApp.size) {
                    return value = 0
                }
                if (value != expected) {
                    return false
                }
                expected++
            }
        }
        return true
    }

    static UpdateStatus(message) {
        if (PuzzleApp.statusCtrl) {
            PuzzleApp.statusCtrl.Text := message
        }
    }

    static OnResize(gui, minMax, width, height) {
        if (minMax = -1 || !PuzzleApp.boardCtrlExists()) {
            return
        }
        PuzzleApp.Relayout(width, height)
    }

    static Relayout(w, h) {
        pad := 22
        top := 108
        bottom := 52
        gap := 10
        wellPad := 16
        maxBoard := Min(w - 36, h - top - bottom)
        if (maxBoard < 160) {
            maxBoard := 160
        }
        tile := Floor((maxBoard - gap * 3) / 4)
        if (tile < 36) {
            tile := 36
        }
        board := tile * 4 + gap * 3
        wellW := board + wellPad * 2
        wellH := board + wellPad * 2
        wellX := Floor((w - wellW) / 2)
        wellY := top
        if (PuzzleApp.well) {
            PuzzleApp.well.Move(wellX, wellY, wellW, wellH)
        }
        ox := wellX + wellPad
        oy := wellY + wellPad
        fontSize := tile >= 88 ? 22 : (tile >= 64 ? 18 : 14)
        resizeFont := fontSize != PuzzleApp.tileFont
        if (resizeFont) {
            PuzzleApp.tileFont := fontSize
        }
        Loop PuzzleApp.size {
            r := A_Index
            Loop PuzzleApp.size {
                c := A_Index
                x := ox + (c - 1) * (tile + gap)
                y := oy + (r - 1) * (tile + gap)
                ctrl := PuzzleApp.buttons[r][c]
                ctrl.Move(x, y, tile, tile)
                if (resizeFont) {
                    ctrl.SetFont("s" fontSize " Bold c" PuzzleApp.tileFg, "Segoe UI")
                }
            }
        }
        if (resizeFont) {
            PuzzleApp.UpdateBoard()
        }
        if (PuzzleApp.movesCtrl) {
            PuzzleApp.movesCtrl.Move(w - 184, 26, 160, 24)
        }
        if (PuzzleApp.statusCtrl) {
            PuzzleApp.statusCtrl.Move(pad, wellY + wellH + 16, w - pad * 2, 24)
        }
        ; Move() puts the well above the tiles. Clicks then hit the plate
        ; instead of the number.
        PuzzleApp.SendToBack(PuzzleApp.well)
    }

    static SendToBack(ctrl) {
        if (ctrl) {
            DllCall("SetWindowPos", "ptr", ctrl.Hwnd, "ptr", 1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x13)
        }
    }

    static boardCtrlExists() {
        return PuzzleApp.buttons.Length > 0
    }
}

OnPuzzleMouse(wParam, lParam, msg, hwnd) {
    PuzzleApp.OnMouseDown(wParam, lParam, msg, hwnd)
}

PuzzleApp.Init()

OnExit((*) => PuzzleApp.UpdateStatus(""))
