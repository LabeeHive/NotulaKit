local process = require("process")

local files = process.swift_files()
if #files == 0 then
    print("format skipped (no changed Swift files)")
    return 0
end
process.run(process.with({ "xcrun", "swift-format", "format", "--in-place" }, files))
print("format succeeded (" .. #files .. " files)")
return 0
