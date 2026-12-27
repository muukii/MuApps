# The ASC catalog uses app names, while Tuist uses Xcode schemes.
.[0].apps as $apps | (.[1] | keys_unsorted) as $schemes |
([$apps[] | select(.name == $app or .scheme == $app) | .scheme]
  + [$schemes[] | select(. == $app)] | unique) as $matches |
if $app != "" and ($matches | length) != 1 then
  error("Unknown or ambiguous app: \($app)")
else
  {
    schemes: [$schemes[] | select($channel != "asc" and ($app == "" or . == $matches[0]))],
    apps: [$apps[] | select($channel != "tuist" and ($app == "" or .scheme == $matches[0]))]
  }
end |
if (.schemes + .apps | length) == 0 then
  error("No publication target for \($app) on \($channel)")
else . end
