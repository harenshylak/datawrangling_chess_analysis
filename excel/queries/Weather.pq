let
    Selected = Table.SelectColumns(RawSources[Weather], {"STATION", "NAME", "DATE", "PRCP", "TAVG", "TMAX", "TMIN"}),
    Renamed = Table.RenameColumns(Selected, {{"DATE", "weather_date"}, {"PRCP", "prcp"}, {"TAVG", "tavg_f"}, {"TMAX", "tmax"}, {"TMIN", "tmin"}}),
    // Missing observations remain null, including precipitation.
    Numeric = Table.TransformColumns(Renamed, List.Transform({"prcp", "tavg_f", "tmax", "tmin"},
        (column) => {column, (value) => if value = null or Text.Trim(value) = "" then null else Number.FromText(value, "en-US"), type nullable number})),
    Dates = Table.TransformColumns(Numeric, {{"weather_date", each Date.FromText(_, [Format="yyyy-MM-dd", Culture="en-US"]), type date}}),
    Valid = Table.RowCount(Dates) = List.Count(List.Distinct(Dates[weather_date]))
        and List.NonNullCount(Dates[weather_date]) = Table.RowCount(Dates)
        and List.Distinct(Dates[STATION]) = {"IN020040900"}
        and List.Distinct(Dates[NAME]) = {"MADRAS MINAMBAKKAM, IN"},
    Checked = if Valid then Dates else error "Weather station/date grain failed"
in
    Checked
