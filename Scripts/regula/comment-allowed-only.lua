local exact = { ["// Arrange"] = true, ["// Act"] = true, ["// Assert"] = true, ["// Act & Assert"] = true }

local function allowed_by_default(text)
  return text:find("^//%s*MARK") ~= nil
    or exact[text] == true
    or text:find("^// swift%-tools%-version:") ~= nil
    or text:find("^// regula:") ~= nil
    or text:find("^// swift%-format%-ignore") ~= nil
    or text:find("^// swiftlint:") ~= nil
end

local function removal(file, token)
  local text = file.text
  local line_start, line_end = file:line_start(token.start), file:line_end(token.finish)
  local before = text:sub(line_start + 1, token.start)
  local after = text:sub(token.finish + 1, line_end)
  if before:match("^%s*$") and after:match("^%s*$") then
    local finish = line_end
    local previous_blank = line_start > 0 and text:sub(file:line_start(line_start - 1) + 1, line_start):match("^%s*$") ~= nil
    local next_line_end = file:line_end(finish)
    local next_blank = finish < #text and text:sub(finish + 1, next_line_end):match("^%s*$") ~= nil
    if previous_blank and next_blank then finish = next_line_end end
    return { start = line_start, finish = finish, text = "" }
  end
  local trimmed = before:match("^(.-)%s*$")
  if trimmed == "" then
    local spaces = after:match("^[ \t]*")
    return { start = token.start, finish = token.finish + #spaces, text = "" }
  end
  return { start = line_start + #trimmed, finish = token.finish, text = "" }
end

local function trimmed(text)
  local last = text:byte(-1)
  if last == 32 or (last ~= nil and last >= 9 and last <= 13) then
    return (text:gsub("%s+$", ""))
  end
  return text
end

regula.norm {
  id = "comment-allowed-only",
  description = "Keep only MARK sections, Arrange/Act/Assert markers and tool directives as comments (option: allowed)",
  severity = "warning",
  autocorrect = "unsafe",
  check = function(file, options)
    local patterns = options.allowed
    for _, token in ipairs(file:comments()) do
      if token.comment then
        local text = trimmed(token.text)
        local kept
        if patterns == nil then
          kept = allowed_by_default(text)
        else
          kept = false
          for _, pattern in ipairs(patterns) do
            if text:match(pattern) then
              kept = true
              break
            end
          end
        end
        if not kept then
          file:report {
            node = token,
            message = "Remove this comment; carry its intent in a name, or in the commit message if no name can hold it.",
            fix = removal(file, token),
          }
        end
      end
    end
  end,
  examples = {
    valid = {
      "func f() {\n  // Arrange\n  let a = 1\n  // Act & Assert\n  #expect(a == 1)\n}",
      "// MARK: - Properties",
      "// swift-tools-version: 6.2",
      "//MARK: - Properties\n#if DEBUG\n//\tMARK: - Debug\n#endif",
      "func f() {\n  // Act & Assert  \n  let a = 1\n}",
    },
    invalid = {
      "#if DEBUG\n// stray\n#endif",
      "@available(macOS 26, *)\n// why\nfunc f() {}",
      "/* block */\nlet a = 1",
      "func f() {\n  // Arrange\n  /* later */\n}",
      "// Loads the list before the view appears.\nfunc load() {}",
      "let a = 1  // one",
      "/// A doc comment.\nfunc f() {}",
    },
    fixed = {
      { "func f() {\n  // Arrange\n  // Build the input first.\n  let a = 1\n}\n", "func f() {\n  // Arrange\n  let a = 1\n}\n" },
      { "let a = 1  // one\nlet b = 2\n", "let a = 1\nlet b = 2\n" },
      { "let a = 1\n\n// Explains b.\n\nlet b = 2\n", "let a = 1\n\nlet b = 2\n" },
    },
  },
}
