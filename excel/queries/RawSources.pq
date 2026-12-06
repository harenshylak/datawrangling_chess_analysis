let
    // Only original observations and reviewed rule/check configuration are read.
    ReadCsv = (relativePath as text) as table =>
        Table.PromoteHeaders(Csv.Document(File.Contents(ProjectRoot & relativePath),
            [Delimiter=",", Encoding=65001, QuoteStyle=QuoteStyle.Csv]), [PromoteAllScalars=true]),
    Workbook = Excel.Workbook(File.Contents(ProjectRoot & "data/raw/chesscom/mygames_chesscom.xlsx"), null, true),
    ChessSheet = Workbook{[Item="Sheet1", Kind="Sheet"]}[Data],
    ChessHeaders = Table.PromoteHeaders(ChessSheet, [PromoteAllScalars=true]),
    WeatherHeaders = ReadCsv("data/raw/weather/noaa_chennai_daily_raw.csv"),
    AliasRules = ReadCsv("config/opening_aliases.csv"),
    ExpectedMetrics = Table.TransformColumnTypes(ReadCsv("config/expected_validation.csv"), {{"value", Int64.Type}}, "en-US"),
    Sources = [Chess=ChessHeaders, Weather=WeatherHeaders, Aliases=AliasRules, Expected=ExpectedMetrics]
in
    Sources
