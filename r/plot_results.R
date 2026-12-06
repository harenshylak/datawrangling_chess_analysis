# Plotting only: consumes completed R summaries.
library(ggplot2)
figures <- file.path(root, "figures")
minimum_games <- 10L
lower_cut <- 83
upper_cut <- 88

make_charts <- function(display, weather_summary, weather_dates) {
  dir.create(figures, recursive = TRUE, showWarnings = FALSE)
  opening_plot <- display |>
    mutate(
      opening_family = factor(opening_family, levels = rev(opening_family)),
      label = sprintf("%.1f%%  ·  n=%d", win_rate * 100, games)
    ) |>
    ggplot(aes(opening_family, win_rate)) +
    geom_col(fill = "#366a89", width = 0.7) +
    geom_text(aes(label = label), hjust = -0.08, size = 3.2) +
    coord_flip() +
    scale_y_continuous(limits = c(0, 1), labels = scales::label_percent(),
                       expand = expansion(mult = c(0, 0))) +
    labs(
      title = "Opening performance in the personal game history",
      subtitle = paste("Tidyverse · at least", minimum_games,
                       "eligible games per family"),
      x = NULL, y = "Win rate · wins / (wins + losses + draws)",
      caption = paste0(
        sum(display$games), " games across ", nrow(display),
        " families. Abandoned and unresolved openings excluded.\n",
        "Descriptive rates; small samples and mixed time controls limit ",
        "interpretation."
      )
    ) +
    theme_minimal(base_size = 11) +
    theme(
      panel.grid.major.y = element_blank(), panel.grid.minor = element_blank(),
      plot.title.position = "plot", plot.caption.position = "plot",
      plot.caption = element_text(hjust = 0, size = 9),
      plot.margin = margin(15, 15, 15, 15)
    )
  weather_plot <- weather_summary |>
    mutate(
      temperature_band = factor(temperature_band,
                                levels = c("cooler", "moderate", "hotter")),
      label = sprintf("%.1f%%\nn=%d", win_rate * 100, games)
    ) |>
    ggplot(aes(temperature_band, win_rate, fill = temperature_band)) +
    geom_col(width = 0.6, show.legend = FALSE) +
    geom_text(aes(label = label), vjust = -0.3, size = 3.6) +
    scale_fill_manual(values = c("#6c9eb9", "#8b9b82", "#bd805c")) +
    scale_x_discrete(labels = c(
      cooler = paste0("Cooler\nTAVG ≤ ", lower_cut),
      moderate = paste0("Moderate\n", lower_cut, " < TAVG ≤ ", upper_cut),
      hotter = paste0("Hotter\nTAVG > ", upper_cut)
    )) +
    scale_y_continuous(limits = c(0, 1), labels = scales::label_percent()) +
    labs(
      title = "A small Chennai temperature comparison",
      subtitle = "Tidyverse · eligible games with matched TAVG",
      x = NULL, y = "Win rate",
      caption = paste0(
        "TAVG interpreted as °F; export units unverified.\n",
        sum(weather_summary$games), " games on ", weather_dates,
        " dates; descriptive comparison, not a causal result."
      )
    ) +
    theme_minimal(base_size = 11) +
    theme(
      panel.grid.major.x = element_blank(), panel.grid.minor = element_blank(),
      plot.title.position = "plot", plot.caption.position = "plot",
      plot.caption = element_text(hjust = 0, size = 9),
      plot.margin = margin(15, 15, 15, 15)
    )
  ggsave(file.path(figures, "tidyverse_opening_win_rates.png"), opening_plot,
         width = 10, height = 8, dpi = 180, bg = "white", device = ragg::agg_png)
  ggsave(file.path(figures, "tidyverse_weather_win_rates.png"), weather_plot,
         width = 7, height = 4.5, dpi = 180, bg = "white", device = ragg::agg_png)
}
