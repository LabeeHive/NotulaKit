local process = require("process")

local M = {}

local name = "NotulaKit"

local function simctl(...)
    process.run { "xcrun", "simctl", ... }
end

local function find_device()
    local _, lines = process.output { "xcrun", "simctl", "list", "devices" }
    local pattern = "^%s*" .. name:gsub("%p", "%%%0") .. " %(([%x%-]+)%)"
    for _, line in ipairs(lines) do
        local udid = line:match(pattern)
        if udid then
            return udid
        end
    end
end

local function newest_runtime()
    local _, lines = process.output { "xcrun", "simctl", "list", "runtimes" }
    local runtime
    for _, line in ipairs(lines) do
        runtime = line:match("(com%.apple%.CoreSimulator%.SimRuntime%.iOS%-%d+%-%d+)$") or runtime
    end
    assert(runtime, "no iOS simulator runtime")
    return runtime
end

function M.prepare()
    local device = find_device()
    if not device then
        local _, lines = process.output {
            "xcrun", "simctl", "create", name, "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro",
            newest_runtime(),
        }
        device = lines[#lines]
    end
    assert(device and device:match("^[%x%-]+$"), "could not create the simulator " .. name)
    process.status { "xcrun", "simctl", "shutdown", device, output = "/dev/null" }
    caim.defer(function()
        caim.run { "xcrun", "simctl", "shutdown", device, output = os.tmpname(), idle = 60 }
    end)
    simctl("erase", device)
    simctl("boot", device)
    simctl("bootstatus", device, "-b")
    simctl("spawn", device, "defaults", "write", "-g", "AppleKeyboards", "-array",
        "en_US@sw=QWERTY;hw=Automatic", "ja_JP-Kana@sw=Kana;hw=Automatic", "emoji@sw=Emoji")
    simctl("spawn", device, "defaults", "write", "-g", "AppleKeyboardsExpanded", "-int", "1")
    simctl("shutdown", device)
    simctl("boot", device)
    simctl("bootstatus", device, "-b")
    return device
end

return M
