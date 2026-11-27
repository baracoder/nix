-- indent-blankline (enabled via the LazyVim extra in lazyvim.json) with
-- rainbow-delimiters: brackets get rainbow colours, and the current-scope
-- indent guide takes the colour of the delimiter that opens that scope.

local highlight = {
  "RainbowRed",
  "RainbowYellow",
  "RainbowBlue",
  "RainbowOrange",
  "RainbowGreen",
  "RainbowViolet",
  "RainbowCyan",
}

return {
  {
    "HiPhish/rainbow-delimiters.nvim",
    event = "LazyFile",
    main = "rainbow-delimiters.setup",
    opts = {
      highlight = highlight,
    },
  },
  {
    "lukas-reineke/indent-blankline.nvim",
    dependencies = { "HiPhish/rainbow-delimiters.nvim" },
    opts = function(_, opts)
      local hooks = require("ibl.hooks")
      -- Re-applied on every colorscheme change so the groups survive :colorscheme.
      hooks.register(hooks.type.HIGHLIGHT_SETUP, function()
        vim.api.nvim_set_hl(0, "RainbowRed", { fg = "#E06C75" })
        vim.api.nvim_set_hl(0, "RainbowYellow", { fg = "#E5C07B" })
        vim.api.nvim_set_hl(0, "RainbowBlue", { fg = "#61AFEF" })
        vim.api.nvim_set_hl(0, "RainbowOrange", { fg = "#D19A66" })
        vim.api.nvim_set_hl(0, "RainbowGreen", { fg = "#98C379" })
        vim.api.nvim_set_hl(0, "RainbowViolet", { fg = "#C678DD" })
        vim.api.nvim_set_hl(0, "RainbowCyan", { fg = "#56B6C2" })
      end)
      -- Colour the scope guide like the delimiter rainbow-delimiters drew.
      hooks.register(hooks.type.SCOPE_HIGHLIGHT, hooks.builtin.scope_highlight_from_extmark)

      opts.scope = vim.tbl_deep_extend("force", opts.scope or {}, { highlight = highlight })
      opts.indent = vim.tbl_deep_extend("force", opts.indent or {}, { highlight = highlight })
      return opts
    end,
  },
}
