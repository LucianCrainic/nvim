return {
  {
    "brianhuster/live-preview.nvim",
    cmd = "LivePreview",
    dependencies = { "nvim-telescope/telescope.nvim" },
    config = function() require("livepreview.config").set { picker = "telescope" } end,
  },
}
