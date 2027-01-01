# Render an omp session log as plain text, with its /btw side conversations.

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

def entry_block:
  if .type == "message" then
    .message
    | if .role == "user" then "### user\n" + (.content | text_of)
      elif .role == "assistant" then "### assistant\n" + ([.content[]? | part_block] | join("\n"))
      elif .role == "toolResult" then "### tool result\n" + (.content | text_of)
      else empty
      end
  elif .type == "compaction" then
    "### earlier conversation, compacted\n" + (.summary // "")
  elif .type == "custom_message" and .customType == "btw-inject" then
    "### btw → main\n" + (.content | text_of)
  else empty
  end;

def iso_ms:
  try (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601 * 1000) catch 0;

def entry_ms:
  if (.message.timestamp? | type) == "number" then .message.timestamp
  elif (.timestamp? | type) == "string" then (.timestamp | iso_ms)
  else 0
  end;

def trim:
  gsub("^\\s+"; "") | gsub("\\s+$"; "");

def split_inject:
  . as $answer
  | ($answer | split("</inject>")) as $closes
  | if ($closes | length) == 1 then { prose: $answer, request: "" }
    else
      ($closes[0:-1] | join("</inject>") | split("<inject>")) as $opens
      | if ($opens | length) == 1 then { prose: $answer, request: "" }
        else
          {
            prose: ((($opens[0:-1] | join("<inject>")) + $closes[-1]) | trim),
            request: ($opens[-1] | trim)
          }
        end
    end;

def btw_block:
  (.answer // "" | split_inject) as $split
  | "### btw\nQ: " + ((.question // "") | trim)
    + (if ($split.prose | length) > 0 then "\n\nA: " + $split.prose else "" end)
    + (if ($split.request | length) > 0 then "\n→ " + $split.request else "" end);

def emit($turns; $i):
  (input? // null) as $entry
  | if $entry == null then
      range($i; ($turns | length)) as $j
      | $turns[$j] | btw_block
    else
      ($entry | entry_ms) as $ts
      | ([range($i; ($turns | length)) | select($turns[.].createdAt <= $ts)] | length) as $flushed
      | ((range($i; $i + $flushed) as $j | $turns[$j] | btw_block)),
        ($entry | entry_block),
        emit($turns; $i + $flushed)
    end;

(($btw // []) | sort_by(.createdAt)) as $turns
| emit($turns; 0)
