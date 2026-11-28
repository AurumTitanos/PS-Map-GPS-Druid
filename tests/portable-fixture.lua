-- Direct TOC/XML loader for the standalone distribution, using the stock
-- Polestar test client. No account files or personal guide packs are loaded.
local F = { loaded = {}, namespaces = {} }
local source = debug.getinfo(1, 'S').source:gsub('^@', ''):gsub('\\', '/')
local root = os.getenv('POLESTAR_SHARE_ROOT') or assert(source:match('^(.*)/tests/portable%-fixture%.lua$'))
F.stock = (os.getenv('POLESTAR_STOCK_DIR') or (root .. '/tests/vendor/Polestar')):gsub('\\', '/'):gsub('/$', '')
F.codex = os.getenv('POLESTAR_CODEX_DIR') or ((F.stock:match('^(.*)/[^/]+$') or '.') .. '/Polestar_Codex')
local stubs = os.getenv('POLESTAR_STUB_DIR') or (root .. '/tests/fixtures')
package.path = stubs .. '/?.lua;' .. package.path
dofile(stubs .. '/wow_stub.lua')
dofile(stubs .. '/stub_world.lua')
dofile(stubs .. '/stub_ui.lua')
stub.world.name, stub.world.class, stub.world.className, stub.world.classID = 'Rowan', 'DRUID', 'Druid', 11
stub.world.race, stub.world.raceName, stub.world.raceID = 'NightElf', 'Night Elf', 4
stub.world.level, stub.world.guid = 60, 'Player-88-0000F00D'
UnitName = function(unit) if unit == 'player' then return 'Rowan', 'Ash' end end
GetRealmName = function() return 'Portable Test Realm' end
PolestarDB, PolestarCharDB, PolestarFlightsDB, PolestarPlannerDB = nil, nil, nil, nil
Questie, OpenMap, ForeverDungeonScout = nil, nil, nil
stub.errors = {}
geterrorhandler = function() return function(err) stub.errors[#stub.errors + 1] = tostring(err) end end

local function contents(path)
 local file = assert(io.open(path, 'r'), 'Missing package input: ' .. path)
 local text = file:read('*a'); file:close(); return text
end
local function dirname(path) return path:match('^(.*)/[^/]+$') or '.' end
local function normalize(path) return path:gsub('\\', '/') end
function F.LoadFile(path, name, ns)
 path = normalize(path)
 if name == 'Polestar' and path == F.stock .. '/Nav/Nav.lua' and F.navPatch then path = F.navPatch end
 if path:match('%.xml$') then
  local xml = contents(path):gsub('<!%-%-.-%-%->', '')
  for tag, relative in xml:gmatch('<([%w]+)%s+file%s*=%s*"([^"]+)"') do
   if tag == 'Script' or tag == 'Include' then F.LoadFile(dirname(path) .. '/' .. relative, name, ns) end
  end
 elseif path:match('%.lua$') then
  F.loaded[#F.loaded + 1] = path
  assert(loadfile(path))(name, ns)
 end
end
function F.LoadAddon(dir, name)
 dir = dir:gsub('/$', ''); name = name or dir:match('([^/]+)$')
 local toc, ns = contents(dir .. '/' .. name .. '.toc'), {}
 stub.addonMeta[name] = stub.addonMeta[name] or {}
 for field, value in toc:gmatch('##%s*([%w%-]+):%s*([^\r\n]+)') do stub.addonMeta[name][field] = value end
 F.namespaces[name] = ns
 for line in toc:gmatch('[^\r\n]+') do
  line = line:match('^%s*(.-)%s*$')
  if line ~= '' and line:sub(1, 1) ~= '#' then F.LoadFile(dir .. '/' .. line, name, ns) end
 end
 stub.addonLoaded(name)
 return ns, toc
end
function F.LoadStock(withCodex)
 local core = F.LoadAddon(F.stock, 'Polestar')
 if withCodex ~= false then
  local register = assert(core.RegisterMapFrames)
  core.RegisterMapFrames = function(frames)
   register(frames)
   for id, b in pairs(frames.era or {}) do
    local copy = {}; for k, v in pairs(b) do copy[k] = v end
    copy.name = copy.name or 'Map ' .. id
    stub.world.addMap(id, copy)
   end
  end
  F.LoadAddon(F.codex, 'Polestar_Codex')
 end
 stub.world.moveTo(1455, 50, 50)
 return core
end
function F.NoErrors()
 assert(#stub.errors == 0, table.concat(stub.errors, '\n'))
 assert(not stub.reloaded, 'Unexpected UI reload')
 for _, message in ipairs(stub.messages) do assert(not tostring(message):find('Lua error', 1, true), tostring(message)) end
end
return F
