local Interop = {}

local calls = assert(io.open(os.getenv("INTEROP_CALLS"), "w"))
local replies = assert(io.open(os.getenv("INTEROP_REPLIES"), "r"))

local function caller_line()
  local level = 3
  while true do
    local info = debug.getinfo(level, "Sl")
    if not info then
      return 0
    end
    if info.source:match("main%.lua$") and info.currentline > 0 then
      return info.currentline
    end
    level = level + 1
  end
end

function Interop.exec(name, ...)
  local fields = { name, tostring(caller_line()) }
  for _, arg in ipairs({ ... }) do
    fields[#fields + 1] = tostring(arg)
  end
  calls:write(table.concat(fields, "\t"), "\n")
  calls:flush()

  local reply = replies:read("l") or ""
  local status, value = reply:match("^([^\t]*)\t?(.*)$")
  if status == "done" then
    os.exit(0)
  end
  if status ~= "ok" then
    os.exit(1)
  end
  return value
end

Interop.exec("program_started")

return Interop
