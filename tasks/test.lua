local process = require("process")

local command = { "swift", "test" }
local filter = caim.args.filter
if filter and filter ~= "" then
    command[#command + 1] = "--filter"
    command[#command + 1] = filter
end

return process.status(command)
