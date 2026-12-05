local process = require("process")
local simulator = require("simulator")

local bundle = "jp.labee.NotulaKit.Example"
process.run {
    "xcodebuild", "-project", "Examples/iOS/NotulaExample.xcodeproj", "-scheme", "NotulaExample",
    "-configuration", "Release", "-sdk", "iphonesimulator", "-destination", "generic/platform=iOS Simulator",
    "-derivedDataPath", ".build-ios", "CODE_SIGNING_ALLOWED=NO", "build", "-quiet",
}
local device = simulator.prepare()
process.run { "xcrun", "simctl", "install", device, ".build-ios/Build/Products/Release-iphonesimulator/NotulaExample.app" }
process.run { "mkdir", "-p", "out/ios" }
local log = caim.abs("out/ios/selftest.txt")
local pid = caim.spawn { "xcrun", "simctl", "launch", "--console-pty", device, bundle, "--selftest", output = log }
caim.declare("log", log)
local finished = caim.line(log, "ALL CHECKS PASSED|SOME CHECKS FAILED", pid)
caim.exit(pid)
local passed, failed = 0, 0
for line in caim.lines(log, "^(PASS|FAIL) ") do
    if line:sub(1, 4) == "PASS" then
        passed = passed + 1
    else
        failed = failed + 1
        print(line)
    end
end
print(string.format("ios selftest: %d passed, %d failed", passed, failed))
if not finished or failed > 0 or passed == 0 then
    return 1
end
return 0
