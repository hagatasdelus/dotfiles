# Render an OpenCode session export as plain text.

def tool_output:
  [(.state.content // [])[] | select(.type == "text") | .text] | join("");

def tool_detail:
  .state.input as $input
  | if ($input.command? | type) == "string" then $input.command
    elif ($input.pattern? | type) == "string" then $input.pattern
    elif ($input.path? | type) == "string" then $input.path
    elif ($input.url? | type) == "string" then $input.url
    else ""
    end;

def tool_block:
  "[tool " + .name + "] " + tool_detail
  + (tool_output | if . == "" then "" else "\n" + . end)
  + (if .state.status == "error" then "\n" + (.state.error | tostring) else "" end);

def part_block:
  if .type == "text" then .text
  elif .type == "tool" then tool_block
  else empty
  end;

def message_block:
  if .type == "user" then "### user\n" + (.text // "")
  elif .type == "assistant" then "### assistant\n" + ([.content[]? | part_block] | join("\n"))
  elif .type == "compaction" then "### earlier conversation, compacted\n" + (.summary // "")
  elif .type == "synthetic" or .type == "system" then "### note\n" + (.text // "")
  else empty
  end;

.messages | map(message_block) | map(select(. != "")) | join("\n\n")
