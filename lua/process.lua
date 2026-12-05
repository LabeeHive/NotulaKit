local M = {}

function M.status(command)
    return caim.exit(caim.spawn(command))
end

function M.run(command)
    local code = M.status(command)
    assert(code == 0, command[1] .. " exited " .. tostring(code))
end

function M.output(command)
    local file = os.tmpname()
    caim.defer(function() os.remove(file) end)
    local spec = { table.unpack(command) }
    spec.output = file
    local code = M.status(spec)
    local lines = {}
    for line in caim.lines(file, ".+") do
        lines[#lines + 1] = line
    end
    return code, lines
end

function M.has_head()
    return M.status { "git", "rev-parse", "--verify", "--quiet", "HEAD", output = "/dev/null" } == 0
end

function M.named_files()
    local files = {}
    local named = caim.args.files
    if named and named ~= "" then
        for file in named:gmatch("%S+") do
            files[#files + 1] = file
        end
    end
    return files
end

function M.swift_files()
    local files = M.named_files()
    if #files > 0 then
        return files
    end
    local seen = {}
    local function add(lines)
        for _, file in ipairs(lines) do
            if not seen[file] then
                seen[file] = true
                files[#files + 1] = file
            end
        end
    end
    if M.has_head() then
        add(select(2, M.output { "git", "diff", "--name-only", "HEAD", "--", "*.swift" }))
        add(select(2, M.output { "git", "ls-files", "--others", "--exclude-standard", "--", "*.swift" }))
    else
        add(select(2, M.output { "git", "ls-files", "--cached", "--others", "--exclude-standard", "--", "*.swift" }))
    end
    table.sort(files)
    return files
end

function M.with(command, files)
    local spec = { table.unpack(command) }
    for _, file in ipairs(files) do
        spec[#spec + 1] = file
    end
    return spec
end

return M
