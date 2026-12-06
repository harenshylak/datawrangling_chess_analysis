let
    FamilyGrain = Table.Distinct(Table.SelectColumns(Lichess, {"opening_family"})),
    NormalizedKey = Table.AddColumn(FamilyGrain, "family_key", each fnNormalizeOpening([opening_family]), type nullable text),
    KeyLength = Table.AddColumn(NormalizedKey, "key_length", each Text.Length([family_key]), Int64.Type),
    Sorted = Table.Sort(KeyLength, {{"opening_family", Order.Ascending}})
in
    Sorted
