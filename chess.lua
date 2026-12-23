local PROTOCOL = "cct_chess_v1"

local mon = peripheral.find("monitor")
local modem = peripheral.find("modem")
local display = mon or term

if mon then
  mon.setTextScale(1)
  mon.setBackgroundColor(colors.black)
  mon.setTextColor(colors.white)
  mon.clear()
end

local files = { "a", "b", "c", "d", "e", "f", "g", "h" }
local fileToCol = { a = 1, b = 2, c = 3, d = 4, e = 5, f = 6, g = 7, h = 8 }

local pieceGlyphs = {
  wP = "P", wR = "R", wN = "N", wB = "B", wQ = "Q", wK = "K",
  bP = "p", bR = "r", bN = "n", bB = "b", bQ = "q", bK = "k"
}

local function cloneState(st)
  local b = {}
  for r = 1, 8 do
    b[r] = {}
    for c = 1, 8 do
      b[r][c] = st.board[r][c]
    end
  end
  return {
    board = b,
    turn = st.turn,
    castling = {
      wK = st.castling.wK, wQ = st.castling.wQ,
      bK = st.castling.bK, bQ = st.castling.bQ
    },
    enPassant = st.enPassant and { r = st.enPassant.r, c = st.enPassant.c } or nil,
    status = st.status
  }
end

local function newGameState()
  local back = { "R", "N", "B", "Q", "K", "B", "N", "R" }
  local b = {}
  for r = 1, 8 do
    b[r] = {}
    for c = 1, 8 do b[r][c] = false end
  end
  for c = 1, 8 do
    b[1][c] = "w" .. back[c]
    b[2][c] = "wP"
    b[7][c] = "bP"
    b[8][c] = "b" .. back[c]
  end
  return {
    board = b,
    turn = "w",
    castling = { wK = true, wQ = true, bK = true, bQ = true },
    enPassant = nil,
    status = ""
  }
end

local function inBounds(r, c)
  return r >= 1 and r <= 8 and c >= 1 and c <= 8
end

local function colorOf(p)
  return p and p:sub(1, 1) or nil
end

local function typeOf(p)
  return p and p:sub(2, 2) or nil
end

local function findKing(board, side)
  for r = 1, 8 do
    for c = 1, 8 do
      if board[r][c] == side .. "K" then
        return r, c
      end
    end
  end
  return nil, nil
end

local function isSquareAttacked(board, tr, tc, bySide)
  local pDir = (bySide == "w") and 1 or -1
  local pr = tr - pDir
  if inBounds(pr, tc - 1) and board[pr][tc - 1] == bySide .. "P" then return true end
  if inBounds(pr, tc + 1) and board[pr][tc + 1] == bySide .. "P" then return true end

  local knightJumps = {
    { -2, -1 }, { -2, 1 }, { -1, -2 }, { -1, 2 },
    { 1, -2 },  { 1, 2 },  { 2, -1 },  { 2, 1 }
  }
  for _, d in ipairs(knightJumps) do
    local nr, nc = tr + d[1], tc + d[2]
    if inBounds(nr, nc) and board[nr][nc] == bySide .. "N" then return true end
  end

  local orth = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
  for _, d in ipairs(orth) do
    local nr, nc = tr + d[1], tc + d[2]
    while inBounds(nr, nc) do
      local p = board[nr][nc]
      if p then
        local pt = typeOf(p)
        if colorOf(p) == bySide and (pt == "R" or pt == "Q") then return true end
        break
      end
      nr, nc = nr + d[1], nc + d[2]
    end
  end

  local diag = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
  for _, d in ipairs(diag) do
    local nr, nc = tr + d[1], tc + d[2]
    while inBounds(nr, nc) do
      local p = board[nr][nc]
      if p then
        local pt = typeOf(p)
        if colorOf(p) == bySide and (pt == "B" or pt == "Q") then return true end
        break
      end
      nr, nc = nr + d[1], nc + d[2]
    end
  end

  for dr = -1, 1 do
    for dc = -1, 1 do
      if dr ~= 0 or dc ~= 0 then
        local nr, nc = tr + dr, tc + dc
        if inBounds(nr, nc) and board[nr][nc] == bySide .. "K" then return true end
      end
    end
  end

  return false
end

local function isInCheck(board, side)
  local kr, kc = findKing(board, side)
  if not kr then return false end
  return isSquareAttacked(board, kr, kc, side == "w" and "b" or "w")
end

-- Generates pseudo-legal moves before filtering out moves leaving own king in check
local function pseudoMovesForSquare(st, r, c)
  local p = st.board[r][c]
  if not p then return {} end
  local side = colorOf(p)
  local pt = typeOf(p)
  local enemy = side == "w" and "b" or "w"
  local moves = {}

  local function addMove(tr, tc, opts)
    opts = opts or {}
    table.insert(moves, {
      fr = r, fc = c, tr = tr, tc = tc,
      castle = opts.castle,
      enPassant = opts.enPassant,
      doublePawn = opts.doublePawn
    })
  end

  if pt == "P" then
    local dir = (side == "w") and 1 or -1
    local startRow = (side == "w") and 2 or 7
    local nr = r + dir
    if inBounds(nr, c) and not st.board[nr][c] then
      addMove(nr, c)
      if r == startRow and not st.board[r + 2 * dir][c] then
        addMove(r + 2 * dir, c, { doublePawn = true })
      end
    end
    for _, dc in ipairs({ -1, 1 }) do
      local nc = c + dc
      if inBounds(nr, nc) then
        if st.board[nr][nc] and colorOf(st.board[nr][nc]) == enemy then
          addMove(nr, nc)
        elseif st.enPassant and st.enPassant.r == nr and st.enPassant.c == nc then
          addMove(nr, nc, { enPassant = true })
        end
      end
    end
  elseif pt == "N" then
    local jumps = {
      { -2, -1 }, { -2, 1 }, { -1, -2 }, { -1, 2 },
      { 1, -2 },  { 1, 2 },  { 2, -1 },  { 2, 1 }
    }
    for _, d in ipairs(jumps) do
      local nr, nc = r + d[1], c + d[2]
      if inBounds(nr, nc) and colorOf(st.board[nr][nc]) ~= side then
        addMove(nr, nc)
      end
    end
  elseif pt == "K" then
    for dr = -1, 1 do
      for dc = -1, 1 do
        if dr ~= 0 or dc ~= 0 then
          local nr, nc = r + dr, c + dc
          if inBounds(nr, nc) and colorOf(st.board[nr][nc]) ~= side then
            addMove(nr, nc)
          end
        end
      end
    end
    local homeRow = (side == "w") and 1 or 8
    if r == homeRow and c == 5 and not isInCheck(st.board, side) then
      local ksRight = (side == "w") and st.castling.wK or st.castling.bK
      if ksRight and not st.board[homeRow][6] and not st.board[homeRow][7]
         and st.board[homeRow][8] == side .. "R"
         and not isSquareAttacked(st.board, homeRow, 6, enemy)
         and not isSquareAttacked(st.board, homeRow, 7, enemy) then
        addMove(homeRow, 7, { castle = "K" })
      end
      local qsRight = (side == "w") and st.castling.wQ or st.castling.bQ
      if qsRight and not st.board[homeRow][4] and not st.board[homeRow][3] and not st.board[homeRow][2]
         and st.board[homeRow][1] == side .. "R"
         and not isSquareAttacked(st.board, homeRow, 4, enemy)
         and not isSquareAttacked(st.board, homeRow, 3, enemy) then
        addMove(homeRow, 3, { castle = "Q" })
      end
    end
  else
    local dirs = {}
    if pt == "R" or pt == "Q" then
      table.insert(dirs, { -1, 0 }); table.insert(dirs, { 1, 0 })
      table.insert(dirs, { 0, -1 }); table.insert(dirs, { 0, 1 })
    end
    if pt == "B" or pt == "Q" then
      table.insert(dirs, { -1, -1 }); table.insert(dirs, { -1, 1 })
      table.insert(dirs, { 1, -1 });  table.insert(dirs, { 1, 1 })
    end
    for _, d in ipairs(dirs) do
      local nr, nc = r + d[1], c + d[2]
      while inBounds(nr, nc) do
        local target = st.board[nr][nc]
        if not target then
          addMove(nr, nc)
        else
          if colorOf(target) == enemy then addMove(nr, nc) end
          break
        end
        nr, nc = nr + d[1], nc + d[2]
      end
    end
  end

  return moves
end

local function applyMoveRaw(st, mv)
  local nextSt = cloneState(st)
  local b = nextSt.board
  local p = b[mv.fr][mv.fc]
  local side = colorOf(p)
  local pt = typeOf(p)

  b[mv.tr][mv.tc] = p
  b[mv.fr][mv.fc] = false
  nextSt.enPassant = nil

  if mv.enPassant then
    local capRow = (side == "w") and (mv.tr - 1) or (mv.tr + 1)
    b[capRow][mv.tc] = false
  end

  if mv.doublePawn then
    nextSt.enPassant = {
      r = (side == "w") and (mv.fr + 1) or (mv.fr - 1),
      c = mv.fc
    }
  end

  if mv.castle == "K" then
    b[mv.tr][6] = b[mv.tr][8]
    b[mv.tr][8] = false
  elseif mv.castle == "Q" then
    b[mv.tr][4] = b[mv.tr][1]
    b[mv.tr][1] = false
  end

  if pt == "P" and (mv.tr == 8 or mv.tr == 1) then
    b[mv.tr][mv.tc] = side .. "Q"
  end

  if pt == "K" then
    if side == "w" then nextSt.castling.wK = false; nextSt.castling.wQ = false
    else nextSt.castling.bK = false; nextSt.castling.bQ = false end
  elseif pt == "R" then
    if mv.fr == 1 and mv.fc == 8 then nextSt.castling.wK = false end
    if mv.fr == 1 and mv.fc == 1 then nextSt.castling.wQ = false end
    if mv.fr == 8 and mv.fc == 8 then nextSt.castling.bK = false end
    if mv.fr == 8 and mv.fc == 1 then nextSt.castling.bQ = false end
  end
  if mv.tr == 1 and mv.tc == 8 then nextSt.castling.wK = false end
  if mv.tr == 1 and mv.tc == 1 then nextSt.castling.wQ = false end
  if mv.tr == 8 and mv.tc == 8 then nextSt.castling.bK = false end
  if mv.tr == 8 and mv.tc == 1 then nextSt.castling.bQ = false end

  return nextSt
end

local function legalMovesForSquare(st, r, c)
  local p = st.board[r][c]
  if not p or colorOf(p) ~= st.turn then return {} end
  local side = st.turn
  local legal = {}
  for _, mv in ipairs(pseudoMovesForSquare(st, r, c)) do
    local testSt = applyMoveRaw(st, mv)
    if not isInCheck(testSt.board, side) then
      table.insert(legal, mv)
    end
  end
  return legal
end

local function hasAnyLegalMove(st, side)
  local savedTurn = st.turn
  st.turn = side
  for r = 1, 8 do
    for c = 1, 8 do
      if colorOf(st.board[r][c]) == side and #legalMovesForSquare(st, r, c) > 0 then
        st.turn = savedTurn
        return true
      end
    end
  end
  st.turn = savedTurn
  return false
end

local function commitMove(st, mv)
  local nextSt = applyMoveRaw(st, mv)
  local nextTurn = (st.turn == "w") and "b" or "w"
  nextSt.turn = nextTurn
  local inCheck = isInCheck(nextSt.board, nextTurn)
  local canMove = hasAnyLegalMove(nextSt, nextTurn)
  if not canMove then
    if inCheck then
      nextSt.status = (st.turn == "w" and "White" or "Black") .. " wins by checkmate!"
    else
      nextSt.status = "Draw by stalemate."
    end
  elseif inCheck then
    nextSt.status = (nextTurn == "w" and "White" or "Black") .. " is in check!"
  else
    nextSt.status = ""
  end
  return nextSt
end

-- Layout calculation for monitor or terminal
local layout = {
  boardX = 3, boardY = 2,
  sqW = 3, sqH = 2,
  flipped = false
}

local function computeLayout()
  local w, h = display.getSize()
  local sqW = math.max(1, math.floor((w - 3) / 8))
  local sqH = math.max(1, math.floor((h - 3) / 8))
  layout.sqW = sqW
  layout.sqH = sqH
  layout.boardX = 3
  layout.boardY = 2
end

local function screenToBoard(px, py)
  local bx = px - layout.boardX + 1
  local by = py - layout.boardY + 1
  if bx < 1 or by < 1 or bx > layout.sqW * 8 or by > layout.sqH * 8 then
    return nil, nil
  end
  local colIdx = math.floor((bx - 1) / layout.sqW) + 1
  local rowIdx = math.floor((by - 1) / layout.sqH) + 1
  local r = layout.flipped and rowIdx or (9 - rowIdx)
  local c = layout.flipped and (9 - colIdx) or colIdx
  return r, c
end

local function drawGame(st, selected, legalTargets, roleText)
  computeLayout()
  local w, h = display.getSize()
  local prevTerm = term.current()
  term.redirect(display)

  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.white)
  term.clear()

  local targetSet = {}
  for _, mv in ipairs(legalTargets or {}) do
    targetSet[mv.tr .. "," .. mv.tc] = true
  end

  -- Rank labels
  for idx = 1, 8 do
    local rank = layout.flipped and idx or (9 - idx)
    local sy = layout.boardY + (idx - 1) * layout.sqH + math.floor((layout.sqH - 1) / 2)
    term.setCursorPos(1, sy)
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.lightGray)
    term.write(tostring(rank))
  end

  -- Squares & pieces
  for idxR = 1, 8 do
    for idxC = 1, 8 do
      local r = layout.flipped and idxR or (9 - idxR)
      local c = layout.flipped and (9 - idxC) or idxC
      local isLight = ((r + c) % 2 == 0)
      local bg = isLight and colors.lightGray or colors.gray

      if selected and selected.r == r and selected.c == c then
        bg = colors.yellow
      elseif targetSet[r .. "," .. c] then
        bg = isLight and colors.lime or colors.green
      end

      local sx = layout.boardX + (idxC - 1) * layout.sqW
      local sy = layout.boardY + (idxR - 1) * layout.sqH

      term.setBackgroundColor(bg)
      for dy = 0, layout.sqH - 1 do
        term.setCursorPos(sx, sy + dy)
        term.write(string.rep(" ", layout.sqW))
      end

      local p = st.board[r][c]
      local glyph = p and pieceGlyphs[p] or (targetSet[r .. "," .. c] and "*" or " ")
      local fg = colors.black
      if p then
        fg = (colorOf(p) == "w") and colors.white or colors.black
        if bg == colors.black then fg = colors.white end
      end

      local midX = sx + math.floor((layout.sqW - 1) / 2)
      local midY = sy + math.floor((layout.sqH - 1) / 2)
      term.setCursorPos(midX, midY)
      term.setTextColor(fg)
      term.write(glyph)
    end
  end

  -- File labels
  local fileY = layout.boardY + layout.sqH * 8
  if fileY <= h then
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.lightGray)
    for idxC = 1, 8 do
      local c = layout.flipped and (9 - idxC) or idxC
      local sx = layout.boardX + (idxC - 1) * layout.sqW + math.floor((layout.sqW - 1) / 2)
      term.setCursorPos(sx, fileY)
      term.write(files[c])
    end
  end

  -- Status / turn info on the right or bottom
  local infoX = layout.boardX + layout.sqW * 8 + 2
  if infoX + 10 <= w then
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.setCursorPos(infoX, 2)
    term.write("Turn: " .. (st.turn == "w" and "White" or "Black"))
    term.setCursorPos(infoX, 4)
    term.setTextColor(colors.cyan)
    term.write(roleText or "Local")
    if st.status ~= "" then
      term.setCursorPos(infoX, 6)
      term.setTextColor(colors.orange)
      local line1 = st.status:sub(1, w - infoX)
      local line2 = st.status:sub(w - infoX + 1, (w - infoX) * 2)
      term.write(line1)
      if line2 ~= "" then
        term.setCursorPos(infoX, 7)
        term.write(line2)
      end
    end
  else
    local msgY = math.min(h, fileY + 1)
    term.setCursorPos(1, msgY)
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clearLine()
    local turnStr = (st.turn == "w" and "White" or "Black") .. " to move"
    local full = st.status ~= "" and (st.status .. " (" .. turnStr .. ")") or turnStr
    term.write(full:sub(1, w))
  end

  term.redirect(prevTerm)
end

local function chooseMode()
  term.clear()
  term.setCursorPos(1, 1)
  print("CC: Tweaked Chess")
  print("Computer ID: " .. os.getComputerID())
  print("")
  print("1) Local (same monitor)")
  print("2) Multiplayer Host (play White)")
  print("3) Multiplayer Join (play Black)")
  print("")
  write("Select 1, 2, or 3: ")
  local choice = read()
  return choice
end

local function playGame(mode)
  local st = newGameState()
  local selected = nil
  local legalTargets = {}
  local mySide = nil
  local peerId = nil
  local roleText = "Local"

  if mode == "2" or mode == "3" then
    if not modem then
      print("No modem attached! Attach an Ender Modem and try again.")
      return
    end
    local modemSide = peripheral.getName(modem)
    rednet.open(modemSide)

    if mode == "2" then
      mySide = "w"
      layout.flipped = false
      roleText = "Host (White)"
      print("Waiting for opponent on rednet (ID " .. os.getComputerID() .. ")...")
      while true do
        local senderId, msg, proto = rednet.receive(PROTOCOL)
        if proto == PROTOCOL and type(msg) == "table" and msg.type == "hello" then
          peerId = senderId
          rednet.send(peerId, { type = "welcome" }, PROTOCOL)
          break
        end
      end
    else
      mySide = "b"
      layout.flipped = true
      roleText = "Guest (Black)"
      write("Enter Host Computer ID (or blank to broadcast): ")
      local hostInput = read()
      local targetHost = tonumber(hostInput)
      if targetHost then
        rednet.send(targetHost, { type = "hello" }, PROTOCOL)
      else
        rednet.broadcast({ type = "hello" }, PROTOCOL)
      end
      print("Connecting to host...")
      while true do
        local senderId, msg, proto = rednet.receive(PROTOCOL, 10)
        if not senderId then
          if targetHost then rednet.send(targetHost, { type = "hello" }, PROTOCOL)
          else rednet.broadcast({ type = "hello" }, PROTOCOL) end
        elseif proto == PROTOCOL and type(msg) == "table" and msg.type == "welcome" then
          peerId = senderId
          break
        end
      end
    end
  end

  local function canAct()
    return mode == "1" or (st.turn == mySide)
  end

  local function handleSquareClick(r, c)
    if not r or not c or not canAct() then return end

    if selected then
      for _, mv in ipairs(legalTargets) do
        if mv.tr == r and mv.tc == c then
          st = commitMove(st, mv)
          selected = nil
          legalTargets = {}
          if peerId then
            rednet.send(peerId, { type = "move", move = mv }, PROTOCOL)
          end
          return
        end
      end
    end

    if colorOf(st.board[r][c]) == st.turn then
      selected = { r = r, c = c }
      legalTargets = legalMovesForSquare(st, r, c)
    else
      selected = nil
      legalTargets = {}
    end
  end

  drawGame(st, selected, legalTargets, roleText)

  while true do
    local ev = { os.pullEvent() }
    local name = ev[1]

    if name == "monitor_touch" and mon then
      local _, sideName, x, y = ev[1], ev[2], ev[3], ev[4]
      if sideName == peripheral.getName(mon) then
        local r, c = screenToBoard(x, y)
        handleSquareClick(r, c)
        drawGame(st, selected, legalTargets, roleText)
      end
    elseif name == "mouse_click" and not mon then
      local _, _, x, y = ev[1], ev[2], ev[3], ev[4]
      local r, c = screenToBoard(x, y)
      handleSquareClick(r, c)
      drawGame(st, selected, legalTargets, roleText)
    elseif name == "rednet_message" and peerId then
      local _, senderId, msg, proto = ev[1], ev[2], ev[3], ev[4]
      if senderId == peerId and proto == PROTOCOL and type(msg) == "table" and msg.type == "move" then
        st = commitMove(st, msg.move)
        selected = nil
        legalTargets = {}
        drawGame(st, selected, legalTargets, roleText)
      end
    elseif name == "key" and ev[2] == keys.q then
      break
    end
  end
end

local mode = chooseMode()
if mode == "1" or mode == "2" or mode == "3" then
  playGame(mode)
end