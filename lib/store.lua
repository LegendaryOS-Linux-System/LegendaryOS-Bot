local fs = require("fs")
local json = require("json")

local M = {}

function M.load(path)
  local ok, data = pcall(fs.readFileSync, path)
  if ok and data then
    local ok2, decoded = pcall(json.decode, data)
    if ok2 and type(decoded) == "table" then return decoded end
  end
  return {}
end

function M.save(path, tbl)
  local ok, encoded = pcall(json.encode, tbl)
  if not ok then
    print("[BŁĄD] nie można zakodować " .. path .. ": " .. tostring(encoded))
    return false
  end
  -- zapis do pliku tymczasowego + rename, żeby nie uszkodzić danych przy awarii
  local tmp = path .. ".tmp"
  local ok2, err = pcall(fs.writeFileSync, tmp, encoded)
  if not ok2 then
    print("[BŁĄD] zapis " .. path .. ": " .. tostring(err))
    return false
  end
  local ok3 = pcall(fs.renameSync, tmp, path)
  if not ok3 then pcall(fs.writeFileSync, path, encoded) end
  return true
end

return M
