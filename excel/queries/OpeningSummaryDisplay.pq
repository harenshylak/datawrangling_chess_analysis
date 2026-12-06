let
    MinimumTenGames = Table.SelectRows(OpeningSummaryAll, each [games] >= 10),
    Ranked = Table.Sort(MinimumTenGames, {{"win_rate", Order.Descending}, {"games", Order.Descending}, {"opening_family", Order.Ascending}})
in
    Ranked
