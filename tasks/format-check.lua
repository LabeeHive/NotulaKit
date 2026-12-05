local process = require("process")

local command = { "xcrun", "swift-format", "lint", "--strict" }
local files = process.named_files()
if #files == 0 then
    files = { "--recursive", "Package.swift", "Sources", "Tests", "Examples" }
end
local code = process.status(process.with(command, files))
if code == 0 then
    print("format-check succeeded")
end
return code
