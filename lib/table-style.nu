# table-style.nu — one visual language for interactive and standalone tables.
# `thin` is closed on every side and draws a rule between every pair of rows.
# Muted slate borders keep the cyan headers and purple row indices legible.
export-env {
    $env.config.table.mode = "thin"
    $env.config.color_config.header = {fg: "#7dcfff", attr: b}
    $env.config.color_config.separator = "#565f89"
    $env.config.color_config.row_index = {fg: "#bb9af7", attr: b}
}
