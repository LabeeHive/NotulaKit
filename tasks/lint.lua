local process = require("process")

if process.status { "sh", "-c", "command -v regula", output = "/dev/null" } ~= 0 then
    caim.usage("lint needs regula on PATH; run mise install to get the version mise.toml pins")
end

return process.status(process.with({ "regula", "check", "--fail-level", "warning" }, process.named_files()))
