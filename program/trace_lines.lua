-- Sends each line of main.lua that runs, and the variables each line
-- changes, to the caller.

local LINE_LIMIT = 10000
local VALUE_LIMIT = 100
local ENTRY_FILE = "main.lua"

local getinfo, getlocal, sethook = debug.getinfo, debug.getlocal, debug.sethook
local concat, insert, remove = table.concat, table.insert, table.remove
local escapes = { ["\\"] = "\\\\", ["\t"] = "\\t", ["\n"] = "\\n", ["\r"] = "\\r" }

local calls = assert(io.open(os.getenv("INTEROP_CALLS"), "w"))

local function record(name, ...)
  local fields = { "@" .. name }
  for i = 1, select("#", ...) do
    fields[#fields + 1] = (tostring((select(i, ...))):gsub("[\\\t\n\r]", escapes))
  end
  calls:write(concat(fields, "\t"), "\n")
  calls:flush()
end

local function text(value, depth)
  local kind = type(value)
  if kind == "string" then
    return "\"" .. value .. "\""
  elseif kind ~= "table" or depth > 1 then
    return tostring(value)
  end
  local parts, length = {}, 0
  for key, item in pairs(value) do
    local part = math.type(key) == "integer" and key == #parts + 1 and text(item, depth + 1)
      or tostring(key) .. " = " .. text(item, depth + 1)
    parts[#parts + 1] = part
    length = length + #part
    if length > VALUE_LIMIT then
      break
    end
  end
  return "{" .. concat(parts, ", ") .. "}"
end

local function shown(value)
  return text(value, 0):sub(1, VALUE_LIMIT)
end

-- A scope is one call of a function in main.lua. It remembers the line it is
-- on and its variables as they were when it last looked, so the next look can
-- tell what that line changed. Calls of other functions get a placeholder, so
-- that each return takes the right scope off the stack.
local scopes = {}

-- The world's functions and Lua's own are globals that were there before the
-- program started, so only globals that the program adds are its variables.
local builtins, globals = {}, {}
for name in pairs(_G) do
  builtins[name] = true
end
builtins[...] = true

-- Lua gives a function's closing "end" a line of its own, both when the
-- function is defined and when it returns. The student never sees that
-- line run, so it isn't announced.
local closing_lines = {}
do
  local number = 0
  for text in io.lines(ENTRY_FILE) do
    number = number + 1
    closing_lines[number] = text:match("^%s*end[%s%),;]*$") ~= nil
  end
end

local function locals_at(level)
  local variables, index = {}, 1
  while true do
    local name, value = getlocal(level, index)
    if not name then
      return variables
    end
    if name:sub(1, 1) ~= "(" and type(value) ~= "function" then
      variables[name] = shown(value)
    end
    index = index + 1
  end
end

local function record_changes(scope, level)
  for name, value in pairs(locals_at(level + 1)) do
    if scope.variables[name] ~= value then
      record("variable_changed", scope.line, name, value)
      scope.variables[name] = value
    end
  end
  for name, value in pairs(_G) do
    if not builtins[name] and type(value) ~= "function" then
      value = shown(value)
      if globals[name] ~= value then
        record("variable_changed", scope.line, name, value)
        globals[name] = value
      end
    end
  end
end

local lines = 0

local function hook(event, line)
  if event == "line" then
    -- An error leaves the scopes of the functions it ended on the stack, so
    -- bin/run-program.lua's own lines after it are left out by their file.
    local scope = scopes[#scopes]
    if not scope or not scope.traced or getinfo(2, "S").short_src ~= ENTRY_FILE then
      return
    end
    record_changes(scope, 3)
    lines = lines + 1
    if lines > LINE_LIMIT then
      sethook()
      record("lines_stopped", line)
      return
    end
    if closing_lines[line] or scope.line == line then
      return
    end
    record("line_started", line)
    scope.line = line
  elseif event == "call" or event == "tail call" then
    if event == "tail call" then
      remove(scopes)
    end
    local info = getinfo(2, "Su")
    if info.short_src ~= ENTRY_FILE then
      insert(scopes, { traced = false })
      return
    end
    local scope = { traced = true, variables = {} }
    insert(scopes, scope)
    if info.what ~= "main" then
      for index = 1, info.nparams do
        local name, value = getlocal(2, index)
        value = shown(value)
        record("variable_changed", info.linedefined, name, value)
        scope.variables[name] = value
      end
    end
  else
    local scope = remove(scopes)
    if scope and scope.traced and scope.line then
      record_changes(scope, 3)
    end
  end
end

sethook(hook, "crl")
