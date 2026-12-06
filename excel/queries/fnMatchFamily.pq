(text as nullable text, families as table, mode as text) as record =>
let
    // Select longest whole-phrase prefix; ties remain unresolved.
    Candidates = if text = null or text = "" then Table.FirstN(families, 0)
        else Table.SelectRows(families, each
            if mode = "raw" then [opening_family] = text
            else if mode = "exact" then [family_key] = text
            else [family_key] <> null and [family_key] <> ""
                and (text = [family_key] or Text.StartsWith(text, [family_key] & " ", Comparer.Ordinal))),
    BestLength = if Table.IsEmpty(Candidates) then null else List.Max(Candidates[key_length]),
    Best = Table.Distinct(Table.SelectColumns(Table.SelectRows(Candidates,
        each [key_length] = BestLength), {"opening_family"})),
    Count = Table.RowCount(Best),
    Resolution = [family=if Count = 1 then Best{0}[opening_family] else null, ambiguous=Count > 1]
in
    Resolution
