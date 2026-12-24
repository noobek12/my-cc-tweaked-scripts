-- soundboard.lua  (same file on the speaker computer AND the ender pocket computer)

---------------- SETTINGS ----------------
local USER   = "YOUR_GITHUB_NAME"
local REPO   = "YOUR_REPO_NAME"
local FOLDER = "sounds"      -- folder in the repo holding .dfpwm files
local KEY    = "changeme"    -- password, must match on both devices
------------------------------------------

local PROTOCOL = "soundboard"
local isRemote = pocket ~= nil

local state = { names = {}, status = "Starting...", volume = 1, auto = false }
local urls = {}
local selected, scroll = 1, 0

local modem = peripheral.find("modem", function(_, m) return m.isWireless() end)
if modem then rednet.open(peripheral.getName(modem)) end

---------------- SCREEN ----------------
local buttons = {
  { x = 1,  row = 1, label = "[Stop]", action = "stop" },
  { x = 8,  row = 1, label = "[Rand]", action = "random" },
  { x = 15, row = 1, label = "[Auto]", action = "auto" },
  { x = 1,  row = 0, label = "[Vol-]", action = "voldown" },
  { x = 8,  row = 0, label = "[Vol+]", action = "volup" },
  { x = 15, row = 0, label = "[Sync]", action = "refresh" },
}

local function listHeight()
  local _, h = term.getSize()
  return h - 4
end

local function writeAt(x, y, text, fg, bg)
  term.setCursorPos(x, y)
  term.setTextColor(fg or colors.white)
  term.setBackgroundColor(bg or colors.black)
  term.write(text)
end

local function draw()
  local w, h = term.getSize()
  term.setBackgroundColor(colors.black)
  term.clear()
  writeAt(1, 1, ("SOUNDBOARD  vol %.1f %s"):format(state.volume, state.auto and "AUTO" or ""))
  writeAt(1, 2, state.status:sub(1, w), colors.lightGray)

  selected = math.max(1, math.min(selected, #state.names))
  if selected <= scroll then scroll = selected - 1 end
  if selected > scroll + listHeight() then scroll = selected - listHeight() end

  for row = 1, listHeight() do
    local i = scroll + row
    local name = state.names[i]
    if name then
      local hi = i == selected
      writeAt(1, row + 2, name:sub(1, w), hi and colors.black or colors.white,
        hi and colors.white or colors.black)
    end
  end

  for _, b in ipairs(buttons) do
    writeAt(b.x, h - b.row, b.label, colors.black, colors.lightGray)
  end
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.white)
end

---------------- INPUT ----------------
local function ui(send)
  local function playSelected()
    if state.names[selected] then send("play", state.names[selected]) end
  end
  local keyActions = {
    [keys.s] = "stop", [keys.r] = "random", [keys.a] = "auto",
    [keys.u] = "refresh", [keys.left] = "voldown", [keys.right] = "volup",
  }

  draw()
  while true do
    local e, a, x, y = os.pullEvent()
    if e == "key" then
      if a == keys.up then selected = selected - 1
      elseif a == keys.down then selected = selected + 1
      elseif a == keys.enter then playSelected()
      elseif keyActions[a] then send(keyActions[a]) end
      draw()
    elseif e == "mouse_scroll" then
      selected = selected + a
      draw()
    elseif e == "mouse_click" then
      local _, h = term.getSize()
      if y >= 3 and y <= listHeight() + 2 and state.names[scroll + y - 2] then
        selected = scroll + y - 2
        playSelected()
      end
      for _, b in ipairs(buttons) do
        if y == h - b.row and x >= b.x and x < b.x + #b.label then send(b.action) end
      end
      draw()
    elseif e == "sb_draw" or e == "term_resize" then
      draw()
    end
  end
end

---------------- REMOTE (pocket) ----------------
if isRemote then
  assert(modem, "This pocket computer needs an ender modem")
  print("Looking for the speaker computer...")
  local host = rednet.lookup(PROTOCOL)
  assert(host, "Not found. Is it running and chunk loaded?")

  local function send(action, name)
    rednet.send(host, { key = KEY, action = action, name = name }, PROTOCOL)
  end

  local function listen()
    while true do
      local id, msg = rednet.receive(PROTOCOL .. "_state")
      if id == host and type(msg) == "table" then
        state = msg
        os.queueEvent("sb_draw")
      end
    end
  end

  local function poll()
    while true do
      send("hello")
      sleep(3)
    end
  end

  state.status = "Connecting (check KEY)"
  parallel.waitForAny(function() ui(send) end, listen, poll)
  return
end

---------------- HOST (speaker computer) ----------------
local speaker = peripheral.find("speaker")
assert(speaker, "No speaker attached")
local dfpwm = require("cc.audio.dfpwm")

local pending, stopped = nil, false

local function changed()
  if modem then rednet.broadcast(state, PROTOCOL .. "_state") end
  os.queueEvent("sb_draw")
end

local function setStatus(s)
  state.status = s
  changed()
end

local function refresh()
  setStatus("Syncing...")
  local api = ("https://api.github.com/repos/%s/%s/contents/%s"):format(USER, REPO, FOLDER)
  local res, err = http.get(api)
  if not res then return setStatus("Sync failed: " .. tostring(err)) end
  local files = textutils.unserializeJSON(res.readAll())
  res.close()

  local names, links = {}, {}
  for _, f in ipairs(files or {}) do
    local name = f.name and f.name:match("^(.+)%.dfpwm$")
    if name then
      names[#names + 1] = name
      links[name] = f.download_url
    end
  end
  state.names, urls = names, links
  setStatus(#names .. " sounds loaded")
end

local function play(name)
  if not urls[name] then return end
  pending, stopped = name, false
  speaker.stop()
  os.queueEvent("sb_wake")
end

local function playRandom()
  if #state.names > 0 then play(state.names[math.random(#state.names)]) end
end

local function handle(action, name)
  if action == "play" then play(name)
  elseif action == "random" then playRandom()
  elseif action == "stop" then
    pending, stopped = nil, true
    speaker.stop()
    os.queueEvent("sb_wake")
    setStatus("Stopped")
  elseif action == "auto" then state.auto = not state.auto
  elseif action == "volup" then state.volume = math.min(3, state.volume + 0.25)
  elseif action == "voldown" then state.volume = math.max(0.25, state.volume - 0.25)
  elseif action == "refresh" then os.queueEvent("sb_refresh")
  end
  changed()
end

local function interrupted() return pending ~= nil or stopped end

local function stream(name)
  stopped = false
  setStatus("Loading " .. name)
  local res, err = http.get(urls[name], nil, true)
  if not res then return setStatus("Error: " .. tostring(err)) end
  if not interrupted() then setStatus("Playing " .. name) end

  local decode = dfpwm.make_decoder()
  while not interrupted() do
    local chunk = res.read(16 * 1024)
    if not chunk then break end
    local buffer = decode(chunk)
    while not interrupted() and not speaker.playAudio(buffer, state.volume) do
      os.pullEvent()
    end
  end
  res.close()

  if not interrupted() then
    setStatus("Finished " .. name)
    -- queue the next one without speaker.stop(), so the ending isn't cut off
    if state.auto and #state.names > 0 then pending = state.names[math.random(#state.names)] end
  end
end

local function player()
  while true do
    if pending then
      local name = pending
      pending = nil
      if urls[name] then stream(name) end
    else
      os.pullEvent("sb_wake")
    end
  end
end

local function syncer()
  while true do
    refresh()
    local timer = os.startTimer(600)  -- auto update every 10 minutes
    repeat
      local e, id = os.pullEvent()
    until e == "sb_refresh" or (e == "timer" and id == timer)
  end
end

local function network()
  while true do
    if not modem then os.pullEvent("sb_never") end
    local id, msg = rednet.receive(PROTOCOL)
    if type(msg) == "table" and msg.key == KEY then
      if msg.action == "hello" then
        rednet.send(id, state, PROTOCOL .. "_state")
      else
        handle(msg.action, msg.name)
      end
    end
  end
end

if modem then rednet.host(PROTOCOL, "speaker" .. os.getComputerID()) end
parallel.waitForAny(function() ui(handle) end, player, syncer, network)
