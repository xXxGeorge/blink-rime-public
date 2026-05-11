local M = {}

function M.new_candidate(fields)
  return {
    candidate_id = fields.candidate_id,
    text = fields.text,
    comment = fields.comment or "",
    consumed_text_length = fields.consumed_text_length or 0,
    remaining_composition = fields.remaining_composition or "",
    request_key = fields.request_key,
  }
end

function M.range(line, start_character, end_character)
  return {
    start = {
      line = line,
      character = start_character,
    },
    ["end"] = {
      line = line,
      character = end_character,
    },
  }
end

return M
