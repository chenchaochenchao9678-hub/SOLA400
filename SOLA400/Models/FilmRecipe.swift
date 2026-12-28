import Foundation
import SwiftUI

enum FilmStock: String, CaseIterable, Codable, Identifiable {
    case sola400   = "sola400"
    case amber200  = "amber200"
    case night800  = "night800"
    case forest160 = "forest160"
    case mono400   = "mono400"

    var id: String { rawValue }

    var shaderIndex: Int32 {
        switch self {
        case .sola400:   return 0
        case .amber200:  return 1
        case .night800:  return 2
        case .forest160: return 3
        case .mono400:   return 4
        }
    }

    var displayName: String {
        switch self {
        case .sola400:   return "SOLA 400"
        case .amber200:  return "AMBER 200"
        case .night800:  return "NIGHT 800T"
        case .forest160: return "FOREST 160"
        case .mono400:   return "MONO 400"
        }
    }

    var subtitle: String {
        switch self {
        case .sola400:   return "暖调空气"
        case .amber200:  return "复古日光"
        case .night800:  return "夜景光晕"
        case .forest160: return "清透青绿"
        case .mono400:   return "银盐黑白"
        }
    }

    var swatchColors: [Color] {
        switch self {
        case .sola400:   return [Color(red: 0.96, green: 0.72, blue: 0.38), Color(red: 0.80, green: 0.37, blue: 0.24)]
        case .amber200:  return [Color(red: 0.96, green: 0.80, blue: 0.36), Color(red: 0.85, green: 0.47, blue: 0.04)]
        case .night800:  return [Color(red: 0.22, green: 0.74, blue: 0.97), Color(red: 0.94, green: 0.27, blue: 0.27)]
        case .forest160: return [Color(red: 0.43, green: 0.91, blue: 0.72), Color(red: 0.23, green: 0.51, blue: 0.96)]
        case .mono400:   return [Color(red: 0.92, green: 0.92, blue: 0.92), Color(red: 0.22, green: 0.22, blue: 0.24)]
        }
    }

    var defaultRecipe: FilmRecipe {
        switch self {
        case .sola400:
            return FilmRecipe(stock: .sola400, exposure: 0.0, temp: 0, tint: 0, highlight: 50, skin: 32, halation: 18, grain: 30, contrast: 0)
        case .amber200:
            return FilmRecipe(stock: .amber200, exposure: 0.08, temp: 16, tint: 0, highlight: 42, skin: 12, halation: 35, grain: 28, contrast: 18)
        case .night800:
            return FilmRecipe(stock: .night800, exposure: 0.0, temp: -16, tint: -4, highlight: 54, skin: 8, halation: 78, grain: 44, contrast: 16)
        case .forest160:
            return FilmRecipe(stock: .forest160, exposure: 0.12, temp: -6, tint: -8, highlight: 48, skin: 14, halation: 24, grain: 24, contrast: 6)
        case .mono400:
            return FilmRecipe(stock: .mono400, exposure: 0.05, temp: 0, tint: 0, highlight: 48, skin: 0, halation: 32, grain: 48, contrast: 28)
        }
    }
}

struct CustomLUT: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let filename: String
    let gridSize: Int
    let createdAt: Date
}

struct FilmRecipe: Codable, Equatable {
    var stock: FilmStock = .sola400
    var exposure: Float = 0.0      // -2.0 ... +4.0 EV
    var temp: Float = 0.0          // -100 ... +100
    var tint: Float = 0.0          // -100 ... +100
    var highlight: Float = 50.0    // 0 ... 100
    var skin: Float = 32.0         // -100 ... +100
    var halation: Float = 18.0     // 0 ... 100
    var grain: Float = 30.0        // 0 ... 100
    var contrast: Float = 0.0      // -50 ... +80
    var customLUTFilename: String? = nil
    var customLUTIntensity: Float = 0.85 // 0.0 ... 1.0

    func value(for param: DialParameter) -> Float {
        switch param {
        case .exposure:  return exposure
        case .temp:      return temp
        case .tint:      return tint
        case .highlight: return highlight
        case .skin:      return skin
        case .halation:  return halation
        case .grain:     return grain
        case .contrast:  return contrast
        }
    }

    mutating func setValue(_ val: Float, for param: DialParameter) {
        let clamped = min(param.maxValue, max(param.minValue, val))
        switch param {
        case .exposure:  exposure = clamped
        case .temp:      temp = clamped
        case .tint:      tint = clamped
        case .highlight: highlight = clamped
        case .skin:      skin = clamped
        case .halation:  halation = clamped
        case .grain:     grain = clamped
        case .contrast:  contrast = clamped
        }
    }
}

enum DialParameter: String, CaseIterable, Identifiable {
    case exposure, temp, tint, highlight, skin, halation, grain, contrast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure:  return "曝光"
        case .temp:      return "色温"
        case .tint:      return "色调"
        case .highlight: return "高光"
        case .skin:      return "肤色"
        case .halation:  return "光晕"
        case .grain:     return "颗粒"
        case .contrast:  return "反差"
        }
    }

    var englishTitle: String {
        switch self {
        case .exposure:  return "EXPOSURE"
        case .temp:      return "WARMTH"
        case .tint:      return "TINT"
        case .highlight: return "HIGHLIGHT"
        case .skin:      return "SKIN TONE"
        case .halation:  return "HALATION"
        case .grain:     return "GRAIN"
        case .contrast:  return "PRINT"
        }
    }

    var minValue: Float {
        switch self {
        case .exposure:  return -2.0
        case .temp, .tint, .skin: return -100.0
        case .highlight, .halation, .grain: return 0.0
        case .contrast:  return -50.0
        }
    }

    var maxValue: Float {
        switch self {
        case .exposure:  return 4.0
        case .temp, .tint, .highlight, .skin, .halation, .grain: return 100.0
        case .contrast:  return 80.0
        }
    }

    var step: Float {
        switch self {
        case .exposure: return 0.05
        default:        return 2.0
        }
    }

    func formatted(_ v: Float) -> String {
        switch self {
        case .exposure:
            return String(format: "%@%.2f EV", v >= 0 ? "+" : "", v)
        case .highlight, .halation, .grain:
            return "\(Int(round(v)))%"
        default:
            let iv = Int(round(v))
            return iv > 0 ? "+\(iv)" : "\(iv)"
        }
    }

    func shortFormatted(_ v: Float) -> String {
        switch self {
        case .exposure: return String(format: "%.1f", v)
        default:        return "\(Int(round(v)))"
        }
    }
}

struct DevelopedPhoto: Identifiable, Codable, Equatable {
    let id: UUID
    let frameCode: String
    let capturedAt: Date
    let originalFilename: String
    let developedFilename: String
    let thumbnailFilename: String
    let focalLengthMM: Int
    let isRAW: Bool
    let autoEV: Float
    var recipe: FilmRecipe

    var dateSectionKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd"
        return f.string(from: capturedAt)
    }
}
