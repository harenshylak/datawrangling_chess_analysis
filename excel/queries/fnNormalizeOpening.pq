(value as nullable text) as nullable text =>
if value = null then null else
let
    Lowercase = Text.Lower(value, "en-US"),
    ApostrophesRemoved = Text.Replace(Text.Replace(Lowercase, "'", ""), "’", ""),
    PunctuationSpaced = List.Accumulate({"-", ":", ",", ".", "(", ")", "+"},
        ApostrophesRemoved, (state, character) => Text.Replace(state, character, " ")),
    Tokens = List.Select(Text.SplitAny(PunctuationSpaced, " #(tab)#(cr)#(lf)"), each _ <> ""),
    Normalized = Text.Combine(Tokens, " ")
in
    Normalized
