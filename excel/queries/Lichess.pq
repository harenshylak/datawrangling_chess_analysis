let
    // Each volume remains an original source. The list is appended on refresh.
    Volumes = {"a", "b", "c", "d", "e"},
    ReadVolume = (volume as text) as table =>
        let
            Source = Csv.Document(File.Contents(ProjectRoot & "data/raw/lichess/" & volume & ".tsv"),
                [Delimiter="#(tab)", Encoding=65001, QuoteStyle=QuoteStyle.Csv]),
            Headers = Table.PromoteHeaders(Source, [PromoteAllScalars=true]),
            Selected = Table.SelectColumns(Headers, {"eco", "name", "pgn"}),
            Provenance = Table.AddColumn(Selected, "source_volume", each volume, type text)
        in Provenance,
    AppendedVolumes = Table.Combine(List.Transform(Volumes, ReadVolume)),
    OpeningFamily = Table.AddColumn(AppendedVolumes, "opening_family",
        each if [name] = null then null else Text.BeforeDelimiter([name] & ":", ":"), type nullable text)
in
    OpeningFamily
