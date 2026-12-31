import Foundation

enum PanelStyle: Int, CaseIterable, Identifiable {
    case glide, ripple, dissolve, glass
    var id: Int { rawValue }
}

enum GlassFinish:Int, CaseIterable {
    case clear, drop, hairline
    var title:String { ["清透","水滴","细边"][rawValue] }
}

enum GlassProfile:Int, CaseIterable {
    case island = 0, prism, mist, quick
    var title:String { ["灵动","流光","柔雾","轻快"][rawValue] }
}

struct Choice {
    enum Origin { case base, correction, context, language, domain, learned, pinned, expression, completion, continuation, cloud, literal, system, radical, stroke, emoji, symbol }
    let text: String
    let origin: Origin
    var index: Int? = nil
    var score: Double = 0
    var correctedCode: String? = nil
    var detail: String? = nil
    var label: String {
        switch origin {
        case .correction: return "纠错"
        case .context: return "上下文"
        case .domain: return "专业词库"
        case .pinned: return "置顶"
        case .learned: return "个人词库"
        case .expression: return "常用表达"
        case .completion: return "补全"
        case .continuation: return "联想"
        case .cloud: return "云端新词"
        case .literal: return "原文"
        case .system: return "系统短语"
        case .radical: return "拆字"
        case .stroke: return "笔画"
        case .emoji: return "表情"
        case .symbol: return "符号"
        default: return ""
        }
    }
}
