---@class RexCtx
---@field session_id? string
---@field block_id? string
---@field cliend_id? string
---@field origin? string
---@field server? string

---@alias RexKeyHandler fun(ctx: RexCtx, ev: table): boolean?
---@alias RexApiResult table?

---@class RexActionDef
---@field name string  Lowercase letters, digits, and underscores
---@field title string
---@field run fun(ctx: RexCtx, args: table): any
---@field description? string
---@field category? string
---@field keywords? string
---@field args? table  Argument type definition or JSON Schema

---@class RexBinding
---@field key string
---@field mode? string
---@field action? string
---@field fn? function
---@field args? table
---@field source string

---@class RexMode
---@field name string
---@field exclusive boolean
---@field source string

---@class RexHostDef
---@field label string
---@field endpoints? string[]
---@field endpoint? string
---@field id? string
---@field icon? string

---@class RexExecOpts
---@field cwd? string
---@field env? table<string, string|false>
---@field clear_env? boolean
---@field stdin? string|boolean
---@field timeout? number
---@field stdout? boolean|fun(chunk: string)
---@field stderr? boolean|fun(chunk: string)
---@field text? boolean
---@field detach? boolean  (exec.start only)

---@class RexExecResult
---@field code integer
---@field signal? string
---@field stdout string
---@field stderr string
---@field timed_out boolean
---@field ok boolean

---@class RexExecHandle
---@field pid integer
---@field wait fun(self: RexExecHandle, seconds?: number): RexExecResult?, string?
---@field write fun(self: RexExecHandle, data: string): boolean?, string?
---@field close_stdin fun(self: RexExecHandle)
---@field kill fun(self: RexExecHandle, signal?: string|integer)
---@field running fun(self: RexExecHandle): boolean

---@class RexExec
---@overload fun(argv: string[], opts?: RexExecOpts): RexExecResult?, string?
---@field start fun(argv: string[], opts?: RexExecOpts): RexExecHandle?, string?

---@class RexLayout
---@field block fun(spec: { flavor: string, options?: table }): table
---@field horizontal fun(ratio: number, a: table, b: table): table
---@field vertical fun(ratio: number, a: table, b: table): table

---@class Rex
---@field bind fun(key: string, target: string|RexKeyHandler, args?: table)
---@field unbind fun(arg: string|table, target?: string|function): integer
---@field mode fun(name: string, options?: { exclusive?: boolean })
---@field bindings fun(filter?: { key?: string, mode?: string, action?: string }): RexBinding[]
---@field modes fun(): RexMode[]
---@field action fun(def: RexActionDef)
---@field invoke fun(name: string, args?: table): any, string?
---@field client { queue: fun(name: string, args?: table) }
---@field session table<string, fun(args?: table): table?, string?>
---@field call fun(method: string, args?: table): table?, string?
---@field block { call: fun(creator: string, method: string, args?: table): table?, string? }
---@field layout RexLayout
---@field host fun(def: RexHostDef)
---@field servers fun(): string[]
---@field server fun(label: string): table
---@field exec RexExec

---@class RexJson
---@field encode fun(value: any, opts?: { indent?: boolean }): string?, string?
---@field decode fun(text: string): any, string?
---@field json RexJson
---@field log fun(levelOrMessage: string, message?: string)
