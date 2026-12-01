# Render a pi session log as plain text.

def text_of:
  if type == "string" then .
  else [(.[]? | select(.type == "text") | .text)] | join("")
  end;

def part_block:
  if .type == "text" then .text
  elif .type == "toolCall" then
    "[tool " + .name + "] "
    + ((.arguments.command // .arguments.path // .arguments.pattern // .arguments.url // "") | tostring)
  else empty
  end;

select(.type == "message")
| .message
| if .role == "user" then "### user\n" + (.content | text_of)
  elif .role == "assistant" then "### assistant\n" + ([.content[]? | part_block] | join("\n"))
  elif .role == "toolResult" then "### tool result\n" + (.content | text_of)
  else empty
  end
