local process = require("process")
local simulator = require("simulator")

local device = simulator.prepare()
local command = {
    "xcodebuild", "test", "-project", "Examples/iOS/NotulaExample.xcodeproj", "-scheme", "NotulaExample",
    "-configuration", "Release", "-destination", "platform=iOS Simulator,id=" .. device,
    "-derivedDataPath", ".build-ios-test",
}
local bundle = caim.env("result-bundle")
if bundle then
    command[#command + 1] = "-resultBundlePath"
    command[#command + 1] = bundle
end
return process.status(command)
