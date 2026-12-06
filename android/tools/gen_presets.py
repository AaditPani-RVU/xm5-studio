import re, sys, json
src = sys.argv[1]; out = sys.argv[2]
P = open(src + "/XM5Core/BuiltInPresets.swift").read()
G = open(src + "/XM5Music/GenreClassifier.swift").read()
def kstr(s): return json.dumps(s, ensure_ascii=False).replace("$", "\\$")
idmap = {"sonyReferenceID": 1, "xm5WarmBassID": 2, "customID": 99}
presets = []
for m in re.finditer(r'EQPreset\(id: (\w+(?:\(\d+\))?), name: "([^"]*)", isBuiltIn: (true|false),(.*?)notes: "((?:[^"\\]|\\.)*)"\)', P, re.S):
    ident, name, builtin, mid, notes = m.groups()
    n = idmap.get(ident) or int(re.search(r'\d+', ident).group())
    gains = re.search(r'graphicGains: \[([^\]]*)\]', mid)
    gains = [float(x) for x in gains.group(1).split(",")] if gains else [0.0]*10
    cb = re.search(r'clearBassDB: ([-\d.]+)', mid)
    presets.append((n, name, builtin == "true", gains, float(cb.group(1)) if cb else 0.0, notes))
assert len(presets) == 49, len(presets)
cases = re.search(r'// Original categories(.*?)public var id', G, re.S).group(1)
cats = re.findall(r'\b(?:case )?(\w+)(?=,|\n)', "".join(l.split("case",1)[1] if "case" in l else "" for l in cases.splitlines()))
cats = [c.strip() for l in cases.splitlines() if "case " in l for c in l.split("case ",1)[1].split(",")]
def switch(name):
    body = re.search(r'public var ' + name + r'[^{]*\{\s*switch self \{(.*?)\n        \}', G, re.S).group(1)
    d = {}
    for line in body.strip().splitlines():
        mm = re.match(r'\s*case (.*?): (nil|"[^"]*")', line)
        val = None if mm.group(2) == "nil" else mm.group(2)[1:-1]
        for c in re.findall(r'\.(\w+)', mm.group(1)): d[c] = val
    return d
disp, grp, dflt = switch("displayName"), switch("group"), switch("defaultPresetName")
rules_src = re.search(r'static let rules[^=]*= \[(.*?)\n    \]', G, re.S).group(1)
rules = [(c, re.findall(r'"([^"]*)"', ws)) for c, ws in re.findall(r'\(\.(\w+), \[(.*?)\]\)', rules_src, re.S)]
hints = [(c, re.findall(r'"([^"]*)"', ws)) for c, ws in re.findall(r'add\(\.(\w+), \[(.*?)\]\)', G, re.S)]
def enum(c): return re.sub(r'([a-z])([A-Z])', r'\1_\2', c).upper()
L = ["// GENERATED from the macOS sources by tools/gen_presets.py — presets and genre rules match XM5 Studio for Mac.",
     "package local.xm5studio.core", "",
     "object BuiltInPresetData {", "    val all: List<EqPreset> = listOf("]
for n, name, b, gains, cb, notes in presets:
    L.append(f'        EqPreset(id = BuiltInPresets.uuid({n}), name = {kstr(name)}, isBuiltIn = {"true" if b else "false"},')
    L.append(f'            graphicGains = listOf({", ".join(repr(g) for g in gains)}), clearBassDB = {cb!r},')
    L.append(f'            notes = {kstr(notes)}),')
L += ["    )", "}", "",
      "enum class GenreCategory(val key: String, val displayName: String, val group: String, val defaultPresetName: String?) {"]
for c in cats:
    L.append(f'    {enum(c)}({kstr(c)}, {kstr(disp[c])}, {kstr(grp[c])}, {kstr(dflt[c]) if dflt[c] else "null"}),')
L[-1] = L[-1][:-1] + ";"
L += ["", "    companion object {",
      "        fun fromKey(k: String): GenreCategory? = entries.firstOrNull { it.key == k }",
      "        internal val rules: List<Pair<GenreCategory, List<String>>> = listOf("]
for c, ws in rules: L.append(f'            {enum(c)} to listOf({", ".join(kstr(w) for w in ws)}),')
L += ["        )", "        internal val artistHintSource: List<Pair<GenreCategory, List<String>>> = listOf("]
for c, ws in hints: L.append(f'            {enum(c)} to listOf({", ".join(kstr(w) for w in ws)}),')
L += ["        )", "    }", "}", ""]
open(out, "w").write("\n".join(L))
print(len(presets), "presets", len(cats), "categories", len(rules), "rules")
