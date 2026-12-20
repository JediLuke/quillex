--[[
  Sample Lua for exercising Quillex highlighting and folding.

  Long bracket comments, long bracket strings, metatables, closures and
  a few levels of nested tables — enough structure for fold levels 1..5.
--]]

local M = {}

local MAX_DEPTH = 8
local GOLDEN = 1.6180339887
local HEX = 0xDEADBEEF
local SCIENTIFIC = 6.022e23

local GREETING = [[
This is a long-bracket string.
It runs across several lines,
which is exactly the point.
]]

local CONFIG = {
  editor = {
    view = {
      word_wrap = false,
      line_numbers = true,
      theme = {
        name = "midnight",
        palette = {
          background = "#12141a",
          foreground = "#d8dee9",
          keyword = "#c792ea",
        },
      },
    },
    search = {
      case_sensitive = false,
      excludes = { "_build/**", "deps/**", ".git/**" },
    },
  },
  version = "0.8.2",
}

-- A node type, built the usual Lua way.
local Node = {}
Node.__index = Node

function Node.new(name, weight)
  return setmetatable({
    name = name,
    weight = weight or 0,
    children = {},
  }, Node)
end

function Node:add(child)
  table.insert(self.children, child)
  return self
end

function Node:walk(depth, visit)
  depth = depth or 0
  visit(depth, self)

  if depth < MAX_DEPTH then
    for _, child in ipairs(self.children) do
      child:walk(depth + 1, visit)
    end
  end
end

function Node:total_weight()
  local total = 0
  self:walk(0, function(_, node)
    total = total + node.weight
  end)
  return total
end

local function memoize(fn)
  local cache = {}
  return function(n)
    if cache[n] == nil then
      cache[n] = fn(n)
    end
    return cache[n]
  end
end

local fib
fib = memoize(function(n)
  if n < 2 then
    return n
  else
    return fib(n - 1) + fib(n - 2)
  end
end)

function M.summarise(root)
  local rows = {}

  root:walk(0, function(depth, node)
    local indent = string.rep("  ", depth)
    local label = string.format("%s%-12s %10.4f", indent, node.name, node.weight * GOLDEN)
    rows[#rows + 1] = label
  end)

  return table.concat(rows, "\n")
end

function M.demo()
  local root = Node.new("root", 1)
  local branch = Node.new("branch", 2)

  branch:add(Node.new("leaf-a", 3)):add(Node.new("leaf-b", 4))
  root:add(branch)

  print(GREETING)
  print(M.summarise(root))
  print(("total: %.3f"):format(root:total_weight()))
  print(("fib(30) = %d"):format(fib(30)))
  print(("hex = %d, sci = %g"):format(HEX, SCIENTIFIC))
  print(CONFIG.editor.view.theme.palette.keyword)
end

return M
