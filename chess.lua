-- Chess for CC:Tweaked (advanced computers and pocket computers)
local KN = {{1,2},{2,1},{2,-1},{1,-2},{-1,-2},{-2,-1},{-2,1},{-1,2}}
local DIAG, LINE = {{1,1},{1,-1},{-1,1},{-1,-1}}, {{1,0},{-1,0},{0,1},{0,-1}}
local ALL = {{1,1},{1,-1},{-1,1},{-1,-1},{1,0},{-1,0},{0,1},{0,-1}}
local DIRS = {[2]=KN, [3]=DIAG, [4]=LINE, [5]=ALL, [6]=ALL}
local NAME, VALUE = {"P","N","B","R","Q","K"}, {100,320,330,500,900,20000}

local function at(sq, df, dr)
  local f, r = (sq-1)%8 + df, math.floor((sq-1)/8) + dr
  if f >= 0 and f < 8 and r >= 0 and r < 8 then return r*8 + f + 1 end
end

local function newGame()
  local b = {}
  for i = 1, 64 do b[i] = 0 end
  for f, p in ipairs({4,2,3,5,6,3,2,4}) do
    b[f], b[8+f], b[48+f], b[56+f] = -p, -1, 1, p
  end
  return {b=b, turn=1, c={[1]=true,[5]=true,[8]=true,[57]=true,[61]=true,[64]=true}, half=0}
end

local function attacked(b, sq, by)
  for _, df in ipairs({-1,1}) do
    local s = at(sq, df, by)
    if s and b[s] == by then return true end
  end
  for _, d in ipairs(KN) do
    local s = at(sq, d[1], d[2])
    if s and b[s] == 2*by then return true end
  end
  for i, d in ipairs(ALL) do
    local s, n = at(sq, d[1], d[2]), 1
    while s do
      local p = b[s] * by
      if b[s] ~= 0 then
        if p == 5 or p == (i <= 4 and 3 or 4) or (n == 1 and p == 6) then return true end
        break
      end
      s, n = at(s, d[1], d[2]), n + 1
    end
  end
  return false
end

local function inCheck(s, side)
  for i = 1, 64 do
    if s.b[i] == 6*side then return attacked(s.b, i, -side) end
  end
  return true
end

local function pseudo(s)
  local b, me, out = s.b, s.turn, {}
  local function add(a, t, pawn)
    if pawn and (t <= 8 or t > 56) then
      for _, p in ipairs({5,4,3,2}) do out[#out+1] = {a, t, p} end
    else out[#out+1] = {a, t} end
  end
  for a = 1, 64 do
    local p = b[a] * me
    if p == 1 then
      local one = at(a, 0, -me)
      if one and b[one] == 0 then
        add(a, one, true)
        local start = math.floor((a-1)/8) == (me == 1 and 6 or 1)
        local two = start and at(a, 0, -2*me)
        if two and b[two] == 0 then add(a, two) end
      end
      for _, df in ipairs({-1,1}) do
        local t = at(a, df, -me)
        if t and (b[t]*me < 0 or t == s.ep) then add(a, t, true) end
      end
    elseif p > 1 then
      for _, d in ipairs(DIRS[p]) do
        local t = at(a, d[1], d[2])
        while t and b[t]*me <= 0 do
          add(a, t)
          if b[t] ~= 0 or p == 2 or p == 6 then break end
          t = at(t, d[1], d[2])
        end
      end
      if p == 6 and s.c[a] and a == (me == 1 and 61 or 5) and not attacked(b, a, -me) then
        if s.c[a+3] and b[a+3] == 4*me and b[a+1] == 0 and b[a+2] == 0
           and not attacked(b, a+1, -me) then add(a, a+2) end
        if s.c[a-4] and b[a-4] == 4*me and b[a-1] == 0 and b[a-2] == 0 and b[a-3] == 0
           and not attacked(b, a-1, -me) then add(a, a-2) end
      end
    end
  end
  return out
end

local function apply(s, m)
  local b, c = {}, {}
  for i = 1, 64 do b[i] = s.b[i] end
  for k, v in pairs(s.c) do c[k] = v end
  local a, t = m[1], m[2]
  local p, me = math.abs(b[a]), s.turn
  local n = {b=b, c=c, turn=-me, half=(p == 1 or b[t] ~= 0) and 0 or s.half + 1}
  if p == 1 then
    if t == s.ep then b[t + 8*me] = 0 end
    if math.abs(t - a) == 16 then n.ep = (a + t) / 2 end
  elseif p == 6 and math.abs(t - a) == 2 then
    local from, to = t > a and a+3 or a-4, t > a and a+1 or a-1
    b[to], b[from] = b[from], 0
  end
  b[t], b[a] = m[3] and m[3]*me or b[a], 0
  c[a], c[t] = false, false
  return n
end

local function legal(s)
  local out = {}
  for _, m in ipairs(pseudo(s)) do
    if not inCheck(apply(s, m), s.turn) then out[#out+1] = m end
  end
  return out
end

local function square(i) return ("abcdefgh"):sub((i-1)%8+1, (i-1)%8+1) .. (8 - math.floor((i-1)/8)) end

-- ---------- engine (used by the computer player and the review) ----------
local nodes = 0
local function evaluate(s)
  local v = 0
  for i = 1, 64 do
    local p = s.b[i]
    if p ~= 0 then
      local side, k = p > 0 and 1 or -1, math.abs(p)
      local centre = 7 - math.abs((i-1)%8 - 3.5) - math.abs(math.floor((i-1)/8) - 3.5)
      v = v + side * (VALUE[k] + (k < 4 and centre*5 or 0))
    end
  end
  return v * s.turn
end

local function search(s, depth, alpha, beta, ply)
  nodes = nodes + 1
  if nodes % 200 == 0 then os.queueEvent("think") os.pullEvent("think") end
  local quiet = depth <= 0
  if quiet then
    local v = evaluate(s)
    if v >= beta or depth <= -3 then return v end
    alpha = math.max(alpha, v)
  end
  local moves = pseudo(s)
  table.sort(moves, function(x, y) return math.abs(s.b[x[2]]) > math.abs(s.b[y[2]]) end)
  local any = false
  for _, m in ipairs(moves) do
    if not quiet or s.b[m[2]] ~= 0 then
      local n = apply(s, m)
      if not inCheck(n, s.turn) then
        any = true
        local v = -search(n, depth-1, -beta, -alpha, ply+1)
        if v >= beta then return v end
        alpha = math.max(alpha, v)
      end
    end
  end
  if not quiet and not any then return inCheck(s, s.turn) and -30000 + ply or 0 end
  return alpha
end

local function analyse(s, played)
  local best, bestMove, mine = -1e9, nil, nil
  for _, m in ipairs(legal(s)) do
    local v = -search(apply(s, m), 1, -1e9, 1e9, 1) + (played and 0 or math.random(0, 15))
    if v > best then best, bestMove = v, m end
    if played and m[1] == played[1] and m[2] == played[2] and m[3] == played[3] then mine = v end
  end
  return bestMove, best, mine
end

local function result(s, seen)
  if #legal(s) == 0 then
    if inCheck(s, s.turn) then return -s.turn, "checkmate" end
    return 0, "stalemate"
  end
  if s.half >= 100 then return 0, "50 move rule" end
  local minor, other = 0, false
  for i = 1, 64 do
    local k = math.abs(s.b[i])
    if k == 2 or k == 3 then minor = minor + 1 elseif k ~= 0 and k ~= 6 then other = true end
  end
  if not other and minor <= 1 then return 0, "not enough pieces" end
  local key = table.concat(s.b, ",") .. s.turn .. tostring(s.ep) .. tostring(s.c[1]) ..
    tostring(s.c[8]) .. tostring(s.c[57]) .. tostring(s.c[64]) .. tostring(s.c[5]) .. tostring(s.c[61])
  seen[key] = (seen[key] or 0) + 1
  if seen[key] >= 3 then return 0, "repetition" end
end

if ... == "test" then return {new=newGame, legal=legal, apply=apply} end

-- ---------- screen ----------
-- on a normal computer, use an advanced monitor if one is attached
-- (run "chess screen" to stay on the computer's own screen)
local mon, monName, old = nil, nil, nil
if not pocket and ... ~= "screen" then
  peripheral.find("monitor", function(name, m)
    if mon or not m.isColour() then return end
    -- biggest text that still gives detailed pieces, else the smallest text
    for scale = 5, 0.5, -0.5 do
      m.setTextScale(scale)
      local w, h = m.getSize()
      if (w >= 69 and h >= 33) or (scale == 0.5 and w >= 26 and h >= 20) then
        mon, monName = m, name
        print("Chess is on the monitor. Tap it to play.")
        old = term.redirect(m)
        return
      end
    end
    print("Monitor too small: use at least 2x2 blocks")
    sleep(2)
  end)
end

local W, H = term.getSize()
local PROTO = "cc_chess"
local C = colors
term.setPaletteColour(C.brown, 0.40, 0.52, 0.29)    -- dark squares
term.setPaletteColour(C.pink, 0.69, 0.71, 0.55)     -- light squares
term.setPaletteColour(C.gray, 0.19, 0.18, 0.17)
if mon then
  mon.setPaletteColour(C.gray, 0.19, 0.18, 0.17)
  mon.setPaletteColour(C.brown, 0.40, 0.52, 0.29)
  mon.setPaletteColour(C.pink, 0.69, 0.71, 0.55)
end

local modem = false
peripheral.find("modem", function(name) rednet.open(name) modem = true end)

local rating = 800
if fs.exists("chess.rating") then
  local f = fs.open("chess.rating", "r") rating = tonumber(f.readAll()) or 800 f.close()
end

local screen, G, buttons, note = "menu", nil, {}, ""

local function write_(x, y, text, fg, bg)
  term.setCursorPos(x, y)
  term.setTextColour(fg or C.white)
  term.setBackgroundColour(bg or C.gray)
  term.write(text)
end

-- piece icons: a small set for small squares, a detailed one for big squares
local SMALL = {
  {"......","......","..##..","..##..",".####.","......"},   -- pawn
  {"......",".###..",".####.","..###.",".###..","......"},   -- knight
  {"..##..",".##.#.",".#.##.","..##..",".####.","......"},   -- bishop
  {".#..#.",".####.","..##..","..##..",".####.","......"},   -- rook
  {"#.##.#",".####.","..##..","..##..",".####.","......"},   -- queen
  {"..##..",".####.","..##..",".####.",".####.","......"},   -- king
}
local BIG = {
  {"............","............",".....##.....","....####....","....####....",".....##.....",
   "...######...",".....##.....","....####....","...######...","..########..","............"},
  {"............","....#.#.....","....####....","...######...","..##.####...",".#########..",
   ".###..####..","......####..",".....####...","....#####...","..########..","............"},
  {".....##.....",".....##.....","....###.....","...###..#...","...##..##...","...##.###...",
   "...######...","....####....",".....##.....","...######...","..########..","............"},
  {"............","..##.##.##..","..########..","...######...","....####....","....####....",
   "....####....","....####....","...######...","..########..",".##########.","............"},
  {".....##.....",".#...##...#.",".##..##..##.",".##.####.##.",".##########.","..########..",
   "..########..","...######...","...######...","..########..",".##########.","............"},
  {".....##.....","...######...",".....##.....",".###.##.###.",".##########.",".##########.",
   "..########..","...######...","...######...","..########..",".##########.","............"},
}

local function hex(c)
  local i = math.floor(math.log(c) / math.log(2) + 0.5)
  return ("0123456789abcdef"):sub(i+1, i+1)
end

-- draws one square using 2x3 pixels per character
local function icon(x, y, sw, sh, p, fg, bg, dot)
  local pw, ph = sw*2, sh*3
  local art = p ~= 0 and ((pw >= 10 and ph >= 9) and BIG or SMALL)[math.abs(p)]
  local function filled(px, py)
    if art then
      local n = #art
      if art[math.floor((py+0.5)*n/ph)+1]:sub(math.floor((px+0.5)*n/pw)+1, math.floor((px+0.5)*n/pw)+1) == "#" then
        return fg
      end
    end
    if dot and p == 0 and math.abs(px+0.5 - pw/2) <= pw/6 and math.abs(py+0.5 - ph/2) <= ph/6 then return C.gray end
    if dot and p ~= 0 and (px == 0 or px == pw-1) and (py == 0 or py == ph-1) then return C.red end
    return bg
  end
  for row = 0, sh-1 do
    local text, f, b = {}, {}, {}
    for col = 0, sw-1 do
      local q, other = {}, bg
      for n = 0, 5 do
        q[n+1] = filled(col*2 + n%2, row*3 + math.floor(n/2))
        if q[n+1] ~= bg then other = q[n+1] end
      end
      local front, back = other, bg
      if q[6] == other and other ~= bg then front, back = bg, other end
      local code, bit = 128, 1
      for n = 1, 5 do
        if q[n] == front and front ~= back then code = code + bit end
        bit = bit * 2
      end
      text[#text+1] = code == 128 and " " or string.char(code)
      f[#f+1], b[#b+1] = hex(front), hex(back)
    end
    term.setCursorPos(x, y + row)
    term.blit(table.concat(text), table.concat(f), table.concat(b))
  end
end

-- pick the biggest board that fits, with the panel beside it or below it
local L = {}
local function geometry()
  for _, size in ipairs({{12,8},{9,6},{8,5},{6,4},{5,3},{3,2}}) do
    local sw, sh = size[1], size[2]
    local side = W >= 8*sw + 20 and H >= 8*sh + 1
    if side or (W >= 8*sw + 1 and H >= 8*sh + 4) then
      local tw, th = 8*sw + (side and 20 or 1), 8*sh + (side and 1 or 4)
      local ox, oy = math.floor((W - tw) / 2), math.floor((H - th) / 2)
      L = {sw=sw, sh=sh, side=side, x=ox + 2, y=oy + (side and 1 or 2)}
      return
    end
  end
  L = {sw=3, sh=2, side=false, x=2, y=2}
end

local function button(x, y, w, label, id, bg)
  local pad = math.floor((w - #label) / 2)
  write_(x, y, (" "):rep(pad) .. label .. (" "):rep(w - pad - #label), C.white, bg or C.green)
  buttons[#buttons+1] = {x=x, y=y, w=w, id=id}
end

local function drawBoard(s, flip, sel, last, dots)
  local sw, sh = L.sw, L.sh
  for row = 0, 7 do
    for col = 0, 7 do
      local i = row*8 + col + 1
      if flip then i = 65 - i end
      local bg = (row + col) % 2 == 0 and C.pink or C.brown
      if last and (i == last[1] or i == last[2]) then bg = C.yellow end
      if i == sel then bg = C.lightBlue end
      local p = s.b[i]
      if p == 6*s.turn and inCheck(s, s.turn) then bg = C.red end
      icon(L.x + col*sw, L.y + row*sh, sw, sh, p, p > 0 and C.white or C.black, bg, dots and dots[i])
    end
    write_(L.x - 1, L.y + row*sh + math.floor((sh-1)/2), tostring(flip and row+1 or 8-row), C.lightGray)
  end
  for col = 0, 7 do
    local f = flip and 8-col or col+1
    write_(L.x + col*sw + math.floor(sw/2), L.y + 8*sh, ("abcdefgh"):sub(f, f), C.lightGray)
  end
end

-- "White  +3": how far ahead in material a side is
local function player(s, side)
  local lead = 0
  for i = 1, 64 do
    local p = s.b[i]
    if p ~= 0 and math.abs(p) ~= 6 then lead = lead + (p*side > 0 and 1 or -1) * math.floor(VALUE[math.abs(p)]/100) end
  end
  return (side == 1 and "White" or "Black") .. (lead > 0 and "  +" .. lead or "")
end

local function draw()
  term.setBackgroundColour(C.gray) term.clear()
  buttons = {}
  local mid = math.floor((W - 20) / 2) + 1
  if screen == "menu" then
    local top = math.max(0, math.floor((H - 20) / 2))
    write_(mid, top+1, "      CC CHESS      ", C.white, C.green)
    for n, p in ipairs({6,5,4,3,2,1}) do icon(mid + 1 + (n-1)*3, top+3, 3, 2, p, C.white, C.gray) end
    write_(mid, top+6, "  Your rating " .. math.floor(rating), C.yellow)
    button(mid, top+8, 20, "Play online", "online")
    button(mid, top+10, 20, "Play here (2P)", "local")
    button(mid, top+12, 20, "Play the computer", "bot")
    button(mid, top+14, 20, "Review last game", "review", C.blue)
    button(mid, top+16, 20, "Quit", "quit", C.red)
    write_(2, H, note:sub(1, W-2), C.orange)
    return
  elseif screen == "queue" then
    local top = math.floor(H / 2) - 5
    icon(mid + 7, top, 6, 4, 2, C.white, C.gray)
    write_(mid, top+5, "Looking for a player", C.white)
    write_(mid, top+7, "    Rating " .. math.floor(rating), C.yellow)
    button(mid, top+9, 20, "Cancel", "menu", C.red)
    return
  end
  geometry()
  local R = screen == "review"
  local s = R and G.states[G.view] or G.s
  local last = R and G.moves[G.view-1] or G.moves[#G.moves]
  drawBoard(s, G.flip, G.sel, last, G.dots)
  local title = R and "Game review" or (G.mode == "online" and ("vs player " .. G.peer .. " (" .. G.peerRating .. ")")
    or (G.mode == "bot" and "vs computer" or "Local game"))
  local status
  if R then
    local r = G.marks[G.view-1]
    status = r and (G.view-1 .. ". " .. square(last[1]) .. square(last[2]) .. " " .. r.label) or "Start position"
    if r and r.best then status = status .. (L.side and ", try " or " >") .. r.best end
  else
    status = G.over or (G.promo and "Promote to:") or ((s.turn == 1 and "White" or "Black") .. " to move"
      .. (G.offer and " (draw?)" or ""))
  end
  local list
  if G.promo then list = {{"Queen",5},{"Rook",4},{"Bishop",3},{"Knight",2}}
  elseif R then list = {{"<","prev"},{">","next"},{"Flip","flip"},{"Menu","menu"}}
  elseif G.over then list = {{"Review","review"},{"Menu","menu"}}
  elseif G.mode == "online" then list = {{"Draw","draw"},{"Resign","resign"},{"Flip","flip"}}
  else list = {{"Flip","flip"},{"Menu","menu"}} end

  local bh = 8*L.sh
  if L.side then
    local x, y = L.x + 8*L.sw + 1, L.y
    local w = math.min(24, W - x + 1)
    local function line(dy, text, fg, bg) write_(x, y+dy, (text .. (" "):rep(w)):sub(1, w), fg, bg) end
    local top = G.flip and 1 or -1
    line(0, " " .. title, C.white, C.green)
    line(2, " " .. player(s, top), s.turn == top and C.black or C.white, s.turn == top and C.yellow or C.black)
    line(3, " " .. status, C.white)
    local room = bh - 4*2 - 6      -- rows left for the move list or accuracy
    if R then
      line(5, " White accuracy " .. G.acc[1] .. "%")
      line(6, " Black accuracy " .. G.acc[2] .. "%", C.lightGray)
    else
      local first = math.max(1, #G.moves - room + 1)
      for n = first, #G.moves do line(5 + n - first, " " .. n .. ". " .. square(G.moves[n][1]) .. square(G.moves[n][2]), C.lightGray) end
    end
    line(bh - #list*2 - 1, " " .. player(s, -top), s.turn == -top and C.black or C.white, s.turn == -top and C.yellow or C.black)
    for n, item in ipairs(list) do button(x, y + bh - (#list - n)*2 - 1, w, item[1], item[2]) end
  else
    local x, y, w = L.x - 1, L.y + bh + 1, 8*L.sw + 1
    write_(x+1, L.y - 1, title, C.yellow)
    if R then write_(x+13, L.y - 1, "W" .. G.acc[1] .. "% B" .. G.acc[2] .. "%", C.white) end
    write_(x, y, status:sub(1, w), C.white)
    local bw = math.floor((w + 1) / #list)
    for n, item in ipairs(list) do
      local label = G.promo and item[1] == "Knight" and "N" or item[1]:sub(1, bw - 1)
      button(x + (n-1)*bw, y+1, bw - 1, label, item[2])
    end
  end
end

-- ---------- game flow ----------
local function start(mode, side, peer, peerRating)
  local s = newGame()
  G = {mode=mode, side=side, peer=peer, peerRating=peerRating, s=s, moves={}, seen={},
       flip=side == -1, heard=os.clock()}
  result(s, G.seen)
  screen = "game"
end

local function finish(winner, why)
  if G.over then return end
  G.over = (winner == 0 and "Draw" or (winner == 1 and "White wins" or "Black wins")) .. ": " .. why
  G.sel, G.dots, G.promo = nil, nil, nil
  if G.mode == "online" then
    local score = winner == 0 and 0.5 or (winner == G.side and 1 or 0)
    rating = math.floor(rating + 32 * (score - 1 / (1 + 10 ^ ((G.peerRating - rating) / 400))) + 0.5)
    local f = fs.open("chess.rating", "w") f.write(tostring(rating)) f.close()
  end
  local f = fs.open("chess.last", "w") f.write(textutils.serialise(G.moves)) f.close()
end

local function play(m)
  G.s = apply(G.s, m)
  G.moves[#G.moves+1] = m
  G.sel, G.dots, G.promo, G.offer = nil, nil, nil, nil
  local winner, why = result(G.s, G.seen)
  if winner then finish(winner, why) end
end

local function mine(m)
  if G.mode == "online" then rednet.send(G.peer, {t="move", n=#G.moves+1, m=m}, PROTO) end
  play(m)
  if G.mode == "bot" and not G.over then
    draw()
    play((analyse(G.s)))
  end
end

local function review()
  if not fs.exists("chess.last") then note = "No finished game yet" screen = "menu" return end
  local f = fs.open("chess.last", "r")
  local moves = textutils.unserialise(f.readAll()) f.close()
  local s = newGame()
  local r = {moves=moves, states={s}, marks={}, view=1, flip=G and G.flip}
  local sum, count = {0, 0}, {0, 0}
  for n, m in ipairs(moves) do
    term.setBackgroundColour(C.gray) term.clear()
    write_(2, 3, "Reviewing move " .. n .. "/" .. #moves, C.white)
    local bm, best, got = analyse(s, m)
    local loss = math.max(0, best - (got or best))
    local label = loss == 0 and "Best" or loss <= 40 and "Good" or loss <= 100 and "Inaccuracy"
      or loss <= 250 and "Mistake" or "Blunder"
    r.marks[n] = {label=label, best=loss > 40 and (square(bm[1]) .. square(bm[2])) or nil}
    local side = s.turn == 1 and 1 or 2
    sum[side], count[side] = sum[side] + 100 * math.exp(-math.min(loss, 1000) / 200), count[side] + 1
    s = apply(s, m)
    r.states[n+1] = s
  end
  r.acc = {}
  for i = 1, 2 do r.acc[i] = count[i] > 0 and math.floor(sum[i] / count[i] + 0.5) or 100 end
  G, screen = r, "review"
end

local function tapBoard(x, y)
  if screen ~= "game" or G.over or G.promo or x < L.x or x >= L.x + 8*L.sw or y < L.y or y >= L.y + 8*L.sh then return end
  if G.mode ~= "local" and G.s.turn ~= G.side then return end
  local i = math.floor((y-L.y)/L.sh)*8 + math.floor((x-L.x)/L.sw) + 1
  if G.flip then i = 65 - i end
  if G.sel and G.dots[i] then
    local m = G.dots[i]
    if m[3] then G.promo = m else mine({m[1], m[2]}) end
  else
    G.sel, G.dots = nil, {}
    for _, m in ipairs(legal(G.s)) do
      if m[1] == i then G.sel, G.dots[m[2]] = i, m end
    end
  end
end

local function press(id)
  if id == "quit" then return true
  elseif id == "menu" then screen, note = "menu", ""
  elseif id == "online" then
    if modem then screen = "queue" rednet.broadcast({t="seek", r=rating}, PROTO)
    else note = "Attach a wireless or ender modem" end
  elseif id == "local" then start("local", 1)
  elseif id == "bot" then start("bot", 1)
  elseif id == "review" then review()
  elseif id == "flip" then G.flip = not G.flip
  elseif id == "prev" then G.view = math.max(1, G.view - 1)
  elseif id == "next" then G.view = math.min(#G.states, G.view + 1)
  elseif id == "resign" then
    rednet.send(G.peer, {t="resign"}, PROTO)
    finish(-G.side, "resignation")
  elseif id == "draw" then
    if G.offer then rednet.send(G.peer, {t="accept"}, PROTO) finish(0, "agreed")
    else rednet.send(G.peer, {t="draw"}, PROTO) end
  elseif type(id) == "number" then
    mine({G.promo[1], G.promo[2], id})
  end
end

local function message(from, msg)
  if type(msg) ~= "table" then return end
  if screen == "queue" then
    if msg.t == "seek" and os.getComputerID() < from then     -- lower ID makes the match
      local side = math.random(2) == 1 and 1 or -1
      rednet.send(from, {t="start", side=-side, r=rating}, PROTO)
      start("online", side, from, tonumber(msg.r) or 800)
    elseif msg.t == "start" then
      start("online", msg.side == 1 and 1 or -1, from, tonumber(msg.r) or 800)
    end
  elseif screen == "game" and G.mode == "online" and from == G.peer then
    G.heard = os.clock()
    if G.over then return end
    if msg.t == "move" and msg.n == #G.moves+1 and G.s.turn ~= G.side and type(msg.m) == "table" then
      for _, m in ipairs(legal(G.s)) do
        if m[1] == msg.m[1] and m[2] == msg.m[2] and m[3] == msg.m[3] then play(m) break end
      end
    elseif msg.t == "resign" then finish(G.side, "opponent resigned")
    elseif msg.t == "draw" then G.offer = true
    elseif msg.t == "accept" then finish(0, "agreed")
    end
  end
end

local timer = os.startTimer(1)
while true do
  draw()
  local e, a, b, c = os.pullEvent()
  if mon then
    -- monitor taps count as clicks; clicks on the computer itself are ignored
    if e == "monitor_touch" and a == monName then e = "mouse_click"
    elseif e == "mouse_click" then e = nil end
  end
  if e == "mouse_click" then
    local hit
    for _, btn in ipairs(buttons) do
      if c == btn.y and b >= btn.x and b < btn.x + btn.w then hit = btn.id end
    end
    if hit then if press(hit) then break end else tapBoard(b, c) end
    timer = os.startTimer(1)    -- thinking can swallow the old timer event
  elseif e == "rednet_message" and c == PROTO then message(a, b)
  elseif e == "timer" and a == timer then
    if screen == "queue" then rednet.broadcast({t="seek", r=rating}, PROTO)
    elseif screen == "game" and G.mode == "online" and not G.over then
      rednet.send(G.peer, {t="ping"}, PROTO)
      if os.clock() - G.heard > 20 then finish(G.side, "opponent left") end
    end
    timer = os.startTimer(1)
  end
end
for _, col in ipairs({C.brown, C.pink, C.gray}) do term.setPaletteColour(col, term.nativePaletteColour(col)) end
term.setBackgroundColour(C.black) term.setTextColour(C.white) term.clear() term.setCursorPos(1, 1)
if mon then
  for _, col in ipairs({C.brown, C.pink, C.gray}) do mon.setPaletteColour(col, term.nativePaletteColour(col)) end
  mon.setBackgroundColour(C.black)
  mon.clear()
  term.redirect(old)
end
