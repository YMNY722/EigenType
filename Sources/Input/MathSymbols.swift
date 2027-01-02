import Foundation

/// Plain typos keep the original first choice. An explicit math query can
/// also recover very short names that overlap with ordinary pinyin.
enum MathSymbols {
    private static let alphabet = "αβγδεζηθικλμνξοπρστυφχψω"
    private static let greek = alphabet + alphabet.uppercased()
    private static let common = "±×÷√≈≠≤≥∞∑∏∫∂∇∈∉⊂∪∩∀∃∅⇒⇔∆⊆⊇⊊⊃→←↔↦↑↓∝⊥∥∠°²³ⁿ₀₁₂ℝℤℕℚℂ∧∨¬∴∵⊕⊗≡≔%‰‱①②③✓✗"
    private struct Index {
        var glyphs = [String:String]()
        var tips = [Character:String]()
        var palettes = Set<String>()
    }
    private static let letters = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega".split(separator:" ").map(String.init)
    private static let index:Index = {
        var catalog = Index()
        let variants: [Character:String] = ["ε":"ϵ","θ":"ϑ","κ":"ϰ","π":"ϖ","ρ":"ϱ","σ":"ς","φ":"ϕ"]
        for (name,letter) in zip(letters,alphabet) {
            let form = String(letter) + letter.uppercased() + (variants[letter] ?? "")
            catalog.glyphs[String(name)] = form
            for (i,glyph) in form.enumerated() {
                let kind = ["小写","大写","变体"][i]
                catalog.tips[glyph] = "\(kind) \(name)   ·   math\(name)  第 \(i+1) 项"
            }
        }
        func add(_ keys:String, _ symbols:String, _ label:String = "") {
            let codes = keys.split(separator:" ")
            for key in codes { catalog.glyphs[String(key)] = symbols }
            guard !label.isEmpty else { return }
            for (i,glyph) in symbols.enumerated() where catalog.tips[glyph] == nil || symbols.count == 1 {
                let hint = i == 0 ? "" : "  第 \(i+1) 项"
                catalog.tips[glyph] = "\(label)   ·   math\(codes[0])\(hint)"
            }
        }
        // A category is useful as a row of related symbols. A single name
        // should leave room for alternative Chinese readings on the same page.
        func palette(_ keys:String, _ symbols:String, _ label:String) {
            add(keys,symbols,label)
            catalog.palettes.formUnion(keys.split(separator:" ").map(String.init))
        }
        add("aerfa alfa arfa", "αΑ")
        add("beita", "βΒ")
        add("gama jiama", "γΓ")
        add("deerta", "δΔ")
        add("eps epsil eplison episilon epsilion epuxilong yipuxilong yipusilong yibusilong", "εΕϵ")
        add("jieta", "ζΖ")
        add("yita", "ηΗ")
        add("xita sita teta", "θΘϑ")
        add("yueta yota aiota", "ιΙ")
        add("kapa", "κΚϰ")
        add("lamda lamuda lanmuda lanbuda lamubuda", "λΛ")
        add("miu", "μΜ")
        add("niu", "νΝ")
        add("oumikerong oumikelong", "οΟ")
        add("kesai kexi", "ξΞ")
        add("rou", "ρΡϱ")
        add("xigema sigema", "σΣς")
        add("tao", "τΤ")
        add("yupuxilong youpuxilong", "υΥ")
        add("fei fai", "φΦϕ")
        add("kai", "χΧ")
        add("pusai puxi", "ψΨ")
        add("oumijia oumiga oumeijia oumeiga aomijia omiga", "ωΩ")
        add("pai yuanzhoulv", "πΠ")
        add("sqrt root squareroot genhao kaifang", "√∛∜", "根号")
        add("cbrt lifanggen", "∛", "立方根")
        add("fourthroot", "∜", "四次方根")
        add("sum summation qiuhe leihe", "∑Σ", "求和")
        add("prod product liancheng", "∏Π", "连乘")
        add("int integral jifen", "∫∬∭∮", "积分")
        add("iint erchongjifen", "∬", "二重积分")
        add("iiint sanchongjifen", "∭", "三重积分")
        add("oint huanlujifen", "∮", "环路积分")
        add("partial piandao piandaoshu pianweifen", "∂", "偏导")
        add("nabla gradient tidu", "∇", "梯度")
        add("increment zengliang", "∆", "增量")
        add("infty infinity infinite wuqiong wuqiongda", "∞", "无穷大")
        add("approx approxeq approximately yuedengyu yuedeng", "≈≃≅", "约等于")
        add("simeq", "≃", "渐近相等")
        add("cong", "≅", "全等")
        add("neq ne notequal budengyu budeng", "≠", "不等于")
        add("leq le lessequal xiaoyudengyu", "≤", "小于等于")
        add("geq ge greaterequal dayudengyu", "≥", "大于等于")
        add("equiv hengdengyu", "≡", "恒等于")
        add("coloneqq dingyiwei", "≔", "定义为")
        add("pm plusminus zhengfu", "±∓", "正负号")
        add("mp minusplus fuzheng", "∓", "负正号")
        add("times multiply chenghao", "×·", "乘号")
        add("div divide chuhao", "÷", "除号")
        add("cdot diancheng", "·⋅", "点乘")
        add("dot", "⋅", "点乘")
        add("otimes tensor zhangliangji", "⊗", "张量积")
        add("oplus zhihe", "⊕", "直和")
        add("angle jiao", "∠", "角")
        add("degree du duhao", "°", "度")
        add("perp chuizhi zhengjiao", "⊥", "垂直")
        add("parallel pingxing", "∥", "平行")
        add("propto chengzhengbi", "∝", "正比于")
        add("in shuyu", "∈∋", "属于")
        add("ni contains", "∋", "含有元素")
        add("notin bushuyu", "∉", "不属于")
        add("subset ziji", "⊂⊆⊊", "子集")
        add("subseteq", "⊆", "子集或相等")
        add("subsetneq zhenziji", "⊊", "真子集")
        add("supset", "⊃⊇", "超集")
        add("supseteq", "⊇", "超集或相等")
        add("cap jiaoji", "∩", "交集")
        add("cup bingji", "∪", "并集")
        add("emptyset kongji", "∅", "空集")
        add("forall renyi", "∀", "任意")
        add("exists cunzai", "∃∄", "存在")
        add("nexists bucunzai", "∄", "不存在")
        add("land", "∧", "逻辑与")
        add("lor", "∨", "逻辑或")
        add("neg", "¬", "逻辑非")
        add("rightarrow to youjiantou xiangyoujiantou xiangyou", "→", "右箭头")
        add("leftarrow zuojiantou xiangzuojiantou xiangzuo", "←", "左箭头")
        add("implies", "⇒", "推出")
        add("iff", "⇔", "当且仅当")
        add("mapsto yingshedao", "↦", "映射到")
        add("uparrow shangjiantou xiangshangjiantou xiangshang", "↑", "上箭头")
        add("downarrow xiajiantou xiangxiajiantou xiangxia", "↓", "下箭头")
        add("leftrightarrow shuangxiangjiantou zuoyoujiantou", "↔", "双向箭头")
        add("updownarrow shangxiajiantou", "↕", "上下箭头")
        add("nearrow youshangjiantou", "↗", "右上箭头")
        add("searrow youxiajiantou", "↘", "右下箭头")
        add("swarrow zuoxiajiantou", "↙", "左下箭头")
        add("nwarrow zuoshangjiantou", "↖", "左上箭头")
        add("impliedby", "⇐", "反向蕴含")
        palette("arrow arrows jiantou fangxiangjiantou", "→←↑↓↔↕↗↘↙↖⇒⇐⇑⇓⇔⇕↦⟶⟵⟷↩↪↺↻", "箭头")
        palette("doublearrow shuangjiantou", "⇒⇐⇑⇓⇔⇕", "双线箭头")
        palette("longarrow changjiantou", "⟶⟵⟷⟹⟸⟺", "长箭头")
        add("percent baifenzhi baifenhao baifenbi", "%％", "百分号")
        add("permille qianfenzhi qianfenhao", "‰", "千分号")
        add("permyriad wanfenzhi wanfenhao", "‱", "万分号")
        add("check duigou duihao dagou gouhao", "✓✔√", "对勾")
        add("cross chahao dacha", "✗✘×", "叉号")
        add("celsius sheshidu", "℃", "摄氏度")
        add("fahrenheit huashidu", "℉", "华氏度")
        add("bullet yuandian", "•·●○", "圆点")
        add("star wuxingxing wujiaoxing", "★☆", "五角星")
        add("squarebox fangkuang fuxuankuang", "□■☐☑☒", "方框")
        let numbers = "①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳"
        palette("num circled xuhao daiquan daiquanshuzi yuanquanshuzi daiquanxuhao shuzixuhao", numbers+"⓪", "带圈序号")
        add("bianhao", numbers)
        palette("blacknum heiquan shixinxuhao", "❶❷❸❹❺❻❼❽❾❿⓫⓬⓭⓮⓯⓰⓱⓲⓳⓴", "实心序号")
        palette("parennum kuohaoshuzi kuohaoxuhao", "⑴⑵⑶⑷⑸⑹⑺⑻⑼⑽⑾⑿⒀⒁⒂⒃⒄⒅⒆⒇", "括号序号")
        palette("roman luomashuzi", "ⅠⅡⅢⅣⅤⅥⅦⅧⅨⅩⅪⅫⅰⅱⅲⅳⅴⅵⅶⅷⅸⅹⅺⅻ", "罗马数字")
        let spoken = "ling yi er san si wu liu qi ba jiu shi shiyi shier shisan shisi shiwu shiliu shiqi shiba shijiu ershi".split(separator:" ")
        for (name,glyph) in zip(spoken,"⓪"+numbers) {
            add("quan\(name) daiquan\(name) yuanquan\(name) xuhao\(name)",String(glyph))
        }
        palette("fuhao changyongfuhao", "→%①✓←↑↓↔‰②③✗★☆●○□■℃°±×÷≈", "常用符号")
        add("therefore suoyi", "∴", "所以")
        add("because yinwei", "∵", "因为")
        add("real reals shishu", "ℝ", "实数集")
        add("integer integers zhengshu", "ℤ", "整数集")
        add("natural ziranshu", "ℕ", "自然数集")
        add("rational youlishu", "ℚ", "有理数集")
        add("complex fushu", "ℂ", "复数集")
        add("sets shuji", "ℝℤℕℚℂ")
        add("square pingfang", "²", "平方")
        add("cube lifang", "³", "立方")
        add("sup shangbiao", "⁰¹²³⁴⁵⁶⁷⁸⁹ⁿ⁺⁻", "上标")
        add("sub xiabiao", "₀₁₂₃₄₅₆₇₈₉₊₋", "下标")
        add("greek xilazimu", greek)
        add("calculus weijifen", "∂∇∫∬∭∮∆∑∏∞")
        add("logic luoji", "∀∃∄∧∨¬⇒⇐⇔∴∵")
        add("symbols shuxuefuhao", common)
        return catalog
    }()
    // Do not reorder a common pinyin syllable, abbreviation or English term.
    private static let direct = Set("alpha beta gamma delta epsilon zeta theta iota kappa lambda omicron sigma upsilon phi psi omega sqrt infty neq leq geq approx nabla forall emptyset subseteq notin otimes oplus".split(separator:" ").map(String.init))
    private static let prefixOnly = Set("""
        ne le ge in du to pm jiao suoyi yinwei ziji real integer natural complex tensor shishu zhengshu fushu
        niu kai fai jiama zhihe ni contains dot cong mp fuzheng yita yueta rou tao fei kexi miu jieta logic luoji calculus
        """.split(whereSeparator:\.isWhitespace).map(String.init))

    private static func search(_ name:String) -> String? {
        guard name.count >= 2 else { return nil }
        let matches = index.glyphs.keys.filter { $0.hasPrefix(name) }.sorted {
            let left = letters.contains($0), right = letters.contains($1)
            return left != right ? left : ($0.count,$0) < ($1.count,$1)
        }
        var seen = Set<Character>()
        let forms = matches.compactMap { index.glyphs[$0] }
        let hits = forms.compactMap(\.first).filter { seen.insert($0).inserted }
        if hits.count == 1 { return forms.first }
        return hits.isEmpty ? nil : String(hits)
    }

    // Index deletions once instead of generating every possible extra or
    // substituted letter. A shared deletion at the same offset is a substitution.
    private struct Deletion {
        let name:String
        let position:Int
    }
    private static func removing(_ bytes:[UInt8], _ i:Int) -> String {
        String(decoding:bytes[..<i] + bytes[(i+1)...],as:UTF8.self)
    }
    private static let deletions:[String:[Deletion]] = {
        var result = [String:[Deletion]]()
        for name in index.glyphs.keys.sorted() {
            let bytes = Array(name.utf8)
            for i in bytes.indices {
                result[removing(bytes,i),default:[]].append(Deletion(name:name,position:i))
            }
        }
        return result
    }()
    private static let maxLength = index.glyphs.keys.map { $0.utf8.count }.max() ?? 0

    private static func nearby(_ name:String, explicit:Bool, knownWord:Bool) -> String? {
        guard ((explicit ? 2 : 3)...(maxLength+1)).contains(name.utf8.count) else { return nil }
        var bytes = Array(name.utf8)
        var scores = [String:Int]()
        func consider(_ target:String, _ cost:Int) {
            guard index.glyphs[target] != nil else { return }
            if !explicit {
                // Do not turn everyday syllables, initials or English words into
                // short math commands. Require math for the ambiguous cases.
                guard !prefixOnly.contains(target) else { return }
                let isGreek = letters.contains(target)
                if target.utf8.count < 4 {
                    // For short names, only suggest a swap or extra letter.
                    guard isGreek, !knownWord, cost < 2 else { return }
                }
                if knownWord && (bytes.count == 3 || (!isGreek && cost > 0)) { return }
            }
            let score = cost + (name.first == target.first ? 0:1)
            scores[target] = min(scores[target] ?? Int.max,score)
        }
        for hit in deletions[name] ?? [] { consider(hit.name,1) }
        for i in bytes.indices {
            let shorter = removing(bytes,i)
            let duplicate = i > 0 && bytes[i-1] == bytes[i]
            consider(shorter,duplicate ? 0:1)
            for hit in deletions[shorter] ?? [] where hit.position == i { consider(hit.name,2) }
            if i+1 < bytes.count && bytes[i] != bytes[i+1] {
                bytes.swapAt(i,i+1)
                consider(String(decoding:bytes,as:UTF8.self),0)
                bytes.swapAt(i,i+1)
            }
        }
        guard let best = scores.values.min() else { return nil }
        let names = scores.keys.filter { scores[$0] == best }.sorted()
        // If a missing letter leaves multiple readings (e.g. psilon),
        // show their lowercase forms together before uppercase and variants.
        let forms = names.compactMap { index.glyphs[$0] }
        var seen = Set<Character>()
        let first = forms.compactMap(\.first).filter { seen.insert($0).inserted }
        let rest = forms.flatMap { $0.dropFirst() }.filter { seen.insert($0).inserted }
        return String(first + rest)
    }

    static func merge(_ key:String, into choices:inout [Choice], knownWord:Bool = false) -> Bool {
        let prefixed = key.hasPrefix("math")
        let name = prefixed ? String(key.dropFirst(4)) : key
        if !prefixed && prefixOnly.contains(name) { return false }
        let exact = key == "math" ? common + greek : index.glyphs[name]
        // Keep short prefix browsing (mathsi → sigma, mathlam → lambda).
        let completion = prefixed && exact == nil ? search(name) : nil
        let close = exact == nil && (completion == nil || name.utf8.count > 3)
            ? nearby(name,explicit:prefixed,knownWord:knownWord) : nil
        guard let glyphs = exact ?? close ?? completion else { return false }
        let symbols = glyphs.map { Choice(text:String($0),origin:.symbol,detail:index.tips[$0]) }
        choices.removeAll { $0.text.count == 1 && glyphs.contains($0.text) }
        guard prefixed || direct.contains(name) else {
            if close != nil {
                let position = min(knownWord ? 3:1,choices.count)
                choices.insert(contentsOf:symbols.prefix(5-position),at:position)
                choices.append(contentsOf:symbols.dropFirst(5-position))
                return false
            }
            if index.palettes.contains(name) || glyphs.first.map(greek.contains) == true {
                choices.insert(contentsOf:symbols,at:min(1,choices.count))
                return false
            }
            choices.insert(symbols[0],at:min(1,choices.count))
            choices.insert(contentsOf:symbols.dropFirst(),at:min(5,choices.count))
            return false
        }
        let keep = choices.prefix(1).filter { [.system,.pinned,.learned,.expression,.domain].contains($0.origin) }
        let literal = keep.first?.text == key ? [] : [Choice(text:key,origin:.literal)]
        let browse = key == "math" || (exact == nil && close == nil)
        let head = keep + (browse ? literal + symbols : symbols + literal)
        choices = prefixed ? head : head + choices.filter { $0.text != key && $0.text != keep.first?.text }
        return true
    }
}
