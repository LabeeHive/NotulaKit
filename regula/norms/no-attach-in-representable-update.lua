local attachCalls = {
  onViewAttach = true,
  attachView = true,
  attachHost = true,
}

regula.norm {
  id = "no-attach-in-representable-update",
  description = "Do not attach editor sessions inside updateNSView or updateUIView; attach once in makeNSView/makeUIView to preserve 1:1 ownership",
  severity = "error",
  check = function(file)
    if not (file.text:find("updateNSView", 1, true) or file.text:find("updateUIView", 1, true)) then
      return
    end
    local code = file:code_tokens()
    local index = 1
    while index <= #code do
      local token = code[index]
      if token.kind == "ident" and (token.text == "updateNSView" or token.text == "updateUIView") then
        local cursor = index + 1
        while cursor <= #code and code[cursor].text ~= "{" do
          cursor = cursor + 1
        end
        if cursor <= #code then
          local depth = 1
          cursor = cursor + 1
          while cursor <= #code and depth > 0 do
            local current = code[cursor]
            if current.text == "{" then
              depth = depth + 1
            elseif current.text == "}" then
              depth = depth - 1
            elseif current.kind == "ident" and attachCalls[current.text] then
              file:report {
                start = current.start,
                finish = current.finish,
                message = ("Do not call `%s` inside `%s`; attach once in makeNSView/makeUIView to avoid clobbering multi-view session ownership."):format(current.text, token.text),
              }
            end
            cursor = cursor + 1
          end
        end
        index = cursor
      else
        index = index + 1
      end
    end
  end,
  examples = {
    valid = {
      "func makeNSView(context: Context) -> NSScrollView { onViewAttach?(editor); return scrollView }\nfunc updateNSView(_ view: NSScrollView, context: Context) { configure(editor) }",
    },
    invalid = {
      "func updateNSView(_ view: NSScrollView, context: Context) { onViewAttach?(editor) }",
      "func updateUIView(_ view: UIScrollView, context: Context) { session.attachView(editor) }",
    },
  },
}
