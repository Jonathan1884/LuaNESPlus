-- Parser and evaluator for analog/digital controller expressions.
-- Precedence: NOT, AND, XOR, OR. Inputs resolve to normalized values in [0,1].
local M={}
local function tokenize(source)
 local out,i={},1
 source=tostring(source or "")
 while i<=#source do
  local ch=source:sub(i,i)
  if ch:match("%s") then i=i+1
  elseif ch=="(" or ch==")" or ch=="," then out[#out+1]=ch; i=i+1
  else
   local token=source:sub(i):match("^([%w_:%+%-%.]+)")
   if not token then error("Invalid character at position "..i) end
   out[#out+1]=token; i=i+#token
  end
 end
 return out
end
local function parse(source)
 local tokens=tokenize(source); local at=1
 local function peek() return tokens[at] end
 local function take() local v=tokens[at]; at=at+1; return v end
 local parse_or,parse_xor,parse_and,parse_unary
 local function primary()
  local t=peek()
  if not t then error("Expected an input") end
  if t=="(" then
   take()
   local node=parse_or()
   if take()~=")" then error("Missing closing parenthesis") end
   return node
  end
  if (t=="OR" or t=="AND" or t=="XOR") and tokens[at+1]=="(" then
   local op=take():lower(); take()
   local left=parse_or()
   if take()~="," then error("Expected comma in legacy operator call") end
   local right=parse_or()
   if take()~=")" then error("Missing closing parenthesis in legacy operator call") end
   return {kind=op,left=left,right=right}
  end
  if t=="NOT" and tokens[at+1]=="(" then
   take(); take()
   local child=parse_or()
   if take()~=")" then error("Missing closing parenthesis in legacy NOT call") end
   return {kind="not",child=child}
  end
  if t=="AND" or t=="OR" or t=="XOR" or t==")" then error("Expected an input, got "..t) end
  take()
  return {kind="input",name=t}
 end
 parse_unary=function()
  if peek()=="NOT" then take(); return {kind="not",child=parse_unary()} end
  return primary()
 end
 local function binary(next_parser,operator)
  local left=next_parser()
  while peek()==operator do
   take()
   left={kind=operator:lower(),left=left,right=next_parser()}
  end
  return left
 end
 parse_and=function() return binary(parse_unary,"AND") end
 parse_xor=function() return binary(parse_and,"XOR") end
 parse_or=function() return binary(parse_xor,"OR") end
 if #tokens==0 then return nil end
 local tree=parse_or()
 if at<=#tokens then error("Unexpected token "..tostring(peek())) end
 return tree
end
M.parse=parse
local function clamp(value)
 value=tonumber(value) or 0
 return math.max(0,math.min(1,value))
end
local function evaluate_node(node,values)
 if not node then return 0 end
 if node.kind=="input" then return clamp(values[node.name]) end
 if node.kind=="not" then return 1-evaluate_node(node.child,values) end
 local a,b=evaluate_node(node.left,values),evaluate_node(node.right,values)
 if node.kind=="or" then return math.max(a,b) end
 if node.kind=="and" then return math.min(a,b) end
 if node.kind=="xor" then return math.abs(a-b) end
 return 0
end
function M.evaluate(source,values)
 if type(source)~="string" or source:match("^%s*$") then return 0 end
 local ok,tree=pcall(parse,source)
 if not ok then return 0,tree end
 return evaluate_node(tree,values or {})
end
return M
