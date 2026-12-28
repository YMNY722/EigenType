import Foundation

/// Whole keys only. A longer word such as "alphafold" goes through the
/// regular decoder, even when one of its prefixes names a Greek letter.
enum MathSymbols {
    private static let alphabet = "αβγδεζηθικλμνξοπρστυφχψω"
    private static let greek = alphabet + alphabet.uppercased()
    private static let common = "±×÷√∞≈≠≤≥∑∏∫∂∇∆∈∉⊂⊆∪∩∅∀∃⇒⇔→↔∝⊥∥∠°²³ⁿ₀₁₂ℝℤℕℚℂ"
    private static let names: [String:String] = {
        let letters = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega".split(separator:" ")
        let variants: [Character:String] = ["ε":"ϵ","θ":"ϑ","κ":"ϰ","π":"ϖ","ρ":"ϱ","σ":"ς","φ":"ϕ"]
        var table = [String:String]()
        for (name,letter) in zip(letters,alphabet) {
            table[String(name)] = String(letter) + letter.uppercased() + (variants[letter] ?? "")
        }
        func add(_ keys:String, _ symbols:String) {
            for key in keys.split(separator:" ") { table[String(key)] = symbols }
        }
        add("aerfa", "αΑ")
        add("beita", "βΒ")
        add("lamuda lanbuda lamubuda", "λΛ")
        add("pai yuanzhoulv", "πΠ")
        add("sqrt root genhao", "√∛∜")
        add("sum qiuhe", "∑Σ")
        add("prod product liancheng", "∏Π")
        add("int integral jifen", "∫∬∭∮")
        add("partial piandao piandaoshu", "∂")
        add("nabla gradient tidu", "∇")
        add("infty infinity wuqiong wuqiongda", "∞")
        add("approx yuedengyu", "≈≃≅")
        add("neq ne budengyu", "≠")
        add("leq le xiaoyudengyu", "≤")
        add("geq ge dayudengyu", "≥")
        add("equiv hengdengyu", "≡")
        add("pm plusminus zhengfu", "±∓")
        add("times chenghao", "×·")
        add("div chuhao", "÷")
        add("cdot diancheng", "·⋅")
        add("otimes", "⊗")
        add("oplus", "⊕")
        add("angle jiao", "∠")
        add("degree du", "°")
        add("perp chuizhi", "⊥")
        add("parallel pingxing", "∥")
        add("propto chengzhengbi", "∝")
        add("in shuyu", "∈∋")
        add("notin bushuyu", "∉")
        add("subset ziji", "⊂⊆⊊")
        add("subseteq", "⊆")
        add("supset", "⊃⊇")
        add("cap jiaoji", "∩")
        add("cup bingji", "∪")
        add("emptyset kongji", "∅")
        add("forall renyi", "∀")
        add("exists cunzai", "∃∄")
        add("land", "∧")
        add("lor", "∨")
        add("neg", "¬")
        add("arrow jiantou", "→←↑↓↔⇒⇐⇔↦")
        add("to rightarrow", "→")
        add("leftarrow", "←")
        add("implies", "⇒")
        add("iff", "⇔")
        add("therefore suoyi", "∴")
        add("because yinwei", "∵")
        add("sets shuji", "ℝℤℕℚℂ")
        add("sup shangbiao", "⁰¹²³⁴⁵⁶⁷⁸⁹ⁿ⁺⁻")
        add("sub xiabiao", "₀₁₂₃₄₅₆₇₈₉₊₋")
        add("square pingfang", "²")
        add("cube lifang", "³")
        add("greek xilazimu", greek)
        add("symbols shuxuefuhao", common)
        return table
    }()
    // Keep common syllables, words, abbreviations and pinyin aliases in
    // their usual order. The math prefix always requests the symbol.
    private static let direct = Set("alpha beta gamma delta epsilon zeta theta iota kappa lambda omicron sigma upsilon phi psi omega sqrt infty neq leq geq approx nabla forall emptyset subseteq notin otimes oplus".split(separator:" ").map(String.init))
    private static let prefixOnly: Set<String> = ["ne","le","ge","in","du","to","pm","jiao","suoyi","yinwei","ziji"]

    static func merge(_ key:String, into choices:inout [Choice]) -> Bool {
        let prefixed = key.hasPrefix("math")
        let name = prefixed ? String(key.dropFirst(4)) : key
        if !prefixed && prefixOnly.contains(name) { return false }
        guard let glyphs = key == "math" ? common + greek : names[name] else { return false }
        let symbols = glyphs.map { Choice(text:String($0),origin:.symbol) }
        choices.removeAll { $0.text.count == 1 && glyphs.contains($0.text) }
        guard prefixed || direct.contains(name) else {
            // One symbol is enough beside a common reading like 吃 (chi).
            choices.insert(symbols[0],at:min(1,choices.count))
            choices.insert(contentsOf:symbols.dropFirst(),at:min(5,choices.count))
            return false
        }
        // Keep explicit user choices ahead of defaults. When the user
        // requested math by prefix, omit unrelated pinyin fragments.
        let keep = choices.prefix(1).filter {
            [.system,.pinned,.learned,.expression,.domain].contains($0.origin)
        }
        let literal = keep.first?.text == key ? [] : [Choice(text:key,origin:.literal)]
        let head = keep + (key == "math" ? literal + symbols : symbols + literal)
        let rest = choices.filter { $0.text != key && $0.text != keep.first?.text }
        choices = prefixed ? head : head + rest
        return true
    }
}
