local process = require("process")
local simulator = require("simulator")

local bundle = "jp.labee.NotulaKit.Example"
local sizes = {}
for size in caim.env("sizes", "10 30 100 300 1000 3000"):gmatch("%d+") do
    sizes[#sizes + 1] = size
end
local runs = tonumber(caim.env("runs", "5"))
local out = caim.abs("out/ios/bench-" .. os.date("%Y%m%d-%H%M%S"))
process.run { "mkdir", "-p", out }

process.run {
    "xcodebuild", "-project", "Examples/iOS/NotulaExample.xcodeproj", "-scheme", "NotulaExample",
    "-configuration", "Release", "-sdk", "iphonesimulator", "-destination", "generic/platform=iOS Simulator",
    "-derivedDataPath", ".build-ios", "CODE_SIGNING_ALLOWED=NO", "build", "-quiet",
}
local app = ".build-ios/Build/Products/Release-iphonesimulator/NotulaExample.app"
local hashes = assert(caim.hash { app .. "/NotulaExample" })
io.write(hashes)

local device = simulator.prepare()
process.run { "xcrun", "simctl", "install", device, app }
local all = {}
for run = 1, runs do
    for _, size in ipairs(sizes) do
        local file = string.format("%s/run-%d-%s.txt", out, run, size)
        local pid = caim.spawn {
            "xcrun", "simctl", "launch", "--console-pty", device, bundle, "--bench", size, output = file,
        }
        assert(caim.line(file, "BENCH done", pid), "bench run " .. run .. " at " .. size .. " lines did not finish")
        caim.stop(pid)
        for line in caim.lines(file, [[^\[]]) do
            all[#all + 1] = line
        end
    end
end
process.run { "xcrun", "simctl", "uninstall", device, bundle }

local function middle(values)
    if #values == 0 then
        return "-"
    end
    table.sort(values)
    return string.format("%.2f [%.2f..%.2f]", values[(#values + 1) // 2], values[1], values[#values])
end

local function collect(size, prefix, pattern)
    local values = {}
    for _, line in ipairs(all) do
        if line:find("[" .. size .. " lines] " .. prefix, 1, true) then
            local value = line:match(pattern)
            if value then
                values[#values + 1] = tonumber(value)
            end
        end
    end
    return values
end

local false_lines = 0
for _, line in ipairs(all) do
    if (line:find("byte-identical", 1, true) or line:find("landed", 1, true)) and line:find("false", 1, true) then
        false_lines = false_lines + 1
    end
end
local summary = { string.format("runs: %d x %d sizes; false correctness lines: %d", runs, #sizes, false_lines) }
for _, size in ipairs(sizes) do
    for _, metric in ipairs { "open ms", "keystroke work ms", "scroll frame work ms" } do
        summary[#summary + 1] = string.format("%5s lines | %-20s | median %s | worst %s", size, metric,
            middle(collect(size, metric .. ":", "median ([%d.]+)")),
            middle(collect(size, metric .. ":", "max ([%d.]+)")))
    end
    summary[#summary + 1] = string.format("%5s lines | 40 keys CPU %s ms | footprint after open %s MB, peak %s MB",
        size, middle(collect(size, "40 keys CPU", "([%d.]+)$")),
        middle(collect(size, "footprint", "open ([%d.]+)")), middle(collect(size, "footprint", "peak ([%d.]+)")))
end
local handle = assert(io.open(out .. "/summary.txt", "w"))
handle:write(hashes, table.concat(summary, "\n"), "\n")
handle:close()
print(table.concat(summary, "\n"))
print(out)
return false_lines == 0 and 0 or 1
