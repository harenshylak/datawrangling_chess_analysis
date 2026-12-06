let
    EligibleResolved = Table.SelectRows(Games, each [analysis_eligible] and [opening_family] <> null),
    Grouped = Table.Group(EligibleResolved, {"opening_family"}, {
        {"games", each Table.RowCount(_), Int64.Type},
        {"wins", each Table.RowCount(Table.SelectRows(_, each [result] = "Win")), Int64.Type},
        {"losses", each Table.RowCount(Table.SelectRows(_, each [result] = "Loss")), Int64.Type},
        {"draws", each Table.RowCount(Table.SelectRows(_, each [result] = "Draw")), Int64.Type}}),
    WinRate = Table.AddColumn(Grouped, "win_rate", each [wins] / [games], type number),
    Sorted = Table.Sort(WinRate, {{"opening_family", Order.Ascending}})
in
    Sorted
