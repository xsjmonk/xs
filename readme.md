<!-- revised_at: 2026-02-06 16:34:50 +0100 (Europe/Oslo) -->
# XS language — rules & patterns (living spec)

> **Authoritative, consolidated specification** of the xs language.
> This document merges all confirmed rules, limitations, internal helpers,
> and patterns that have been introduced, corrected, or persisted over time.
> When conflicts exist, **this document wins**.

---


## 1) Execution regions & scope

### Region‑scoped variables


**Type inference pitfall (important):**

* Never write `var x = null;` (or `var x = somethingNullable;` that can be null at compile-time). `var` requires a concrete initializer so the compiler can lock the variable's runtime type and emit correct coercions.
* Variables are **region‑scoped**, not block‑scoped.
* A *region* is one of:

  * **Top‑level (main program)**
  * `func`
  * `void`
  * `Site` / `SiteConfig`

Block constructs (`if`, `for`, `while`, etc.) **do not introduce new scope**.

---

### Redeclaration rules

* Redeclaration of a variable **in the same region is allowed**.
* Redeclaration:

  * **Does not create** a new variable
  * With initializer → behaves like an **assignment**
  * Without initializer → **ignored**

Example:

```xs
int a = 1;
if(true) {
	int a = 2;   // assignment, not a new variable
}
// a == 2
```

---

### Where declarations are allowed

* Allowed inside:

  * `if`
  * `for`
  * `while`
  * `try`
  * `finally`

* **NOT allowed** inside:

  * `do`
  * `catch`

Declaring inside forbidden blocks is a **compile‑time error**.

---

### Type consistency per region

Each variable has **one effective type per region**.

* Weak types: `var`, `object`

Rules:

* Weak → strong upgrade is **allowed**
* Strong → weak redeclare is **ignored**
* Strong → different strong redeclare → **compile‑time error**

  * Compiler must report **both declaration locations**

---

### Initialization happens once

* Automatic initialization (e.g. `StringBuilder`, collections) occurs **only on the first declaration**
* Redeclarations **never reinitialize** the variable

Example:

```xs
StringBuilder sb;
_ sb.Append("a");
if(true) {
	StringBuilder sb;
	_ sb.Append("b");
}
// sb == "ab"
```

---

### Regex escapes in normal strings

XS normal strings differ from C# strings when writing regular expressions. The
parser handles recognized string escapes (`\n`, `\r`, `\t`, `\\`, `\"`, etc.)
specially, but preserves unknown escapes as a backslash and the following
character.

Write regex escapes with one backslash:

```xs
string pattern = "\s+";
string digits = "\d+";
string dot = "\.";
```

Do not use C#-style doubled regex escapes such as `"\\s+"`; in XS this is an
escaped literal backslash followed by `s`, not the regex whitespace class.
Use `@"..."` only when backslashes should remain literal, or `<<< >>>` for
larger regex templates.

## 2) Imports, CLR interop & naming

### Imports

* Imports must appear **only at the top of the file**
* Syntax:

```xs
import Full.Namespace.OrType as Alias;
```

* The alias replaces the **first segment after `clr.`**
* **Aliases still require the `clr.` prefix** when referenced (`clr.Alias...`, not `Alias...`)

Example:

```xs
import System.String as Str;
clr.Str.IsNullOrWhiteSpace(s);
```

---

### Template files (`import <file>.xst`)

A script can include functions and globals from a template file. Put a directive in the script header:

```xs
import Ex.Console as Console;
import templates\common.xst

=> greet("world");
```

Syntax:

```
import <path>.xst [;]
```

* Write the path **without braces**. `import {common.xst}` is an error.
* The path must end in `.xst`. The extension is not case-sensitive.
* Accepted path forms: a bare file name (`tools.xst`), a subfolder (`templates\common.xst`), a parent folder (`../templates/common.xst`), or a full path (`d:\lib\tools.xst`). Forward and back slashes both work.
* A relative path is resolved against the folder that contains the script, not the current working directory.
* A directive may share a line with a statement: `import tools.xst => greet("a");`.
* Text that looks like a directive inside a comment or a string is ignored.
* A directive belongs to the script header: after the CLR imports and before the first statement of the main part. A directive after the main part has started is an error.
* A template imported more than once is included once.

A template file may contain:

* `func` and `void` definitions
* CLR imports (`import X as Y;`)
* `@name = ...;` globals. Each global statement must end with `;`.

A template file may not contain:

* another `import <file>.xst` (nested imports are not supported)
* top-level statements, including `=>` and `return`

How the parts combine:

* CLR imports from a template are added after the script's header imports. An identical import line in both places is accepted. The same alias bound to two different types is an error.
* Functions in the script and its templates share one name space. Two functions with the same name and number of parameters are a compile error that names both places.
* The same `@name` global declared in two different templates is an error.
* Template globals are set before the script's own main statements. The script can read a template global, but a template global cannot read a global that the script defines.

Site-mode crawler files (`Site { }`) do not accept template imports.

Example:

```xs
// templates\common.xst
@greeting = "hi";
func greet(name) { => @greeting & " " & name; }
```

```xs
// main.xs
import templates\common.xst
=> greet("world");
```

The result is `hi world`.

---

### CLR calls (strict rule)

* **Every CLR call must be prefixed with `clr.`**
* Applies to:

  * static methods
  * instance methods
  * properties

Examples:

```xs
clr.System.Math.Ceiling(x);
clr.Path.GetExtension(p);
```

---

### Extension‑style calls

* Only **self‑defined `func` methods** may be called extension‑style
* CLR methods **cannot** be called extension‑style

Allowed:

```xs
func Foo(x) { ... }
x.Foo();
```

Not allowed:

```xs
s.ToLower();  // CLR method → invalid
```

---

### Reserved keywords

* `finally` is a **keyword** (used by `try { } finally { }`); never use it as an identifier
* `url` is a **keyword** (the current script folder / crawler URL context)
* Do **not** use `url` as an identifier in any position: variable name,
  parameter name, global name, field/property name, anonymous-object property,
  or dictionary/member alias
* Use a safe identifier such as `uri`, `pageUrl`, or `targetUrl` instead
* The built-in expression `url` remains valid where the language defines it,
  and the text `url` is valid inside quoted strings and regular expressions

Invalid:

```xs
var url = "";
func load(url) { => url; }
var item = new { url = "https://example.com" };
```

Valid:

```xs
string uri = url;
func load(pageUrl) { => pageUrl; }
var item = new { uri = "https://example.com" };
```

---

## 3) Script parameters & globals

### Positional parameters

* `[p1]`, `[p2]`, … map to runner arguments

```text
clr script.xs arg1 arg2 ...
```

---

### Globals

* Global variables start with `@`
* Example:

```xs
@scriptDir = url;
```

Rules:

* Globals **do not support explicit type keywords**
* Globals are visible everywhere

---

## 4) Strings

### String forms

* Normal: `"text"`
* Verbatim: `@"text"`
* Free‑text (multiline literal):

```xs
StringBuilder cmd =<<<
any text
multiple lines
>>>;
```

Rules:

* Content is literal
* Prefer declaring free‑text blocks as `StringBuilder`
* **Single-quote characters (`'`) ARE supported inside xs string literals.**
  * Source of truth: grammar `stringCh = ANY - '"' - control - backslash` does not exclude `'`; production crawler scripts use it inside regexes (e.g. `[\"\"']`).
  * A portable fallback remains `chr(39)` + `&` (string concat), e.g. `"can" & chr(39) & "t"`.

---

### Operators

* String concatenation: `&`

---

### Quoting & escaping rules (practical)

When embedding quotes inside an xs string literal, escape them using backslash sequences:

```xs
string a = "a\"b";              // a"b
string git = " --format=\"%(refname:short)\"";
```

For complex scripts or commands with heavy quoting, prefer free‑text `StringBuilder <<< >>>` and do placeholder replace.

---


## 6) Collections, indexing & literals

### Primary collection type

* C# arrays are **not supported**
* Use **ArrayList**

---

### Array‑like accessor

* Use **`[expr]`**, not `.get_item`
* `expr` is limited to:

  * `int`
  * `string`

The operator is resolved in two stages:

* At runtime, XS supports `ArrayList`/`IList`, arrays, dictionaries, CLR
  indexers, strings, and enumerable fallback where an integer index is valid.
* At compile time, the result type is inferred from the **static type** of the
  collection. Non-generic collections such as `ArrayList` and many framework
  collections infer an `object` result. Cast the element before accessing
  typed members:

```xs
var match = (clr.System.Text.RegularExpressions.Match)(matches[i]);
string value = match.Groups["matched"].Value;
```

Cast precedence matters: `(Type)items[i]` may be parsed as a cast of
`items` followed by indexing the cast result. To cast the indexed element,
parenthesize the complete indexing expression: `(Type)(items[i])`. A
two-step cast is also valid and explicit:

```xs
var itemValue = matches[i];
var match = (clr.System.Text.RegularExpressions.Match)itemValue;
```

**Cast also binds before `..` member access** (not C# precedence):

```xs
// WRONG — ((bool)response)..IsSuccessStatusCode throws InvalidCastException
if((bool)response..IsSuccessStatusCode) { ... }

// CORRECT
if((bool)(response..IsSuccessStatusCode)) { ... }
if(response..StatusCode == 200) { ... }
```

Inside `try/catch`, the wrong form fails silently and can look like a feature
flag or API problem (production case: `1688_glasses.xs` `TranslateText`).

Examples:

```xs
items[0];
dict["key"];
```

#### Regex named‑group access

```xs
m["groupName"];
```

---

### Bracket ambiguity: Dictionary access vs ArrayList literal

XS uses the same bracket syntax for two different meanings. The parser resolves the ambiguity using a fixed lookahead rule.

#### Dictionary access (engine/internal dictionary)

**Form (token shape):**

* `[` **ident** `]`

**Parser rule (authoritative):** the grammar checks the following before deciding how to parse a bracketed expression:

```csharp
bool IsDictionaryAccess()
{
	return la.kind == _lbrack
		&& Peek(1).kind == _ident
		&& Peek(2).kind == _rbrack;
}
```

**Semantics:**

* If the token sequence is exactly `[` ident `]`, it is parsed as **DictionaryAccess("ident")**.
* This is how positional parameters work: `[p1]`, `[p2]`, … are dictionary lookups for keys `"p1"`, `"p2"`, …

Examples:

```xs
string folder = [p1].ToString();
var user = [p2];
```

#### ArrayList literal (collection literal)

**Form:**

* `[` `Expr` { `,` `Expr` } `]`

**Semantics:**

* Produces a CLR `System.Collections.ArrayList`.

Examples:

```xs
var a = ["1", "2"];
var b = [BuildProxyTpl()];
var c = [1, 2, 3];
```

#### Critical disambiguation rule

Because `[` **ident** `]` is reserved for dictionary access, the following is **not** an ArrayList literal:

```xs
[p1];
```

It is always parsed as a dictionary lookup: **DictionaryAccess("p1")**.

---

### One‑element ArrayList whose element comes from a variable

To construct an ArrayList with a single element that is the value of a variable (e.g. `p1`), you must break the exact token pattern `[` ident `]`.

Recommended patterns:

1. Parenthesize the expression:

```xs
var one = [(p1)];
```

2. Use any expression involving the variable:

```xs
var one = [p1 & ""];       // if you want string coercion
var one = [(string)p1];     // via type conversion
```

These forms cannot match `IsDictionaryAccess()` and therefore are parsed as an **ArrayList literal** with one element.

---

### Array‑like initialization (literal)

Supported syntax:

```xs
[expr1, expr2]
```

Common use (config templates):

```xs
func BuildConfigTpl() {
	=> new {
		logLevel: "",
		proxies: [BuildProxyTpl()]
	};
}

func BuildProxyTpl() {
	=> new {
		appNames: ["app"],
		socks5ProxyEndpoint: "",
		supportedProtocols: ["tcp"],
		ipRanges: ["192.168.0.1"]
	};
}
```

---

## 7) Control flow & restrictions

### Supported constructs

* `if / elseif / else`
* `for`, `while`, `do while`
* `try { } catch { <one-or-more statements> }`  (empty catch body `catch {}` is not supported)
* `try { } finally { }` and `try { } catch { <one-or-more statements> } finally { }` (see **try / catch / finally** below)
* labels + `goto`
* `break`, `continue`

---

### try / catch / finally

Forms:

* `try { } catch { <one-or-more statements> }`
* `try { } finally { }`
* `try { } catch { <one-or-more statements> } finally { }`

Rules:

* `catch` must come before `finally`
* a `try` needs a `catch`, a `finally`, or both
* `finally { }` may be empty
* declarations are allowed inside `finally`; a variable declared there is visible after the statement

Example:

```xs
StringBuilder sb;
try {
	_ sb.Append("T");
	_ clr.System.Int32.Parse("x");
} catch {
	_ sb.Append("C");
} finally {
	_ sb.Append("F");
}
// sb.ToString() is "TCF"
=> sb.ToString();
```

`finally` runs once each time the statement is left:

* normal completion: after the `try` block, or after the `catch` block if it ran
* an exception is caught: `catch` runs, then `finally`
* an exception is not caught by this statement: `finally` runs, then the exception continues outward
* `return` / `=>` inside `try` or `catch` in a `func` or `void`: the returned expression is evaluated first, then `finally` runs, then the function returns
* `goto` to a label outside the statement: `finally` runs before the jump
* `break` / `continue` in the `try` block (directly or inside an `if`) that leave a loop: `finally` runs before the jump

Not allowed inside `finally` (compile-time error):

* `return` and `=>`
* `goto`
* labels (`name:`)
* `try`, `catch`, or `finally` (nested)
* `break` or `continue` that would leave the `finally` block (a loop inside the `finally` body can use `break` and `continue`)

Known limitation:

* a `goto` written directly as a statement of a `try` block is a syntax error; put it inside an `if` block within the `try` block

### Hard restrictions

* No `foreach`
* No `using`
* No `async` (user-defined async methods are not supported)
* `await` is supported **only** as a wrapper for **direct CLR native method calls** returning `Task`/`Task<T>`/`ValueTask`/`ValueTask<T>` (details below)
* No delegates or events
* No `out / ref / in / params`
* No nullable types
* No `throw`

---

---

## 7.1 `await` for CLR async methods (limited feature)

XS does **not** implement a general async runtime. There is **no** user-defined `async` methods, no `await` over arbitrary expressions, and no task scheduling model in xs.

XS supports `await` only as a **compile-time wrapper** that:

1) Calls a **CLR native method** (static or instance) that returns an awaitable:
   * `System.Threading.Tasks.Task`
   * `System.Threading.Tasks.Task<T>`
   * `System.Threading.Tasks.ValueTask`
   * `System.Threading.Tasks.ValueTask<T>`

2) Emits the synchronous await tail pattern:

* `GetAwaiter()` → `GetResult()`

This allows xs scripts to call common .NET async APIs (e.g. `WriteAllTextAsync`) while still running synchronously from the perspective of xs.

### Allowed forms (must match exactly)

`await` must be applied directly to a **CLR native method call node**:

1) **CLR static method call**

```xs
var n = await clr.System.Threading.Tasks.Task.FromResult(123);
```

2) **CLR instance method call**

```xs
var h = clr.AwaitInterpreter_Test.AwaitTestHelper.Create();
var x = await h.GetIntAsync(41);
```

### Disallowed forms (must throw at compile-time)

These are rejected by design to keep parsing and binding stable:

```xs
var t = clr.System.Threading.Tasks.Task.FromResult(7);
var x = await t;                     // NOT allowed: operand is a variable

var x = await (clr.System.Threading.Tasks.Task.FromResult(7));  // NOT allowed: parenthesized operand

func MakeTask() { => clr.System.Threading.Tasks.Task.FromResult(1); }
var x = await MakeTask();            // NOT allowed: user-defined method

var x = await (SomeExpr + 1);        // NOT allowed: general expression
```

> If you need grouping/precedence, parenthesize the **whole await expression**, not the operand:
>
> ```xs
> var x = (await clr.System.Threading.Tasks.Task.FromResult(1)) + 2;   // OK
> ```

### Result semantics (stack consistency)

* `await Task<T>` / `await ValueTask<T>` yields the `T` result.
* `await Task` / `await ValueTask` is **void-like** and yields `null`.
  * This is important for the `_` pop operator and statement stack balancing:
    * `_ await someTaskReturningMethod();` is always valid.

### Parameter and type handling (must be systematic)

Because xs emits direct `call/callvirt` against `MethodInfo`, the compiler must adapt argument values to match the CLR signature **exactly**:

* Value-type parameters:
  * `unbox.any` when the value is stored as `object`
  * numeric conversions must follow the same rules as existing CLR bound calls
* Reference-type parameters:
  * `castclass` when the value is `object`
  * `box` when passing a value type to `object` / interface

Unsupported (must fail at bind time):

* `ref/out/in/params` parameters (xs does not support these modifiers)

### Precedence notes

`await` is a unary operator. When mixing with `+` or `&`, prefer parentheses:

```xs
var s = "A" & (await h.GetStringValueTaskAsync("B")) & "C";
var n = (await h.GetIntAsync(41)) + 1;
```

### Practical example: calling .NET async I/O

```xs
func Run1(path, content) {
	_ await clr.System.IO.File.WriteAllTextAsync(path.ToString(), content.ToString());
	=> "OK";
}

=> Run1("d:\\t.txt", "hello");
```


### `elseif` only

* Must use `elseif`
* `else if` is **not supported**

---

## 8) Returns & main‑program limits

### func / void

* Early `return` **is allowed**
* Early `return` **is allowed inside `catch`**
* **Empty catch body is not supported**: `catch {}` is invalid
* `catch` cannot contain `goto`
* Variables may be declared just-in-time when first used (no need to predeclare at top)

Rule of thumb: `return` is allowed in both `try` and `catch`; keep `catch` blocks non-empty and avoid `goto` inside `try`/`catch`.

* Early `return` **is allowed**
* Early `return` **is allowed inside `catch`** (engine update)
* `catch` still cannot contain `goto`
* `return` / `=>` inside `try` or `catch` runs that statement's `finally` first
* `return` / `=>` is **not allowed inside `finally`**

**Rule of thumb:** `return` / `=>` are allowed in both `try` and `catch` now; use them when they simplify control flow. Keep `catch` blocks non-empty and avoid `goto` inside `try`/`catch`.

---

### Top‑level (main program)

The main program is **restricted**:

* Avoid early return
* `=>` is not allowed inside a `try` or `finally` block in the main program
* `goto` out of a `try` or `catch` block runs that statement's `finally` first
* Prefer:

  * straight‑line logic + final `=> result;`
  * or branching with `goto done` → single `=>`

Canonical pattern:

```xs
string result = "ok";

if(error) {
	result = "fail";
	goto done;
}

// main logic

done:
=> result;
```

---

## 9) Operators & precedence highlights

* Ternary `?:`
* Logical: `||`, `&&`
* Equality / relational: `== != < > <= >=`
* Numeric: `+ - * / %`
* Int variants: `+i -i *i \\`
* Bitwise: `|`
* String concat: `&`

### Special operators

* `..` — force CLR property/method resolution when type is unknown
  * **Cast binds before `..`:** write `(bool)(response..IsSuccessStatusCode)`,
    not `(bool)response..IsSuccessStatusCode`
* `->` — computed property access (anonymous/dynamic property access)
  * Left side is an **object**
  * Right side is an **expression** (commonly a computed string property name)
  * **Lowest precedence operator** — use parentheses when mixing with `&`, `+`, etc.
    * Example: `"Name: " & (obj -> propName)`

---

## 10) LINQ via Dlinq

* Import:

```xs
import Dlinq.Linq as Dlinq;
```

* Methods:

  * `clr.Dlinq.Select`
  * `clr.Dlinq.Where`
  * `clr.Dlinq.OrderBy`
  * `clr.Dlinq.Any`

Rules:

* First argument: `IEnumerable`
* Second argument: `string` lambda expression
* Return type: **ArrayList**

---

## 11) PowerShell integration patterns

* Preferred runner (captured output):

```xs
RunPowershellFromMemory(command, shouldShowError)
```

* Uses `powershell.exe -EncodedCommand`
* Returns stdout
* stderr optionally shown via `mark`

Important:

* `clr.Ex.Powershell.Run(cmd)` returns a result object (normal+error output) but may also write directly to console; do not rely on it for captured stdout.
* When building multi-line PowerShell bodies, prefer `StringBuilder <<< >>>` + placeholder replace.

---

## 12) Canonical templates

### User config (standard trio)

Additional rule:
* When holding loaded config in a `var`, **initialize it from `CreateConfigTpl(...)`** (two parameters) so the shape is known before calling `LoadUserConfig(...)`.
* Do not use `var cfg = null` as a placeholder.

* **Do not initialize `var` with `null` anywhere** (e.g., `var a = null;`). `var` needs a non-null initializer so the compiler can infer the destination type; otherwise assignments/coercions may fail at compile time (e.g., `EmitCoerce` with `toType` = null).


* `GetUserConfigPath(fileName)`
* `LoadUserConfig(fileName, templateObj)` — template must have full structure
* `SaveUserConfig(fileName, obj)`

---

### Working folder initializer

* `GetWorkingFolder([p1])`

  * Loads `last_folder` from user config
  * Prompts to confirm/change
  * Loops until folder exists
  * Returns normalized folder path

---

## 13) Practical style guidelines

### Script architecture

* Keep methods independent and focused on one responsibility. Do not tightly
  couple methods together through hidden state or side effects.
* Build complex tasks by chaining independent methods as a clear pipeline:

```xs
string html = DownloadPage(targetUrl);
string content = ExtractContent(html);
string result = FormatResult(content);
=> result;
```

* Each pipeline stage should have a clear input and output, making it possible
  to test, replace, or reuse that stage independently.
* When a .NET object implements disposal, dispose it immediately after its
  final use. XS has no `using` statement, so use an explicit `Dispose()` call,
  normally in a `try`/`catch`-safe flow where cleanup is guaranteed.

* **Anonymous objects are immutable.** To "set" a property, create a new object and reassign:

```xs
cfg = new { gcloud_application_auth_time: now.ToString(), last_claude_working_folder: workingFolder };
```

* Use **tabs** for indentation
* Prefer explicit types (`int`, `string`, `bool`, `double`, `StringBuilder`) when possible
* Use `var` for complex CLR types
* **`var` must be initialized to a known object shape.** Never write `var cfg = null`.
  * Rationale: `var` inference needs a concrete initializer so the compiler can lock object structure.
  * For config objects, always initialize using `CreateConfigTpl(...)` (two parameters) rather than `null`.

* Combine same‑type declarations:

```xs
string s1 = "a string", s2 = "another";
int i = 0, n = 0;
```

* Do not use `var x = null;`. The compiler cannot infer a concrete runtime type
  from `null`; initialize `var` with a non-null value that establishes its
  shape, or use an explicit type.
* Convert `func` parameters to concrete locals early
* Keep main program short; move logic into `func` / `void`
* Avoid exceptions (`throw` not supported)
* Put the opening `{` on the same line as the declaration or control statement.
* Keep short conditional statements compact when readability is preserved:

```xs
if(a == 1) { return 1; }
else { return 0; }
```

* Prefer compact code that remains immediately readable. Use multiple lines
  when a one-line statement would hide control flow, important conditions, or
  side effects.

---

## 14) Quick correctness examples

### Redeclare behaves like assignment

```xs
void test() {
	int total = 1;
	if(true) {
		int total = 5;
	}
	[p] = total; // 5
}
```

### StringBuilder not reinitialized

```xs
void test() {
	StringBuilder sb;
	_ sb.Append("a");
	if(true) {
		StringBuilder sb;
		_ sb.Append("b");
	}
	[p] = sb.ToString(); // "ab"
}
```

---

## 15) Automation lessons (generic)

### Defensive automation principles

* **Do not change user state implicitly**.
  Scripts should not alter the caller’s working context (current branch, working directory, selection state) unless explicitly requested.

* **Prefer explicit policy over inference**.
  When a condition cannot be determined reliably (e.g., missing metadata, absent upstream, partial state), apply a clear, documented rule instead of guessing.

* **Fail-safe defaults**.
  When parsing or external commands behave unexpectedly, default to *not performing destructive actions*.

* **Avoid hidden control flow**.
  Do not return from inside `catch`. Capture results and decide after structured error handling.

* **Use stable primitives for text processing**.
  When language overload resolution is limited, prefer well-defined primitives (e.g., regex-based splitting) over ambiguous helpers.

---

## 16) Common methods (frequent reusable helpers)

This section is a **living index** of generic helpers and patterns that recur across scripts.
Items here should remain **technology-agnostic** and broadly reusable.

### 16.1 Console / logging

* `mark(color, content)`
  * Single responsibility: render formatted output.
  * Always normalize line endings (`
`).
  * Do not embed logic in presentation helpers.

### 16.2 Path helpers

* `NormalizeFolder(path)`
  * Ensures a consistent trailing directory separator.
  * Never mutates global state.

* `CurrentPath(relativePath)`
  * Resolves paths relative to a known base (e.g., script folder).

### 16.3 PowerShell execution (native vs user-defined)

**Important distinction:** `clr.Ex.*` methods are **engine-provided extension methods** — they live in external extension assemblies loaded at engine boot (`ExtensionConsole`, `ClrMiniProgram`, `ClrDotNet`), not user-defined xs. Anything else (even commonly used helpers such as `RunPowershellFromMemory`) is **user-defined**.

#### Native PowerShell runner

* `ProcessExecutionResult clr.Ex.Powershell.Run(object cmd, object engines = null)`

  * Returns a **result object** containing **normal output** and **error output**.

  * Executes PowerShell and **redirects output directly to the current CLR console**.
  * Intended for *side-effect* commands (logging, progress, provisioning).
  * If `engines` contains `"pwsh"` or `"pwsh.exe"`, PowerShell 7 is used.
    Otherwise, it falls back to **Windows PowerShell (`powershell.exe`)**.
  * In XS: `_ clr.Ex.Powershell.Run(psBlock, ["pwsh"]);` — the **second argument**
    selects the host; prefer `& $scriptPath @args` inside the block instead of
    nesting `pwsh.exe -File` when `engines` is already `["pwsh"]`.
    See **`xs-language/SKILL.md`** (Native PowerShell 7).
  * Return value should **not** be relied on for captured stdout.

#### User-defined PowerShell runner (pattern)

* `string RunPowershellFromMemory(command, shouldShowError)`

  * **Not a native method** — defined by the user in xs.
  * Executes PowerShell via `-EncodedCommand`.
  * **Does not redirect output to the CLR console**.
  * Captures **stdout as string**, suitable for parsing and further xs processing.
  * Best used when PowerShell is treated as a *function* returning a value.

Guideline:

* Use `clr.Ex.Powershell.Run(...)` for commands whose output is meant for the console.
* Use a user-defined `RunPowershellFromMemory(...)` when stdout must be consumed programmatically.

### 16.4 Text processing
 Text processing

* Prefer **regex-based splitting** when multiple delimiters are possible.
* Normalize input before parsing (trim, remove empty lines).

### 16.5 Safe parsing pattern

* Never return from inside `catch`.
* Pattern:

```xs
bool ok = false;
int value = 0;

try {
    value = Parse(x);
    ok = true;
}
catch {
    ok = false;
}

if(!ok) {
    // fallback or skip
}
```

This section should evolve over time as stable patterns emerge.


### 16.6 PowerShell CRLF alignment (Windows-safe output)

When generating or emitting PowerShell scripts or text intended for Windows tools:

* **Always use CRLF (`\r\n`)**, not LF (`\n`) alone.
* Do not rely on implicit newline behavior of helpers or the host.
* Normalize explicitly when building output strings.

Recommended patterns:

```xs
// Explicit CRLF in literals
string s = "line1\r\nline2\r\n";

// When composing dynamically
StringBuilder sb;
_ sb.Append("line1").Append("\r\n");
_ sb.Append("line2").Append("\r\n");
```

Rationale:

* Some Windows tools (PowerShell, cmd.exe, legacy parsers) mis-align or concatenate output when only LF is used.
* Explicit CRLF avoids invisible formatting bugs and makes output copy‑paste safe.


### 16.7 StringBuilder mutation pattern (avoid intermediate strings)

When using `StringBuilder` as a template holder, **prefer mutating it in-place**
instead of calling `.ToString()` and creating new strings.

Anti-pattern (creates intermediate strings):

```xs
string ps = tpl.ToString()
	.Replstr("__P__", pathPS)
	.Replstr("__A__", argsPS);

_ clr.Ex.Powershell.Run(ps, []);
```

Preferred pattern (in-place mutation):

```xs
_ tpl.Replace("__P__", pathPS);
_ tpl.Replace("__A__", argsPS);

_ clr.Ex.Powershell.Run(tpl, []);
```

Rationale:

* Avoids unnecessary string allocations
* Preserves `StringBuilder` semantics
* Clearer intent: template → mutate → consume
* Especially important for large multi-line templates

```
# XS extension methods
  ├─ Clipboard
  ├─ Json
  ├─ Sql
  ├─ Csv
  ├─ Http
  ├─ StatusConsole
  └─ TableConsole
```

This section documents **engine-provided internal methods** exposed to xs scripts.
They behave like a **standard library** and are callable via `clr.Ex.*` unless otherwise noted.

This is a **living API reference**:
- Signatures are intentionally concise
- Semantics are stable unless explicitly changed
- This section should be extended over time as new internals are added

---

## Clipboard

**Namespace:** `Ex.Clipboard`

* `bool Copy(object text)`
  * Copies text to system clipboard.
  * Always returns `true` on successful invocation.

* `string Paste()`
  * Returns clipboard text.
  * Returns empty string if clipboard is empty or whitespace.

---

## Json

**Namespace:** `Ex.Json`

* `object DeepCopy(object value)`
  * Performs a deep clone via JSON round‑trip.
  * Preserves anonymous-object shape.

* `object Serialize(object template)`
  * Serializes an object to JSON string.

* `object Deserialize(object json, object template)`
  * Deserializes JSON into the **shape defined by template**.
  * Template **must be a full structural template** (anonymous object / array shape).
  * Date parsing is disabled (`DateParseHandling.None`).

Notes:
- Supports anonymous objects, scalars, arrays, and `IEnumerable<T>`
- Array templates preserve array vs list shape

---

## Sql

**Namespace:** `Ex.Sql`

* `SqlDataReader ExecuteReader(object sqlCommand)`
  * Executes a `SqlCommand` and returns an open reader.

* `void ExecuteNonQuery(object sqlCommand)`
  * Executes a `SqlCommand` without returning results.

* `void SqlCommandStoredProcedure(object sqlCommand, object parameters)`
  * Configures command as stored procedure.
  * `parameters` is a dictionary `{ name → value }`
  * Parameter names auto‑prefix with `@` if missing.

---

## Csv

**Namespace:** `Ex.Csv`

* `ArrayList Read(object file, object template)`
  * Reads tab‑delimited file into anonymous objects defined by template.

* `ArrayList ReadWithDelimiter(object file, object delimiter, object template)`
  * Same as `Read`, with custom delimiter.

* `bool Write(object file, object records)`
  * Writes records to file (tab‑delimited).
  * Appends without header if file exists.

* `bool WriteWithDelimiter(object file, object delimiter, object records)`
  * Same as `Write`, with custom delimiter.

Notes:
- Template drives column mapping by property name
- Header row required for read

---

## Http

**Namespace:** `Ex.Http`

* `HttpResponse Send(object method, object url, object headers = null)`
  * Sends request without body.

* `HttpResponse Send(object method, object url, object body, object headers = null)`
  * Sends request with string body.

* `HttpResponse SendByFile(object method, object url, object filePath, object headers = null)`
  * Reads body from file and sends request.

Notes:
- Behavior mirrors PowerShell `Invoke-WebRequest`
- Automatic gzip/deflate
- Content-Length is managed internally
- UTF‑8 JSON content type normalized to `application/json; charset=utf-8`

---

## StatusConsole

**Namespace:** `Ex.StatusConsole`

* `void Start(string status)`
  * Starts background status spinner.

* `void Start(string status, object autoUpdate)`
  * Starts spinner with optional auto refresh.

* `void Status(string text)`
  * Updates status text (auto‑clamped to console width).

* `void Stop()`
  * Stops the status spinner.

Notes:
- Safe for frequent updates
- Markup-aware and width-safe

---

## TableConsole

**Namespace:** `Ex.TableConsole`

* `void Start(object columns)`
  * Starts live table with initial columns.

* `void AddColumn(string column)`
* `void AddColumns(object columns)`
* `void AddRow(object row)`
* `void UpdateCell(object row, object column, object value)`
* `int Count()`
* `void Refresh()`
* `void Stop()`

Notes:
- Backed by Spectre.Console live tables
- Thread-safe refresh model
- Designed for incremental updates


### 16.8 User-defined common helpers (xs-level)

The following helpers are **user-defined xs methods**, not engine-provided.
They are widely reused and documented here as **recommended patterns**, not runtime APIs.

#### mark(color, content)

```xs
void mark(color, content)
```

* Thin presentation helper around `clr.Ex.Console.Markup`.
* Sanitizes markup tokens (`[`, `]`, `[/]`) from content defensively.
* Always appends `\r\n` to ensure Windows console alignment.
* Intended for **human-facing output only** (logging, status, errors).

#### RunPowershellFromMemory(command, shouldShowError)

```xs
func RunPowershellFromMemory(command, shouldShowError)
```

* **User-defined**, not native.
* Executes PowerShell via `powershell.exe -EncodedCommand`.
* Captures **stdout** as a string and returns it.
* Does **not** redirect PowerShell output to the CLR console.
* Suitable when PowerShell is used as a *function* whose output must be parsed.
* Optional error display via `mark(...)` when `shouldShowError == true`.

Guideline:

* Prefer `clr.Ex.Powershell.Run(...)` for side-effect commands and live console output.
* Prefer `RunPowershellFromMemory(...)` when stdout is part of program logic.


---

# Engine-provided native helpers
```
  ├─ String / text helpers
  ├─ Regex helpers
  ├─ Enumerable helpers
  └─ Dlinq (dynamic LINQ) helpers
```

This section documents **engine-provided native helpers** implemented inside the xs runtime.
They are **not user-defined** and are versioned together with the engine.

Characteristics:

* Callable **directly in xs** (no `clr.` prefix)
* Participate in **extension-style syntax sugar**
  * `IsMatch("sss","[s]+")`
  * `"sss".IsMatch("[s]+")`
* Compiler rewrites extension-style calls to canonical internal form

---

## String / text helpers

Implemented in `StringLibrary`.

Notes:

* `ReplStr` → plain substring replace (non-regex, ordinal, case-sensitive)
* `Replace` → regex replace
* `IsEmpty(x)` → string: `IsNullOrWhiteSpace`; `ICollection`: `Count == 0`; `IEnumerable`: no elements; otherwise `IsNullOrWhiteSpace(x?.ToString())`
* For empty-string checks, use the engine-native `IsEmpty()` method:
  `if(s.IsEmpty())` and `if(!s.IsEmpty())`. Do not compare strings with
  `s == ""` or `s != ""`; `IsEmpty()` also handles whitespace-only values.

### API

Registered in `FuncN` (callable directly / extension-style; regex-family methods get `(caller, fieldName)` injected by the compiler):

* `bool IsEmpty(x)`
* `bool IsNullOrEmpty(x)`
* `bool IsNullOrWhiteSpace(x)`
* `string ReplStr(s, textToReplace, replaceBy)`
* `string Substr(s, index, length)` — `length = -1` → to end
* `string Trim(s)`
* `string chr(intCodePoint)`
* `string Str(x)` — object-to-string wrapper (`.str()`)
* `void Trace(file, content)` — append to a trace file (a `SiteConfig` argument is injected by the compiler)
* `void SetProperty(obj, name, val)` — dynamic property set
* `string MatchTag(content, tagRegex)` — returns the **entire block** from the matched start tag to its paired end tag (nested tags/comments/quoted attributes handled)
* `List<string> MatchTags(content, tagRegex)` — all matched blocks as a list

**Not callable from xs** (implemented in `StringLibrary` but NOT registered in `FuncN` — commented out in `Expression.MethodInvoke.cs`): `LTrim`, `RTrim`, `Len`.

### Examples

```xs
if(path.IsEmpty()) { ... }
name = name.ReplStr("[", "").ReplStr("]", "")
part = s.Substr(0, 3)
```

---

## Regex helpers (optimized field reuse)

Internal signature shape:

```
(caller, fieldName, content, pattern, ...)
```

Runtime behavior:

* Reuses cached `Regex` fields when available
* Otherwise creates `Regex(pattern, IgnoreCase | Multiline | Compiled)`

### Optimized fields

* `Replace`
* `IsMatch`
* `Match`
* `MatchAll`
* `MatchMultiGroupAll`
* `MatchGroupAll`
* `MatchGroup`
* `MatchGroupI`
* `MatchCollection`

### API

* `bool IsMatch(content, pattern)`
* `string Match(content, pattern)`
* `string MatchAll(content, pattern, splitter)`
* `string MatchMultiGroupAll(content, pattern, groupSplitter, splitter)`
* `string MatchGroupAll(content, pattern, groupName, splitter)`
* `string MatchGroup(content, pattern, groupName)`
* `string MatchGroupI(content, pattern, groupName, index)`
* `MatchCollection MatchCollection(content, pattern)`
* `string Replace(content, pattern, replacer)`

### Example

```xs
if("sss".IsMatch(@"[s]+")) {
	var id = "123".MatchGroup(@"(?<id>\d+)", "id");
}
```

---

## Enumerable helpers

Normalize enumerable results to `ArrayList`.

### API

* `ToArrayList(x)`
* `AsArray(x)`
* `Arr(x)`

Notes:

* All three are equivalent aliases
* Always return `System.Collections.ArrayList`


---

## Dlinq (dynamic LINQ) helpers

These helpers are **engine-provided** and exposed under `clr.Dlinq.Linq`.
They implement a **safe, xs-friendly subset of LINQ** using string-based predicates
and projections.

Characteristics:

* Always return `ArrayList` unless otherwise noted
* Accept `string` predicates / selectors
* Preserve anonymous-object shapes via engine reconstruction
* Participate in xs **extension-style sugar** (grammar-level)

### API (one-line)

* `ArrayList clr.Dlinq.Where(object source, string predicate)`
* `ArrayList clr.Dlinq.Select(object source, string selector)`
* `ArrayList clr.Dlinq.OrderBy(object source, string predicate)`
* `ArrayList clr.Dlinq.Take(object source, int count)`
* `ArrayList clr.Dlinq.TakeWhile(object source, string predicate)`
* `int clr.Dlinq.Count(object source, string predicate)`
* `bool clr.Dlinq.Any(object source, string predicate)`
* `object clr.Dlinq.Reverse(object source, string predicate)`
* `ArrayList clr.Dlinq.ToArrayList(object query)`
* `void clr.Dlinq.Dump()`
* `object clr.Dlinq.Max(object source, string projection)`
* `object clr.Dlinq.Min(object source, string projection)`
* `double clr.Dlinq.Average(object source, string predicate)`
* `object clr.Dlinq.Sum(object source, string projection)`
* `object clr.Dlinq.Distinct(object source)`
* `object clr.Dlinq.FirstOrDefault(object source, string predicate)`
* `object clr.Dlinq.LastOrDefault(object source, string predicate)`

Notes:

* `Max/Min/Sum` may return an anonymous-object-shaped value; the runtime normalizes anonymous types so xs can consume them.
* Sequence-returning methods always return `ArrayList`.

### Example

```xs
import Dlinq.Linq as Dlinq;

var top = clr.Dlinq.Take(
	clr.Dlinq.OrderBy(items, "it.Score desc"),
	10
);

if(clr.Dlinq.Any(items, "it.Status == "Ready"")) {
	mark("5FD7AF", "Ready items exist");
}
```


---

## Numeric Types Update (Long Support)

XS now supports **long (Int64)** as a first‑class numeric type.

### Supported numeric types
- `int`   → 32‑bit integer  
- `long`  → 64‑bit integer  
- `double` → floating point  

### Long literals
A long literal uses suffix `l`:

```
var a = 0l;
var b = 100l;
```

Rules:
- lowercase `l` only  
- no space between number and suffix  
- `100l` is parsed as a single literal token  
- `var a = 0l;` infers `a` as `long`

### Numeric promotion
Promotion precedence:

```
double > long > int
```

Examples:

```
int + int      → int
int + long     → long
long + int     → long
long + long    → long
long + double  → double
double + long  → double
```

Unary:
```
- (long) → long
```

### CLR interop
When a CLR method returns `Int64`, XS treats the value as `long` automatically.

