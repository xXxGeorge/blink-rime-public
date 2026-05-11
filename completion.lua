return {
  {
    'saghen/blink.cmp',
    dependencies = {
      "nvim-tree/nvim-web-devicons",
      "onsails/lspkind.nvim",
    },

    version = '1.*',

    ---@module 'blink.cmp'
    ---@type blink.cmp.Config
    opts = {
      snippets = {
        preset = "luasnip",
      },

      keymap = {
        preset = "none",
        ["<C-j>"] = { function(cmp) return cmp.select_next({ auto_insert = false }) end, "fallback", },
        ["<C-k>"] = { function(cmp) return cmp.select_prev({ auto_insert = false }) end, "fallback", },
        ["<C-;>"] = { function(cmp) return cmp.accept({ index = 2 }) end, "fallback", },
        ["<C-'>"] = { function(cmp) return cmp.accept({ index = 3 }) end, "fallback", },
        ["<C-/>"] = { function(cmp) return cmp.accept({ index = 4 }) end, "fallback", },
        ["<C-]>"] = { function(cmp) return cmp.accept({ index = 5 }) end, "fallback", },
        ["<C-.>"] = {
          function()
            vim.cmd("BlinkRimePage next")
            return true
          end,
          "fallback",
        },
        ["<C-,>"] = {
          function()
            vim.cmd("BlinkRimePage prev")
            return true
          end,
          "fallback",
        },

        ["<Tab>"] = {
          function(cmp)
            if cmp.snippet_active({ direction = 1 }) then
              return cmp.accept()
            end
          end,
          "snippet_forward",
          function(cmp) return cmp.accept() end,
          "fallback",
        },
        ["<S-Tab>"] = { "snippet_backward", "fallback", },
      },

      appearance = {
        nerd_font_variant = 'normal'
      },

      sources = {
        default = function()
          local filetype = vim.bo.filetype
          if filetype == "markdown" then
            return { "blink_rime" }
          end

          local success, node = pcall(vim.treesitter.get_node)
          if success and node and vim.tbl_contains({ "comment", "line_comment", "block_comment" }, node:type()) then
            return { "buffer" }
          else
            return { "lsp", "path", "snippets", "buffer" }
          end
        end,
        providers = {
          blink_rime = {
            name = "blink_rime",
            module = "blink-rime",
            score_offset = 100,
          },
          path = {
            score_offset = 95,
            opts = {
              get_cwd = function(_)
                return vim.fn.getcwd()
              end,
            },
          },
          buffer = {
            score_offset = 20,
          },
          lsp = {
            transform_items = function(_, items)
              return vim.tbl_filter(function(item)
                return item.kind ~= require("blink.cmp.types").CompletionItemKind.Text
              end, items)
            end,
            score_offset = 60,
            fallbacks = { "buffer" },
          },
          snippets = {
            score_offset = 70,
            should_show_items = function(ctx)
              return ctx.trigger.initial_kind ~= "trigger_character"
            end,
            fallbacks = { "buffer" },
          },
          cmdline = {
            min_keyword_length = 2,
            enabled = function()
              return vim.fn.getcmdtype() ~= ":" or not vim.fn.getcmdline():match("^[%%0-9,'<>%-]*!")
            end,
          },
        },
      },

      fuzzy = {
        implementation = "prefer_rust_with_warning",
        sorts = {
          "exact",
          "score",
          "sort_text",
        },
      },

      completion = {
        accept = { auto_brackets = { enabled = true } },
        list = {
          selection = {
            preselect = function(_)
              return not require("blink.cmp").snippet_active({ direction = 1 })
            end,
            auto_insert = false,
          },
        },
        menu = {
          border = "rounded",
          max_height = 20,
          draw = {
            columns = { { "label", "label_description", gap = 1 }, { "kind_icon", "kind" } },
            components = {
              kind_icon = {
                ellipsis = false,
                text = function(ctx)
                  local icon = ctx.kind_icon
                  if icon then
                  elseif vim.tbl_contains({ "Path" }, ctx.source_name) then
                    local dev_icon, _ = require("nvim-web-devicons").get_icon(ctx.label)
                    if dev_icon then
                      icon = dev_icon
                    end
                  else
                    icon = require("lspkind").symbolic(ctx.kind, { mode = "symbol" })
                  end
                  return icon .. ctx.icon_gap
                end,
                highlight = function(ctx)
                  local hl = ctx.kind_hl
                  if hl then
                  elseif vim.tbl_contains({ "Path" }, ctx.source_name) then
                    local dev_icon, dev_hl = require("nvim-web-devicons").get_icon(ctx.label)
                    if dev_icon then
                      hl = dev_hl
                    end
                  end
                  return hl
                end,
              },
            },
          },
        },
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 200,
          window = {
            min_width = 10,
            max_width = 120,
            max_height = 20,
            border = "rounded",
            winblend = 0,
            winhighlight = "Normal:BlinkCmpDoc,FloatBorder:BlinkCmpDocBorder,EndOfBuffer:BlinkCmpDoc",
            scrollbar = true,
            direction_priority = {
              menu_north = { "e", "w", "n", "s" },
              menu_south = { "e", "w", "s", "n" },
            },
          },
        },
        ghost_text = {
          enabled = true,
          show_with_selection = true,
          show_without_selection = false,
          show_with_menu = true,
          show_without_menu = true,
        },
      },

      signature = {
        enabled = true,
        window = {
          min_width = 1,
          max_width = 100,
          max_height = 10,
          border = "single",
          winblend = 0,
          winhighlight = "Normal:BlinkCmpSignatureHelp,FloatBorder:BlinkCmpSignatureHelpBorder",
          scrollbar = false,
          direction_priority = { "n" },
          treesitter_highlighting = true,
          show_documentation = true,
        },
      },

      cmdline = {
        completion = {
          menu = {
            auto_show = true,
          },
        },
        keymap = {
          preset = "none",
          ["<C-k>"] = { function(cmp) return cmp.select_prev({ auto_insert = false }) end, "fallback", },
          ["<C-j>"] = { function(cmp) return cmp.select_next({ auto_insert = false }) end, "fallback", },
          ["<Tab>"] = { function(cmp) return cmp.accept() end, "fallback", },
          ["<CR>"] = { function(cmp) if vim.fn.getcmdtype() == ":" then return cmp.accept_and_enter() end return false end, "fallback", },
        },
      },
    },

    opts_extend = { "sources.default" }
  }
}
