local process = require("process")

local out = "out/selftest"
process.run { "rm", "-rf", out }
local status = process.status {
    "build/NotulaPlayground.app/Contents/MacOS/NotulaPlayground", "--selftest", out,
    output = "/dev/null",
}
local passed, failed = 0, 0
for line in caim.lines(out .. "/report.txt", "^(PASS|FAIL)") do
    if line:sub(1, 4) == "PASS" then
        passed = passed + 1
    else
        failed = failed + 1
        print(line)
    end
end
print(string.format("selftest: %d passed, %d failed (exit %d)", passed, failed, status))
if passed == 0 then
    return 1
end
return status
