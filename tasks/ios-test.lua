local process = require("process")
local simulator = require("simulator")

local device = simulator.prepare()
local command = {
    "xcodebuild", "test", "-scheme", "NotulaKitEditorTests-iOS",
    "-destination", "platform=iOS Simulator,id=" .. device,
    "-derivedDataPath", ".build-ios-unit-test",
    "CODE_SIGNING_ALLOWED=NO",
}
local filter = caim.args.filter
if filter and filter ~= "" then
    if filter == "NotulaKitEditorTests" or filter:sub(1, 21) == "NotulaKitEditorTests/" then
        command[#command + 1] = "-only-testing:" .. filter
    else
        command[#command + 1] = "-only-testing:NotulaKitEditorTests/" .. filter
    end
end
return process.status(command)
