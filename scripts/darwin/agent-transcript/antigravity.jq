# Render an Antigravity CLI transcript as plain text.

def unquote:
  if type == "string" then (try fromjson catch .) else . end;

def strip_metadata:
  split("\n")
  | map(select(test("^(Created At|Completed At):") | not))
  | join("\n")
  | sub("^\\s+"; "")
  | sub("\\s+$"; "");

def user_text:
  if test("<USER_REQUEST>") then
    capture("<USER_REQUEST>(?<body>[\\s\\S]*?)</USER_REQUEST>") | .body
  else .
  end
  | sub("^\\s+"; "")
  | sub("\\s+$"; "");

def tool_detail:
  (.args // {}) as $args
  | [
      ($args.CommandLine | unquote),
      ($args.Path | unquote),
      ($args.AbsolutePath | unquote),
      ($args.TargetFile | unquote),
      ($args.Query | unquote),
      ($args.toolSummary | unquote)
    ]
  | map(select(type == "string" and . != ""))
  | first // "";

def tool_calls_text:
  (.tool_calls // [])
  | map("[tool " + .name + "] " + tool_detail)
  | join("\n");

if .type == "USER_INPUT" and .source == "USER_EXPLICIT" then
  "### user\n" + ((.content // "") | user_text)
elif .type == "PLANNER_RESPONSE" then
  [
    (if ((.content // "") | length) > 0 then "### assistant\n" + (.content | strip_metadata) else empty end),
    (tool_calls_text | select(. != ""))
  ]
  | join("\n")
  | select(. != "")
elif .type == "CHECKPOINT" then
  "### earlier conversation, compacted\n" + ((.content // "") | strip_metadata)
elif .type == "SYSTEM_MESSAGE" or .type == "CONVERSATION_HISTORY" then
  empty
else
  "### tool result\n" + ((.content // "") | strip_metadata)
end
